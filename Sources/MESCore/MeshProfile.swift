import Foundation

/// The Mesh profile 0.1 (spec/profiles/mesh.md, RFCs 0007 and 0009): the operations table, the vocabulary names, the
/// `supports` keys and limit fields, the skeleton templates, the parts, and the conventions' constants.
public enum MeshProfile {
    public static let id = "mesh"
    public static let version = "0.1"
    /// The media type meshes travel as (§1.1).
    public static let mediaType = "model/gltf-binary"

    /// The vocabulary names (§2). Descriptor params for these concepts MUST use these names.
    public enum Param {
        public static let seed = "seed", quality = "quality", resolution = "resolution", maxFaces = "max_faces"
        public static let texture = "texture", textureSize = "texture_size", background = "background"
        public static let placement = "placement", size = "size_m", onFlat = "on_flat", skeleton = "skeleton"
        /// `mesh.generate_part` (§3.3, RFC 0009).
        public static let part = "part", subjectBox = "subject_box", physics = "physics"
    }

    /// The operations' input and output names (§3).
    public enum Input {
        public static let image = "image", mesh = "mesh"
        /// The rigged GLB or `.vrm` a part goes on (§3.3).
        public static let body = "body"
    }
    public enum Output {
        public static let mesh = "mesh", preview = "preview"
    }

    /// `texture` (§1.5): an atlas, colour per vertex, or neither (`none`, RFC 0009).
    public static let textures = ["atlas", "vertex_colors", "none"]
    /// `texture: none`: no texture and no `COLOR_0`, a plain material.
    public static let noTexture = "none"
    /// `texture_size` (§2).
    public static let textureSizes = [256, 512, 1024, 2048, 4096, 8192]
    /// `background` (§3.1), and what `effective.background` reports.
    public static let backgrounds = ["remove", "keep"]
    public static let alpha = "alpha"
    /// `placement` (§1.4).
    public static let placements = ["centered", "grounded"]
    /// `on_flat` (§1.8).
    public static let onFlatModes = ["warn", "fail"]
    /// The material maps an offer may write (`supports.maps`).
    public static let maps = ["base_color", "metallic_roughness", "normal", "emissive"]

    /// A result whose thinnest extent is under this fraction of its longest is flat (§1.8; AB-R-0059).
    public static let flatRatio = 0.08
    /// The preview's smallest side (§1.7).
    public static let minPreviewSize = 512

    /// Warning codes the profile adds (§5).
    public enum WarningCode {
        public static let flatResult = "flat_result", facesReduced = "faces_reduced", textureReduced = "texture_reduced"
        public static let backgroundKept = "background_kept", jointsDropped = "joints_dropped", skinReplaced = "skin_replaced"
        public static let animationsDropped = "animations_dropped"
        /// An offer with `supports.camera` has no camera that maps the picture on this run, so `effective.camera` is
        /// absent (§3.1, RFC 0015 as amended in v0.20.1). Never beside a camera.
        public static let cameraUnavailable = "camera_unavailable"
    }

    /// Error reasons the profile registers (§5).
    public enum Reason {
        /// With `input_invalid`: a flat result refused by `on_flat: fail`.
        public static let degenerateResult = "degenerate_result"
    }

    /// Progress phases (§1.15).
    public enum Phase {
        public static let matting = "matting", structure = "structure", shape = "shape", texture = "texture"
        public static let decimate = "decimate", export = "export", render = "render", skeleton = "skeleton", skin = "skin"
    }

    /// `supports` keys the profile defines (§4.1). Base defines `stream`, `seed` and `voices`.
    public enum SupportsKey {
        public static let backgroundRemoval = "background_removal", resolutions = "resolutions", textures = "textures"
        public static let textureSizes = "texture_sizes", maps = "maps", skeletons = "skeletons"
        public static let autoSkeleton = "auto_skeleton", maxInfluences = "max_influences", deterministic = "deterministic"
        /// `mesh.generate_part` (§4.1, RFC 0009): the parts an offer makes (required, the first the default), what it does
        /// with a `subject_box` (`SubjectBoxSupport`), and whether it makes spring bones.
        public static let parts = "parts", subjectBox = "subject_box", physics = "physics"
        /// `mesh.generate` (§3.1, §4.1, RFC 0015): a Fact, the offer reads the picture through a pinhole camera and
        /// reports it as `effective.camera` (`MeshCamera`).
        public static let camera = "camera"
    }

