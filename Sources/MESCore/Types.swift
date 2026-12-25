import Foundation

// Wire types for MES Base 0.1 (spec/base.md, schemas/v0/base). Field names follow the schemas exactly; every
// type round-trips the examples in examples/v0 (MESCoreTests).

// MARK: - Registries (§18)

public enum Kind: String, Codable, Sendable, CaseIterable {
    case text, image, mask, video, audio, data
    /// A 3D asset: glTF 2.0 binary (`model/gltf-binary`) in 0.1 (RFC 0007, Mesh §1.1).
    case mesh
    /// A humanoid motion: a VRM Animation 1.0 clip, a glTF 2.0 binary, in 0.1 (RFC 0016, Motion §1.1).
    case motion
}
public enum QualityTier: String, Codable, Sendable, CaseIterable { case draft, standard, best }
public enum JobState: String, Codable, Sendable, CaseIterable { case received, fetching, waiting, running, holding, purged }
public enum Outcome: String, Codable, Sendable, CaseIterable { case succeeded, failed, cancelled, expired }
public enum Stage: String, Codable, Sendable, CaseIterable { case fetching, waiting, preparing, running, finishing }
public enum Feature: String, Codable, Sendable, CaseIterable {
    case uploads, grants, sse, websocket, mcp, previews, pairing
    /// Client-owned files reused across jobs (§8.1).
    case assets
    /// Outputs streamed as ordered chunks while the job runs (§11, `job.output_chunk`).
    case streaming
}
/// A stream encoding (§6, §18): raw interleaved little-endian PCM, without a header.
public enum StreamEncoding: String, Codable, Sendable, CaseIterable {
    case pcmS16LE = "pcm_s16le", pcmF32LE = "pcm_f32le"
    /// Bytes per sample.
    public var sampleBytes: Int { self == .pcmS16LE ? 2 : 4 }
}
public enum AuthMode: String, Codable, Sendable { case paired, open }
public enum AdapterKind: String, Codable, Sendable, CaseIterable { case plain, ic }

/// Base warning codes (§18). Profiles add their own (e.g. `ImageProfile.WarningCode`); engines MAY use codes no
/// registry defines, and clients accept any code (§10.1).
public enum BaseWarningCode {
    public static let seedIgnored = "seed_ignored", paramAdjusted = "param_adjusted"
    public static let remoteProviderUsed = "remote_provider_used", modelSubstitutedByPolicy = "model_substituted_by_policy"
    public static let helperSkippedByPolicy = "helper_skipped_by_policy"
    /// The chosen model produced no usable result, and another model produced the output (§10.1): `provenance.model` names
    /// the one that did, and `provenance.substituted_for` the chosen one.
    public static let modelFallback = "model_fallback"
}

// MARK: - Licence, providers, warnings (§10)

/// `commercial_use` is `true`, `false` or the string `"unknown"`.
public enum CommercialUse: Sendable, Equatable, Codable {
    case yes, no, unknown

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = b ? .yes : .no; return }
        guard try c.decode(String.self) == "unknown" else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "commercial_use must be true, false or \"unknown\"")
        }
        self = .unknown
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .yes: try c.encode(true)
        case .no: try c.encode(false)
        case .unknown: try c.encode("unknown")
        }
    }
}

public struct License: Codable, Sendable, Equatable {
    public var spdx: String
    public var commercialUse: CommercialUse
    public var termsURL: String?
    public var notice: String?
    public var acceptedRequired: Bool?
    /// The terms bind each person who uses the model through a client: a client's user accepts them, and requests list
    /// the `spdx` in `policy.accepted` (§10.2 rule 4, §10.3).
    public var userAcceptRequired: Bool?
    /// Words the terms require shown with the model and what it makes, exactly as given ("Built with DINOv3"): a client
    /// shows them verbatim wherever it shows a notice (§10.2 rule 1, RFC 0007), and engines write them into files.
    public var attribution: String?

    public init(spdx: String, commercialUse: CommercialUse, termsURL: String? = nil, notice: String? = nil,
                acceptedRequired: Bool? = nil, userAcceptRequired: Bool? = nil, attribution: String? = nil) {
        self.spdx = spdx; self.commercialUse = commercialUse; self.termsURL = termsURL
        self.notice = notice; self.acceptedRequired = acceptedRequired; self.userAcceptRequired = userAcceptRequired
        self.attribution = attribution
    }

    enum CodingKeys: String, CodingKey {
        case spdx, notice, attribution
        case commercialUse = "commercial_use"
        case termsURL = "terms_url"
        case acceptedRequired = "accepted_required"
        case userAcceptRequired = "user_accept_required"
    }

    /// Whether a client's user must accept these terms before a job may run on them (§10.2 rule 4).
    public var needsUserAcceptance: Bool { userAcceptRequired == true }

    public static let apache2 = License(spdx: "Apache-2.0", commercialUse: .yes,
                                        termsURL: "https://www.apache.org/licenses/LICENSE-2.0")
}

public struct RemoteProvider: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var billed: Bool
    public init(id: String, name: String, billed: Bool) { self.id = id; self.name = name; self.billed = billed }
}

public struct Warning: Codable, Sendable, Equatable {
    public var code: String
    public var message: String
    public var param: String?
    public init(code: String, message: String, param: String? = nil) { self.code = code; self.message = message; self.param = param }
}

public struct ModelRef: Codable, Sendable, Equatable {
    public var id: String
    public var title: String?
    public var revision: String?
    public var license: License
    /// The stored precision of the weights that ran (§10.1): a lowercase id such as `bf16`, `fp16`, `int8`, `int4`.
    /// Known only once a job ran, so a plan's model carries none.
    public var quant: String?
    /// The SPDX id of the code that runs the model (§10.1). Informational: no part of notices (§10.2) or policy (§10.3).
    public var portLicense: String?
    enum CodingKeys: String, CodingKey { case id, title, revision, license, quant; case portLicense = "port_license" }
    public init(id: String, title: String? = nil, revision: String? = nil, license: License, quant: String? = nil,
                portLicense: String? = nil) {
        self.id = id; self.title = title; self.revision = revision; self.license = license
        self.quant = quant; self.portLicense = portLicense
    }
}

/// The chosen model, when another produced the output (§10.1: `provenance.substituted_for`). It carries no licence:
/// its terms don't govern a result it produced none of. `plan.model` still names it in full.
public struct SubstitutedModel: Codable, Sendable, Equatable {
    public var id: String
    public var title: String?
    public init(id: String, title: String? = nil) { self.id = id; self.title = title }
}

