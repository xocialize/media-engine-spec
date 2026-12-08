import Foundation
import MESCore
import MESEngineCore

/// A mock Image-profile engine (MES R0b). It offers all 16 operations with synthetic results that obey the profile's
/// rules: fill and erase keep black-mask pixels byte-identical, upscale is exactly ×scale, mattes are 8-bit grey,
/// and the same seed gives the same result. Clients and the conformance suite test against it; it runs no model.
///
/// - **Decompose** (Image §3.2): a background layer (the input) and one layer per vertical band in front of it, so the
///   stack recomposes to the input exactly; up to `maxLayers`, with the composite on request. A plan's "Layer N" lines
///   state a count, held to the same rules as `layer_count`.
///
/// - **Matte with a subject** (Image §3.3): the default offer takes a `subject` box or points and keeps the matte inside
///   it (a box) or to the shapes the include points sit on (points); `mock-matte-plain` takes none, so the gate has an
///   offer to refuse.
/// - **Locate** (Image §3.4): a box around each shape that stands out from the border's colour, largest first, scored by
///   its share of what stands out; `mock-pointer` returns one box without a score.
///
/// - **Prompt enhancement** (Image §1.9): every prompted operation declares `prompt_enhance`. The mock's models are
///   ones whose makers don't ask for it, so `auto` leaves prompts alone; `on` rewrites the prompt with the mock
///   enhancer (`mock-enhancer`, also `image.enhance_prompt`'s model), and reports it.
/// - **Adapters** (Base §6.3): generate's `mock` offer takes `mock-style` (plain), `mock-research-style` (plain,
///   research-licensed) and `mock-pose` (ic, one slot filled from `references`), up to two per request.
public struct MockImageEngine: MediaEngine {
    /// Delay per progress step, to exercise waiting, progress and cancellation.
    public var stepDelay: Duration
    public var steps: Int

    public init(stepDelay: Duration = .zero, steps: Int = 4) {
        self.stepDelay = stepDelay
        self.steps = steps
    }

    static let mockLicense = License.apache2
    static let researchLicense = License(spdx: "LicenseRef-Mock-Research", commercialUse: .no,
                                         notice: "A stand-in for research-only weights.", acceptedRequired: true)

    /// The model `image.enhance_prompt` offers, and the helper that rewrites prompts under `prompt_enhance: on`.
    public static let enhancer = ModelOffer(id: "mock-enhancer", title: "Mock prompt enhancer", license: mockLicense,
                                            memoryClass: .small, speedClass: .fast, qualityTiers: [.draft, .standard, .best],
                                            isDefault: true, notes: "Rewrites a prompt the way the mock's models like it.")

    /// The adapters generate's `mock` offer takes (Base §6.3).
    public static let adapters: [AdapterOffer] = [
        AdapterOffer(id: "mock-style", title: "Mock style", strength: .init(min: 0, max: 2, defaultValue: 1), license: mockLicense,
                     notes: "Warms the colours; strength scales it."),
        AdapterOffer(id: "mock-research-style", title: "Mock research style", strength: .init(min: 0, max: 1, defaultValue: 0.8),
                     license: researchLicense),
        AdapterOffer(id: "mock-pose", title: "Mock pose", kind: .ic,
                     slots: [.init(role: "pose", kind: .image, notes: "A picture of the pose to follow.")],
                     strength: .init(min: 0, max: 1.5, defaultValue: 1), license: mockLicense,
                     notes: "Put the pose first in references."),
    ]

    /// The revision the mock reports for every adapter it applies (provenance `revision`).
    public static let adapterRevision = "mock-r1"

    /// The most layers `image.decompose` returns (its descriptor's `layer_count` maximum), and how many without a count.
    public static let maxLayers = 8, defaultLayers = 3

    /// The most boxes `image.locate` returns (its descriptor's `count` maximum).
    public static let maxBoxes = 8

    /// The helper the mock names for a matte's subject (Image §3.3): a stand-in for a segmenter beside a matting model.
    public static let segmenter = ModelOffer(id: "mock-segmenter", title: "Mock segmenter", license: mockLicense,
                                             memoryClass: .small, speedClass: .fast, qualityTiers: [.draft, .standard, .best])

    /// `fill`'s and `extend`'s second offer (Image §2.1): it fills from the picture, so `supports.prompt` is `false` and a
    /// prompt warns `prompt_ignored`. It is also the model `mock` falls back to, and the one that bridges `extend`'s seam.
    public static let inpainter = ModelOffer(id: "mock-inpaint", title: "Mock inpainter", license: mockLicense,
                                             memoryClass: .small, speedClass: .fast,
                                             qualityTiers: [.draft, .standard, .best],
                                             notes: "Fills from the surrounding picture; takes no prompt.",
                                             supports: [ImageProfile.SupportsKey.prompt: false, "seed": false],
                                             portLicense: "MIT")

    /// A prompt `mock` can't paint on `fill` and `extend`: the job falls back to `mock-inpaint` (Base §10.1), so
    /// `provenance.model` names that, `substituted_for` names `mock`, and the job warns `model_fallback`.
    public static let unpaintablePrompt = "unpaintable"

