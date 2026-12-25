import Foundation
@testable import MESCore
import Testing

// Motion 0.1 in MESCore (RFC 0016): the table, the bones, a subject as a value, and the VRM Animation reader and writer
// with what breaks the profile's conventions.

@Suite("MESCore: motions")
struct MotionCoreTests {
    @Test("The bundled Motion table and vocabulary are identical to schemas/v0/profiles/motion")
    func table() throws {
        let canonical = try MESJSON.decoder.decode(ProfileTable.self, from: Data(contentsOf: schemas.appendingPathComponent("profiles/motion/operations.json")))
        #expect(MotionProfile.operations == canonical && MotionProfile.operations.operations.keys.sorted() == ["motion.capture"])
        #expect(MotionProfile.vocabulary == (try json(schemas.appendingPathComponent("profiles/motion/vocabulary.schema.json"))))
        let capture = try #require(MotionProfile.operations.operations["motion.capture"])
        #expect(capture.vocabulary == ["start_s", "end_s", "subject", "fov_x_deg", "camera"] || Set(capture.vocabulary) == ["start_s", "end_s", "subject", "fov_x_deg", "camera"])
        #expect(capture.outputs["contacts"]?.required == false && capture.outputs["motion"]?.kind == .motion)
        for name in capture.vocabulary { #expect(MotionProfile.vocabularySchema(name) != nil, "\(name)") }
        // VRM 1.0: 15 required bones, 30 finger bones, 55 in all.
        #expect(MotionProfile.requiredBones.count == 15 && MotionProfile.fingerBones.count == 30 && MotionProfile.humanoidBones.count == 55)
        #expect(MotionProfile.humanoidBones.isSuperset(of: MotionProfile.fingerBones.union(MotionProfile.requiredBones)))
    }

    /// A small valid clip: VRM's required bones, an arm that comes down, a step to the side.
    static func bones(_ n: Int = 13) -> [MotionFile.Bone] {
        func still(_ name: String, _ parent: String?, _ at: [Double]) -> MotionFile.Bone { .init(name, parent: parent, offset: at, turns: Array(repeating: [0, 0, 0, 1], count: n)) }
        var out = [still("hips", nil, [0, 0.95, 0]), still("spine", "hips", [0, 0.1, 0]), still("head", "spine", [0, 0.5, 0])]
        for (side, s) in [("left", 1.0), ("right", -1.0)] {
            out.append(.init(side + "UpperArm", parent: "spine", offset: [s * 0.17, 0.35, 0], turns: (0..<n).map { i in
                let a = -s * .pi / 4 * Double(i) / Double(n - 1)
                return [0, 0, sin(a), cos(a)]
            }))
            out += [still(side + "LowerArm", side + "UpperArm", [s * 0.28, 0, 0]), still(side + "Hand", side + "LowerArm", [s * 0.25, 0, 0]),
                    still(side + "UpperLeg", "hips", [s * 0.09, -0.05, 0]), still(side + "LowerLeg", side + "UpperLeg", [0, -0.42, 0]), still(side + "Foot", side + "LowerLeg", [0, -0.4, 0])]
        }
        return out
    }
    static func clip(_ bones: [MotionFile.Bone] = bones(), hips: [[Double]]? = nil, fps: Double = 24) throws -> MotionFile {
        let n = bones[0].turns.count
        let glb = MotionFile.file(name: "Test", bones: bones, hips: hips ?? (0..<n).map { [Double($0) * 0.01, 0.95, 0] }, fps: fps, model: "Test model", credit: ["license": "MIT"], copyright: "Words")
        return try MotionFile(data: glb.data())  // through the bytes, as a client reads it
    }

    @Test("A clip written and read back: bones, keys, the hips' way, the facts, the mark and the credit, and nothing broken")
    func roundTrip() throws {
        for fps in [24.0, 29.97, 30, 59.94] {
            let f = try Self.clip(fps: fps)
            #expect(f.problems(fingers: false).isEmpty, "\(f.problems(fingers: false))")
            let facts = try f.facts()
            #expect(facts.frames == 13 && facts.bones == 15 && abs(facts.fps - fps) < 0.002 && abs(facts.durationSeconds - 13 / fps) < 1e-3, "\(facts)")
            #expect(abs(f.hips[12][0] - 0.12) < 1e-6 && abs((f.turns["leftUpperArm"]?[12][2] ?? 0) + sin(.pi / 4)) < 1e-6)
            #expect(f.glb.mesExtras["ai_generated"] == true && f.glb.mesExtras["model"] == "Test model" && f.glb.mesExtras["license"] == "MIT" && f.glb.asset["copyright"] == "Words")
            #expect(f.facing(at: 0) == [0, 0, 1] && f.rest("leftFoot").map { abs($0[1] - 0.08) < 1e-6 } == true)
        }
    }

    @Test("What breaks the conventions is found, each by the part it belongs to")
    func problems() throws {
        func changed(_ edit: (inout [MotionFile.Bone]) -> Void) throws -> MotionFile { var b = Self.bones(); edit(&b); return try Self.clip(b) }
        #expect(try changed { $0.removeAll { $0.name == "rightFoot" } }.fileProblems() == ["no rotation track for rightFoot"])
        #expect(try changed { $0.append(.init("leftTail", parent: "hips", offset: [0, 0, 0], turns: $0[0].turns)) }.fileProblems() == ["leftTail isn't a VRM humanoid bone"])
        let finger = try changed { $0.append(.init("leftIndexProximal", parent: "leftHand", offset: [0.09, 0, 0], turns: $0[0].turns)) }
        #expect(finger.problems(fingers: true).isEmpty && finger.fileProblems(fingers: false).count == 1 && finger.problems().isEmpty)
        #expect(try Self.clip().fileProblems(fingers: true) == ["no finger tracks from an offer that states them"])
        // Turned the long way round, scaled turns, a start away from the origin, an A-pose at rest, feet in the air.
        #expect(try changed { $0[1].turns[6] = [0, 0, 0, -1] }.placeProblems() == ["spine turns the long way round between two keys"])
        #expect(try changed { $0[1].turns = $0[1].turns.map { $0.map { $0 * 2 } } }.placeProblems() == ["spine has a rotation that isn't a unit quaternion"])
        #expect(try Self.clip(hips: (0..<13).map { _ in [0.5, 0.95, 0] }).placeProblems().first?.contains("not over the origin") == true)
        #expect(try changed { for i in $0.indices where $0[i].name.hasSuffix("LowerArm") { $0[i].offset[1] = -0.28 } }.placeProblems() == ["the rest pose isn't a T-pose with the left arm along +X"])
        #expect(try changed { $0[0].offset[1] = 2 }.placeProblems().first?.contains("not on the floor") == true)
        // Not VRM's: a mesh, another version, a needed extension; keys that don't start at 0.
        #expect(throws: (any Error).self) { try MotionFile(glb: GLB()) }
        var glb = try Self.clip().glb
        glb.json["extensionsRequired"] = ["KHR_draco_mesh_compression"]
        glb.json["extensionsUsed"] = nil
        #expect(try MotionFile(glb: glb).fileProblems() == ["requires extensions: KHR_draco_mesh_compression", "extensionsUsed doesn't list VRMC_vrm_animation"])
        #expect(try Self.clip().timeProblems().isEmpty)
        #expect(throws: (any Error).self) { try Self.clip(Self.bones().map { var b = $0; b.turns = [b.turns[0]]; return b }).facts() }
    }

    @Test("A subject as a value: a point inside the picture, at a moment")
    func subject() {
        #expect(MotionSubject.problem(["x": 0.5, "y": 0.4, "time_s": 1.5]) == nil && MotionSubject.problem(["x": 0, "y": 1]) == nil)
        for bad: JSONValue in [["x": 1.2, "y": 0.5], ["x": 0.5], ["x": 0.5, "y": 0.5, "z": 1], ["x": 0.5, "y": 0.5, "time_s": -1], ["x": 0.5, "y": 0.5, "time_s": "1"], [0.5, 0.5], "middle"] {
            #expect(MotionSubject.problem(bad) != nil, "\(bad)")
        }
        #expect(MotionSubject(timeSeconds: 2, x: 0.25, y: 0.75).json == ["time_s": 2, "x": 0.25, "y": 0.75])
    }

    @Test("Contacts and gaps read from a result, and what is wrong with contacts")
    func contacts() throws {
        let good = MotionContacts(fps: 30, frames: 2, bones: ["leftFoot", "rightFoot"], still: [[1, 0.5], [0, 0.25]])
        #expect(good.problems.isEmpty)
        #expect(MotionContacts(fps: 30, frames: 3, bones: ["leftFoot", "tail"], still: [[1, 2], [0]]).problems.count == 4)
        let job = try MESJSON.decoder.decode(Job.self, from: Data(contentsOf: examples.appendingPathComponent("job-holding-motion-lost.json")))
        #expect(job.result?.personLost.isEmpty == false && job.result?.motions.count == 1)
        #expect(MotionSpan.list(["x"]) == nil && MotionSpan.list(nil) == nil)
    }
}
