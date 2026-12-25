import Foundation

/// The Motion profile 0.1 (spec/profiles/motion.md, RFC 0016): the operations table, the vocabulary names, the `supports`
/// keys, and the conventions' constants.
public enum MotionProfile {
    public static let id = "motion"
    public static let version = "0.1"
    /// The media type motions travel as (§1.1): a VRM Animation is a glTF binary. The output's kind tells it from a mesh.
    public static let mediaType = "model/gltf-binary"
    /// What a client names the file (§1.1).
    public static let fileExtension = "vrma"
    public static let capture = "motion.capture"

    /// The vocabulary names (§2). Descriptor params for these concepts MUST use these names.
    public enum Param {
        public static let start = "start_s", end = "end_s", subject = "subject", fov = "fov_x_deg", camera = "camera"
    }
    public enum Input { public static let video = "video" }
    public enum Output { public static let motion = "motion", contacts = "contacts" }

    /// `camera` (§3.1).
    public enum Camera { public static let still = "still", free = "free" }

    /// Warning codes the profile adds (§5).
    public enum WarningCode {
        public static let personLost = "person_lost", severalPeople = "several_people", cutFound = "cut_found"
    }
    /// Error reasons the profile registers (§5).
    public enum Reason {
        /// With `input_invalid`: there is no person in the span, or none where `subject` points.
        public static let personNotFound = "person_not_found"
    }
    /// Progress phases (§3.1).
    public enum Phase {
        public static let track = "track", points = "points", features = "features", motion = "motion", export = "export"
    }
    /// `supports` keys the profile defines (§4.1). Base defines `stream`, `seed`, `voices` and `watermark`.
    public enum SupportsKey {
        public static let subject = "subject", camera = "camera", fov = "fov", fingers = "fingers", contacts = "contacts"
        public static let worldPath = "world_path", cuts = "cuts", deterministic = "deterministic"
    }
    /// Keys of a result's `effective` the profile defines beyond the vocabulary names.
    public enum Effective {
        /// The stretches in which the person was lost, `[{start_s, end_s}]` (§3.1), present exactly with `person_lost`.
        public static let lost = "lost"
    }
    /// The limit field an offer's longest span is in (§4.2), Base's.
    public static let maxDuration = "max_duration_s"

    /// The bones every motion has a rotation track for (§1.2): VRM 1.0's required humanoid bones.
    public static let requiredBones = bones("required_bone")
    /// VRM 1.0's finger bones: in a motion exactly when the offer states `supports.fingers`.
    public static let fingerBones = Set(bones("finger_bone"))
    /// VRM 1.0's humanoid bones.
    public static let humanoidBones = Set(bones("humanoid_bone"))
    static func bones(_ def: String) -> [String] { vocabulary["$defs"]?[def]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? [] }

    /// The bundled copy of schemas/v0/profiles/motion/operations.json (a test keeps the two identical).
    public static let operations: ProfileTable = .bundled("motion-operations")
    /// The bundled copy of schemas/v0/profiles/motion/vocabulary.schema.json.
    public static let vocabulary: JSONValue = ProfileTable.bundledVocabulary("motion-vocabulary")
    /// The vocabulary definition for a parameter name, with every `$ref` inlined (as `ImageProfile.vocabularySchema`).
    public static func vocabularySchema(_ name: String, operation: String = capture) -> JSONValue? {
        operations.vocabularySchema(name, operation: operation, vocabulary: vocabulary)
    }
}

/// `subject` (Motion §2, §3.1): a point on the person to follow, in shares of the upright picture from its top-left
/// corner, at a moment of the video.
public struct MotionSubject: Sendable, Equatable {
    /// Seconds of the video; nil for the start of the span.
    public var timeSeconds: Double?
    public var x: Double, y: Double

    public init(timeSeconds: Double? = nil, x: Double, y: Double) { self.timeSeconds = timeSeconds; self.x = x; self.y = y }

