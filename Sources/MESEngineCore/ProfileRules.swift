import Foundation
import MESCore

/// Something a request uses that the offer serving it must support (Base §6.4 rule 2): a gate key, or a limit.
public struct OfferRequirement: Sendable {
    /// The parameter or input that uses it, for the refusal's `param`.
    public var param: String
    /// `unsupported_parameter` for a gate key, `out_of_limits` for a limit.
    public var code: MESErrorCode
    /// What the request uses, for messages: "the emotion 'happy'".
    public var what: String
    public var admits: @Sendable (ModelOffer) -> Bool

    public init(param: String, code: MESErrorCode = .unsupportedParameter, what: String,
                admits: @escaping @Sendable (ModelOffer) -> Bool) {
        self.param = param; self.code = code; self.what = what; self.admits = admits
    }

    /// A gate on a boolean key (absent `false` unless `absent` says otherwise).
    static func flag(_ key: String, absent: Bool = false, param: String, what: String) -> OfferRequirement {
        OfferRequirement(param: param, what: what) { $0.supports(key)?.boolValue ?? absent }
    }

    /// A gate on a list key: the offer lists `value` (absent: `absent`).
    static func listed(_ key: String, _ value: String, absent: [String], param: String, what: String) -> OfferRequirement {
        OfferRequirement(param: param, what: what) { offer in
            let list = offer.supports(key)?.arrayValue?.compactMap(\.stringValue) ?? absent
            return list.contains(value)
        }
    }

    /// A limit: the offer's `limits[field]`, when it has one, admits `value`.
    static func limit(_ field: String, _ value: Double, atMost: Bool = true, param: String, what: String) -> OfferRequirement {
        OfferRequirement(param: param, code: .outOfLimits, what: what) { offer in
            guard let bound = offer.limits?.value(field) else { return true }
            return atMost ? value <= bound : value >= bound
        }
    }
}

/// The profiles' per-offer rules (Base §6.4), applied by the kit to every request: what a request needs of its offer,
/// and the warnings an offer without a Warn key produces.
public enum ProfileRules {
    /// Rewrites what the engine resolves before anything reads the request: Audio's emotion aliases (§2.1).
    public static func normalize(_ request: JobRequest, descriptor: Descriptor) -> JobRequest {
        descriptor.profile == AudioProfile.id ? AudioProfileRules.normalize(request) : request
    }

    /// Structure a profile checks ahead of the descriptor's `params` schema, so it answers 400 `invalid_request` whatever
    /// range that schema gives its numbers (a number out of a schema's range is otherwise 422 `out_of_limits`): Mesh's
    /// `subject_box` (§2, RFC 0009), which is malformed, not over a limit, when it leaves the image or has no area, and
    /// Image's `subject` on `matte` (§3.3, RFC 0011), malformed the same ways, or with both forms, or with no include
    /// point; and Motion's span and `subject` (§3.1, RFC 0016).
    public static func validateStructure(_ request: JobRequest, descriptor: Descriptor) throws {
        if descriptor.profile == ImageProfile.id, descriptor.operation == ImageProfile.matte,
           let subject = request.params?[ImageProfile.Param.subject], let problem = ImageSubject.problem(subject) {
            throw MESError(.invalidRequest, problem, param: ImageProfile.Param.subject)
        }
        if descriptor.profile == MotionProfile.id { try MotionProfileRules.validateStructure(request) }
        guard descriptor.profile == MeshProfile.id, descriptor.operation == MeshProfileRules.generatePart,
              let box = request.params?[MeshProfile.Param.subjectBox], let problem = SubjectBox.problem(box) else { return }
        throw MESError(.invalidRequest, problem, param: MeshProfile.Param.subjectBox)
    }

    /// The gate keys and limits the request uses (Base §6.4).
    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        switch descriptor.profile {
        case AudioProfile.id: AudioProfileRules.requirements(request, descriptor: descriptor)
        case ImageProfile.id: ImageProfileRules.requirements(request, descriptor: descriptor)
        case VideoProfile.id: VideoProfileRules.requirements(request, descriptor: descriptor)
        case MeshProfile.id: MeshProfileRules.requirements(request, descriptor: descriptor)
        case MotionProfile.id: MotionProfileRules.requirements(request, descriptor: descriptor)
        default: []
        }
    }

    /// Warnings for Warn keys the chosen offer lacks (Base `seed`, and the profile's), produced by the kit so engines
    /// don't each implement them.
    public static func warnings(_ request: JobRequest, descriptor: Descriptor, model: ModelOffer) -> [Warning] {
        var out: [Warning] = []
        if request.params?["seed"] != nil, !model.usesSeed {
            out.append(Warning(code: BaseWarningCode.seedIgnored, message: "\(model.title) doesn't use a seed; its result doesn't depend on one.",
                               param: "seed"))
        }
        switch descriptor.profile {
        case AudioProfile.id: out += AudioProfileRules.warnings(request, descriptor: descriptor, model: model)
        case VideoProfile.id: out += VideoProfileRules.warnings(request, descriptor: descriptor, model: model)
        case ImageProfile.id:
            if let np = request.params?[ImageProfile.Param.negativePrompt]?.stringValue, !np.isEmpty,
               model.supports(ImageProfile.SupportsKey.negativePrompt)?.boolValue == false {
                out.append(Warning(code: ImageProfile.WarningCode.negativePromptIgnored,
                                   message: "\(model.title) can't use a negative prompt.", param: ImageProfile.Param.negativePrompt))
            }
        default: break
        }
        return out
    }

    /// Text inputs as the model should receive them, with the warnings that cost: Audio `speak` drops cues the model
    /// can't perform (§2.2).
    public static func prepareInputs(_ inputs: [String: [RunInput]], descriptor: Descriptor,
                                     model: ModelOffer) -> ([String: [RunInput]], [Warning]) {
        guard descriptor.operation == "audio.speak", case .text(let text)? = inputs[AudioProfile.Input.text]?.first else {
            return (inputs, [])
        }
        let (kept, warnings) = AudioProfileRules.removeUnsupportedCues(text, model: model)
        var out = inputs
        out[AudioProfile.Input.text] = [.text(kept)]
        return (out, warnings)
    }
}

