# RFC 0010: Where something is in a picture (`image.locate`)

| | |
|---|---|
| **Status** | Accepted (2026-11-15) |
| **Affects** | Image 0.1 (§1, §2, §2.1, §3, new §3.4, §4, §5); `schemas/v0/profiles/image/` (`operations.json`, `vocabulary.schema.json`, new `supports.schema.json`) |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0291 (task AB-T-0483), asked by mlx-3d in AB-A-0279. HairDeck's `mesh.generate_part` needs the head's box as `subject_box`, and the client supplies it (AB-D-0227). A client's question to `image.describe` is 422 (AB-R-0851). mlx-3d's spike of Open Vision Banana 4B matched SAM 3's hair and face boxes at a median IoU of 0.93 and 0.90 (AB-R-0862) |
| **Decision** | The operator, 2026-11-15: MES gets the operation. The shape is settled by mlx-apps, as the spec's owner, on AB-A-0291. Landed in MESKit v0.15.0 (see [Decision](#decision)) |

## Problem

A client can't ask an engine where something is.

- `image.describe` takes an image and a language and returns `{caption, alt_text, tags}`. It has no question to
  answer, and a client that sends one gets 422.
- `image.segment` takes a prompt and returns masks. A mask is not a place a client can pass to another operation,
  and deriving a box from a mask is the client's work on a file it has to download and decode.
- `mesh.generate_part` needs `subject_box`, the head's box in the picture, for HairDeck (Mesh §3.3). Today the
  user drags it in Item Studio. A proposed box would save that step, and the user could still correct it.

A free question on `image.describe` was considered and declined: it would make describe's output whatever a model
chose to say.

## Proposal

### Image §3: a sixteenth operation

| Operation | Inputs | Parameters (vocabulary) | Outputs | Required behaviour |
|---|---|---|---|---|
| `image.locate` | `image` (image, required, 1); `prompt` (text, required) | `count`, `seed` | `boxes` (data) | Where the things the prompt names are, best first; an empty list when there are none (§3.4) |

It joins Image 0.1, as `image.decompose` did (RFC 0004): the profile is a draft, and the addition changes nothing for
the fifteen operations it has.

**Inputs.** `image`, as every Image operation takes one (§1.1 to §1.4). `prompt` is what to find, in a person's
words: "the character's head including the hair", "every window". It is required: without it there is nothing to
look for, and the request is 400 `invalid_request`. An offer's `notes` say which languages and kinds of things its
model understands.

**Parameters.**

| Name | Type | Meaning |
|---|---|---|
| `count` | integer, 1 – 64 | The most boxes to return. Default 1. The descriptor narrows the maximum to what its offers allow; an offer states its own with `limits.max_count` |
| `seed` | integer | As §2, where the model is seeded. An offer whose result doesn't depend on one states `supports.seed: false` (Base §6.4) |

There is no `quality`, no `prompt_enhance` and no `output`: the result is a few numbers.

**The output.** `boxes` is one `data` output. Its value is a list, best first:

```json
[
  { "x": 0.31, "y": 0.04, "width": 0.38, "height": 0.33, "label": "the character's head including the hair", "score": 0.94 }
]
```

- `x`, `y`, `width`, `height`: a box in shares of the upright image from its top-left corner, each 0 to 1, with
  `width` and `height` above 0 and `x + width` and `y + height` at most 1. This is what `image.segment`'s points and
  Mesh's `subject_box` already use; Image §1.11 now says it once for all of them.
- `label`: what the box holds, in the prompt's words, where the model says which of several things it found.
  Optional. A model asked for "the eyes and the mouth" can say which box is which.
- `score`: the model's confidence, 0 to 1. Every box has one, unless the offer states `supports.scores: false`, and
  then none has.
- The list is in descending `score`; without scores, in the model's own order, most likely first.
- It has at most `count` boxes.

The value is a list, not an object holding one, as Gaea proposed: a client reads `outputs[0].value[0]`. What ran is
in `effective`, where every operation reports it.

**Nothing found is a success.** The job succeeds with an empty list and the warning `nothing_found`
(`param: "prompt"`). A client asking "is there a head here?" gets an answer, not an error to interpret. An engine
MUST NOT return a box it doesn't believe in to avoid an empty list.

**`effective.count`** is the count that applied.

### Image §1.11: boxes and points

A new convention, stating what three operations already do: a place in an image is given in shares of the upright
image from its top-left corner. A box is `{x, y, width, height}`; a point is `{x, y, label}` with `label` `include`
or `exclude`. A box or point a request sends that is malformed or outside the image is 400 `invalid_request`.

### Image §2.1: what each offer supports

| Key | Operations | Type | Absent | Class |
|---|---|---|---|---|
| `scores` | `locate` | boolean | `true` | Fact: every box carries a `score`. `false`: none does |

Several boxes need no key: `limits.max_count` (a Base limit field) says how many an offer returns, and a model that
points at one thing states `max_count: 1`. A `count` above a named offer's is 422 `out_of_limits`; with no model
named the engine chooses an offer that allows it (Base §6.4 rule 2).