/// An adapter a job applied (§6.3, §10.1), with the strength it ran at.
public struct AdapterRef: Codable, Sendable, Equatable {
    public var id: String
    public var title: String?
    public var revision: String?
    public var license: License
    public var strength: Double
    public init(id: String, title: String? = nil, revision: String? = nil, license: License, strength: Double) {
        self.id = id; self.title = title; self.revision = revision; self.license = license; self.strength = strength
    }
}

/// A model that shaped a result without producing it (§10.1), such as a prompt enhancer. `role` is registered by a
/// profile (Image: `prompt_enhance`).
public struct HelperRef: Codable, Sendable, Equatable {
    public var id: String
    public var title: String?
    public var revision: String?
    public var license: License
    public var role: String
    /// The stored precision of the weights that ran, as `ModelRef.quant`.
    public var quant: String?
    /// The SPDX id of the code that runs the model, as `ModelRef.portLicense`.
    public var portLicense: String?
    enum CodingKeys: String, CodingKey { case id, title, revision, license, role, quant; case portLicense = "port_license" }
    public init(id: String, title: String? = nil, revision: String? = nil, license: License, role: String,
                quant: String? = nil, portLicense: String? = nil) {
        self.id = id; self.title = title; self.revision = revision; self.license = license; self.role = role
        self.quant = quant; self.portLicense = portLicense
    }
}

public struct JobProgress: Codable, Sendable, Equatable {
    public var stage: Stage
    /// The part of the run in progress (`plan`, `generate`, `denoise`, `decode`); `step` and `steps` count within it.
    public var phase: String?
    public var step: Int?
    public var steps: Int?
    public var fraction: Double?
    /// Seconds of media produced so far, for a job whose length isn't known in advance (autoregressive speech).
    public var mediaSeconds: Double?
    public var message: String?
    enum CodingKeys: String, CodingKey { case stage, phase, step, steps, fraction, message; case mediaSeconds = "media_s" }
    public init(stage: Stage, phase: String? = nil, step: Int? = nil, steps: Int? = nil, fraction: Double? = nil,
                mediaSeconds: Double? = nil, message: String? = nil) {
        self.stage = stage; self.phase = phase; self.step = step; self.steps = steps; self.fraction = fraction
        self.mediaSeconds = mediaSeconds; self.message = message
    }
}

// MARK: - Engine information (§4)

public struct EngineInfo: Codable, Sendable, Equatable {
    public struct Implementation: Codable, Sendable, Equatable {
        public var name: String
        public var version: String
        public var url: String?
        public init(name: String, version: String, url: String? = nil) { self.name = name; self.version = version; self.url = url }
    }
    public struct ProfileVersions: Codable, Sendable, Equatable {
        public var id: String
        public var versions: [String]
        public init(id: String, versions: [String]) { self.id = id; self.versions = versions }
    }
    public struct TLS: Codable, Sendable, Equatable {
        public var fingerprintSHA256: String
        enum CodingKeys: String, CodingKey { case fingerprintSHA256 = "fingerprint_sha256" }
        public init(fingerprintSHA256: String) { self.fingerprintSHA256 = fingerprintSHA256 }
    }
    public struct Limits: Codable, Sendable, Equatable {
        public var maxUploadBytes: Int
        public var maxInlineBytes: Int
        public var maxQueuedJobsPerClient: Int?
        /// With `assets`: the longest an asset may be kept (§8.1), at most 604 800.
        public var maxAssetTTLSeconds: Int?
        /// With `assets`: the total size of one client's assets.
        public var maxAssetBytesPerClient: Int?
        enum CodingKeys: String, CodingKey {
            case maxUploadBytes = "max_upload_bytes"
            case maxInlineBytes = "max_inline_bytes"
            case maxQueuedJobsPerClient = "max_queued_jobs_per_client"
            case maxAssetTTLSeconds = "max_asset_ttl_s"
            case maxAssetBytesPerClient = "max_asset_bytes_per_client"
        }
        public init(maxUploadBytes: Int, maxInlineBytes: Int, maxQueuedJobsPerClient: Int? = nil, maxAssetTTLSeconds: Int? = nil,
                    maxAssetBytesPerClient: Int? = nil) {
            self.maxUploadBytes = maxUploadBytes; self.maxInlineBytes = maxInlineBytes
            self.maxQueuedJobsPerClient = maxQueuedJobsPerClient
            self.maxAssetTTLSeconds = maxAssetTTLSeconds; self.maxAssetBytesPerClient = maxAssetBytesPerClient
        }
    }
    public struct Retention: Codable, Sendable, Equatable {
        public var outputsTTLSeconds: Int
        public var jobRecordTTLSeconds: Int
        enum CodingKeys: String, CodingKey {
            case outputsTTLSeconds = "outputs_ttl_s"
            case jobRecordTTLSeconds = "job_record_ttl_s"
        }
        public init(outputsTTLSeconds: Int, jobRecordTTLSeconds: Int) {
            self.outputsTTLSeconds = outputsTTLSeconds; self.jobRecordTTLSeconds = jobRecordTTLSeconds
        }
    }

    public var id: String
    public var name: String
    public var implementation: Implementation
    public var baseVersions: [String]
    public var profiles: [ProfileVersions]
    public var auth: AuthMode
    public var tls: TLS?
    public var features: [Feature]
    public var limits: Limits
    public var retention: Retention

    enum CodingKeys: String, CodingKey {
        case id, name, implementation, profiles, auth, tls, features, limits, retention
        case baseVersions = "base_versions"
    }

    public init(id: String, name: String, implementation: Implementation, baseVersions: [String],
                profiles: [ProfileVersions], auth: AuthMode, tls: TLS? = nil, features: [Feature], limits: Limits,
                retention: Retention) {
        self.id = id; self.name = name; self.implementation = implementation; self.baseVersions = baseVersions
        self.profiles = profiles; self.auth = auth; self.tls = tls; self.features = features
        self.limits = limits; self.retention = retention
    }
}

// MARK: - Descriptors (§6)

public struct InputSpec: Codable, Sendable, Equatable {
    public var name: String
    public var kind: Kind
    public var required: Bool
    public var min: Int?
    public var max: Int?
    public var mediaTypes: [String]?
    public var notes: String?
    enum CodingKeys: String, CodingKey { case name, kind, required, min, max, notes; case mediaTypes = "media_types" }
    public init(name: String, kind: Kind, required: Bool, min: Int? = nil, max: Int? = nil, mediaTypes: [String]? = nil,
                notes: String? = nil) {
        self.name = name; self.kind = kind; self.required = required; self.min = min; self.max = max
        self.mediaTypes = mediaTypes; self.notes = notes
    }
}

