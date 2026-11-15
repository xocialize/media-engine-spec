import Foundation
@testable import MESCore
import Testing

// Base §7.1 (AB-A-0245): a job request's members are the ones Base defines; another is named, so an engine can refuse it.

@Suite("MESCore: a job request's members")
struct JobRequestFieldsTests {
    @Test("The members are the schema's; a body with another names it, the first by name")
    func unknownField() throws {
        let schema = try MESJSON.decoder.decode(JSONValue.self, from: Data(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("schemas/v0/base/job-request.schema.json")))
        #expect(Set(JobRequest.fields) == Set(schema["properties"]?.objectValue?.keys.map { $0 } ?? []))
        func body(_ json: String) -> Data { Data(json.utf8) }
        #expect(JobRequest.unknownField(in: body(#"{"operation": "image.generate", "params": {"seed": 1}, "client_ref": "a"}"#)) == nil)
        #expect(JobRequest.unknownField(in: body(#"{"operation": "image.generate", "model_params": {"x-ripple.sources": 8}}"#)) == "model_params")
        #expect(JobRequest.unknownField(in: body(#"{"operation": "image.generate", "zeta": 1, "alpha": 2}"#)) == "alpha")
        // Not an object, or not JSON: decoding refuses those.
        #expect(JobRequest.unknownField(in: body("[1, 2]")) == nil && JobRequest.unknownField(in: body("{\"operation\":")) == nil)
    }
}