extension ImageProfileRules {
    /// Image's per-offer rules (§2.1): `supports.composite` gates a composite and `limits.max_layer_count` bounds a
    /// count (`decompose`); `supports.subject` gates a subject's form (`matte`, §3.3); `limits.max_count` bounds how
    /// many boxes (`locate`, §3.4); `supports.question` gates a question (`describe`, §3.5).
    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        var out: [OfferRequirement] = []
        let params = request.params ?? [:]
        if descriptor.operation == ImageProfile.matte, let subject = ImageSubject(params[ImageProfile.Param.subject]) {
            out.append(.listed(ImageProfile.SupportsKey.subject, subject.form, absent: [], param: ImageProfile.Param.subject,
                               what: subject.form == "box" ? "a subject box" : "subject points"))
        }
        // §3.5 (RFC 0014): a question goes only to an offer that answers one; never to a captioner that would ignore it.
        if descriptor.operation == ImageProfile.describe, request.inputs?[ImageProfile.Input.question] != nil {
            out.append(.flag(ImageProfile.SupportsKey.question, param: ImageProfile.Input.question, what: "a question"))
        }
        if descriptor.operation == ImageProfile.locate, let count = params[ImageProfile.Param.count]?.numberValue {
            out.append(.limit("max_count", count, param: ImageProfile.Param.count, what: "\(Int(count)) boxes"))
        }
        guard descriptor.operation == "image.decompose" else { return out }
        if params[ImageProfile.Param.outputs]?.arrayValue?.contains(.string("composite")) == true {
            out.append(.flag(ImageProfile.SupportsKey.composite, absent: true, param: ImageProfile.Param.outputs, what: "a composite"))
        }
        if let count = params[ImageProfile.Param.layerCount]?.numberValue {
            out.append(.limit(ImageProfile.LimitField.maxLayerCount, count, param: ImageProfile.Param.layerCount,
                              what: "\(Int(count)) layers"))
        }
        return out
    }

    /// What the kit does to an `image.locate` job's outputs before serving them (§3.4, RFC 0010): the `boxes` value is
    /// read as boxes (anything else is the engine's error), each kept inside the image, the list put in descending score
    /// and cut to `count`; a list left empty gets the `nothing_found` warning unless the engine already gave it. Other
    /// operations' outputs pass unchanged.
    public static func finish(_ outputs: [ProducedOutput], request: JobRequest, model: ModelOffer) throws -> ([ProducedOutput], [Warning]) {
        guard request.operation == ImageProfile.locate,
              let i = outputs.firstIndex(where: { $0.name == ImageProfile.Output.boxes && $0.kind == .data }) else { return (outputs, []) }
        guard let found = LocatedBox.list(outputs[i].value) else {
            throw MESError(.engineError, "The engine's boxes output isn't a list of {x, y, width, height, label?, score?}.")
        }
        let count = request.params?[ImageProfile.Param.count]?.intValue ?? 1
        let served = LocatedBox.served(found, count: count)
        var out = outputs
        out[i].value = .array(served.map(\.json))
        guard served.isEmpty else { return (out, []) }
        return (out, [Warning(code: ImageProfile.WarningCode.nothingFound,
                              message: "\(model.title) found nothing in the picture for the prompt.", param: ImageProfile.Input.prompt)])
    }
}

/// The Audio profile's rules (spec/profiles/audio.md): request structure (400s), gates and limits per offer (§4), and
/// the warnings the kit produces for Warn keys.
public enum AudioProfileRules {
    typealias P = AudioProfile.Param
    typealias I = AudioProfile.Input
    typealias K = AudioProfile.SupportsKey
    typealias L = AudioProfile.LimitField

    /// The fields each speech edit kind needs, and may carry (§3.3).
    static let editFields = AudioProfile.editFields
    static let editAllowed = AudioProfile.editOptionalFields

    /// Emotion aliases resolved (§2.1): `emotion.label` and an `emotion` edit's label.
    public static func normalize(_ request: JobRequest) -> JobRequest {
        var r = request
        guard var params = r.params else { return r }
        if case .object(var emotion)? = params[P.emotion], let label = emotion["label"]?.stringValue,
           let canonical = AudioProfile.canonicalEmotion(label), canonical != label {
            emotion["label"] = .string(canonical)
            params[P.emotion] = .object(emotion)
        }
        if case .object(var edit)? = params[P.edit], let label = edit["emotion"]?.stringValue,
           let canonical = AudioProfile.canonicalEmotion(label), canonical != label {
            edit["emotion"] = .string(canonical)
            params[P.edit] = .object(edit)
        }
        r.params = params
        return r
    }

