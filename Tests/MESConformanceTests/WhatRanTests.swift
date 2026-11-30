import Foundation
@testable import MESConformance
import MESCore
@testable import MESEngineCore
import MESEngineKit
@testable import MockEngineCore
import Testing

// RFC 0012 against the mock over HTTP: a result's model and helpers carry the quant that ran and the port's licence
// (AB-A-0357); a fallback names the model that produced the output, and the seam's model is a helper (AB-A-0358); a
// fill or extend offer says whether it uses the prompt (AB-A-0359). And engines that get them wrong failing the tests
// that say so.

/// A fill engine whose offers don't say whether they use the prompt: IMAGE-022 must catch it.
struct SilentFill: MediaEngine {
    func descriptors() async -> [Descriptor] {
        var d = MockImageEngine.descriptor("image.fill")
        for i in d.models.indices { d.models[i].supports?[ImageProfile.SupportsKey.prompt] = nil }
        return [d]
    }
    func run(_ context: RunContext) async throws -> RunOutput { try await MockImageEngine().run(context) }
}

/// A fill engine whose inpainter says it doesn't use the prompt, then ignores one silently: IMAGE-022 must catch it.
struct QuietInpainter: MediaEngine {
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor("image.fill")] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockImageEngine().run(context)
        output.warnings.removeAll { $0.code == ImageProfile.WarningCode.promptIgnored }
        return output
    }
}

/// An engine that lets another model produce the output and says nothing: provenance names it with no `model_fallback`.
struct SilentFallback: MediaEngine {
    func descriptors() async -> [Descriptor] { [MockImageEngine.descriptor("image.fill")] }
    func run(_ context: RunContext) async throws -> RunOutput {
        var output = try await MockImageEngine().run(context)
        output.producedBy = MockImageEngine.inpainter.ref
        return output
    }
}

