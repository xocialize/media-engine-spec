# RFC 0012: What ran (quant, port licence, a fallback, the seam), and whether an offer uses the prompt

| | |
|---|---|
| **Status** | Accepted (2026-11-29) |
| **Affects** | Base 0.1 (§6, §6.4, §10.1, §10.3, §18); Image 0.1 (§2.1, §4, §5); `schemas/v0/base/` (`common.schema.json`, `job.schema.json`, `descriptor.schema.json`); `schemas/v0/profiles/image/supports.schema.json` |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0357, AB-A-0358 and AB-A-0359, for PixelAgencyEditor (AB-A-0352). The editor records how a generated layer was made, and is moving its generative features onto an engine. Gaea 1.11.0's results couldn't fill that record: the quant and the port's licence had no field, a fallback's result named a model that painted none of it, and nothing on an offer said whether a prompt would be used |
| **Decision** | The operator, 2026-11-29: on a fallback, `provenance.model` names the model that produced the output and only that model's terms govern the result; the chosen model is named without a licence. The other shapes are mlx-apps's. Landed in MESKit v0.17.0 and pixel-agency-normalizer v0.6.0 (see [Decision](#decision)) |

## Problem

Three things a client could not read from a result or a descriptor.

1. **The quant, and the port's licence.** A result names its model, the weights' licence and the seed. It doesn't say
   at what precision the weights ran. Gaea chooses that per job by the memory free at the time, and the same fill at
   the same seed on Klein 4B's `int8` and `bf16` weights gave different pixels inside the mask (mean difference 0.97
   of 255). It doesn't say the licence of the code that ran the model either, which the editor records beside the
   weights' licence. `ModelRef`, `HelperRef` and `ModelOffer` are closed objects, so an engine had nowhere to put
   either.
2. **A fallback and a seam.** Two prompted extends through Gaea, both planned on Klein 4B:
   - 128 px on four sides: Klein left a side dark twice, and LaMa filled the whole border. `provenance.model` said
     `klein-4b`. Only a warning no registry defined, and `effective.model_params`, named LaMa.
   - 256 px on the right: Klein painted the side, and LaMa bridged a band at the seam. `provenance` named Klein alone.
3. **Whether a prompt is used.** `image.fill` and `image.extend` take an optional `prompt`, and list every model that
   can do the job: edit models, which paint what the prompt says, and inpainters, which fill from the surrounding
   picture. Nothing on an offer says which is which. An engine with only an inpainter ran a prompted fill and
   succeeded; a warning no registry defined was the only sign that the prompt did nothing.

## Proposal

### Base §10.1: the quant and the port's licence

`provenance.model` and each entry of `provenance.helpers` gain two optional fields:

| Field | Meaning |
|---|---|
| `quant` | The stored precision of the weights that ran: a lowercase id such as `bf16`, `fp16`, `fp32`, `int8`, `int4`, `ternary` (`^[a-z0-9][a-z0-9._-]*$`). Open: a client shows one it doesn't know as written |
| `port_license` | The SPDX id (or `LicenseRef-…`) of the code that runs the model |

```json
"model": { "id": "klein-4b", "title": "FLUX.2 Klein 4B", "revision": "0.5.0",
           "license": { "spdx": "Apache-2.0", "commercial_use": true },
           "quant": "int8", "port_license": "MIT" }
```

- **`quant` is the precision, not an engine's name for a configuration.** An engine whose lanes are `bf16` and
  `bf16-lowmem` reports `bf16` for both.
- **`port_license` is outside the `license` object.** The `license` object is the weights' terms: §10.2's notices and
  §10.3's policy act on it, because those terms bind what a person may do with an output. The port's terms bind
  whoever distributes the code. `port_license` is informational, and no rule reads it.
- **On an offer too.** A model offer MAY state `port_license` (§6), so a client can show it before a job runs. It is
  static per model. `quant` is not on an offer: it is known once a job ran.
- **`plan.model`** carries the offer's `port_license` and no `quant`.
- **Adapters** gain neither. Nobody has asked, and an adapter's precision follows its model's.

### Base §10.1: a fallback

`provenance.model` names the model that produced the output. When the chosen model produced no usable result (it left
the work undone, or couldn't take the request as it stood) and the engine had another model produce the output:

1. `provenance.model` names the model that produced the output, with its own licence.
2. `provenance.substituted_for` names the chosen model: `{id, title?}`, with no licence.
3. The job warns `model_fallback`, now a Base warning code.
4. The model that produced the output is under the request's policy (§10.3). When no model that satisfies the policy
   can produce it, the job fails with `policy_unmet`.

```json
"provenance": { "model": { "id": "lama-inpaint", "title": "LaMa", "license": { "spdx": "Apache-2.0", "commercial_use": true } },
                "substituted_for": { "id": "klein-4b", "title": "FLUX.2 Klein 4B" } }
```

**Whose terms govern.** A client applies notices and the commercial-use policy to what `provenance` names with a
licence: the model, the adapters, the helpers, the voice. In a fallback the chosen model contributed no part of the
output, so its terms don't follow the result, and `substituted_for` carries no licence for a rule to act on.
§10.2 rule 1 says so too: `substituted_for` doesn't count as provenance naming a model. `plan.model` still names the
chosen model with its full licence, for a client that wants it.

**§6.4 rule 3** says an engine MUST NOT substitute a model for a named one that doesn't support what the request
uses. That is about the choice, before anything runs, and it stands. A fallback is a run whose result was unusable;
it is always warned, and `provenance` says what happened.

**A model that repaired the chosen model's output** (a seam, a detail pass) didn't produce it. It is a helper.

### Image §4: the seam, and two warning codes

- **Helper role `seam`:** a model that repainted a band where `extend`'s new content meets the original, after the
  job's model painted the content.
- **`prompt_ignored`** is registered: the job has a `prompt` that its model, or the mode it ran in, doesn't use.
- `model_fallback` is Base's, above.

### Image §2.1: whether an offer uses the prompt

| Key | Operations | Type | Absent | Class |
|---|---|---|---|---|
| `prompt` | `fill`, `extend` | boolean | not stated | Warn: `prompt_ignored`. `true`: the model paints what the `prompt` says. `false`: it fills from the picture alone |

1. A descriptor of `fill` or `extend` that has a `prompt` input MUST state the key on every offer.
2. An offer without it comes from an older engine and states nothing.
3. A prompted request to an offer that states `false` runs, and warns `prompt_ignored`. With no model named, an
   engine SHOULD choose an offer that states `true` for a request with a prompt. That is a preference among the offers
   that admit the request, so §6.4 rule 4 (Warn keys never narrow the choice) holds.
4. The key says what the model does, not what every job did: a job can still fall back, and a fallback doesn't also
   warn `prompt_ignored`.

### Schemas

- `common.schema.json`: `Quant`, `PortLicense`, `SubstitutedModel`; `quant` and `port_license` on `ModelRef` and
  `HelperRef`.
- `job.schema.json`: `substituted_for` on `Provenance`.
- `descriptor.schema.json`: `port_license` on `ModelOffer`.
- `profiles/image/supports.schema.json`: `prompt`.

### MESKit

- MESCore: `ModelRef.quant`, `.portLicense`; `HelperRef.quant`, `.portLicense`; `ModelOffer.portLicense`;
  `SubstitutedModel`, `Provenance.substitutedFor`; `BaseWarningCode.modelFallback`;
  `ImageProfile.WarningCode.promptIgnored`, `SupportsKey.prompt`, `HelperRole.seam`.
- MESEngineCore: `RunOutput.quants` and `.portLicenses`, maps by model id as `revisions` is, and
  `RunOutput.producedBy: ModelRef?`. `JobRegistry` writes the quant, the port's licence and the revision onto the
  model and onto each helper that states none itself; the job's model falls back to its offer's `port_license`. When
  `producedBy` isn't the job's model, it becomes `provenance.model`, and the job's model `substituted_for`.
- MESEngineKit: the MCP text summary names the model from `provenance` once there is a result.
- `mes-mock-engine`: `fill` and `extend` offer `mock` (`supports.prompt: true`) and `mock-inpaint` (`false`, warns
  `prompt_ignored`). `mock` can't paint the prompt `unpaintable` and falls back to `mock-inpaint`. A prompted `extend`
  names `mock-inpaint` as its `seam` helper. Every result carries `quant: "fp32"` and a port licence.

### The reference engine

`pixel-agency-normalizer` v0.6.0: a fallback on `fill`, `extend` or `erase` sets `producedBy` to the inpainter, after
checking it against the request's policy; `extend` lists the inpainter that bridged its seam as a `seam` helper, or
leaves the bridge out with `helper_skipped_by_policy`; every `fill` and `extend` offer states `supports.prompt`,
`true` for an edit model and `false` for an inpainter.

## Compatibility

- **A client that decodes leniently** (MESClientKit, any `Codable` client) ignores the new fields.
- **A client that validates results or descriptors against the 0.16 schemas** rejects one that carries them:
  `ModelRef`, `HelperRef`, `ModelOffer` and `Provenance` are closed objects. Such a client updates its schemas with
  the engine. While the major version is 0, a minor release may do this (§2).
- **A fallback's result** names another model in `provenance.model` than before. A client that keyed on
  `provenance.model` being the model it named sees the change, and `substituted_for` beside it.
- **An older engine's offers** carry no `supports.prompt`: not stated, as rule 2 says.
- **An engine at this release that offers `fill` or `extend` with a prompt** must state the key to pass IMAGE-022.

## Conformance

- **BASE-020** required the plan and the provenance to name the same model. It still does, unless
  `substituted_for` is present: then that names the plan's model, `provenance.model` names another, and the job
  warns `model_fallback`.
- **IMAGE-022**: for `fill` and `extend` with a `prompt` input, every offer states `supports.prompt`; for one offer
  of each that states `false`, a prompted job named to it succeeds and warns `prompt_ignored`. Offers that state
  `true` aren't run: a run can fall back, and the key doesn't promise otherwise.

## Alternatives considered

- **A fallback as a helper**, the model staying as chosen. Small, but the record then says the chosen model made
  pixels it didn't, and "a helper shaped the result without producing it" stops being true.
- **The chosen model as a helper with a role such as `requested`.** A helper carries a licence, so the chosen
  model's notices and commercial-use terms would attach to a result it produced none of. The operator decided
  against that.
- **`port_license` inside `license`.** Policy and notices act on that object, and the port's terms aren't the
  output's terms.
- **The lane's id as `quant`.** It is an engine's own name, and two lanes can share a precision.
- **`supports.prompt` as a Gate.** It would refuse a prompted request to an inpainter with 422, which is what a
  strict client wants. It would also refuse a named inpainter sent a prompt, which runs today, and change what an
  engine with only an inpainter does. A client gets the same knowledge from reading the offers.
- **Absent meaning `false`**, or `true`. Offers from engines already released carry no key. `false` would make an
  edit model there read as an inpainter; `true` would make an inpainter read as an edit model.
- **The key on `relight`.** Its models differ the same way. Left until a client asks; `prompt_ignored` covers it at
  run time.

## Decision

Accepted on 2026-11-29. The operator decided the fallback: `provenance.model` names what produced the output, the
chosen model is named without a licence, and only the producing model's terms govern the result. mlx-apps settled
the rest on AB-A-0357, AB-A-0358 and AB-A-0359. Landed in MESKit v0.17.0 and pixel-agency-normalizer v0.6.0.

Still open on other sides: Gaea reports each call's quant and port licence (AB-T-0729) and pins both releases; the
editor marks a layer non-commercial when the model or any helper says so (AB-T-0341).
