import Foundation
import MESCore

/// What an engine author implements. MESEngineKit handles everything else in Base 0.1: routes, validation against
/// descriptors, model choice by policy and quality tier, uploads and grants, the spool and retention, events and
/// provenance. The engine only describes its operations and runs one job at a time it's given.
public protocol MediaEngine: Sendable {
    /// The engine's operations. Served as `GET {path}/operations`; requests are validated against them.
    func descriptors() async -> [Descriptor]

    /// Profile-specific checks beyond the descriptor's params schema, run at submit (e.g. Image: `size` and
    /// `aspect` together is 400). Throw a `MESError`. The default applies the Image profile's table-driven rules.
    func validate(_ request: JobRequest, descriptor: Descriptor) throws

    /// Runs one job. Read inputs from `context.inputs`, write output files into `context.outputDirectory`, report
    /// progress and warnings through `context.reporter`. Throw a `MESError` for a failure the client should see.
    /// Honour Task cancellation: a released job is cancelled.
    func run(_ context: RunContext) async throws -> RunOutput

    /// Model ids currently in memory, for `GET {path}/health`.
    func residentModels() async -> [String]

    /// When a request names no model: a better default for its params than `kitChoice`, the kit's default for the
    /// quality tier (e.g. restore choosing a network by `kind`). Return nil to keep it. The kit uses the answer only
    /// if it is one of `candidates`: the descriptor's offers for the tier that aren't `named_only` and that the
    /// request's policy allows. Runs at submit, before the plan, so the plan and provenance name what runs.
    func defaultModel(for request: JobRequest, descriptor: Descriptor, kitChoice: ModelOffer,
                      candidates: [ModelOffer]) -> ModelOffer?

    /// The preset voices a model offers (Base §6.5), for an offer whose `supports.voices` is above 0. The kit asks when
    /// it loads the descriptors, serves the list (`GET …/voices`, `mes_list_voices`) and routes `voice` by it.
    func voices(operation: String, model: String) async -> [Voice]

    /// An asset was deleted or expired, or its client unpaired (Base §8.1, §13 rule 6): drop anything cached from it,
    /// within 60 s.
    func assetRemoved(_ id: String) async

    /// `GET {path}/health` (Base §14): the kit fills status, queue and resident models; return it with what the engine
    /// knows besides, such as its memory, its idle-unload policy (`memory.idle_unload_s`), when each resident model will
    /// be unloaded (`resident_until`) and `x-` members. The default returns it unchanged.
    func health(_ kit: Health) async -> Health
}