    /// Keys of a result's `effective` the profile defines beyond the vocabulary names.
    public enum Effective {
        /// `mesh.generate` (§3.1, RFC 0015): the camera through which the model read the picture, `MeshCamera.json`.
        public static let camera = "camera"
    }

    /// Limit fields the profile defines (§4.2).
    public enum LimitField {
        public static let minFaces = "min_faces", maxFaces = "max_faces", maxTextureSize = "max_texture_size"
        public static let maxInputFaces = "max_input_faces", maxJoints = "max_joints"
    }

    /// The registered skeleton templates (§3.2).
    public enum Skeleton {
        public static let vrmHumanoid = "vrm_humanoid"
    }

    /// The registered parts (§3.3, RFC 0009). `garment` and `accessory` are reserved for the first models that make them.
    public enum Part {
        /// The character's hair, hung from the body's head bone.
        public static let hair = "hair"
    }
    /// The registered parts, from the vocabulary.
    public static var parts: [String] { vocabulary["$defs"]?["part_kind"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? [Part.hair] }

    /// The VRM humanoid bone a registered part hangs from (§3.3): `head` for `hair`. Nil for a part the profile doesn't
    /// register.
    public static func humanoidBone(part: String) -> String? { part == Part.hair ? "head" : nil }

    /// `supports.subject_box` (§3.3): what an offer does with a box.
    public enum SubjectBoxSupport: String, Sendable {
        /// The model doesn't locate the part: a request must carry a box.
        case required
        /// The model locates the part itself, and a box overrides that.
        case optional
    }

    /// The glTF extension a part's physics travels in (§3.3): in `extensionsUsed`, never `extensionsRequired`.
    public static let springBoneExtension = "VRMC_springBone"

    /// A template's joint names, root first (§3.2), from the vocabulary; nil for one the profile doesn't register.
    public static func joints(template: String) -> [String]? {
        guard template == Skeleton.vrmHumanoid else { return nil }
        return vocabulary["$defs"]?["vrm_humanoid_joints"]?["const"]?.arrayValue?.compactMap(\.stringValue)
    }

    /// The bundled copy of schemas/v0/profiles/mesh/operations.json (a test keeps the two identical).
    public static let operations: ProfileTable = .bundled("mesh-operations")

    /// The bundled copy of schemas/v0/profiles/mesh/vocabulary.schema.json.
    public static let vocabulary: JSONValue = ProfileTable.bundledVocabulary("mesh-vocabulary")

    /// The vocabulary definition for a parameter name, with every `$ref` inlined (as `ImageProfile.vocabularySchema`).
    public static func vocabularySchema(_ name: String, operation: String) -> JSONValue? {
        operations.vocabularySchema(name, operation: operation, vocabulary: vocabulary)
    }

    /// How to place a result (§1.4): the uniform scale and then the offset that put `bounds` centred on the origin (or
    /// standing on Y = 0 when `grounded`) with its longest extent `size` metres. Apply as `p * scale + offset`.
    public static func placement(_ bounds: MeshBounds, grounded: Bool, size: Double) -> (scale: Double, offset: [Double]) {
        let longest = bounds.extents.max() ?? 0
        let scale = longest > 0 ? size / longest : 1
        let c = bounds.center
        var offset = c.map { -$0 * scale }
        if grounded { offset[1] = -bounds.min[1] * scale }
        return (scale, offset)
    }

    /// The text a generated mesh's preview carries in its PNG `Comment` (§1.11).
    public static func disclosure(model: String) -> String { "AI-generated with \(model)." }
}

/// `subject_box` (Mesh §2, §3.3, RFC 0009): where in the picture a part is read from, in shares of the upright image from
/// its top-left corner.
public struct SubjectBox: Sendable, Equatable {
    public var x: Double, y: Double, width: Double, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// From a request's value. Nil when it isn't `{x, y, width, height}`, four finite numbers and nothing else.
    public init?(_ value: JSONValue?) {
        guard let box = value?.objectValue, Set(box.keys) == ["x", "y", "width", "height"],
              let x = box["x"]?.numberValue, let y = box["y"]?.numberValue,
              let width = box["width"]?.numberValue, let height = box["height"]?.numberValue,
              [x, y, width, height].allSatisfy(\.isFinite) else { return nil }
        self.init(x: x, y: y, width: width, height: height)
    }