    /// The quant the mock reports for every model it runs (provenance `quant`), and its code's licence.
    public static let quant = "fp32", portLicense = "Apache-2.0"

    /// The operations whose prompts the mock can enhance: those whose vocabulary has `prompt_enhance`.
    static let enhanceable: [String] = ImageProfile.operations.operations
        .filter { $0.value.vocabulary.contains(ImageProfile.Param.promptEnhance) }.keys.sorted()

    // MARK: - Descriptors

    public func descriptors() async -> [Descriptor] {
        ImageProfile.operations.operations.keys.sorted().map(Self.descriptor)
    }

    static func descriptor(_ operation: String) -> Descriptor {
        let spec = ImageProfile.operations.operations[operation]!
        let imageTypes = ["image/png", "image/jpeg", "image/heic", "image/webp", "image/tiff"]
        let inputs = spec.inputs.sorted { $0.key < $1.key }.map { name, io in
            InputSpec(name: name, kind: io.kind, required: io.required ?? false,
                      max: io.kind == .text || io.kind == .data ? nil : (name == "references" || name == "images" ? 4 : 1),
                      mediaTypes: io.kind == .image ? imageTypes : io.kind == .mask ? ["image/png"] : nil)
        }
        var properties: [String: JSONValue] = [:]
        for (order, name) in spec.vocabulary.enumerated() {
            guard case .object(var schema)? = ImageProfile.vocabularySchema(name, operation: operation) else { continue }
            schema["x-mes-ui"] = .object(ui(name, order: order))
            properties[name] = .object(schema)
        }
        if operation == "image.relight" {
            properties[ImageProfile.Param.preset] = ["enum": ["soft", "golden_hour", "studio"],
                                                     "x-mes-ui": ["label": "Preset", "widget": "picker"]]
        }
        if operation == "image.decompose" {
            // §3.2: at most `maxLayers`, and only output formats that carry alpha.
            if case .object(var count)? = properties[ImageProfile.Param.layerCount] {
                count["maximum"] = .number(Double(maxLayers))
                properties[ImageProfile.Param.layerCount] = .object(count)
            }
            if case .object(var output)? = properties[ImageProfile.Param.output], case .object(var fields)? = output["properties"],
               case .object(var mediaType)? = fields["media_type"] {
                mediaType["enum"] = .array(imageTypes.filter { $0 != "image/jpeg" }.map { .string($0) })
                fields["media_type"] = .object(mediaType)
                output["properties"] = .object(fields)
                properties[ImageProfile.Param.output] = .object(output)
            }
        }
        if operation == ImageProfile.locate, case .object(var count)? = properties[ImageProfile.Param.count] {
            count["maximum"] = .number(Double(maxBoxes))
            properties[ImageProfile.Param.count] = .object(count)
        }
        if case .object(var target)? = properties[ImageProfile.Param.targetOperation] {
            target["enum"] = .array(enhanceable.map { .string($0) })
            target["pattern"] = nil
            properties[ImageProfile.Param.targetOperation] = .object(target)
        }
        let outputs = spec.outputs.sorted { $0.key < $1.key }.map { name, io in
            OutputSpec(name: name, kind: io.kind, mediaTypes: io.kind == .data ? ["application/json"] : ["image/png"],
                       min: ["images", "masks", "layers"].contains(name) ? 1 : (operation == "image.matte" || name == "composite" ? 0 : 1),
                       max: name == "layers" ? maxLayers : name == "images" || name == "masks" ? 8 : 1)
        }
        var models = [ModelOffer(id: "mock", title: "Mock \(operation)", license: mockLicense, memoryClass: .small,
                                 speedClass: .fast, qualityTiers: [.draft, .standard, .best], isDefault: true,
                                 adapters: operation == "image.generate" ? adapters : nil,
                                 maxAdapters: operation == "image.generate" ? 2 : nil)]
        models[0].portLicense = portLicense
        if operation == "image.enhance_prompt" { models = [enhancer] }
        if operation == "image.fill" || operation == "image.extend" {
            // §2.1: every offer says whether it uses the prompt.
            models[0].supports = [ImageProfile.SupportsKey.prompt: true]
            models.append(inpainter)
        }
        if operation == ImageProfile.matte {
            // §3.3: the default takes a subject either way; the plain offer takes none.
            models[0].supports = [ImageProfile.SupportsKey.subject: .array(ImageProfile.subjectForms.map { .string($0) })]
            models.append(ModelOffer(id: "mock-matte-plain", title: "Mock matte, no subject", license: mockLicense, memoryClass: .small,
                                     speedClass: .fast, qualityTiers: [.draft, .standard, .best],
                                     notes: "Cuts out everything that stands out; takes no subject."))
        }
        if operation == ImageProfile.locate {
            // §3.4: the default returns up to maxBoxes scored boxes; the pointer returns one, unscored and unseeded.
            models[0].limits = .init(maxCount: maxBoxes)
            models.append(ModelOffer(id: "mock-pointer", title: "Mock pointer", license: mockLicense, memoryClass: .small,
                                     speedClass: .fast, qualityTiers: [.draft, .standard, .best],
                                     notes: "Returns the one largest shape, without a score.",
                                     supports: [ImageProfile.SupportsKey.scores: false, "seed": false],
                                     limits: .init(maxCount: 1)))
        }
        if operation == ImageProfile.describe {
            // §3.5 (RFC 0014): the default answers a question; the captioner only captions.
            models[0].supports = [ImageProfile.SupportsKey.question: true]
            models.append(ModelOffer(id: "mock-captioner", title: "Mock captioner", license: mockLicense, memoryClass: .small,
                                     speedClass: .fast, qualityTiers: [.draft, .standard, .best],
                                     notes: "Captions only; takes no question."))
        }
        if operation == "image.generate" {
            models.append(ModelOffer(id: "mock-research", title: "Mock research model", license: researchLicense,
                                     memoryClass: .large, speedClass: .slow, qualityTiers: [.best], namedOnly: true,
                                     notes: "Describe the whole scene. Put text to render in quotes."))
        }
        return Descriptor(
            operation: operation, profile: ImageProfile.id, profileVersion: ImageProfile.version,
            title: title(operation), summary: "Mock: synthetic results that follow the Image profile's rules.",
            inputs: inputs,
            params: .object(["type": "object", "additionalProperties": false, "properties": .object(properties)]),
            outputs: outputs, limits: .init(maxWidth: 8192, maxHeight: 8192, maxMegapixels: 16, maxCount: 8),
            qualityTiers: [.draft, .standard, .best], models: models,
            extensions: operation == "image.generate" ? [grainExtension] : nil, remote: .init(possible: false))
    }

