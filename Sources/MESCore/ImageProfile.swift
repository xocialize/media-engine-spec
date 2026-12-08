import Foundation

/// The Image profile 0.1 (spec/profiles/image.md): the operations table and the vocabulary names.
public enum ImageProfile {
    public static let id = "image"
    public static let version = "0.1"

    /// The vocabulary names (§2). Descriptor params for these concepts MUST use these names.
    public enum Param {
        public static let prompt = "prompt", negativePrompt = "negative_prompt", seed = "seed", quality = "quality"
        public static let size = "size", aspect = "aspect", megapixels = "megapixels", strength = "strength"
        public static let count = "count", scale = "scale", content = "content", output = "output", canvas = "canvas"
        public static let kind = "kind", outputs = "outputs", language = "language", preset = "preset"
        public static let promptEnhance = "prompt_enhance", targetOperation = "target_operation", targetModel = "target_model"
        public static let layerCount = "layer_count"
        /// `matte`: the one subject to cut out, a box or points (§3.3, RFC 0011).
        public static let subject = "subject"
    }

    /// The operations' input and output names the kit and the suite use (§3).
    public enum Input {
        public static let image = "image", prompt = "prompt", points = "points"
        /// `describe`: a free question about the picture, answered as text (§3.5, RFC 0014).
        public static let question = "question"
    }
    public enum Output {
        public static let mask = "mask", extract = "extract"
        /// `locate`: what was found, best first (§3.4, RFC 0010).
        public static let boxes = "boxes"
        /// `describe`: the caption, alt text and tags, or (with a question) the answer (§3.5).
        public static let description = "description"
    }

    /// `image.locate` (§3.4, RFC 0010) and `image.matte` (§3.3), by id.
    public static let locate = "image.locate", matte = "image.matte"
    /// `image.describe` (§3.5).
    public static let describe = "image.describe"

    /// The forms of `subject` (§3.3): what `supports.subject` lists.
    public static let subjectForms = ["box", "points"]

    /// `prompt_enhance` (§1.9, §2): whether the engine may rewrite a prompt or instruction before the model sees it.
    public enum PromptEnhanceMode: String, Codable, Sendable, CaseIterable { case auto, on, off }

    /// Warning codes the profile adds (§4).
    public enum WarningCode {
        public static let sizeSnapped = "size_snapped", maskResampled = "mask_resampled"
        public static let colorConverted = "color_converted", alphaReapplied = "alpha_reapplied"
        public static let negativePromptIgnored = "negative_prompt_ignored", countReduced = "count_reduced"
        public static let promptRewritten = "prompt_rewritten", promptEnhanceIgnored = "prompt_enhance_ignored"
        public static let promptEnhanceFailed = "prompt_enhance_failed"
        /// `locate` found nothing for the prompt, or `matte`'s subject selected nothing (§3.3, §3.4): the result is
        /// empty, and the job succeeded.
        public static let nothingFound = "nothing_found"
        /// The job has a prompt its model, or the mode it ran in, doesn't use (§4). On `fill` and `extend` the offer's
        /// `supports.prompt` says so before the job is sent.
        public static let promptIgnored = "prompt_ignored"
    }

    /// Helper roles the profile registers (§4, Base §10.1).
    public enum HelperRole {
        /// A model that rewrote the prompt or instruction (§1.9).
        public static let promptEnhance = "prompt_enhance"
        /// A model that picked out `matte`'s subject (§3.3): a segmenter beside the matting model.
        public static let subject = "subject"
        /// A model that repainted a band where `extend`'s new content meets the original (§4).
        public static let seam = "seam"
    }

    /// One operation's normative requirements, from operations.json (shared by every profile's table).
    public typealias OperationSpec = ProfileOperationSpec
    public typealias Table = ProfileTable

    /// The bundled copy of schemas/v0/profiles/image/operations.json (a test keeps the two identical).
    public static let operations: Table = .bundled("image-operations")

    /// The bundled copy of schemas/v0/profiles/image/vocabulary.schema.json.
    public static let vocabulary: JSONValue = ProfileTable.bundledVocabulary("image-vocabulary")

    /// `supports` keys the profile defines (§2.1, Base §6.4).
    public enum SupportsKey {
        /// Boolean, absent `true`, Warn: `negative_prompt_ignored`.
        public static let negativePrompt = "negative_prompt"
        /// `fill`, `extend`: boolean, absent not stated, Warn: `prompt_ignored`. `true`: the model paints what the
        /// prompt says; `false`: it fills from the picture.
        public static let prompt = "prompt"
        /// `decompose`: boolean, absent `true`, Gate: an `outputs` that contains `composite`.
        public static let composite = "composite"
        /// `matte`: the forms of `subject` the offer takes (`box`, `points`); absent none, Gate: `subject` (§3.3).
        public static let subject = "subject"
        /// `locate`: boolean, absent `true`, Fact: every box carries a `score` (§3.4).
        public static let scores = "scores"
        /// `describe`: boolean, absent `false`, Gate: a `question` input (§3.5, RFC 0014).
        public static let question = "question"
    }

    /// Offer limit fields the profile defines (§2.1).
    public enum LimitField {
        /// `decompose`: the most layers the model returns.
        public static let maxLayerCount = "max_layer_count"
    }

    /// `describe`'s answer to a question (§3.5, RFC 0014): `{answer, json?, language?}`. `answer` is the model's reply as
    /// it came; `json` is that reply parsed (`describeJSON`), present only when it is a JSON object or array.
    public static func describeAnswer(_ reply: String, language: String? = nil) -> JSONValue {
        var value: [String: JSONValue] = ["answer": .string(reply)]
        if let json = describeJSON(reply) { value["json"] = json }
        if let language { value["language"] = .string(language) }
        return .object(value)
    }

    /// The JSON a reply holds (§3.5): the reply with surrounding whitespace trimmed and, when it then starts with three
    /// backticks and ends with three, the fence lines taken off (an info string such as `json` included), parsed whole.
    /// Only an object or an array counts. A preamble, a trailing remark, a scalar, or a reply cut off mid-object gives nil.
    public static func describeJSON(_ reply: String) -> JSONValue? {
        var text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count >= 6 {
            text.removeLast(3)
            guard let firstLine = text.firstIndex(of: "\n") else { return nil }
            text = String(text[text.index(after: firstLine)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let first = text.first, first == "{" || first == "[",
              let value = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) else { return nil }
        switch value {
        case .object, .array: return value
        default: return nil
        }
    }

    /// The vocabulary definition for a parameter name (honouring the table's `vocabulary_defs`), with every
    /// `$ref` inlined so it can sit inside a descriptor's self-contained `params` schema.
    public static func vocabularySchema(_ name: String, operation: String) -> JSONValue? {
        operations.vocabularySchema(name, operation: operation, vocabulary: vocabulary)
    }
}