    /// From a request's value. Nil when it isn't `{time_s?, x, y}`, finite numbers and nothing else.
    public init?(_ value: JSONValue?) {
        guard let o = value?.objectValue, Set(o.keys).isSubset(of: ["time_s", "x", "y"]), let x = o["x"]?.numberValue, let y = o["y"]?.numberValue else { return nil }
        if let t = o["time_s"], t.numberValue == nil { return nil }
        self.init(timeSeconds: o["time_s"]?.numberValue, x: x, y: y)
        guard [x, y, timeSeconds ?? 0].allSatisfy(\.isFinite) else { return nil }
    }

    /// What is wrong with a request's `subject`, or nil (400 `invalid_request`).
    public static func problem(_ value: JSONValue?) -> String? {
        guard let s = MotionSubject(value) else { return "subject is {time_s, x, y}: a moment of the video in seconds, and a point from 0 to 1 of the picture." }
        guard (0...1).contains(s.x), (0...1).contains(s.y) else { return "subject's x and y must lie inside the picture (0 to 1 from its top-left corner)." }
        if let t = s.timeSeconds, t < 0 { return "subject's time_s is before the video starts." }
        return nil
    }

    public var json: JSONValue {
        var o: [String: JSONValue] = ["x": .number(x), "y": .number(y)]
        if let timeSeconds { o["time_s"] = .number(timeSeconds) }
        return .object(o)
    }
}

/// A stretch of the video, in its own seconds: a gap in `effective.lost` (Motion §3.1).
public struct MotionSpan: Codable, Sendable, Equatable {
    public var start: Double, end: Double
    enum CodingKeys: String, CodingKey { case start = "start_s", end = "end_s" }
    public init(start: Double, end: Double) { self.start = start; self.end = end }
    public var seconds: Double { end - start }
    public var json: JSONValue { ["start_s": .number(start), "end_s": .number(end)] }

    /// `effective.lost` as spans; nil when it is absent or isn't a list of them.
    public static func list(_ value: JSONValue?) -> [MotionSpan]? {
        guard let items = value?.arrayValue else { return nil }
        let spans = items.compactMap { v -> MotionSpan? in
            guard let s = v["start_s"]?.numberValue, let e = v["end_s"]?.numberValue else { return nil }
            return MotionSpan(start: s, end: e)
        }
        return spans.count == items.count ? spans : nil
    }
}

/// The `contacts` output (Motion §3.1): how sure the model is that each of a few bones stays where it is until the next frame.
public struct MotionContacts: Codable, Sendable, Equatable {
    public var fps: Double
    public var frames: Int
    /// VRM humanoid bone names.
    public var bones: [String]
    /// `still[frame][i]`, 0 to 1, for `bones[i]`.
    public var still: [[Double]]
    public init(fps: Double, frames: Int, bones: [String], still: [[Double]]) {
        self.fps = fps; self.frames = frames; self.bones = bones; self.still = still
    }

    /// What is wrong with it, or nothing.
    public var problems: [String] {
        var out: [String] = []
        if still.count != frames { out.append("contacts has \(still.count) rows for \(frames) frames") }
        if still.contains(where: { $0.count != bones.count }) { out.append("a row of contacts doesn't have a number for each of its \(bones.count) bones") }
        if still.contains(where: { $0.contains { !(0...1).contains($0) } }) { out.append("a contact isn't from 0 to 1") }
        if bones.isEmpty || Set(bones).count != bones.count { out.append("contacts names no bones, or one twice") }
        for b in bones where !MotionProfile.humanoidBones.contains(b) { out.append("contacts names \(b), which isn't a VRM humanoid bone") }
        return out
    }
}

/// A motion's file (Motion §1): a VRM Animation 1.0 clip read into its bones and tracks. It computes the facts a `motion`
/// output reports (Base §10.1), lists what breaks the profile's conventions, and builds files.
public struct MotionFile: Sendable {
    public var glb: GLB
    /// The file's one animation: the humanoid bones' nodes, the key times, the hips' way and each bone's turns (x, y, z, w).
    public private(set) var nodes: [String: Int] = [:]
    public private(set) var times: [Double] = []
    public private(set) var hips: [[Double]] = []
    public private(set) var turns: [String: [[Double]]] = [:]
    /// What didn't fit while reading; `problems()` reports these first.
    var misfits: [String] = []