@Suite("RFC 0012: what ran (quant, port licence, a fallback, the seam), and whether an offer uses the prompt", .serialized)
struct WhatRanTests {
    func wire(_ port: Int) -> Wire { Wire(baseURL: URL(string: "http://127.0.0.1:\(port)/mes/v0")!) }
    func picture(_ data: Data) -> RequestInput { .one(.inline(mediaType: "image/png", data: data)) }
    func fill(_ prompt: String?, model: String? = nil, seed: Int? = nil) -> JobRequest {
        var inputs: [String: RequestInput] = ["image": picture(Fixtures.png()), "mask": picture(Fixtures.mask())]
        if let prompt { inputs["prompt"] = .text(prompt) }
        return JobRequest(operation: "image.fill", inputs: inputs, params: seed.map { ["seed": .number(Double($0))] }, model: model)
    }
    func held(_ w: Wire, _ request: JobRequest) async throws -> (Job, JSONValue) {
        let reply = try await w.json("POST", "jobs", request)
        #expect(reply.status == 201, "\(String(decoding: reply.body, as: UTF8.self))")
        let done = try await w.send("GET", "jobs/\(try reply.decode(Job.self).id)?wait=10")
        return (try done.decode(Job.self), try #require(done.json))
    }

    @Test("The mock passes BASE-020 and IMAGE-022: both fill and extend offers state supports.prompt, and the inpainter warns")
    func mockPasses() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["BASE-020", "IMAGE-022"])
            #expect(report.failed == 0, "\(failures(report))")
            #expect(report.results.filter { $0.status != .pass }.isEmpty && report.results.count == 2)
            let notes = Dictionary(uniqueKeysWithValues: report.results.map { ($0.id, $0.detail ?? "") })
            #expect(notes["IMAGE-022"] == "ran: image.fill mock-inpaint, image.extend mock-inpaint.", "\(notes["IMAGE-022"] ?? "")")
        }
    }

    @Test("Descriptors: every fill and extend offer states supports.prompt and a port licence, and they validate")
    func descriptors() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let w = wire(port)
            let schemas = Schemas()
            for op in ["image.fill", "image.extend"] {
                let reply = try await w.send("GET", "operations/\(op)")
                try schemas.require(reply.body, "base/descriptor.schema.json", op)
                let d = try reply.decode(Descriptor.self)
                let uses = Dictionary(uniqueKeysWithValues: d.models.map { ($0.id, $0.supports(ImageProfile.SupportsKey.prompt)?.boolValue) })
                #expect(uses == ["mock": true, "mock-inpaint": false])
                #expect(d.models.map(\.portLicense) == ["Apache-2.0", "MIT"])
                #expect(reply.json?["models"]?.arrayValue?.last?["port_license"] == "MIT")
            }
        }
    }

    @Test("A fill: provenance.model carries the quant and the port's licence, outside the licence object, and validates")
    func quantAndPortLicense() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let schemas = Schemas()
            let (job, body) = try await held(wire(port), fill("a red ball", seed: 5))
            try schemas.require(body, "base/job.schema.json", "the held job")
            let p = try #require(job.result?.provenance)
            #expect(p.model.id == "mock" && p.model.quant == "fp32" && p.model.portLicense == "Apache-2.0")
            #expect(p.substitutedFor == nil && p.seed == 5 && job.warnings.isEmpty)
            #expect(body["result"]?["provenance"]?["model"]?["port_license"] == "Apache-2.0")
            #expect(body["result"]?["provenance"]?["model"]?["license"]?["port_license"] == nil)
            // The plan's model has the offer's port licence, and no quant: nothing has run when the plan is made.
            #expect(job.plan?.model.portLicense == "Apache-2.0" && job.plan?.model.quant == nil)
        }
    }

    @Test("A fallback: provenance names the model that produced the output, substituted_for the chosen one, with model_fallback and no seed")
    func fallback() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let schemas = Schemas()
            let (job, body) = try await held(wire(port), fill(MockImageEngine.unpaintablePrompt, seed: 5))
            try schemas.require(body, "base/job.schema.json", "the held job")
            let p = try #require(job.result?.provenance)
            #expect(job.outcome == .succeeded && job.plan?.model.id == "mock")
            #expect(p.model.id == "mock-inpaint" && p.model.title == "Mock inpainter" && p.model.license == MockImageEngine.mockLicense)
            #expect(p.model.quant == "fp32" && p.model.portLicense == "MIT")
            #expect(p.substitutedFor == SubstitutedModel(id: "mock", title: "Mock image.fill"))
            #expect(body["result"]?["provenance"]?["substituted_for"]?["license"] == nil)
            #expect(job.warnings.map(\.code) == [BaseWarningCode.modelFallback] && p.seed == nil && p.helpers == nil)
        }
    }

    @Test("A prompted extend: the seam's model is a helper with the role seam, its quant and port licence filled by id")
    func seam() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let schemas = Schemas()
            let request = JobRequest(operation: "image.extend", inputs: ["image": picture(Fixtures.png()), "prompt": .text("more sky")])
            let (job, body) = try await held(wire(port), request)
            try schemas.require(body, "base/job.schema.json", "the held job")
            let p = try #require(job.result?.provenance)
            #expect(p.model.id == "mock" && p.substitutedFor == nil)
            #expect(p.helpers == [HelperRef(id: "mock-inpaint", title: "Mock inpainter", license: MockImageEngine.mockLicense,
                                            role: ImageProfile.HelperRole.seam, quant: "fp32", portLicense: "MIT")])
            // Without a prompt nothing is bridged, and no helper is named.
            let plain = try await held(wire(port), JobRequest(operation: "image.extend", inputs: ["image": picture(Fixtures.png())])).0
            #expect(plain.result?.provenance.helpers == nil)
        }
    }

    @Test("The inpainter, named, with a prompt: it runs and warns prompt_ignored; without one it warns nothing")
    func promptIgnored() async throws {
        try await serve(mockConfig(), engine: MockImageEngine()) { port in
            let prompted = try await held(wire(port), fill("a red ball", model: "mock-inpaint")).0
            #expect(prompted.outcome == .succeeded && prompted.result?.provenance.model.id == "mock-inpaint")
            #expect(prompted.warnings.map(\.code) == [ImageProfile.WarningCode.promptIgnored] && prompted.warnings.first?.param == "prompt")
            let plain = try await held(wire(port), fill(nil, model: "mock-inpaint")).0
            #expect(plain.warnings.isEmpty && plain.result?.provenance.substitutedFor == nil)
        }
    }

    @Test("Engines that get it wrong fail: offers that don't state the key, an inpainter that ignores a prompt silently, a silent fallback")
    func wrongEngines() async throws {
        try await serve(mockConfig(), engine: SilentFill()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["IMAGE-022"])
            #expect(report.failed == 1 && failures(report).contains("doesn't say whether it uses the prompt"), "\(failures(report))")
        }
        try await serve(mockConfig(), engine: QuietInpainter()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["IMAGE-022"])
            #expect(report.failed == 1 && failures(report).contains("without warning prompt_ignored"), "\(failures(report))")
        }
        try await serve(mockConfig(), engine: SilentFallback()) { port in
            let report = await ConformanceRunner.run(try await Probe.connect(wire(port)), only: ["BASE-020"])
            #expect(report.failed == 1 && failures(report).contains("without a model_fallback warning"), "\(failures(report))")
        }
    }

    @Test("Older results still decode and validate: no quant, no port licence, no substituted_for")
    func olderResults() throws {
        let schemas = Schemas()
        let model: JSONValue = ["id": "klein-4b", "title": "Klein 4B", "license": ["spdx": "Apache-2.0", "commercial_use": true]]
        try schemas.require(model, "base/common.schema.json#/$defs/ModelRef", "a 0.16 model")
        let ref = try MESJSON.decoder.decode(ModelRef.self, from: MESJSON.encoder.encode(model))
        #expect(ref.quant == nil && ref.portLicense == nil)
        // And the new fields, encoded: snake case, absent when nil.
        let full = try JSONValue(encoding: ModelRef(id: "klein-4b", license: .apache2, quant: "int8", portLicense: "MIT"))
        #expect(full["quant"] == "int8" && full["port_license"] == "MIT")
        try schemas.require(full, "base/common.schema.json#/$defs/ModelRef", "a 0.17 model")
        #expect(try JSONValue(encoding: ModelRef(id: "klein-4b", license: .apache2))["quant"] == nil)
        // A quant is a lowercase id.
        #expect(throws: (any Error).self) {
            try schemas.require(["id": "m", "license": ["spdx": "MIT", "commercial_use": true], "quant": "BF 16"],
                                "base/common.schema.json#/$defs/ModelRef", "a malformed quant")
        }
    }
}
