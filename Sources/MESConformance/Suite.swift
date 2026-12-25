import Foundation
import MESClientKit
import MESCore

/// One conformance test: an id from the catalogue, what it checks, where the spec says so, when it applies, and the
/// check itself (which throws a `Failure` to fail).
public struct ConformanceTest: Sendable {
    public let id: String
    public let title: String
    public let spec: String
    /// Nil when the test applies to this engine; otherwise why it's skipped (a feature not claimed, an operation not
    /// offered, a mode).
    let applies: @Sendable (Probe) -> String?
    let run: @Sendable (Probe) async throws -> Note?

    init(_ id: String, _ title: String, spec: String, applies: @escaping @Sendable (Probe) -> String? = { _ in nil },
         run: @escaping @Sendable (Probe) async throws -> Note?) {
        self.id = id; self.title = title; self.spec = spec; self.applies = applies; self.run = run
    }
}

/// A passing test's remark: something conformant but worth a reader's attention.
public struct Note: Sendable { public let text: String; public init(_ text: String) { self.text = text } }

/// Everything a test may use: the wire, what the engine said about itself, and helpers for jobs and media.
public final class Probe: @unchecked Sendable {
    public let wire: Wire
    public let info: EngineInfo
    public let operations: [Descriptor]
    public let schemas = Schemas()
    public let options: Options
    let infoBody: Data
    /// The video fixture (`Fixtures.mp4()`), made at connect when an operation takes video.
    public internal(set) var clip: Data?
    /// The mesh fixture (`Fixtures.glb()`, a 1,280-face textured sphere), made at connect when an operation takes a mesh.
    public internal(set) var meshFixture: Data?
    /// The body fixture (`Fixtures.body()`, a small VRM 1.0 figure), made at connect when `mesh.generate_part` is offered.
    public internal(set) var bodyFixture: Data?
    /// The person fixture (`Fixtures.person()`, somebody drawn waving), made at connect when the Motion profile is offered.
    public internal(set) var personFixture: Data?

    public struct Options: Sendable {
        /// Observe output expiry (BASE-071) when the engine's outputs TTL is at most this many seconds.
        public var maxTTLWait: Int = 30
        /// Pairing credentials were obtained by the suite, so BASE-090 can check them (and unpair at the end).
        public var pairing: PairingRun?
        /// This machine's address as the engine sees it, for grants (BASE-040). Loopback engines need none.
        public var grantHost: String?
        /// How long `run` and `settle` wait for a job to leave the active states. A slow but correct model may need more.
        public var jobTimeout: TimeInterval = 180
        /// A browser origin on the engine's allowlist, for BASE-007. Without one BASE-007 is skipped: the suite can't
        /// know an engine's list.
        public var allowedOrigin: String?
        public init() {}
    }

    /// What the suite saw while pairing (Base §5), checked by BASE-090.
    public struct PairingRun: Sendable {
        public var pairingID: String
        public var token: String
        public init(pairingID: String, token: String) { self.pairingID = pairingID; self.token = token }
    }

    init(wire: Wire, info: EngineInfo, infoBody: Data, operations: [Descriptor], options: Options) {
        self.wire = wire; self.info = info; self.infoBody = infoBody; self.operations = operations; self.options = options
    }

    /// Connects: reads the handshake and the descriptors (both re-checked by BASE-001 and BASE-010).
    public static func connect(_ wire: Wire, options: Options = Options()) async throws -> Probe {
        let reply = try await wire.send("GET", "engine")
        guard reply.status == 200 else { throw Failure("GET engine answered \(reply.status); can't start.") }
        let info = try reply.decode(EngineInfo.self)
        let ops = try await wire.send("GET", "operations")
        guard ops.status == 200 else {
            throw Failure("GET operations answered \(ops.status)\(ops.status == 401 ? ": a paired engine needs --token and --pin, --paired-state, or --pair" : "").")
        }
        let probe = Probe(wire: wire, info: info, infoBody: reply.body, operations: try ops.decode(OperationsList.self).operations,
                          options: options)
        let descriptors = probe.operations
        wire.jobDefaults = { request in
            guard let d = descriptors.first(where: { $0.operation == request.operation }) else { return request }
            var request = request
            request.policy = Probe.acceptance(d, request.policy)
            return request
        }
        if probe.operations.contains(where: { $0.inputs.contains { $0.kind == .video } }) { probe.clip = try await Fixtures.mp4() }
        if probe.operations.contains(where: { $0.inputs.contains { $0.kind == .mesh } }) { probe.meshFixture = try Fixtures.glb() }
        if probe.descriptor(Probe.generatePart) != nil { probe.bodyFixture = try Fixtures.body() }
        if probe.operations.contains(where: { $0.profile == MotionProfile.id }) { probe.personFixture = try await Fixtures.person() }
        return probe
    }