extension MediaEngine {
    public func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        if descriptor.profile == ImageProfile.id { try ImageProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == AudioProfile.id { try AudioProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == VideoProfile.id { try VideoProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == MeshProfile.id { try MeshProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == MotionProfile.id { try MotionProfileRules.validate(request, descriptor: descriptor) }
    }
    public func voices(operation: String, model: String) async -> [Voice] { [] }
    public func assetRemoved(_ id: String) async {}
    public func residentModels() async -> [String] { [] }
    public func health(_ kit: Health) async -> Health { kit }
    public func defaultModel(for request: JobRequest, descriptor: Descriptor, kitChoice: ModelOffer,
                             candidates: [ModelOffer]) -> ModelOffer? { nil }
}

/// One input as the engine receives it: text, a file in the job's spool, or JSON data.
public enum RunInput: Sendable, Equatable {
    case text(String)
    case file(URL, mediaType: String)
    case data(JSONValue)

    public var fileURL: URL? { if case .file(let url, _) = self { return url }; return nil }
    public var text: String? { if case .text(let s) = self { return s }; return nil }
    public var data: JSONValue? { if case .data(let v) = self { return v }; return nil }
}

public struct RunContext: Sendable {
    public let jobID: String
    public let operation: String
    public let descriptor: Descriptor
    /// The model the kit chose (or the client named), already checked against the licence and remote policy.
    public let model: ModelOffer
    /// The adapters the request asked for (Base §6.3), in its order, each the model's offer with the strength to run
    /// at: already checked against the model's list, its `max_adapters`, each range and the licence policy.
    public let adapters: [AdapterChoice]
    public let quality: QualityTier
    /// The request's params, validated against the descriptor.
    public let params: [String: JSONValue]
    public let extensions: [String: JSONValue]
    public let inputs: [String: [RunInput]]
    public let policy: Policy
    /// Write outputs here. The kit hashes, serves and purges them.
    public let outputDirectory: URL
    public let reporter: RunReporter
    /// The outputs to stream, with their format (Base §7.2): send their samples through `reporter.chunk`. The kit
    /// writes a streamed output's file from the chunks itself, so the engine produces no file for it.
    public var streams: [StreamPlan] = []
    /// The asset id behind each input value, by input name (nil for a value that isn't an asset): key a cache of what
    /// the engine derives from an input by this, never by its bytes (Base §13 rule 6).
    public var assets: [String: [String?]] = [:]
    /// The preset voice the request named (Base §6.5), from the model's list.
    public var voice: Voice?

    public func input(_ name: String) -> RunInput? { inputs[name]?.first }
    /// The stream for an output, if the request asked for one.
    public func stream(_ output: String) -> StreamPlan? { streams.first { $0.output == output } }
    public func param(_ name: String) -> JSONValue? { params[name] }
}

/// One adapter a job applies: the model's offer of it and the strength to run it at (the request's, or the default).
public struct AdapterChoice: Sendable, Equatable {
    public let offer: AdapterOffer
    public let strength: Double
    public init(offer: AdapterOffer, strength: Double) { self.offer = offer; self.strength = strength }
    public var id: String { offer.id }
}

/// Progress, warnings and previews from a running job, delivered as events.
public struct RunReporter: Sendable {
    let progressSink: @Sendable (JobProgress) async -> Void
    let warningSink: @Sendable (Warning) async -> Void
    let previewSink: @Sendable (Data, String) async -> Void
    let chunkSink: @Sendable (String, Data, Bool) async -> Void
    let framePreviewSink: (@Sendable (Data, String, PreviewMark) async -> Void)?

    public init(progress: @escaping @Sendable (JobProgress) async -> Void,
                warning: @escaping @Sendable (Warning) async -> Void,
                preview: @escaping @Sendable (Data, String) async -> Void,
                chunk: @escaping @Sendable (String, Data, Bool) async -> Void = { _, _, _ in },
                framePreview: (@Sendable (Data, String, PreviewMark) async -> Void)? = nil) {
        progressSink = progress; warningSink = warning; previewSink = preview; chunkSink = chunk; framePreviewSink = framePreview
    }

    /// Progress. `phase` names the part of the run (`plan`, `generate`, `denoise`, `decode`), and `step`/`steps` count
    /// within it; `mediaSeconds` is the media produced so far, for a run whose length isn't known in advance. A step
    /// count alone sets `fraction`, unless a phase is named (a phase's steps aren't the whole run's).
    public func progress(_ stage: Stage = .running, phase: String? = nil, step: Int? = nil, steps: Int? = nil,
                         fraction: Double? = nil, mediaSeconds: Double? = nil, message: String? = nil) async {
        var f = fraction
        if f == nil, phase == nil, let step, let steps, steps > 0 { f = Double(step) / Double(steps) }
        await progressSink(JobProgress(stage: stage, phase: phase, step: step, steps: steps, fraction: f,
                                       mediaSeconds: mediaSeconds, message: message))
    }

    /// Samples of a streamed output (Base §11 `job.output_chunk`), in the stream's encoding: whole frames, in order.
    /// Mark the last call `final`. The kit splits large chunks, numbers them, and sends the final one only once the job
    /// succeeds, so a job that fails or is cancelled sends none.
    public func chunk(_ output: String, samples: Data, final: Bool = false) async { await chunkSink(output, samples, final) }

    public func warn(_ code: String, _ message: String, param: String? = nil) async {
        await warningSink(Warning(code: code, message: message, param: param))
    }

    /// A small preview (≤ 256 KiB of base64 is inlined in the event; a larger one is dropped).
    public func preview(_ data: Data, mediaType: String) async { await previewSink(data, mediaType) }

    /// A still of a video output while it's made (Base §11, Video §1.14): which output, the moment it shows and that
    /// frame's index.
    public func preview(_ data: Data, mediaType: String, output: String?, atSeconds: Double?, frame: Int? = nil) async {
        let mark = PreviewMark(output: output, atSeconds: atSeconds, frame: frame)
        if let framePreviewSink { await framePreviewSink(data, mediaType, mark) } else { await previewSink(data, mediaType) }
    }

    public static let none = RunReporter(progress: { _ in }, warning: { _ in }, preview: { _, _ in })
}

/// Where a preview sits (Base §11): the output it previews, and for a still of a video the moment and frame it shows.
public struct PreviewMark: Sendable, Equatable {
    public var output: String?
    public var atSeconds: Double?
    public var frame: Int?
    public init(output: String? = nil, atSeconds: Double? = nil, frame: Int? = nil) {
        self.output = output; self.atSeconds = atSeconds; self.frame = frame
    }
}

/// One produced output: a file the engine wrote, or a JSON value (`data` kind).
public struct ProducedOutput: Sendable {
    public var name: String
    public var kind: Kind
    public var mediaType: String
    public var file: URL?
    public var value: JSONValue?
    public var width: Int?
    public var height: Int?
    public var durationSeconds: Double?
    public var fps: Double?
    /// A video's frame count (Base §10.1).
    public var frames: Int?
    /// Audio facts (Base §10.1); on a video, its audio track's, absent when it has none.
    public var sampleRate: Int?
    public var channels: Int?
    public var bitDepth: Int?
    /// Mesh facts (Base §10.1, RFC 0007). Left nil, the kit reads them from the GLB.
    public var vertices: Int?
    public var faces: Int?
    public var bounds: MeshBounds?
    public var textureSize: Int?
    public var joints: Int?
    /// A motion's humanoid bones with a rotation track (Base §10.1, RFC 0016). The kit reads a motion's facts from its file.
    public var bones: Int?

    /// A VRM Animation (Motion §1). The kit checks that it reads, takes its facts (length, rate, frames, bones) from the
    /// file, and serves it as `model/gltf-binary`.
    public static func motion(_ url: URL, name: String = MotionProfile.Output.motion) -> ProducedOutput {
        ProducedOutput(name: name, kind: .motion, mediaType: MotionProfile.mediaType, file: url, value: nil)
    }

    /// A GLB (Mesh §1.1). The kit reads its facts (vertices, faces, bounds, texture size, joints) from the file, checks a
    /// `mesh.generate` result for flatness (Mesh §1.8), and serves it as `model/gltf-binary`.
    public static func mesh(_ url: URL, name: String = MeshProfile.Output.mesh) -> ProducedOutput {
        ProducedOutput(name: name, kind: .mesh, mediaType: MeshProfile.mediaType, file: url, value: nil)
    }

    /// An audio file, with its facts.
    public static func audio(_ url: URL, name: String, mediaType: String = "audio/wav", durationSeconds: Double, sampleRate: Int,
                             channels: Int, bitDepth: Int?) -> ProducedOutput {
        ProducedOutput(name: name, kind: .audio, mediaType: mediaType, file: url, value: nil, durationSeconds: durationSeconds,
                       sampleRate: sampleRate, channels: channels, bitDepth: bitDepth)
    }

    /// A video file, with its facts (Base §10.1): `sampleRate` and `channels` when it carries an audio track, nil when it
    /// doesn't.
    public static func video(_ url: URL, name: String = "video", mediaType: String = "video/mp4", width: Int, height: Int,
                             fps: Double, frames: Int, sampleRate: Int? = nil, channels: Int? = nil) -> ProducedOutput {
        ProducedOutput(name: name, kind: .video, mediaType: mediaType, file: url, value: nil, width: width, height: height,
                       durationSeconds: Double(frames) / fps, fps: fps, frames: frames, sampleRate: sampleRate, channels: channels)
    }

    /// A placeholder for an output the engine streamed: the kit writes its file from the chunks (Base §10.1).
    public static func streamed(_ name: String) -> ProducedOutput {
        ProducedOutput(name: name, kind: .audio, mediaType: "audio/wav", file: nil, value: nil)
    }

    public static func file(_ url: URL, name: String, kind: Kind, mediaType: String, width: Int? = nil, height: Int? = nil,
                            durationSeconds: Double? = nil, fps: Double? = nil) -> ProducedOutput {
        ProducedOutput(name: name, kind: kind, mediaType: mediaType, file: url, value: nil, width: width, height: height,
                       durationSeconds: durationSeconds, fps: fps)
    }

    public static func data(_ value: JSONValue, name: String) -> ProducedOutput {
        ProducedOutput(name: name, kind: .data, mediaType: "application/json", file: nil, value: value)
    }
}

public struct RunOutput: Sendable {
    public var outputs: [ProducedOutput]
    /// Normalized parameters actually used. Merged over the request's; model-specific detail may go under
    /// `model_params`.
    public var effective: [String: JSONValue]
    public var seed: Int?
    public var warnings: [Warning]
    /// Models that shaped the result without producing it, e.g. a prompt enhancer (Base §10.1), for provenance. The
    /// engine checks them against `context.policy` (Base §10.3) and leaves out one that doesn't satisfy it.
    public var helpers: [HelperRef]
    /// The pinned revisions of the weights that ran, by model or adapter id, for provenance's `revision` fields.
    public var revisions: [String: String]
    /// The stored precision of the weights that ran, by model id (`bf16`, `int8`, …), for provenance's `quant` on the
    /// model and on each helper that states none itself (Base §10.1).
    public var quants: [String: String]
    /// The SPDX id of the code that ran each model, by model id, for provenance's `port_license` on the model and on
    /// each helper that states none itself. The job's model falls back to its offer's `port_license`.
    public var portLicenses: [String: String]
    /// The model that produced the outputs, when it isn't the one the job chose: a fallback after the chosen model's
    /// result was unusable (Base §10.1). Provenance then names it as `model` and the chosen one as `substituted_for`.
    /// The engine warns `model_fallback` itself, and holds this model to `context.policy` before running it.
    public var producedBy: ModelRef?

    public init(outputs: [ProducedOutput], effective: [String: JSONValue] = [:], seed: Int? = nil, warnings: [Warning] = [],
                helpers: [HelperRef] = [], revisions: [String: String] = [:], quants: [String: String] = [:],
                portLicenses: [String: String] = [:], producedBy: ModelRef? = nil) {
        self.outputs = outputs; self.effective = effective; self.seed = seed; self.warnings = warnings; self.helpers = helpers
        self.revisions = revisions; self.quants = quants; self.portLicenses = portLicenses; self.producedBy = producedBy
    }
}

/// Table-driven Image profile checks (spec/profiles/image.md).
public enum ImageProfileRules {
    public static func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        let params = request.params ?? [:]
        if params[ImageProfile.Param.size] != nil, params[ImageProfile.Param.aspect] != nil {
            throw MESError(.invalidRequest, "size and aspect are mutually exclusive", param: ImageProfile.Param.aspect)
        }
        if let spec = ImageProfile.operations.operations[descriptor.operation], let oneOf = spec.requiresOneOf {
            let given = Set((request.inputs ?? [:]).keys)
            if given.isDisjoint(with: oneOf) {
                throw MESError(.invalidRequest, "\(descriptor.operation) needs one of: \(oneOf.joined(separator: ", "))",
                               param: oneOf.first)
            }
        }
        try validateSlots(request, descriptor: descriptor)
        // §3.5 (RFC 0014): a question says something.
        if descriptor.operation == ImageProfile.describe, let given = request.inputs?[ImageProfile.Input.question] {
            guard case .text(let question) = given, !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw MESError(.invalidRequest, "image.describe's question is empty: ask something, or leave it out for a caption.",
                               param: ImageProfile.Input.question)
            }
        }
        // §3.2: `decompose`'s outputs always include its layers (a rule outside the vocabulary schema's subset).
        if descriptor.operation == "image.decompose", let outputs = params[ImageProfile.Param.outputs]?.arrayValue,
           !outputs.contains(.string("layers")) {
            throw MESError(.invalidRequest, "image.decompose's outputs must include layers; composite is an addition to them.",
                           param: ImageProfile.Param.outputs)
        }
    }

    /// §1.10: `ic` adapters' required slots are filled, in order, from the operation's adapter input.
    static func validateSlots(_ request: JobRequest, descriptor: Descriptor) throws {
        let offers = descriptor.models.flatMap { $0.adapters ?? [] }
        let needed = (request.adapters ?? []).reduce(0) { sum, a in sum + (offers.first { $0.id == a.id }?.requiredSlots ?? 0) }
        guard needed > 0 else { return }
        guard let input = ImageProfile.operations.operations[descriptor.operation]?.adapterInput else {
            throw MESError(.unsupportedParameter, "\(descriptor.operation) has no input for in-context adapters' slots.",
                           param: "adapters")
        }
        let given = request.inputs?[input]?.values.count ?? 0
        if given < needed {
            throw MESError(.invalidRequest, "The adapters asked for need \(needed) value\(needed == 1 ? "" : "s") in '\(input)', "
                           + "one per slot in order; the request has \(given).", param: input)
        }
    }
}
