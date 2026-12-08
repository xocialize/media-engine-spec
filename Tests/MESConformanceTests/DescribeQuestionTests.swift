import Foundation
@testable import MESConformance
import MESCore
@testable import MESEngineCore
import MESEngineKit
@testable import MockEngineCore
import Testing

// RFC 0014 against the mock over HTTP: image.describe takes a free question and answers it as text, with the reply
// parsed into `json` when it is a JSON object or array (AB-A-0391, for vrmx-studio's AB-A-0390 through Gaea). And
// engines that get it wrong failing IMAGE-023.

/// A describe engine that ignores a question and captions anyway: IMAGE-023 must catch it.
struct DeafDescriber: MediaEngine {
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor(ImageProfile.describe)] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockImageEngine().run(context)
        for i in output.outputs.indices where output.outputs[i].name == ImageProfile.Output.description {
            output.outputs[i].value = ["caption": "A red ball.", "alt_text": "A red ball", "tags": ["ball", "red"], "language": "en"]
        }
        return output
    }
}

/// A describe engine that answers in JSON and leaves `json` out: IMAGE-023 must catch it.
struct UnparsedDescriber: MediaEngine {
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor(ImageProfile.describe)] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockImageEngine().run(context)
        for i in output.outputs.indices where output.outputs[i].name == ImageProfile.Output.description {
            if case .object(var object)? = output.outputs[i].value { object["json"] = nil; output.outputs[i].value = .object(object) }
        }
        return output
    }
}

@Suite("RFC 0014: image.describe answers a question", .serialized)
struct DescribeQuestionTests {
    func wire(_ port: Int) -> Wire { Wire(baseURL: URL(string: "http://127.0.0.1:\(port)/mes/v0")!) }
    func describe(_ question: String?, model: String? = nil, language: String? = nil) -> JobRequest {
        var inputs: [String: RequestInput] = ["image": .one(.inline(mediaType: "image/png", data: Fixtures.ball()))]
        if let question { inputs[ImageProfile.Input.question] = .text(question) }
        return JobRequest(operation: ImageProfile.describe, inputs: inputs, params: language.map { ["language": .string($0)] }, model: model)
    }
    func held(_ w: Wire, _ request: JobRequest) async throws -> JSONValue {
        let reply = try await w.json("POST", "jobs", request)
        #expect(reply.status == 201, "\(String(decoding: reply.body, as: UTF8.self))")
        let done = try await w.send("GET", "jobs/\(try reply.decode(Job.self).id)?wait=10")
        let body = try #require(done.json)
        try Schemas().require(body, "base/job.schema.json", "the held job")
        return body
    }
    func description(_ body: JSONValue) -> JSONValue? {
        body["result"]?["outputs"]?.arrayValue?.first { $0["name"] == "description" }?["value"]
    }

