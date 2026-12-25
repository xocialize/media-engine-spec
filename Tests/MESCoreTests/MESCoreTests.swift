import Foundation
@testable import MESCore
import Testing

/// The repo root, found from this file (Tests/MESCoreTests/MESCoreTests.swift).
let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let schemas = repo.appendingPathComponent("schemas/v0")
let examples = repo.appendingPathComponent("examples/v0")

func json(_ url: URL) throws -> JSONValue { try MESJSON.decoder.decode(JSONValue.self, from: Data(contentsOf: url)) }

/// example → (schema path#pointer, Swift type)
let manifest: [(String, String, any (Codable & Sendable).Type)] = [
    ("engine-info.json", "base/engine-info.schema.json", EngineInfo.self),
    ("pairing-request.json", "base/pairing.schema.json#/$defs/Request", PairingRequest.self),
    ("pairing-created.json", "base/pairing.schema.json#/$defs/Created", PairingCreated.self),
    ("pairing-approved.json", "base/pairing.schema.json#/$defs/Approved", PairingApproved.self),
    ("operations-image-fill.json", "base/operations-list.schema.json", OperationsList.self),
    ("job-request-generate.json", "base/job-request.schema.json", JobRequest.self),
    ("job-request-fill-upload.json", "base/job-request.schema.json", JobRequest.self),
    ("job-request-fill-grant.json", "base/job-request.schema.json", JobRequest.self),
    ("job-request-segment-points.json", "base/job-request.schema.json", JobRequest.self),
    ("upload.json", "base/upload.schema.json", Upload.self),
    ("job-holding-generate.json", "base/job.schema.json", Job.self),
    ("job-holding-describe.json", "base/job.schema.json", Job.self),
    ("job-failed.json", "base/job.schema.json", Job.self),
    ("event-progress.json", "base/event.schema.json", Event.self),
    ("event-output-ready.json", "base/event.schema.json", Event.self),
    ("event-ended.json", "base/event.schema.json", Event.self),
    ("error-policy-unmet.json", "base/error.schema.json", ErrorBody.self),
    ("health.json", "base/health.schema.json", Health.self),
    ("model-offer-research.json", "base/descriptor.schema.json#/$defs/ModelOffer", ModelOffer.self),
    ("model-offer-adapters.json", "base/descriptor.schema.json#/$defs/ModelOffer", ModelOffer.self),
    ("job-request-edit-adapters.json", "base/job-request.schema.json", JobRequest.self),
    ("job-holding-generate-enhanced.json", "base/job.schema.json", Job.self),
    ("job-holding-enhance-prompt.json", "base/job.schema.json", Job.self),
    ("job-holding-edit-adapters.json", "base/job.schema.json", Job.self),
    ("operations-image-decompose.json", "base/operations-list.schema.json", OperationsList.self),
    ("job-holding-decompose.json", "base/job.schema.json", Job.self),
    ("operations-audio-speak.json", "base/operations-list.schema.json", OperationsList.self),
    ("operations-audio-edit-generate.json", "base/operations-list.schema.json", OperationsList.self),
    ("operations-audio-compose.json", "base/operations-list.schema.json", OperationsList.self),
    ("voices-kokoro.json", "base/voices.schema.json", VoiceList.self),
    ("asset.json", "base/asset.schema.json", Asset.self),
    ("job-request-speak-stream.json", "profiles/audio/job-request.schema.json", JobRequest.self),
    ("job-request-edit-speech.json", "profiles/audio/job-request.schema.json", JobRequest.self),
    ("job-request-compose.json", "profiles/audio/job-request.schema.json", JobRequest.self),
    ("event-output-chunk.json", "base/event.schema.json", Event.self),
    ("job-holding-speak.json", "base/job.schema.json", Job.self),
    ("job-holding-compose.json", "base/job.schema.json", Job.self),
    ("operations-mesh.json", "base/operations-list.schema.json", OperationsList.self),
    ("job-request-mesh-generate.json", "profiles/mesh/job-request.schema.json", JobRequest.self),
    ("job-request-mesh-rig.json", "profiles/mesh/job-request.schema.json", JobRequest.self),
    ("job-holding-mesh-generate.json", "base/job.schema.json", Job.self),
    ("job-holding-mesh-rig.json", "base/job.schema.json", Job.self),
    ("job-failed-mesh-flat.json", "base/job.schema.json", Job.self),
    ("operations-motion.json", "base/operations-list.schema.json", OperationsList.self),
    ("job-request-motion-capture.json", "profiles/motion/job-request.schema.json", JobRequest.self),
    ("job-request-motion-span.json", "profiles/motion/job-request.schema.json", JobRequest.self),
    ("job-holding-motion-capture.json", "base/job.schema.json", Job.self),
    ("job-holding-motion-lost.json", "base/job.schema.json", Job.self),
    ("job-failed-motion-nobody.json", "base/job.schema.json", Job.self),
]