public struct OutputSpec: Codable, Sendable, Equatable {
    /// The encodings an output can stream in (§6): only an `audio` output whose `max` is 1.
    public struct Stream: Codable, Sendable, Equatable {
        public var encodings: [StreamEncoding]
        public init(encodings: [StreamEncoding]) { self.encodings = encodings }
    }
    public var name: String
    public var kind: Kind
    public var mediaTypes: [String]?
    public var min: Int?
    public var max: Int?
    public var stream: Stream?
    enum CodingKeys: String, CodingKey { case name, kind, min, max, stream; case mediaTypes = "media_types" }
    public init(name: String, kind: Kind, mediaTypes: [String]? = nil, min: Int? = nil, max: Int? = nil, stream: Stream? = nil) {
        self.name = name; self.kind = kind; self.mediaTypes = mediaTypes; self.min = min; self.max = max; self.stream = stream
    }
}

public struct ModelOffer: Codable, Sendable, Equatable {
    public enum MemoryClass: String, Codable, Sendable { case small, medium, large, xlarge }
    public enum SpeedClass: String, Codable, Sendable { case fast, standard, slow }
    public var id: String
    public var title: String
    public var license: License
    /// The SPDX id of the code that runs the model (§6, §10.1), so a client can show it before a job runs.
    /// Informational: no part of notices or policy.
    public var portLicense: String?
    public var memoryClass: MemoryClass?
    public var speedClass: SpeedClass?
    public var qualityTiers: [QualityTier]
    public var isDefault: Bool?
    /// Never chosen by default: runs only when a request names it (Base §6 rule 2), e.g. research-licensed models.
    public var namedOnly: Bool?
    public var remoteProvider: RemoteProvider?
    /// Short usage guidance for this model (Base §6): prompting rules, limits. Clients MAY show it; the MCP binding
    /// includes it in the tool description.
    public var notes: String?
    /// The adapters this model accepts (§6.3).
    public var adapters: [AdapterOffer]?
    /// How many adapters one request may combine on this model; `adapterLimit` applies the default, 1.
    public var maxAdapters: Int?
    /// What this model supports beyond what every offer of the operation accepts (§6.4): Base keys (`stream`, `seed`,
    /// `voices`) and the profile's. A key's definition says what its absence means; read them through `supports(_:)`.
    public var supports: [String: JSONValue]?
    /// This model's own limits, each within the operation's (§6.4).
    public var limits: Descriptor.Limits?
    enum CodingKeys: String, CodingKey {
        case id, title, license, notes, adapters, supports, limits
        case memoryClass = "memory_class"
        case speedClass = "speed_class"
        case qualityTiers = "quality_tiers"
        case isDefault = "default"
        case namedOnly = "named_only"
        case remoteProvider = "remote_provider"
        case maxAdapters = "max_adapters"
        case portLicense = "port_license"
    }
    public init(id: String, title: String, license: License, memoryClass: MemoryClass? = nil, speedClass: SpeedClass? = nil,
                qualityTiers: [QualityTier], isDefault: Bool? = nil, namedOnly: Bool? = nil, remoteProvider: RemoteProvider? = nil,
                notes: String? = nil, adapters: [AdapterOffer]? = nil, maxAdapters: Int? = nil,
                supports: [String: JSONValue]? = nil, limits: Descriptor.Limits? = nil, portLicense: String? = nil) {
        self.portLicense = portLicense
        self.id = id; self.title = title; self.license = license; self.memoryClass = memoryClass
        self.speedClass = speedClass; self.qualityTiers = qualityTiers; self.isDefault = isDefault
        self.namedOnly = namedOnly; self.remoteProvider = remoteProvider; self.notes = notes
        self.adapters = adapters; self.maxAdapters = maxAdapters; self.supports = supports; self.limits = limits
    }
    /// A `supports` key's value, if the offer declares it (§6.4).
    public func supports(_ key: String) -> JSONValue? { supports?[key] }
    /// `supports.stream` (absent: `false`).
    public var streams: Bool { supports?["stream"]?.boolValue ?? false }
    /// `supports.seed` (absent: `true`).
    public var usesSeed: Bool { supports?["seed"]?.boolValue ?? true }
    /// `supports.voices` (absent: 0).
    public var voiceCount: Int { supports?["voices"]?.intValue ?? 0 }
    /// `supports.watermark` (§6.4, RFC 0008): the scheme whose imperceptible watermark every output of this model
    /// carries, e.g. `audioseal`. Absent: none stated.
    public var watermark: String? { supports?["watermark"]?.stringValue }
    public var ref: ModelRef { ModelRef(id: id, title: title, license: license, portLicense: portLicense) }
    /// The adapter offer with this id, if this model lists it.
    public func adapter(_ id: String) -> AdapterOffer? { adapters?.first { $0.id == id } }
    /// How many adapters one request may combine (§6.3: `max_adapters`, default 1).
    public var adapterLimit: Int { maxAdapters ?? 1 }
}

/// An adapter a model offer accepts (§6.3): small weights, such as a LoRA, chosen by id like a model.
public struct AdapterOffer: Codable, Sendable, Equatable {
    /// One medium an `ic` adapter takes, in slot order. The profile says which input fills the slots.
    public struct Slot: Codable, Sendable, Equatable {
        public var role: String
        public var kind: Kind
        /// `true` when absent.
        public var required: Bool?
        /// What the slot wants, for people (e.g. "An OpenPose skeleton.").
        public var notes: String?
        public init(role: String, kind: Kind, required: Bool? = nil, notes: String? = nil) {
            self.role = role; self.kind = kind; self.required = required; self.notes = notes
        }
        public var isRequired: Bool { required ?? true }
    }
    public struct Strength: Codable, Sendable, Equatable {
        public var min: Double
        public var max: Double
        public var defaultValue: Double
        enum CodingKeys: String, CodingKey { case min, max; case defaultValue = "default" }
        public init(min: Double, max: Double, defaultValue: Double) { self.min = min; self.max = max; self.defaultValue = defaultValue }
        public func contains(_ value: Double) -> Bool { value >= min && value <= max }
    }
    public var id: String
    public var title: String
    public var kind: AdapterKind
    public var slots: [Slot]?
    public var strength: Strength
    public var license: License
    public var notes: String?
    public init(id: String, title: String, kind: AdapterKind = .plain, slots: [Slot]? = nil, strength: Strength, license: License,
                notes: String? = nil) {
        self.id = id; self.title = title; self.kind = kind; self.slots = slots; self.strength = strength
        self.license = license; self.notes = notes
    }
    /// The slots a request must fill.
    public var requiredSlots: Int { (slots ?? []).filter(\.isRequired).count }
    public func ref(strength: Double) -> AdapterRef { AdapterRef(id: id, title: title, license: license, strength: strength) }
}

