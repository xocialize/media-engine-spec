import Foundation
import MESCore
import MESEngineCore

/// A mock Motion-profile engine: `motion.capture` (spec/profiles/motion.md) on people drawn from shapes (`DrawnPeople`). It runs
/// no model: it finds blue shirts, and makes a clip whose arms rise as the sleeves do and whose hips go where the shirt goes,
/// by the profile's rules, with offers shaped like the fleet's so clients and the suite can exercise the file's conventions,
/// the span, whom to follow, gaps, contacts, gates and attribution.
///
/// - `mock-gem` (the default; GEM-X's shape): 30 fps, contacts, a path through the room, a field of view, a still camera; it
///   picks the person itself; spans to 60 s; under a licence with an attribution.
/// - `mock-mocap-open` (Apache-2.0): the video's own rate, finger tracks, follows the person pointed at, works out a moving
///   camera, notices cuts, no contacts and no path; spans to 2 s.
public struct MockMotionEngine: MediaEngine {
    /// Delay per progress step, as the other mocks'.
    public var stepDelay: Duration
    public init(stepDelay: Duration = .zero) { self.stepDelay = stepDelay }

    typealias P = MotionProfile.Param
    typealias K = MotionProfile.SupportsKey

    static let openRate = "mock-mocap-open"

    public static let models = [
        ModelOffer(id: "mock-gem", title: "Mock GEM", license: MockMeshEngine.attributedLicense, memoryClass: .large, speedClass: .slow, qualityTiers: [.standard],
                   isDefault: true, notes: "The whole body, without fingers. Picks the largest person.",
                   supports: [K.contacts: true, K.worldPath: true, K.fov: true, K.camera: [.string(MotionProfile.Camera.still)], K.deterministic: true],
                   limits: .init(maxDurationSeconds: 60)),
        ModelOffer(id: openRate, title: "Mock open mocap", license: .apache2, memoryClass: .small, speedClass: .fast, qualityTiers: [.standard],
                   notes: "Fingers too, on the spot, and at most 2 s.",
                   supports: [K.subject: true, K.fingers: true, K.cuts: true, K.camera: [.string(MotionProfile.Camera.free), .string(MotionProfile.Camera.still)],
                              K.deterministic: true],
                   limits: .init(maxDurationSeconds: 2)),
    ]

    public func descriptors() async -> [Descriptor] {
        let spec = MotionProfile.operations.operations[MotionProfile.capture]!
        let labels = [P.start: "From (s)", P.end: "To (s)", P.subject: "Whom to follow", P.camera: "Camera", P.fov: "Field of view (°)"]
        var properties: [String: JSONValue] = [:]
        for (order, name) in spec.vocabulary.enumerated() {
            guard case .object(var schema)? = MotionProfile.vocabularySchema(name) else { continue }
            var hints: [String: JSONValue] = ["label": .string(labels[name] ?? name), "order": .number(Double(order))]
            if name == P.fov { hints["advanced"] = true }
            if name == P.subject { hints["help"] = "A moment of the video, and a point on the person in it (0 to 1 from the top-left corner)." }
            schema["x-mes-ui"] = .object(hints)
            properties[name] = .object(schema)
        }
        return [Descriptor(
            operation: MotionProfile.capture, profile: MotionProfile.id, profileVersion: MotionProfile.version, title: "Motion from a video",
            summary: "Mock: clips that follow the Motion profile's rules, from drawn people.",
            inputs: [InputSpec(name: MotionProfile.Input.video, kind: .video, required: true, max: 1, mediaTypes: ["video/mp4", "video/quicktime"],
                               notes: "One person, the whole body in view, in one shot.")],
            params: .object(["type": "object", "additionalProperties": false, "properties": .object(properties)]),
            outputs: [OutputSpec(name: MotionProfile.Output.motion, kind: .motion, mediaTypes: [MotionProfile.mediaType], min: 1, max: 1),
                      OutputSpec(name: MotionProfile.Output.contacts, kind: .data, mediaTypes: ["application/json"], min: 0, max: 1)],
            limits: .init(maxDurationSeconds: 60), qualityTiers: [.standard], models: Self.models, remote: .init(possible: false))]
    }

