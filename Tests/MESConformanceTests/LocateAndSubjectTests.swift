import Foundation
@testable import MESConformance
import MESCore
@testable import MESEngineCore
import MESEngineKit
@testable import MockEngineCore
import Testing

// RFC 0010 (image.locate) and RFC 0011 (a subject on image.matte) in the kit and the suite, against the mock over HTTP;
// engines that get them wrong failing the tests that say so; and the two requests the suite built wrongly (AB-A-0280:
// IMAGE-007 on a part; AB-A-0273: a described-only separator, and an operation whose every offer is named_only).

/// A locate engine that answers with the whole picture whatever is in it: IMAGE-018 must catch it.
struct WholeFrameLocator: MediaEngine {
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor(ImageProfile.locate)] }
    func run(_ context: RunContext) async throws -> RunOutput {
        RunOutput(outputs: [.data([["x": 0, "y": 0, "width": 1, "height": 1, "score": 0.5]], name: "boxes")], seed: context.param("seed")?.intValue)
    }
}

/// A locate engine that returns what its model gave, as it gave it: boxes past the edges, out of order, more than asked.
/// The kit serves them inside the image, best first, at most count.
struct RawLocator: MediaEngine {
    var boxes: JSONValue = [
        ["x": 0.5, "y": 0.5, "width": 0.2, "height": 0.2, "score": 0.2],
        ["x": 0.8, "y": 0.1, "width": 0.5, "height": 0.5, "score": 0.9],
        ["x": 1.5, "y": 0.1, "width": 0.2, "height": 0.2, "score": 0.95],
        ["x": 0.1, "y": 0.1, "width": 0.2, "height": 0.2, "score": 0.6],
    ]
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor(ImageProfile.locate)] }
    func run(_ context: RunContext) async throws -> RunOutput { RunOutput(outputs: [.data(boxes, name: "boxes")]) }
}

/// A matte engine that takes a subject and ignores it: IMAGE-020 must catch it.
struct SubjectIgnoringEngine: MediaEngine {
    let mock = MockImageEngine()
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor(ImageProfile.matte)] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var params = context.params
        let subject = params.removeValue(forKey: ImageProfile.Param.subject)
        let plain = RunContext(jobID: context.jobID, operation: context.operation, descriptor: context.descriptor, model: context.model,
                               adapters: context.adapters, quality: context.quality, params: params, extensions: context.extensions,
                               inputs: context.inputs, policy: context.policy, outputDirectory: context.outputDirectory, reporter: context.reporter)
        var output = try await mock.run(plain)
        if let subject { output.effective[ImageProfile.Param.subject] = subject }
        return output
    }
}

/// A server whose one operation is `audio.separate` by description, on a model that is `named_only` and whose users
/// must accept its licence: SAM-Audio alone on a server (AB-A-0273).
struct DescribedOnlySeparator: MediaEngine {
    let mock = MockAudioEngine()
    static let license = License(spdx: "LicenseRef-Mock-SAM", commercialUse: .yes, notice: "A stand-in for a licence its users accept.",
                                 userAcceptRequired: true)
    func descriptors() async -> [Descriptor] {
        var d = MockAudioEngine.descriptor("audio.separate")
        d.models = d.models.filter { $0.id == "mock-separator-described" }.map { m in
            var m = m
            m.license = Self.license
            m.namedOnly = true
            m.isDefault = nil
            return m
        }
        d.outputs = d.outputs.filter { AudioProfile.describedStems.contains($0.name) }
        return [d]
    }
    func validate(_ request: JobRequest, descriptor: Descriptor) throws { try mock.validate(request, descriptor: descriptor) }
    func run(_ context: RunContext) async throws -> RunOutput { try await mock.run(context) }
}

@Suite("RFC 0010 and RFC 0011: image.locate, and a subject on image.matte", .serialized)
struct LocateAndSubjectTests {
    static let image = Set((1...21).map { String(format: "IMAGE-%03d", $0) })
    static let new: Set<String> = ["IMAGE-017", "IMAGE-018", "IMAGE-019", "IMAGE-020", "IMAGE-021"]
    func wire(_ port: Int) -> Wire { Wire(baseURL: URL(string: "http://127.0.0.1:\(port)/mes/v0")!) }
    func picture(_ data: Data) -> RequestInput { .one(.inline(mediaType: "image/png", data: data)) }