public struct ExtensionSpec: Codable, Sendable, Equatable {
    public var name: String
    public var title: String
    public var schema: JSONValue
    public init(name: String, title: String, schema: JSONValue) { self.name = name; self.title = title; self.schema = schema }
}

public struct Descriptor: Codable, Sendable, Equatable {
    /// An operation's limits, or an offer's narrower ones (§6.4): Base's fields, and the limit fields the profile defines
    /// (`max_…`, `min_…`), kept in `profile`.
    public struct Limits: Codable, Sendable, Equatable {
        public var maxWidth: Int?
        public var maxHeight: Int?
        public var maxMegapixels: Double?
        public var maxDurationSeconds: Double?
        public var maxInputs: Int?
        public var maxCount: Int?
        /// Limit fields a profile defines, by name (e.g. Audio's `max_text_chars`, Image's `max_layer_count`).
        public var profile: [String: Double]
        enum CodingKeys: String, CodingKey, CaseIterable {
            case maxWidth = "max_width", maxHeight = "max_height", maxMegapixels = "max_megapixels"
            case maxDurationSeconds = "max_duration_s", maxInputs = "max_inputs", maxCount = "max_count"
        }
        struct AnyKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        public init(maxWidth: Int? = nil, maxHeight: Int? = nil, maxMegapixels: Double? = nil,
                    maxDurationSeconds: Double? = nil, maxInputs: Int? = nil, maxCount: Int? = nil,
                    profile: [String: Double] = [:]) {
            self.maxWidth = maxWidth; self.maxHeight = maxHeight; self.maxMegapixels = maxMegapixels
            self.maxDurationSeconds = maxDurationSeconds; self.maxInputs = maxInputs; self.maxCount = maxCount
            self.profile = profile
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            maxWidth = try c.decodeIfPresent(Int.self, forKey: .maxWidth)
            maxHeight = try c.decodeIfPresent(Int.self, forKey: .maxHeight)
            maxMegapixels = try c.decodeIfPresent(Double.self, forKey: .maxMegapixels)
            maxDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .maxDurationSeconds)
            maxInputs = try c.decodeIfPresent(Int.self, forKey: .maxInputs)
            maxCount = try c.decodeIfPresent(Int.self, forKey: .maxCount)
            let all = try decoder.container(keyedBy: AnyKey.self)
            let known = Set(CodingKeys.allCases.map(\.rawValue))
            profile = [:]
            for key in all.allKeys where !known.contains(key.stringValue) {
                profile[key.stringValue] = try all.decode(Double.self, forKey: key)
            }
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(maxWidth, forKey: .maxWidth)
            try c.encodeIfPresent(maxHeight, forKey: .maxHeight)
            try c.encodeIfPresent(maxMegapixels, forKey: .maxMegapixels)
            try c.encodeIfPresent(maxDurationSeconds, forKey: .maxDurationSeconds)
            try c.encodeIfPresent(maxInputs, forKey: .maxInputs)
            try c.encodeIfPresent(maxCount, forKey: .maxCount)
            var all = encoder.container(keyedBy: AnyKey.self)
            for (k, v) in profile.sorted(by: { $0.key < $1.key }) { try all.encode(v, forKey: AnyKey(stringValue: k)) }
        }
        /// Any limit by its wire name, Base's or the profile's.
        public func value(_ name: String) -> Double? {
            switch name {
            case "max_width": maxWidth.map(Double.init)
            case "max_height": maxHeight.map(Double.init)
            case "max_megapixels": maxMegapixels
            case "max_duration_s": maxDurationSeconds
            case "max_inputs": maxInputs.map(Double.init)
            case "max_count": maxCount.map(Double.init)
            default: profile[name]
            }
        }
    }
    public struct Remote: Codable, Sendable, Equatable {
        public var possible: Bool
        public var providers: [RemoteProvider]?
        public init(possible: Bool, providers: [RemoteProvider]? = nil) { self.possible = possible; self.providers = providers }
    }
    public struct Retention: Codable, Sendable, Equatable {
        public var outputsTTLSeconds: Int?
        enum CodingKeys: String, CodingKey { case outputsTTLSeconds = "outputs_ttl_s" }
        public init(outputsTTLSeconds: Int?) { self.outputsTTLSeconds = outputsTTLSeconds }
    }

    public var operation: String
    public var profile: String
    public var profileVersion: String
    public var title: String
    public var summary: String?
    public var inputs: [InputSpec]
    /// A JSON Schema (draft 2020-12) object with `x-mes-ui` hints on each property.
    public var params: JSONValue
    public var outputs: [OutputSpec]
    public var limits: Limits?
    public var qualityTiers: [QualityTier]
    public var models: [ModelOffer]
    public var extensions: [ExtensionSpec]?
    public var remote: Remote?
    public var retention: Retention?

    enum CodingKeys: String, CodingKey {
        case operation, profile, title, summary, inputs, params, outputs, limits, models, extensions, remote, retention
        case profileVersion = "profile_version"
        case qualityTiers = "quality_tiers"
    }

    public init(operation: String, profile: String, profileVersion: String, title: String, summary: String? = nil,
                inputs: [InputSpec], params: JSONValue, outputs: [OutputSpec], limits: Limits? = nil,
                qualityTiers: [QualityTier], models: [ModelOffer], extensions: [ExtensionSpec]? = nil,
                remote: Remote? = nil, retention: Retention? = nil) {
        self.operation = operation; self.profile = profile; self.profileVersion = profileVersion; self.title = title
        self.summary = summary; self.inputs = inputs; self.params = params; self.outputs = outputs
        self.limits = limits; self.qualityTiers = qualityTiers; self.models = models; self.extensions = extensions
        self.remote = remote; self.retention = retention
    }
}