    /// Structural rules beyond the params schema: 400 `invalid_request`.
    public static func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        let params = request.params ?? [:], inputs = request.inputs ?? [:]
        if let spec = AudioProfile.operations.operations[descriptor.operation] {
            for name in spec.requiredParams ?? [] where params[name] == nil {
                throw MESError(.invalidRequest, "\(descriptor.operation) needs '\(name)'.", param: name)
            }
        }
        switch descriptor.operation {
        case "audio.speak":
            // §3.2: one voice, three ways.
            if params[P.voice] != nil, inputs[I.voiceRef] != nil {
                throw MESError(.invalidRequest, "Give a voice or a voice_ref, not both.", param: P.voice)
            }
            if inputs[I.voiceRefText] != nil, inputs[I.voiceRef] == nil {
                throw MESError(.invalidRequest, "voice_ref_text is the transcript of a voice_ref; send the clip too.", param: I.voiceRefText)
            }
        case "audio.edit_speech":
            guard let edit = params[P.edit]?.objectValue, let kind = edit["kind"]?.stringValue else { return }
            let needed = editFields[kind] ?? []
            for field in needed where edit[field] == nil {
                throw MESError(.invalidRequest, "A \(kind) edit needs '\(field)'.", param: P.edit)
            }
            let allowed = Set(["kind"] + needed + (editAllowed[kind] ?? []))
            if let extra = edit.keys.sorted().first(where: { !allowed.contains($0) }) {
                throw MESError(.invalidRequest, "A \(kind) edit takes no '\(extra)'.", param: P.edit)
            }
            if kind == "add_cue", edit["at"] != nil, edit["text"] != nil {
                throw MESError(.invalidRequest, "An add_cue edit places the cue with 'at' or with 'text', not both.", param: P.edit)
            }
        case "audio.separate":
            // §3.6: each stem once; the speaker stem and its pick go together; target and residual go with describe,
            // and describe with nothing else; spans go with describe, each ending after it starts, none overlapping.
            let stems = params[P.stems]?.arrayValue?.compactMap(\.stringValue)
            let described = AudioProfile.describedStems
            if params[P.describe] != nil {
                if let other = stems?.first(where: { !described.contains($0) }) {
                    throw MESError(.invalidRequest, "A description separates the target and the residual; '\(other)' is a labelled stem. Ask for one or the other.",
                                   param: P.stems)
                }
                if params[P.speaker] != nil {
                    throw MESError(.invalidRequest, "A speaker pick is for the speaker stem, not for a described sound.", param: P.speaker)
                }
            } else {
                if let stem = stems?.first(where: described.contains) {
                    throw MESError(.invalidRequest, "The \(stem) stem needs 'describe': say what sound to separate.", param: P.describe)
                }
                if params[P.spans] != nil {
                    throw MESError(.invalidRequest, "Spans say where a described sound is; give 'describe' too.", param: P.spans)
                }
            }
            if let spans = SeparationSpan.list(params[P.spans]), let problem = SeparationSpan.problem(spans) {
                throw MESError(.invalidRequest, problem, param: P.spans)
            }
            if let stems, let twice = stems.first(where: { s in stems.filter { $0 == s }.count > 1 }) {
                throw MESError(.invalidRequest, "The stem '\(twice)' is listed twice.", param: P.stems)
            }
            let pick = params[P.speaker]
            if stems?.contains("speaker") == true, pick == nil {
                throw MESError(.invalidRequest, "The speaker stem keeps one speaker: say which with 'speaker' ({ordinal} or {saying}).",
                               param: P.speaker)
            }
            if let stems, pick != nil, !stems.contains("speaker") {
                throw MESError(.invalidRequest, "A speaker pick is for the speaker stem; add 'speaker' to stems, or drop the pick.",
                               param: P.speaker)
            }
        case "audio.compose":
            let edit = params[P.edit]?.objectValue
            if edit != nil, inputs[I.source] == nil {
                throw MESError(.invalidRequest, "An edit reworks a source; send the source input.", param: P.edit)
            }
            if edit == nil, inputs[I.source] != nil {
                throw MESError(.invalidRequest, "A source is reworked by an edit; say which with 'edit'.", param: I.source)
            }
            if inputs[I.score] != nil, inputs[I.lyrics] == nil {
                throw MESError(.invalidRequest, "A score travels with the lyrics it was planned from; send them too.", param: I.score)
            }
            if let edit, let kind = edit["kind"]?.stringValue {
                switch kind {
                case "repaint":
                    guard let start = edit["start_s"]?.numberValue, let end = edit["end_s"]?.numberValue, end > start else {
                        throw MESError(.invalidRequest, "A repaint needs start_s before end_s.", param: P.edit)
                    }
                case "extend":
                    if (edit["before_s"]?.numberValue ?? 0) + (edit["after_s"]?.numberValue ?? 0) <= 0 {
                        throw MESError(.invalidRequest, "An extend needs before_s or after_s.", param: P.edit)
                    }
                default: break
                }
            }
        default: break
        }
    }

    /// Whether an offer's `languages` admits a BCP 47 tag: equal, or one a primary-language prefix of the other
    /// (`en` admits `en-GB`, and `en-GB` asks for an offer that speaks `en`).
    public static func languageMatches(_ requested: String, _ offered: [String]) -> Bool {
        let r = requested.lowercased()
        return offered.contains { o in
            let o = o.lowercased()
            return o == r || r.hasPrefix(o + "-") || o.hasPrefix(r + "-")
        }
    }

    static func language(_ value: String) -> OfferRequirement {
        OfferRequirement(param: P.language, what: "the language '\(value)'") { offer in
            guard let langs = offer.supports(K.languages)?.arrayValue?.compactMap(\.stringValue) else { return true }
            return languageMatches(value, langs)
        }
    }

    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        let params = request.params ?? [:], inputs = request.inputs ?? [:]
        var out: [OfferRequirement] = []
        func text(_ name: String) -> String? { if case .text(let s)? = inputs[name] { return s }; return nil }
        switch descriptor.operation {
        case "audio.design_voice":
            if let l = params[P.language]?.stringValue { out.append(language(l)) }
            if let d = text(I.description) {
                out.append(.limit(L.maxTextChars, Double(d.count), param: I.description, what: "a \(d.count)-character description"))
            }
        case "audio.speak":
            if let l = params[P.language]?.stringValue { out.append(language(l)) }
            if inputs[I.voiceRef] != nil {
                out.append(.flag(K.voiceRef, param: I.voiceRef, what: "a cloned voice (voice_ref)"))
                if inputs[I.voiceRefText] == nil {
                    out.append(OfferRequirement(param: I.voiceRefText, what: "a voice_ref without its transcript") {
                        $0.supports(K.voiceRefText)?.stringValue != "required"
                    })
                }
            } else if params[P.voice] == nil {
                out.append(.flag(K.defaultVoice, param: P.voice, what: "a default voice (neither voice nor voice_ref)"))
            }
            if let emotion = params[P.emotion]?.objectValue {
                if let label = emotion["label"]?.stringValue, label != "neutral" {
                    out.append(.listed(K.emotions, label, absent: ["neutral"], param: P.emotion, what: "the emotion '\(label)'"))
                }
                if emotion["description"] != nil {
                    out.append(.flag(K.emotionDescription, param: P.emotion, what: "an emotion description"))
                }
            }
            if let style = params[P.style]?.stringValue, style != "normal" {
                out.append(.listed(K.styles, style, absent: ["normal"], param: P.style, what: "the style '\(style)'"))
            }
            if let speed = params[P.speed]?.numberValue, speed != 1 {
                out.append(.flag(K.speed, param: P.speed, what: "a speed of \(speed)"))
            }
            if params[P.targetDuration] != nil {
                out.append(.flag(K.targetDuration, param: P.targetDuration, what: "a target duration"))
                if let d = params[P.targetDuration]?.numberValue {
                    out.append(.limit(L.maxDuration, d, param: P.targetDuration, what: "a \(d) s take"))
                }
            }
            if let t = text(I.text) {
                out.append(.limit(L.maxTextChars, Double(t.count), param: I.text, what: "\(t.count) characters of text"))
            }
        case "audio.edit_speech":
            if let edit = params[P.edit]?.objectValue, let kind = edit["kind"]?.stringValue {
                out.append(.listed(K.edits, kind, absent: [], param: P.edit, what: "a \(kind) edit"))
                if kind == "emotion", let label = edit["emotion"]?.stringValue {
                    out.append(.listed(K.emotions, label, absent: [], param: P.edit, what: "the emotion '\(label)'"))
                }
                if kind == "style", let style = edit["style"]?.stringValue {
                    out.append(.listed(K.styles, style, absent: [], param: P.edit, what: "the style '\(style)'"))
                }
                if kind == "add_cue" || kind == "remove_cue" {
                    if let cue = edit["cue"]?.stringValue {
                        out.append(.listed(K.cues, cue, absent: [], param: P.edit, what: "the cue '\(cue)'"))
                    } else {
                        // RFC 0006 S-6: an offer that removes one kind of sound at a time says remove_all_cues: false.
                        out.append(OfferRequirement(param: P.edit, what: "removing every cue") {
                            !($0.supports(K.cues)?.arrayValue ?? []).isEmpty && ($0.supports(K.removeAllCues)?.boolValue ?? true)
                        })
                    }
                }
                // RFC 0006 S-4: where an add_cue may go.
                if kind == "add_cue", edit["at"] != nil {
                    out.append(.listed(K.cuePlacement, "edge", absent: AudioProfile.cuePlacements, param: P.edit,
                                       what: "a cue at the \(edit["at"]?.stringValue ?? "edge") (at)"))
                }
                if kind == "add_cue", edit["text"] != nil {
                    out.append(.listed(K.cuePlacement, "inline", absent: AudioProfile.cuePlacements, param: P.edit,
                                       what: "a cue placed inline (text)"))
                }
            }
            // RFC 0006 S-5: an edit fitted to a length.
            if let d = params[P.targetDuration]?.numberValue {
                out.append(.flag(K.targetDuration, param: P.targetDuration, what: "an edit fitted to a length (target_duration_s)"))
                out.append(.limit(L.maxDuration, d, param: P.targetDuration, what: "a \(d) s take"))
            }
            if let t = text(I.transcript) {
                out.append(.limit(L.maxTextChars, Double(t.count), param: I.transcript, what: "a \(t.count)-character transcript"))
            }
            if inputs[I.transcript] == nil {
                out.append(OfferRequirement(param: I.transcript, what: "an edit without a transcript") {
                    $0.supports(K.transcript)?.stringValue != "required"
                })
            }
        case "audio.separate":
            // §3.6: a description and its spans first (RFC 0008), so their refusals name them; then each stem asked
            // for, or (asked for none) the stems the offer makes; then the pick's kind.
            if params[P.describe] != nil {
                out.append(.flag(K.describedTarget, param: P.describe, what: "a described sound (describe)"))
            }
            if params[P.spans] != nil {
                out.append(.flag(K.spans, param: P.spans, what: "spans"))
            }
            if let stems = params[P.stems]?.arrayValue?.compactMap(\.stringValue) {
                for stem in stems {
                    out.append(.listed(K.stems, stem, absent: [], param: P.stems, what: "the stem '\(stem)'"))
                }
            } else if params[P.speaker] != nil {
                out.append(.listed(K.stems, "speaker", absent: [], param: P.stems, what: "the stem 'speaker'"))
            } else if params[P.describe] != nil {
                out.append(.listed(K.stems, "target", absent: [], param: P.stems, what: "the stem 'target'"))
            } else {
                out.append(OfferRequirement(param: P.stems, what: "a stem that needs neither a speaker pick nor a description (give 'describe' to an offer that separates a described sound)") { offer in
                    (offer.supports(K.stems)?.arrayValue?.compactMap(\.stringValue) ?? [])
                        .contains { $0 != "speaker" && !AudioProfile.describedStems.contains($0) }
                })
            }
            if let pick = params[P.speaker]?.objectValue, let kind = pick.keys.first(where: AudioProfile.speakerSelections.contains) {
                out.append(.listed(K.speakerSelection, kind, absent: [], param: P.speaker, what: "picking a speaker by \(kind)"))
            }
        case "audio.generate":
            if let d = params[P.duration]?.numberValue {
                out.append(.limit(L.maxDuration, d, param: P.duration, what: "a \(d) s sound"))
                out.append(.limit(L.minDuration, d, atMost: false, param: P.duration, what: "a \(d) s sound"))
            }
        case "audio.compose":
            if let l = params[P.language]?.stringValue { out.append(language(l)) }
            if inputs[I.lyrics] == nil {
                out.append(.flag(K.instrumental, param: I.lyrics, what: "an instrumental (no lyrics)"))
            }
            if inputs[I.score] != nil || params[P.planning] != nil {
                out.append(OfferRequirement(param: inputs[I.score] != nil ? I.score : P.planning, what: "a score") {
                    ($0.supports(K.score)?.stringValue ?? "unused") != "unused"
                })
            }
            if inputs[I.reference] != nil {
                out.append(.flag(K.reference, param: I.reference, what: "a reference recording"))
            }
            if let edit = params[P.edit]?.objectValue, let kind = edit["kind"]?.stringValue {
                out.append(.listed(K.edits, kind, absent: [], param: P.edit, what: "a \(kind) edit"))
                if kind == "repaint", let s = edit["start_s"]?.numberValue, let e = edit["end_s"]?.numberValue {
                    out.append(.limit(L.maxRepaintSeconds, e - s, param: P.edit, what: "a \(e - s) s repaint"))
                }
            }
            if let d = params[P.duration]?.numberValue {
                out.append(.limit(L.maxDuration, d, param: P.duration, what: "a \(d) s song"))
                out.append(.limit(L.minDuration, d, atMost: false, param: P.duration, what: "a \(d) s song"))
            }
            if let lyrics = text(I.lyrics) {
                out.append(.limit(L.maxLyricsChars, Double(lyrics.count), param: I.lyrics, what: "\(lyrics.count) characters of lyrics"))
            }
        default: break
        }
        return out
    }

    /// Warnings for the Warn keys the chosen offer lacks (§4.1).
    public static func warnings(_ request: JobRequest, descriptor: Descriptor, model: ModelOffer) -> [Warning] {
        let params = request.params ?? [:], inputs = request.inputs ?? [:]
        var out: [Warning] = []
        switch descriptor.operation {
        case "audio.speak":
            if params[P.emotion]?["intensity"] != nil, model.supports(K.emotionIntensity)?.boolValue != true {
                out.append(Warning(code: AudioProfile.WarningCode.emotionIntensityIgnored,
                                   message: "\(model.title) has no emotion intensity; the label applies at its own strength.", param: P.emotion))
            }
            if inputs[I.voiceRefText] != nil, (model.supports(K.voiceRefText)?.stringValue ?? "unused") == "unused" {
                out.append(Warning(code: AudioProfile.WarningCode.voiceRefTextIgnored,
                                   message: "\(model.title) clones from the clip alone; the transcript wasn't used.", param: I.voiceRefText))
            }
        case "audio.compose":
            if let anchors = params[P.anchors]?.objectValue {
                let kept = Set(model.supports(K.anchors)?.arrayValue?.compactMap(\.stringValue) ?? [])
                let ignored = anchors.keys.filter { !kept.contains($0) }.sorted()
                if !ignored.isEmpty {
                    out.append(Warning(code: AudioProfile.WarningCode.anchorsIgnored,
                                       message: "\(model.title) can't keep \(ignored.joined(separator: ", ")).", param: P.anchors))
                }
            }
            if params[P.timestamps]?.boolValue == true, model.supports(K.timestamps)?.boolValue != true {
                out.append(Warning(code: AudioProfile.WarningCode.timestampsUnavailable,
                                   message: "\(model.title) doesn't time its lyrics.", param: P.timestamps))
            }
            if case .text(let lyrics)? = inputs[I.lyrics] {
                let offered = Set(model.supports(K.sections)?.arrayValue?.compactMap(\.stringValue) ?? AudioProfile.sections)
                let unsupported = Array(Set(AudioProfile.sectionTags(lyrics)).subtracting(offered)).sorted()
                if !unsupported.isEmpty {
                    out.append(Warning(code: AudioProfile.WarningCode.sectionUnsupported,
                                       message: "\(model.title) has no \(unsupported.joined(separator: ", ")) section; mapped to the nearest it has, or dropped.",
                                       param: I.lyrics))
                }
            }
        default: break
        }
        return out
    }

    /// The stems a `separate` job makes (§3.6): the request's `stems`, in its order; or, asked for none, `[speaker]`
    /// with a speaker pick, those of `target` and `residual` the offer lists with a description (RFC 0008), and
    /// otherwise every stem the offer lists except `speaker`, `target` and `residual`.
    public static func stems(_ params: [String: JSONValue], model: ModelOffer) -> [String] {
        if let asked = params[P.stems]?.arrayValue?.compactMap(\.stringValue) { return asked }
        if params[P.speaker] != nil { return ["speaker"] }
        let listed = model.supports(K.stems)?.arrayValue?.compactMap(\.stringValue) ?? []
        if params[P.describe] != nil { return AudioProfile.describedStems.filter(listed.contains) }
        return listed.filter { $0 != "speaker" && !AudioProfile.describedStems.contains($0) }
    }

    /// `speak` text without the cues the model can't perform (§2.2): each removed cue warns `cue_unsupported` once.
    /// `pause` is always kept: every engine honours it.
    public static func removeUnsupportedCues(_ text: String, model: ModelOffer) -> (String, [Warning]) {
        let segments = AudioProfile.segments(text)
        guard segments.contains(where: { if case .cue = $0 { true } else { false } }) else { return (text, []) }
        let performed = Set(model.supports(K.cues)?.arrayValue?.compactMap(\.stringValue) ?? []).union(["pause"])
        var removed: [String] = []
        let kept = segments.filter { segment in
            guard case .cue(let name, _) = segment else { return true }
            if performed.contains(name) { return true }
            if !removed.contains(name) { removed.append(name) }
            return false
        }
        guard !removed.isEmpty else { return (text, []) }
        let warnings = removed.map { name in
            Warning(code: AudioProfile.WarningCode.cueUnsupported,
                    message: AudioProfile.cues.contains(name) ? "\(model.title) can't perform [\(name)]; it was removed."
                        : "[\(name)] isn't a registered cue; it was removed.", param: I.text)
        }
        return (AudioProfile.text(kept), warnings)
    }
}

