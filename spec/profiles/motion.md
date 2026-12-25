# Media Engine Specification — Motion profile

| | |
|---|---|
| **Profile** | `motion` |
| **Version** | 0.1 (draft) |
| **Requires** | [Base](../base.md) 0.1, with what each offer supports (§6.4), licence attribution (§10.2) and the `motion` kind and its facts ([RFC 0016](../../rfcs/0016-motion.md)) |
| **Schemas** | [`schemas/v0/profiles/motion/`](../../schemas/v0/profiles/motion/) |
| **Sources** | [RFC 0016](../../rfcs/0016-motion.md); [VRM Animation 1.0](https://github.com/vrm-c/vrm-specification/tree/master/specification/VRMC_vrm_animation-1.0); GEM-X (`mlx-gemx-swift`, AB-P-0022) |

The Motion profile defines one operation: reading how a person moves in a video, as a clip that any humanoid character
can play. It defines how motions travel (VRM Animation 1.0, a glTF 2.0 binary), which way the person faces and where
they stand, the facts each result reports, and the facts each model offer states about itself. An engine that offers
the operation MUST honour its required inputs, outputs and behaviour.

**Why normalized.** Every motion model has a skeleton, axes, units and a rest pose of its own. A client asks for the
motion of the person in this video and gets one kind of file, whatever model ran: named bones, metres, a T-pose at
rest, and the floor at zero.

**Not in Motion 0.1.** Several people at once, faces, text → motion, motion to a character's own file, and BVH or FBX
come later or stay outside (§7).

## 1. Conventions

1. **Format.** A motion is a VRM Animation 1.0 file (`.vrma`), sent as `model/gltf-binary`: one JSON chunk and one BIN
   chunk, nothing external, `VRMC_vrm_animation` in `extensionsUsed` with `specVersion` `"1.0"`, and no
   `extensionsRequired`. It holds exactly one animation. A client saves it with the extension `.vrma`. The output's
   `kind`, not its media type, tells it from a mesh.
2. **Bones.** `humanoid.humanBones` names the bones by VRM 1.0's names. Each has one rotation track, and the hips have
   one translation track as well; nothing else is animated and nothing is scaled. VRM's fifteen required bones
   ([`vocabulary.schema.json`](../../schemas/v0/profiles/motion/vocabulary.schema.json) `$defs/required_bone`) MUST be
   there. **A bone the model doesn't read is left out of the file**, so that whoever plays it keeps their own: fingers
   are in it exactly when the offer states `supports.fingers`, and the engine MUST NOT fill a bone with a still pose
   to complete the list.
3. **Axes and units.** glTF's: right-handed, +Y up, metres. The person's left is +X when they face +Z.
4. **Where they stand.** The floor is Y = 0. At the first key the hips are over the origin (X = 0, Z = 0). +Z points
   at the camera as it stood at the start of the span, along the floor: someone who faces the camera faces +Z.
5. **The rest pose** is a T-pose facing +Z, its feet on the floor, with every node unturned. The hips' height in it is
   this person's, so a player scales the hips' translation by its own character's hips' height over that one.
6. **Time.** The first key is at 0, the start of the span that was read. Keys are evenly spaced at `fps`, every track
   has a key at each of them, and rotations between keys are interpolated linearly. A quaternion MUST have the sign that
   turns the short way from the one before it.
7. **Facts.** Every `motion` output reports `fps`, `frames` (its key times), `duration_s` (`frames` / `fps`) and
   `bones` (the humanoid bones with a rotation track), and the file agrees with them (Base §10.1).
8. **Input videos** follow Video §1.1: the containers and codecs, and the rotation the file asks for, applied first.
   "The upright picture" below means that picture. Sound is ignored. A video the engine can't read is 422
   `input_invalid` with `param: "video"`.
9. **AI-content disclosure.** Base §10.2 rules 1 to 3 apply, and the marking is a MUST: `asset.extras.mes.ai_generated`
   is `true` and `asset.extras.mes.model` is the model's title.
10. **Licence attribution.** When the model's licence has an `attribution`, the file carries it in `asset.copyright`,
    and the licence's `notice` and id in `asset.extras.mes`, as Mesh §1.12 has it.

## 2. Vocabulary

Parameters for these concepts MUST use these names and shapes
([`vocabulary.schema.json`](../../schemas/v0/profiles/motion/vocabulary.schema.json)). Model-specific knobs go in
extensions (Base §6.2).

| Name | Type | Meaning | Gate |
|---|---|---|---|
| `start_s`, `end_s` | number, seconds | The span of the video to read. Absent: its beginning, its end | – |
| `subject` | `{time_s?, x, y}` | A point on the person to follow, in shares of the upright picture from its top-left corner, at a moment of the video (absent: the start of the span) | `supports.subject` |
| `camera` | `still` · `free` | Whether the camera stands still or moves. Absent: the offer's first | `supports.camera` |
| `fov_x_deg` | number, 0 to 180, neither included | The horizontal field of view the video was filmed with. Absent: the engine's own assumption | `supports.fov` |

There is no `seed`: a motion is read from the video, not made up. An offer whose result still varies between runs
states `supports.deterministic: false`.

## 3. Operations

The required inputs, outputs and parameters are listed in
[`operations.json`](../../schemas/v0/profiles/motion/operations.json), which the conformance suite reads.
[`job-request.schema.json`](../../schemas/v0/profiles/motion/job-request.schema.json) validates a Motion job request
against it.

| Operation | Inputs | Parameters (vocabulary) | Outputs | Required behaviour |
|---|---|---|---|---|
| `motion.capture` | `video` (video, required, 1) | `start_s`, `end_s`, `subject`, `camera`, `fov_x_deg` | `motion` (motion, 1); `contacts` (data, 0 or 1) | How one person in the video moves, as a clip (§3.1) |

### 3.1 Capturing a motion

`capture` reads the motion of one person in `video`.
- **The span.** `start_s` to `end_s`, in seconds of the video. An `end_s` that isn't above `start_s` is 400
  `invalid_request`. A span that reaches past the video's end, or is longer than the offer's `limits.max_duration_s`,
  is 422 `out_of_limits`; for a request without one, that is the whole video's length. The engine MUST NOT shorten a
  span to fit. `effective.start_s` and `effective.end_s` report what was read.
- **The person.** With `subject`, the person at that point at that moment. The point's `x` and `y` are shares from 0 to
  1, and anything else is 400; so is a `time_s` outside the span the request gives. A `time_s` past the video's end is
  422 `out_of_limits`. Without `subject` the engine picks (the largest person, say), and warns `several_people` when
  others were in view, so the client can point at the one it meant.
- **Nobody there.** When there is no person in the span, or none at `subject`, the job fails with 422 `input_invalid`,
  `reason: "person_not_found"` and `param`: `video`, or `subject` when somebody else is there.
- **Losing them.** When the person leaves the picture or the engine loses them for part of the span, the clip still
  covers the whole span: the engine carries the motion over the gap as well as it can, reports the gaps in
  `effective.lost` (`[{start_s, end_s}]`, in seconds of the video, in order, not overlapping, inside the span) and
  warns `person_lost`. The warning and the field come together, never one alone.
- **Cuts.** The operation reads one shot. An offer that states `supports.cuts` notices a cut in the span and warns
  `cut_found`. Without that key the engine makes no promise about a video with cuts: it may follow somebody else after
  one and not know. A client SHOULD say so, or send single shots.
- **The camera.** With `still` the engine takes the camera as standing still, and a camera that does move shows up in the
  person's path and in the way they face. With `free` it works out how the camera moved and takes that out.
  `effective.camera` reports which. `effective.fov_x_deg` reports the field of view an offer with `supports.fov` used.
- **The path.** With `supports.world_path` the hips travel through the room as the person did. Without it they stay over
  the origin and only their height is read.
- **Contacts.** An offer that states `supports.contacts` returns the second output, `contacts`: a JSON value
  ([`$defs/contacts`](../../schemas/v0/profiles/motion/vocabulary.schema.json)) `{fps, frames, bones, still}`, with the
  motion's own `fps` and `frames`. `still[frame][i]`, from 0 to 1, is how sure the model is that `bones[i]` stays where
  it is until the next frame. A player uses it to keep a foot from sliding on a character with other proportions. A
  descriptor lists the output when any of its offers makes it, with `min` 0 when one doesn't. Its `value` is inline when
  it fits (Base §10.1), and the file has it always.
- **`effective`** reports `start_s`, `end_s` and `camera`, and `subject`, `fov_x_deg` and `lost` as above.
- **Progress phases**, where an engine reports them: `track`, `points`, `features`, `motion`, `export`.

**Variants and versions.** A motion is a new thing made from a video, so clients store it as its own item.

## 4. What each offer supports

### 4.1 `supports` keys

Model offers state what they support with `supports` (Base §6.4). Base defines `stream`, `seed`, `voices` and
`watermark`; the Motion profile defines these.
[`supports.schema.json`](../../schemas/v0/profiles/motion/supports.schema.json) types them.

| Key | Type | Absent | Class |
|---|---|---|---|
| `subject` | boolean | `false` | Gate: `subject` |
| `camera` | `[still · free]` | `[still]` | Gate: `camera`. The first is the offer's default |
| `fov` | boolean | `false` | Gate: `fov_x_deg` |
| `fingers` | boolean | `false` | Fact: the motion has finger tracks |
| `contacts` | boolean | `false` | Fact: the result has `contacts` |
| `world_path` | boolean | `false` | Fact: the hips travel through the room |
| `cuts` | boolean | `false` | Fact: the offer notices cuts, and warns `cut_found` |
| `deterministic` | boolean | `false` | Fact: the same request gives the same motion |

### 4.2 Limits

| Field | Meaning |
|---|---|
| `max_duration_s` | The longest span one request may read (Base's field) |
| `max_width`, `max_height`, `max_megapixels` | The largest picture (Base's fields) |

## 5. Warnings

The profile adds these warning codes to Base's:

| Code | When |
|---|---|
| `person_lost` | The person was lost for part of the span; `effective.lost` says when (§3.1) |
| `several_people` | Others were in view, and the request didn't say whom to follow (§3.1) |
| `cut_found` | The span has a cut in it (§3.1) |

**Error reasons** (Base §12): `person_not_found`, with `input_invalid`: there is no person to read in the span, or none
where `subject` points.

## 6. Conformance (MOTION-nnn)

An engine conforms to Motion 0.1 when:
- the descriptor lists the required input and outputs (`operations.json`);
- the parameters it exposes use the vocabulary names, and its offers' `supports` the keys of §4;
- these tests pass. Each runs on every offer that isn't `named_only`, at its cheapest tier. The video is one the suite
  draws: a person facing the camera, waving one arm and then the other, 240×320, 36 frames at 24 fps. The video with
  nobody in it is the same room, empty.

| Test | Checks |
|---|---|
| MOTION-001 | The descriptor matches the operations table: the required input and output of the right kinds, only vocabulary parameters |
| MOTION-002 | Offers' `supports` keys have the profile's types and their limits are the profile's fields; the descriptor lists `contacts` exactly when an offer makes it |
| MOTION-003 | A motion is a VRM Animation 1.0 GLB by §1.1 and §1.2: one JSON and one BIN chunk, nothing external, no `extensionsRequired`, one animation, one rotation track per bone, the hips' translation and nothing else, the required bones present, fingers exactly when the offer states them |
| MOTION-004 | Facts and time: `fps`, `frames`, `duration_s` and `bones` are reported and the file agrees; keys start at 0 and are evenly spaced; the clip is as long as the span, to within two frames |
| MOTION-005 | Where they stand: a T-pose at rest with its feet on the floor, the hips over the origin at the first key, unit quaternions that turn the short way, and a person who faces the camera faces +Z (to within 45°) |
| MOTION-006 | The span: `start_s` and `end_s` give a clip that long and are reported in `effective`; `end_s` not above `start_s` is 400; a span past the video's end is 422, and so is one longer than `max_duration_s` where the suite can make one |
| MOTION-007 | Nobody there: the empty room fails with `input_invalid` and `reason: "person_not_found"`; bytes that aren't a video are `input_invalid` |
| MOTION-008 | `subject`: a point outside the picture is 400; an offer without `supports.subject` refuses one with 422; an offer with it follows the person at the point, reports the point, and finds nobody at an empty corner; two people without a `subject` warn `several_people` |
| MOTION-009 | `camera` and `fov_x_deg`: a value the named offer doesn't list, or any `fov_x_deg` to an offer without `supports.fov`, is 422; what ran is in `effective` |
| MOTION-010 | `contacts` comes exactly when the offer states it, matches `$defs/contacts`, and has the motion's `fps` and `frames` and a number for each bone in each frame |
| MOTION-011 | `person_lost` and `effective.lost` come together, and the gaps are in order and inside the span |
| MOTION-012 | Disclosure and licences: the file says `ai_generated` and the model in `asset.extras.mes`; an offer's `attribution` is in its `asset.copyright` |

Base's tests of what each offer supports (BASE-014 to BASE-018) and of users' acceptance (BASE-019) run on the
operation too.

## 7. Later, and outside

- **Later:** several people in one job (one motion each), fingers from a hand model beside the body's, the face and the
  eyes (VRM Animation has tracks for both), text → motion, fitting a motion to a character, `fps` as a parameter, and
  watching for cuts as a requirement.
- **Outside MES:** playing a motion, editing it, and fitting it to a character's proportions, which are the client's.
  BVH and FBX are written by the client from the clip.