public struct OperationsList: Codable, Sendable, Equatable {
    public var operations: [Descriptor]
    public var etag: String
    public init(operations: [Descriptor], etag: String) { self.operations = operations; self.etag = etag }
}

// MARK: - Job requests (§7.1, §8, §9)

public struct Policy: Codable, Sendable, Equatable {
    public enum LicensePolicy: String, Codable, Sendable { case any, commercialUse = "commercial-use" }
    public enum RemotePolicy: String, Codable, Sendable { case forbid, allow }
    public var license: LicensePolicy?
    public var remote: RemotePolicy?
    /// The `spdx` ids of licences whose terms the client's user has accepted (§10.2 rule 4, §10.3).
    public var accepted: [String]?
    public init(license: LicensePolicy? = nil, remote: RemotePolicy? = nil, accepted: [String]? = nil) {
        self.license = license; self.remote = remote; self.accepted = accepted
    }
    public var effectiveLicense: LicensePolicy { license ?? .any }
    public var effectiveRemote: RemotePolicy { remote ?? .forbid }
    /// The error `reason` for a licence whose terms the request's user hasn't accepted (§10.3).
    public static let termsNotAcceptedReason = "terms_not_accepted"

    /// Whether `offer` may run under this policy (Base §10.2, §10.3).
    public func allows(_ offer: ModelOffer) -> Bool {
        if !allows(offer.license) { return false }
        if offer.remoteProvider != nil, effectiveRemote != .allow { return false }
        return true
    }

    /// Whether weights under `license` may take part in a job under this policy: its model, adapters and helpers
    /// (Base §10.3).
    public func allows(_ license: License) -> Bool {
        allowsUse(license) && hasAccepted(license)
    }

    /// The `license` and `remote` rules alone, without users' acceptance.
    public func allowsUse(_ license: License) -> Bool {
        effectiveLicense != .commercialUse || license.commercialUse == .yes
    }

    /// Whether the request carries its user's acceptance of `license`, where its terms need one (§10.2 rule 4).
    public func hasAccepted(_ license: License) -> Bool {
        !license.needsUserAcceptance || (accepted ?? []).contains(license.spdx)
    }
}

/// One adapter a request asks for (§6.3, §7.1). Without `strength`, the adapter's default.
public struct AdapterRequest: Codable, Sendable, Equatable {
    public var id: String
    public var strength: Double?
    public init(id: String, strength: Double? = nil) { self.id = id; self.strength = strength }
}

public struct Grant: Codable, Sendable, Equatable {
    public var url: String
    public var token: String
    public var mediaType: String
    public var bytes: Int?
    public var sha256: String?
    enum CodingKeys: String, CodingKey { case url, token, bytes, sha256; case mediaType = "media_type" }
    public init(url: String, token: String, mediaType: String, bytes: Int? = nil, sha256: String? = nil) {
        self.url = url; self.token = token; self.mediaType = mediaType; self.bytes = bytes; self.sha256 = sha256
    }
}

/// One media (or data) input value.
public enum InputValue: Sendable, Equatable, Codable {
    case inline(mediaType: String, data: Data)
    case upload(String)
    case grant(Grant)
    case data(JSONValue)
    /// An asset the client created (§8.1), usable by any number of its jobs.
    case asset(String)

    enum Keys: String, CodingKey { case inline, upload, grant, data, asset }
    struct Inline: Codable { var media_type: String; var data: String }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        guard c.allKeys.count == 1, let key = c.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "an input value has exactly one of inline, upload, grant, data, asset"))
        }
        switch key {
        case .inline:
            let i = try c.decode(Inline.self, forKey: .inline)
            guard let bytes = Data(base64Encoded: i.data) else {
                throw DecodingError.dataCorruptedError(forKey: .inline, in: c, debugDescription: "inline data is not base64")
            }
            self = .inline(mediaType: i.media_type, data: bytes)
        case .upload: self = .upload(try c.decode(String.self, forKey: .upload))
        case .grant: self = .grant(try c.decode(Grant.self, forKey: .grant))
        case .data: self = .data(try c.decode(JSONValue.self, forKey: .data))
        case .asset: self = .asset(try c.decode(String.self, forKey: .asset))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .inline(let mt, let d): try c.encode(Inline(media_type: mt, data: d.base64EncodedString()), forKey: .inline)
        case .upload(let id): try c.encode(id, forKey: .upload)
        case .grant(let g): try c.encode(g, forKey: .grant)
        case .data(let v): try c.encode(v, forKey: .data)
        case .asset(let id): try c.encode(id, forKey: .asset)
        }
    }
}