extension RunContext {
    /// Image `matte` (§3.3, RFC 0011): the one subject to cut out, already checked; nil when the request gave none.
    public var subject: ImageSubject? { ImageSubject(params[ImageProfile.Param.subject]) }

    /// Audio `separate` (§3.6): the stems to make, in the order to return them, already checked against the offer.
    public var stems: [String] { AudioProfileRules.stems(params, model: model) }

    /// Audio `separate` by description (§3.6, RFC 0008): the sound to separate as the request wrote it, without the
    /// spaces around it. Case doesn't count: fold it for a model that needs lowercase, and report what the model was
    /// given in `effective.describe`.
    public var describe: String? { params[AudioProfile.Param.describe]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Audio `separate` (§3.6, RFC 0008): where the described sound is heard or isn't, in time order, already checked
    /// against each other. Check them against the mixture with `checkSpans` once you have read it.
    public var spans: [SeparationSpan] { SeparationSpan.list(params[AudioProfile.Param.spans]) ?? [] }

    /// Refuses spans that end more than a frame after the mixture does (§3.6): `out_of_limits`, never clipped. The
    /// kit can't read input media, so the engine calls this when it knows the mixture's length.
    public func checkSpans(mixtureSeconds: Double, sampleRate: Double) throws {
        if let span = SeparationSpan.firstPastEnd(spans, mixtureSeconds: mixtureSeconds, sampleRate: sampleRate) {
            throw MESError(.outOfLimits, String(format: "A span ends at %g s; the mixture is %.2f s long.", span.end, mixtureSeconds),
                           param: AudioProfile.Param.spans)
        }
    }
}

/// The Video profile's rules (spec/profiles/video.md): request structure (400s), gates and limits per offer (§4), and
/// the warnings the kit produces for Warn keys.
public enum VideoProfileRules {
    typealias P = VideoProfile.Param
    typealias I = VideoProfile.Input
    typealias K = VideoProfile.SupportsKey
    typealias L = VideoProfile.LimitField

