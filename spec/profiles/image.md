# Media Engine Specification — Image profile

| | |
|---|---|
| **Profile** | `image` |
| **Version** | 0.1 (draft) |
| **Requires** | [Base](../base.md) 0.1 |
| **Schemas** | [`schemas/v0/profiles/image/`](../../schemas/v0/profiles/image/) |

The Image profile defines sixteen operations on still images, the parameter vocabulary they share, and the
conventions every image engine follows. An engine implementing this profile MAY offer any subset of the
operations. For each operation it offers, it MUST honour that operation's required inputs, outputs and behaviour.

## 1. Conventions

1. **Media types.** Engines MUST accept `image/png` and `image/jpeg` inputs, and SHOULD accept `image/heic`,
   `image/webp` and `image/tiff`. Outputs default to `image/png`.
2. **Output format.** Clients MAY request another format with the `output` parameter:
   `{media_type, bit_depth: 8|16}`. An engine that can't honour it MUST refuse with 422 `unsupported_parameter`.
3. **Colour.** The working space is **sRGB**. Inputs with another embedded profile are converted, with the warning
   `color_converted`, and outputs are tagged sRGB.
4. **Orientation.** EXIF orientation MUST be applied before processing. Outputs are upright and carry no rotation
   flag.
5. **Alpha.** Alpha is **straight** (not premultiplied).
   - Operations that don't change transparency preserve it.
   - When a model can't carry alpha, the engine re-applies the input's alpha channel and warns `alpha_reapplied`.
   - `image.decompose` returns every layer with straight alpha (§3.2).
6. **Masks.** A mask is an 8-bit greyscale PNG the same size as its image.
   - **White (255) means change, black (0) means keep,** and values in between blend.
   - An engine MAY resample a mask of another size, with the warning `mask_resampled`.
   - Masks from `image.matte` and `image.segment` follow the same convention, so they can be fed straight back into
     `fill` or `erase`.
7. **Untouched pixels stay untouched.** For `fill` and `erase`, pixels where the mask is black MUST equal the input
   exactly in the output. Engines composite the model's result over the original.
8. **Size defaults.** Operations that take an image produce their output at the input's size, except where stated
   (`upscale`, `extend`).
9. **Prompt enhancement.** Some models work best when a short prompt is rewritten into the detailed caption they were
   trained on, and an engine may do that rewrite before the model runs. An engine that may rewrite an operation's
   `prompt` or `instruction`:
   - MUST declare `prompt_enhance` (§2) on that operation, so a client can always have its text used as typed;
   - MUST warn `prompt_rewritten`, with `param` naming the input, whenever the model received other text;
   - SHOULD report the text the model received as `effective.prompt` or `effective.instruction`. An enhancer built into
     a model may not hand it back;
   - MUST list a separate model that did the rewrite in `provenance.helpers`, with the role `prompt_enhance`
     (Base §10.1);
   - reports the mode that applied as `effective.prompt_enhance`.

   It warns `prompt_enhance_ignored` when it can't honour the requested mode (no enhancer for the model, or one built
   into the model that can't be switched), and `prompt_enhance_failed` when an enhancement it attempted failed and the
   text went as typed. A job with a seed SHOULD reproduce its rewrite.
10. **Adapter slots.** An `ic` adapter's slots (Base §6.3) are filled from `references` for `image.generate` and from
    `images` for `image.edit`, starting with that input's first value. They're filled in the order the request lists
    its adapters, and each adapter's slots in order. A request with fewer values than its adapters' required slots is
    400 `invalid_request`.
11. **Boxes and points.** A place in an image is given in shares of the **upright** image (§1.4), from its top-left
    corner: 0 to 1 across, 0 to 1 down. They don't depend on the image's size in pixels.
    - A **box** is `{x, y, width, height}`: its top-left corner and its size. `width` and `height` are above 0, and
      `x + width` and `y + height` are at most 1.
    - A **point** is `{x, y, label}`, with `label` `include` (on the thing meant) or `exclude` (off it).
    - `image.segment`'s `points`, `image.matte`'s `subject` (§3.3), `image.locate`'s `boxes` (§3.4) and Mesh's
      `subject_box` all use this, so a box one operation returns can be sent to another as it is.
    - A box or point a request sends that isn't these numbers, has no area or lies outside the image is malformed:
      400 `invalid_request`, never `out_of_limits`.

