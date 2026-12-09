import Foundation
@testable import MESConformance
import MESCore
@testable import MESEngineCore
import MESEngineKit
@testable import MockEngineCore
import Testing

// RFC 0015: mesh.generate reports the camera through which the model read the picture (effective.camera), in the
// returned file's frame after placement (Gaea AB-A-0396, for vrmx-studio's AB-A-0394). The mock passes MESH-019, and
// engines that get the frame or the layout wrong fail it.

/// A generate engine whose camera rewrites `effective.camera` on every result.
struct CameraRewriter: MediaEngine {
    let rewrite: @Sendable (MeshCamera) -> MeshCamera
    func descriptors() async -> [Descriptor] { [MockMeshEngine.descriptor("mesh.generate")] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockMeshEngine().run(context)
        if let camera = MeshCamera(output.effective[MeshProfile.Effective.camera]) {
            output.effective[MeshProfile.Effective.camera] = rewrite(camera).json
        }
        return output
    }
}

/// A generate engine that drops the camera from every result, warning `camera_unavailable` or not, or warns it beside
/// the camera (v0.20.1).
struct CameraDropper: MediaEngine {
    let drop: Bool, warn: Bool
    func descriptors() async -> [Descriptor] { [MockMeshEngine.descriptor("mesh.generate")] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockMeshEngine().run(context)
        guard output.effective[MeshProfile.Effective.camera] != nil else { return output }
        if drop { output.effective[MeshProfile.Effective.camera] = nil }
        if warn {
            output.warnings.append(Warning(code: MeshProfile.WarningCode.cameraUnavailable,
                                           message: "The matte found nothing; the whole picture was stretched to the model's square, so no camera maps it."))
        }
        return output
    }
}