    public func validate(_ request: JobRequest, descriptor: Descriptor) throws { try MotionProfileRules.validate(request, descriptor: descriptor) }

    public func run(_ context: RunContext) async throws -> RunOutput {
        func step(_ phase: String, _ n: Int = 1) async throws {
            for i in 1...n {
                try Task.checkCancellation()
                if stepDelay > .zero { try await Task.sleep(for: stepDelay) }
                await context.reporter.progress(.running, phase: phase, step: i, steps: n)
            }
        }
        guard let url = context.input(MotionProfile.Input.video)?.fileURL else { throw MESError(.invalidRequest, "Input 'video' is missing.", param: MotionProfile.Input.video) }
        let clip: Clip
        do { clip = try await Clips.read(url).0 } catch { throw MESError(.inputInvalid, "The video can't be read: \(error).", param: MotionProfile.Input.video) }
        guard !clip.frames.isEmpty else { throw MESError(.inputInvalid, "The video has no frames.", param: MotionProfile.Input.video) }
        let model = context.model, params = context.params
        let span = try MotionProfileRules.span(params, videoSeconds: clip.durationSeconds, model: model, descriptor: context.descriptor)
        func says(_ key: String) -> Bool { model.supports(key)?.boolValue == true }

        // Track: the shirts in each frame of the span, at the clip's own rate or the video's.
        try await step(MotionProfile.Phase.track, 2)
        let fps = model.id == Self.openRate ? clip.fps : 30, n = max(2, Int((span.seconds * fps).rounded()))
        func source(_ seconds: Double) -> Int { min(clip.frames.count - 1, max(0, Int((seconds * clip.fps + 1e-6).rounded(.down)))) }
        let sources = (0..<n).map { source(span.start + Double($0) / fps) }
        var seen: [Int: [Shirt]] = [:]
        for i in Set(sources) { seen[i] = Shirt.find(clip.frames[i], width: clip.width, height: clip.height) }
        guard seen.values.contains(where: { !$0.isEmpty }) else { throw MotionProfileRules.personNotFound() }
        var place: Double?
        if let subject = MotionSubject(params[P.subject]) {
            let i = source(subject.timeSeconds ?? span.start)
            let there = seen[i] ?? Shirt.find(clip.frames[i], width: clip.width, height: clip.height)
            guard let hit = there.first(where: { $0.holds(subject.x * Double(clip.width), subject.y * Double(clip.height)) }) else { throw MotionProfileRules.personNotFound(atSubject: true) }
            place = hit.middle
        }
        var warnings: [Warning] = []
        if place == nil, seen.values.contains(where: { $0.count > 1 }) {
            warnings.append(Warning(code: MotionProfile.WarningCode.severalPeople, message: "Others are in view; \(model.title) followed the largest person.",
                                    param: MotionProfile.Input.video))
        }
        if says(K.cuts), zip(sources, sources.dropFirst()).contains(where: { a, b in a != b && Clips.meanError(clip.frames[a], clip.frames[b]) > 40 }) {
            warnings.append(Warning(code: MotionProfile.WarningCode.cutFound, message: "The video has a cut in it; send one shot at a time.", param: MotionProfile.Input.video))
        }
        var followed: [Shirt?] = []
        for i in sources {
            let shirts = seen[i]!, last = followed.last(where: { $0 != nil })??.middle ?? place
            followed.append(last.map { at in shirts.min { abs($0.middle - at) < abs($1.middle - at) } } ?? shirts.max { $0.pixels < $1.pixels })
        }
        for phase in [MotionProfile.Phase.points, MotionProfile.Phase.features, MotionProfile.Phase.motion] { try await step(phase) }

        // The gaps, and the poses held over them.
        var lost: [MotionSpan] = []
        for (i, shirt) in followed.enumerated() where shirt == nil {
            let a = span.start + Double(i) / fps, b = min(span.end, a + 1 / fps)
            if let last = lost.last, abs(last.end - a) < 1e-6 { lost[lost.count - 1].end = b } else { lost.append(MotionSpan(start: a, end: b)) }
        }
        var held = followed.first { $0 != nil }!!
        let shirts = followed.map { s -> Shirt in held = s ?? held; return held }

        try await step(MotionProfile.Phase.export)
        let bones = Self.bones(shirts, fingers: says(K.fingers))
        let hips = shirts.map { [says(K.worldPath) ? ($0.middle - shirts[0].middle) / $0.metre : 0, Self.hipHeight, 0] }
        let glb = MotionFile.file(name: "Motion", bones: bones, hips: hips, fps: fps, model: model.title, credit: ["license": .string(model.license.spdx)],
                                  copyright: MockMeshEngine.copyright(model.license), generator: "mes-mock-engine")
        let file = context.outputDirectory.appendingPathComponent("motion.vrma")
        try glb.data().write(to: file)
        var outputs = [ProducedOutput.motion(file)]
        if says(K.contacts) {
            let feet = ["leftFoot", "leftToes", "leftHand", "rightFoot", "rightToes", "rightHand"]
            let still = shirts.indices.map { i -> [Double] in
                let next = shirts[min(i + 1, shirts.count - 1)], moved = (abs(next.left - shirts[i].left), abs(next.right - shirts[i].right))
                return [1, 1, moved.0 < 0.01 ? 1 : 0, 1, 1, moved.1 < 0.01 ? 1 : 0]
            }
            outputs.append(.data(try JSONValue(encoding: MotionContacts(fps: fps, frames: n, bones: feet, still: still)), name: MotionProfile.Output.contacts))
        }
        var effective: [String: JSONValue] = [
            P.start: .number(span.start), P.end: .number(span.end), "model_params": ["mock": true],
            P.camera: params[P.camera] ?? model.supports(K.camera)?.arrayValue?.first ?? .string(MotionProfile.Camera.still),
        ]
        if says(K.fov) { effective[P.fov] = params[P.fov] ?? 53 }
        if !lost.isEmpty { effective[MotionProfile.Effective.lost] = .array(lost.map(\.json)) }  // the kit warns person_lost
        return RunOutput(outputs: outputs, effective: effective, warnings: warnings)
    }

