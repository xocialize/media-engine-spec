# RFC 0016: A Motion profile, `motion.capture`, and the `motion` kind

| | |
|---|---|
| **Status** | Discussing (2026-12-25). The operator chose the profile and the operation's place in it (AB-D-0354); the shape below is built and tested on a branch, and is accepted when it is released |
| **Affects** | Base 0.1 (§6, §10.1, §12, §18); a new profile, Motion 0.1; `common.schema.json`, `job.schema.json`; the operations table's shape (an output a descriptor may leave out); MESKit; the mock; the conformance suite (MOTION-001 to MOTION-012) |
| **Author** | xocialize |
| **Context** | AB-A-0438, from the GEM-X port (AB-P-0022): a model that reads a person's movement from an ordinary video |

## Problem

Models that turn a video of a person into the movement of a skeleton now run on a Mac. MES has no way to ask for that.
None of its operations takes a video and gives a motion, and none of its kinds says "a motion":

- As a `video` operation (`video.capture_motion`) the result would have to travel as `data`, a file with no facts. A
  client couldn't tell from the descriptor that it can play the result, or from the result how long it is.
- As a `mesh` output it would break Mesh's own rules. A clip has no triangles, so it has no vertices, faces or bounds to
  report, and every mesh result comes with a preview still.
- `video.analyze`-like answers in text carry nothing a character can play.

Each model also has its own skeleton, axes, units and rest pose. Without a rule, every client would have to know which
model ran before it could use the result.

## Proposal

A new profile, **Motion 0.1** ([`spec/profiles/motion.md`](../spec/profiles/motion.md)), with one operation, and a new
kind in Base.

### Base: the `motion` kind

- §6 and §18: `motion` joins the input and output kinds. A client that doesn't know it treats it as `data`, as Base
  already says: a file to download.
- §10.1: a `motion` output reports `duration_s`, `fps`, `frames` and `bones`, all REQUIRED. `bones` is new: the number of
  humanoid bones with a rotation track. The other three are Base's own, meaning what they mean for a video.
- §12: profiles' reasons gain Motion's `person_not_found`, for `input_invalid`.

### Motion: the file

A motion is a **VRM Animation 1.0** file: a glTF 2.0 binary with one animation over VRM's humanoid bones. It is an open
format, it names its bones, it says how to play a clip on a character with another rest pose, and players exist. The
profile fixes what the format leaves open: metres from the floor, the hips over the origin at the start, +Z towards the
camera, a T-pose at rest with the person's own hips' height, and evenly spaced keys from 0.

**A bone the model doesn't read is left out.** A model without hands must not send still hands, since a player can't
tell those from hands held still. The required bones of VRM 1.0 are always there.

The media type is `model/gltf-binary`, as for a mesh; VRM registers none for `.vrma`. The `kind` tells them apart, and a
client saves a motion as `.vrma`.

### Motion: `motion.capture`

`video` in; `motion` out, and `contacts` where the offer makes them. Parameters: the span (`start_s`, `end_s`), whom to
follow (`subject`), and what is known of the camera (`camera`, `fov_x_deg`). Profile §3.1 has the rules. The ones that
took a decision:

- **Nobody in the video is a failure**, 422 `input_invalid` with `reason: "person_not_found"`. `image.locate` answers an
  empty list, because an empty list is a true answer to "where is it?". There is no such thing as an empty motion, and
  Base requires at least one output of a job that succeeds.
- **Losing the person is a warning.** A person who steps out of the picture for a second doesn't spoil a minute of video.
  The clip covers the whole span, and `effective.lost` says which parts not to trust.
- **Cuts are stated, not promised.** The first model for the operation follows whoever it finds after a cut and can't
  always tell. Rather than require what no engine does yet, an offer that notices cuts says so with `supports.cuts`, and
  a client warns its user about the others.
- **The span is never shortened.** An offer that reads 60 seconds refuses 61. A clip that silently stopped early would
  look like a result.
- **`contacts` is an output the offer may not make.** The operations table marks it `required: false`: a descriptor lists
  it only when one of its offers makes it. It is data for keeping feet from sliding, which the VRM Animation file has no
  place for.

### The operations table

`operations.schema.json` gains `required` on an output, as inputs have it. Absent, it is `true`, so the other profiles'
tables mean what they did.

## Compatibility

Additive. No existing operation, kind or field changes. An engine that doesn't offer Motion is unaffected. An older
client sees an operation it doesn't know and an output kind it treats as `data`. MESKit's `Kind` gains a case, so a
client written against an older MESKit that switches over every kind needs a new case when it upgrades, as with `mesh`.
MESKit goes from v0.20.1 to v0.21.0.

## Conformance

MOTION-001 to MOTION-012 (profile §6), run against the mock engine and any other. The suite draws its own video of a
person, simple but whole, which ordinary person detectors find; no file ships with it. It checks the format, the axes,
the facts, the span and the refusals. It doesn't check how well a model reads a body, since a drawn figure can't show
that.

## Alternatives considered

- **`video.capture_motion`, in the Video profile.** One more entry beside five others, and the least work. But Video's
  conventions are about pictures and sound, the result would be `data`, and an operation that makes a motion from words
  would have no home later.
- **A `data` output.** Nothing new in Base, and nothing a client can rely on either: no facts, no kind to show a player
  for.
- **BVH or FBX.** BVH has no standard bone names, units or axes. FBX is closed. A client can write either from the clip.
- **The model's own skeleton.** Exact for one model and different for the next. What VRM's skeleton can't hold is small:
  a second neck joint, for GEM-X, which moves the head by a few millimetres.
- **A preview, as Mesh has.** A still says little about a motion, and a video of it needs a character to show it on, which
  is the client's choice. It can be added as an optional output.
- **Succeeding with a warning when nobody is there.** Base needs an output, and an invented still pose is worse than an
  answer that says why there is none.
- **Requiring that cuts are noticed.** Right in the end, and too early: see §7 of the profile.
