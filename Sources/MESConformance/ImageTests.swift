import Foundation
import MESCore

/// The Image profile 0.1 tests (IMAGE-nnn, spec/profiles/image.md §5), for the operations the engine offers.
enum ImageTests {
    static func offers(_ ops: String...) -> @Sendable (Probe) -> String? {
        { p in
            guard p.info.profiles.contains(where: { $0.id == ImageProfile.id }) else { return "the engine doesn't offer the Image profile" }
            return ops.contains { p.descriptor($0) != nil } ? nil : "the engine offers none of \(ops.joined(separator: ", "))"
        }
    }

    /// Image operations whose image output keeps the input's size (the profile table's `keeps_input_size`), excluding
    /// ones the suite can't drive.
    static func sizeKeeping(_ p: Probe) -> [Descriptor] {
        p.operations.filter { d in
            d.profile == ImageProfile.id && ImageProfile.operations.operations[d.operation]?.keepsInputSize == true
                && d.outputs.contains { $0.kind == .image || $0.kind == .mask } && p.minimalRequest(d) != nil
                && d.inputs.contains { $0.kind == .image && $0.required }
        }
    }

    static func withImage(_ p: Probe, _ d: Descriptor, _ image: Data, mediaType: String = "image/png") -> JobRequest {
        var request = p.minimalRequest(d)!
        let name = d.inputs.first { $0.kind == .image && $0.required }!.name
        request.inputs?[name] = .one(.inline(mediaType: mediaType, data: image))
        return request
    }

