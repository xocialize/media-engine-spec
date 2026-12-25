import Foundation
@testable import MESConformance
import MESCore
@testable import MESEngineCore
import MESEngineKit
@testable import MockEngineCore
import Testing

// RFC 0016 in the conformance suite: engines that break one of the profile's rules fail the test that names it, and no
// other of the Motion tests.

/// The mock with something wrong: `change` edits a run's output or its clip.
struct BrokenMotionEngine: MediaEngine {
    let mock = MockMotionEngine()
    var offers: @Sendable (inout Descriptor) -> Void = { _ in }
    var clip: @Sendable (inout GLB, ModelOffer) -> Void = { _, _ in }
    var output: @Sendable (inout RunOutput) -> Void = { _ in }
    /// Makes a clip where the mock finds nobody.
    var neverFails = false
    /// Follows the person on the left when it is pointed at the one on the right.
    var ignoresSubject = false

    func descriptors() async -> [Descriptor] { await mock.descriptors().map { var d = $0; offers(&d); return d } }
    func run(_ context: RunContext) async throws -> RunOutput {
        var out: RunOutput, context = context
        if ignoresSubject, let said = MotionSubject(context.params["subject"]), said.x > 0.5 {
            var params = context.params
            params["subject"] = MotionSubject(timeSeconds: said.timeSeconds, x: 0.26, y: 0.45).json
            var other = RunContext(jobID: context.jobID, operation: context.operation, descriptor: context.descriptor, model: context.model, adapters: context.adapters, quality: context.quality,
                                   params: params, extensions: context.extensions, inputs: context.inputs, policy: context.policy, outputDirectory: context.outputDirectory, reporter: context.reporter)
            other.streams = context.streams
            context = other
        }
        do { out = try await mock.run(context) } catch let e as MESError where neverFails && e.reason == MotionProfile.Reason.personNotFound {
            let url = context.outputDirectory.appendingPathComponent("made-up.vrma"), n = 45, still = Array(repeating: [0.0, 0, 0, 1], count: n)
            try MotionFile.file(name: "x", bones: [.init("hips", parent: nil, offset: [0, 1, 0], turns: still)], hips: still.map { _ in [0, 1, 0] }, fps: 30, model: "x").data().write(to: url)
            out = RunOutput(outputs: [.motion(url)])
        }
        for o in out.outputs where o.kind == .motion {
            guard let file = o.file else { continue }
            var glb = try GLB(data: Data(contentsOf: file))
            clip(&glb, context.model)
            try glb.data().write(to: file)
        }
        output(&out)
        return out
    }
}

/// One thing wrong with the engine, and the tests that must notice it.
struct MotionFault: Sendable, CustomTestStringConvertible {
    let testDescription: String, engine: BrokenMotionEngine, caught: Set<String>, saying: String
    init(_ name: String, _ caught: Set<String>, saying: String, _ engine: BrokenMotionEngine) { testDescription = name; self.engine = engine; self.caught = caught; self.saying = saying }

    static let all: [MotionFault] = [
        .init("contacts listed as always there, though one offer makes none", ["MOTION-002"], saying: "min is 1", .init(offers: { d in
            d.outputs = d.outputs.map { var o = $0; if o.name == "contacts" { o.min = 1 }; return o }
        })),
        .init("a finger bone held still to fill the list", ["MOTION-003"], saying: "finger tracks", .init(clip: { glb, model in
            guard model.id == "mock-gem", case .object(var root)? = glb.json["extensions"], var bones = root["VRMC_vrm_animation"]?["humanoid"]?["humanBones"]?.objectValue,
                  var animation = glb.object("animations", 0), var channels = animation["channels"]?.arrayValue, let hand = bones["leftHand"]?["node"]?.intValue,
                  let sampler = channels.first(where: { $0["target"]?["node"]?.intValue == hand })?["sampler"] else { return }
            let node = JSONValue.number(Double(glb.append("nodes", ["name": "leftIndexProximal", "translation": [0.1, 0, 0]])))
            var parent = glb.object("nodes", hand)!
            parent["children"] = [node]
            glb.set("nodes", hand, parent)
            bones["leftIndexProximal"] = ["node": node]
            channels.append(["sampler": sampler, "target": ["node": node, "path": "rotation"]])
            animation["channels"] = .array(channels)
            glb.set("animations", 0, animation)
            root["VRMC_vrm_animation"] = ["specVersion": "1.0", "humanoid": ["humanBones": .object(bones)]]
            glb.json["extensions"] = .object(root)
        })),
        .init("feet above the floor at rest", ["MOTION-005"], saying: "not on the floor", .init(clip: { glb, _ in
            var hips = glb.object("nodes", 0)!
            hips["translation"] = [0, 2, 0]
            glb.set("nodes", 0, hips)
        })),
        .init("another span reported than the one that was read", ["MOTION-006"], saying: "not 0.25 to 1", .init(output: { $0.effective["start_s"] = 0; $0.effective["end_s"] = 1.5 })),
        .init("a motion made up for an empty room", ["MOTION-007", "MOTION-008"], saying: "not failed input_invalid", .init(neverFails: true)),
        .init("the others in view kept quiet", ["MOTION-008"], saying: "several_people", .init(output: { $0.warnings.removeAll { $0.code == "several_people" } })),
        .init("the subject ignored: it always follows the one it likes", ["MOTION-008"], saying: "standing still", .init(ignoresSubject: true)),
        .init("no camera reported", ["MOTION-009"], saying: "effective.camera is absent", .init(output: { $0.effective["camera"] = nil })),
        .init("contacts stated and not returned", ["MOTION-010"], saying: "returned none", .init(output: { $0.outputs.removeAll { $0.name == "contacts" } })),
        .init("a gap kept quiet", ["MOTION-011"], saying: "no gap says so", .init(output: { $0.effective["lost"] = nil; $0.warnings.removeAll { $0.code == "person_lost" } })),
        .init("no mark that it is AI-generated", ["MOTION-012"], saying: "ai_generated", .init(clip: { glb, _ in glb.mesExtras = ["model": "x"] })),
        .init("the licence's words left out", ["MOTION-012"], saying: "asset.copyright is absent", .init(clip: { glb, _ in
            var asset = glb.json["asset"]?.objectValue ?? [:]
            asset["copyright"] = nil
            glb.json["asset"] = .object(asset)
        })),
    ]
}

@Suite("RFC 0016 in the conformance suite: a motion from a video")
struct MotionConformanceTests {
    @Test("An engine with one thing wrong fails the tests that name it, and no other Motion test", arguments: MotionFault.all)
    func fault(_ fault: MotionFault) async throws {
        try await serve(mockConfig(), engine: fault.engine) { port in
            let probe = try await Probe.connect(Wire(baseURL: URL(string: "http://127.0.0.1:\(port)/mes/v0")!))
            let report = await ConformanceRunner.run(probe, only: Set(MotionTests.all.map(\.id)))
            let failed = report.results.filter { $0.status == .fail }
            #expect(report.results.count == 12 && Set(failed.map(\.id)) == fault.caught, "\(failures(report))")
            #expect(failed.first?.detail?.contains(fault.saying) == true, "\(failures(report))")
            #expect(report.conformsToMotion == false)
        }
    }
}