    /// Structural rules beyond the params schema: 400 `invalid_request`.
    public static func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        let params = request.params ?? [:], inputs = request.inputs ?? [:]
        let spec = VideoProfile.operations.operations[descriptor.operation]
        for name in spec?.requiredParams ?? [] where params[name] == nil {
            throw MESError(.invalidRequest, "\(descriptor.operation) needs '\(name)'.", param: name)
        }
        for group in spec?.exclusiveParams ?? [] {
            let given = group.filter { params[$0] != nil }
            if given.count > 1 {
                throw MESError(.invalidRequest, "\(given.joined(separator: " and ")) are mutually exclusive.", param: given.last)
            }
        }
        if params[P.resolution] != nil, params[P.aspect] == nil {
            throw MESError(.invalidRequest, "resolution goes with aspect (the short side at that aspect).", param: P.resolution)
        }
        switch descriptor.operation {
        case "video.generate":
            // §3.1: one time per keyframe, each strictly inside the clip.
            let images = inputs[I.keyframes]?.values.count ?? 0
            let times = params[P.keyframeTimes]?.arrayValue?.compactMap(\.numberValue) ?? []
            if images != times.count {
                throw MESError(.invalidRequest, "keyframes and keyframe_times go together, one time per image: \(images) image\(images == 1 ? "" : "s"), "
                               + "\(times.count) time\(times.count == 1 ? "" : "s").", param: images > times.count ? P.keyframeTimes : I.keyframes)
            }
            if let duration = params[P.duration]?.numberValue, let outside = times.first(where: { $0 <= 0 || $0 >= duration }) {
                throw MESError(.invalidRequest, "A keyframe at \(outside) s isn't inside the \(duration) s clip; first_frame and last_frame "
                               + "are the ends.", param: P.keyframeTimes)
            }
            try validateSlots(request, descriptor: descriptor)
        case "video.extend":
            let after = params[P.after]?.numberValue, before = params[P.before]?.numberValue
            if after != nil || before != nil, (after ?? 0) + (before ?? 0) <= 0 {
                throw MESError(.invalidRequest, "An extend adds after_s or before_s seconds; both are 0.", param: P.after)
            }
        case "video.retake":
            if let start = params[P.start]?.numberValue, let end = params[P.end]?.numberValue, end <= start {
                throw MESError(.invalidRequest, "A retake's end_s comes after its start_s.", param: P.end)
            }
        default: break
        }
    }