    /// What is wrong with a request's `subject_box`, or nil: it must be four numbers, have some area and lie inside the
    /// image (400 `invalid_request`).
    public static func problem(_ value: JSONValue?) -> String? {
        guard let box = SubjectBox(value) else {
            return "subject_box is {x, y, width, height}, each a number from 0 to 1 of the image."
        }
        return box.problem
    }

    /// Why the box isn't one, or nil. A hair's breadth past the edge (rounding) is let through.
    public var problem: String? {
        let slack = 1e-9
        guard x >= 0, y >= 0, width > 0, height > 0, x + width <= 1 + slack, y + height <= 1 + slack else {
            return "subject_box must have some area and lie inside the image (0 to 1 from its top-left corner)."
        }
        return nil
    }

    public var json: JSONValue { ["x": .number(x), "y": .number(y), "width": .number(width), "height": .number(height)] }

    /// The box in pixels of an upright image `width` × `height`, as `(x0, y0, x1, y1)`: left and top rounded down, right
    /// and bottom up, kept inside the image and at least a pixel each way.
    public func pixels(width w: Int, height h: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
        let x0 = max(0, min(w - 1, Int((x * Double(w)).rounded(.down)))), y0 = max(0, min(h - 1, Int((y * Double(h)).rounded(.down))))
        let x1 = max(x0 + 1, min(w, Int(((x + width) * Double(w)).rounded(.up))))
        let y1 = max(y0 + 1, min(h, Int(((y + height) * Double(h)).rounded(.up))))
        return (x0, y0, x1, y1)
    }
}

/// `effective.camera` (Mesh §3.1, RFC 0015): the pinhole camera through which a `mesh.generate` model read the picture.
public struct MeshCamera: Sendable, Equatable {
    /// The horizontal field of view in degrees, 0 < `fovX` < 180, spanning the crop's width.
    public var fovX: Double
    /// The camera-to-world matrix, 16 numbers, row-major (the translation at 3, 7, 11; the last row 0, 0, 0, 1), in the
    /// returned file's scene frame after every node transform and the §1.4 placement. glTF's camera convention: it looks
    /// down its −Z with +Y up and +X to the picture's right. Rigid: the upper 3×3 is a rotation.
    public var toMesh: [Double]
    /// `[x, y, w, h]`: the region of the input picture the image plane spans, in pixels of the upright input as sent, from
    /// its top-left corner. `w` and `h` > 0; it may reach past the picture's edges.
    public var crop: [Double]

    public init(fovX: Double, toMesh: [Double], crop: [Double]) {
        self.fovX = fovX; self.toMesh = toMesh; self.crop = crop
    }

    /// A camera at `position`, rotated by `rotation` (row-major 3×3, camera axes to world), as `toMesh` holds it.
    public init(fovX: Double, rotation: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1], position: [Double], crop: [Double]) {
        precondition(rotation.count == 9 && position.count == 3)
        self.init(fovX: fovX, toMesh: [rotation[0], rotation[1], rotation[2], position[0],
                                       rotation[3], rotation[4], rotation[5], position[1],
                                       rotation[6], rotation[7], rotation[8], position[2],
                                       0, 0, 0, 1], crop: crop)
    }