    /// A blue shirt in a picture: where it is, and how high its sleeves are raised, in radians from hanging.
    struct Shirt: Sendable {
        /// The torso's middle and the shirt's ends, in pixels; a metre in pixels.
        var middle: Double, x0: Int, x1: Int, y0: Int, y1: Int, pixels: Int
        /// How far the person's own left and right arm are raised. They face the camera, so their left is on the picture's right.
        var left: Double, right: Double
        var metre: Double { Double(y1 - y0) / 0.47 }

        /// Whether a point is on the person: between the sleeves, from the head to the feet.
        func holds(_ x: Double, _ y: Double) -> Bool {
            x >= Double(x0) && x <= Double(x1) && y >= Double(y0) - 0.36 * metre && y <= Double(y1) + 0.94 * metre
        }

        /// The shirts, left to right: blue columns with nothing blue between one and the next.
        static func find(_ frame: [UInt8], width w: Int, height h: Int) -> [Shirt] {
            // Each pixel is looked at once: this runs on every frame, in debug builds too.
            var mask = [Bool](repeating: false, count: w * h), columns = [Int](repeating: 0, count: w)
            frame.withUnsafeBufferPointer { f in
                mask.withUnsafeMutableBufferPointer { m in
                    columns.withUnsafeMutableBufferPointer { c in
                        var i = 0, y = 0
                        while y < h {
                            var x = 0
                            while x < w {
                                if Int(f[i * 4]) > Int(f[i * 4 + 2]) + 32, Int(f[i * 4]) > Int(f[i * 4 + 1]) + 20 { m[i] = true; c[x] += 1 }
                                i += 1; x += 1
                            }
                            y += 1
                        }
                    }
                }
            }
            func blue(_ x: Int, _ y: Int) -> Bool { mask[y * w + x] }
            var out: [Shirt] = [], x = 0
            while x < w {
                guard columns[x] > 1 else { x += 1; continue }
                let x0 = x
                while x < w, columns[x] > 1 { x += 1 }
                let x1 = x - 1, rows = (0..<h).filter { y in (x0...x1).contains { blue($0, y) } }
                let pixels = columns[x0...x1].reduce(0, +)
                guard pixels > w * h / 400, let y0 = rows.first, let y1 = rows.last, y1 > y0 + 8 else { continue }
                // Below the sleeves only the torso is blue.
                let low = ((y1 - (y1 - y0) / 8)...y1).flatMap { y in (x0...x1).filter { blue($0, y) } }
                var s = Shirt(middle: Double(low.reduce(0, +)) / Double(max(1, low.count)), x0: x0, x1: x1, y0: y0, y1: y1, pixels: pixels, left: 0, right: 0)
                func raised(_ reach: Double) -> Double { asin(min(1, max(0, (reach / s.metre - 0.239) / 0.28))) }
                s.left = raised(Double(x1) - s.middle); s.right = raised(s.middle - Double(x0))
                out.append(s)
            }
            return out
        }
    }

