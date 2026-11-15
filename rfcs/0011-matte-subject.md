# RFC 0011: Cutting out one subject (`subject` on `image.matte`)

| | |
|---|---|
| **Status** | Accepted (2026-11-15) |
| **Affects** | Image 0.1 (§2, §2.1, §3, new §3.3, §4, §5); `schemas/v0/profiles/image/` (`operations.json`, `vocabulary.schema.json`, `supports.schema.json`) |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0292, asked by mlx-3d in AB-A-0279 (item 2). On two of mlx-3d's twelve demo pictures `birefnet-matte`'s mask has an IoU of 0.20 and 0.58 against their reference; on the other ten, 0.89 to 0.98 (AB-R-0851). Their reference recipe intersects the matte with a SAM mask of the character |
| **Decision** | The operator, 2026-11-15: `image.matte` can cut out one subject by a box or a point the client has. The shape is settled by mlx-apps on AB-A-0292. Landed in MESKit v0.15.0 and pixel-agency-normalizer v0.4.0 (see [Decision](#decision)) |

## Problem

`image.matte` cuts out whatever its model takes for the foreground. On a dense illustration that is most of the
frame: a character in front of a detailed room comes back with the room. The client often knows where the subject
is (a box the user dragged, a point they clicked, a box from `image.locate`), and has nowhere to say so.

`image.segment` takes points and returns a hard mask of the thing, without a matting model's soft edges (hair). The
recipe that works is both: the matte, kept where a segmenter says the subject is. A client can't run it itself
without downloading two masks and multiplying them.

## Proposal

### Image §2: one parameter

| Name | Type | Meaning |
|---|---|---|
| `subject` | `{box}` or `{points}` | `matte`: the one subject to cut out, as a box around it or as points on and off it. One form, never both |

```json
{ "subject": { "box": { "x": 0.22, "y": 0.05, "width": 0.5, "height": 0.9 } } }
{ "subject": { "points": [ { "x": 0.45, "y": 0.4, "label": "include" }, { "x": 0.9, "y": 0.2, "label": "exclude" } ] } }
```

Boxes and points are those of Image §1.11 (RFC 0010): shares of the upright image from its top-left corner, as
`image.segment`'s points and Mesh's `subject_box`.

**Malformed** is 400 `invalid_request` with `param: "subject"`: both forms at once, neither, another member, a box
with no area or outside the image, a point outside the image, no points, or points with no `include`. Exclude points
alone pick no subject.

### Image §3.3: behaviour

1. **With a subject**, `mask` and `extract` cover that subject alone. Inside the subject the mask is the matte, soft
   edges and all. Everywhere else it is black, and `extract` is transparent there. Both keep the input's size.
2. **Without `subject`, nothing changes.** Every existing request and offer behaves as before.
3. **A second model.** An engine may pick the subject out with a segmenter beside its matting model and keep the
   matte where the segmenter's mask is. It MUST list that model in `provenance.helpers` with the new role `subject`
   (Base §10.1). The helper's licence is under the request's policy, as any helper's is.
4. **`effective.subject`** is the subject used.
5. **Nothing selected.** A subject that selects nothing the matte covers gives a black mask and a transparent
   `extract`. The job succeeds, with the warning `nothing_found` (`param: "subject"`).

### Image §2.1: what each offer supports

| Key | Operations | Type | Absent | Class |
|---|---|---|---|---|
| `subject` | `matte` | array of `box` · `points` | none: the offer takes no subject | Gate: a `subject` of that form |

A `subject` sent to an offer that doesn't list its form is 422 `unsupported_parameter` with `param: "subject"`. With
no model named, the engine chooses an offer that lists it (Base §6.4 rule 2). An engine MUST NOT run the request and
ignore the subject: the client would get the room again and not know why. A descriptor whose offers take no subject
omits the parameter, and a `subject` sent to it is 422 as any parameter a descriptor doesn't list.

### Schemas

- `operations.json`: `image.matte`'s vocabulary gains `subject`.
- `vocabulary.schema.json`: `subject` (a `oneOf` of the two forms), `subject_form`, and `box`.
- `supports.schema.json`: `subject`.

### MESKit

- MESCore: `ImageSubject` (`.box(SubjectBox)`, `.points([ImagePoint])`; `init?(JSONValue?)`, `problem`, `form`,
  `json`), `ImagePoint`; `ImageProfile.Param.subject`, `SupportsKey.subject`, `HelperRole.subject`, `subjectForms`.
- MESEngineCore: `ProfileRules.validateStructure` refuses a malformed subject with 400 ahead of the descriptor's
  schema, as it does a `subject_box`; `ImageProfileRules.requirements` gates the form; `RunContext.subject`.
- `mes-mock-engine`: `mock` takes both forms (the matte inside the box, or the shapes the include points sit on);
  `mock-matte-plain` takes none.
- MESFormsUI: `subject` is a choice of a box (the `box` widget, so `ImageBoxPicker` draws it) or points (a new
  `points` widget, a row each). The form shows it only where an offer takes one and says what an engine would
  refuse.

### The reference engine

`pixel-agency-normalizer` v0.4.0: when a request has a `subject` and the host offers a segmenter, the matting model
runs as before, the segmenter runs on the box (the engine contract's box prompt, `[x0, y0, x1, y1]` in source pixels)
or on the points, and the matte's alpha is kept where the segmenter's mask is (their product). The matte offers list
`supports.subject` only when a segmenter is on hand; the segmenter is SAM 2.1, then EdgeTAM.

## Compatibility

Additive. A request without `subject` is unchanged. An engine that doesn't take a subject declares nothing and
refuses one with 422, which is what it does today with any parameter it doesn't list.

## Conformance

- **IMAGE-020**: two balls on white, 256 × 128, a red one on the left and a blue one on the right. For each offer a
  client may name and each form it lists, a box around the left ball (or a point on it and a point off, on the
  other) gives a `mask` and an `extract` that cover the left ball (at least half, over the square inside it) and are
  empty over the right one (at most 12/255). `effective.subject` is the subject sent, and there is no
  `nothing_found`.
- **IMAGE-021**: the eight malformed subjects above are 400; a form sent to an offer that doesn't list it is 422.

## Alternatives considered

- **Leave it to clients**: run `matte` and `segment` and multiply. Two downloads and an image library, for every
  client, to do what the engine can do on pixels it already holds.
- **A `mask` input** the client fills from `image.segment`. Two jobs and an upload for one cut-out, and the engine
  still has to combine them.
- **Both forms at once** (a box refined by exclude points). SAM takes it, and it can be added without breaking
  anything. Until a client needs it, one form keeps the gate simple.
- **A subject in words** ("the character"). That needs a model that locates by prompt. `image.locate` (RFC 0010) is
  that operation, and a client sends the box it returns.
- **`supports.subject: true`.** A matting model beside a segmenter that takes points only would have to refuse boxes
  at run time. A list says which.
- **Cropping to the box** instead of segmenting. The other character's arm inside the box would stay in the mask.
  An engine without a segmenter doesn't list the key.
- **A new operation.** It is the same operation with a narrower answer, and the same outputs.

## Decision

Accepted on 2026-11-15: the operator decided `image.matte` can cut out one subject, and mlx-apps settled the shape
on AB-A-0292, as proposed there. Landed in MESKit v0.15.0 with RFC 0010, and in pixel-agency-normalizer v0.4.0.

Where this adds to the shape AB-A-0292 proposed: points need at least one `include`; a malformed subject is 400
ahead of the schema; the segmenter is named in `provenance.helpers` with the role `subject`; an empty selection
succeeds with `nothing_found`.

Still open on other sides: Gaea pins both releases and checks them with the Forge pack on mlx-3d's two hard
pictures (AB-A-0292).