/// A named input in a request: text, one value, or several.
public enum RequestInput: Sendable, Equatable, Codable {
    case text(String)
    case one(InputValue)
    case many([InputValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .text(s) }
        else if let a = try? c.decode([InputValue].self) { self = .many(a) }
        else { self = .one(try c.decode(InputValue.self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .text(let s): try c.encode(s)
        case .one(let v): try c.encode(v)
        case .many(let a): try c.encode(a)
        }
    }

    public var values: [InputValue] {
        switch self {
        case .text: return []
        case .one(let v): return [v]
        case .many(let a): return a
        }
    }
}

public struct JobRequest: Codable, Sendable, Equatable {
    public var operation: String
    public var inputs: [String: RequestInput]?
    public var params: [String: JSONValue]?
    public var model: String?
    public var policy: Policy?
    public var extensions: [String: JSONValue]?
    /// Adapters to apply, in order (§6.3). Send them only to offers that list them.
    public var adapters: [AdapterRequest]?
    /// Outputs to stream as chunks while the job runs (§7.1). Send it only to offers with `supports.stream`.
    public var stream: [StreamRequest]?
    public var clientRef: String?
    enum CodingKeys: String, CodingKey, CaseIterable { case operation, inputs, params, model, policy, extensions, adapters, stream; case clientRef = "client_ref" }

    /// The members a job request may have (§7.1).
    public static let fields: [String] = CodingKeys.allCases.map(\.stringValue)

    /// A member of a request body that Base doesn't define (§7.1), the first by name; nil when there is none, or the
    /// body isn't a JSON object (which decoding refuses). `model_params` beside `params` is one: a model's own values go
    /// in `extensions`.
    public static func unknownField(in body: Data) -> String? {
        guard let object = (try? MESJSON.decoder.decode(JSONValue.self, from: body))?.objectValue else { return nil }
        return object.keys.sorted().first { !fields.contains($0) }
    }

    public init(operation: String, inputs: [String: RequestInput]? = nil, params: [String: JSONValue]? = nil,
                model: String? = nil, policy: Policy? = nil, extensions: [String: JSONValue]? = nil,
                adapters: [AdapterRequest]? = nil, stream: [StreamRequest]? = nil, clientRef: String? = nil) {
        self.operation = operation; self.inputs = inputs; self.params = params; self.model = model
        self.policy = policy; self.extensions = extensions; self.adapters = adapters; self.stream = stream; self.clientRef = clientRef
    }
}

/// One output a request asks to stream (§7.1). Without `encoding`, the first the output spec lists.
public struct StreamRequest: Codable, Sendable, Equatable {
    public var output: String
    public var encoding: StreamEncoding?
    public init(output: String, encoding: StreamEncoding? = nil) { self.output = output; self.encoding = encoding }
}

/// A stream as the plan states it (§7.2): its format, once the model is chosen.
public struct StreamPlan: Codable, Sendable, Equatable {
    public var output: String
    public var encoding: StreamEncoding
    public var sampleRate: Int
    public var channels: Int
    enum CodingKeys: String, CodingKey { case output, encoding, channels; case sampleRate = "sample_rate" }
    public init(output: String, encoding: StreamEncoding, sampleRate: Int, channels: Int) {
        self.output = output; self.encoding = encoding; self.sampleRate = sampleRate; self.channels = channels
    }
    /// Bytes per frame (one sample per channel).
    public var frameBytes: Int { encoding.sampleBytes * channels }
}

/// A file a client keeps on the engine for reuse by its jobs (§8.1).
public struct Asset: Codable, Sendable, Equatable {
    public var assetID: String
    public var mediaType: String
    public var bytes: Int
    public var sha256: String
    public var createdAt: Date
    public var expiresAt: Date
    enum CodingKeys: String, CodingKey {
        case bytes, sha256
        case assetID = "asset_id", mediaType = "media_type", createdAt = "created_at", expiresAt = "expires_at"
    }
    public init(assetID: String, mediaType: String, bytes: Int, sha256: String, createdAt: Date, expiresAt: Date) {
        self.assetID = assetID; self.mediaType = mediaType; self.bytes = bytes; self.sha256 = sha256
        self.createdAt = createdAt; self.expiresAt = expiresAt
    }
}

public struct AssetList: Codable, Sendable, Equatable {
    public var assets: [Asset]
    public init(assets: [Asset]) { self.assets = assets }
}

/// A preset voice a model offers by name (§6.5).
public struct Voice: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var languages: [String]?
    public var tags: [String]?
    public var notes: String?
    /// An `href` on the engine to a short sample of the voice.
    public var sample: String?
    /// The voice's own terms, on top of its model's (§10.2).
    public var license: License?
    public init(id: String, title: String, languages: [String]? = nil, tags: [String]? = nil, notes: String? = nil,
                sample: String? = nil, license: License? = nil) {
        self.id = id; self.title = title; self.languages = languages; self.tags = tags; self.notes = notes
        self.sample = sample; self.license = license
    }
    public var ref: VoiceRef { VoiceRef(id: id, title: title, license: license) }
}

/// `GET {path}/operations/{operation}/models/{model}/voices` (§6.5).
public struct VoiceList: Codable, Sendable, Equatable {
    public var voices: [Voice]
    public var etag: String
    public init(voices: [Voice], etag: String) { self.voices = voices; self.etag = etag }
}

/// The preset voice a job used (§10.1).
public struct VoiceRef: Codable, Sendable, Equatable {
    public var id: String
    public var title: String?
    public var license: License?
    public init(id: String, title: String? = nil, license: License? = nil) { self.id = id; self.title = title; self.license = license }
}

public struct Upload: Codable, Sendable, Equatable {
    public var uploadID: String
    public var mediaType: String
    public var bytes: Int
    public var sha256: String
    public var expiresAt: Date
    enum CodingKeys: String, CodingKey {
        case bytes, sha256
        case uploadID = "upload_id", mediaType = "media_type", expiresAt = "expires_at"
    }
    public init(uploadID: String, mediaType: String, bytes: Int, sha256: String, expiresAt: Date) {
        self.uploadID = uploadID; self.mediaType = mediaType; self.bytes = bytes; self.sha256 = sha256; self.expiresAt = expiresAt
    }
}

// MARK: - Jobs (§7.2, §10)

public struct Output: Codable, Sendable, Equatable {
    public var index: Int
    public var name: String
    public var kind: Kind
    public var mediaType: String
    public var bytes: Int
    public var sha256: String
    public var href: String
    public var width: Int?
    public var height: Int?
    public var durationSeconds: Double?
    public var fps: Double?
    /// A video output's frame count, or a motion's key times (§10.1).
    public var frames: Int?
    /// Audio facts (§10.1). On a video output they describe its audio track, and are absent when it has none.
    public var sampleRate: Int?
    public var channels: Int?
    public var bitDepth: Int?
    public var value: JSONValue?
    /// Mesh facts (§10.1, RFC 0007): vertices and triangles summed over every primitive, the axis-aligned box in metres,
    /// the largest texture's longest side (exactly when textured) and the skin's joints (exactly when skinned).
    public var vertices: Int?
    public var faces: Int?
    public var bounds: MeshBounds?
    public var textureSize: Int?
    public var joints: Int?
    /// A motion's humanoid bones with a rotation track (§10.1, RFC 0016), beside `durationSeconds`, `fps` and `frames`.
    public var bones: Int?
    enum CodingKeys: String, CodingKey {
        case index, name, kind, bytes, sha256, href, width, height, fps, frames, channels, value
        case mediaType = "media_type", durationSeconds = "duration_s", sampleRate = "sample_rate", bitDepth = "bit_depth"
        case vertices, faces, bounds, joints, bones, textureSize = "texture_size"
    }
    public init(index: Int, name: String, kind: Kind, mediaType: String, bytes: Int, sha256: String, href: String,
                width: Int? = nil, height: Int? = nil, durationSeconds: Double? = nil, fps: Double? = nil, frames: Int? = nil,
                sampleRate: Int? = nil, channels: Int? = nil, bitDepth: Int? = nil, value: JSONValue? = nil,
                vertices: Int? = nil, faces: Int? = nil, bounds: MeshBounds? = nil, textureSize: Int? = nil, joints: Int? = nil,
                bones: Int? = nil) {
        self.index = index; self.name = name; self.kind = kind; self.mediaType = mediaType; self.bytes = bytes
        self.sha256 = sha256; self.href = href; self.width = width; self.height = height
        self.durationSeconds = durationSeconds; self.fps = fps; self.frames = frames; self.sampleRate = sampleRate
        self.channels = channels; self.bitDepth = bitDepth; self.value = value
        self.vertices = vertices; self.faces = faces; self.bounds = bounds; self.textureSize = textureSize; self.joints = joints
        self.bones = bones
    }