func schema(_ target: String, loader: SchemaLoader) throws -> (JSONValue, URL, JSONValue) {
    let parts = target.split(separator: "#", maxSplits: 1).map(String.init)
    let url = schemas.appendingPathComponent(parts[0])
    let document = try #require(loader.load(url))
    var node = document
    if parts.count > 1 {
        for key in parts[1].split(separator: "/") where !key.isEmpty { node = try #require(node[String(key)]) }
    }
    return (node, url, document)
}

@Suite("MESCore: types and schemas agree with the spec")
struct MESCoreTests {
    @Test("Every example decodes into its Swift type and re-encodes to the same JSON")
    func roundTrip() throws {
        for (file, _, type) in manifest {
            let data = try Data(contentsOf: examples.appendingPathComponent(file))
            let decoded = try MESJSON.decoder.decode(type, from: data)
            let reencoded = try MESJSON.decoder.decode(JSONValue.self, from: MESJSON.encoder.encode(decoded))
            let original = try MESJSON.decoder.decode(JSONValue.self, from: data)
            #expect(reencoded == original, "\(file) changed in a round trip")
        }
    }

    @Test("The Swift validator accepts every example against its schema, like tools/validate.py")
    func examplesValidate() throws {
        let loader = SchemaLoader()
        let validator = SchemaValidator(loader: loader)
        for (file, target, _) in manifest {
            let (s, url, document) = try schema(target, loader: loader)
            let issues = validator.validate(try json(examples.appendingPathComponent(file)), against: s, in: document, base: url)
            #expect(issues.isEmpty, "\(file): \(issues.prefix(3))")
        }
    }

    @Test("The Swift validator rejects what the spec forbids")
    func validatorRejects() throws {
        let loader = SchemaLoader()
        let validator = SchemaValidator(loader: loader)
        let (jobSchema, jobURL, _) = try schema("base/job.schema.json", loader: loader)
        guard case .object(var job) = try json(examples.appendingPathComponent("job-holding-generate.json")) else {
            Issue.record("not an object"); return
        }
        job["state"] = "done"
        #expect(!validator.validate(.object(job), against: jobSchema, base: jobURL).isEmpty)

        let (reqSchema, reqURL, _) = try schema("base/job-request.schema.json", loader: loader)
        let twoForms: JSONValue = ["operation": "image.fill",
                                   "inputs": ["image": ["upload": "u1", "inline": ["media_type": "image/png", "data": "AA=="]]]]
        #expect(!validator.validate(twoForms, against: reqSchema, base: reqURL).isEmpty)

        // A descriptor's params schema validates request params (no refs needed).
        let params: JSONValue = ["type": "object", "additionalProperties": false,
                                 "properties": ["strength": ["type": "number", "minimum": 0, "maximum": 1]]]
        #expect(validator.validate(["strength": 0.5], against: params).isEmpty)
        #expect(!validator.validate(["strength": 2], against: params).isEmpty)
        #expect(!validator.validate(["guidance": 3], against: params).isEmpty)
        #expect(!validator.validate(["x": 1], against: ["typo": true]).isEmpty, "unknown keywords are reported")
    }

    @Test("The bundled operations table is identical to schemas/v0/profiles/image/operations.json")
    func operationsTable() throws {
        let canonical = try MESJSON.decoder.decode(ImageProfile.Table.self, from: Data(contentsOf:
            schemas.appendingPathComponent("profiles/image/operations.json")))
        #expect(ImageProfile.operations == canonical)
        #expect(ImageProfile.operations.operations.count == 16)
        #expect(ImageProfile.operations.operations["image.fill"]?.preservesUnmasked == true)
    }

    @Test("The bundled Audio table and vocabulary are identical to schemas/v0/profiles/audio")
    func audioTable() throws {
        let canonical = try MESJSON.decoder.decode(ProfileTable.self, from: Data(contentsOf:
            schemas.appendingPathComponent("profiles/audio/operations.json")))
        #expect(AudioProfile.operations == canonical)
        #expect(AudioProfile.operations.operations.keys.sorted() == ["audio.compose", "audio.design_voice", "audio.edit_speech",
                                                                    "audio.generate", "audio.separate", "audio.speak"])
        // RFC 0006: separate's outputs are the registered stems, each marked a stem.
        let separate = try #require(AudioProfile.operations.operations["audio.separate"])
        #expect(Set(separate.outputs.keys) == Set(AudioProfile.stems) && separate.outputs.values.allSatisfy { $0.stem == true && $0.kind == .audio })
        #expect(AudioProfile.vocabulary["$defs"]?["stem"]?["enum"] == .array(AudioProfile.stems.map { .string($0) }))
        #expect(AudioProfile.vocabulary == (try json(schemas.appendingPathComponent("profiles/audio/vocabulary.schema.json"))))
        // The label lists are the vocabulary's enums.
        #expect(AudioProfile.vocabulary["$defs"]?["emotion_label"]?["enum"] == .array(AudioProfile.emotions.map { .string($0) }))
        #expect(AudioProfile.vocabulary["$defs"]?["style"]?["enum"] == .array(AudioProfile.styles.map { .string($0) }))
        #expect(AudioProfile.vocabulary["$defs"]?["cue"]?["enum"] == .array(AudioProfile.cues.map { .string($0) }))
        #expect(AudioProfile.vocabulary["$defs"]?["edit"]?["properties"]?["kind"]?["enum"] == .array(AudioProfile.editKinds.map { .string($0) }))
        #expect(AudioProfile.vocabulary["$defs"]?["section"]?["enum"] == .array(AudioProfile.sections.map { .string($0) }))
    }

    @Test("RFC 0008: the described stems are registered, spans parse in time order, and their problems are named")
    func describedTarget() throws {
        #expect(AudioProfile.stems.suffix(2) == AudioProfile.describedStems && AudioProfile.describedStems == ["target", "residual"])
        let separate = try #require(AudioProfile.operations.operations["audio.separate"])
        #expect(separate.vocabulary.contains("describe") && separate.vocabulary.contains("spans"))
        #expect(AudioProfile.vocabularySchema("spans", operation: "audio.separate")?["items"]?["required"] == ["start_s", "end_s", "present"])
        let validator = SchemaValidator()
        let describe = try #require(AudioProfile.vocabularySchema("describe", operation: "audio.separate"))
        #expect(validator.validate("dog barking", against: describe).isEmpty)
        #expect(!validator.validate("   ", against: describe).isEmpty && !validator.validate("", against: describe).isEmpty)

        let spans = try #require(SeparationSpan.list([["start_s": 6, "end_s": 9.5, "present": false], ["start_s": 1.2, "end_s": 2, "present": true]]))
        #expect(spans == [SeparationSpan(start: 1.2, end: 2, present: true), SeparationSpan(start: 6, end: 9.5, present: false)])
        #expect(SeparationSpan.list(.array(spans.map(\.json))) == spans)
        #expect(try MESJSON.decoder.decode([SeparationSpan].self, from: MESJSON.encoder.encode(spans)) == spans)
        #expect(SeparationSpan.list([["start_s": 1, "end_s": 2]]) == nil && SeparationSpan.list(nil) == nil)
        #expect(SeparationSpan.problem(spans) == nil)
        #expect(SeparationSpan.problem([SeparationSpan(start: 0, end: 1, present: true), SeparationSpan(start: 1, end: 2, present: false)]) == nil)
        #expect(SeparationSpan.problem([SeparationSpan(start: 2, end: 2, present: true)])?.contains("ends after it starts") == true)
        #expect(SeparationSpan.problem([SeparationSpan(start: 1, end: 3, present: true), SeparationSpan(start: 0, end: 1.5, present: false)])?
            .contains("overlap") == true)
        // Past the mixture's end by more than a frame.
        #expect(SeparationSpan.firstPastEnd(spans, mixtureSeconds: 9.5, sampleRate: 48000) == nil)
        #expect(SeparationSpan.firstPastEnd(spans, mixtureSeconds: 9.49999, sampleRate: 48000) == nil)
        #expect(SeparationSpan.firstPastEnd(spans, mixtureSeconds: 9, sampleRate: 48000) == spans[1])
    }

    @Test("JobResult.stems reads a separation's outputs by stem, in effective.stems order")
    func stems() {
        func out(_ i: Int, _ name: String) -> Output {
            Output(index: i, name: name, kind: .audio, mediaType: "audio/wav", bytes: 44, sha256: String(repeating: "0", count: 64),
                   href: "/mes/v0/jobs/j/outputs/\(i)")
        }
        let provenance = Provenance(engine: .init(id: "e", name: "E", implementation: "i", version: "1"), operation: "audio.separate",
                                    profileVersion: "0.1", model: ModelRef(id: "m", title: "M", license: .apache2),
                                    timings: .init(receivedAt: Date()))
        let result = JobResult(outputs: [out(0, "singing"), out(1, "speaker")], effective: ["stems": ["speaker", "singing"]],
                               provenance: provenance)
        #expect(result.stems.map(\.stem) == ["speaker", "singing"] && result.stems.map(\.output.index) == [1, 0])
        #expect(result.output(named: "singing")?.index == 0 && result.output(named: "vocals") == nil)
        let unordered = JobResult(outputs: [out(0, "vocals"), out(1, "instrumental")], effective: [:], provenance: provenance)
        #expect(unordered.stems.map(\.stem) == ["vocals", "instrumental"])
    }

    @Test("The bundled Video table and vocabulary are identical to schemas/v0/profiles/video")
    func videoTable() throws {
        let canonical = try MESJSON.decoder.decode(ProfileTable.self, from: Data(contentsOf:
            schemas.appendingPathComponent("profiles/video/operations.json")))
        #expect(VideoProfile.operations == canonical)
        #expect(VideoProfile.operations.operations.keys.sorted() == ["video.extend", "video.generate", "video.interpolate",
                                                                    "video.retake", "video.upscale"])
        #expect(VideoProfile.vocabulary == (try json(schemas.appendingPathComponent("profiles/video/vocabulary.schema.json"))))
        #expect(VideoProfile.vocabulary["$defs"]?["retake"]?["enum"] == .array(VideoProfile.retakeModes.map { .string($0) }))
        #expect(VideoProfile.vocabulary["$defs"]?["content"]?["enum"] == .array(VideoProfile.contents.map { .string($0) }))
        #expect(VideoProfile.operations.operations["video.generate"]?.exclusiveParams == [["size", "aspect"]])
        #expect(VideoProfile.operations.operations["video.generate"]?.adapterInputs == ["video": "control", "image": "references", "audio": "soundtrack"])
        #expect(VideoProfile.operations.operations["video.upscale"]?.requiredParams == ["content"])
        // `fps` is the target rate in interpolate.
        #expect(VideoProfile.vocabularySchema("fps", operation: "video.interpolate")?["description"]?.stringValue?.contains("target") == true)
    }

    @Test("Video grids: 8k + 1 frames snap to the nearest, sizes to their step, aspect at a resolution")
    func videoGrids() {
        let ltx = VideoProfile.FrameStep(multiple: 8, offset: 1)
        #expect(VideoProfile.frames(seconds: 0.375, fps: 24, grid: ltx) == 9)
        #expect(VideoProfile.frames(seconds: 1, fps: 24, grid: ltx) == 25)       // 24 → 25, not LTX's raw 17
        #expect(VideoProfile.frames(seconds: 0.01, fps: 24, grid: ltx) == 1)
        #expect(ltx.admits(17) && !ltx.admits(16) && ltx.floor(20) == 17 && ltx.floor(0) == nil)
        #expect(VideoProfile.FrameStep.any.nearest(23.6) == 24)
        #expect(VideoProfile.snap(width: 250, height: 300, step: 32) == (256, 288))
        #expect(VideoProfile.size(aspect: "16:9", resolution: 720)! == (1280, 720))
        #expect(VideoProfile.size(aspect: "9:16", resolution: 720)! == (720, 1280))
        #expect(VideoProfile.size(aspect: "wide", resolution: 720) == nil)
        #expect(VideoProfile.isDisclosure(VideoProfile.disclosure(model: "LTX 2.5")))
    }

    @Test("Policy: a licence whose users must accept it is allowed only when the request lists it")
    func userAcceptance() {
        let ltx = License(spdx: "LicenseRef-LTX-2-Community", commercialUse: .yes, userAcceptRequired: true)
        #expect(!Policy().allows(ltx) && Policy().allowsUse(ltx))
        #expect(Policy(accepted: ["LicenseRef-LTX-2-Community"]).allows(ltx))
        #expect(!Policy(license: .commercialUse, accepted: ["LicenseRef-LTX-2-Community"]).allows(License(spdx: "X", commercialUse: .no)))
        #expect(Policy().allows(.apache2))
        let encoded = try? MESJSON.decoder.decode(JSONValue.self, from: MESJSON.encoder.encode(ltx))
        #expect(encoded?["user_accept_required"] == true)
    }

    @Test("Cues: one syntax, [name] and [pause Ns], with \\[ for a literal bracket")
    func cues() {
        let s = AudioProfile.segments("Well [laugh] that's it. [pause 1.5s] See \\[S1] and [a long aside].")
        #expect(s == [.text("Well "), .cue("laugh", seconds: nil), .text(" that's it. "), .cue("pause", seconds: 1.5),
                      .text(" See [S1] and [a long aside].")])
        #expect(AudioProfile.segments(AudioProfile.text(s)) == s)
        #expect(AudioProfile.canonicalEmotion("Fearful") == "afraid" && AudioProfile.canonicalEmotion("anger") == "angry")
        #expect(AudioProfile.canonicalEmotion("smug") == nil)
        #expect(AudioProfile.sectionTags("[Verse]\nla\n[chorus - anthemic, full band]\nla") == ["verse", "chorus"])
        #expect(AudioProfile.sectionTags("just words") == ["verse"])
    }

    @Test("WAV: written and read back, integer and float")
    func wav() throws {
        let int16 = WAVFile(sampleRate: 24000, channels: 2, samples: [0, 1000, -1000, 32767])
        let back = try WAVFile(int16.data)
        #expect(back == int16 && back.frames == 2 && back.durationSeconds == 2.0 / 24000)
        let plan = StreamPlan(output: "audio", encoding: .pcmF32LE, sampleRate: 48000, channels: 1)
        var pcm = Data()
        for x: Float in [0.5, -0.25] { withUnsafeBytes(of: x.bitPattern.littleEndian) { pcm.append(contentsOf: $0) } }
        let float = try WAVFile(WAVFile(stream: plan, pcm: pcm).data)
        #expect(float.format == .float && float.bitsPerSample == 32 && float.floatSamples == [0.5, -0.25])
    }

    @Test("Pairing code matches the independent Python computation")
    func pairingCode() {
        let code = PairingCode.code(clientNonce: Data(0..<32), engineNonce: Data(32..<64),
                                    engineFingerprint: PairingCode.fingerprint(Data("engine-cert".utf8)),
                                    clientFingerprint: PairingCode.fingerprint(Data("client-key".utf8)))
        #expect(code == "020002")
        #expect(Base64URL.decode(Base64URL.encode(Data(0..<33))) == Data(0..<33))
    }

    @Test("Input values: exactly one form; text is a plain string")
    func inputValues() throws {
        let req = try MESJSON.decoder.decode(JobRequest.self, from: Data(#"""
            {"operation":"image.fill","inputs":{"image":{"upload":"u1"},"prompt":"red","refs":[{"upload":"u2"},{"upload":"u3"}]}}
            """#.utf8))
        #expect(req.inputs?["prompt"] == .text("red"))
        #expect(req.inputs?["image"] == .one(.upload("u1")))
        #expect(req.inputs?["refs"]?.values.count == 2)
        #expect(throws: (any Error).self) {
            try MESJSON.decoder.decode(InputValue.self, from: Data(#"{"upload":"a","grant":{}}"#.utf8))
        }
    }
}