@Suite("RFC 0015: mesh.generate reports the picture's camera", .serialized)
struct MeshCameraTests {
    func wire(_ port: Int) -> Wire { Wire(baseURL: URL(string: "http://127.0.0.1:\(port)/mes/v0")!) }
    func run(_ engine: some MediaEngine) async throws -> ConformanceReport {
        var report: ConformanceReport?
        try await serve(mockConfig(), engine: engine) { port in
            report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["MESH-019"])
        }
        return try #require(report)
    }

    @Test("The mock passes MESH-019: mock-trellis reports a camera composed with its placement, mock-mesh-open none")
    func mockPasses() async throws {
        let report = try await run(MockMeshEngine())
        #expect(report.failed == 0, "\(failures(report))")
        #expect(report.results.map(\.status) == [.pass])
        let detail = report.results.first?.detail ?? ""
        #expect(detail.hasPrefix("mock-trellis: 40.0° over crop ") && detail.contains("composed with placement")
                && detail.hasSuffix("mock-mesh-open: none, as it states"), "\(detail)")
    }

    @Test("A camera left where the model put it, not composed with the placement, fails MESH-019")
    func uncomposedFails() async throws {
        let report = try await run(CameraRewriter { MeshCamera(fovX: $0.fovX, position: [0, 0, 2.5], crop: $0.crop) })
        #expect(report.results.first?.status == .fail)
        #expect(report.results.first?.detail?.contains("the placement isn't composed into to_mesh") == true, "\(report.results.first?.detail ?? "")")
    }

    @Test("A column-major (transposed) matrix, a scaled one and a camera behind the mesh fail MESH-019")
    func wrongMatricesFail() async throws {
        let transposed = try await run(CameraRewriter { c in
            MeshCamera(fovX: c.fovX, toMesh: (0..<16).map { c.toMesh[($0 % 4) * 4 + $0 / 4] }, crop: c.crop)
        })
        #expect(transposed.results.first?.detail?.contains("last row") == true, "\(transposed.results.first?.detail ?? "")")
        let scaled = try await run(CameraRewriter { c in
            var m = c.toMesh
            for i in [0, 5, 10] { m[i] *= 0.5 }
            return MeshCamera(fovX: c.fovX, toMesh: m, crop: c.crop)
        })
        #expect(scaled.results.first?.detail?.contains("isn't orthonormal") == true, "\(scaled.results.first?.detail ?? "")")
        let behind = try await run(CameraRewriter { c in
            // Turned to face away from the object: a half turn about Y.
            MeshCamera(fovX: c.fovX, rotation: [-1, 0, 0, 0, 1, 0, 0, 0, -1], position: c.position, crop: c.crop)
        })
        #expect(behind.results.first?.detail?.contains("is behind the camera") == true, "\(behind.results.first?.detail ?? "")")
    }

    @Test("v0.20.1: no camera with camera_unavailable passes MESH-019; no camera without it, or a camera beside it, fails")
    func cameraUnavailable() async throws {
        let dropped = try await run(CameraDropper(drop: true, warn: true))
        #expect(dropped.results.first?.status == .pass, "\(failures(dropped))")
        #expect(dropped.results.first?.detail?.hasPrefix("mock-trellis: no camera, camera_unavailable") == true, "\(dropped.results.first?.detail ?? "")")
        let silent = try await run(CameraDropper(drop: true, warn: false))
        #expect(silent.results.first?.status == .fail)
        #expect(silent.results.first?.detail?.contains("doesn't warn camera_unavailable") == true, "\(silent.results.first?.detail ?? "")")
        let both = try await run(CameraDropper(drop: false, warn: true))
        #expect(both.results.first?.status == .fail)
        #expect(both.results.first?.detail?.contains("beside it") == true, "\(both.results.first?.detail ?? "")")
        #expect(MeshProfile.WarningCode.cameraUnavailable == "camera_unavailable")
    }

    @Test("An engine without supports.camera on any generate offer skips MESH-019")
    func skippedWithoutTheKey() async throws {
        let report = try await run(MockImageEngine())
        #expect(report.results.first?.status == .skip, "\(report.results.map(\.status))")
    }

    @Test("The mock's camera: valid by $defs/camera, its crop padded past the cut-out ball's edges, the object in view")
    func mockCamera() async throws {
        try await serve(mockConfig(), engine: MockMeshEngine()) { port in
            let w = wire(port)
            let request = JobRequest(operation: "mesh.generate",
                                     inputs: ["image": .one(.inline(mediaType: "image/png", data: Fixtures.ball(transparent: true)))],
                                     params: ["max_faces": 320, "quality": "draft"], model: "mock-trellis")
            let reply = try await w.json("POST", "jobs", request)
            #expect(reply.status == 201, "\(String(decoding: reply.body, as: UTF8.self))")
            let done = try await w.send("GET", "jobs/\(try reply.decode(Job.self).id)?wait=20")
            let body = try #require(done.json)
            try Schemas().require(body, "base/job.schema.json", "the held job")
            let value = try #require(body["result"]?["effective"]?["camera"])
            try Schemas().require(value, "profiles/mesh/vocabulary.schema.json#/$defs/camera", "effective.camera")
            let camera = try #require(MeshCamera(value))
            #expect(camera.problems().isEmpty, "\(camera.problems())")
            #expect(camera.crop[0] < 0 && camera.crop[0] + camera.crop[2] > 256, "\(camera.crop)")
            // The origin (the centred mesh's middle) lands in the middle of the picture.
            let centre = try #require(camera.project([0, 0, 0]))
            #expect(abs(centre.u - 128) < 2 && abs(centre.v - 128) < 2, "\(centre)")
        }
    }

    @Test("MeshCamera: JSON both ways, the pinhole, projection, placement, and what problems catches")
    func meshCamera() throws {
        let c = MeshCamera(fovX: 90, position: [1, 2, 5], crop: [-10, 20, 200, 100])
        #expect(c.toMesh == [1, 0, 0, 1, 0, 1, 0, 2, 0, 0, 1, 5, 0, 0, 0, 1])
        #expect(MeshCamera(c.json) == c && c.problems().isEmpty)
        let k = c.intrinsics
        #expect(abs(k.fx - 100) < 1e-9 && k.fy == k.fx && k.cx == 90 && k.cy == 70)
        // Straight ahead lands on the crop's centre; at 45° right, on its right edge; up is towards the top.
        let ahead = try #require(c.project([1, 2, 0]))
        #expect(abs(ahead.u - 90) < 1e-9 && abs(ahead.v - 70) < 1e-9)
        let right = try #require(c.project([6, 2, 0]))
        #expect(abs(right.u - 190) < 1e-9)
        let up = try #require(c.project([1, 3, 0]))
        #expect(up.v < 70)
        #expect(c.project([1, 2, 6]) == nil)                       // behind it
        // Placement: s·c + t, the rotation unchanged.
        let placed = c.placed(scale: 0.5, offset: [0, 1, -1])
        #expect(placed.position == [0.5, 2, 1.5] && placed.rotation == c.rotation && placed.crop == c.crop)
        // Problems.
        #expect(MeshCamera(fovX: 180, position: [0, 0, 0], crop: [0, 0, 1, 1]).problems().first?.contains("fov_x_deg") == true)
        #expect(MeshCamera(fovX: 40, position: [0, 0, 0], crop: [0, 0, 0, 1]).problems().first?.contains("crop") == true)
        #expect(MeshCamera(fovX: 40, rotation: [1, 0, 0, 0, 1, 0, 0, 0, -1], position: [0, 0, 0], crop: [0, 0, 1, 1])
            .problems().contains { $0.contains("determinant") })
        #expect(MeshCamera(["fov_x_deg": 40, "to_mesh": [1, 2, 3], "crop": [0, 0, 1, 1]]) == nil)
        #expect(MeshCamera(["fov_x_deg": 40, "to_mesh": .array(c.toMesh.map { .number($0) }), "crop": [0, 0, 1, 1], "extra": 1]) == nil)
    }

    @Test("The schema: $defs/camera takes the mock's shape and refuses a wrong count, a 180° view and an extra key")
    func schema() throws {
        let good = MeshCamera(fovX: 40, position: [0, 0, 2], crop: [0, 0, 256, 256]).json
        try Schemas().require(good, "profiles/mesh/vocabulary.schema.json#/$defs/camera", "a camera")
        var bad: [JSONValue] = []
        for (key, value) in [("fov_x_deg", JSONValue.number(180)), ("fov_x_deg", 0), ("to_mesh", [1, 0, 0]), ("crop", [0, 0, 1]), ("extra", true)] {
            guard case .object(var o) = good else { continue }
            o[key] = value
            bad.append(.object(o))
        }
        for value in bad {
            #expect(throws: (any Error).self, "\(value)") {
                try Schemas().require(value, "profiles/mesh/vocabulary.schema.json#/$defs/camera", "a bad camera")
            }
        }
        let supports: JSONValue = ["camera": true, "background_removal": true]
        try Schemas().require(supports, "profiles/mesh/supports.schema.json#/$defs/generate_supports", "supports")
        #expect(throws: (any Error).self) {
            try Schemas().require(["camera": "yes"], "profiles/mesh/supports.schema.json#/$defs/generate_supports", "supports")
        }
    }
}