    /// Whether a video output carries an audio track (§10.1).
    public var hasAudioTrack: Bool { kind == .video && sampleRate != nil }
    /// Whether this is a 3D asset (RFC 0007).
    public var isMesh: Bool { kind == .mesh }
    /// Whether this is a humanoid motion (RFC 0016).
    public var isMotion: Bool { kind == .motion }
}

/// A mesh's axis-aligned bounding box in scene space, in metres (§10.1, RFC 0007).
public struct MeshBounds: Codable, Sendable, Equatable {
    public var min: [Double]
    public var max: [Double]
    public init(min: [Double], max: [Double]) { self.min = min; self.max = max }

    /// The box's size along X, Y and Z.
    public var extents: [Double] { zip(min, max).map { $1 - $0 } }
    /// The box's centre.
    public var center: [Double] { zip(min, max).map { ($0 + $1) / 2 } }
    /// The thinnest extent over the longest (0 for an empty box): under `MeshProfile.flatRatio` a result is flat (Mesh §1.8).
    public var thinness: Double {
        let e = extents
        guard let hi = e.max(), hi > 0, let lo = e.min() else { return 0 }
        return lo / hi
    }
}

public struct Plan: Codable, Sendable, Equatable {
    public var model: ModelRef
    public var effective: [String: JSONValue]
    public var remoteProvider: RemoteProvider?
    /// The streams the request asked for, with their format (§7.2).
    public var streams: [StreamPlan]?
    enum CodingKeys: String, CodingKey { case model, effective, streams; case remoteProvider = "remote_provider" }
    public init(model: ModelRef, effective: [String: JSONValue], remoteProvider: RemoteProvider? = nil, streams: [StreamPlan]? = nil) {
        self.model = model; self.effective = effective; self.remoteProvider = remoteProvider; self.streams = streams
    }
}

public struct Provenance: Codable, Sendable, Equatable {
    public struct Engine: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var implementation: String
        public var version: String
        public init(id: String, name: String, implementation: String, version: String) {
            self.id = id; self.name = name; self.implementation = implementation; self.version = version
        }
    }
    public struct Timings: Codable, Sendable, Equatable {
        public var receivedAt: Date
        public var startedAt: Date?
        public var finishedAt: Date?
        public var queueMs: Int?
        public var prepareMs: Int?
        public var runMs: Int?
        enum CodingKeys: String, CodingKey {
            case receivedAt = "received_at", startedAt = "started_at", finishedAt = "finished_at"
            case queueMs = "queue_ms", prepareMs = "prepare_ms", runMs = "run_ms"
        }
        public init(receivedAt: Date, startedAt: Date? = nil, finishedAt: Date? = nil, queueMs: Int? = nil,
                    prepareMs: Int? = nil, runMs: Int? = nil) {
            self.receivedAt = receivedAt; self.startedAt = startedAt; self.finishedAt = finishedAt
            self.queueMs = queueMs; self.prepareMs = prepareMs; self.runMs = runMs
        }
    }
    public var engine: Engine
    public var operation: String
    public var profileVersion: String
    /// The model that produced the output (§10.1).
    public var model: ModelRef
    /// The chosen model, when `model` isn't it: a fallback after an unusable result, warned `model_fallback`.
    public var substitutedFor: SubstitutedModel?
    /// The adapters the job applied (§6.3), with their strengths. Nil when none.
    public var adapters: [AdapterRef]?
    /// Other models that shaped the result (§10.1), e.g. a prompt enhancer. Nil when none.
    public var helpers: [HelperRef]?
    /// The preset voice the job used (§6.5). Nil when none.
    public var voice: VoiceRef?
    public var remoteProvider: RemoteProvider?
    public var seed: Int?
    public var timings: Timings
    enum CodingKeys: String, CodingKey {
        case engine, operation, model, adapters, helpers, voice, seed, timings
        case profileVersion = "profile_version", remoteProvider = "remote_provider"
        case substitutedFor = "substituted_for"
    }
    public init(engine: Engine, operation: String, profileVersion: String, model: ModelRef,
                substitutedFor: SubstitutedModel? = nil, adapters: [AdapterRef]? = nil,
                helpers: [HelperRef]? = nil, voice: VoiceRef? = nil, remoteProvider: RemoteProvider? = nil, seed: Int? = nil,
                timings: Timings) {
        self.engine = engine; self.operation = operation; self.profileVersion = profileVersion; self.model = model
        self.substitutedFor = substitutedFor
        self.adapters = adapters; self.helpers = helpers; self.voice = voice
        self.remoteProvider = remoteProvider; self.seed = seed; self.timings = timings
    }
}

public struct JobResult: Codable, Sendable, Equatable {
    public var outputs: [Output]
    public var effective: [String: JSONValue]
    public var provenance: Provenance
    public init(outputs: [Output], effective: [String: JSONValue], provenance: Provenance) {
        self.outputs = outputs; self.effective = effective; self.provenance = provenance
    }
}