    public func has(_ feature: Feature) -> Bool { info.features.contains(feature) }
    public func descriptor(_ operation: String) -> Descriptor? { operations.first { $0.operation == operation } }
    public var isLoopback: Bool { ["127.0.0.1", "localhost", "::1", "[::1]"].contains(wire.baseURL.host ?? "") }

    // MARK: - Requests

    static let generatePart = "mesh.generate_part"

    /// A minimal valid request for `d`: text for every text input (an Audio or Video operation's required ones only, and
    /// never describe's question),
    /// the fixture image, mask, audio or video clip (for a Motion operation, a drawn person waving) for required media inputs, the parameters its profile requires, and
    /// the acceptance of every licence its users must accept (Base §10.2 rule 4). Nil when it needs something the suite
    /// can't make (a required data input). A part (Mesh §3.3) gets the cut-out ball, which every offer takes, the body
    /// fixture, and the ball's box where an offer the engine may choose takes one. `audio.separate` gets a description
    /// where the offers it can run on separate only by one, and an operation whose every offer is `named_only` names the
    /// first (AB-A-0273).
    public func minimalRequest(_ d: Descriptor, image: Data = Fixtures.png(), mask: Data = Fixtures.mask()) -> JobRequest? {
        var inputs: [String: RequestInput] = [:]
        let part = d.operation == Self.generatePart
        let image = part ? Fixtures.ball(transparent: true) : image
        for spec in d.inputs {
            switch spec.kind {
            // describe's question turns the caption into an answer (Image §3.5): a minimal request asks for the caption.
            case .text where d.operation == ImageProfile.describe && spec.name == ImageProfile.Input.question: continue
            case .text where spec.required || ![AudioProfile.id, VideoProfile.id].contains(d.profile):
                inputs[spec.name] = .text("a lighthouse on a cliff at dusk")
            case .text: continue
            case .audio where spec.required: inputs[spec.name] = .one(.inline(mediaType: "audio/wav", data: Fixtures.wav()))
            case .image where spec.required: inputs[spec.name] = .one(.inline(mediaType: "image/png", data: image))
            case .mask where spec.required: inputs[spec.name] = .one(.inline(mediaType: "image/png", data: mask))
            case .video where spec.required:
                guard let clip = d.profile == MotionProfile.id ? personFixture : clip else { return nil }
                inputs[spec.name] = .one(.inline(mediaType: "video/mp4", data: clip))
            case .mesh where spec.required:
                guard let fixture = part && spec.name == MeshProfile.Input.body ? bodyFixture : meshFixture else { return nil }
                inputs[spec.name] = .one(.inline(mediaType: MeshProfile.mediaType, data: fixture))
            default: if spec.required { return nil }
            }
        }
        var params: [String: JSONValue]?
        if d.operation == "video.upscale" { params = [VideoProfile.Param.content: "live_action"] }
        if d.profile == MotionProfile.id { params = MotionTests.fitting(d.models.filter { $0.namedOnly != true }, d) }
        if d.operation == "video.retake" { params = [VideoProfile.Param.start: 0.25, VideoProfile.Param.end: 0.5] }
        if part, d.models.contains(where: { $0.namedOnly != true && $0.supports(MeshProfile.SupportsKey.subjectBox) != nil }) {
            params = [MeshProfile.Param.subjectBox: Fixtures.ballBox.json]
        }
        // Audio §3.6 (RFC 0008): offers that separate only by description need one (AB-A-0273).
        let reachable = d.models.contains { $0.namedOnly != true } ? d.models.filter { $0.namedOnly != true } : d.models
        if d.operation == "audio.separate", let describe = Self.describe(for: reachable) { params = [AudioProfile.Param.describe: .string(describe)] }
        // An operation whose every offer is named_only runs only when one is named (Base §6 rule 2): name the first, at a
        // tier it serves.
        var model: String?
        if let only = d.models.first, d.models.allSatisfy({ $0.namedOnly == true }) {
            model = only.id
            if !only.qualityTiers.contains(.standard), let tier = only.qualityTiers.first, d.params["properties"]?["quality"] != nil {
                params = (params ?? [:]).merging(["quality": .string(tier.rawValue)]) { $1 }
            }
        }
        return JobRequest(operation: d.operation, inputs: inputs, params: params, model: model, policy: Self.acceptance(d))
    }

