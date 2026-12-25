import Foundation
import Hummingbird
import HummingbirdTesting
@testable import MESCore
@testable import MESEngineCore
@testable import MESEngineKit
@testable import MockEngineCore
import Testing

// Motion 0.1 in the kit (RFC 0016): MotionProfileRules (400s, gates, limits, the span), the facts the kit reads from a
// clip, person_lost, and the mock motion engine over HTTP.

/// Returns whatever `output` makes, as an engine's motion.
struct FixedMotionEngine: MediaEngine {
    let output: @Sendable (URL) throws -> RunOutput
    func descriptors() async -> [Descriptor] { await MockMotionEngine().descriptors() }
    func run(_ context: RunContext) async throws -> RunOutput { try output(context.outputDirectory) }
}

@Suite("Motion 0.1 in the kit")
struct MotionEngineTests {
    func app(_ engine: some MediaEngine = MockMotionEngine()) async throws -> some ApplicationProtocol {
        try await MESEngineServer(engine: engine, configuration: freshConfig()).makeApplication()
    }

    static func capture(_ clip: Clip = DrawnPeople.clip(), _ params: [String: JSONValue] = [:], model: String? = nil) async throws -> JobRequest {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("motion-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try await Clips.write(clip, to: url)
        return JobRequest(operation: "motion.capture", inputs: ["video": .one(.inline(mediaType: "video/mp4", data: try Data(contentsOf: url)))], params: params, model: model)
    }

    @Test("capture: a .vrma whose facts the kit reads, the contacts, and effective as it ran; the job validates")
    func captures() async throws {
        let video = try await Self.capture()   // before connecting: the engine closes a connection that asks nothing for 10 s
        try await app().test(.live) { client in
            let job = try await client.run(video)
            #expect(job.outcome == .succeeded && job.plan?.model.id == "mock-gem" && job.warnings.isEmpty, "\(job.error?.message ?? "") \(job.warnings)")
            let motion = try #require(job.result?.motions.first)
            #expect(motion.mediaType == "model/gltf-binary" && motion.frames == 45 && motion.fps == 30 && motion.durationSeconds == 1.5 && motion.bones == 22)
            #expect(motion.vertices == nil && motion.faces == nil && job.result?.meshes.isEmpty == true)
            let contacts = try #require(job.result?.contacts)
            #expect(contacts.frames == 45 && contacts.problems.isEmpty)
            let e = job.result?.effective ?? [:]
            #expect(e["start_s"] == 0 && e["end_s"] == 1.5 && e["camera"] == "still" && e["fov_x_deg"] == 53 && e["lost"] == nil)
            #expect(conforms(try await client.get("/jobs/\(job.id)").body, to: "base/job.schema.json").isEmpty)
            let file = try MotionFile(data: Data(buffer: try await client.get("/jobs/\(job.id)/outputs/\(motion.index)").body))
            #expect(file.problems(fingers: false).isEmpty && file.glb.asset["copyright"]?.stringValue?.contains("Built with Mock DINOv3") == true)
        }
    }

    @Test("Rules: 400 for a span or subject that makes no sense, 422 for gates and limits; without a model named the request goes to an offer that takes it")
    func rules() async throws {
        let video = try await Self.capture()
        @Sendable func request(_ params: [String: JSONValue], _ model: String? = nil) -> JobRequest { var r = video; r.params = params; r.model = model; return r }
        try await app().test(.live) { client in
            func code(_ params: [String: JSONValue], _ model: String? = nil) async throws -> String { try client.errorCode(try await client.post("/jobs", request(params, model))) }
            for bad: [String: JSONValue] in [["start_s": 1, "end_s": 1], ["start_s": 1, "end_s": 0.5], ["start_s": -1], ["subject": ["x": 1.5, "y": 0.5]], ["subject": ["x": 0.5]],
                                             ["start_s": 0.5, "subject": ["x": 0.5, "y": 0.5, "time_s": 0.2]], ["end_s": 1, "subject": ["x": 0.5, "y": 0.5, "time_s": 1.2]]] {
                #expect(try await code(bad) == "invalid_request", "\(bad)")
            }
            let open = "mock-mocap-open", subject: JSONValue = ["x": 0.5, "y": 0.45]
            #expect(try await code(["subject": subject], "mock-gem") == "unsupported_parameter")
            #expect(try await code(["camera": "free"], "mock-gem") == "unsupported_parameter")
            #expect(try await code(["fov_x_deg": 50], open) == "unsupported_parameter")
            #expect(try await code(["end_s": 61]) == "out_of_limits")
            #expect(try await code(["end_s": 2.5], open) == "out_of_limits")
            // Unnamed: the offer that takes a subject runs, with its own default camera and finger tracks.
            let job = try await client.run(request(["subject": subject, "start_s": 0.25, "end_s": 1]))
            #expect(job.plan?.model.id == open && job.outcome == .succeeded, "\(job.error?.message ?? "")")
            #expect(job.result?.motions.first?.bones == 52 && job.result?.motions.first?.frames == 18 && job.result?.outputs.count == 1)
            #expect(job.result?.effective["camera"] == "free" && job.result?.effective["start_s"] == 0.25 && job.result?.effective["subject"] == subject)
        }
    }

    @Test("What only the video can tell: past its end, too long whole, nobody there, a cut, others in view, a gap")
    func readsTheVideo() async throws {
        // Every video is made before connecting: on a slow machine that takes longer than an idle connection may last.
        let whole = try await Self.capture()
        @Sendable func with(_ params: [String: JSONValue]) -> JobRequest { var r = whole; r.params = params; return r }
        let tooLong = try await Self.capture(DrawnPeople.clip(seconds: 2.5), model: "mock-mocap-open")
        let empty = try await Self.capture(DrawnPeople.clip(hidden: 0..<99))
        let walksOut = try await Self.capture(DrawnPeople.clip(hidden: 12..<24))
        var cut = DrawnPeople.clip()
        cut.frames.replaceSubrange(18..., with: cut.frames[18...].map { $0.enumerated().map { $0.offset % 4 == 3 ? 255 : $0.element / 3 } })
        let joined = try await Self.capture(cut, model: "mock-mocap-open")
        let company = try await Self.capture(DrawnPeople.clip(width: 480, others: [.init(phase: 0, at: 1, scale: 0.7)]))
        try await app().test(.live) { client in
            func failure(_ r: JobRequest) async throws -> MESError { try #require(try await client.run(r).error) }
            let past = try await failure(with(["end_s": 1.7]))
            #expect(past.code == "out_of_limits" && past.param == "end_s" && past.message.contains("1.50 s long"), "\(past)")
            let long = try await failure(tooLong)
            #expect(long.code == "out_of_limits" && long.param == "video" && long.message.contains("start_s and end_s"), "\(long)")
            let nobody = try await failure(empty)
            #expect(nobody.code == "input_invalid" && nobody.reason == "person_not_found" && nobody.param == "video")
            let corner = try await failure(with(["subject": ["x": 0.02, "y": 0.02]]))
            #expect(corner.reason == "person_not_found" && corner.param == "subject")

            let gap = try await client.run(walksOut)
            #expect(gap.warnings.map(\.code) == ["person_lost"] && gap.result?.motions.first?.frames == 45, "\(gap.warnings)")
            #expect(gap.result?.personLost.count == 1 && abs((gap.result?.personLost[0].start ?? 0) - 0.5) < 0.04 && abs((gap.result?.personLost[0].end ?? 0) - 1) < 0.04, "\(gap.result?.personLost ?? [])")
            let two = try await client.run(joined)
            #expect(two.warnings.contains { $0.code == "cut_found" }, "\(two.warnings)")
            let others = try await client.run(company)
            #expect(others.warnings.map(\.code) == ["several_people"], "\(others.warnings)")
        }
    }

    @Test("An engine's file that isn't a VRM Animation is engine_error; its own person_lost warning isn't doubled")
    func finish() async throws {
        let video = try await Self.capture()
        let broken = FixedMotionEngine { dir in
            let url = dir.appendingPathComponent("m.vrma")
            try MockMeshEngine.sphereGLB(faces: 80).write(to: url)
            return RunOutput(outputs: [.motion(url)])
        }
        try await app(broken).test(.live) { client in
            let job = try await client.run(video)
            #expect(job.error?.code == "engine_error", "\(job.outcome?.rawValue ?? "") \(job.error?.message ?? "")")
        }
        let warned = FixedMotionEngine { dir in
            let url = dir.appendingPathComponent("m.vrma"), still = Array(repeating: [0.0, 0, 0, 1], count: 4)
            try MotionFile.file(name: "x", bones: [.init("hips", parent: nil, offset: [0, 1, 0], turns: still)], hips: still.map { _ in [0, 1, 0] }, fps: 25, model: "x").data().write(to: url)
            return RunOutput(outputs: [.motion(url)], effective: ["lost": [["start_s": 0, "end_s": 0.1]]], warnings: [Warning(code: "person_lost", message: "Mine.")])
        }
        try await app(warned).test(.live) { client in
            let job = try await client.run(video)
            #expect(job.warnings.map(\.message) == ["Mine."] && job.result?.motions.first?.fps == 25 && job.result?.motions.first?.bones == 1)
        }
    }

    @Test("The span an engine reads: whole, given, and never shortened to fit")
    func span() async throws {
        let d = try #require(await MockMotionEngine().descriptors().first)
        let (gem, open) = (MockMotionEngine.models[0], MockMotionEngine.models[1])
        func span(_ p: [String: JSONValue], _ m: ModelOffer, _ video: Double) -> MotionSpan? { try? MotionProfileRules.span(p, videoSeconds: video, model: m, descriptor: d) }
        #expect(span([:], gem, 60) == .init(start: 0, end: 60) && span([:], gem, 61) == nil && span(["start_s": 5], gem, 61) == .init(start: 5, end: 61))
        #expect(span(["start_s": 58, "end_s": 60], open, 61) == .init(start: 58, end: 60) && span(["start_s": 57], open, 61) == nil)
        #expect(span(["end_s": 10.03], gem, 10) == .init(start: 0, end: 10) && span(["end_s": 10.2], gem, 10) == nil && span(["start_s": 10], gem, 10) == nil)
        #expect(span(["subject": ["x": 0, "y": 0, "time_s": 11]], gem, 10) == nil)
    }
}