## 2. Vocabulary

These names MUST be used in descriptors whenever the operation exposes the concept. They are defined in
[`vocabulary.schema.json`](../../schemas/v0/profiles/image/vocabulary.schema.json).

| Name | Type | Meaning |
|---|---|---|
| `prompt` | string, ≤ 4000 characters | What to make, or what to put in the masked region |
| `negative_prompt` | string | What to avoid. Engines whose models can't use one omit it from the descriptor. |
| `seed` | integer, 0 – 2⁵³−1 | Repeatability. If absent, the engine picks one and reports it in `effective.seed`. |
| `quality` | `draft` · `standard` · `best` | Speed versus fidelity. The engine maps it to models, steps and guidance. Default `standard`. |
| `size` | `{width, height}` in pixels | The output size. The engine may snap to a model's grid, with the warning `size_snapped`. |
| `aspect` | string `W:H`, e.g. `16:9` | Alternative to `size`, combined with `megapixels` |
| `megapixels` | number, 0.25 – 16 | The output area when `aspect` is used. Default 1. |
| `strength` | number, 0 – 1 | How far the result may depart from the input (edit, fill, relight). Default 0.75. |
| `count` | integer, 1 – 8 | How many results. Default 1; each uses `seed + i`. `locate`: the most boxes to return, 1 – 64, default 1 (§3.4). |
| `scale` | `2` or `4` | Enlargement factor |
| `content` | `photo` · `drawn` | What the image is, so engines pick the right model (e.g. anime or illustration upscalers). Default `photo`. |
| `output` | `{media_type, bit_depth}` | Output encoding (§1) |
| `prompt_enhance` | `auto` · `on` · `off` | Whether the engine may rewrite the `prompt` or `instruction` before the model sees it (§1.9). `auto` (default): as the model's makers recommend, typically for short prompts; `on`: whenever the engine has an enhancer for the model; `off`: the model receives the text as typed. |
| `target_operation` | operation id | `enhance_prompt`: the operation the prompt is for. Default `image.generate`. |
| `target_model` | model id | `enhance_prompt`: the model the prompt is for, one of the target operation's offers |
| `layer_count` | integer, 1 – 32 | `decompose`: how many layers to return, excluding `composite`. The descriptor narrows the range to what its offers allow. |
| `outputs` | array of output names | `matte`: any of `mask`, `extract` (default both). `decompose`: any of `layers`, `composite`, with `layers` required (default `["layers"]`). |
| `subject` | `{box}` or `{points}` | `matte`: the one subject to cut out (§3.3), as a box around it or as points on and off it (§1.11). One form, never both. |

`size` and `aspect` are mutually exclusive: a request with both is 400 `invalid_request`. Model-specific knobs
(guidance, steps, scheduler) are never vocabulary. Engines expose them, if at all, as extensions (Base §6.2).
Adapters, such as LoRA, are chosen with the request's `adapters` (Base §6.3).

### 2.1 What an offer supports

Model offers state what they support with `supports` and their own `limits` (Base §6.4). Image defines:

| Key | Operations | Type | Absent | Class |
|---|---|---|---|---|
| `negative_prompt` | prompted operations | boolean | `true` | Warn: `negative_prompt_ignored`. A descriptor whose every offer can't use one still omits it (§2) |
| `prompt` | `fill`, `extend` | boolean | not stated | Warn: `prompt_ignored`. `true`: the model paints what the `prompt` says. `false`: it fills from the picture alone |
| `composite` | `decompose` | boolean | `true` (the descriptor's outputs decide, as before) | Gate: an `outputs` that contains `composite` (§3.2) |
| `subject` | `matte` | array of `box` · `points` | none: the offer takes no subject | Gate: a `subject` of that form (§3.3) |
| `scores` | `locate` | boolean | `true` | Fact: every box carries a `score`. `false`: none does (§3.4) |
| `question` | `describe` | boolean | `false` | Gate: a `question` input. `true`: the model answers a free question about the picture (§3.5) |

Limit fields, on a descriptor or an offer: Base's `max_width`, `max_height`, `max_megapixels` and `max_count`, and
`max_layer_count` (`decompose`: the most layers the model returns). A `layer_count` above a named model's
`max_layer_count` is 422 `out_of_limits`; with no model named, the engine chooses an offer that allows it. `locate`'s
`count` is held to `max_count` the same way: an offer that returns one box states `max_count: 1`.

The keys' types are in [`supports.schema.json`](../../schemas/v0/profiles/image/supports.schema.json).

**Whether an offer uses the prompt** ([RFC 0012](../../rfcs/0012-what-ran.md)). `fill` and `extend` take an optional
`prompt`, and gather two kinds of model: one that paints what the prompt says, and an inpainter, which continues the
picture and has no use for words.
1. A descriptor of `fill` or `extend` that has a `prompt` input MUST state `supports.prompt` on every offer, `true`
   or `false`.
2. An offer without the key comes from an engine older than this rule. It states nothing: a client learns whether the
   prompt was used only from the job's warnings.
3. The key is a Warn key. A prompted request to an offer that states `false` runs, and warns `prompt_ignored`. With
   no model named, an engine SHOULD choose an offer that states `true` for a request that has a prompt, when the tier
   and the policy allow one. That is a preference among the offers that admit the request, not a gate: with no such
   offer the request still runs.
4. A client that needs the prompt honoured reads the offers first. When none states `true`, the engine has no model
   that paints a prompt here.
5. The key says what the model does, not what every job did. A job on an offer that states `true` can still fall back
   to another model (Base §10.1); the warning `model_fallback` and `provenance.model` say so. A fallback doesn't also
   warn `prompt_ignored`.

## 3. Operations

The required inputs, outputs and parameters of each operation are listed in
[`operations.json`](../../schemas/v0/profiles/image/operations.json), which the conformance suite reads.

| Operation | Inputs | Parameters (vocabulary) | Outputs | Required behaviour |
|---|---|---|---|---|
| `image.generate` | `prompt` (text, required); `references` (image, 0–n) | `negative_prompt`, `size` / `aspect` + `megapixels`, `quality`, `seed`, `count`, `prompt_enhance` | `images` (image, `count`) | One image per count, each with a reported seed |
| `image.edit` | `images` (image, 1–n, the first sets the size); `instruction` (text, required) | `strength`, `quality`, `seed`, `size`, `prompt_enhance` | `image` | Follows the instruction while keeping what it doesn't mention |
| `image.fill` | `image`; `mask`; `prompt` (text, optional) | `negative_prompt`, `strength`, `quality`, `seed`, `prompt_enhance` | `image` | Black-mask pixels unchanged (§1.7); with no prompt, a plausible continuation |
| `image.erase` | `image`; `mask` | `quality` | `image` | Removes what the mask covers; black-mask pixels unchanged |
| `image.extend` | `image`; `prompt` (text, optional) | `canvas`: `{left, top, right, bottom}` in pixels, or `{size, anchor}`; `quality`, `seed`, `prompt_enhance` | `image` (the new canvas) | The original pixels appear unchanged in the extended canvas |
| `image.upscale` | `image` | `scale`, `content`, `quality` | `image` | Output size = input size × `scale`, exactly |
| `image.restore` | `image` | `kind`: `general` · `denoise` · `deblur` · `faces` · `scratches`; `quality` | `image` | Same size |
| `image.relight` | `image`; `prompt` (text, optional) | `preset` (engine-defined enum), `strength`, `quality`, `seed`, `prompt_enhance` | `image` | Same size and composition |
| `image.colorize` | `image` | `quality`, `seed` | `image` | Same size |
| `image.matte` | `image` | `outputs` (§2), `subject` | `mask` (mask); `extract` (image, RGBA cut-out) | The mask follows §1.6; `extract` is the input with alpha set from the mask. With a `subject`, both cover that subject alone (§3.3) |
| `image.segment` | `image`; `prompt` (text, optional); `points` (data, optional) | `count` (masks to return) | `masks` (mask, 1–n) | At least one of `prompt` or `points`. Points are `[{x, y, label: include\|exclude}]`, normalized 0–1. |
| `image.describe` | `image`; `question` (text, optional) | `language` (BCP 47, default `en`) | `description` (data: `{caption, alt_text, tags[]}`, or with a question `{answer, json?}`) | Tags are lowercase; a question is answered as text (§3.5) |
| `image.score` | `image` | — | `score` (data: `{score, scale}`) | `score` is normalized 0–1, higher is better; `scale` names the method |
| `image.enhance_prompt` | `prompt` (text, required); `images` (image, 0–n) | `target_operation`, `target_model`, `seed` | `enhanced` (data: `{prompt, applied, size?}`) | Returns the text the target would run, without running it (§3.1) |
| `image.decompose` | `image`; `prompt` (text, optional: the layer plan) | `layer_count`, `outputs`, `quality`, `seed`, `output`, `prompt_enhance` | `layers` (image, 1–n, front-most first); `composite` (image, optional) | A stack of layers that composites back to the input (§3.2) |
| `image.locate` | `image`; `prompt` (text, required: what to find) | `count`, `seed` | `boxes` (data: `[{x, y, width, height, label?, score?}]`) | Where the things the prompt names are, best first; an empty list when there are none (§3.4) |

### 3.1 Previewing a prompt enhancement

`image.enhance_prompt` lets a client show the rewrite (§1.9), and let its user edit it, before spending a run on it.
- **Target.** `target_operation` and `target_model` say which job the prompt is for. An omitted `target_model` is the
  model the target operation would choose for a request naming none. `effective.target_model` names the model used.
- **Same enhancer.** The engine rewrites as the target would with `prompt_enhance: on`, so the preview is what that
  job would run.
- **Inputs.** `prompt` is the text to rewrite: the target's `prompt`, or its `instruction` for `image.edit`. `images`
  are the images the target job will get, for an enhancer that looks at them. An engine whose enhancer doesn't MAY
  ignore them.
- **Result.** `enhanced.prompt` is the text to send, and `applied` says whether it differs from the input. `size`,
  when present, is a size the enhancer suggests for the target job, since some models choose one from the prompt.
  Clients MAY ignore it.
- **No enhancer.** A target with no enhancer returns the prompt unchanged with `applied: false`, and the warning
  `prompt_enhance_ignored`.
- **Running it.** The client runs the target with the text (edited or not), the same `target_model` named, and
  `prompt_enhance: off`, so the model receives exactly that text.
- **Models.** The operation's model offers are the enhancers (e.g. a small text model), with their licences. A job
  with a seed SHOULD reproduce its rewrite.

### 3.2 Decomposing an image

`image.decompose` returns an image as a stack of layers that composites back to it, for layer-decomposition models
([RFC 0004](../../rfcs/0004-image-decompose.md)).
- **Order.** `layers` is front-most first, and the last layer is the background. Compositing the layers back to
  front, last to first, with straight-alpha "over" (§1.5), approximates the input. How closely is the model's quality,
  not a conformance rule (IMAGE-016 reports it).
- **Every layer** is an RGBA image with straight alpha, the same size as the input (§1.8). An engine whose model works
  at a smaller size scales the layers back up. Outputs are PNG unless the request's `output` asks for another format
  that carries alpha. A descriptor's `output` leaves out formats without alpha (`image/jpeg`), so asking for one is
  422 `unsupported_parameter` (§1.2).
- **Hidden pixels.** A layer holds its whole element, including the parts that layers in front of it cover, as far as
  the model can infer them.
- **Count.** `layer_count` is how many layers to return, excluding `composite`. With it, the engine MUST return
  exactly that many, or refuse the request. Without it, the engine chooses, from the prompt or a model default. Either
  way it reports the count in `effective.layer_count`.
  - The descriptor's `layer_count` schema states the most layers its offers allow (Base §6 rule 4). A request above
    that, or above what a named model allows (its `limits.max_layer_count`, §2.1), is 422 `out_of_limits`.
  - An engine whose model returns another number of layers fails the job with `engine_error`. It MUST NOT pad or drop
    layers to meet the count.
- **The prompt** is the layer plan, front-most first: what each layer holds ("Layer 1: the headline 'SALE'. Layer 2:
  the red badge behind it …"). It may be rough.
  - When the plan lists layers, `layers[i]` SHOULD hold its (i + 1)-th entry, so the plan is how a client names its
    layers.
  - A count the engine reads from the prompt is held to the same rules as `layer_count`: one that contradicts
    `layer_count` is 400 `invalid_request`, and one above the maximum is 422 `out_of_limits`.
  - `prompt_enhance` (§1.9) applies: an enhancer may rewrite a rough plan into a precise one by looking at the image,
    with the warning `prompt_rewritten`.
- **`composite`** is the model's own reconstruction of the whole canvas, for a model that makes one. It is a check,
  never needed to rebuild the stack.
  - An engine offers it only when a model produces it: the descriptor's `outputs` lists `composite`, and its
    `composite` output has `min: 0`.
  - A client asks for it with `outputs: ["layers", "composite"]`. `outputs` defaults to `["layers"]`.
  - An `outputs` without `layers` is 400 `invalid_request`. One the descriptor doesn't offer is 422
    `unsupported_parameter`.
- **An input with alpha.** Pixels that are transparent in the input SHOULD be transparent in every layer. An engine
  whose model can't keep them re-applies the input's alpha to each layer and warns `alpha_reapplied` (§1.5).

### 3.3 Cutting out one subject

`image.matte` cuts out whatever its model takes for the foreground. On a busy picture that can be most of the frame.
A `subject` says which one thing to cut out, by a box or by points the client already has
([RFC 0011](../../rfcs/0011-matte-subject.md)).
- **The parameter.** `subject` is `{box: {x, y, width, height}}` or `{points: [{x, y, label}]}`, in the shares of
  §1.11. A box goes around the subject, with room to spare. Points mark it: at least one `include` on it, and
  `exclude` points on what to leave out.
- **Malformed** is 400 `invalid_request` with `param: "subject"`: both forms at once, neither, another member, a box
  with no area or outside the image, a point outside the image, no points, or points with no `include`.
- **The result.** `mask` and `extract` cover the subject alone. Inside the subject the mask is the matte, soft edges
  and all; everywhere else it is black, and `extract` is transparent there. Both keep the input's size.
- **Without `subject`** nothing changes: the operation behaves as it did before the parameter existed.
- **Which offers.** An offer states the forms it takes with `supports.subject` (§2.1). A `subject` sent to an offer
  that doesn't list its form is 422 `unsupported_parameter` with `param: "subject"`, and with no model named the
  engine chooses an offer that does (Base §6.4). An engine MUST NOT run the request and ignore the subject. A
  descriptor whose offers take none omits the parameter.
- **A second model.** An engine may pick the subject out with a segmenter beside its matting model, and keep the
  matte where the segmenter's mask is. It MUST list that model in `provenance.helpers` with the role `subject`
  (Base §10.1), and its licence is under the request's policy as any helper's is.
- **`effective.subject`** is the subject used.
- **Nothing selected.** A subject that selects nothing the matte covers (a point on the background) gives a black
  mask and a transparent `extract`. The job succeeds, with the warning `nothing_found` (`param: "subject"`).
- **Words.** A subject named in words isn't part of this parameter. A client asks `image.locate` (§3.4) where the
  thing is and sends the box it gets.

### 3.4 Locating things

`image.locate` answers where something is: a picture and words in, boxes out
([RFC 0010](../../rfcs/0010-image-locate.md)). `image.describe` says what a picture shows and `image.segment` returns
masks; neither returns a place a client can pass on.
- **Inputs.** `image`, and `prompt`: what to find, in the words a person would use ("the character's head including
  the hair", "every window"). The prompt is required. An offer's `notes` say which languages and what kinds of
  things its model understands.
- **`count`** is the most boxes to return, 1 by default. The descriptor's schema states the most its offers allow, and
  an offer its own with `limits.max_count`. Above either is 422 `out_of_limits` (§2.1).
- **`boxes`** is one `data` output whose value is a list, best first:
  `[{x, y, width, height, label, score}]`.
  - `x`, `y`, `width` and `height` are a box of §1.11: inside the image, with some area.
  - `label` is what the box holds, in the prompt's words, where the model says which of several things it found.
    Optional.
  - `score` is the model's confidence, 0 to 1. Every box has one unless the offer states `supports.scores: false`,
    and then none has.
  - The list is in descending `score`. Without scores it is in the model's own order, most likely first.
  - It has at most `count` boxes.
- **Nothing found** is a success. The job succeeds with an empty list and the warning `nothing_found`
  (`param: "prompt"`). It is never a failure, and an engine MUST NOT return a box it doesn't believe in to avoid an
  empty list.
- **`effective.count`** is the count that applied. `seed` is honoured where the model is seeded; an offer whose result
  doesn't depend on one states `supports.seed: false` (Base §6.4), and a seed sent to it warns `seed_ignored`.
- **What the kit does.** An engine built on MESEngineKit returns the boxes its model gave. The kit keeps each inside
  the image, drops one with no area, orders them, cuts the list to `count` and adds `nothing_found`.
- **Using a box.** A box goes as it is into `image.matte`'s `subject.box` (§3.3) or Mesh's `subject_box`. A client
  SHOULD show it to its user before relying on it.

### 3.5 Asking about a picture

`image.describe` captions a picture, or answers a question about it
([RFC 0014](../../rfcs/0014-describe-question.md)).
- **Without a question**, `description` is `{caption, alt_text, tags, language}`: a sentence on the subject, setting
  and style, a short text for a screen reader, and lowercase keywords. The engine chooses how to ask its model.
- **`question`** is optional text: what the client wants to know, in its own words. It may ask for a format, JSON
  included: `Reply with JSON only: {"sleeve": "none, cap, short or long", …}`.
  - The question goes to the model as typed. An engine MUST NOT rewrite it (§1.9 doesn't apply). With a `language`
    other than `en` it MAY add one sentence asking for the answer in that language.
  - An empty question (whitespace only) is 400 `invalid_request` with `param: "question"`.
- **The answer.** With a question, `description` is `{answer, json?, language}`:
  - `answer` is the model's reply as text, as it came;
  - `json` is the reply parsed, present only when it is a JSON object or array by the rule below;
  - `language` is the `language` that applied;
  - `caption`, `alt_text` and `tags` are absent, and the engine adds nothing of its own.
- **The JSON rule.** Trim the reply's surrounding whitespace. When it then starts and ends with three backticks, take
  off its first line (the opening fence and any info string such as `json`) and the closing fence, and trim again. When
  what remains parses whole as a JSON object or array, that is `json`. Words before or after it, a scalar, or a reply cut
  off by the model's length cap give no `json`. The job succeeds either way, and `answer` has the reply.
- **Which offers.** An offer that answers questions states `supports.question: true` (§2.1). A question to an offer
  that doesn't is 422 `unsupported_parameter` with `param: "question"`, and with no model named the engine chooses one
  that does (Base §6.4). An engine MUST NOT run a question on a model that ignores it. A descriptor whose offers take
  none omits the input.
- **Length.** An offer's model may cap its reply. It says so in its `notes`, and a reply cut off at the cap still
  succeeds, without `json`.

**Variants and versions.** `upscale`, `restore`, `matte` and `decompose` keep an image's content, so clients such as
Pixel Agency Desktop store their results as variants (a decomposition as a layered version of its image). `generate`,
`edit`, `fill`, `extend` and `relight` change content, so their results are new images. The profile doesn't impose
this distinction; it describes it.

## 4. Warnings

The profile adds these warning codes to Base's:

| Code | When |
|---|---|
| `size_snapped` | Output size adjusted to the model's grid |
| `mask_resampled` | Mask resized to match its image |
| `color_converted` | An input was converted to sRGB |
| `alpha_reapplied` | The model dropped alpha, and the input's alpha was re-applied |
| `negative_prompt_ignored` | Only when the descriptor didn't already say the model can't use one |
| `count_reduced` | Fewer results than `count`, e.g. after a safety filter |
| `prompt_rewritten` | The model received a rewritten `prompt` or `instruction` (§1.9) |
| `prompt_enhance_ignored` | The requested `prompt_enhance` mode couldn't be honoured, or `enhance_prompt`'s target has no enhancer |
| `prompt_enhance_failed` | A prompt enhancement failed, and the text went as typed |
| `prompt_ignored` | The job has a `prompt` that its model, or the mode it ran in, doesn't use. On `fill` and `extend` the offer's `supports.prompt` says so beforehand (§2.1); an engine also raises it elsewhere, e.g. a `relight` model that only corrects exposure |
| `nothing_found` | `locate` found nothing for the prompt, or `matte`'s `subject` selected nothing. The result is empty, and the job succeeded (§3.3, §3.4) |

**Helper roles** (Base §10.1): `prompt_enhance`, a model that rewrote the prompt or instruction; `subject`, a model
that picked out `matte`'s subject (§3.3); `seam`, a model that repainted a band where `extend`'s new content meets
the original, after the job's model painted the content.

A model that fills a region because the job's model left it unusable is not a helper: it produced the output, and
Base §10.1's fallback applies.

## 5. Conformance (IMAGE-nnn)

An engine conforms to Image 0.1 for the operations it offers when:
- every offered operation's descriptor lists its required inputs and outputs (`operations.json`);
- the parameters it exposes use the vocabulary names;
- these tests pass:

| Test | Checks |
|---|---|
| IMAGE-001 | `fill` and `erase` keep black-mask pixels byte-identical |
| IMAGE-002 | `upscale` returns exactly `input size × scale` |
| IMAGE-003 | Image-input operations keep the input size, except `upscale` and `extend` |
| IMAGE-004 | `matte` masks are 8-bit grey; `extract` carries alpha |
| IMAGE-005 | EXIF orientation is applied |
| IMAGE-006 | A non-sRGB input yields `color_converted` and an sRGB output (read from a colour output: a mask carries no profile) |
| IMAGE-007 | `seed` is reported, and the same seed reproduces the result where the model is deterministic. Run on an Image operation |
| IMAGE-008 | `size` and `aspect` together → 400 |
| IMAGE-009 | Each descriptor matches the operations table: its required inputs and its outputs exist with the right kinds, and it requires no parameter outside the operation's vocabulary |
| IMAGE-010 | An output the operation doesn't offer is refused with 422 `unsupported_parameter` |
| IMAGE-011 | `enhance_prompt` returns `enhanced` data with `prompt` and `applied`, for a target model the target operation offers |
| IMAGE-012 | With `prompt_enhance: off` the text goes as typed: no `prompt_rewritten` unless `prompt_enhance_ignored` says why |
| IMAGE-013 | An `ic` adapter's required slots are counted: too few `references` or `images` is 400 |
| IMAGE-014 | `decompose` with `layer_count` n returns exactly n `layers`, each an RGBA PNG the size of the input; without it, `effective.layer_count` equals the number returned; a `composite` asked for is one image the size of the input |
| IMAGE-015 | `decompose`: `layer_count` above the descriptor's maximum is 422 `out_of_limits`; `outputs` without `layers` is 400 `invalid_request`; `composite` from a descriptor that doesn't offer it is 422 `unsupported_parameter` |
| IMAGE-016 | `decompose`'s layers, composited back to front with straight-alpha "over", are close to the input: the mean absolute error is reported, never failed |
| IMAGE-017 | `locate` returns `boxes`: each inside the image with some area, at most `count`, in descending score, with scores on every box or (`supports.scores: false`) on none; `effective.count` is the count; a list is empty exactly when `nothing_found` is warned, and the job succeeds either way |
| IMAGE-018 | `locate` finds the one obvious thing: for a red ball on white, the best box overlaps the ball's by at least half (intersection over union), for each offer |
| IMAGE-019 | `locate` without a `prompt` is 400 `invalid_request`; a `count` above the descriptor's maximum, or above a named offer's `max_count`, is 422 `out_of_limits` |
| IMAGE-020 | `matte` with a `subject`: for each offer and form it lists, a box around (or points on) one of two balls gives a `mask` and an `extract` that cover that ball and are empty over the other; `effective.subject` is the subject sent |
| IMAGE-021 | `matte`'s `subject`: both forms, neither, a box outside the image or without area, a point outside the image, no points and points without an `include` are 400 `invalid_request`; a form to an offer that doesn't list it is 422 `unsupported_parameter` |
| IMAGE-022 | `fill` and `extend` with a `prompt` input: every offer states `supports.prompt`; for one offer of each that states `false`, a prompted job named to it succeeds and warns `prompt_ignored` |
| IMAGE-023 | `describe` with a `question` input: some offer states `supports.question: true`; each such offer, named, answers a question with a non-empty `answer`, no `caption`, `alt_text` or `tags`, and `json` exactly when the JSON rule finds an object or array in the answer (§3.5); without a question the caption comes back; an empty question is 400 `invalid_request`, and a question to an offer without `supports.question` is 422 `unsupported_parameter` |

The suite's pictures (it makes them; none ship): a red ball on white, 256 × 256, whose box is
`{0.15, 0.15, 0.7, 0.7}`; two balls on white, 256 × 128, a red one on the left and a blue one on the right, each 80
pixels across; and a plain white picture.