    /// The description an `audio.separate` request needs to run on `offers` (Audio §3.6): "speech" when none of them makes
    /// a labelled stem a bare request could ask for and one separates by description; nil when a bare request runs.
    static func describe(for offers: [ModelOffer]) -> String? {
        func stems(_ m: ModelOffer) -> [String] { m.supports(AudioProfile.SupportsKey.stems)?.arrayValue?.compactMap(\.stringValue) ?? [] }
        let labelled = offers.contains { m in stems(m).contains { !AudioProfile.describedStems.contains($0) && $0 != "speaker" } }
        let described = offers.contains { $0.supports(AudioProfile.SupportsKey.describedTarget)?.boolValue == true }
        return !labelled && described ? "speech" : nil
    }

    /// A policy that accepts every licence of `d`'s offers and adapters whose users must accept it (Base §10.2 rule 4): the
    /// suite is a client whose user accepted them. Nil when none needs it.
    public static func acceptance(_ d: Descriptor, _ base: Policy? = nil) -> Policy? {
        let licences = d.models.flatMap { [$0.license] + ($0.adapters ?? []).map(\.license) }
        let ids = Array(Set(licences.filter(\.needsUserAcceptance).map(\.spdx))).sorted()
        guard !ids.isEmpty else { return base }
        var policy = base ?? Policy()
        policy.accepted = Array(Set((policy.accepted ?? []) + ids)).sorted()
        return policy
    }

    /// The operation Base's upload, grant and asset tests send a picture to, its image input, and the picture: the opaque
    /// gradient, or for a part the cut-out ball, which every part offer takes (Mesh §3.3). A part is used only when
    /// nothing else takes an image.
    public var imageCarrier: (descriptor: Descriptor, input: String, image: Data)? {
        let takers = operations.filter { d in d.inputs.contains { $0.kind == .image && $0.required } && minimalRequest(d) != nil }
        guard let d = takers.first(where: { $0.operation != Self.generatePart }) ?? takers.first,
              let input = d.inputs.first(where: { $0.kind == .image && $0.required }) else { return nil }
        return (d, input.name, d.operation == Self.generatePart ? Fixtures.ball(transparent: true) : Fixtures.png())
    }

    /// The operation Base tests use: one the suite can drive whose first output is media, preferring text-only inputs.
    public var baseOperation: (Descriptor, JobRequest)? {
        let candidates = operations.compactMap { d in minimalRequest(d).map { (d, $0) } }
            .filter { d, _ in d.outputs.first.map { $0.kind != .data } ?? false }
        return candidates.first { d, _ in d.inputs.allSatisfy { $0.kind == .text || !$0.required } } ?? candidates.first
    }

    /// Submits (expecting 201) and long-polls until the job leaves the active states.
    public func run(_ request: JobRequest, timeout: TimeInterval? = nil, idempotencyKey: String? = nil) async throws -> Job {
        var headers: [String: String] = [:]
        if let idempotencyKey { headers["Idempotency-Key"] = idempotencyKey }
        let reply = try await wire.json("POST", "jobs", request, headers: headers)
        try expect(reply, 201, "POST jobs (\(request.operation))", schemas: schemas)
        return try await settle(try reply.decode(Job.self), timeout: timeout)
    }