    /// From a result's `effective.camera`. Nil when it isn't `{fov_x_deg, to_mesh, crop}` with a number for the field of
    /// view, 16 for the matrix and 4 for the crop, all finite, and nothing else. `problems` says whether it is valid.
    public init?(_ value: JSONValue?) {
        guard let o = value?.objectValue, Set(o.keys) == ["fov_x_deg", "to_mesh", "crop"],
              let fov = o["fov_x_deg"]?.numberValue,
              let m = o["to_mesh"]?.arrayValue?.compactMap(\.numberValue), m.count == 16, o["to_mesh"]?.arrayValue?.count == 16,
              let c = o["crop"]?.arrayValue?.compactMap(\.numberValue), c.count == 4, o["crop"]?.arrayValue?.count == 4,
              ([fov] + m + c).allSatisfy(\.isFinite) else { return nil }
        self.init(fovX: fov, toMesh: m, crop: c)
    }

    public var json: JSONValue {
        ["fov_x_deg": .number(fovX), "to_mesh": .array(toMesh.map { .number($0) }), "crop": .array(crop.map { .number($0) })]
    }

    /// The camera's place in the scene: `toMesh`'s translation.
    public var position: [Double] { toMesh.count == 16 ? [toMesh[3], toMesh[7], toMesh[11]] : [] }
    /// The camera's rotation, row-major 3×3 (its axes, as columns, in the scene).
    public var rotation: [Double] {
        toMesh.count == 16 ? [toMesh[0], toMesh[1], toMesh[2], toMesh[4], toMesh[5], toMesh[6], toMesh[8], toMesh[9], toMesh[10]] : []
    }

    /// What is wrong with it, or nothing: the field of view in (0, 180), the crop's `w` and `h` > 0, and the matrix rigid
    /// (last row 0, 0, 0, 1, the 3×3 orthonormal with determinant +1), each within `tolerance`.
    public func problems(tolerance: Double = 1e-3) -> [String] {
        var out: [String] = []
        if !(fovX > 0 && fovX < 180) { out.append("fov_x_deg is \(fovX), not between 0 and 180") }
        if crop.count != 4 { out.append("crop has \(crop.count) numbers, not 4") } else if !(crop[2] > 0 && crop[3] > 0) {
            out.append("crop's width and height are \(crop[2]) and \(crop[3]); both must be above 0")
        }
        guard toMesh.count == 16 else { return out + ["to_mesh has \(toMesh.count) numbers, not 16"] }
        let last = Array(toMesh[12...])
        if zip(last, [0.0, 0, 0, 1]).contains(where: { abs($0 - $1) > tolerance }) {
            out.append("to_mesh's last row is \(last), not 0, 0, 0, 1 (row-major, the translation at 3, 7, 11)")
        }
        let r = rotation
        func column(_ j: Int) -> [Double] { [r[j], r[3 + j], r[6 + j]] }
        func dot(_ a: [Double], _ b: [Double]) -> Double { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
        var orthonormal = true
        for i in 0..<3 { for j in i..<3 where abs(dot(column(i), column(j)) - (i == j ? 1 : 0)) > tolerance { orthonormal = false } }
        if !orthonormal { out.append("to_mesh's 3×3 isn't orthonormal: the camera's pose is a rotation and a translation, never scaled") }
        let det = r[0] * (r[4] * r[8] - r[5] * r[7]) - r[1] * (r[3] * r[8] - r[5] * r[6]) + r[2] * (r[3] * r[7] - r[4] * r[6])
        if abs(det - 1) > tolerance * 3 { out.append("to_mesh's 3×3 has determinant \(det), not +1") }
        return out
    }

    /// The camera after the §1.4 placement `p · scale + offset` (`MeshProfile.placement`): its position becomes
    /// `scale · c + offset` and its rotation is unchanged. An engine that places a model's result composes the model's
    /// camera with this.
    public func placed(scale: Double, offset: [Double]) -> MeshCamera {
        precondition(offset.count == 3 && toMesh.count == 16)
        var m = toMesh
        for (k, i) in [3, 7, 11].enumerated() { m[i] = toMesh[i] * scale + offset[k] }
        return MeshCamera(fovX: fovX, toMesh: m, crop: crop)
    }

    /// The pinhole in the input's pixels: `fx = fy = (w/2) / tan(fov_x_deg/2)`, `cx = x + w/2`, `cy = y + h/2`.
    public var intrinsics: (fx: Double, fy: Double, cx: Double, cy: Double) {
        let f = crop[2] / 2 / tan(fovX * .pi / 360)
        return (f, f, crop[0] + crop[2] / 2, crop[1] + crop[3] / 2)
    }

    /// A scene point in the camera's frame: `inverse(toMesh) · p` (rigid, so `Rᵀ · (p − c)`). In front when `z < 0`.
    public func cameraFrame(_ p: [Double]) -> [Double] {
        let r = rotation, c = position
        let d = (0..<3).map { p[$0] - c[$0] }
        return (0..<3).map { j in r[j] * d[0] + r[3 + j] * d[1] + r[6 + j] * d[2] }
    }

    /// Where a scene point lands in the input picture, in its pixels from the top-left corner, or nil when it is not in
    /// front of the camera.
    public func project(_ p: [Double]) -> (u: Double, v: Double)? {
        let q = cameraFrame(p)
        guard q[2] < 0 else { return nil }
        let k = intrinsics
        return (k.cx + k.fx * q[0] / -q[2], k.cy - k.fy * q[1] / -q[2])
    }
}

extension GLB {
    /// The node a VRM maps to a humanoid bone (`head`, `hips`, …): VRM 1.0's `VRMC_vrm`, else VRM 0.x's `VRM`. Nil when
    /// the file is no VRM or has no such bone.
    public func humanoidBone(_ bone: String) -> Int? {
        let extensions = json["extensions"]
        if let node = extensions?["VRMC_vrm"]?["humanoid"]?["humanBones"]?[bone]?["node"]?.intValue { return node }
        return extensions?["VRM"]?["humanoid"]?["humanBones"]?.arrayValue?
            .first { $0["bone"]?.stringValue == bone }?["node"]?.intValue
    }