    static let vrmAnimation = "VRMC_vrm_animation"

    /// Reads a `.vrma`. Throws when the bytes aren't a GLB, or it has no VRM Animation.
    public init(data: Data) throws { try self.init(glb: GLB(data: data)) }

    public init(glb: GLB) throws {
        self.glb = glb
        guard let vrma = glb.json["extensions"]?[Self.vrmAnimation] else { throw GLB.Failure("the file has no VRMC_vrm_animation") }
        for (name, bone) in vrma["humanoid"]?["humanBones"]?.objectValue ?? [:] { nodes[name] = bone["node"]?.intValue }
        guard let animation = glb.object("animations", 0) else { throw GLB.Failure("the file has no animation") }
        let bones = Dictionary(nodes.map { ($1, $0) }, uniquingKeysWith: { a, _ in a }), samplers = animation["samplers"]?.arrayValue ?? []
        var inputs: [Int: [Double]] = [:]
        for channel in animation["channels"]?.arrayValue ?? [] {
            guard let node = channel["target"]?["node"]?.intValue, let path = channel["target"]?["path"]?.stringValue,
                  let s = channel["sampler"]?.intValue, samplers.indices.contains(s),
                  let input = samplers[s]["input"]?.intValue, let output = samplers[s]["output"]?.intValue else {
                misfits.append("a channel without a node, a path or a sampler"); continue
            }
            if inputs[input] == nil { inputs[input] = try glb.floats(accessor: input).map { Double($0[0]) } }
            if times.isEmpty { times = inputs[input]! } else if times != inputs[input]! { misfits.append("tracks with other key times than the rest") }
            if let mode = samplers[s]["interpolation"]?.stringValue, mode != "LINEAR" { misfits.append("a track interpolated \(mode), not LINEAR") }
            let values = try glb.floats(accessor: output).map { $0.map(Double.init) }
            if values.count != inputs[input]!.count { misfits.append("a track with \(values.count) values for \(inputs[input]!.count) keys"); continue }
            switch (bones[node], path) {
            case (let bone?, "rotation"):
                if turns[bone] != nil { misfits.append("\(bone) has two rotation tracks") }
                turns[bone] = values
            case ("hips", "translation"): hips = values
            case (let bone, _): misfits.append("a \(path) track on \(bone ?? "node \(node), which is no humanoid bone")")
            }
        }
    }

    /// What a `motion` output reports (§1.7), read from the file.
    public struct Facts: Sendable, Equatable {
        public var durationSeconds: Double
        public var fps: Double
        /// Key times.
        public var frames: Int
        /// Humanoid bones with a rotation track.
        public var bones: Int
    }

    /// The facts. Throws when the file has fewer than two keys, so no rate.
    public func facts() throws -> Facts {
        guard let first = times.first, let last = times.last, times.count > 1, last > first else { throw GLB.Failure("the motion has fewer than two keys") }
        // Key times are 32-bit floats: the rate to a thousandth, which tells 29.97 from 30.
        let fps = (Double(times.count - 1) / (last - first) * 1000).rounded() / 1000
        return Facts(durationSeconds: Double(times.count) / fps, fps: fps, frames: times.count, bones: turns.count)
    }

    /// Where a bone is at rest, in metres (column-major 4×4 gives the turn too).
    public func rest(_ bone: String) -> [Double]? { nodes[bone].map { Matrix.apply(glb.worldMatrix(node: $0), [0, 0, 0]) } }