    /// Long-polls until the job leaves the active states, or `timeout` (default `options.jobTimeout`) passes. A job that
    /// runs out of time is released, so the tests after it don't queue behind it.
    public func settle(_ job: Job, timeout: TimeInterval? = nil) async throws -> Job {
        var current = job
        let timeout = timeout ?? options.jobTimeout
        let deadline = Date().addingTimeInterval(timeout)
        while [.received, .fetching, .waiting, .running].contains(current.state) {
            if Date() >= deadline {
                _ = try? await wire.send("DELETE", "jobs/\(job.id)")
                throw Failure("\(job.id) was still \(current.state.rawValue) after \(Int(timeout)) s (released; --job-timeout waits longer).")
            }
            let wait = min(10, max(1, Int(deadline.timeIntervalSinceNow.rounded(.up))))
            let reply = try await wire.send("GET", "jobs/\(job.id)?wait=\(wait)", timeout: 40)
            try expect(reply, 200, "GET jobs/\(job.id)", schemas: schemas)
            current = try reply.decode(Job.self)
        }
        return current
    }

    /// Runs and requires success, returning the held job.
    public func succeed(_ request: JobRequest) async throws -> Job {
        let job = try await run(request)
        try check(job.state == .holding && job.outcome == .succeeded,
                  "\(request.operation) didn't succeed: \(job.state.rawValue) \(job.outcome?.rawValue ?? "") \(job.error.map { "\($0.code): \($0.message)" } ?? "")")
        return job
    }

    public func output(_ job: Job, _ index: Int = 0) async throws -> (Output, Data) {
        guard let output = job.result?.outputs.first(where: { $0.index == index }) else { throw Failure("\(job.id) has no output \(index).") }
        let reply = try await wire.send("GET", "jobs/\(job.id)/outputs/\(index)")
        try expect(reply, 200, "GET output \(index) of \(job.id)", schemas: schemas)
        return (output, reply.body)
    }

    public func confirm(_ job: Job) async {
        _ = try? await wire.send("POST", "jobs/\(job.id)/confirm")
    }
}

// MARK: - Running and reporting

public struct TestResult: Codable, Sendable {
    public enum Status: String, Codable, Sendable { case pass, fail, skip }
    public var id: String
    public var title: String
    public var spec: String
    public var status: Status
    public var detail: String?
    public var milliseconds: Int
}

public struct ConformanceReport: Codable, Sendable {
    public var suite = "MES conformance \(Catalogue.version)"
    public var engine: EngineSummary
    public var startedAt: Date
    public var results: [TestResult]

    public struct EngineSummary: Codable, Sendable {
        public var id: String
        public var name: String
        public var implementation: String
        public var url: String
        public var auth: String
        public var features: [String]
        public var profiles: [String]
    }

    public var passed: Int { results.filter { $0.status == .pass }.count }
    public var failed: Int { results.filter { $0.status == .fail }.count }
    public var skipped: Int { results.filter { $0.status == .skip }.count }
    /// Base 0.1 conformance: no failing BASE test (skips are features the engine doesn't claim).
    public var conformsToBase: Bool { !results.contains { $0.id.hasPrefix("BASE") && $0.status == .fail } }
    /// Image 0.1 conformance for the operations offered.
    public var conformsToImage: Bool? { conforms("IMAGE") }
    /// Audio 0.1 conformance for the operations offered.
    public var conformsToAudio: Bool? { conforms("AUDIO") }
    /// Video 0.1 conformance for the operations offered.
    public var conformsToVideo: Bool? { conforms("VIDEO") }
    /// Mesh 0.1 conformance for the operations offered.
    public var conformsToMesh: Bool? { conforms("MESH") }
    /// Motion 0.1 conformance for the operations offered.
    public var conformsToMotion: Bool? { conforms("MOTION") }

    func conforms(_ prefix: String) -> Bool? {
        let tests = results.filter { $0.id.hasPrefix(prefix) }
        guard tests.contains(where: { $0.status != .skip }) else { return nil }
        return !tests.contains { $0.status == .fail }
    }

    /// One line: Base, and each profile tested.
    public var summary: String {
        "Base 0.1: \(conformsToBase ? "conforms" : "does not conform")"
            + (conformsToImage.map { ", Image 0.1: \($0 ? "conforms" : "does not conform")" } ?? "")
            + (conformsToAudio.map { ", Audio 0.1: \($0 ? "conforms" : "does not conform")" } ?? "")
            + (conformsToVideo.map { ", Video 0.1: \($0 ? "conforms" : "does not conform")" } ?? "")
            + (conformsToMesh.map { ", Mesh 0.1: \($0 ? "conforms" : "does not conform")" } ?? "")
            + (conformsToMotion.map { ", Motion 0.1: \($0 ? "conforms" : "does not conform")" } ?? "")
    }
}