`supports.schema.json` is new for Image: it types the profile's keys (`negative_prompt`, `composite`, `subject`,
`scores`) and Base's, in one definition for every Image offer.

### Image §4: a warning

| Code | When |
|---|---|
| `nothing_found` | `locate` found nothing for the prompt (or `matte`'s `subject` selected nothing, RFC 0011). The result is empty, and the job succeeded |

### Schemas

- `operations.json`: `image.locate`, with `vocabulary_defs: {count: locate_count}`.
- `vocabulary.schema.json`: `box`, `locate_count`, `located_box`, `boxes` (the output's `value_schema`).
- `supports.schema.json` (new): `offer_supports`.

### MESKit

- MESCore: `LocatedBox` (`init?(JSONValue?)`, `list`, `json`, `served(_:count:)`), `JobResult.boxes`,
  `SubjectBox.overlap`, `.clipped`, `.contains`; `ImageProfile.locate`, `Output.boxes`, `SupportsKey.scores`,
  `WarningCode.nothingFound`.
- MESEngineCore: `ImageProfileRules.requirements` holds `count` to an offer's `max_count`;
  `ImageProfileRules.finish`, which the kit runs on every `image.locate` result. An engine returns the boxes its
  model gave; the kit keeps each inside the image, drops one with no area, puts the list in descending score, cuts
  it to `count`, and warns `nothing_found` when it is empty. A value that isn't a list of boxes is the engine's
  error.
- `mes-mock-engine`: `mock` (a box around each shape that stands out from the border's colour, largest first, up to
  eight) and `mock-pointer` (one box, no score, no seed).

## Compatibility

Additive. Engines that don't offer the operation are unchanged, and no existing operation changes. Clients that read
`ImageProfile.operations` see a sixteenth operation.

## Conformance

- **IMAGE-017**: `boxes` is a list matching the vocabulary; every box is inside the image with some area; at most
  `count`; in descending score; scores on every box or, with `supports.scores: false`, on none; `effective.count`;
  an empty list exactly when `nothing_found` is warned, the job succeeding either way. Run on two balls, on two balls
  with `count: 1`, and on a plain white picture.
- **IMAGE-018**: a red ball on white, 256 × 256, whose box is `{0.15, 0.15, 0.7, 0.7}`. For the offer the engine
  chooses and each one a client may name, the best box overlaps the ball's by at least 0.5 (intersection over
  union). An empty list fails: a model that locates by prompt finds a red ball on white.
- **IMAGE-019**: no `prompt` is 400; a `count` above the descriptor's maximum, or a named offer's `max_count`, is 422
  `out_of_limits`.

## Who serves it

Nothing in the fleet yet. Open Vision Banana 4B (a FLUX.2 Klein Base fine-tune for perception) is the candidate, and
needs an MLX port by mlx-image. Gaea's `gaea-plugin-demo` can carry a stand-in, as it does for
`mesh.generate_part`, so the suite runs against Gaea without weights. mlx-3d's twelve pictures with reference boxes
(`mlxengine-3d/WIP/mlx-hairdeck-swift/Fixtures/p4b/*_box.json`) are the yardstick for a real model.

## Alternatives considered

- **A question on `image.describe`.** Declined by the operator: describe's output would be whatever the model said.
- **Boxes from `image.segment`.** A mask output can't carry a box, and a client that wants a place shouldn't have to
  download and decode a PNG.
- **Pixels.** The engine turns the picture upright and may convert it (§1.4), so pixels of which file? Shares are
  what the other operations use.
- **`{x0, y0, x1, y1}` corners.** One box shape in the specification is worth more than the shorter arithmetic.
- **`{boxes: […]}` as the value.** A second name for the output's own name. What ran belongs in `effective`.
- **A failure when nothing is found.** A client would have to tell "not there" from "the engine broke" by an error
  code, and a client asking whether something is there is asking a question with two good answers.
- **`supports.multiple` for several boxes.** `limits.max_count` exists and says more.
- **Required `label` and `score`.** A model that points at one thing has neither to give. Requiring them would have
  engines invent a 1.0.
- **`threshold`, a minimum score.** A client can filter the list it gets. A threshold's meaning differs per model.
- **Points and masks beside the boxes.** `image.segment` takes a box's centre as a point, and `image.matte` takes
  the box itself (RFC 0011).

## Decision

Accepted on 2026-11-15: the operator decided MES gets the operation (AB-T-0483), and mlx-apps settled the shape on
AB-A-0291. Landed in MESKit v0.15.0 with RFC 0011.

Where this differs from the shape AB-A-0291 proposed:
- `label` and `score` are optional members, and `supports.scores: false` says an offer gives no scores.
- Several boxes are a limit (`max_count`), not a `supports` key.
- `count` is 1 to 64 for this operation (the vocabulary's is 1 to 8).
- The kit, not each engine, clips, orders and cuts the list, and adds `nothing_found`.
- Image gains §1.11 and a `supports.schema.json`.

Still open on other sides: Gaea serves it (a GaeaEngine route and the demo's stand-in) and reports on AB-A-0291;
a model needs a port (mlx-image). Neither changes this RFC.
