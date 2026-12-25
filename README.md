# Media Engine Specification (MES)

An open specification for talking to **media engines**: local or LAN services that run AI models on images, video
and other media. A client asks for an operation ("fill this masked region", "upscale this 2×"); the engine
normalizes how a specific model is used, and reports what it actually did. Any compliant client can use any
compliant engine, on any platform.

> **Status:** Base 0.1, Image profile 0.1, Audio profile 0.1, Video profile 0.1, Mesh profile 0.1 and Motion profile 0.1 are **drafts** (Audio since `v0.7.0`, with separation since `v0.10.0` and separation by description since `v0.13.0`; Video since `v0.9.0`; Mesh since `v0.11.0`, with parts made to fit a body since `v0.14.0`; Image with `image.locate` and a subject on `image.matte` since `v0.15.0`; a result's quant, port licence and fallback model, and `supports.prompt` on fill and extend, since `v0.17.0`, [RFC 0012](rfcs/0012-what-ran.md); browsers from an allowlisted origin — CORS preflight, headers and Private Network Access — since `v0.18.0`, [RFC 0013](rfcs/0013-browsers.md); a question on `image.describe`, answered as text, since `v0.19.0`, [RFC 0014](rfcs/0014-describe-question.md); the camera through which `mesh.generate` read the picture, since `v0.20.0`, [RFC 0015](rfcs/0015-mesh-camera.md), or `camera_unavailable` when none maps to it, since `v0.20.1`; Motion, how a person in a video moves, since `v0.21.0`, [RFC 0016](rfcs/0016-motion.md)). **MESKit works:** MESCore; the engine kit in
> open and paired modes (TLS, pairing, tokens, DNS-SD) with SSE, the WebSocket channel and the MCP binding; the client
> kit (discovery, pairing, jobs, events, grants, an engine picker for several servers; assets, voice lists and streamed
> audio since `v0.8.0`) and an in-process transport; the `mes` CLI; MESFormsUI (SwiftUI forms from descriptors, with
> voice pickers and audio players, video wells, players and frame previews, a 3D viewer); the conformance suite for engines and clients; and a mock engine for every profile. The mock and `mes` both
> conform. **R0 is complete** ([build plan](docs/BUILD-PLAN.md)).

## Reference implementations

- **Gaea** is the reference engine: the production MES media server, one engine for the Image, Audio, Video and Mesh profiles,
  whose models are signed plugins that each run in a process of their own. It is built on MESKit: MESEngineKit for the
  front end, and MESEngineUI and MESFormsUI for its menu bar and console, including the Plugins page and the System
  page's memory summed across its worker processes.
- **Gaea Lab** is the reference client, on MESClientKit and MESFormsUI. It is the client the client conformance suite
  (`mes-conformance client`) runs against, and it uses MESClientKit's engine picker to choose between several Gaea
  servers on a LAN.

Both are in development (Gaea's phase G0). Until they ship, the
[Pixel Agency Image Engine](https://github.com/xocialize/pixel-agency-image-engine), which passes the engine conformance
suite against real models, and [Pixel Agency Lite](https://github.com/xocialize/pixel-agency-lite) remain the working
implementations. Gaea replaces the Image Engine, and Gaea Lab replaces Lite as the reference client, taking over the
client conformance role before Lite is deprecated.

## Contents

| Path | What |
|---|---|
| [`spec/base.md`](spec/base.md) | **Base 0.1:**<br/>• discovery, pairing and descriptors;<br/>• model offers and their adapters (e.g. LoRA);<br/>• jobs, uploads, grants and events;<br/>• results, provenance (models, adapters, helpers) and licence policy;<br/>• retention guarantees, errors and the MCP binding. |
| [`spec/profiles/image.md`](spec/profiles/image.md) | **Image profile 0.1:** 16 operations (including `image.enhance_prompt`, a preview of a prompt rewrite, `image.decompose`, an image as front-most-first RGBA layers, and `image.locate`, a picture and words to boxes: RFCs [0004](rfcs/0004-image-decompose.md), [0010](rfcs/0010-image-locate.md), [0011](rfcs/0011-matte-subject.md)), the shared vocabulary, conventions (sRGB, masks, alpha, prompt enhancement, adapter slots, boxes and points), warnings, conformance tests |
| [`spec/profiles/audio.md`](spec/profiles/audio.md) | **Audio profile 0.1:** 5 generative operations (`design_voice`, `speak` with a preset or cloned voice, `edit_speech` modelled on AuK, `generate` for sounds, `compose` for songs) and `separate` (a speaker, the singing, every voice, a song's vocals and instrumental, or a sound described in words with the rest as a residual, one output per stem; RFCs [0006](rfcs/0006-audio-separate-and-auk-edits.md) and [0008](rfcs/0008-separate-described-target.md)), one label set for emotions, styles, nonverbal cues, lyrics sections and stems, the `supports` keys each model offer states, streamed speech, warnings, conformance tests |
| [`spec/profiles/video.md`](spec/profiles/video.md) | **Video profile 0.1:** 5 operations (`generate` from text, a first and last frame, keyframes at times and a soundtrack; `extend`; `retake`; `upscale`; `interpolate`), seconds in requests and frames in results on each model's grid, one audio track inside a video, the `supports` keys each model offer states, AI-content disclosure, frame previews, warnings, conformance tests. Evaluation: [`docs/VIDEO-EVALUATION.md`](docs/VIDEO-EVALUATION.md) |
| [`spec/profiles/mesh.md`](spec/profiles/mesh.md) | **Mesh profile 0.1** (RFCs [0007](rfcs/0007-mesh.md), [0009](rfcs/0009-mesh-generate-part.md) and [0015](rfcs/0015-mesh-camera.md)): `mesh.generate` (an image to a textured GLB), `mesh.rig` (a skeleton and skin weights, the geometry kept) and `mesh.generate_part` (a rigged part, hair first, read from a picture and a box and returned where its body is, with spring bones), glTF 2.0 binary with fixed axes, placement and scale, the facts every mesh reports, a preview still with every result, a warning (or refusal) for a flat "card", skeleton templates, the `supports` keys each model offer states, an offer's required attribution ("Built with DINOv3"), and the camera through which a model read the picture (`effective.camera`) |
| [`spec/profiles/motion.md`](spec/profiles/motion.md) | **Motion profile 0.1** (RFC [0016](rfcs/0016-motion.md)): `motion.capture`, a video of one person to a VRM Animation (`.vrma`) that any VRM character can play, with fixed axes, floor and rest pose, the span and the person to read, the facts every motion reports, a bone the model doesn't read left out, when each foot stays still (`contacts`), when the person was lost (`effective.lost`), the `supports` keys each model offer states, warnings, conformance tests |
| [`schemas/v0/`](schemas/v0/) | JSON Schemas (draft 2020-12) for every Base message, each profile's vocabulary and operations table, every profile's `supports` keys, and Audio's, Video's, Mesh's and Motion's job requests |
| [`examples/v0/`](examples/v0/) | Realistic messages, each validated against its schema |
| [`tools/`](tools/) | `validate.py` (schemas + examples + profile rules, no dependencies), `test_validator.py` (negative tests), `make_examples.py` |
| [`Package.swift`](Package.swift), `Sources/`, `Tests/` | **MESKit:**<br/>• **MESCore:** types, a schema validator, the Image, Audio, Video, Mesh and Motion tables, cue, WAV, frame-grid, GLB and VRM Animation helpers, the pairing code.<br/>• **MESEngineCore:** the engine core (jobs, spool, retention), no networking.<br/>• **MESEngineKit:** the engine side of Base on Hummingbird 2.<br/>• **MESClientKit:** the client side (discovery, pairing, jobs, events, grants).<br/>• **MESInProcess:** an in-process engine behind the client API.<br/>• **MESFormsUI:** SwiftUI forms rendered from descriptors, and `mes-forms-gallery`.<br/>• **MESEngineUI:** an engine app's own console (queue, enabled set of models, System monitor, menu-bar item), and `mes-console-gallery`.<br/>• **MESConformance:** the conformance suite and `mes-conformance`.<br/>• **`mes`:** the command-line client.<br/>• **MockEngineCore** and **`mes-mock-engine`.** |
| [`docs/BUILD-PLAN.md`](docs/BUILD-PLAN.md) | R0: the Swift SDKs, mock engine, conformance suite and `mes` CLI |
| [`docs/CONFORMANCE.md`](docs/CONFORMANCE.md) | The conformance catalogue: every BASE, IMAGE, AUDIO, VIDEO, MESH and MOTION test, and how to run them |
| [`rfcs/`](rfcs/) | How changes are proposed |

## Checking the documents

```bash
python3 tools/validate.py
```

```bash
python3 tools/test_validator.py
```

## Running the mock engine

```bash
swift run mes-mock-engine --port 17600
```

```bash
curl -s http://127.0.0.1:17600/mes/v0/operations
```

Use it from an agent over MCP. Each operation is a tool (`image_generate`, `image_fill`, …):

```bash
claude mcp add --transport http mes-mock http://127.0.0.1:17600/mes/v0/mcp
```

Paired mode (TLS and pairing), approving each pairing at the prompt:

```bash
swift run mes-mock-engine --paired --approve prompt
```

The `mes` command-line client finds, pairs with and drives any engine:

```bash
swift run mes discover
```

```bash
swift run mes run image.generate -i prompt="a lighthouse at dusk" -p size=1024x768
```

```bash
tools/smoke-cli.sh
```

Adapters and prompt enhancement (Base §6.3, Image §1.9 and §3.1). Generate's mock offer takes three adapters, and
`prompt_enhance: on` rewrites the prompt and reports the rewrite. `image.enhance_prompt` previews a rewrite so a client can
show and edit it before running:

```bash
curl -s http://127.0.0.1:17600/mes/v0/jobs -H 'Content-Type: application/json' -d '{"operation": "image.generate", "inputs": {"prompt": "a lighthouse"}, "params": {"prompt_enhance": "on"}, "adapters": [{"id": "mock-style", "strength": 0.5}]}'
```

```bash
swift run mes run image.enhance_prompt -i prompt="a lighthouse" -p target_model=mock
```

MESFormsUI renders an operation's controls from its descriptor: parameters by UI hint, model offers with their
licences, and extensions. The gallery shows every mock operation's form, with the request it makes:

Audio (Audio 0.1, Base §6.4, §6.5, §8.1, §11). The mock's `audio.speak` has three offers: preset voices, a cloning
model that streams, and a research one that's `named_only`. A request routes by what it uses, cues the model can't
perform are removed with a warning, and a clone can stream:

```bash
curl -s http://127.0.0.1:17600/mes/v0/operations/audio.speak/models/mock-presets/voices
```

```bash
curl -s http://127.0.0.1:17600/mes/v0/jobs -H 'Content-Type: application/json' -d '{"operation": "audio.speak", "inputs": {"text": "Hello [laugh] there [pause 1s] friend"}, "params": {"voice": "mock-tenor", "emotion": {"label": "happy"}}}'
```

From a client, MESClientKit lists voices (revalidated by ETag), keeps files as assets (`AssetLibrary` sends one again
when an engine has lost it) and reads a streamed output as chunks while the job runs, over SSE, the WebSocket or in
process. `mes` does the same; `--stream` writes the chunks to a WAV file as they arrive:

```bash
swift run mes voices audio.speak mock-presets
```

```bash
swift run mes run audio.speak -i text="Hello there." -i voice_ref=asset:clip.wav --stream
```

Separation (Audio §3.6, RFC 0006). The mock separates with a masked music separator (`vocals`, `instrumental`) and two
regenerating voice separators (`speaker`, `singing`, `voices`), one speaker picked by order or by words. Each stem is
an output named by it, the mixture's length; `JobResult.stems` and `downloadStems` read them by name:

```bash
swift run mes run audio.separate -i audio=take.wav -p stems='["speaker"]' -p speaker='{"saying":"pass the salt"}' -p quality=draft
```

Separation by description (RFC 0008). `mock-separator-described` is shaped like SAM-Audio: `describe` names the sound
in a few words, the outputs are `target` and `residual`, and `spans` say where the sound is heard or isn't. The offer
states its watermark (`supports.watermark`, a Base key), which `mes describe` and the forms show:

```bash
swift run mes run audio.separate -i audio=take.wav -p describe="dog barking" -p spans='[{"start_s":0.2,"end_s":0.8,"present":true}]'
```

Video (Video 0.1, RFC 0005). The mock's offers are shaped like the fleet's: two LTX-like tiers (one stage and two
stages, the 8k + 1 frame grid, sound at 48 kHz, a licence each user must accept), an open silent offer, SeedVR2- and
FlashVSR-like upscalers and a RIFE-like interpolator. A request names seconds and gets frames; one that hasn't accepted
the community licence is served by the open offer, or refused with `terms_not_accepted` when it names an LTX one:

```bash
curl -s http://127.0.0.1:17600/mes/v0/jobs -H 'Content-Type: application/json' -d '{"operation": "video.generate", "inputs": {"prompt": "a kite over green hills"}, "params": {"size": {"width": 256, "height": 256}, "duration_s": 1, "quality": "draft"}, "policy": {"accepted": ["LicenseRef-Mock-Video-Community"]}}'
```

```bash
swift run mes run video.interpolate -i video=clip.mp4 -p factor=2
```

Meshes (Mesh 0.1, RFC 0007). The mock's offers are shaped like TRELLIS.2 and SkinTokens: `mock-trellis` (every tier,
background removal, an atlas or vertex colours, under a licence whose attribution clients must show, and the picture's
camera in `effective.camera`, RFC 0015) and an open
vertex-colour offer generate an icosphere coloured from the picture, with a preview still; `mock-skintokens` and a
template rigger add a `vrm_humanoid` (or their own) skeleton and skin weights without moving a vertex. The extension
`x-mock.flat` makes a flat card, to see `flat_result` and `on_flat: fail`:

```bash
swift run mes run mesh.generate -i image=object.png -p max_faces=5120 -p placement=grounded -p size_m=1.8
```

```bash
swift run mes run mesh.rig -i mesh=object.glb -p skeleton=vrm_humanoid
```

Where something is, and one subject cut out (RFCs 0010 and 0011). `image.locate` returns boxes, best first, in shares
of the picture; the mock boxes each shape that stands out from the border's colour. A box goes as it is into
`image.matte`'s `subject`, which keeps the cut-out to that one thing (`mock-matte-plain` takes no subject and refuses
one):

```bash
swift run mes run image.locate -i image=picture.png -i prompt="the red ball" -p count=2
```

```bash
swift run mes run image.matte -i image=picture.png -p subject='{"box":{"x":0.1,"y":0.2,"width":0.4,"height":0.6}}'
```

MESCore's `LocatedBox` and `JobResult.boxes` read the result, and `ImageSubject` is a subject as a value; the kit keeps
an engine's boxes inside the image, best first and at most `count`, and warns `nothing_found` for an empty list.

A part made to fit a body (RFC 0009). `mock-hairdeck` is shaped like HairDeck: it needs the box around the head, makes
spring bones, an atlas or no texture, and cuts out an opaque picture; `mock-part-finder` takes no box and needs a
cut-out picture. Each writes a hair card on the body's head bone, in the body's coordinates, hung from a joint named
as the body's. The body is a `.vrm` or any rigged GLB:

```bash
swift run mes run mesh.generate_part -i image=character.png -i body=avatar.vrm -p subject_box='{"x":0.25,"y":0.1,"width":0.5,"height":0.4}'
```

MESCore's `GLB` reads and writes the files and computes their facts, and finds the bone of a body a part hangs from
(`bodyBone(for:)`: a VRM's humanoid head, else a node named like one); `SubjectBox` is the box as a value. The kit
fills an output's facts from its GLB and applies the flatness check to every engine's placed results (never to a part
or a rig). MESFormsUI's `MeshView` shows a mesh output to orbit, with its facts,
its attribution and the preview as fallback (SceneKit, from MESCore's reader: macOS has no GLB loader of its own), and
`MeshInputWell` takes a GLB or a `.vrm`; `ImageBoxPicker` is the `box` widget, a rectangle dragged on a picture for
`subject_box`, and the form shows a box or spring bones only where an offer takes them. MESClientKit's `downloadMesh`
fetches a result's GLB and preview together.

Motions (Motion 0.1, RFC 0016). The mock's offers read a drawn person: `mock-gem` (shaped like GEM-X: up to 60 s, a
still camera, a field of view, foot and hand contacts, no fingers, under a licence with an attribution) and
`mock-mocap-open` (up to 2 s, a moving camera, one person picked by a point, fingers, cuts noticed). The first command
writes a video to try them on:

```bash
swift run mes-conformance person wave.mp4
```

```bash
swift run mes run motion.capture -i video=wave.mp4
```

MESCore's `MotionFile` reads and writes the `.vrma` files, computes their facts and finds what breaks the profile's
conventions; `MotionContacts` and `JobResult.personLost` read the rest of a result. The kit fills an output's facts from
its file, checks spans and subjects before a run, and warns `person_lost` when an engine reports a gap. MESClientKit's
`downloadMotion` saves the clip as `.vrma`, with its contacts beside it.

MESFormsUI has a `VideoInputWell` (choose or drop a clip, play it, see its frames), a `VideoPlayerView` with the clip's
facts, a `FramePreviewStrip` for a file's thumbnails or a running job's stills (`FramePreviews`), and
`LicenseAcceptanceView` with `LicenseAcceptances`, which a form sends as `policy.accepted`.

```bash
swift run mes-forms-gallery
```

![Generate, rendered from its descriptor](docs/images/forms-image.generate-light.png)

MESEngineUI is an engine app's console, shared by every Pixel Agency engine (Engines-PRD ENG-9). An engine supplies an
`EngineConsoleBackend`: `MESEngineServer`'s operator API (every client's jobs, operator cancel, descriptor reload) and its
own catalog, downloads and memory. MESEngineUI supplies the rest:
- **Queue:** the job running now with its stage, step and elapsed time; what's waiting, in the order the slot takes it;
  recent results. Any job can be cancelled.
- **Models:** the engine's enabled set (`ModelEnablement`). Engines pick models themselves, by operation and tier, so the
  operator switches models on and off instead of loading them. Autoswitch shows what a request that names no model gets.
  Each model's card says what it does, how to name it (CLI, JSON, MCP), how to prompt it, its licence, its plugin and
  version, and its state on this Mac. Download fetches the weights without loading the model. An opt-in model asks for
  its terms to be accepted first, and runs only when named. The enabled set persists through a `ModelEnablementStore`:
  a JSON file by default, or the engine's own database.
- **Plugins** (for engines whose models come as plugins, such as Gaea; the engine attaches an `EnginePluginBackend`): add
  a plugin by its Git repo URL, see its version and whether a newer release exists, update it, roll it back, and switch
  the plugin or any of its models on and off. A plugin signed by a team the engine doesn't trust yet asks the operator
  first, and the trusted teams are listed and can be removed.
- **System:** live CPU, GPU, memory, disk and sensors, from Nativ's system monitor. The engine's footprint is this
  process, or a host and its worker processes (`EngineProcessSource`): one row per process and their total, each read
  with `proc_pid_rusage`, or supplied by the engine. The `SystemSensors` trait (on by default) reads temperatures, fans
  and power through private interfaces. An App Store build turns it off and keeps thermal pressure.
- **Menu bar:** the engine's icon with its active-job count, or live CPU, GPU and memory readings; its menu shows the running
  job, what's waiting and what's in memory.
- **The engine's own update:** an engine that learns of a newer version of itself sets `console.engineUpdate` (and
  `engineUpdateStaged` once it's downloaded and waiting for the queue to empty) and `console.onEngineUpdate`, its own
  action. The console then shows a banner above every page with the version, a Release Notes link and an Update button;
  the menu-bar icon carries a dot and its menu an "Update to …" item above "Open Queue". A plugin backend that throws
  `EngineUpdateRequired(neededVersion:)` from an add gets the same button on the Add a Plugin sheet. With no update set,
  none of it shows.

The gallery runs it over the mock engine, with jobs arriving every few seconds. The mock's models come in two mock
plugins, and two real worker processes hold memory, so the Plugins page and the System page's per-process memory work
as they do in Gaea. It also shows an update of the engine itself; the Engine Update menu switches between none,
available and staged, and adding `example/needs-newer-engine` on the Plugins page shows the sheet's update button:

```bash
swift run mes-console-gallery
```

![The Plugins page over the mock plugins](docs/images/console-plugins-light.png)

![The System page's memory across the host and two worker processes](docs/images/console-system-memory-light.png)

![The banner for the engine's own update, above the Plugins page](docs/images/console-engine-update-light.png)

`--snapshot <dir>` renders the Plugins, Models and System pages offscreen, then the engine's update (available, staged
and none), in light and dark, then quits:

```bash
swift run mes-console-gallery --snapshot /tmp/mes-console
```

A client that knows several engines, such as several Gaea servers on a LAN, chooses one for each job with
`EnginePicker`. It keeps the paired servers that offer the operation and the named model, prefers one with the model in
memory and a short queue, and lets the app pin a server:

```swift
let picker = EnginePicker(candidates: EngineCandidate.available(pairings: saved, discovered: found))
await picker.setPin(.prefer("eng_studio"))
let (engine, job) = try await picker.run(request)
```

Test an engine against the spec (the report lands in `mes-conformance-report/`):

```bash
swift run mes-conformance engine http://127.0.0.1:17600/mes/v0
```

Test a client against a scenario-mode mock engine (`mes` by default, or any CLI with `--command`):

```bash
swift run mes-conformance client
```

```bash
swift test
```

## Serving an engine from Swift

```swift
let server = MESEngineServer(engine: MyEngine(), configuration: config)
try await server.run { port in print("listening on \(port)") }
```

In an engine process, SIGTERM or SIGINT stops the server gracefully: requests in flight get
`config.shutdownGracePeriod` (5 s), then `run` returns. An app that embeds the server sets
`config.handlesShutdownSignals = false` and stops it by cancelling the task. Otherwise the signal stops only the
server, and the app keeps running without it.

## Licences

- **Code, schemas, examples and tools:** Apache-2.0 ([LICENSE](LICENSE)).
- **Specification prose** (`spec/`, `docs/`, `rfcs/`): CC-BY-4.0 ([LICENSE-docs.md](LICENSE-docs.md)).

## Relationship to Pixel Agency

MES is neutral. Gaea, Gaea Lab and Pixel Agency's apps (Desktop, Lite) are engines and clients like any other, with no
private extensions. The decisions behind the spec are in the Pixel Agency PRD set
(`ml(x)/PixelAgency/Docs/`, D-1, D-2, D-12).