    static let hipHeight = 0.95

    /// The clip's skeleton in the T-pose, with the arms as the sleeves are and everything else at rest.
    static func bones(_ shirts: [Shirt], fingers: Bool) -> [MotionFile.Bone] {
        let rest = [Double](arrayLiteral: 0, 0, 0, 1)
        func still(_ name: String, _ parent: String?, _ offset: [Double]) -> MotionFile.Bone { .init(name, parent: parent, offset: offset, turns: shirts.map { _ in rest }) }
        var out = [still("hips", nil, [0, hipHeight, 0]), still("spine", "hips", [0, 0.10, 0]), still("chest", "spine", [0, 0.12, 0]),
                   still("upperChest", "chest", [0, 0.12, 0]), still("neck", "upperChest", [0, 0.15, 0]), still("head", "neck", [0, 0.10, 0])]
        for (side, s) in [("left", 1.0), ("right", -1.0)] {
            out.append(still(side + "Shoulder", "upperChest", [s * 0.03, 0.10, 0]))
            out.append(.init(side + "UpperArm", parent: side + "Shoulder", offset: [s * 0.14, 0, 0], turns: shirts.map { shirt in
                let turn = s * ((s > 0 ? shirt.left : shirt.right) - .pi / 2) / 2
                return [0, 0, sin(turn), cos(turn)]
            }))
            out += [still(side + "LowerArm", side + "UpperArm", [s * 0.28, 0, 0]), still(side + "Hand", side + "LowerArm", [s * 0.25, 0, 0]),
                    still(side + "UpperLeg", "hips", [s * 0.09, -0.05, 0]), still(side + "LowerLeg", side + "UpperLeg", [0, -0.42, 0]),
                    still(side + "Foot", side + "LowerLeg", [0, -0.42, 0]), still(side + "Toes", side + "Foot", [0, -0.05, 0.13])]
            guard fingers else { continue }
            for (i, finger) in ["Thumb", "Index", "Middle", "Ring", "Little"].enumerated() {
                var parent = side + "Hand"
                // Typed on its own line: Swift 6.3 can't infer the tuple from a conditional of two literals.
                let joints: [String] = finger == "Thumb" ? ["Metacarpal", "Proximal", "Distal"] : ["Proximal", "Intermediate", "Distal"]
                for (j, joint) in joints.enumerated() {
                    out.append(still(side + finger + joint, parent, j == 0 ? [s * (i == 0 ? 0.02 : 0.09), 0, 0.03 - 0.02 * Double(i)] : [s * 0.025, 0, 0]))
                    parent = side + finger + joint
                }
            }
        }
        return out
    }
}