    /// §1.12: an `ic` adapter's slots fill by kind, from the operation's adapter input for that kind.
    static func validateSlots(_ request: JobRequest, descriptor: Descriptor) throws {
        let offers = descriptor.models.flatMap { $0.adapters ?? [] }
        var needed: [Kind: Int] = [:]
        for a in request.adapters ?? [] {
            for slot in offers.first(where: { $0.id == a.id })?.slots ?? [] where slot.required != false { needed[slot.kind, default: 0] += 1 }
        }
        guard !needed.isEmpty else { return }
        let inputs = VideoProfile.operations.operations[descriptor.operation]?.adapterInputs ?? [:]
        for (kind, count) in needed.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard let input = inputs[kind.rawValue] else {
                throw MESError(.unsupportedParameter, "\(descriptor.operation) has no input for in-context adapters' \(kind.rawValue) slots.",
                               param: "adapters")
            }
            let given = request.inputs?[input]?.values.count ?? 0
            if given < count {
                throw MESError(.invalidRequest, "The adapters asked for need \(count) \(kind.rawValue) value\(count == 1 ? "" : "s") in '\(input)', "
                               + "one per slot in order; the request has \(given).", param: input)
            }
        }
    }

    /// The number of `image` slots the request's adapters fill from `references` (so references beyond them are the
    /// subject references `supports.references` gates).
    static func imageSlots(_ request: JobRequest, descriptor: Descriptor) -> Int {
        let offers = descriptor.models.flatMap { $0.adapters ?? [] }
        return (request.adapters ?? []).reduce(0) { sum, a in
            sum + (offers.first { $0.id == a.id }?.slots ?? []).filter { $0.kind == .image }.count
        }
    }

    /// The size a request asks for: `size`, or `aspect` at `resolution` (nil when it asks for neither, or for an aspect
    /// without a resolution, which the model's default decides).
    public static func requestedSize(_ params: [String: JSONValue]) -> (width: Int, height: Int)? {
        if let size = params[P.size]?.objectValue, let w = size["width"]?.intValue, let h = size["height"]?.intValue { return (w, h) }
        if let aspect = params[P.aspect]?.stringValue, let r = params[P.resolution]?.intValue { return VideoProfile.size(aspect: aspect, resolution: r) }
        return nil
    }

    static func listedNumber(_ key: String, _ value: Double, absent: [Double]?, param: String, what: String) -> OfferRequirement {
        OfferRequirement(param: param, what: what) { offer in
            guard let list = offer.supports(key)?.arrayValue?.compactMap(\.numberValue) ?? absent else { return true }
            return list.contains { abs($0 - value) < 0.001 }
        }
    }

    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        let params = request.params ?? [:], inputs = request.inputs ?? [:]
        var out: [OfferRequirement] = []
        func size(_ s: (width: Int, height: Int)) {
            out.append(.limit("max_width", Double(s.width), param: P.size, what: "a width of \(s.width)"))
            out.append(.limit("max_height", Double(s.height), param: P.size, what: "a height of \(s.height)"))
            out.append(.limit(L.minWidth, Double(s.width), atMost: false, param: P.size, what: "a width of \(s.width)"))
            out.append(.limit(L.minHeight, Double(s.height), atMost: false, param: P.size, what: "a height of \(s.height)"))
            let mp = Double(s.width * s.height) / 1_000_000
            out.append(.limit("max_megapixels", mp, param: P.size, what: "\(s.width)×\(s.height)"))
        }
        switch descriptor.operation {
        case "video.generate":
            for (input, key, what) in [(I.firstFrame, K.firstFrame, "a first frame"), (I.lastFrame, K.lastFrame, "a last frame"),
                                       (I.keyframes, K.keyframes, "keyframes"), (I.soundtrack, K.soundtrack, "a soundtrack")]
                where inputs[input] != nil {
                out.append(.flag(key, param: input, what: what))
            }
            if let n = inputs[I.keyframes]?.values.count {
                out.append(.limit(L.maxKeyframes, Double(n), param: I.keyframes, what: "\(n) keyframes"))
            }
            if let n = inputs[I.references]?.values.count, n > imageSlots(request, descriptor: descriptor) {
                out.append(.flag(K.references, param: I.references, what: "subject references"))
            }
            if params[P.audio]?.boolValue == true, inputs[I.soundtrack] == nil {
                out.append(.flag(K.audio, param: P.audio, what: "sound (audio: true)"))
            }
            if let fps = params[P.fps]?.numberValue {
                out.append(listedNumber(K.frameRates, fps, absent: nil, param: P.fps, what: "\(fps) fps"))
                out.append(.limit(L.maxFPS, fps, param: P.fps, what: "\(fps) fps"))
            }
            if let d = params[P.duration]?.numberValue {
                out.append(.limit("max_duration_s", d, param: P.duration, what: "a \(d) s clip"))
                out.append(.limit(L.minDuration, d, atMost: false, param: P.duration, what: "a \(d) s clip"))
                if let fps = params[P.fps]?.numberValue {
                    let frames = (d * fps).rounded()
                    out.append(.limit(L.maxFrames, frames, param: P.duration, what: "\(Int(frames)) frames"))
                }
            }
            if let s = requestedSize(params) { size(s) }
        case "video.extend":
            let after = params[P.after]?.numberValue ?? 0, before = params[P.before]?.numberValue ?? 0
            if before > 0 { out.append(.flag(K.extendBefore, param: P.before, what: "extending before the source")) }
            if after + before > 0 {
                out.append(.limit(L.maxExtendSeconds, after + before, param: before > 0 && after == 0 ? P.before : P.after,
                                  what: "adding \(after + before) s"))
            }
        case "video.retake":
            if let mode = params[P.retake]?.stringValue {
                out.append(.listed(K.retake, mode, absent: ["picture"], param: P.retake, what: "retaking \(mode)"))
            }
            if let s = params[P.start]?.numberValue, let e = params[P.end]?.numberValue, e > s {
                out.append(.limit(L.maxRetakeSeconds, e - s, param: P.end, what: "a \(e - s) s span"))
            }
        case "video.upscale":
            if let scale = params[P.scale]?.numberValue {
                out.append(listedNumber(K.scales, scale, absent: [2, 4], param: P.scale, what: "×\(Int(scale))"))
            }
            if let content = params[P.content]?.stringValue {
                out.append(.listed(K.content, content, absent: VideoProfile.contents, param: P.content, what: "\(content.replacingOccurrences(of: "_", with: " ")) content"))
            }
        case "video.interpolate":
            if let factor = params[P.factor]?.numberValue {
                out.append(.limit(L.maxFactor, factor, param: P.factor, what: "a factor of \(Int(factor))"))
            }
            if let fps = params[P.fps]?.numberValue {
                out.append(.limit(L.maxFPS, fps, param: P.fps, what: "\(fps) fps"))
            }
        default: break
        }
        return out
    }

    /// Warnings for the Warn keys the chosen offer lacks (§4.1).
    public static func warnings(_ request: JobRequest, descriptor: Descriptor, model: ModelOffer) -> [Warning] {
        var out: [Warning] = []
        if let np = request.params?[P.negativePrompt]?.stringValue, !np.isEmpty,
           model.supports(K.negativePrompt)?.boolValue == false {
            out.append(Warning(code: VideoProfile.WarningCode.negativePromptIgnored,
                               message: "\(model.title) can't use a negative prompt.", param: P.negativePrompt))
        }
        return out
    }
}

/// The Mesh profile's rules (spec/profiles/mesh.md): request structure (400s), gates and limits per offer (§4), and what the
/// kit does to every result: facts read from the GLB (§1.6) and, for a placed result, the flatness check (§1.8).
public enum MeshProfileRules {
    typealias P = MeshProfile.Param
    typealias K = MeshProfile.SupportsKey
    typealias L = MeshProfile.LimitField

