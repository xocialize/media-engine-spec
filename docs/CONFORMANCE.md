# MES conformance catalogue (suite 0.1)

The tests the conformance suite runs (Base §16; Image profile §5; Audio profile §6; Video profile §6; Mesh profile §6; Motion profile §6). Each one checks a requirement the spec states.

**Engine tests** run only when they apply: for the features the engine claims, the mode it runs in, and the
operations it offers. A test that doesn't apply is skipped with its reason, and doesn't count against conformance.

```bash
swift run mes-conformance engine http://127.0.0.1:17600/mes/v0
```

```bash
swift run mes-conformance engine https://192.168.1.20:17600/mes/v0 --pair
```

- **Paired engines:** `--pair` pairs as part of the run, which also tests pairing (BASE-090); the engine's operator
  approves. `--paired-state <dir>` reuses a `mes pair`, and `--token` with `--pin` passes credentials directly.
- **Retention:** checked by observation. Output expiry (BASE-071) is observed when `outputs_ttl_s` is at most
  `--max-ttl-wait` (30 s by default).
- **Grants on a LAN engine:** `--grant-host` gives this machine's address as the engine sees it.
- **Browsers:** `--origin <origin>` names an origin on the engine's allowlist, for BASE-007 (its preflight and CORS
  headers, since `v0.18.0`). The suite can't know an engine's list, so without it BASE-007 is skipped.
- **Slow models:** each job may run `--job-timeout` seconds (180 by default) before its test fails; a job that runs
  out of time is released. Decompose tests ask for `quality: draft` where the operation offers it, Audio tests ask
  for each offer's cheapest tier with short durations, and Video tests ask for each offer's cheapest tier, 256×256 and
  9 frames at 24 fps, with a 128×96, 17-frame clip (H.264 and AAC) as the input. LTX 2.5 compact24 makes that clip in
  about 25 s, a minute with a cold load, inside the default timeout.
- **Parts:** `mesh.generate_part` tests (MESH-013 to 018) send the red ball cut out, the ball's box as `subject_box`,
  and as the body a small VRM 1.0 figure the suite makes: 1.57 m tall, standing on the ground, facing +Z, with meshes
  `Body` and `Face` on VRM's humanoid skeleton, whose head bone is `J_Bip_C_Head`. A model that needs a real face to
  read may make little of the ball; the tests check where the part is and how it is rigged, not what it looks like.
- **Motions:** `motion.capture` tests (MOTION-001 to 012) send a person the suite draws from shapes, 240×320, 1.5 s at
  24 fps, who faces the camera and waves one arm and then the other; an empty room; a clip in which the person is gone
  from 0.58 to 1 s; and two people side by side. No real person's picture is used, and ordinary detectors find the
  drawn one. An offer whose `max_duration_s` is under 1.5 s is sent `end_s`. The tests check the file, its axes, facts
  and span, and what is refused; a drawn figure can't show how well a model reads a body.
  `mes-conformance person wave.mp4` writes the video, to try an engine by hand.
- **Locating and subjects:** `image.locate` tests (IMAGE-017 to 019) send a red ball on white, two balls on white (a
  red one on the left, a blue one on the right) and a plain white picture, all made by the suite. IMAGE-018 asks for
  "the red ball" and needs the best box to overlap the ball's by half; a model that finds nothing there fails it.
  `image.matte`'s subject tests (IMAGE-020, 021) send the two balls with a box around the left one, or a point on it
  and a point off it, to each offer that lists the form.
- **Requests the suite builds:** a minimal request names the model when an operation's every offer is `named_only`,
  and gives `audio.separate` a description when its offers separate only by one (since `v0.15.0`). IMAGE-007 runs
  on an Image operation only.
- **Users' acceptance:** the suite is a client whose user accepts every licence whose terms bind users
  (`user_accept_required`), and sends them in `policy.accepted` on every job request (since `v0.10.1`, also the
  requests a test builds itself); BASE-019 checks the refusal without it.
- **Assets:** asset expiry (BASE-034) takes 60 s, and runs when `--max-ttl-wait` is at least 75. A second client's
  assets (BASE-035) are tested in paired mode with `--pair`: the suite pairs a second client, which the operator
  approves too.
- **Reports:** `report.json` and `report.md` are written to `-o <dir>`. The command exits 0 when the engine
  conforms.