    @Test("The mock passes IMAGE-023: the default answers, the captioner is refused, an empty question is 400")
    func mockPasses() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["IMAGE-023"])
            #expect(report.failed == 0, "\(failures(report))")
            #expect(report.results.map(\.status) == [.pass])
            #expect(report.results.first?.detail == "answered: mock (json); refused: an empty question (400), a question to mock-captioner (422).",
                    "\(report.results.first?.detail ?? "")")
        }
    }

    @Test("An engine that captions beside a question, or leaves json out of a JSON reply, fails IMAGE-023")
    func wrongEnginesFail() async throws {
        try await serve(mockConfig(), engine: DeafDescriber()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["IMAGE-023"])
            #expect(report.results.first?.status == .fail)
            #expect(report.results.first?.detail?.contains("got no answer") == true, "\(report.results.first?.detail ?? "")")
        }
        try await serve(mockConfig(), engine: UnparsedDescriber()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["IMAGE-023"])
            #expect(report.results.first?.status == .fail)
            #expect(report.results.first?.detail?.contains("the answer is JSON, and json is missing") == true, "\(report.results.first?.detail ?? "")")
        }
    }

    @Test("The descriptor: question is an optional text input, the default offer states supports.question and the captioner doesn't")
    func descriptor() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let reply = try await wire(port).send("GET", "operations/image.describe")
            try Schemas().require(reply.body, "base/descriptor.schema.json", "image.describe")
            let d = try reply.decode(Descriptor.self)
            let question = try #require(d.inputs.first { $0.name == ImageProfile.Input.question })
            #expect(question.kind == .text && !question.required)
            let takes = Dictionary(uniqueKeysWithValues: d.models.map { ($0.id, $0.supports(ImageProfile.SupportsKey.question)?.boolValue) })
            #expect(takes == ["mock": true, "mock-captioner": nil])
        }
    }

    @Test("A question asking for JSON: answer is the reply as it came, json the object inside its fence; no caption fields")
    func jsonAnswer() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let body = try await held(wire(port), describe("Reply with JSON only: {\"orientation\": \"…\"}"))
            let value = try #require(description(body))
            #expect(value["answer"]?.stringValue?.hasPrefix("```json\n{") == true)
            #expect(value["json"] == ["width": 256, "height": 256, "orientation": "square"])
            #expect(value["language"] == "en" && value["caption"] == nil && value["alt_text"] == nil && value["tags"] == nil)
        }
    }

    @Test("A plain question: answer only, no json; without a question the caption, as before; language is echoed")
    func textAnswerAndCaption() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let text = try #require(description(try await held(wire(port), describe("What is this?", language: "fr"))))
            #expect(text["answer"] == "A 256×256 square image (mock answer)." && text["json"] == nil && text["language"] == "fr")
            let caption = try #require(description(try await held(wire(port), describe(nil))))
            #expect(caption["caption"] != nil && caption["tags"] != nil && caption["answer"] == nil)
        }
    }

    @Test("Refusals: an empty question is 400 invalid_request; a question to the captioner is 422 unsupported_parameter, param question")
    func refusals() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let w = wire(port)
            let empty = try await w.json("POST", "jobs", describe(" \n "))
            #expect(empty.status == 400 && empty.json?["error"]?["code"] == "invalid_request" && empty.json?["error"]?["param"] == "question")
            let captioner = try await w.json("POST", "jobs", describe("What is this?", model: "mock-captioner"))
            #expect(captioner.status == 422 && captioner.json?["error"]?["code"] == "unsupported_parameter"
                    && captioner.json?["error"]?["param"] == "question", "\(String(decoding: captioner.body, as: UTF8.self))")
            // With no model named, a question goes to an offer that answers one.
            let unnamed = try await held(w, describe("What is this?"))
            #expect(unnamed["result"]?["provenance"]?["model"]?["id"] == "mock")
        }
    }

    @Test("The JSON rule (Image §3.5): whole reply, one fence stripped, objects and arrays only")
    func jsonRule() {
        #expect(ImageProfile.describeJSON("{\"a\": 1}") == ["a": 1])
        #expect(ImageProfile.describeJSON("  [1, 2]\n") == [1, 2])
        #expect(ImageProfile.describeJSON("```json\n{\"a\": [true]}\n```") == ["a": [true]])
        #expect(ImageProfile.describeJSON("```\n[\"x\"]\n```") == ["x"])
        #expect(ImageProfile.describeJSON("Here it is: {\"a\": 1}") == nil)            // a preamble
        #expect(ImageProfile.describeJSON("{\"a\": 1} Hope that helps.") == nil)       // a trailing remark
        #expect(ImageProfile.describeJSON("{\"a\": 1, \"b\": [") == nil)               // cut off at the token cap
        #expect(ImageProfile.describeJSON("42") == nil && ImageProfile.describeJSON("\"red\"") == nil && ImageProfile.describeJSON("") == nil)
        #expect(ImageProfile.describeJSON("```json{\"a\": 1}```") == nil)               // no fence line
        #expect(ImageProfile.describeAnswer("{\"a\": 1}", language: "en") == ["answer": "{\"a\": 1}", "json": ["a": 1], "language": "en"])
        #expect(ImageProfile.describeAnswer("red") == ["answer": "red"])
    }
}