    static let all: [ConformanceTest] = [
        ConformanceTest("IMAGE-001", "fill and erase keep black-mask pixels byte-identical", spec: "Image §1.7",
                        applies: offers("image.fill", "image.erase")) { p in
            for op in ["image.fill", "image.erase"] {
                guard let d = p.descriptor(op), let request = p.minimalRequest(d) else { continue }
                let job = try await p.succeed(request)
                let (_, data) = try await p.output(job)
                let out = try DecodedImage(data), src = try DecodedImage(Fixtures.png())
                try check(out.width == src.width && out.height == src.height, "\(op) changed the size to \(out.width)×\(out.height)")
                for y in 0..<src.height {
                    for x in 0..<(src.width / 2) where out.pixel(x, y) != src.pixel(x, y) {
                        throw Failure("\(op): the black-mask pixel (\(x), \(y)) changed from \(src.pixel(x, y)) to \(out.pixel(x, y))")
                    }
                }
                await p.confirm(job)
            }
            return nil
        },
        ConformanceTest("IMAGE-002", "upscale returns exactly input size × scale, for each scale offered", spec: "Image §3",
                        applies: offers("image.upscale")) { p in
            let d = p.descriptor("image.upscale")!
            let schema = d.params["properties"]?["scale"]
            var scales = schema?["enum"]?.arrayValue?.compactMap(\.intValue) ?? []
            if scales.isEmpty, let lo = schema?["minimum"]?.intValue, let hi = schema?["maximum"]?.intValue { scales = Array(lo...min(hi, 4)) }
            if scales.isEmpty { scales = [2] }
            for scale in scales {
                var request = withImage(p, d, Fixtures.png(width: 40, height: 24))
                request.params = ["scale": .number(Double(scale))]
                let job = try await p.succeed(request)
                let out = try DecodedImage(try await p.output(job).1)
                try check(out.width == 40 * scale && out.height == 24 * scale, "×\(scale) gave \(out.width)×\(out.height), not \(40 * scale)×\(24 * scale)")
                await p.confirm(job)
            }
            return nil
        },
        ConformanceTest("IMAGE-003", "Image operations keep the input size (except upscale and extend)", spec: "Image §1.8, §3",
                        applies: { p in sizeKeeping(p).isEmpty ? "no size-keeping image operation is offered" : nil }) { p in
            for d in sizeKeeping(p) {
                var request = withImage(p, d, Fixtures.png(width: 72, height: 40))
                if d.operation == "image.decompose" { request.params = draft(d) }
                let job = try await p.succeed(request)
                for output in job.result!.outputs where output.kind == .image || output.kind == .mask {
                    let out = try DecodedImage(try await p.output(job, output.index).1)
                    try check(out.width == 72 && out.height == 40, "\(d.operation) output \(output.name) is \(out.width)×\(out.height), not 72×40")
                }
                await p.confirm(job)
            }
            return nil
        },
        ConformanceTest("IMAGE-004", "matte masks are 8-bit grey; extract carries alpha", spec: "Image §1.5, §1.6",
                        applies: offers("image.matte")) { p in
            let d = p.descriptor("image.matte")!
            var request = withImage(p, d, Fixtures.png())
            let declared = d.params["properties"]?["outputs"] != nil
            if declared { request.params = ["outputs": ["mask", "extract"]] }
            let job = try await p.succeed(request)
            for output in job.result!.outputs {
                let image = try DecodedImage(try await p.output(job, output.index).1)
                if output.name == "mask" || output.kind == .mask {
                    try check(image.isGrey && image.bitsPerComponent == 8, "the mask is \(image.bitsPerComponent)-bit \(image.isGrey ? "grey" : "colour")")
                } else if output.name == "extract" {
                    try check(image.hasAlpha, "extract has no alpha")
                }
            }
            await p.confirm(job)
            return nil
        },
        ConformanceTest("IMAGE-005", "EXIF orientation is applied; outputs are upright with no rotation flag", spec: "Image §1.4",
                        applies: { p in sizeKeeping(p).isEmpty ? "no size-keeping image operation is offered" : nil }) { p in
            let d = sizeKeeping(p)[0]
            let job = try await p.succeed(withImage(p, d, Fixtures.orientedJPEG(storedWidth: 64, storedHeight: 32), mediaType: "image/jpeg"))
            let out = try DecodedImage(try await p.output(job).1)
            try check(out.width == 32 && out.height == 64, "\(d.operation) on a 64×32 JPEG with orientation 6 gave \(out.width)×\(out.height), not 32×64")
            try check(out.orientation == 1, "the output carries EXIF orientation \(out.orientation); outputs are upright with none")
            await p.confirm(job)
            return nil
        },
        ConformanceTest("IMAGE-006", "A non-sRGB input is converted: a color_converted warning and an output tagged sRGB", spec: "Image §1.3, §4",
                        applies: { p in sizeKeeping(p).isEmpty ? "no size-keeping image operation is offered" : nil }) { p in
            let d = sizeKeeping(p)[0]
            let job = try await p.succeed(withImage(p, d, Fixtures.displayP3PNG()))
            try check(job.warnings.contains { $0.code == ImageProfile.WarningCode.colorConverted },
                      "no color_converted warning (warnings: \(job.warnings.map(\.code)))")
            // A colour output carries the tag; a mask is grey and has none to carry (a matte's mask comes before its extract).
            guard let colour = job.result?.outputs.first(where: { $0.kind == .image }) else {
                await p.confirm(job)
                return Note("\(d.operation) returns masks only, which carry no colour profile; the warning was checked.")
            }
            let out = try DecodedImage(try await p.output(job, colour.index).1)
            try check(out.profile?.localizedCaseInsensitiveContains("sRGB") == true, "the output is tagged \(out.profile ?? "with no profile"), not sRGB")
            await p.confirm(job)
            return nil
        },
        ConformanceTest("IMAGE-007", "The seed is reported, and the same seed reproduces the result", spec: "Image §2",
                        applies: { p in seeded(p) == nil ? "no Image operation the suite can drive takes a seed" : nil }) { p in
            // An Image operation only: the other profiles have their own seed tests, and a request built here for another
            // profile's operation lacks what that profile needs (AB-A-0280). The seed joins the request's parameters.
            let (d, base) = seeded(p)!
            var request = base
            request.params = (request.params ?? [:]).merging(["seed": 4242]) { $1 }
            let a = try await p.succeed(request), b = try await p.succeed(request)
            try check(a.result?.provenance.seed == 4242, "provenance.seed is \(a.result?.provenance.seed.map(String.init) ?? "missing"), not 4242")
            let same = a.result?.outputs.first?.sha256 == b.result?.outputs.first?.sha256
            await p.confirm(a)
            await p.confirm(b)
            return same ? nil : Note("\(d.operation) isn't deterministic for a fixed seed (allowed where the model isn't).")
        },
        ConformanceTest("IMAGE-008", "size and aspect together are refused with 400", spec: "Image §2",
                        applies: { p in
                            p.operations.contains { $0.params["properties"]?["size"] != nil && $0.params["properties"]?["aspect"] != nil }
                                ? nil : "no operation takes both size and aspect"
                        }) { p in
            let d = p.operations.first { $0.params["properties"]?["size"] != nil && $0.params["properties"]?["aspect"] != nil }!
            guard var request = p.minimalRequest(d) else { throw Failure("can't build a request for \(d.operation)") }
            request.params = ["size": ["width": 512, "height": 512], "aspect": "16:9"]
            try expect(try await p.wire.json("POST", "jobs", request), 400, code: "invalid_request", "size with aspect", schemas: p.schemas)
            return nil
        },
        ConformanceTest("IMAGE-009", "Descriptors match the profile table: required inputs and outputs, of the right kinds", spec: "Image §3, §5",
                        applies: offers(contentsOf: Array(ImageProfile.operations.operations.keys))) { p in
            for d in p.operations where d.profile == ImageProfile.id {
                guard let spec = ImageProfile.operations.operations[d.operation] else {
                    throw Failure("\(d.operation) isn't an Image 0.1 operation")
                }
                for (name, io) in spec.inputs where io.required == true {
                    guard let input = d.inputs.first(where: { $0.name == name }) else { throw Failure("\(d.operation) lacks input \(name)") }
                    try check(input.kind == io.kind, "\(d.operation).\(name) is \(input.kind.rawValue), the profile says \(io.kind.rawValue)")
                }
                for (name, io) in spec.outputs {
                    guard let output = d.outputs.first(where: { $0.name == name }) else { throw Failure("\(d.operation) lacks output \(name)") }
                    try check(output.kind == io.kind, "\(d.operation) output \(name) is \(output.kind.rawValue), the profile says \(io.kind.rawValue)")
                }
                let required = Set(d.params["required"]?.arrayValue?.compactMap(\.stringValue) ?? [])
                let vocabulary = Set(spec.vocabulary)
                try check(required.isSubset(of: vocabulary),
                          "\(d.operation) requires parameters outside the vocabulary: \(required.subtracting(vocabulary).sorted())")
            }
            return nil
        },
        ConformanceTest("IMAGE-010", "An output the operation doesn't offer is refused with 422 unsupported_parameter", spec: "Image §1.2",
                        applies: { p in unofferedOutput(p) == nil ? "every operation offers every output in the vocabulary" : nil }) { p in
            let (d, output) = unofferedOutput(p)!
            guard var request = p.minimalRequest(d) else { throw Failure("can't build a request for \(d.operation)") }
            request.params = (request.params ?? [:]).merging(["output": output]) { _, new in new }
            try expect(try await p.wire.json("POST", "jobs", request), 422, code: "unsupported_parameter",
                       "an output \(d.operation) doesn't offer (\(output))", schemas: p.schemas)
            return nil
        },
        ConformanceTest("IMAGE-011", "enhance_prompt returns enhanced data with prompt and applied, for a target model the target operation offers",
                        spec: "Image §3.1", applies: offers("image.enhance_prompt")) { p in
            let d = p.descriptor("image.enhance_prompt")!
            guard var request = p.minimalRequest(d) else { throw Failure("can't build a request for image.enhance_prompt") }
            let typed = "a lighthouse on a cliff at dusk"
            request.inputs?["prompt"] = .text(typed)
            if d.params["properties"]?["seed"] != nil { request.params = ["seed": 7] }
            let job = try await p.succeed(request)
            guard let output = job.result?.outputs.first(where: { $0.name == "enhanced" }) else {
                throw Failure("no output named enhanced (outputs: \(job.result?.outputs.map(\.name) ?? []))")
            }
            try check(output.kind == .data, "enhanced is \(output.kind.rawValue), not data")
            let value: JSONValue
            if let inline = output.value { value = inline } else {
                value = try MESJSON.decoder.decode(JSONValue.self, from: try await p.output(job, output.index).1)
            }
            try p.schemas.require(value, "profiles/image/vocabulary.schema.json#/$defs/enhanced_prompt", "enhanced")
            if value["applied"]?.boolValue == false {
                try check(value["prompt"]?.stringValue == typed, "applied is false but the prompt changed")
                try check(job.warnings.contains { $0.code == ImageProfile.WarningCode.promptEnhanceIgnored },
                          "applied is false without a prompt_enhance_ignored warning")
            }
            let effective = job.result?.effective ?? [:]
            let target = effective[ImageProfile.Param.targetOperation]?.stringValue ?? "image.generate"
            if let model = effective[ImageProfile.Param.targetModel]?.stringValue, let targetDescriptor = p.descriptor(target) {
                try check(targetDescriptor.models.contains { $0.id == model }, "effective.target_model \(model) isn't an offer of \(target)")
            } else if effective[ImageProfile.Param.targetModel] == nil {
                throw Failure("effective.target_model doesn't name the model the rewrite was made for")
            }
            await p.confirm(job)
            return nil
        },
        ConformanceTest("IMAGE-012", "With prompt_enhance off the text goes as typed: no prompt_rewritten unless prompt_enhance_ignored says why",
                        spec: "Image §1.9", applies: { p in enhanceable(p) == nil ? "no operation the suite can drive declares prompt_enhance" : nil }) { p in
            let (d, base, input) = enhanceable(p)!
            let typed = "a lighthouse on a cliff at dusk"
            var request = base
            request.inputs?[input] = .text(typed)
            request.params = [ImageProfile.Param.promptEnhance: "off"]
            let off = try await p.succeed(request)
            let codes = off.warnings.map(\.code)
            if codes.contains(ImageProfile.WarningCode.promptRewritten) {
                try check(codes.contains(ImageProfile.WarningCode.promptEnhanceIgnored),
                          "\(d.operation) with prompt_enhance off rewrote the \(input) without saying why (prompt_enhance_ignored)")
            } else if let used = off.result?.effective[input]?.stringValue {
                try check(used == typed, "with prompt_enhance off, effective.\(input) is \(used), not the text as typed")
            }
            await p.confirm(off)
            let modes = d.params["properties"]?[ImageProfile.Param.promptEnhance]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
            guard modes.contains("on") else { return nil }
            request.params = [ImageProfile.Param.promptEnhance: "on"]
            let on = try await p.succeed(request)
            await p.confirm(on)
            guard let rewritten = on.warnings.first(where: { $0.code == ImageProfile.WarningCode.promptRewritten }) else { return nil }
            try check(rewritten.param == input, "prompt_rewritten names \(rewritten.param ?? "no input"), not \(input)")
            for helper in on.result?.provenance.helpers ?? [] {
                try check(!helper.role.isEmpty, "a helper without a role")
            }
            return on.result?.effective[input] == nil
                ? Note("\(d.operation) rewrote the \(input) without reporting the text in effective.\(input) (SHOULD, Image §1.9).") : nil
        },
        ConformanceTest("IMAGE-013", "An ic adapter's required slots are counted: too few references or images is 400", spec: "Image §1.10",
                        applies: { p in slotted(p) == nil ? "no operation the suite can drive offers an ic adapter on generate or edit" : nil }) { p in
            let (d, base, model, adapter, input, needed) = slotted(p)!
            var request = base
            request.model = model.id
            request.adapters = [AdapterRequest(id: adapter.id)]
            let image = RequestInput.one(.inline(mediaType: "image/png", data: Fixtures.png()))
            let short = needed - 1
            request.inputs?[input] = short == 0 ? nil : .many(Array(repeating: image.values[0], count: short))
            try expect(try await p.wire.json("POST", "jobs", request), 400, code: "invalid_request",
                       "\(adapter.id) with \(short) of its \(needed) slots in \(input)", schemas: p.schemas)
            request.inputs?[input] = .many(Array(repeating: image.values[0], count: needed))
            let job = try await p.succeed(request)
            try check(job.result?.provenance.adapters?.map(\.id) == [adapter.id], "provenance doesn't list \(adapter.id)")
            await p.confirm(job)
            return nil
        },
        ConformanceTest("IMAGE-014", "decompose returns exactly layer_count layers, each an RGBA PNG the input's size; effective.layer_count is the count",
                        spec: "Image §3.2", applies: offers("image.decompose")) { p in
            let d = p.descriptor("image.decompose")!
            let schema = d.params["properties"]?[ImageProfile.Param.layerCount]
            let asked: [Int?] = schema.map { s in [min(max(2, s["minimum"]?.intValue ?? 1), s["maximum"]?.intValue ?? 32), nil] } ?? [nil]
            let composite = offersComposite(d)
            for n in asked {
                var request = decomposeRequest(p, d)
                var params = request.params ?? [:]
                if let n { params[ImageProfile.Param.layerCount] = .number(Double(n)) }
                if composite { params[ImageProfile.Param.outputs] = ["layers", "composite"] }
                request.params = params.isEmpty ? nil : params
                let job = try await p.succeed(request)
                let outputs = job.result?.outputs ?? []
                let layers = outputs.filter { $0.name == "layers" }
                if let n { try check(layers.count == n, "layer_count \(n) returned \(layers.count) layers") }
                try check(!layers.isEmpty, "no layers")
                let reported = job.result?.effective[ImageProfile.Param.layerCount]?.intValue
                try check(reported == layers.count,
                          "effective.layer_count is \(reported.map(String.init) ?? "missing"), but \(layers.count) layers came back")
                for layer in layers {
                    try check(layer.mediaType == "image/png", "layer \(layer.index) is \(layer.mediaType), not image/png")
                    let image = try DecodedImage(try await p.output(job, layer.index).1)
                    try check(image.hasAlpha, "layer \(layer.index) has no alpha")
                    try check(image.width == 72 && image.height == 40, "layer \(layer.index) is \(image.width)×\(image.height), not 72×40")
                }
                if composite {
                    let frames = outputs.filter { $0.name == "composite" }
                    try check(frames.count == 1, "outputs [layers, composite] returned \(frames.count) composites")
                    let image = try DecodedImage(try await p.output(job, frames[0].index).1)
                    try check(image.width == 72 && image.height == 40, "the composite is \(image.width)×\(image.height), not 72×40")
                }
                await p.confirm(job)
            }
            return nil
        },
        ConformanceTest("IMAGE-015", "decompose refuses a layer_count above its maximum (422), outputs without layers (400) and an un-offered composite (422)",
                        spec: "Image §3.2, Base §6 rule 4", applies: offers("image.decompose")) { p in
            let d = p.descriptor("image.decompose")!
            let properties = d.params["properties"]
            var request = decomposeRequest(p, d)
            var skipped: [String] = []
            if let max = properties?[ImageProfile.Param.layerCount]?["maximum"]?.intValue {
                request.params = [ImageProfile.Param.layerCount: .number(Double(max + 1))]
                try expect(try await p.wire.json("POST", "jobs", request), 422, code: "out_of_limits",
                           "layer_count \(max + 1), above the maximum \(max)", schemas: p.schemas)
            } else {
                skipped.append("decompose declares no layer_count maximum")
            }
            if properties?[ImageProfile.Param.outputs] == nil {
                skipped.append("decompose declares no outputs")
            } else if offersComposite(d) {
                request.params = [ImageProfile.Param.outputs: ["composite"]]
                try expect(try await p.wire.json("POST", "jobs", request), 400, code: "invalid_request",
                           "outputs [composite], without layers", schemas: p.schemas)
                skipped.append("composite is offered, so its refusal doesn't apply")
            } else {
                request.params = [ImageProfile.Param.outputs: ["layers", "composite"]]
                try expect(try await p.wire.json("POST", "jobs", request), 422, code: "unsupported_parameter",
                           "outputs [layers, composite], with composite not offered", schemas: p.schemas)
                skipped.append("composite isn't offered, so outputs without layers wasn't sent")
            }
            return skipped.isEmpty ? nil : Note(skipped.joined(separator: "; ") + ".")
        },
        ConformanceTest("IMAGE-016", "decompose's layers, composited back to front, approximate the input: the error is reported, never failed",
                        spec: "Image §3.2", applies: offers("image.decompose")) { p in
            let d = p.descriptor("image.decompose")!
            var request = decomposeRequest(p, d)
            let composite = offersComposite(d)
            if composite { request.params = (request.params ?? [:]).merging([ImageProfile.Param.outputs: ["layers", "composite"]]) { $1 } }
            let job = try await p.succeed(request)
            let source = try DecodedImage(Fixtures.png(width: 72, height: 40))
            var layers: [DecodedImage] = [], frame: DecodedImage?
            for output in job.result?.outputs ?? [] {
                let image = try DecodedImage(try await p.output(job, output.index).1)
                if output.name == "layers" { layers.append(image) } else if output.name == "composite" { frame = image }
            }
            await p.confirm(job)
            guard !layers.isEmpty, layers.allSatisfy({ $0.width == source.width && $0.height == source.height }) else {
                return Note("The layers can't be recomposed: \(layers.count) came back, not all \(source.width)×\(source.height) (IMAGE-014 checks this).")
            }
            var text = String(format: "%d layers recompose to the input with a mean absolute error of %.2f/255 per channel",
                              layers.count, meanAbsoluteError(recompose(layers), source.rgba))
            if let frame, frame.width == source.width, frame.height == source.height {
                text += String(format: "; the composite's is %.2f/255", meanAbsoluteError(frame.rgba, source.rgba))
            }
            return Note(text + ".")
        },
        ConformanceTest("IMAGE-017", "locate returns boxes inside the image, at most count, best first; nothing found is an empty list, a success that warns nothing_found",
                        spec: "Image §3.4", applies: offers(ImageProfile.locate)) { p in
            let d = p.descriptor(ImageProfile.locate)!
            let countSchema = d.params["properties"]?[ImageProfile.Param.count]
            let asked = countSchema.map { min(2, $0["maximum"]?.intValue ?? 2) }
            var notes: [String] = []
            for (picture, what, count) in [(Fixtures.twoBalls(), "two balls", asked), (Fixtures.twoBalls(), "two balls, count 1", countSchema.map { _ in 1 }),
                                           (Fixtures.blank(), "a blank picture", asked)] {
                var request = locateRequest(p, d, picture, prompt: "the balls")
                if let count { request.params = (request.params ?? [:]).merging([ImageProfile.Param.count: .number(Double(count))]) { $1 } }
                let job = try await p.succeed(request)
                let boxes = try await located(p, job)
                await p.confirm(job)
                for (i, found) in boxes.enumerated() {
                    try check(found.box.problem == nil, "\(what): box \(i) isn't inside the image with some area: \(found.json)")
                }
                try check(boxes.count <= (count ?? 1), "\(what): \(boxes.count) boxes came back for a count of \(count ?? 1)")
                let scores = boxes.compactMap(\.score)
                try check(scores.isEmpty || scores.count == boxes.count, "\(what): some boxes carry a score and some don't")
                try check(zip(scores, scores.dropFirst()).allSatisfy { $0 >= $1 }, "\(what): the boxes aren't in descending score: \(scores)")
                if let model = d.models.first(where: { $0.id == job.plan?.model.id }), !boxes.isEmpty {
                    let states = model.supports(ImageProfile.SupportsKey.scores)?.boolValue ?? true
                    try check(states == !scores.isEmpty, "\(what): \(model.id) \(states ? "gives scores (supports.scores)" : "says scores: false"), but its boxes \(scores.isEmpty ? "have none" : "carry them")")
                }
                if let count {
                    try check(job.result?.effective[ImageProfile.Param.count]?.intValue == count, "\(what): effective.count isn't the \(count) asked for")
                }
                let warned = job.warnings.contains { $0.code == ImageProfile.WarningCode.nothingFound }
                try check(warned == boxes.isEmpty, boxes.isEmpty ? "\(what): an empty list without the nothing_found warning"
                          : "\(what): nothing_found beside \(boxes.count) boxes")
                notes.append("\(what): \(boxes.count)")
            }
            return Note("boxes returned: " + notes.joined(separator: "; ") + ".")
        },
        ConformanceTest("IMAGE-018", "locate finds the one obvious thing: the best box for a red ball on white overlaps the ball's by at least half",
                        spec: "Image §3.4", applies: offers(ImageProfile.locate)) { p in
            let d = p.descriptor(ImageProfile.locate)!
            var notes: [String] = []
            // The offer the engine chooses, then each other offer a client may name.
            for model in [nil] + d.models.filter({ $0.namedOnly != true }).map({ Optional($0.id) }) {
                var request = locateRequest(p, d, Fixtures.ball(), prompt: "the red ball")
                request.model = model ?? request.model
                let job = try await p.succeed(request)
                let boxes = try await located(p, job)
                await p.confirm(job)
                let ran = job.plan?.model.id ?? model ?? "the default"
                guard let best = boxes.first else { throw Failure("\(ran) found nothing in a picture of one red ball on white") }
                let overlap = best.box.overlap(Fixtures.ballBox)
                try check(overlap >= 0.5, "\(ran)'s best box \(best.json) overlaps the ball's \(Fixtures.ballBox.json) by \(String(format: "%.2f", overlap)) (IoU), under 0.5")
                let line = "\(ran): IoU \(String(format: "%.2f", overlap))"
                if !notes.contains(line) { notes.append(line) }
            }
            return Note(notes.joined(separator: "; ") + ".")
        },
        ConformanceTest("IMAGE-019", "locate refuses a request without a prompt (400), and a count above the descriptor's maximum or a named offer's max_count (422 out_of_limits)",
                        spec: "Image §3.4, Base §6.4", applies: offers(ImageProfile.locate)) { p in
            let d = p.descriptor(ImageProfile.locate)!
            var request = locateRequest(p, d, Fixtures.ball(), prompt: "the red ball")
            var without = request
            without.inputs?[ImageProfile.Input.prompt] = nil
            try expect(try await p.wire.json("POST", "jobs", without), 400, code: "invalid_request", "locate without a prompt", schemas: p.schemas)
            var skipped: [String] = []
            guard let countSchema = d.params["properties"]?[ImageProfile.Param.count] else { return Note("locate declares no count.") }
            if let most = countSchema["maximum"]?.intValue {
                request.params = [ImageProfile.Param.count: .number(Double(most + 1))]
                try expect(try await p.wire.json("POST", "jobs", request), 422, code: "out_of_limits", "count \(most + 1), above the maximum \(most)", schemas: p.schemas)
            } else {
                skipped.append("locate declares no count maximum")
            }
            let most = countSchema["maximum"]?.intValue ?? 64
            if let m = d.models.first(where: { ($0.limits?.maxCount ?? .max) < most }), let own = m.limits?.maxCount {
                request.model = m.id
                request.params = [ImageProfile.Param.count: .number(Double(own + 1))]
                try expect(try await p.wire.json("POST", "jobs", request), 422, code: "out_of_limits",
                           "count \(own + 1) to \(m.id), whose max_count is \(own)", schemas: p.schemas)
            } else {
                skipped.append("no offer has a max_count under the descriptor's")
            }
            return skipped.isEmpty ? nil : Note(skipped.joined(separator: "; ") + ".")
        },
        ConformanceTest("IMAGE-020", "matte with a subject covers that subject alone: a box or points on one of two balls leaves the other out of the mask and the extract; effective.subject says what ran",
                        spec: "Image §3.3", applies: takesSubject) { p in
            let d = p.descriptor(ImageProfile.matte)!
            let declared = d.params["properties"]?[ImageProfile.Param.outputs] != nil
            var ran: [String] = []
            for m in d.models where m.namedOnly != true {
                for form in subjectForms(m) {
                    let subject: ImageSubject = form == "box" ? .box(Fixtures.leftBallBox) : .points([Fixtures.leftBallPoint, Fixtures.rightBallPoint])
                    var request = withImage(p, d, Fixtures.twoBalls())
                    request.model = m.id
                    var params: [String: JSONValue] = [ImageProfile.Param.subject: subject.json]
                    if declared { params[ImageProfile.Param.outputs] = ["mask", "extract"] }
                    request.params = (request.params ?? [:]).merging(params) { $1 }
                    let job = try await p.succeed(request)
                    for output in job.result?.outputs ?? [] {
                        let image = try DecodedImage(try await p.output(job, output.index).1)
                        try check(image.width == 256 && image.height == 128, "\(m.id), \(form): \(output.name) is \(image.width)×\(image.height), not 256×128")
                        // A mask's level is its grey; an extract's is its alpha.
                        let channel = output.kind == .mask ? 0 : 3
                        let kept = image.mean(channel: channel, in: Fixtures.leftBallCore), other = image.mean(channel: channel, in: Fixtures.rightBallCore)
                        try check(kept >= 128, "\(m.id), \(form): the \(output.name) doesn't cover the subject (\(Int(kept))/255 over the left ball)")
                        try check(other <= 12, "\(m.id), \(form): the \(output.name) covers the other ball (\(Int(other))/255 over it); a subject keeps the one")
                    }
                    try check(ImageSubject(job.result?.effective[ImageProfile.Param.subject]) == subject,
                              "\(m.id), \(form): effective.subject isn't the subject sent: \(job.result?.effective[ImageProfile.Param.subject].map { "\($0)" } ?? "missing")")
                    try check(!job.warnings.contains { $0.code == ImageProfile.WarningCode.nothingFound }, "\(m.id), \(form): nothing_found beside a covered subject")
                    await p.confirm(job)
                    ran.append("\(m.id) \(form)")
                }
            }
            try check(!ran.isEmpty, "no offer a client may name without it being named_only takes a subject")
            return Note("ran: " + ran.joined(separator: ", ") + ".")
        },
        ConformanceTest("IMAGE-021", "matte's subject is checked: both forms, an empty one, a box outside the image or without area, and points without an include are 400; a form the offer doesn't list is 422",
                        spec: "Image §3.3, Base §6.4", applies: takesSubject) { p in
            let d = p.descriptor(ImageProfile.matte)!
            let taker = d.models.first { !subjectForms($0).isEmpty }!
            var request = withImage(p, d, Fixtures.twoBalls())
            request.model = taker.id
            let box = Fixtures.leftBallBox.json, point = Fixtures.leftBallPoint.json
            let malformed: [(String, JSONValue)] = [
                ("a box and points", ["box": box, "points": [point]]),
                ("an empty subject", [:]),
                ("a box past the right edge", ["box": ["x": 0.8, "y": 0.1, "width": 0.4, "height": 0.5]]),
                ("a box without area", ["box": ["x": 0.2, "y": 0.2, "width": 0, "height": 0.5]]),
                ("a box missing its height", ["box": ["x": 0.2, "y": 0.2, "width": 0.3]]),
                ("points with no include", ["points": [Fixtures.rightBallPoint.json]]),
                ("a point outside the image", ["points": [["x": 1.2, "y": 0.5, "label": "include"]]]),
                ("no points", ["points": []]),
            ]
            for (what, subject) in malformed {
                request.params = [ImageProfile.Param.subject: subject]
                try expect(try await p.wire.json("POST", "jobs", request), 400, code: "invalid_request", "a subject with \(what)", schemas: p.schemas)
            }
            // A form an offer doesn't list, to that offer.
            for form in ImageProfile.subjectForms {
                guard let m = d.models.first(where: { !subjectForms($0).contains(form) }) else { continue }
                request.model = m.id
                request.params = [ImageProfile.Param.subject: form == "box" ? ["box": box] : ["points": [point]]]
                let reply = try await p.wire.json("POST", "jobs", request)
                if reply.status == 201, let job = try? reply.decode(Job.self) { _ = try? await p.wire.send("DELETE", "jobs/\(job.id)") }
                try expect(reply, 422, code: "unsupported_parameter", "a subject \(form) to \(m.id), which lists \(subjectForms(m))", schemas: p.schemas)
                return nil
            }
            return Note("every matte offer takes both forms, so the gate's refusal wasn't sent.")
        },
        ConformanceTest("IMAGE-022", "fill and extend: every offer says whether it uses the prompt (supports.prompt); one that doesn't still runs a prompted job, and warns prompt_ignored",
                        spec: "Image §2.1, §4", applies: { p in
                            ["image.fill", "image.extend"].contains { op in p.descriptor(op)?.inputs.contains { $0.name == "prompt" } == true } ? nil
                                : "neither fill nor extend is offered with a prompt"
                        }) { p in
            var ran: [String] = []
            for op in ["image.fill", "image.extend"] {
                guard let d = p.descriptor(op), d.inputs.contains(where: { $0.name == "prompt" }) else { continue }
                for m in d.models {
                    try check(m.supports(ImageProfile.SupportsKey.prompt)?.boolValue != nil,
                              "\(op): \(m.id) doesn't say whether it uses the prompt (supports.prompt)")
                }
                // One offer that doesn't use the prompt, named, with a prompt: it runs and says so.
                guard let plain = d.models.first(where: { $0.supports(ImageProfile.SupportsKey.prompt)?.boolValue == false }),
                      var request = p.minimalRequest(d) else { continue }
                request.inputs?["prompt"] = .text("a small red ball")
                request.model = plain.id
                if !plain.qualityTiers.contains(.standard), let tier = plain.qualityTiers.first { request.params = ["quality": .string(tier.rawValue)] }
                let job = try await p.succeed(request)
                try check(job.warnings.contains { $0.code == ImageProfile.WarningCode.promptIgnored },
                          "\(op): \(plain.id) says it doesn't use the prompt, and ran a prompted job without warning prompt_ignored")
                await p.confirm(job)
                ran.append("\(op) \(plain.id)")
            }
            return ran.isEmpty ? Note("Every offer uses the prompt: no prompted job was run.") : Note("ran: " + ran.joined(separator: ", ") + ".")
        },
        ConformanceTest("IMAGE-023", "describe with a question returns the answer as text, and json exactly when the reply is a JSON object or array; without one, the caption; an empty question is 400 and a question to an offer without supports.question is 422",
                        spec: "Image §3.5, §2.1", applies: { p in
                            p.descriptor(ImageProfile.describe)?.inputs.contains { $0.name == ImageProfile.Input.question } == true ? nil
                                : "image.describe isn't offered with a question"
                        }) { p in
            let d = p.descriptor(ImageProfile.describe)!
            let answering = d.models.filter { $0.supports(ImageProfile.SupportsKey.question)?.boolValue == true }
            try check(!answering.isEmpty, "image.describe lists a question input, and no offer states supports.question: true")
            let question = "What is in this picture? Reply with JSON only, no other text: {\"subject\": \"what it shows\", \"colour\": \"its main colour\"}"
            var ran: [String] = []
            for m in answering {
                var request = withImage(p, d, Fixtures.ball())
                request.inputs?[ImageProfile.Input.question] = .text(question)
                request.model = m.id
                if !m.qualityTiers.contains(.standard), let tier = m.qualityTiers.first, d.params["properties"]?["quality"] != nil {
                    request.params = (request.params ?? [:]).merging(["quality": .string(tier.rawValue)]) { $1 }
                }
                let job = try await p.succeed(request)
                let value = try await described(p, job)
                guard case .string(let answer)? = value["answer"] else { throw Failure("\(m.id): a question got no answer: \(value)") }
                try check(!answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(m.id): the answer is empty")
                for key in ["caption", "alt_text", "tags"] {
                    try check(value[key] == nil, "\(m.id): an answer carries \(key); the caption's fields are absent beside a question")
                }
                let parsed = ImageProfile.describeJSON(answer)
                try check(value["json"] == parsed, parsed == nil
                          ? "\(m.id): json is present, and the answer isn't a JSON object or array: \(answer.prefix(120))"
                          : "\(m.id): the answer is JSON, and json is \(value["json"].map { "\($0)" } ?? "missing") rather than it")
                await p.confirm(job)
                ran.append(m.id + (parsed == nil ? " (text)" : " (json)"))
            }
            // Without a question nothing changes: the caption.
            if let request = p.minimalRequest(d) {
                let job = try await p.succeed(request)
                let value = try await described(p, job)
                try check(value["caption"] != nil && value["answer"] == nil, "without a question, describe didn't return the caption: \(value)")
                await p.confirm(job)
            }
            var refused: [String] = []
            var request = withImage(p, d, Fixtures.ball())
            request.model = answering[0].id
            request.inputs?[ImageProfile.Input.question] = .text("  ")
            try expect(try await p.wire.json("POST", "jobs", request), 400, code: "invalid_request", "an empty question", schemas: p.schemas)
            refused.append("an empty question (400)")
            if let captioner = d.models.first(where: { $0.supports(ImageProfile.SupportsKey.question)?.boolValue != true }) {
                request.model = captioner.id
                request.inputs?[ImageProfile.Input.question] = .text(question)
                let reply = try await p.wire.json("POST", "jobs", request)
                if reply.status == 201, let job = try? reply.decode(Job.self) { _ = try? await p.wire.send("DELETE", "jobs/\(job.id)") }
                try expect(reply, 422, code: "unsupported_parameter", "a question to \(captioner.id), which doesn't state supports.question", schemas: p.schemas)
                refused.append("a question to \(captioner.id) (422)")
            }
            return Note("answered: " + ran.joined(separator: ", ") + "; refused: " + refused.joined(separator: ", ") + ".")
        },
    ]

    /// An Image operation that takes a seed and that the suite can drive, with its minimal request (IMAGE-007).
    static func seeded(_ p: Probe) -> (Descriptor, JobRequest)? {
        for d in p.operations where d.profile == ImageProfile.id && d.params["properties"]?["seed"] != nil {
            if let request = p.minimalRequest(d) { return (d, request) }
        }
        return nil
    }

    /// A locate request for a picture and what to find in it (Image §3.4).
    static func locateRequest(_ p: Probe, _ d: Descriptor, _ image: Data, prompt: String) -> JobRequest {
        var request = withImage(p, d, image)
        request.inputs?[ImageProfile.Input.prompt] = .text(prompt)
        return request
    }

    /// A locate job's `boxes`: one data output of that name, matching the vocabulary's `boxes`.
    static func located(_ p: Probe, _ job: Job) async throws -> [LocatedBox] {
        guard let output = job.result?.outputs.first(where: { $0.name == ImageProfile.Output.boxes }) else {
            throw Failure("no output named boxes (outputs: \(job.result?.outputs.map(\.name) ?? []))")
        }
        try check(output.kind == .data, "boxes is \(output.kind.rawValue), not data")
        let value: JSONValue
        if let inline = output.value { value = inline } else {
            value = try MESJSON.decoder.decode(JSONValue.self, from: try await p.output(job, output.index).1)
        }
        try p.schemas.require(value, "profiles/image/vocabulary.schema.json#/$defs/boxes", "boxes")
        guard let boxes = LocatedBox.list(value) else { throw Failure("boxes isn't a list of boxes: \(value)") }
        return boxes
    }

    /// A describe job's `description`: one data output of that name, an object matching the vocabulary's `description`.
    static func described(_ p: Probe, _ job: Job) async throws -> [String: JSONValue] {
        guard let output = job.result?.outputs.first(where: { $0.name == ImageProfile.Output.description }) else {
            throw Failure("no output named description (outputs: \(job.result?.outputs.map(\.name) ?? []))")
        }
        try check(output.kind == .data, "description is \(output.kind.rawValue), not data")
        let value: JSONValue
        if let inline = output.value { value = inline } else {
            value = try MESJSON.decoder.decode(JSONValue.self, from: try await p.output(job, output.index).1)
        }
        try p.schemas.require(value, "profiles/image/vocabulary.schema.json#/$defs/description", "description")
        guard case .object(let object) = value else { throw Failure("description isn't an object: \(value)") }
        return object
    }

    /// The forms of subject an offer of matte takes (`supports.subject`, Image §3.3).
    static func subjectForms(_ m: ModelOffer) -> [String] {
        m.supports(ImageProfile.SupportsKey.subject)?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// Applies when matte takes a `subject` and an offer lists a form of it.
    static let takesSubject: @Sendable (Probe) -> String? = { p in
        guard let d = p.descriptor(ImageProfile.matte) else { return "the engine doesn't offer image.matte" }
        guard d.params["properties"]?[ImageProfile.Param.subject] != nil, d.models.contains(where: { !subjectForms($0).isEmpty }) else {
            return "image.matte takes no subject (no offer has supports.subject)"
        }
        return nil
    }

    /// A decompose request with just the image (no plan), so the engine chooses or follows `layer_count`, at `draft`
    /// where offered: decompose models are slow, and a conformance probe needs the shape of the result, not its finish.
    static func decomposeRequest(_ p: Probe, _ d: Descriptor) -> JobRequest {
        var request = withImage(p, d, Fixtures.png(width: 72, height: 40))
        request.inputs?["prompt"] = nil
        request.params = draft(d)
        return request
    }

    /// `quality: draft` when the descriptor offers that tier and takes `quality`, else no params.
    static func draft(_ d: Descriptor) -> [String: JSONValue]? {
        guard d.qualityTiers.contains(.draft), d.params["properties"]?[ImageProfile.Param.quality] != nil else { return nil }
        return [ImageProfile.Param.quality: .string(QualityTier.draft.rawValue)]
    }

    /// Whether decompose offers `composite`: an output, and allowed by its `outputs` parameter (Image §3.2).
    static func offersComposite(_ d: Descriptor) -> Bool {
        guard d.outputs.contains(where: { $0.name == "composite" }),
              let outputs = d.params["properties"]?[ImageProfile.Param.outputs] else { return false }
        return outputs["items"]?["enum"]?.arrayValue?.contains(.string("composite")) ?? true
    }

    /// Straight-alpha "over", back to front (the last layer first), in the premultiplied RGBA that DecodedImage holds.
    static func recompose(_ layers: [DecodedImage]) -> [UInt8] {
        var out = [Double](repeating: 0, count: layers[0].rgba.count)
        for layer in layers.reversed() {
            for i in stride(from: 0, to: out.count, by: 4) {
                let keep = 1 - Double(layer.rgba[i + 3]) / 255
                for c in 0..<4 { out[i + c] = Double(layer.rgba[i + c]) + out[i + c] * keep }
            }
        }
        return out.map { UInt8(min(255, max(0, $0.rounded()))) }
    }

    static func meanAbsoluteError(_ a: [UInt8], _ b: [UInt8]) -> Double {
        zip(a, b).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(max(1, min(a.count, b.count)))
    }

    /// An operation the suite can drive that declares `prompt_enhance` with `off`, and its text input.
    static func enhanceable(_ p: Probe) -> (Descriptor, JobRequest, String)? {
        for d in p.operations where d.profile == ImageProfile.id {
            guard let modes = d.params["properties"]?[ImageProfile.Param.promptEnhance]?["enum"]?.arrayValue?.compactMap(\.stringValue),
                  modes.contains("off"), let request = p.minimalRequest(d),
                  let input = ["prompt", "instruction"].first(where: { name in d.inputs.contains { $0.name == name && $0.kind == .text } })
            else { continue }
            return (d, request, input)
        }
        return nil
    }

    /// An `ic` adapter on generate or edit whose slots the suite can leave one short: the operation, a minimal request,
    /// the offer, the adapter, the input its slots fill and how many required slots it has.
    static func slotted(_ p: Probe) -> (Descriptor, JobRequest, ModelOffer, AdapterOffer, String, Int)? {
        for d in p.operations where d.profile == ImageProfile.id {
            guard let input = ImageProfile.operations.operations[d.operation]?.adapterInput,
                  let spec = d.inputs.first(where: { $0.name == input }), let request = p.minimalRequest(d) else { continue }
            let floor = spec.required ? max(1, spec.min ?? 1) : (spec.min ?? 0)
            for m in d.models {
                for a in m.adapters ?? [] where a.kind == .ic && a.requiredSlots - 1 >= floor && a.requiredSlots <= (spec.max ?? .max) {
                    return (d, request, m, a, input, a.requiredSlots)
                }
            }
        }
        return nil
    }

    /// An Image operation whose `output` narrows the vocabulary, and a value it leaves out: bit depth 16, else a media type.
    static func unofferedOutput(_ p: Probe) -> (Descriptor, JSONValue)? {
        let mediaTypes = ["image/png", "image/jpeg", "image/heic", "image/webp", "image/tiff"]
        for d in p.operations where d.profile == ImageProfile.id && p.minimalRequest(d) != nil {
            guard let output = d.params["properties"]?["output"]?["properties"] else { continue }
            if let depths = output["bit_depth"]?["enum"]?.arrayValue?.compactMap(\.intValue), !depths.contains(16) {
                return (d, ["bit_depth": 16])
            }
            if let offered = output["media_type"]?["enum"]?.arrayValue?.compactMap(\.stringValue),
               let missing = mediaTypes.first(where: { !offered.contains($0) }) {
                return (d, ["media_type": .string(missing)])
            }
        }
        return nil
    }

    static func offers(contentsOf ops: [String]) -> @Sendable (Probe) -> String? {
        { p in ops.contains { p.descriptor($0) != nil } ? nil : "the engine offers no Image operations" }
    }
}

/// The whole catalogue, in run order. BASE-090 runs last: it revokes the suite's pairing.
public enum Catalogue {
    public static let version = "0.1"

    public static var all: [ConformanceTest] {
        let base = BaseTests.all + BaseTests.supports + BaseTests.assets + BaseTests.streaming
        return base.filter { $0.id != "BASE-090" } + ImageTests.all + AudioTests.all + VideoTests.all + MeshTests.all + MotionTests.all + base.filter { $0.id == "BASE-090" }
    }

    /// The catalogue as Markdown (docs/CONFORMANCE.md): engine tests, then client tests.
    public static var markdown: String {
        var lines = ["## Engine tests", "", "| Test | Checks | Spec |", "|---|---|---|"]
        for t in all.sorted(by: { $0.id < $1.id }) { lines.append("| \(t.id) | \(t.title) | \(t.spec) |") }
        lines += ["", "## Client tests", "",
                  "Each runs against a scenario-mode mock engine; the scenario is what the engine does to the client.", "",
                  "| Test | Checks | Spec | Scenario |", "|---|---|---|---|", ClientChecks.markdown]
        return lines.joined(separator: "\n") + "\n"
    }
}