    /// Structural rules beyond the params schema: 400 `invalid_request`.
    public static func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        let params = request.params ?? [:]
        if let texture = params[P.texture]?.stringValue, texture != "atlas", params[P.textureSize] != nil {
            throw MESError(.invalidRequest, "texture_size is an atlas's size; \(texture == MeshProfile.noTexture ? "an untextured" : "a vertex-coloured") mesh has none.",
                           param: P.textureSize)
        }
        // §3.3 (RFC 0009): a box is four numbers, with some area, inside the image.
        if descriptor.operation == generatePart, let box = params[P.subjectBox], let problem = SubjectBox.problem(box) {
            throw MESError(.invalidRequest, problem, param: P.subjectBox)
        }
    }

    static let generatePart = "mesh.generate_part"

    /// What `supports.subject_box` says an offer does with a box (§3.3); nil when it always locates the part itself.
    public static func subjectBoxSupport(_ offer: ModelOffer) -> MeshProfile.SubjectBoxSupport? {
        offer.supports(K.subjectBox)?.stringValue.flatMap(MeshProfile.SubjectBoxSupport.init(rawValue:))
    }

    /// What a `mesh.generate_part` request leaves to its offer, said (§3.3): the offer's first part, spring bones where it
    /// makes them, its first texture. For engines' `effective`.
    public static func partDefaults(_ request: JobRequest, model: ModelOffer) -> (part: String, physics: Bool, texture: String) {
        let params = request.params ?? [:]
        let parts = model.supports(K.parts)?.arrayValue?.compactMap(\.stringValue) ?? []
        let textures = model.supports(K.textures)?.arrayValue?.compactMap(\.stringValue) ?? ["atlas"]
        return (params[P.part]?.stringValue ?? parts.first ?? MeshProfile.Part.hair,
                params[P.physics]?.boolValue ?? (model.supports(K.physics)?.boolValue == true),
                params[P.texture]?.stringValue ?? textures.first ?? "atlas")
    }

    static func listedNumber(_ key: String, _ value: Double, param: String, what: String) -> OfferRequirement {
        OfferRequirement(param: param, what: what) { offer in
            (offer.supports(key)?.arrayValue?.compactMap(\.numberValue) ?? []).contains { abs($0 - value) < 0.001 }
        }
    }

    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        let params = request.params ?? [:]
        var out: [OfferRequirement] = []
        switch descriptor.operation {
        case "mesh.generate":
            if params[P.background]?.stringValue == "remove" {
                out.append(.flag(K.backgroundRemoval, param: P.background, what: "background removal"))
            }
            if let r = params[P.resolution]?.numberValue {
                out.append(listedNumber(K.resolutions, r, param: P.resolution, what: "a resolution of \(Int(r))"))
            }
            if let t = params[P.texture]?.stringValue {
                out.append(.listed(K.textures, t, absent: ["atlas"], param: P.texture, what: textureName(t)))
            }
            if let size = params[P.textureSize]?.numberValue {
                out.append(listedNumber(K.textureSizes, size, param: P.textureSize, what: "a \(Int(size)) px texture"))
                out.append(.limit(L.maxTextureSize, size, param: P.textureSize, what: "a \(Int(size)) px texture"))
            }
            if let faces = params[P.maxFaces]?.numberValue {
                out.append(.limit(L.maxFaces, faces, param: P.maxFaces, what: "\(Int(faces)) faces"))
                out.append(.limit(L.minFaces, faces, atMost: false, param: P.maxFaces, what: "at most \(Int(faces)) faces"))
            }
        case "mesh.rig":
            if let skeleton = params[P.skeleton]?.stringValue {
                out.append(.listed(K.skeletons, skeleton, absent: [], param: P.skeleton, what: "the \(skeleton) skeleton"))
            } else {
                out.append(.flag(K.autoSkeleton, absent: true, param: P.skeleton, what: "a skeleton of the model's own (no skeleton named)"))
            }
        case generatePart:
            // §3.3, §4.1 (RFC 0009).
            if let part = params[P.part]?.stringValue {
                out.append(.listed(K.parts, part, absent: [], param: P.part, what: "the part '\(part)'"))
            }
            if params[P.subjectBox] != nil {
                out.append(OfferRequirement(param: P.subjectBox, what: "a subject_box (it locates the part itself)") {
                    subjectBoxSupport($0) != nil
                })
            } else {
                // A request without a box is never routed to an offer that requires one.
                out.append(OfferRequirement(param: P.subjectBox, what: "a request without a subject_box: say where in the picture the part is") {
                    subjectBoxSupport($0) != .required
                })
            }
            if params[P.physics]?.boolValue == true {
                out.append(.flag(K.physics, param: P.physics, what: "spring-bone physics"))
            }
            if let t = params[P.texture]?.stringValue {
                out.append(.listed(K.textures, t, absent: ["atlas"], param: P.texture, what: textureName(t)))
            }
        default: break
        }
        return out
    }

    static func textureName(_ texture: String) -> String {
        switch texture {
        case "atlas": "a texture atlas"
        case MeshProfile.noTexture: "an untextured mesh (texture: none)"
        default: "vertex colours"
        }
    }

    /// What the kit does to a Mesh job's outputs before serving them: reads each mesh's facts from its GLB where the
    /// engine left them out (§1.6), and checks a `generate` result for flatness (§1.8): a `flat_result` warning, or with
    /// `on_flat: fail` a 422 `input_invalid`, reason `degenerate_result`. Only an operation the table says is placed
    /// (`places`) is checked: a rig keeps its input, and a part (§3.3) is thin by design and stays as its model made it.
    public static func finish(_ outputs: [ProducedOutput], request: JobRequest, model: ModelOffer) throws -> ([ProducedOutput], [Warning]) {
        var out = outputs, warnings: [Warning] = []
        for i in out.indices where out[i].kind == .mesh {
            guard let file = out[i].file else { continue }
            if out[i].vertices == nil || out[i].faces == nil || out[i].bounds == nil {
                let facts: GLB.Facts
                do { facts = try GLB(data: Data(contentsOf: file)).facts() } catch {
                    throw MESError(.engineError, "The engine's mesh output '\(out[i].name)' isn't a readable GLB: \(error).")
                }
                out[i].vertices = facts.vertices
                out[i].faces = facts.faces
                out[i].bounds = facts.bounds
                out[i].textureSize = facts.textureSize
                out[i].joints = facts.joints
            }
            guard MeshProfile.operations.operations[request.operation]?.places == true,
                  let bounds = out[i].bounds, bounds.thinness < MeshProfile.flatRatio else { continue }
            let ratio = String(format: bounds.thinness < 0.001 ? "%.4f" : "%.3f", bounds.thinness)
            if request.params?[P.onFlat]?.stringValue == "fail" {
                throw MESError(.inputInvalid, "The result is flat: its thinnest extent is \(ratio) of its longest (under \(MeshProfile.flatRatio)). "
                               + "Try another seed, or a picture that shows the object's depth.",
                               reason: MeshProfile.Reason.degenerateResult, param: MeshProfile.Input.image)
            }
            warnings.append(Warning(code: MeshProfile.WarningCode.flatResult,
                                    message: "\(model.title) made a flat result: its thinnest extent is \(ratio) of its longest (under "
                                        + "\(MeshProfile.flatRatio)). Fine for a flat object; otherwise try another seed or picture.",
                                    param: MeshProfile.Input.image))
        }
        return (out, warnings)
    }
}