    /// A vendor extension (Base §6.2) on `image.generate`, so clients and form renderers have one to exercise. The
    /// mock records it in `effective.extensions` and otherwise ignores it.
    static let grainExtension = ExtensionSpec(name: "x-mock.grain", title: "Film grain", schema: [
        "type": "object", "additionalProperties": false,
        "properties": [
            "amount": ["type": "number", "minimum": 0, "maximum": 1, "default": 0.2,
                       "x-mes-ui": ["label": "Amount", "widget": "slider", "order": 0]],
            "monochrome": ["type": "boolean", "default": false, "x-mes-ui": ["label": "Monochrome", "order": 1]],
            "tint": ["type": "string", "pattern": "^#[0-9a-fA-F]{6}$", "default": "#d9c7a3",
                     "x-mes-ui": ["label": "Tint", "widget": "color", "order": 2, "help": "The grain's colour."]],
        ],
    ])

    static func title(_ op: String) -> String {
        ["image.generate": "Generate", "image.edit": "Edit", "image.fill": "Generative fill", "image.erase": "Erase",
         "image.extend": "Extend canvas", "image.upscale": "Upscale", "image.restore": "Restore", "image.relight": "Relight",
         "image.colorize": "Colorize", "image.matte": "Select subject", "image.segment": "Select by prompt",
         "image.describe": "Describe", "image.score": "Quality score", "image.enhance_prompt": "Enhance prompt",
         "image.decompose": "Decompose into layers", "image.locate": "Locate"][op] ?? op
    }

    static func ui(_ name: String, order: Int) -> [String: JSONValue] {
        let widgets: [String: String] = ["prompt": "textarea", "negative_prompt": "textarea", "seed": "seed", "quality": "picker",
                                         "size": "size", "aspect": "aspect", "megapixels": "slider", "strength": "slider",
                                         "count": "stepper", "scale": "picker", "content": "picker", "kind": "picker",
                                         "outputs": "picker", "language": "text", "prompt_enhance": "picker",
                                         "target_operation": "picker", "target_model": "text", "layer_count": "stepper"]
        var hints: [String: JSONValue] = ["label": .string(name.replacingOccurrences(of: "_", with: " ").capitalized),
                                          "order": .number(Double(order))]
        if let w = widgets[name] { hints["widget"] = .string(w) }
        if ["seed", "negative_prompt", "output", "megapixels", "prompt_enhance"].contains(name) { hints["advanced"] = true }
        return hints
    }