public enum ConformanceRunner {
    /// Runs `tests` (default: the whole catalogue) in catalogue order and reports.
    public static func run(_ probe: Probe, only: Set<String>? = nil,
                           progress: @Sendable (TestResult) -> Void = { _ in }) async -> ConformanceReport {
        let started = Date()
        var results: [TestResult] = []
        for test in Catalogue.all where only?.contains(test.id) ?? true {
            let t0 = Date()
            var result = TestResult(id: test.id, title: test.title, spec: test.spec, status: .pass, detail: nil, milliseconds: 0)
            if let reason = test.applies(probe) {
                result.status = .skip
                result.detail = reason
            } else {
                do {
                    result.detail = try await test.run(probe)?.text
                } catch {
                    result.status = .fail
                    result.detail = "\(error)"
                }
            }
            result.milliseconds = Int(Date().timeIntervalSince(t0) * 1000)
            progress(result)
            results.append(result)
        }
        let info = probe.info
        return ConformanceReport(
            engine: .init(id: info.id, name: info.name, implementation: "\(info.implementation.name) \(info.implementation.version)",
                          url: probe.wire.baseURL.absoluteString, auth: info.auth.rawValue, features: info.features.map(\.rawValue),
                          profiles: info.profiles.map { "\($0.id) \($0.versions.joined(separator: "/"))" }),
            startedAt: started, results: results)
    }
}

extension ConformanceReport {
    /// The report as Markdown, for people.
    public var markdown: String {
        var lines = [
            "# MES conformance report", "",
            "| | |", "|---|---|",
            "| **Engine** | \(engine.name) (`\(engine.id)`) · \(engine.implementation) |",
            "| **URL** | \(engine.url) · \(engine.auth) |",
            "| **Profiles** | \(engine.profiles.joined(separator: ", ")) |",
            "| **Features** | \(engine.features.joined(separator: ", ")) |",
            "| **Suite** | \(suite) · \(MESJSON.timestamp(startedAt)) |",
            "| **Result** | \(passed) passed · \(failed) failed · \(skipped) skipped |",
            "| **Base 0.1** | \(conformsToBase ? "✅ conforms" : "❌ does not conform") |",
        ]
        if let image = conformsToImage { lines.append("| **Image 0.1** | \(image ? "✅ conforms for the operations offered" : "❌ does not conform") |") }
        if let audio = conformsToAudio { lines.append("| **Audio 0.1** | \(audio ? "✅ conforms for the operations offered" : "❌ does not conform") |") }
        if let video = conformsToVideo { lines.append("| **Video 0.1** | \(video ? "✅ conforms for the operations offered" : "❌ does not conform") |") }
        if let mesh = conformsToMesh { lines.append("| **Mesh 0.1** | \(mesh ? "✅ conforms for the operations offered" : "❌ does not conform") |") }
        if let motion = conformsToMotion { lines.append("| **Motion 0.1** | \(motion ? "✅ conforms for the operations offered" : "❌ does not conform") |") }
        lines += ["", "| Test | Checks | Spec | Result |", "|---|---|---|---|"]
        for r in results {
            let mark = switch r.status { case .pass: "✅ pass"; case .fail: "❌ **fail**"; case .skip: "➖ skip" }
            let detail = r.detail.map { ": " + $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") } ?? ""
            lines.append("| \(r.id) | \(r.title) | \(r.spec) | \(mark)\(detail) |")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension Probe {
    /// Pairs as `mes-conformance` (Base §5), waiting for the engine's operator, and returns a wire carrying the token
    /// and pinned certificate, plus what BASE-090 checks. `showCode` gets the code to display.
    public static func pair(baseURL: URL, attempts: Int = 10, showCode: @Sendable (String) -> Void = { _ in })
        async throws -> (Wire, PairingRun) {
        let pairing = try await Pairing.begin(baseURL: baseURL, identity: .generate(name: "mes-conformance"))
        showCode(pairing.code)
        for _ in 0..<attempts {
            if case .approved(let engine) = try await pairing.confirm(wait: 30) {
                return (Wire(baseURL: baseURL, token: engine.token, pinned: pairing.engineFingerprint),
                        PairingRun(pairingID: pairing.pairingID, token: engine.token))
            }
        }
        throw Failure("The pairing wasn't approved.")
    }
}