/// The Motion profile's rules (spec/profiles/motion.md, RFC 0016): request structure (400s), gates and limits per offer (§4),
/// the span an engine reads, and what the kit does to every result: facts read from the clip (§1.7).
public enum MotionProfileRules {
    typealias P = MotionProfile.Param
    typealias K = MotionProfile.SupportsKey

    /// §3.1: a span runs forwards from the video's start or later, and a subject is a point of the picture, at a moment
    /// inside the span the request gives. Checked ahead of the params schema, so each is 400 `invalid_request`.
    static func validateStructure(_ request: JobRequest) throws {
        let params = request.params ?? [:]
        let start = params[P.start]?.numberValue, end = params[P.end]?.numberValue
        if let start, start < 0 { throw MESError(.invalidRequest, "start_s is before the video starts.", param: P.start) }
        if let end, end <= start ?? 0 { throw MESError(.invalidRequest, "end_s (\(end)) must be above start_s (\(start ?? 0)).", param: P.end) }
        guard let subject = params[P.subject] else { return }
        if let problem = MotionSubject.problem(subject) { throw MESError(.invalidRequest, problem, param: P.subject) }
        if let at = MotionSubject(subject)?.timeSeconds, at < start ?? 0 || at > end ?? .infinity {
            throw MESError(.invalidRequest, "subject's time_s (\(at)) is outside the span the request asks for.", param: P.subject)
        }
    }

    /// Structural rules beyond the params schema (the kit runs them ahead of it too).
    public static func validate(_ request: JobRequest, descriptor: Descriptor) throws { try validateStructure(request) }

    public static func requirements(_ request: JobRequest, descriptor: Descriptor) -> [OfferRequirement] {
        let params = request.params ?? [:]
        var out: [OfferRequirement] = []
        if params[P.subject] != nil { out.append(.flag(K.subject, param: P.subject, what: "a subject to follow (it picks the person itself)")) }
        if let camera = params[P.camera]?.stringValue {
            out.append(.listed(K.camera, camera, absent: [MotionProfile.Camera.still], param: P.camera, what: "a \(camera) camera"))
        }
        if params[P.fov] != nil { out.append(.flag(K.fov, param: P.fov, what: "a field of view")) }
        // A span given at both ends has a length before the video is read; the others wait for `span`.
        if let end = params[P.end]?.numberValue {
            let seconds = end - (params[P.start]?.numberValue ?? 0)
            out.append(.limit(MotionProfile.maxDuration, seconds, param: P.end, what: "a span of \(said(seconds)) s"))
        }
        return out
    }

    static func said(_ seconds: Double) -> String { String(format: seconds == seconds.rounded() ? "%.0f" : "%.2f", seconds) }

    /// The span to read from a video `videoSeconds` long (§3.1), for engines: the request's, or the whole video. Throws 422
    /// `out_of_limits` for one that reaches past the video's end (by more than a frame, `tolerance`) or is longer than the
    /// offer's `max_duration_s`, and for a subject's moment past the end. It is never shortened to fit.
    public static func span(_ params: [String: JSONValue], videoSeconds: Double, model: ModelOffer, descriptor: Descriptor,
                            tolerance: Double = 0.05) throws -> MotionSpan {
        let start = params[P.start]?.numberValue ?? 0, end = params[P.end]?.numberValue ?? videoSeconds
        let length = "the video is \(said(videoSeconds)) s long"
        guard start < videoSeconds else { throw MESError(.outOfLimits, "start_s is \(said(start)); \(length).", param: P.start) }
        guard end <= videoSeconds + tolerance else { throw MESError(.outOfLimits, "end_s is \(said(end)); \(length).", param: P.end) }
        if let at = MotionSubject(params[P.subject])?.timeSeconds, at > videoSeconds + tolerance {
            throw MESError(.outOfLimits, "subject's time_s is \(said(at)); \(length).", param: P.subject)
        }
        let span = MotionSpan(start: start, end: min(end, videoSeconds))
        if let most = model.limits?.value(MotionProfile.maxDuration) ?? descriptor.limits?.value(MotionProfile.maxDuration), span.seconds > most + 0.001 {
            throw MESError(.outOfLimits, "\(model.title) reads at most \(said(most)) s in one go, and this is \(said(span.seconds)) s. Send a shorter span with start_s and end_s.",
                           param: params[P.end] != nil ? P.end : MotionProfile.Input.video)
        }
        return span
    }

    /// The refusal for a span without anybody in it, or without anybody where `subject` points (§3.1).
    public static func personNotFound(atSubject: Bool = false) -> MESError {
        MESError(.inputInvalid, atSubject ? "There is nobody at that point of the video. Point at the person to follow, at a moment they are in view."
                     : "There is no person in the video. Send one with the whole body in view.",
                 reason: MotionProfile.Reason.personNotFound, param: atSubject ? P.subject : MotionProfile.Input.video)
    }

    /// What the kit does to a Motion job's outputs before serving them: reads each motion's facts from its file (§1.7), and
    /// warns `person_lost` when the engine reported gaps in `effective.lost` and didn't warn (§3.1).
    public static func finish(_ outputs: [ProducedOutput], effective: [String: JSONValue]) throws -> ([ProducedOutput], [Warning]) {
        var out = outputs
        for i in out.indices where out[i].kind == .motion {
            guard let file = out[i].file else { continue }
            let facts: MotionFile.Facts
            do { facts = try MotionFile(data: Data(contentsOf: file)).facts() } catch {
                throw MESError(.engineError, "The engine's motion output '\(out[i].name)' isn't a readable VRM Animation: \(error).")
            }
            out[i].durationSeconds = facts.durationSeconds; out[i].fps = facts.fps; out[i].frames = facts.frames; out[i].bones = facts.bones
        }
        guard let lost = MotionSpan.list(effective[MotionProfile.Effective.lost]), !lost.isEmpty else { return (out, []) }
        let gaps = lost.prefix(3).map { "\(said($0.start)) to \(said($0.end)) s" }.joined(separator: ", ") + (lost.count > 3 ? " and \(lost.count - 3) more" : "")
        return (out, [Warning(code: MotionProfile.WarningCode.personLost, message: "The person was out of sight from \(gaps); the motion there is a guess.",
                              param: MotionProfile.Input.video)])
    }
}