    /// The bone of a body a part hangs from (Mesh §3.3): the VRM humanoid bone where the body is a VRM, else a node
    /// whose name ends in the bone's name, whatever its case (`J_Bip_C_Head`, `mixamorig:Head`). Returns the node, its
    /// name, and its global transform at rest (column-major 4×4). Nil when the body has none.
    public func bodyBone(for part: String) -> (node: Int, name: String, world: [Double])? {
        guard let bone = MeshProfile.humanoidBone(part: part) else { return nil }
        let nodes = array("nodes")
        let found = humanoidBone(bone) ?? nodes.firstIndex { ($0["name"]?.stringValue ?? "").lowercased().hasSuffix(bone) }
        guard let node = found, nodes.indices.contains(node) else { return nil }
        return (node, nodes[node]["name"]?.stringValue ?? bone, worldMatrix(node: node))
    }

    /// A node's global transform (column-major 4×4): its own and every ancestor's, whether or not a scene lists it.
    public func worldMatrix(node: Int) -> [Double] {
        let nodes = array("nodes")
        var parent: [Int: Int] = [:]
        for (i, n) in nodes.enumerated() { for c in n["children"]?.arrayValue?.compactMap(\.intValue) ?? [] { parent[c] = i } }
        guard nodes.indices.contains(node) else { return Matrix.identity }
        var world = Matrix.local(nodes[node].objectValue ?? [:]), at = node, hops = 0
        while let up = parent[at], hops < nodes.count {
            world = Matrix.multiply(Matrix.local(nodes[up].objectValue ?? [:]), world)
            at = up
            hops += 1
        }
        return world
    }
}

extension JobResult {
    /// The mesh outputs (RFC 0007), in index order.
    public var meshes: [Output] { outputs.filter(\.isMesh) }

    /// The still that comes with a mesh output (Mesh §1.7): the `preview` image output, for clients without a 3D viewer.
    public func preview(for mesh: Output? = nil) -> Output? {
        outputs.first { $0.name == MeshProfile.Output.preview && $0.kind == .image }
    }
}
