import Foundation
import MESClientKit
import MESCore
import MESInProcess
import MockEngineCore
import Testing

// Motion 0.1 for clients (RFC 0016): the clip saved as .vrma, though its media type is a mesh's, with its contacts beside it.

@Suite("MESClientKit: motions", .serialized)
struct MotionClientTests {
    @Test("downloadMotion and downloadAll save a .vrma and the contacts; a mesh keeps .glb")
    func download() async throws {
        let engine = try await InProcessEngine.start(engine: MockMediaEngine(), configuration: freshConfig())
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("motion-client-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let video = dir.appendingPathComponent("wave.mp4")
        try await Clips.write(DrawnPeople.clip(), to: video)
        let job = try await engine.run(JobRequest(operation: "motion.capture", inputs: ["video": .one(.inline(mediaType: "video/mp4", data: try Data(contentsOf: video)))]))
        #expect(job.outcome == .succeeded, "\(job.error?.message ?? "")")
        let files = try #require(try await engine.downloadMotion(job, to: dir))
        #expect(files.motion.lastPathComponent == "\(job.id).vrma" && files.contacts?.lastPathComponent == "\(job.id)-contacts.json")
        let read = try MotionFile(data: Data(contentsOf: files.motion))
        let facts = try read.facts()
        #expect(read.problems(fingers: false).isEmpty && facts.frames == job.result?.motions.first?.frames)
        let contacts = try MESJSON.decoder.decode(MotionContacts.self, from: Data(contentsOf: try #require(files.contacts)))
        #expect(contacts == job.result?.contacts)
        #expect(MediaType.infer(files.motion) == "model/gltf-binary" && MediaType.fileExtension("model/gltf-binary") == "glb")
        #expect(MediaType.fileExtension(of: Output(index: 0, name: "mesh", kind: .mesh, mediaType: "model/gltf-binary", bytes: 1, sha256: "", href: "")) == "glb")
        let none = Job(id: "j", operation: "image.generate", state: .holding, retention: .init(recordExpiresAt: Date()), createdAt: Date(), updatedAt: Date())
        #expect(try await engine.downloadMotion(none, to: dir) == nil)
        await engine.stop()
    }
}