public struct Job: Codable, Sendable, Equatable {
    public struct Retention: Codable, Sendable, Equatable {
        public var outputsExpireAt: Date?
        public var recordExpiresAt: Date
        enum CodingKeys: String, CodingKey { case outputsExpireAt = "outputs_expire_at", recordExpiresAt = "record_expires_at" }
        public init(outputsExpireAt: Date? = nil, recordExpiresAt: Date) {
            self.outputsExpireAt = outputsExpireAt; self.recordExpiresAt = recordExpiresAt
        }
    }
    public var id: String
    public var operation: String
    public var clientRef: String?
    public var state: JobState
    public var outcome: Outcome?
    public var plan: Plan?
    public var progress: JobProgress?
    public var warnings: [Warning]
    public var result: JobResult?
    public var error: MESError?
    public var retention: Retention
    public var createdAt: Date
    public var updatedAt: Date
    enum CodingKeys: String, CodingKey {
        case id, operation, state, outcome, plan, progress, warnings, result, error, retention
        case clientRef = "client_ref", createdAt = "created_at", updatedAt = "updated_at"
    }
    public init(id: String, operation: String, clientRef: String? = nil, state: JobState, outcome: Outcome? = nil,
                plan: Plan? = nil, progress: JobProgress? = nil, warnings: [Warning] = [], result: JobResult? = nil,
                error: MESError? = nil, retention: Retention, createdAt: Date, updatedAt: Date) {
        self.id = id; self.operation = operation; self.clientRef = clientRef; self.state = state; self.outcome = outcome
        self.plan = plan; self.progress = progress; self.warnings = warnings; self.result = result; self.error = error
        self.retention = retention; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

// MARK: - Events (§11)

public enum EventType: String, Codable, Sendable, CaseIterable {
    case state = "job.state", plan = "job.plan", progress = "job.progress", preview = "job.preview"
    case warning = "job.warning", outputChunk = "job.output_chunk", outputReady = "job.output_ready", ended = "job.ended"
    case engineHealth = "engine.health", operationsChanged = "engine.operations_changed"
}

public struct Event: Codable, Sendable, Equatable {
    public var type: EventType
    public var job: String?
    public var clientRef: String?
    public var seq: Int
    public var time: Date
    public var data: JSONValue
    enum CodingKeys: String, CodingKey { case type, job, seq, time, data; case clientRef = "client_ref" }
    public init(type: EventType, job: String?, clientRef: String? = nil, seq: Int, time: Date, data: JSONValue) {
        self.type = type; self.job = job; self.clientRef = clientRef; self.seq = seq; self.time = time; self.data = data
    }
}

// MARK: - Health (§14)

public struct Health: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable { case ok, degraded, unavailable }
    public struct Memory: Codable, Sendable, Equatable {
        public var headroomBytes: Int?
        public var memoryClass: ModelOffer.MemoryClass?
        /// The engine's idle policy: a resident model unused this many seconds is unloaded (0: after every job). Nil: the
        /// engine doesn't say, or doesn't unload idle models (§14, AB-A-0260).
        public var idleUnloadSeconds: Int?
        enum CodingKeys: String, CodingKey {
            case headroomBytes = "headroom_bytes", memoryClass = "class", idleUnloadSeconds = "idle_unload_s"
        }
        public init(headroomBytes: Int? = nil, memoryClass: ModelOffer.MemoryClass? = nil, idleUnloadSeconds: Int? = nil) {
            self.headroomBytes = headroomBytes; self.memoryClass = memoryClass; self.idleUnloadSeconds = idleUnloadSeconds
        }
    }
    public var status: Status
    public var queueDepth: Int
    public var running: String?
    public var residentModels: [String]
    public var memory: Memory?
    public var estimatedWaitSeconds: Double?
    /// When each resident model will be unloaded if it stays idle, by model id (§14).
    public var residentUntil: [String: Date]?
    /// `x-<vendor>.<name>` members: what an engine says about itself that Base doesn't define (§14).
    public var extensions: [String: JSONValue]
    enum CodingKeys: String, CodingKey, CaseIterable {
        case status, running, memory
        case queueDepth = "queue_depth", residentModels = "resident_models", estimatedWaitSeconds = "estimated_wait_s"
        case residentUntil = "resident_until"
    }
    public init(status: Status, queueDepth: Int, running: String? = nil, residentModels: [String], memory: Memory? = nil,
                estimatedWaitSeconds: Double? = nil, residentUntil: [String: Date]? = nil, extensions: [String: JSONValue] = [:]) {
        self.status = status; self.queueDepth = queueDepth; self.running = running; self.residentModels = residentModels
        self.memory = memory; self.estimatedWaitSeconds = estimatedWaitSeconds; self.residentUntil = residentUntil
        self.extensions = extensions
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(Status.self, forKey: .status)
        queueDepth = try c.decode(Int.self, forKey: .queueDepth)
        running = try c.decodeIfPresent(String.self, forKey: .running)
        residentModels = try c.decode([String].self, forKey: .residentModels)
        memory = try c.decodeIfPresent(Memory.self, forKey: .memory)
        estimatedWaitSeconds = try c.decodeIfPresent(Double.self, forKey: .estimatedWaitSeconds)
        residentUntil = try c.decodeIfPresent([String: Date].self, forKey: .residentUntil)
        let all = try decoder.container(keyedBy: AnyKey.self)
        var ext: [String: JSONValue] = [:]
        for key in all.allKeys where key.stringValue.hasPrefix("x-") { ext[key.stringValue] = try all.decode(JSONValue.self, forKey: key) }
        extensions = ext
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(status, forKey: .status)
        try c.encode(queueDepth, forKey: .queueDepth)
        try c.encodeIfPresent(running, forKey: .running)
        try c.encode(residentModels, forKey: .residentModels)
        try c.encodeIfPresent(memory, forKey: .memory)
        try c.encodeIfPresent(estimatedWaitSeconds, forKey: .estimatedWaitSeconds)
        try c.encodeIfPresent(residentUntil, forKey: .residentUntil)
        var all = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in extensions where key.hasPrefix("x-") { try all.encode(value, forKey: AnyKey(stringValue: key)) }
    }
}

// MARK: - Pairing (§5)

public struct PairingRequest: Codable, Sendable, Equatable {
    public var clientID: String
    public var clientName: String
    public var clientKey: String
    public var clientNonce: String
    enum CodingKeys: String, CodingKey {
        case clientID = "client_id", clientName = "client_name", clientKey = "client_key", clientNonce = "client_nonce"
    }
    public init(clientID: String, clientName: String, clientKey: String, clientNonce: String) {
        self.clientID = clientID; self.clientName = clientName; self.clientKey = clientKey; self.clientNonce = clientNonce
    }
}

public struct PairingCreated: Codable, Sendable, Equatable {
    public var pairingID: String
    public var engineNonce: String
    public var expiresAt: Date
    enum CodingKeys: String, CodingKey { case pairingID = "pairing_id", engineNonce = "engine_nonce", expiresAt = "expires_at" }
    public init(pairingID: String, engineNonce: String, expiresAt: Date) {
        self.pairingID = pairingID; self.engineNonce = engineNonce; self.expiresAt = expiresAt
    }
}

public struct PairingApproved: Codable, Sendable, Equatable {
    public var token: String
    public var clientID: String
    enum CodingKeys: String, CodingKey { case token; case clientID = "client_id" }
    public init(token: String, clientID: String) { self.token = token; self.clientID = clientID }
}