**Client tests** run the client against a scenario-mode mock engine that records every request and plays a
situation: busy, no capacity, a failed or cancelled job, an unknown error code, or outputs gone. For each scenario the
client does one task, generating an image from a prompt and saving it. The suite then judges it from the engine's
side: what it sent and when, what it left holding, and how it exited. The default client is `mes`. Gaea Lab, the reference
client (Gaea G-14), is the app the suite runs against, taking that role over from Pixel Agency Lite. Any command-line client
can be tested with a shell template:

```bash
swift run mes-conformance client
```

```bash
swift run mes-conformance client --command 'my-client --engine {url} --prompt {prompt} --out {out}'
```

The tables below are generated by `swift run mes-conformance list`.

## Engine tests

| Test | Checks | Spec |
|---|---|---|
| AUDIO-001 | Descriptors match the profile table: required inputs and outputs of the right kinds, only vocabulary parameters | Audio §3, §6 |
| AUDIO-002 | Offers' supports keys have the profile's types, offer limits are the profile's fields, and streaming offers state their format | Audio §4 |
| AUDIO-003 | Audio outputs report sample_rate, channels and duration_s, and the file agrees | Audio §1.1, Base §10.1 |
| AUDIO-004 | Every MUST input format is accepted: WAV at 16 and 24 bits and in float, and FLAC | Audio §1.1 |
| AUDIO-005 | speak: a voice, a voice_ref and neither each route to an offer that supports them; voice with voice_ref is 400 | Audio §3.2, Base §6.4, §6.5 |
| AUDIO-006 | Labels: an emotion the named model doesn't list is 422; an alias is resolved by the engine | Audio §2.1, Base §6.4 rule 3 |
| AUDIO-007 | Cues: one the model can't perform is removed with cue_unsupported; [pause 1s] is about a second of silence | Audio §2.2 |
| AUDIO-008 | design_voice returns count samples with a seed and the sample text; the same seed reproduces; a sample clones | Audio §3.1 |
| AUDIO-009 | edit_speech: an edit an offer lists runs; one it doesn't is 422; one missing its fields is 400; keeps_length keeps it | Audio §3.3 |
| AUDIO-010 | generate: count sounds, each duration_s long to the frame, each seeded; the same seed reproduces; an unseeded request reports one | Audio §3.4 |
| AUDIO-011 | compose: one song with its facts, duration and seed; the same seed reproduces; malformed edits and scores are 400; no named_only offer by default | Audio §3.5 |
| AUDIO-012 | compose extend: the song is before_s + the source + after_s long, to the frame | Audio §3.5 |
| AUDIO-013 | compose: a score, reference or edit sent to an offer without the key is 422 unsupported_parameter | Audio §3.5, §4.1 |
| AUDIO-014 | Output format: output.sample_rate is honoured; an un-offered media type is 422; a seed above 2³²−1 is 422 | Audio §1.2, §1.8 |
| AUDIO-015 | separate: each offer's stems run, one output per stem named by it, with its facts and the mixture's length | Audio §3.6 |
| AUDIO-016 | separate: an unlisted stem and an unlisted pick kind are 422; the speaker stem without a pick, or a pick without it, is 400 | Audio §3.6, Base §6.4 rule 3 |
| AUDIO-017 | separate: a mixture longer than the offer's max_duration_s is 422 out_of_limits | Audio §1.7, §3.6, §4.2 |
| AUDIO-018 | edit_speech: a cue placement, removing every cue and target_duration_s each need their key; a fitted take is that long | Audio §3.3, §4.1 |
| AUDIO-019 | separate by description: a described sound returns the target and the residual, each the mixture's length; effective.describe says what ran | Audio §3.6 |
| AUDIO-020 | separate: describe needs described_target (422); target without describe, and describe beside a labelled stem, are 400; a described-only offer without describe is refused | Audio §3.6, Base §6.4 rule 3 |
| AUDIO-021 | separate spans: they run and effective.spans echoes them; they need supports.spans (422) and describe (400); a backwards or overlapping span is 400; one past the mixture is out_of_limits | Audio §3.6, §4.1 |
| BASE-001 | Engine information validates; uploads and SSE are claimed; Base 0.1 is offered | §4 |
| BASE-002 | Responses echo MES-Version and carry MES-Request-Id, on success and on error | §2, §3.2 |
| BASE-003 | An unsupported MES-Version is refused with 400 unsupported_version | §2 |
| BASE-004 | A request or preflight from a browser origin outside the allowlist is refused with 403 origin_not_allowed | §3.2 |
| BASE-005 | Paired mode: the handshake needs no token; everything else answers 401 without one | §3.3 |
| BASE-006 | Paired mode: the certificate served is the one tls.fingerprint_sha256 names | §3.3, §5 |
| BASE-007 | An allowlisted origin: its preflight is 204 with the CORS headers, needing no token; its replies, errors too, are readable by it | §3.2 |
| BASE-010 | Descriptors validate, name their profile, and offer at least one licensed model | §6, §10.2 |
| BASE-011 | The operations list has an ETag, and If-None-Match answers 304 | §6 |
| BASE-012 | One descriptor by name matches the list; an unknown one is 404 unknown_operation | §6 |
| BASE-013 | Adapter offers are consistent: an id names one adapter everywhere, defaults lie in their ranges | §6.3 |
| BASE-014 | Offers' declarations are consistent: Base supports keys typed, offer limits within the operation's | §6.4 |
| BASE-015 | A gate the named model lacks is 422 unsupported_parameter; with no model named, the plan names an offer that has it | §6.4 rules 2–3 |
| BASE-016 | A voice implies its model: the plan lists it and provenance names it; an unlisted voice, or one the named model lacks, is 422 | §6.5, §10.1 |
| BASE-017 | supports.seed false: a request with a seed runs, and warns seed_ignored | §6.4 |
| BASE-018 | Voice lists: as many voices as supports.voices, with an ETag and 304; unique ids; a model without voices, or not offered, is 404 | §6.5 |
| BASE-019 | Users' acceptance: an offer whose licence has user_accept_required is 422 policy_unmet (terms_not_accepted) without policy.accepted, and runs with it | §10.2, §10.3 |
| BASE-020 | A job: 201 with Location, then held with a valid result, plan and provenance | §7, §10 |
| BASE-021 | Request errors: 400 invalid_request (a malformed body, a member Base doesn't define, a missing input), 404 unknown_operation, 422 unsupported_parameter, with valid error bodies | §7.1, §12 |
| BASE-022 | An Idempotency-Key repeated returns the original job | §7.1 |
| BASE-023 | A long poll on a held job answers at once with a valid snapshot | §7.3 |
| BASE-024 | GET jobs lists the caller's jobs and filters by state | §7.3 |
| BASE-025 | An output: its media type, its bytes and an ETag of its SHA-256 | §7.3 |
| BASE-026 | Outputs serve byte ranges: 206 with Content-Range, suffixes, and 416 beyond the end | §7.3 |
| BASE-027 | Confirm purges: the job is purged and succeeded, its outputs answer 410 gone | §7.3, §13 |
| BASE-028 | Release is idempotent; a released job's outputs answer 410 | §7.3, §13 |
| BASE-029 | Adapters: a run lists them in provenance with licence and strength; unknown, out-of-range and policy-failing ones are refused | §6.3, §10 |
| BASE-030 | Uploads: 201 with the right size and SHA-256, at most an hour's expiry, and single use | §8 |
| BASE-031 | An upload whose Content-Digest doesn't match is refused | §8 |
| BASE-032 | Assets: 201 with the right size and SHA-256 and an expiry within max_asset_ttl_s; listed; two jobs use it; DELETE, then 422 and 404 | §8.1, §13 rule 6 |
| BASE-033 | An asset whose Content-Digest doesn't match is refused, and one without ttl_s is 400 | §8.1 |
| BASE-034 | An asset expires: one created with ttl_s=60 is gone after its expires_at | §8.1, §13 rule 6 |
| BASE-035 | Paired mode, a second pairing: another client's asset isn't listed, can't be read, and is 422 in a job | §8.1 |
| BASE-040 | Grants: the engine pulls with the bearer token, and fails the job on a wrong SHA-256 | §9 |
| BASE-050 | SSE: framed events that validate, rising seq, output_ready, then job.ended after confirm | §11 |
| BASE-051 | SSE resumes after Last-Event-ID | §11 |
| BASE-052 | WebSocket: pong, engine.health on "*", the client's job events, error messages | §11 |
| BASE-053 | Stream declarations: only on audio outputs with max 1; streaming is claimed exactly when some offer streams | §6, §6.4 |
| BASE-054 | A streamed job: plan.streams gives the format; chunks from 0 with no gaps, whole frames, one final, before output_ready; the output is the chunks | §7.2, §10.1, §11 |
| BASE-055 | Release mid-stream: the outcome is cancelled, no final chunk is sent, and none follows the cancelled state | §7.3, §11 rule 5 |
| BASE-056 | stream on an output that can't stream, or to a named model that doesn't stream, is 422 unsupported_parameter | §7.1 |
| BASE-057 | After confirm, a replayed chunk carries no data | §11 rule 4, §13 rule 2 |
| BASE-060 | Health validates | §14 |
| BASE-070 | Retention deadlines respect the engine's TTLs | §13 |
| BASE-071 | Outputs expire: after outputs_ttl_s the job is expired and its outputs answer 410 | §13 rule 2 |
| BASE-080 | MCP: a session lists one tool per operation (dots → underscores) and the four helpers | §15 |
| BASE-090 | Pairing: the token is handed out once, and unpairing revokes it | §5 |
| IMAGE-001 | fill and erase keep black-mask pixels byte-identical | Image §1.7 |
| IMAGE-002 | upscale returns exactly input size × scale, for each scale offered | Image §3 |
| IMAGE-003 | Image operations keep the input size (except upscale and extend) | Image §1.8, §3 |
| IMAGE-004 | matte masks are 8-bit grey; extract carries alpha | Image §1.5, §1.6 |
| IMAGE-005 | EXIF orientation is applied; outputs are upright with no rotation flag | Image §1.4 |
| IMAGE-006 | A non-sRGB input is converted: a color_converted warning and an output tagged sRGB | Image §1.3, §4 |
| IMAGE-007 | The seed is reported, and the same seed reproduces the result | Image §2 |
| IMAGE-008 | size and aspect together are refused with 400 | Image §2 |
| IMAGE-009 | Descriptors match the profile table: required inputs and outputs, of the right kinds | Image §3, §5 |
| IMAGE-010 | An output the operation doesn't offer is refused with 422 unsupported_parameter | Image §1.2 |
| IMAGE-011 | enhance_prompt returns enhanced data with prompt and applied, for a target model the target operation offers | Image §3.1 |
| IMAGE-012 | With prompt_enhance off the text goes as typed: no prompt_rewritten unless prompt_enhance_ignored says why | Image §1.9 |
| IMAGE-013 | An ic adapter's required slots are counted: too few references or images is 400 | Image §1.10 |
| IMAGE-014 | decompose returns exactly layer_count layers, each an RGBA PNG the input's size; effective.layer_count is the count | Image §3.2 |
| IMAGE-015 | decompose refuses a layer_count above its maximum (422), outputs without layers (400) and an un-offered composite (422) | Image §3.2, Base §6 rule 4 |
| IMAGE-016 | decompose's layers, composited back to front, approximate the input: the error is reported, never failed | Image §3.2 |
| IMAGE-017 | locate returns boxes inside the image, at most count, best first; nothing found is an empty list, a success that warns nothing_found | Image §3.4 |
| IMAGE-018 | locate finds the one obvious thing: the best box for a red ball on white overlaps the ball's by at least half | Image §3.4 |
| IMAGE-019 | locate refuses a request without a prompt (400), and a count above the descriptor's maximum or a named offer's max_count (422 out_of_limits) | Image §3.4, Base §6.4 |
| IMAGE-020 | matte with a subject covers that subject alone: a box or points on one of two balls leaves the other out of the mask and the extract; effective.subject says what ran | Image §3.3 |
| IMAGE-021 | matte's subject is checked: both forms, an empty one, a box outside the image or without area, and points without an include are 400; a form the offer doesn't list is 422 | Image §3.3, Base §6.4 |
| IMAGE-022 | fill and extend: every offer says whether it uses the prompt (supports.prompt); one that doesn't still runs a prompted job, and warns prompt_ignored | Image §2.1, §4 |
| IMAGE-023 | describe with a question returns the answer as text, and json exactly when the reply is a JSON object or array; without one, the caption; an empty question is 400 and a question to an offer without supports.question is 422 | Image §3.5, §2.1 |
| MESH-001 | Descriptors match the profile table: required inputs and outputs of the right kinds, only vocabulary parameters | Mesh §3, §6 |
| MESH-002 | Offers' supports keys have the profile's types and their limits are the profile's fields; a part offer lists parts | Mesh §4 |
| MESH-003 | Mesh outputs are GLB by the conventions, report vertices, faces and bounds, the file agrees, and flat results are warned | Mesh §1.1, §1.2, §1.6, §1.8, Base §10.1 |
| MESH-004 | Placement: centered at the origin, grounded at Y = 0, the longest extent size_m | Mesh §1.4 |
| MESH-005 | Every mesh output comes with a preview: a square PNG of at least 512 px with transparent pixels | Mesh §1.7 |
| MESH-006 | generate: faces within max_faces; the offer's gates and limits refuse; texture_size with vertex colours is 400; effective reports | Mesh §2, §3.1, §4 |
| MESH-007 | generate: background removal is gated; a cut-out image is used as it is and reported as alpha | Mesh §1.10, §3.1 |
| MESH-008 | on_flat takes warn and fail; a result refused for flatness fails input_invalid with reason degenerate_result | Mesh §1.8 |
| MESH-009 | Disclosure and licences: a generated mesh or part says ai_generated; an offer's attribution is in asset.copyright | Mesh §1.11, §1.12, Base §10.2 |
| MESH-010 | seed is reported; the same seed reproduces the same mesh where the offer is deterministic | Mesh §1.14 |
| MESH-011 | rig: geometry kept; one skin with joints and weights on every primitive; weights sum to 1; templates named; gates refuse | Mesh §3.2, §4.1 |
| MESH-012 | rig input: a GLB with an embedded texture is accepted; bytes that aren't a GLB are input_invalid | Mesh §1.1, §3.2 |
| MESH-013 | generate_part leaves the result on the body: inside the body's bounds grown by half its height, reaching above its head bone, never warned as flat | Mesh §3.3, §1.4, §1.8 |
| MESH-014 | generate_part: one skin, joints reported; the root joint is the body's head bone, by name and place; weights on every primitive | Mesh §3.3 |
| MESH-015 | generate_part physics: VRMC_springBone with physics true, none with false; physics true to an offer without it is 422 | Mesh §3.3, §4.1 |
| MESH-016 | generate_part textures: none gives no texture, no COLOR_0 and no texture_size; an unlisted texture is 422; effective reports part, physics, texture, background | Mesh §1.5, §3.3, §4.1 |
| MESH-017 | subject_box: outside the image or without area is 400; to an offer that takes none, or missing where one is required, 422; effective echoes it | Mesh §2, §3.3, §4.1 |
| MESH-018 | generate_part inputs: no body is 400; a body that isn't a GLB is input_invalid; an unlisted part is 422; an opaque picture runs or is refused by background_removal | Mesh §1.10, §3.3, §4.1 |
| MESH-019 | generate camera: an offer with supports.camera reports effective.camera, rigid, the mesh in front of it, and composed with the placement, or none with camera_unavailable; one without reports none | Mesh §3.1, §4.1 |
| MOTION-001 | The descriptor matches the profile table: the required input and output of the right kinds, only vocabulary parameters | Motion §3, §6 |
| MOTION-002 | Offers' supports keys and limits have the profile's types; the descriptor lists contacts exactly when an offer makes it | Motion §3.1, §4 |
| MOTION-003 | A motion is a VRM Animation 1.0 by the conventions: one track per bone and the hips' way, the required bones, fingers exactly when stated | Motion §1.1, §1.2 |
| MOTION-004 | Facts and time: fps, frames, duration_s and bones are reported and the file agrees; keys from 0, evenly spaced, for the whole span | Motion §1.6, §1.7, Base §10.1 |
| MOTION-005 | Where they stand: a T-pose at rest on the floor, over the origin at the start, and facing +Z when they face the camera | Motion §1.3, §1.4, §1.5 |
| MOTION-006 | The span: start_s and end_s are kept and reported; end_s not above start_s is 400; past the video's end or longer than max_duration_s is 422 | Motion §3.1, §4.2 |
| MOTION-007 | Nobody there: an empty room fails input_invalid with reason person_not_found; bytes that aren't a video are input_invalid | Motion §3.1, §5 |
| MOTION-008 | subject: outside the picture is 400; refused by an offer without it; with it, that person is followed, and an empty corner is nobody; others in view are warned | Motion §2, §3.1, §4.1 |
| MOTION-009 | camera and fov_x_deg: what an offer doesn't support is 422; what ran is in effective | Motion §3.1, §4.1 |
| MOTION-010 | contacts comes exactly when the offer states it, with the motion's fps and frames and a number for each bone in each frame | Motion §3.1, §4.1 |
| MOTION-011 | Losing them: person_lost and effective.lost come together, in order, inside the span, and cover the time the person is gone | Motion §3.1, §5 |
| MOTION-012 | Disclosure and licences: the file says ai_generated and the model; an offer's attribution is in asset.copyright | Motion §1.9, §1.10, Base §10.2 |
| VIDEO-001 | Descriptors match the profile table: required inputs and outputs of the right kinds, only vocabulary parameters | Video §3, §6 |
| VIDEO-002 | Offers' supports keys have the profile's types, offer limits are the profile's fields, and offers with sound state its format | Video §4 |
| VIDEO-003 | Video outputs report width, height, fps, frames and duration_s, the file agrees, and audio facts appear exactly with a track | Video §1.3, §1.7, Base §10.1 |
| VIDEO-004 | Every MUST input format is accepted: MP4 with H.264 and with HEVC, each with AAC | Video §1.1 |
| VIDEO-005 | generate: frames on the offer's grid, effective duration_s, fps, size and frames as made; size with aspect is 400; an off-grid size snaps | Video §1.3, §1.4, §2 |
| VIDEO-006 | generate: fixed frames route to offers that support them; a named offer that doesn't is 422; keyframes without a time each is 400 | Video §3.1, §4.1 |
| VIDEO-007 | audio: false gives a silent clip; audio: true to an offer without sound is 422 | Video §1.7, §4.1 |
| VIDEO-008 | soundtrack: the output's track lasts as long as the clip; a named offer without soundtrack is 422 | Video §3.1 |
| VIDEO-009 | extend: the source plus the added frames on the grid, the source's frames kept; before_s to an offer without extend_before is 422 | Video §1.8, §3.2 |
| VIDEO-010 | retake: the source's frame count, frames outside the span kept; end_s before start_s is 400; an unlisted retake is 422 | Video §1.8, §3.3 |
| VIDEO-011 | upscale: exactly size × scale, the same frames and fps, audio kept; no content is 400; an unlisted content is 422 | Video §1.7, §3.4 |
| VIDEO-012 | interpolate: (N − 1) × factor + 1 frames at fps × factor, source frames kept, audio kept; factor with fps is 400 | Video §1.7, §3.5 |
| VIDEO-013 | Disclosure: a generated clip says AI-generated in its comment item; upscale and interpolate keep an input's marking | Video §1.9, Base §10.2 |
| VIDEO-014 | Previews from an offer with supports.previews are images with at_s inside the clip | Video §1.14, Base §11 |
| VIDEO-015 | seed is reported; the same seed reproduces where the offer is deterministic; an output media type not offered is 422 | Video §1.2, §1.13 |

## Client tests

Each runs against a scenario-mode mock engine; the scenario is what the engine does to the client.

| Test | Checks | Spec | Scenario |
|---|---|---|---|
| CLIENT-001 | Every request names the Base version (MES-Version: 0.1) | §2 rule 3 | `normal` |
| CLIENT-002 | Job requests use only described inputs and parameters, valid against the descriptor | §7.1, §16 | `normal` |
| CLIENT-003 | One submission per task, and following the job doesn't busy-poll | §7.3, §11 | `normal` |
| CLIENT-004 | What the client collects, it confirms or releases: no job is left holding | §7.3, §13, §16 | `normal` |
| CLIENT-005 | The task completes: the job's output is fetched and the client exits 0 | §7 | `normal` |
| CLIENT-010 | 429 busy: waits for Retry-After, then retries and completes | §7.1, §12, §16 | `busy` |
| CLIENT-011 | 503 no_capacity: waits for Retry-After, then retries and completes | §12, §16 | `no-capacity` |
| CLIENT-020 | A failed job is reported as a failure; no outputs are fetched and nothing is resubmitted | §7.2, §16 | `failed` |
| CLIENT-021 | A job cancelled on the engine is reported, and no outputs are fetched | §7.2, §16 | `cancelled` |
| CLIENT-022 | An unknown error code is handled by its HTTP class: reported, and a 4xx isn't retried | §12 | `unknown-error` |
| CLIENT-023 | Outputs that are gone (410) are reported, not retried in a loop | §7.3, §13 | `gone` |
