import ArgumentParser
import Foundation
import MESClientKit
import MESConformance
import MESCore

@main
struct ConformanceCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mes-conformance",
        abstract: "The MES conformance suite: tests engines against Base 0.1 and their profiles, and clients against Base 0.1.",
        version: Catalogue.version,
        subcommands: [EngineCommand.self, ClientCommand.self, ListCommand.self, PersonCommand.self])
}

struct EngineCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "engine",
        abstract: "Run the BASE tests and those of the profiles offered against an engine, and write a JSON and Markdown report.",
        discussion: """
            Open-mode engines need only their URL. For a paired engine, either pair as part of the run (--pair, which \
            also tests pairing; the engine's operator approves), reuse a `mes pair` (--paired-state), or pass --token \
            and --pin. Exits 0 when the engine conforms.
            """)

    @Argument(help: "The engine's base URL, e.g. http://127.0.0.1:17600/mes/v0") var url: String
    @Option(help: "A bearer token from pairing.") var token: String?
    @Option(help: "The engine certificate's SHA-256 (hex), pinned.") var pin: String?
    @Option(help: "A `mes` state directory with a pairing for this engine.") var pairedState: String?
    @Flag(help: "Pair as part of the run (tests pairing; the engine's operator approves). Unpairs at the end.") var pair = false
    @Option(help: "Observe output expiry (BASE-071) when the engine's outputs TTL is at most this many seconds.") var maxTTLWait = 30
    @Option(help: "This machine's address as a LAN engine sees it, for the grants test.") var grantHost: String?
    @Option(help: "Seconds to wait for each job before failing its test; a slow model may need more.") var jobTimeout = 180
    @Option(help: "A browser origin on the engine's allowlist, for the CORS test (BASE-007); skipped without one.") var origin: String?
    @Option(help: "Only these tests, comma-separated (e.g. BASE-020,IMAGE-001,AUDIO-005,VIDEO-003).") var only: String?
    @Option(name: .shortAndLong, help: "Directory for report.json and report.md.") var out = "mes-conformance-report"

    func run() async throws {
        guard let base = URL(string: url), base.scheme == "http" || base.scheme == "https" else {
            throw ValidationError("\(url) isn't an http(s) URL.")
        }
        var options = Probe.Options()
        options.maxTTLWait = maxTTLWait
        options.grantHost = grantHost
        options.allowedOrigin = origin
        guard jobTimeout > 0 else { throw ValidationError("--job-timeout must be positive.") }
        options.jobTimeout = TimeInterval(jobTimeout)
        var wire = Wire(baseURL: base, token: token, pinned: pin.flatMap(Self.data(hex:)))

        if let pairedState {
            let file = URL(fileURLWithPath: (pairedState as NSString).expandingTildeInPath).appendingPathComponent("engines.json")
            let engines = (try? MESJSON.decoder.decode([PairedEngine].self, from: Data(contentsOf: file))) ?? []
            guard let paired = engines.first(where: { $0.baseURL == base }) ?? (engines.count == 1 ? engines.first : nil) else {
                throw ValidationError("No pairing for \(url) in \(file.path).")
            }
            wire = Wire(baseURL: base, token: paired.token, pinned: Self.data(hex: paired.fingerprintSHA256))
        } else if pair {
            let (paired, run) = try await Probe.pair(baseURL: base) { code in
                print("Pairing as \"mes-conformance\". Check the engine shows \(code), and approve it there.")
            }
            wire = paired
            options.pairing = run
        }

        let probe = try await Probe.connect(wire, options: options)
        print("\(probe.info.name) (\(probe.info.id)) · \(probe.info.implementation.name) \(probe.info.implementation.version) · \(probe.info.auth.rawValue)")
        let ids = only.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
        let report = await ConformanceRunner.run(probe, only: ids) { r in
            let mark = switch r.status { case .pass: "✅"; case .fail: "❌"; case .skip: "➖" }
            print("\(mark) \(r.id)  \(r.title)\(r.detail.map { "\n     \($0)" } ?? "")")
        }
        let directory = URL(fileURLWithPath: (out as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: directory.appendingPathComponent("report.json"))
        try report.markdown.write(to: directory.appendingPathComponent("report.md"), atomically: true, encoding: .utf8)
        print("\n\(report.passed) passed · \(report.failed) failed · \(report.skipped) skipped — \(report.summary)")
        print("Report: \(directory.path)/report.md")
        if report.failed > 0 { throw ExitCode.failure }
    }

    static func data(hex: String) -> Data? {
        var bytes = [UInt8]()
        var it = hex.lowercased().makeIterator()
        while let a = it.next(), let b = it.next() {
            guard let byte = UInt8(String([a, b]), radix: 16) else { return nil }
            bytes.append(byte)
        }
        return bytes.count == 32 ? Data(bytes) : nil
    }
}

struct ClientCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "client",
        abstract: "Run the CLIENT tests: a scenario-mode mock engine judges a client by what it sends.",
        discussion: """
            Each scenario starts a fresh mock engine on loopback and runs the client once, to generate an image from \
            a prompt and save it. By default the client is `mes` (next to this executable). Any other command-line \
            client can be tested with --command, a shell template with {url}, {prompt} and {out}. Exits 0 when the \
            client conforms.
            """)

    @Option(help: "The `mes` executable to test (default: the one beside mes-conformance).") var mes: String?
    @Option(help: "Test another client: a shell command with {url}, {prompt} and {out}.") var command: String?
    @Option(help: "Only these tests, comma-separated (e.g. CLIENT-010,CLIENT-020).") var only: String?
    @Option(name: .shortAndLong, help: "Directory for client-report.json and client-report.md.") var out = "mes-conformance-report"

    func run() async throws {
        let client: ClientUnderTest
        if let command {
            client = .command(command)
        } else {
            let beside = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
                .appendingPathComponent("mes").path
            let path = mes ?? beside
            guard FileManager.default.isExecutableFile(atPath: path) else {
                throw ValidationError("No mes at \(path); pass --mes or --command.")
            }
            client = .mes(path)
        }
        print("Client: \(client.name)")
        let ids = only.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
        let report = await ClientSuite.run(client: client, only: ids) { r in
            print("\(r.status == .fail ? "❌" : "✅") \(r.id)  \(r.title)\(r.detail.map { "\n     \($0)" } ?? "")")
        }
        let directory = URL(fileURLWithPath: (out as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: directory.appendingPathComponent("client-report.json"))
        try report.markdown.write(to: directory.appendingPathComponent("client-report.md"), atomically: true, encoding: .utf8)
        print("\n\(report.passed) passed · \(report.failed) failed — Base 0.1 (client): \(report.conforms ? "conforms" : "does not conform")")
        print("Report: \(directory.path)/client-report.md")
        if !report.conforms { throw ExitCode.failure }
    }
}

struct PersonCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "person", abstract: "Write the Motion tests' video, somebody drawn from shapes waving, as an MP4.")
    @Argument(help: "The file to write, e.g. wave.mp4") var file: String
    func run() async throws { try await Fixtures.person().write(to: URL(fileURLWithPath: (file as NSString).expandingTildeInPath)) }
}

struct ListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list", abstract: "Print the test catalogue as Markdown.")
    func run() { print(Catalogue.markdown, terminator: "") }
}
