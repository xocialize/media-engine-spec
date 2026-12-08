# RFC 0014: A question for image.describe, answered as text

| | |
|---|---|
| **Status** | Accepted (2026-12-07) |
| **Affects** | Image 0.1 (§2.1, §3, §3.5, §5); `operations.json`, `vocabulary.schema.json`, `supports.schema.json`; MESCore, MESEngineCore; the mock; the conformance suite (IMAGE-023) |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0391, for vrmx-studio's AB-A-0390: a vision-language model (Mage-VL on Gaea) reads a dress picture into a sewing-pattern schema as JSON |

## Problem

`image.describe` had one input, `image`, and one parameter, `language`, and returned a fixed shape: `caption`,
`alt_text` and `tags`. The engine chose the question it asked the model. A client that needed anything else from the
picture had no way to ask.

vrmx-studio needs design facts a caption never states: the sleeve kind, the skirt kind, the length, the neckline, as
values from fixed lists. Their question asks for JSON in a schema of their own. On Gaea 1.15.1 a job carrying one is
refused with 422, "image.describe has no input 'question'", although every layer below MES already passes a prompt to
the model as its question: Gaea's model host sends it to the plugin, and the plugin sends it to Mage-VL as the user
turn.

## Proposal

### Image §3, §3.5: the input and the answer

`image.describe` gains an optional text input, `question`: what the client wants to know about the picture, in its own
words. It may ask for a format, JSON included.

- **With a question**, the model answers it, and `description` is the answer: `{answer, json?, language}`.
  - `answer` is the model's reply as text, as it came.
  - `json` is that reply parsed, present only when the reply is a JSON object or array, by the rule below.
  - `language` is the `language` that applied.
  - `caption`, `alt_text` and `tags` are absent. The engine adds nothing of its own to the answer.
- **Without a question** nothing changes: `{caption, alt_text, tags, language}`, as before.
- **The question goes to the model as typed.** An engine MUST NOT rewrite it (§1.9's enhancement doesn't apply to it).
  With a `language` other than `en`, the engine MAY add one sentence asking for the answer in that language, as it
  does for a caption. A client that wants its JSON keys and values exactly as its schema spells them leaves
  `language` at `en`.
- **An empty question** (nothing but whitespace) is 400 `invalid_request`, `param: "question"`.

**The JSON rule.** Trim the reply's surrounding whitespace. If it then starts with three backticks and ends with three,
take off the first line (the opening fence and any info string, such as `json`) and the closing fence, and trim again.
If what remains parses whole as a JSON object or array, that value is `json`. Otherwise there is no `json`: a reply
with words before or after the JSON, a scalar, or a reply cut off by the model's length cap. The job succeeds either
way, and `answer` holds the reply. A client can always parse `answer` itself.

### Image §2.1: whether an offer answers questions

A new key, `supports.question` on `describe` offers: boolean, absent `false`, a **Gate**.
1. A question sent to an offer that doesn't state `true` is 422 `unsupported_parameter` with `param: "question"`. With
   no model named, the engine chooses an offer that states `true` (Base §6.4).
2. A descriptor lists the `question` input only when at least one offer states `true`.
3. An engine MUST NOT run a question on a model that ignores it and return a caption.

A model that only captions, such as a fixed-task captioner, states nothing, and a question can't reach it.

### Schemas and kits

- `operations.json`: `image.describe`'s inputs gain `question` (`text`, not required).
- `vocabulary.schema.json`: `description` is one of the two shapes, each closed.
- `supports.schema.json`: `question`, boolean.
- MESCore: `ImageProfile.Input.question`, `.Output.description`, `.SupportsKey.question`, `ImageProfile.describe`, and
  `ImageProfile.describeAnswer(_:language:)` and `.describeJSON(_:)`, the one implementation of the shape and the JSON
  rule, for any engine to use.
- MESEngineCore: the gate (`ImageProfileRules.requirements`) and the empty-question refusal (`ImageProfileRules.validate`).
- The mock: the default describe offer states `supports.question: true` and answers. Asked for JSON, it replies in a
  fenced block, as models do. A second offer, `mock-captioner`, takes no question.

### Not proposed

- **A max-tokens parameter.** Mage-VL's package caps a reply at 512 tokens, and vrmx-studio's schema reply is about 300.
  An offer can say its cap in `notes`. A parameter is additive when a client needs a longer answer.
- **A schema parameter that an engine enforces** (constrained decoding). The question asks for the schema in words;
  a client checks `json` against its own schema.
- **More than one question per job**, or a conversation. One job, one question, one answer.

## Compatibility

Additive for clients. A request without a question gets what it got before. A client that never sends `question`
never sees the answer shape. A client that validates `description` against v0.18.0's schema rejects an answer, which
it gets only by sending a question.

An engine that offers `describe` and doesn't list `question` is unchanged and still conforms: IMAGE-023 is skipped.
An engine that lists `question` takes on the gate, the shape and the JSON rule. The minor version is bumped: v0.19.0.

## Conformance

**IMAGE-023**, when `describe` lists a `question` input:
- Some offer states `supports.question: true`.
- Each such offer, named, answers a question asking for JSON about a red ball. `answer` is a non-empty string,
  `caption`, `alt_text` and `tags` are absent, and `json` is present exactly when the JSON rule finds an object or
  array in `answer`, and then equals it. Whether a model obeys the request for JSON is its quality, not conformance.
- The minimal request, without a question, still returns the caption shape.
- An empty question is 400 `invalid_request`. A question named to an offer without `supports.question` is 422
  `unsupported_parameter`.

The suite's generic request for `describe` leaves `question` out, so every other test sees the caption shape.

## Alternatives considered

- **A new operation, `image.ask`.** It would have the same input, the same models and the same descriptor apart from
  one input. A client that already offers describe would need a second offer list for the same model. One optional
  input is the smaller change, and the gate keeps captioners out.
- **`prompt` as the input's name.** Elsewhere in the profile, `prompt` is what to make, and §1.9's enhancement applies
  to it. A question is neither, and an engine must not rewrite it.
- **Only `json`, or a `format: json` parameter.** A model's reply isn't always JSON, even when asked. Keeping `answer`
  always present means a reply never gets lost, and a client sees what the model said when `json` is missing.
- **A lenient JSON rule** (the first `{` to the last `}`). It would sometimes find an object inside a chatty reply, and
  sometimes join two unrelated ones. The strict rule is the same on every engine, and the client still has `answer`.
- **A Warn key**, with a captioner running a question and warning. The client would get a caption where it asked for
  an answer. That is a refusal in all but name, and it arrives later.

## Decision

Accepted on 2026-12-07, for Gaea's AB-A-0391. It landed in MESKit v0.19.0, with pixel-agency-normalizer 0.7.0
answering a question on every image-analysis model. Gaea moves to both and runs Mage-VL on vrmx-studio's question
(AB-A-0390).