    @Test("The mock passes IMAGE-017 to IMAGE-021, with both offers of each operation")
    func mockPasses() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: Self.new)
            #expect(report.failed == 0, "\(failures(report))")
            #expect(report.results.filter { $0.status != .pass }.isEmpty && report.results.count == 5)
            let notes = Dictionary(uniqueKeysWithValues: report.results.map { ($0.id, $0.detail ?? "") })
            #expect(notes["IMAGE-017"] == "boxes returned: two balls: 2; two balls, count 1: 1; a blank picture: 0.")
            #expect(notes["IMAGE-018"] == "mock: IoU 0.99; mock-pointer: IoU 0.99.", "\(notes["IMAGE-018"] ?? "")")
            #expect(notes["IMAGE-019"] == "")
            #expect(notes["IMAGE-020"] == "ran: mock box, mock points.")
            #expect(notes["IMAGE-021"] == "")
        }
    }

    @Test("locate over HTTP: boxes best first with labels and scores, count and max_count, the pointer's one unscored box, nothing_found")
    func locate() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let w = wire(port)
            func submit(_ image: Data, count: Int? = nil, model: String? = nil, seed: Int? = nil) async throws -> Wire.Reply {
                var params: [String: JSONValue] = [:]
                if let count { params["count"] = .number(Double(count)) }
                if let seed { params["seed"] = .number(Double(seed)) }
                return try await w.json("POST", "jobs", JobRequest(operation: "image.locate", inputs: ["image": picture(image), "prompt": .text(" the balls ")],
                                                                    params: params.isEmpty ? nil : params, model: model))
            }
            func held(_ reply: Wire.Reply) async throws -> Job { try await w.send("GET", "jobs/\(try reply.decode(Job.self).id)?wait=10").decode(Job.self) }

            // Two balls, room for both: the red one first (the first found of two the same size), each tightly boxed.
            let two = try await held(try await submit(Fixtures.twoBalls(), count: 4, seed: 9))
            let boxes = try #require(two.result?.boxes)
            #expect(boxes.count == 2 && two.plan?.model.id == "mock" && two.result?.effective["count"] == 4)
            #expect(boxes.allSatisfy { $0.label == "the balls" && $0.score == 0.5 })
            #expect(boxes[0].box.overlap(SubjectBox(x: 24.0 / 256, y: 24.0 / 128, width: 80.0 / 256, height: 80.0 / 128)) > 0.95)
            #expect(boxes[1].box.overlap(SubjectBox(x: 152.0 / 256, y: 24.0 / 128, width: 80.0 / 256, height: 80.0 / 128)) > 0.95)
            #expect(two.result?.outputs.map(\.name) == ["boxes"] && two.result?.outputs.first?.kind == .data)
            #expect(two.result?.provenance.seed == 9 && two.warnings.isEmpty)

            // No count is one box.
            let one = try await held(try await submit(Fixtures.twoBalls()))
            #expect(one.result?.boxes?.count == 1 && one.result?.effective["count"] == 1)

            // The pointer: one box, no score, and a seed it doesn't use.
            let pointed = try await held(try await submit(Fixtures.ball(), model: "mock-pointer", seed: 3))
            #expect(pointed.result?.boxes?.count == 1 && pointed.result?.boxes?.first?.score == nil)
            #expect(pointed.warnings.map(\.code) == [BaseWarningCode.seedIgnored] && pointed.result?.provenance.seed == nil)

            // Nothing to find: an empty list, a success, and the warning.
            let none = try await held(try await submit(Fixtures.blank(), count: 2))
            #expect(none.outcome == .succeeded && none.result?.boxes == [])
            #expect(none.warnings.map(\.code) == ["nothing_found"] && none.warnings.first?.param == "prompt")

            // Limits: above the operation's, and above a named offer's.
            let over = try await submit(Fixtures.ball(), count: 9)
            #expect(over.status == 422 && over.errorCode == "out_of_limits" && over.json?["error"]?["param"] == "count")
            let pointerOver = try await submit(Fixtures.ball(), count: 2, model: "mock-pointer")
            #expect(pointerOver.status == 422 && pointerOver.errorCode == "out_of_limits" && pointerOver.json?["error"]?["param"] == "count")
            // No prompt is a missing required input.
            let silent = try await w.json("POST", "jobs", JobRequest(operation: "image.locate", inputs: ["image": picture(Fixtures.ball())]))
            #expect(silent.status == 400 && silent.errorCode == "invalid_request" && silent.json?["error"]?["param"] == "prompt")
        }
    }

    @Test("The kit serves a locate's boxes inside the image, best first, at most count; a value that isn't boxes is the engine's error")
    func kitServesBoxes() async throws {
        try await serve(mockConfig(), engine: RawLocator()) { port in
            let w = wire(port)
            let request = JobRequest(operation: "image.locate", inputs: ["image": picture(Fixtures.ball()), "prompt": .text("anything")], params: ["count": 2])
            let job = try await w.send("GET", "jobs/\(try (try await w.json("POST", "jobs", request)).decode(Job.self).id)?wait=10").decode(Job.self)
            let boxes = try #require(job.result?.boxes)
            // The one outside is dropped, the one past the edge is cut to it, the best two of the rest stay.
            #expect(boxes.map(\.score) == [0.9, 0.6] && boxes.allSatisfy { $0.box.problem == nil })
            #expect(abs(boxes[0].box.width - 0.2) < 1e-9 && job.warnings.isEmpty)
        }
        try await serve(mockConfig(), engine: RawLocator(boxes: ["found": true])) { port in
            let w = wire(port)
            let request = JobRequest(operation: "image.locate", inputs: ["image": picture(Fixtures.ball()), "prompt": .text("anything")])
            let job = try await w.send("GET", "jobs/\(try (try await w.json("POST", "jobs", request)).decode(Job.self).id)?wait=10").decode(Job.self)
            #expect(job.outcome == .failed && job.error?.code == "engine_error")
        }
    }

    @Test("An engine that boxes the whole picture fails IMAGE-018 alone")
    func catchesAWholeFrame() async throws {
        try await serve(mockConfig(), engine: WholeFrameLocator()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: Self.image)
            #expect(Set(report.results.filter { $0.status == .fail }.map(\.id)) == ["IMAGE-018"], "\(failures(report))")
            #expect(report.results.first { $0.id == "IMAGE-018" }?.detail?.contains("under 0.5") == true)
        }
    }

    @Test("matte with a subject over HTTP: the box and the points keep one ball, the plan routes to the offer that takes it, the helper is named, refusals")
    func subject() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let w = wire(port), probe = try await Probe.connect(w)
            func submit(_ subject: JSONValue?, model: String? = nil) async throws -> Wire.Reply {
                try await w.json("POST", "jobs", JobRequest(operation: "image.matte", inputs: ["image": picture(Fixtures.twoBalls())],
                                                            params: subject.map { ["subject": $0] }, model: model))
            }
            func held(_ reply: Wire.Reply) async throws -> Job { try await w.send("GET", "jobs/\(try reply.decode(Job.self).id)?wait=10").decode(Job.self) }
            func levels(_ job: Job) async throws -> (left: Double, right: Double) {
                let mask = try DecodedImage(try await probe.output(job, 0).1)
                return (mask.mean(channel: 0, in: Fixtures.leftBallCore), mask.mean(channel: 0, in: Fixtures.rightBallCore))
            }

            // Without a subject: both balls, no helper, nothing in effective.
            let whole = try await held(try await submit(nil))
            let both = try await levels(whole)
            #expect(both.left == 255 && both.right == 255 && whole.result?.provenance.helpers == nil && whole.result?.effective["subject"] == nil)

            // A box around the left ball, no model named: the offer that takes a subject, the left ball alone.
            let boxed = try await held(try await submit(["box": Fixtures.leftBallBox.json]))
            let left = try await levels(boxed)
            #expect(left.left == 255 && left.right == 0 && boxed.plan?.model.id == "mock")
            #expect(ImageSubject(boxed.result?.effective["subject"]) == .box(Fixtures.leftBallBox))
            #expect(boxed.result?.provenance.helpers?.map(\.role) == ["subject"] && boxed.result?.provenance.helpers?.first?.id == "mock-segmenter")

            // Points: on the right ball and off the left one keeps the right.
            let pointed = try await held(try await submit(["points": [["x": 0.75, "y": 0.5, "label": "include"], ["x": 0.25, "y": 0.5, "label": "exclude"]]]))
            let right = try await levels(pointed)
            #expect(right.left == 0 && right.right == 255)

            // A point on the background selects nothing: an empty mask, a success, the warning.
            let missed = try await held(try await submit(["points": [["x": 0.5, "y": 0.05, "label": "include"]]]))
            let nothing = try await levels(missed)
            #expect(missed.outcome == .succeeded && nothing.left == 0 && nothing.right == 0)
            #expect(missed.warnings.map(\.code) == ["nothing_found"] && missed.warnings.first?.param == "subject")

            // The gate: a subject to the offer that takes none; and malformed subjects, ahead of the schema.
            let refused = try await submit(["box": Fixtures.leftBallBox.json], model: "mock-matte-plain")
            #expect(refused.status == 422 && refused.errorCode == "unsupported_parameter" && refused.json?["error"]?["param"] == "subject")
            for bad: JSONValue in [["box": Fixtures.leftBallBox.json, "points": [Fixtures.leftBallPoint.json]], [:],
                                   ["box": ["x": 0.9, "y": 0, "width": 0.5, "height": 1]], ["points": [Fixtures.rightBallPoint.json]]] {
                let reply = try await submit(bad)
                #expect(reply.status == 400 && reply.errorCode == "invalid_request" && reply.json?["error"]?["param"] == "subject", "\(bad)")
            }
        }
    }

    @Test("An engine that ignores the subject fails IMAGE-020 alone")
    func catchesAnIgnoredSubject() async throws {
        try await serve(mockConfig(), engine: SubjectIgnoringEngine()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: Self.image)
            #expect(Set(report.results.filter { $0.status == .fail }.map(\.id)) == ["IMAGE-020"], "\(failures(report))")
            #expect(report.results.first { $0.id == "IMAGE-020" }?.detail?.contains("covers the other ball") == true)
        }
    }

    @Test("IMAGE-007 keeps to Image operations: a part alone on a server, whose offer needs a box, doesn't run it (AB-A-0280)")
    func seedTestKeepsToImage() async throws {
        try await serve(mockConfig(), engine: PlacedPartEngine()) { port in
            let probe = try await Probe.connect(wire(port))
            #expect(ImageTests.seeded(probe) == nil)
            let report = await ConformanceRunner.run(probe, only: Self.image)
            #expect(report.results.first { $0.id == "IMAGE-007" }?.status == .skip && report.conformsToImage == nil, "\(failures(report))")
        }
        // On Image operations it keeps what the minimal request already says, and adds the seed.
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let probe = try await Probe.connect(wire(port))
            #expect(ImageTests.seeded(probe)?.0.profile == ImageProfile.id)
            let report = await ConformanceRunner.run(probe, only: ["IMAGE-007"])
            #expect(report.results.first?.status == .pass, "\(failures(report))")
        }
    }

    @Test("A described-only, named-only separator whose users accept its licence: the minimal request names it and describes a sound; BASE-019 and the Base job tests pass (AB-A-0273)")
    func describedOnlyServer() async throws {
        try await serve(mockConfig(), engine: DescribedOnlySeparator()) { port in
            let probe = try await Probe.connect(wire(port))
            let d = try #require(probe.descriptor("audio.separate"))
            let request = try #require(probe.minimalRequest(d))
            #expect(request.model == "mock-separator-described" && request.params?["describe"] == "speech")
            #expect(request.policy?.accepted == [DescribedOnlySeparator.license.spdx])
            let job = try await probe.succeed(request)
            #expect(job.result?.outputs.map(\.name) == ["target", "residual"])
            await probe.confirm(job)
            let ids: Set<String> = ["BASE-019", "BASE-020", "BASE-021", "BASE-022", "BASE-023", "BASE-024", "BASE-050", "BASE-070", "IMAGE-007"]
            let report = await ConformanceRunner.run(probe, only: ids)
            #expect(report.failed == 0, "\(failures(report))")
            #expect(report.results.first { $0.id == "BASE-019" }?.status == .pass)
            #expect(report.results.first { $0.id == "BASE-019" }?.detail?.contains("LicenseRef-Mock-SAM") == true)
            #expect(report.results.first { $0.id == "IMAGE-007" }?.status == .skip)
        }
        // The full mock still separates a bare request by label: no description is added where a labelled stem serves.
        try await serve(mockConfig()) { port in
            let probe = try await Probe.connect(wire(port))
            let d = try #require(probe.descriptor("audio.separate"))
            let request = try #require(probe.minimalRequest(d))
            #expect(request.params?["describe"] == nil && request.model == nil)
        }
    }
}