    /// Where the front of the hips points at a key, a unit vector: +Z turned as the hips are.
    public func facing(at key: Int) -> [Double]? {
        guard let q = turns["hips"], q.indices.contains(key) else { return nil }
        let (x, y, z, w) = (q[key][0], q[key][1], q[key][2], q[key][3])
        return [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)]
    }

    /// What breaks Motion §1.1 to §1.6 (empty when the file follows them). `fingers`: whether the offer states finger tracks.
    public func problems(fingers: Bool? = nil) -> [String] { fileProblems(fingers: fingers) + timeProblems() + placeProblems() }

    /// The file and its bones (§1.1, §1.2).
    public func fileProblems(fingers: Bool? = nil) -> [String] {
        var out = Array(Set(misfits)).sorted()
        if !glb.chunkTypes.isEmpty, glb.chunkTypes != [GLB.jsonChunk, GLB.binChunk] { out.append("chunks aren't one JSON and one BIN (\(glb.chunkTypes.count) chunks)") }
        if glb.asset["version"]?.stringValue != "2.0" { out.append("asset.version isn't 2.0") }
        if let r = glb.json["extensionsRequired"]?.arrayValue, !r.isEmpty { out.append("requires extensions: \(r.compactMap(\.stringValue).joined(separator: ", "))") }
        if glb.json["extensionsUsed"]?.arrayValue?.contains(.string(Self.vrmAnimation)) != true { out.append("extensionsUsed doesn't list \(Self.vrmAnimation)") }
        let spec = glb.json["extensions"]?[Self.vrmAnimation]?["specVersion"]?.stringValue
        if spec != "1.0" { out.append("specVersion is \(spec ?? "missing"), not 1.0") }
        if glb.array("buffers").count > 1 || (glb.array("buffers") + glb.array("images")).contains(where: { $0["uri"] != nil }) { out.append("a buffer or image outside the file") }
        if glb.array("animations").count != 1 { out.append("\(glb.array("animations").count) animations, not one") }
        // Bones (§1.2).
        let missing = MotionProfile.requiredBones.filter { turns[$0] == nil }
        if !missing.isEmpty { out.append("no rotation track for \(missing.joined(separator: ", "))") }
        for b in nodes.keys.sorted() {
            if !MotionProfile.humanoidBones.contains(b) { out.append("\(b) isn't a VRM humanoid bone") }
            else if turns[b] == nil, MotionProfile.requiredBones.contains(b) == false { out.append("\(b) is listed without a rotation track") }
        }
        if hips.isEmpty { out.append("the hips have no translation track") }
        let hands = turns.keys.contains(where: MotionProfile.fingerBones.contains)
        if let fingers, fingers != hands { out.append(hands ? "finger tracks from an offer that doesn't state fingers" : "no finger tracks from an offer that states them") }
        return out
    }

    /// The keys (§1.6).
    public func timeProblems() -> [String] {
        var out: [String] = []
        if times.count < 2 { out.append("fewer than two keys") } else {
            let step = (times.last! - times[0]) / Double(times.count - 1)
            if abs(times[0]) > 1e-6 { out.append("the first key is at \(times[0]) s, not 0") }
            if step <= 0 || times.indices.contains(where: { abs(times[$0] - times[0] - Double($0) * step) > 1e-3 }) { out.append("the keys aren't evenly spaced") }
        }
        return out
    }

    /// Where the person stands, the rest pose, and how the bones turn (§1.3 to §1.5).
    public func placeProblems() -> [String] {
        var out: [String] = []
        for (b, q) in turns.sorted(by: { $0.key < $1.key }) {
            if q.contains(where: { abs($0.reduce(0) { $0 + $1 * $1 } - 1) > 1e-3 }) { out.append("\(b) has a rotation that isn't a unit quaternion") }
            if zip(q, q.dropFirst()).contains(where: { a, b in zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } < 0 }) { out.append("\(b) turns the long way round between two keys") }
        }
        if let h = hips.first, abs(h[0]) > 0.01 || abs(h[2]) > 0.01 { out.append("the hips start at (\(h[0]), \(h[2])), not over the origin") }
        for (b, n) in nodes.sorted(by: { $0.key < $1.key }) {
            let m = glb.worldMatrix(node: n)
            if zip(m, Matrix.identity).enumerated().contains(where: { i, v in i < 12 && abs(v.0 - v.1) > 1e-3 }) { out.append("\(b) is turned or scaled at rest") }
        }
        if let l = rest("leftHand"), let r = rest("rightHand"), let ls = rest("leftUpperArm"), let rs = rest("rightUpperArm") {
            let level = abs(l[1] - ls[1]) < 0.2 * abs(l[0] - ls[0]) && abs(r[1] - rs[1]) < 0.2 * abs(r[0] - rs[0])
            if !(l[0] > ls[0] && r[0] < rs[0] && level) { out.append("the rest pose isn't a T-pose with the left arm along +X") }
        }
        let lowest = nodes.keys.compactMap { rest($0)?[1] }.min() ?? 0
        if !(-0.02...0.15).contains(lowest) { out.append("the lowest bone is at \(lowest) m at rest, not on the floor") }
        return out
    }

    // MARK: - Building

    /// One bone of a clip to build: its VRM name, the bone it hangs from (nil for the hips), its place from that one in the
    /// T-pose, and its turns (x, y, z, w), one per frame.
    public struct Bone: Sendable {
        public var name: String, parent: String?, offset: [Double], turns: [[Double]]
        public init(_ name: String, parent: String?, offset: [Double], turns: [[Double]]) { self.name = name; self.parent = parent; self.offset = offset; self.turns = turns }
    }

    /// A clip's file: `bones` with the hips first and every parent before its children, `hips` their place per frame.
    /// `credit` goes into `asset.extras.mes` beside the AI-content mark, and `copyright` into `asset.copyright` (§1.9, §1.10).
    public static func file(name: String, bones: [Bone], hips: [[Double]], fps: Double, model: String, credit: [String: JSONValue] = [:],
                            copyright: String? = nil, generator: String = "MESKit") -> GLB {
        var asset: [String: JSONValue] = ["version": "2.0", "generator": .string(generator)]
        if let copyright { asset["copyright"] = .string(copyright) }
        var g = GLB(json: ["asset": .object(asset), "scene": 0, "scenes": [["nodes": [0]]], "extensionsUsed": [.string(vrmAnimation)]])
        g.mesExtras = credit.merging(["ai_generated": true, "model": .string(model)]) { $1 }
        let place = Dictionary(uniqueKeysWithValues: bones.enumerated().map { ($1.name, $0) })
        for b in bones {
            let children = bones.indices.filter { bones[$0].parent == b.name }.map { JSONValue.number(Double($0)) }
            var node: [String: JSONValue] = ["name": .string(b.name), "translation": .array(b.offset.map { .number($0) })]
            if !children.isEmpty { node["children"] = .array(children) }
            g.append("nodes", .object(node))
        }
        func floats(_ v: [[Double]], _ type: String, bounds: Bool = false) -> JSONValue {
            .number(Double(g.addFloats(v.map { $0.map { Float($0) } }, type: type, bounds: bounds, target: nil)))
        }
        let time = floats(hips.indices.map { [Double($0) / fps] }, "SCALAR", bounds: true)
        var samplers: [JSONValue] = [["input": time, "output": floats(hips, "VEC3"), "interpolation": "LINEAR"]]
        var channels: [JSONValue] = [["sampler": 0, "target": ["node": 0, "path": "translation"]]]
        for (i, b) in bones.enumerated() {
            channels.append(["sampler": .number(Double(samplers.count)), "target": ["node": .number(Double(i)), "path": "rotation"]])
            samplers.append(["input": time, "output": floats(b.turns, "VEC4"), "interpolation": "LINEAR"])
        }
        g.append("animations", ["name": .string(name), "samplers": .array(samplers), "channels": .array(channels)])
        g.json["extensions"] = [vrmAnimation: ["specVersion": "1.0", "humanoid": ["humanBones": .object(place.mapValues { ["node": .number(Double($0))] })]]]
        return g
    }
}

extension JobResult {
    /// The motion outputs (RFC 0016), in index order.
    public var motions: [Output] { outputs.filter(\.isMotion) }
    /// The `contacts` that came inline (Motion §3.1); a long clip's are in the output's file only.
    public var contacts: MotionContacts? {
        guard let value = outputs.first(where: { $0.name == MotionProfile.Output.contacts })?.value,
              let data = try? MESJSON.encoder.encode(value) else { return nil }
        return try? MESJSON.decoder.decode(MotionContacts.self, from: data)
    }
    /// The stretches in which the person was lost (Motion §3.1), in seconds of the video.
    public var personLost: [MotionSpan] { MotionSpan.list(effective[MotionProfile.Effective.lost]) ?? [] }
}
