import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
@testable import MESCore
@testable import MESEngineKit
@testable import MockEngineCore
import NIOCore
import Testing

// Base §3.2, browsers: an origin on the allowlist gets its preflight answered and every reply marked readable by it;
// any other origin is refused; a request without Origin (a native client) is exactly as before (AB-A-0385).

private let page = "http://127.0.0.1:5185"

extension HTTPField.Name {
    fileprivate static let acao = Self("Access-Control-Allow-Origin")!
    fileprivate static let acam = Self("Access-Control-Allow-Methods")!
    fileprivate static let acah = Self("Access-Control-Allow-Headers")!
    fileprivate static let acma = Self("Access-Control-Max-Age")!
    fileprivate static let aceh = Self("Access-Control-Expose-Headers")!
    fileprivate static let acac = Self("Access-Control-Allow-Credentials")!
    fileprivate static let acrm = Self("Access-Control-Request-Method")!
    fileprivate static let acrh = Self("Access-Control-Request-Headers")!
    fileprivate static let acrpn = Self("Access-Control-Request-Private-Network")!
    fileprivate static let acapn = Self("Access-Control-Allow-Private-Network")!
}

/// Lowercased, comma-split values of a list header.
private func list(_ value: String?) -> Set<String> {
    Set((value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
}

extension TestClientProtocol {
    fileprivate func preflight(_ path: String, origin: String = page, extra: HTTPFields = [:]) async throws -> TestResponse {
        var h = extra
        h[.origin] = origin
        h[.acrm] = "POST"
        h[.acrh] = "mes-version,content-type"
        return try await execute(uri: base + path, method: .options, headers: h)
    }
}

/// A reply to the allowlisted page: readable by it, varying by Origin, with the headers a client reads exposed.
private func expectReadable(_ r: TestResponse, _ what: String) {
    #expect(r.headers[.acao] == page, "\(what): Access-Control-Allow-Origin")
    #expect(list(r.headers[values: .vary].joined(separator: ",")).contains("origin"), "\(what): Vary: Origin")
    let exposed = list(r.headers[.aceh])
    #expect(exposed.isSuperset(of: ["mes-request-id", "mes-version", "location", "etag", "retry-after", "content-range"]),
            "\(what): exposed \(exposed)")
    #expect(r.headers[.acac] == nil, "\(what): never Allow-Credentials")
}

@Suite("Browsers: allowlisted origins, preflight and CORS headers (Base §3.2)")
struct BrowserTests {
    func app(_ origins: Set<String> = [page], tweak: (inout EngineConfiguration) -> Void = { _ in }) async throws
        -> some ApplicationProtocol {
        try await MESEngineServer(engine: MockImageEngine(), configuration: freshConfig {
            $0.allowedOrigins = origins
            tweak(&$0)
        }).makeApplication()
    }

    @Test("A preflight from an allowlisted origin is 204 with the origin, methods, headers, max-age and Vary")
    func preflightAllowed() async throws {
        try await app().test(.live) { client in
            let r = try await client.preflight("/operations")
            #expect(r.status == .noContent)
            #expect(r.body.readableBytes == 0)
            expectReadable(r, "preflight")
            #expect(list(r.headers[.acam]).isSuperset(of: ["get", "post", "delete"]))
            #expect(list(r.headers[.acah]).isSuperset(of: ["mes-version", "content-type", "authorization", "idempotency-key",
                                                         "last-event-id", "if-none-match", "range"]))
            #expect(Int(r.headers[.acma] ?? "") ?? 0 > 0)
            #expect(r.headers[.acapn] == nil, "Private Network only when asked")
            #expect(r.headers[.mesRequestID] != nil)
            // Any MES path, routed or not, and a job path with parameters.
            #expect(try await client.preflight("/jobs/job_nope/outputs/0").status == .noContent)
            #expect(try await client.preflight("/jobs").status == .noContent)
            // A preflight carries no MES-Version; one that did, unsupported, is still answered (the browser sends none).
            #expect(try await client.preflight("/engine", extra: [.mesVersion: "0.1"]).status == .noContent)
        }
    }

    @Test("A preflight from another origin is 403 origin_not_allowed, with no CORS headers; null and * never match")
    func preflightRefused() async throws {
        try await app().test(.live) { client in
            let r = try await client.preflight("/operations", origin: "https://evil.example")
            #expect(r.status == .forbidden)
            #expect(try client.errorCode(r) == "origin_not_allowed")
            #expect(r.headers[.acao] == nil && r.headers[.acam] == nil && r.headers[.vary] == nil)
            // Same scheme and host, another port, is another origin.
            #expect(try await client.preflight("/operations", origin: "http://127.0.0.1:5186").status == .forbidden)
        }
        try await app(["null", "*", page]).test(.live) { client in
            let null = try await client.preflight("/operations", origin: "null")
            #expect(null.status == .forbidden && null.headers[.acao] == nil, "an opaque origin never matches, even listed")
            let star = try await client.preflight("/operations", origin: "*")
            #expect(star.status == .forbidden)
            #expect(try await client.preflight("/operations", origin: "https://evil.example").status == .forbidden,
                    "* in the list is no wildcard")
            #expect(try await client.preflight("/operations").status == .noContent)
        }
        try await app([]).test(.live) { client in
            let r = try await client.preflight("/operations")
            #expect(r.status == .forbidden, "the default list is empty")
        }
    }

    @Test("Private Network Access: asked, the preflight answers Access-Control-Allow-Private-Network: true")
    func privateNetwork() async throws {
        try await app().test(.live) { client in
            let r = try await client.preflight("/operations", extra: [.acrpn: "true"])
            #expect(r.status == .noContent)
            #expect(r.headers[.acapn] == "true")
            let other = try await client.preflight("/operations", origin: "https://evil.example", extra: [.acrpn: "true"])
            #expect(other.status == .forbidden && other.headers[.acapn] == nil)
        }
    }

    @Test("Replies to an allowlisted origin carry the headers: a GET, 304, 201, errors, SSE and an output download")
    func replies() async throws {
        try await app().test(.live) { client in
            let o: HTTPFields = [.origin: page]
            let info = try await client.get("/engine", headers: o)
            #expect(info.status == .ok)
            expectReadable(info, "GET engine")
            let ops = try await client.get("/operations", headers: o)
            expectReadable(ops, "GET operations")
            let notModified = try await client.get("/operations", headers: [.origin: page, .ifNoneMatch: try #require(ops.headers[.eTag])])
            #expect(notModified.status == .notModified)
            expectReadable(notModified, "304")

            let missing = try await client.get("/jobs/job_missing", headers: o)
            #expect(missing.status == .notFound)
            #expect(try client.errorCode(missing) == "not_found")
            expectReadable(missing, "404")
            let version = try await client.get("/engine", headers: [.origin: page, .mesVersion: "9.9"])
            #expect(version.status == .badRequest)
            expectReadable(version, "400 unsupported_version")
            let unrouted = try await client.get("/nope", headers: o)
            #expect(unrouted.status == .notFound)
            expectReadable(unrouted, "an unrouted 404")
            let bad = try await client.post("/jobs", JobRequest(operation: "image.nope"), headers: o)
            #expect(try client.errorCode(bad) == "unknown_operation")
            expectReadable(bad, "a refused job")

            let created = try await client.post("/jobs", JobRequest(operation: "image.generate", inputs: ["prompt": .text("x")],
                                                                    params: ["size": ["width": 16, "height": 16]]), headers: o)
            #expect(created.status == .created && created.headers[.location] != nil)
            expectReadable(created, "201")
            var job = try decode(Job.self, created.body)
            for _ in 0..<20 where [.received, .fetching, .waiting, .running].contains(job.state) {
                job = try decode(Job.self, try await client.get("/jobs/\(job.id)?wait=5", headers: o).body)
            }
            let output = try await client.get("/jobs/\(job.id)/outputs/0", headers: o)
            #expect(output.status == .ok && output.headers[.contentType] == "image/png")
            expectReadable(output, "an output download")
            let ranged = try await client.get("/jobs/\(job.id)/outputs/0", headers: [.origin: page, .range: "bytes=0-7"])
            #expect(ranged.status == .partialContent)
            expectReadable(ranged, "206")
            // Confirmed, the job ends, so its event stream replays and closes.
            expectReadable(try await client.post("/jobs/\(job.id)/confirm", [String: String](), headers: o), "confirm")
            let events = try await client.get("/jobs/\(job.id)/events", headers: o)
            #expect(events.headers[.contentType] == "text/event-stream")
            #expect(String(buffer: events.body).contains("event: job.ended"))
            expectReadable(events, "SSE")
        }
    }

    @Test("Without Origin nothing changes: no Access-Control-* or Vary on any reply; OPTIONS is 404 as before")
    func noOrigin() async throws {
        try await app().test(.live) { client in
            let replies = [try await client.get("/engine"), try await client.get("/jobs/job_missing"),
                           try await client.execute(uri: base + "/operations", method: .options, headers: [.acrm: "POST"])]
            for r in replies {
                #expect(!r.headers.contains { $0.name.canonicalName.hasPrefix("access-control-") })
                #expect(r.headers[.vary] == nil)
                #expect(r.headers[.mesRequestID] != nil && r.headers[.mesVersion] == "0.1")
            }
            #expect(replies[2].status == .notFound)
            #expect(try client.errorCode(replies[2]) == "not_found")
        }
    }

    @Test("setAllowedOrigins changes the list on a running server, with no restart")
    func liveAllowlist() async throws {
        let server = MESEngineServer(engine: MockImageEngine(), configuration: freshConfig())
        #expect(server.allowedOrigins.isEmpty)
        try await server.makeApplication().test(.live) { client in
            #expect(try await client.preflight("/operations").status == .forbidden)
            server.setAllowedOrigins([page])
            #expect(server.allowedOrigins == [page])
            #expect(try await client.preflight("/operations").status == .noContent)
            expectReadable(try await client.get("/engine", headers: [.origin: page]), "after adding")
            server.setAllowedOrigins([])
            let r = try await client.get("/engine", headers: [.origin: page])
            #expect(r.status == .forbidden && r.headers[.acao] == nil)
        }
    }

    @Test("Paired mode: a preflight needs no token; a 401 to an allowlisted origin is readable by it")
    func paired() async throws {
        let op = Operator()
        var config = pairedConfig(operator: op)
        config.allowedOrigins = [page]
        try await withEngine(config) { port in
            let client = TLSClient(port: port)
            let (status, headers) = try await Self.send(client, "OPTIONS", "/operations",
                                                        ["Origin": page, "Access-Control-Request-Method": "POST",
                                                         "Access-Control-Request-Headers": "authorization,mes-version,content-type",
                                                         "Access-Control-Request-Private-Network": "true"])
            #expect(status == 204)
            #expect(headers["access-control-allow-origin"] == page)
            #expect(list(headers["access-control-allow-headers"]).contains("authorization"))
            #expect(headers["access-control-allow-private-network"] == "true")
            let (unauthorized, h401) = try await Self.send(client, "GET", "/operations", ["Origin": page])
            #expect(unauthorized == 401)
            #expect(h401["access-control-allow-origin"] == page && list(h401["vary"]).contains("origin"))
            let (refused, _) = try await Self.send(client, "OPTIONS", "/operations",
                                                   ["Origin": "https://evil.example", "Access-Control-Request-Method": "POST"])
            #expect(refused == 403)
        }
    }

    static func send(_ client: TLSClient, _ method: String, _ path: String, _ headers: [String: String]) async throws
        -> (Int, [String: String]) {
        var request = URLRequest(url: URL(string: client.base + path)!)
        request.httpMethod = method
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let (_, response) = try await client.session.data(for: request)
        let http = response as! HTTPURLResponse
        var out: [String: String] = [:]
        for (k, v) in http.allHeaderFields { out[String(describing: k).lowercased()] = String(describing: v) }
        return (http.statusCode, out)
    }
}