    /// `image.enhance_prompt`'s target model must be one the target operation offers (Image §3.1). A decompose plan's
    /// stated count meets `layer_count`'s rules (§3.2).
    public func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        try ImageProfileRules.validate(request, descriptor: descriptor)
        if descriptor.operation == "image.enhance_prompt" { _ = try Self.enhanceTarget(request.params ?? [:]) }
        if descriptor.operation == "image.decompose", case .text(let plan)? = request.inputs?["prompt"],
           let stated = Self.statedLayerCount(plan) {
            if let asked = request.params?[ImageProfile.Param.layerCount]?.intValue, asked != stated {
                throw MESError(.invalidRequest, "layer_count \(asked) contradicts the prompt, which plans \(stated) layers.",
                               param: ImageProfile.Param.layerCount)
            }
            if stated > Self.maxLayers {
                throw MESError(.outOfLimits, "The prompt plans \(stated) layers; the mock returns at most \(Self.maxLayers).",
                               param: ImageProfile.Param.layerCount)
            }
        }
    }

    /// The count a layer plan states: its highest "Layer N".
    static func statedLayerCount(_ plan: String) -> Int? {
        plan.matches(of: /(?i)\blayer\s+(\d+)/).compactMap { Int($0.1) }.max()
    }

    /// A background (the input) behind `count - 1` vertical bands of it, front-most first: the stack recomposes to the
    /// input exactly, and keeps its alpha.
    static func decompose(_ input: Raster, count: Int) -> [Raster] {
        let bands = count - 1
        let front = (0..<bands).map { i in
            var layer = Raster(width: input.width, height: input.height, fill: (0, 0, 0, 0))
            for y in 0..<input.height {
                for x in (i * input.width / bands)..<((i + 1) * input.width / bands) { layer[x, y] = input[x, y] }
            }
            return layer
        }
        return front + [input]
    }

    static func enhanceTarget(_ params: [String: JSONValue]) throws -> (operation: String, model: String) {
        let operation = params[ImageProfile.Param.targetOperation]?.stringValue ?? "image.generate"
        let offers = descriptor(operation).models
        guard let model = params[ImageProfile.Param.targetModel]?.stringValue else {
            return (operation, offers.first { $0.isDefault == true }?.id ?? offers[0].id)
        }
        guard offers.contains(where: { $0.id == model }) else {
            throw MESError(.unsupportedParameter, "\(operation) offers no model \(model).", param: ImageProfile.Param.targetModel)
        }
        return (operation, model)
    }

    /// The mock's rewrite: the prompt plus a seed-chosen lighting phrase, the same for the same seed.
    static func enhance(_ text: String, seed: Int) -> String {
        let light = ["soft natural light", "golden hour light", "studio light", "overcast light"][abs(seed) % 4]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(trimmed.isEmpty ? "an image" : trimmed), in \(light), finely detailed"
    }

    // MARK: - Running

    public func run(_ context: RunContext) async throws -> RunOutput {
        for step in 1...max(1, steps) {
            try Task.checkCancellation()
            if stepDelay > .zero { try await Task.sleep(for: stepDelay) }
            await context.reporter.progress(.running, step: step, steps: max(1, steps))
        }
        try Task.checkCancellation()
        let seed = context.param("seed")?.intValue ?? Int.random(in: 0...999_999)
        var warnings: [Warning] = []
        let out = context.outputDirectory
        func png(_ raster: Raster, _ name: String, _ i: Int = 0) throws -> ProducedOutput {
            let url = out.appendingPathComponent("\(name)-\(i).png")
            try raster.writePNG(to: url)
            return .file(url, name: name, kind: .image, mediaType: "image/png", width: raster.width, height: raster.height)
        }
        func loadImage(_ name: String) throws -> Raster {
            guard let url = context.input(name)?.fileURL else { throw MESError(.invalidRequest, "Input '\(name)' is missing.", param: name) }
            let (raster, converted) = try Raster.load(url)
            if converted {
                warnings.append(Warning(code: ImageProfile.WarningCode.colorConverted, message: "Input '\(name)' was converted to sRGB.",
                                        param: name))
            }
            return raster
        }
        func loadMask(for image: Raster) throws -> [UInt8] {
            guard let url = context.input("mask")?.fileURL else { throw MESError(.invalidRequest, "Input 'mask' is missing.", param: "mask") }
            let (mask, resampled) = try Raster.loadMask(url, width: image.width, height: image.height)
            if resampled {
                warnings.append(Warning(code: ImageProfile.WarningCode.maskResampled, message: "The mask was resized to the image.",
                                        param: "mask"))
            }
            return mask
        }
        var prompt = context.input("prompt")?.text ?? context.input("instruction")?.text ?? ""
        var effective: [String: JSONValue] = ["model_params": ["mock": true]]
        if !context.extensions.isEmpty { effective["extensions"] = .object(context.extensions) }
        var outputs: [ProducedOutput] = []
        var helpers: [HelperRef] = []
        // The model that produced the output, when it isn't the job's (Base §10.1): the inpainter, after a fallback.
        var producedBy: ModelRef?
        // Whether the job's model paints `prompt` on fill and extend. The inpainter never does, and warns when given
        // one; `mock` can't paint `unpaintablePrompt`, and the inpainter then produces the output instead.
        func paintsPrompt(_ prompt: String) -> Bool {
            if context.model.id == Self.inpainter.id {
                if !prompt.isEmpty {
                    warnings.append(Warning(code: ImageProfile.WarningCode.promptIgnored,
                                            message: "\(context.model.title) fills from the picture; the prompt isn't used.", param: "prompt"))
                }
                return false
            }
            if prompt == Self.unpaintablePrompt {
                warnings.append(Warning(code: BaseWarningCode.modelFallback,
                                        message: "\(context.model.title) didn't paint the area usably; \(Self.inpainter.title) filled it instead."))
                producedBy = Self.inpainter.ref
                return false
            }
            return true
        }

        // Image §1.9: `auto` leaves the mock's prompts alone; `on` rewrites a prompt the request gave, and says so.
        if context.descriptor.params["properties"]?[ImageProfile.Param.promptEnhance] != nil {
            let mode = context.param(ImageProfile.Param.promptEnhance)?.stringValue.flatMap(ImageProfile.PromptEnhanceMode.init) ?? .auto
            effective[ImageProfile.Param.promptEnhance] = .string(mode.rawValue)
            let input = context.input("prompt") != nil ? "prompt" : "instruction"
            if mode == .on, context.input(input) != nil {
                prompt = Self.enhance(prompt, seed: seed)
                effective[input] = .string(prompt)
                helpers.append(HelperRef(id: Self.enhancer.id, title: Self.enhancer.title, license: Self.enhancer.license,
                                         role: ImageProfile.HelperRole.promptEnhance))
                warnings.append(Warning(code: ImageProfile.WarningCode.promptRewritten,
                                        message: "The \(input) was rewritten by \(Self.enhancer.title); prompt_enhance off sends it as typed.",
                                        param: input))
            }
        }
        if !context.adapters.isEmpty {
            effective["model_params"] = ["mock": true, "adapters": .array(context.adapters.map { .string($0.id) })]
        }

        switch context.operation {
        case "image.generate":
            let (w, h, snapped) = Self.outputSize(context.params)
            if snapped {
                warnings.append(Warning(code: ImageProfile.WarningCode.sizeSnapped, message: "Snapped to the mock's 16-px grid: \(w)×\(h).",
                                        param: "size"))
            }
            effective["size"] = ["width": .number(Double(w)), "height": .number(Double(h))]
            let count = context.param("count")?.intValue ?? 1
            for i in 0..<count {
                let a = Palette.color(prompt, seed: seed + i), b = Palette.color(prompt + "~", seed: seed + i)
                var r = Raster(width: w, height: h)
                for y in 0..<h {
                    let t = Double(y) / Double(max(1, h - 1))
                    for x in 0..<w { r[x, y] = (Palette.blend(a.0, b.0, t), Palette.blend(a.1, b.1, t), Palette.blend(a.2, b.2, t), 255) }
                }
                for adapter in context.adapters where adapter.offer.kind == .plain {
                    Self.tint(&r, (230, 140, 60), amount: min(1, 0.2 * adapter.strength))
                }
                outputs.append(try png(r, "images", i))
            }

        case "image.edit":
            var r = try loadImage("images")
            let strength = context.param("strength")?.numberValue ?? 0.75
            let c = Palette.color(prompt, seed: seed)
            Self.tint(&r, c, amount: 0.4 * strength)
            outputs.append(try png(r, "image"))

        case "image.fill", "image.erase":
            let input = try loadImage("image")
            let mask = try loadMask(for: input)
            let strength = context.param("strength")?.numberValue ?? 1
            let paints = context.operation == "image.fill" && paintsPrompt(prompt)
            let target = paints ? Palette.color(prompt, seed: seed) : input.meanColor
            var r = input
            for y in 0..<r.height {
                for x in 0..<r.width {
                    let m = mask[y * r.width + x]
                    guard m > 0 else { continue }                      // Image §1.7: black stays byte-identical
                    let t = Double(m) / 255 * (paints ? max(strength, 0.01) : 1)
                    let p = input[x, y]
                    r[x, y] = (Palette.blend(p.0, target.0, t), Palette.blend(p.1, target.1, t), Palette.blend(p.2, target.2, t), p.3)
                }
            }
            outputs.append(try png(r, "image"))

        case "image.extend":
            let input = try loadImage("image")
            let (left, top, right, bottom) = try Self.canvasInsets(context.params[ImageProfile.Param.canvas], width: input.width, height: input.height)
            // With a prompt, `mock` paints the border in the prompt's colour, and the inpainter bridges the seam: named in
            // provenance.helpers with the role `seam` (Image §4).
            let paints = !prompt.isEmpty && paintsPrompt(prompt)
            let fillColor = paints ? Palette.color(prompt, seed: seed) : input.meanColor
            var r = Raster(width: input.width + left + right, height: input.height + top + bottom,
                           fill: (fillColor.0, fillColor.1, fillColor.2, 255))
            for y in 0..<input.height { for x in 0..<input.width { r[x + left, y + top] = input[x, y] } }
            if paints {
                helpers.append(HelperRef(id: Self.inpainter.id, title: Self.inpainter.title, license: Self.inpainter.license,
                                         role: ImageProfile.HelperRole.seam))
            }
            outputs.append(try png(r, "image"))

        case "image.upscale":
            let input = try loadImage("image")
            let scale = context.param("scale")?.intValue ?? 2
            let r = try Raster.draw(input.cgImage(), width: input.width * scale, height: input.height * scale)
            effective["scale"] = .number(Double(scale))
            outputs.append(try png(r, "image"))

        case "image.restore":
            outputs.append(try png(try loadImage("image"), "image"))

        case "image.relight":
            var r = try loadImage("image")
            let k = 1 + 0.3 * (context.param("strength")?.numberValue ?? 0.75)
            for i in stride(from: 0, to: r.pixels.count, by: 4) {
                for c in 0..<3 { r.pixels[i + c] = UInt8(min(255, Double(r.pixels[i + c]) * k)) }
            }
            outputs.append(try png(r, "image"))

        case "image.colorize":
            var r = try loadImage("image")
            for y in 0..<r.height {
                for x in 0..<r.width {
                    let l = Double(r.luminance(x, y)), a = r[x, y].3
                    r[x, y] = (UInt8(min(255, l * 1.07)), UInt8(min(255, l * 0.74 + 40)), UInt8(min(255, l * 0.43 + 20)), a)
                }
            }
            outputs.append(try png(r, "image"))

        case "image.matte":
            let input = try loadImage("image")
            var mask = Self.subjectMask(input)
            // §3.3: with a subject, the matte only where the subject is.
            if let subject = ImageSubject(context.param(ImageProfile.Param.subject)) {
                mask = Self.keep(mask, width: input.width, height: input.height, subject: subject)
                effective[ImageProfile.Param.subject] = subject.json
                helpers.append(HelperRef(id: Self.segmenter.id, title: Self.segmenter.title, license: Self.segmenter.license,
                                         role: ImageProfile.HelperRole.subject))
                if !mask.contains(where: { $0 > 0 }) {
                    warnings.append(Warning(code: ImageProfile.WarningCode.nothingFound,
                                            message: "The subject selects nothing the matte covers; the mask is empty.",
                                            param: ImageProfile.Param.subject))
                }
            }
            let wanted = context.param("outputs")?.arrayValue?.compactMap(\.stringValue) ?? ["mask", "extract"]
            if wanted.contains("mask") {
                let url = out.appendingPathComponent("mask.png")
                try Raster.writeGreyPNG(mask, width: input.width, height: input.height, to: url)
                outputs.append(.file(url, name: "mask", kind: .mask, mediaType: "image/png", width: input.width, height: input.height))
            }
            if wanted.contains("extract") {
                var r = input
                for y in 0..<r.height {
                    for x in 0..<r.width {
                        let a = mask[y * r.width + x], p = input[x, y], t = Double(a) / 255
                        r[x, y] = (UInt8(Double(p.0) * t), UInt8(Double(p.1) * t), UInt8(Double(p.2) * t), a)  // premultiplied
                    }
                }
                outputs.append(try png(r, "extract"))
            }

        case "image.segment":
            let input = try loadImage("image")
            let points = context.input("points")?.data?.arrayValue ?? []
            let count = context.param("count")?.intValue ?? 1
            for i in 0..<count {
                let mask = Self.segmentMask(width: input.width, height: input.height, points: points, grow: Double(i) * 0.05)
                let url = out.appendingPathComponent("mask-\(i).png")
                try Raster.writeGreyPNG(mask, width: input.width, height: input.height, to: url)
                outputs.append(.file(url, name: "masks", kind: .mask, mediaType: "image/png", width: input.width, height: input.height))
            }

        case ImageProfile.locate:
            let input = try loadImage("image")
            let count = context.param(ImageProfile.Param.count)?.intValue ?? 1
            let scored = context.model.supports(ImageProfile.SupportsKey.scores)?.boolValue ?? true
            let label = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            let shapes = Self.shapes(Self.subjectMask(input), width: input.width, height: input.height)
            let total = Double(max(1, shapes.reduce(0) { $0 + $1.pixels }))
            let found = shapes.prefix(count).map { shape in
                LocatedBox(box: SubjectBox(x: Double(shape.x0) / Double(input.width), y: Double(shape.y0) / Double(input.height),
                                           width: Double(shape.x1 - shape.x0) / Double(input.width),
                                           height: Double(shape.y1 - shape.y0) / Double(input.height)),
                           label: label.isEmpty ? nil : label,
                           score: scored ? (Double(shape.pixels) / total * 1000).rounded() / 1000 : nil)
            }
            effective[ImageProfile.Param.count] = .number(Double(count))
            outputs.append(.data(.array(found.map(\.json)), name: ImageProfile.Output.boxes))

        case "image.describe":
            let input = try loadImage("image")
            let orientation = input.width >= input.height ? (input.width == input.height ? "square" : "landscape") : "portrait"
            let language = context.param("language")?.stringValue ?? "en"
            // §3.5: a question is answered as text. Asked for JSON, the mock replies in a fenced block, as models do.
            if case .text(let question)? = context.input(ImageProfile.Input.question) {
                let reply = question.localizedCaseInsensitiveContains("json")
                    ? "```json\n{\"width\": \(input.width), \"height\": \(input.height), \"orientation\": \"\(orientation)\"}\n```"
                    : "A \(input.width)×\(input.height) \(orientation) image (mock answer)."
                outputs.append(.data(ImageProfile.describeAnswer(reply, language: language), name: ImageProfile.Output.description))
                break
            }
            outputs.append(.data(["caption": .string("A \(input.width)×\(input.height) \(orientation) image (mock description)."),
                                  "alt_text": .string("Mock description of a \(orientation) image"),
                                  "tags": ["mock", .string(orientation)], "language": .string(language)], name: "description"))

        case "image.decompose":
            let input = try loadImage("image")
            let count = context.param(ImageProfile.Param.layerCount)?.intValue ?? Self.statedLayerCount(prompt) ?? Self.defaultLayers
            effective[ImageProfile.Param.layerCount] = .number(Double(count))
            for (i, layer) in Self.decompose(input, count: count).enumerated() { outputs.append(try png(layer, "layers", i)) }
            let wanted = context.param(ImageProfile.Param.outputs)?.arrayValue?.compactMap(\.stringValue) ?? ["layers"]
            if wanted.contains("composite") { outputs.append(try png(input, "composite")) }

        case "image.enhance_prompt":
            let target = try Self.enhanceTarget(context.params)
            effective[ImageProfile.Param.targetOperation] = .string(target.operation)
            effective[ImageProfile.Param.targetModel] = .string(target.model)
            outputs.append(.data(["prompt": .string(Self.enhance(prompt, seed: seed)), "applied": true], name: "enhanced"))

        case "image.score":
            let input = try loadImage("image")
            var total = 0
            for y in 0..<input.height { for x in 0..<input.width { total += input.luminance(x, y) } }
            let mean = Double(total) / Double(max(1, input.width * input.height)) / 255
            outputs.append(.data(["score": .number((mean * 1000).rounded() / 1000), "scale": "mock-mean-luminance"], name: "score"))

        default:
            throw MESError(.unknownOperation, "The mock doesn't implement \(context.operation).")
        }
        let ran = [context.model.id, producedBy?.id].compactMap { $0 } + helpers.map(\.id)
        return RunOutput(outputs: outputs, effective: effective,
                         seed: producedBy != nil || context.model.id == Self.inpainter.id ? nil : ["image.generate", "image.edit", "image.fill", "image.relight", "image.colorize", "image.extend",
                                "image.enhance_prompt", "image.decompose"].contains(context.operation)
                             || (context.operation == ImageProfile.locate && context.model.usesSeed) ? seed : nil,
                         warnings: warnings, helpers: helpers,
                         revisions: Dictionary(context.adapters.map { ($0.id, Self.adapterRevision) }, uniquingKeysWith: { a, _ in a }),
                         quants: Dictionary(ran.map { ($0, Self.quant) }, uniquingKeysWith: { a, _ in a }),
                         portLicenses: [Self.inpainter.id: Self.inpainter.portLicense ?? Self.portLicense], producedBy: producedBy)
    }

    // MARK: - Helpers

    /// `size`, or `aspect` + `megapixels`, snapped to a 16-px grid like many models'.
    static func outputSize(_ params: [String: JSONValue]) -> (Int, Int, snapped: Bool) {
        var w = 1024, h = 1024
        if let size = params["size"], let sw = size["width"]?.intValue, let sh = size["height"]?.intValue {
            w = sw; h = sh
        } else if let aspect = params["aspect"]?.stringValue {
            let parts = aspect.split(separator: ":").compactMap { Double($0) }
            let mp = params["megapixels"]?.numberValue ?? 1
            if parts.count == 2, parts[0] > 0, parts[1] > 0 {
                let ratio = parts[0] / parts[1]
                let area = mp * 1_000_000
                w = Int((area * ratio).squareRoot()); h = Int((area / ratio).squareRoot())
            }
        }
        let sw = max(16, (w + 8) / 16 * 16), sh = max(16, (h + 8) / 16 * 16)
        return (sw, sh, sw != w || sh != h)
    }

    static func canvasInsets(_ canvas: JSONValue?, width: Int, height: Int) throws -> (Int, Int, Int, Int) {
        guard let canvas else { return (width / 4, 0, width / 4, 0) }
        if let l = canvas["left"]?.intValue, let t = canvas["top"]?.intValue, let r = canvas["right"]?.intValue,
           let b = canvas["bottom"]?.intValue {
            return (l, t, r, b)
        }
        guard let size = canvas["size"], let tw = size["width"]?.intValue, let th = size["height"]?.intValue,
              tw >= width, th >= height else {
            throw MESError(.outOfLimits, "canvas.size must be at least the image's size.", param: "canvas")
        }
        let dx = tw - width, dy = th - height
        switch canvas["anchor"]?.stringValue ?? "center" {
        case "top_left": return (0, 0, dx, dy)
        case "top": return (dx / 2, 0, dx - dx / 2, dy)
        case "top_right": return (dx, 0, 0, dy)
        case "left": return (0, dy / 2, dx, dy - dy / 2)
        case "right": return (dx, dy / 2, 0, dy - dy / 2)
        case "bottom_left": return (0, dy, dx, 0)
        case "bottom": return (dx / 2, dy, dx - dx / 2, 0)
        case "bottom_right": return (dx, dy, 0, 0)
        default: return (dx / 2, dy / 2, dx - dx / 2, dy - dy / 2)
        }
    }

    static func tint(_ r: inout Raster, _ c: (UInt8, UInt8, UInt8), amount: Double) {
        for i in stride(from: 0, to: r.pixels.count, by: 4) {
            r.pixels[i] = Palette.blend(r.pixels[i], c.0, amount)
            r.pixels[i + 1] = Palette.blend(r.pixels[i + 1], c.1, amount)
            r.pixels[i + 2] = Palette.blend(r.pixels[i + 2], c.2, amount)
        }
    }

    /// Pixels far from the border's mean colour are "subject".
    static func subjectMask(_ r: Raster) -> [UInt8] {
        var br = 0, bg = 0, bb = 0, n = 0
        for x in 0..<r.width { for y in [0, r.height - 1] { let p = r[x, y]; br += Int(p.0); bg += Int(p.1); bb += Int(p.2); n += 1 } }
        let mr = br / max(1, n), mg = bg / max(1, n), mb = bb / max(1, n)
        var mask = [UInt8](repeating: 0, count: r.width * r.height)
        for y in 0..<r.height {
            for x in 0..<r.width {
                let p = r[x, y]
                let d = abs(Int(p.0) - mr) + abs(Int(p.1) - mg) + abs(Int(p.2) - mb)
                mask[y * r.width + x] = d > 60 ? 255 : 0
            }
        }
        return mask
    }

    /// One connected shape of a mask: its pixel bounds (`x1` and `y1` one past the last) and how many pixels it has.
    struct Shape { var x0: Int, y0: Int, x1: Int, y1: Int, pixels: Int }

    /// Labels a mask's connected shapes (4-connected, white pixels): each pixel's shape index, or -1 for black.
    static func label(_ mask: [UInt8], width: Int, height: Int) -> (labels: [Int], shapes: [Shape]) {
        var labels = [Int](repeating: -1, count: mask.count), shapes: [Shape] = [], stack: [Int] = []
        for start in mask.indices where mask[start] > 0 && labels[start] < 0 {
            let id = shapes.count
            var shape = Shape(x0: width, y0: height, x1: 0, y1: 0, pixels: 0)
            labels[start] = id
            stack.append(start)
            while let i = stack.popLast() {
                let x = i % width, y = i / width
                shape.x0 = min(shape.x0, x); shape.y0 = min(shape.y0, y)
                shape.x1 = max(shape.x1, x + 1); shape.y1 = max(shape.y1, y + 1)
                shape.pixels += 1
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < width && ny < height {
                    let n = ny * width + nx
                    if mask[n] > 0, labels[n] < 0 { labels[n] = id; stack.append(n) }
                }
            }
            shapes.append(shape)
        }
        return (labels, shapes)
    }

    /// A mask's shapes of at least four pixels, largest first (ties: the one found first, reading rows).
    static func shapes(_ mask: [UInt8], width: Int, height: Int) -> [Shape] {
        label(mask, width: width, height: height).shapes.enumerated().filter { $0.element.pixels >= 4 }
            .sorted { $0.element.pixels != $1.element.pixels ? $0.element.pixels > $1.element.pixels : $0.offset < $1.offset }
            .map(\.element)
    }

    /// A matte kept to its subject (Image §3.3): inside the box, or the shapes an include point sits on that no exclude
    /// point does.
    static func keep(_ mask: [UInt8], width: Int, height: Int, subject: ImageSubject) -> [UInt8] {
        var out = mask
        switch subject {
        case .box(let box):
            let (x0, y0, x1, y1) = box.pixels(width: width, height: height)
            for y in 0..<height { for x in 0..<width where x < x0 || x >= x1 || y < y0 || y >= y1 { out[y * width + x] = 0 } }
        case .points(let points):
            let labels = label(mask, width: width, height: height).labels
            func shape(_ p: ImagePoint) -> Int {
                labels[min(height - 1, Int(p.y * Double(height))) * width + min(width - 1, Int(p.x * Double(width)))]
            }
            let wanted = Set(points.filter(\.include).map(shape)).subtracting(points.filter { !$0.include }.map(shape)).subtracting([-1])
            for i in out.indices where !wanted.contains(labels[i]) { out[i] = 0 }
        }
        return out
    }

    static func segmentMask(width: Int, height: Int, points: [JSONValue], grow: Double) -> [UInt8] {
        var mask = [UInt8](repeating: 0, count: width * height)
        let includes = points.filter { $0["label"]?.stringValue != "exclude" }
        let centers: [(Double, Double)] = includes.isEmpty ? [(0.5, 0.5)]
            : includes.compactMap { p in p["x"]?.numberValue.flatMap { x in p["y"]?.numberValue.map { (x, $0) } } }
        let radius = (0.15 + grow) * Double(min(width, height))
        for y in 0..<height {
            for x in 0..<width {
                for (cx, cy) in centers {
                    let dx = Double(x) - cx * Double(width), dy = Double(y) - cy * Double(height)
                    if dx * dx + dy * dy <= radius * radius { mask[y * width + x] = 255; break }
                }
            }
        }
        return mask
    }
}
