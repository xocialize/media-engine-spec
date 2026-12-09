# RFC 0015: The camera through which mesh.generate read the picture

| | |
|---|---|
| **Status** | Accepted (2026-12-09); amended in v0.20.1: a camera that doesn't map to the picture is left out with `camera_unavailable` |
| **Affects** | Mesh 0.1 (§3.1, §4.1, §5, §6); `supports.schema.json`, `vocabulary.schema.json`; MESCore; the schema validators (`exclusiveMaximum`); the mock; the conformance suite (MESH-019) |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0396, for vrmx-studio's AB-A-0394: a garment drawn on a known-camera render of a reference body, made into a mesh by Pixal3D and put back on that body by the camera alone |

## Problem

Some image-to-3D models read the picture through a pinhole camera. Pixal3D (gaea-plugin-trellis2's `pixal3d-1024`
and `pixal3d-1536`) follows the photo through a camera whose field of view the client may set (`x-pixal3d.fov`). Its
package already returns that camera: the field of view, and view 0's camera-to-world matrix in the mesh's frame. The
crop of the picture the model actually looked through is coming from mlx-3d (AB-A-0395).

Mesh 0.1 has nowhere to put either. §1.3 puts the object in its own frame (+Y up, facing +Z), §1.4 moves and scales
it, and nothing tells the client where the picture's camera now is. A client that drew the picture with a camera of
its own, such as vrmx-studio rendering its reference body in T-pose and drawing a garment on it, can't line the mesh up
with that render, so it can't put the garment back on the body or measure it.

## Proposal

### Mesh §3.1: `effective.camera`

A `mesh.generate` result from an offer that states `supports.camera: true` reports, in `effective`, the camera through
which the model read the picture:

```json
"camera": {
  "fov_x_deg": 40,
  "to_mesh": [1, 0, 0, 0,   0, 1, 0, 0.1,   0, 0, 1, 2.6,   0, 0, 0, 1],
  "crop": [-12.5, 30, 281, 281]
}
```

- **`to_mesh`** is the camera-to-world matrix, 16 numbers, **row-major**: the translation is at indices 3, 7 and 11,
  and the last row is `0, 0, 0, 1`. (glTF's node `matrix` is column-major, so a client that writes it into a glTF
  node transposes it.)
  - **"World"** is the returned file's scene frame: the coordinates in which the file's default scene puts its
    meshes, after every node transform. That is after everything the engine did to the model's result: its axis fix
    and the §1.4 placement and scale, whether the engine moved the vertices or added a root node.
  - **glTF's camera convention:** the camera sits at the origin of its own frame, looks down its −Z with +Y up, and
    +X is to the right of the picture.
  - **It stays rigid.** Its upper 3×3 is a rotation (orthonormal, determinant +1). Placement is a uniform scale `s`
    and a translation `t`, so a camera at `c` in the model's frame is at `s·c + t` in the file, and its rotation is
    unchanged. The scale is never folded into the matrix.
- **`crop`** is `[x, y, w, h]`: the region of the input picture that the image plane spans, in pixels of the upright
  input as the client sent it (Image §1.1's orientation applied), from its top-left corner. The numbers needn't be
  whole. `w` and `h` are > 0. The region may reach past the picture's edges (a negative `x`, say), where the model
  padded it. It is the picture as sent that counts, never a cut-out or a resized copy the engine made.
- **`fov_x_deg`** is the horizontal field of view, in degrees, 0 < `fov_x_deg` < 180, spanning the crop's width.

**The pinhole these define.** Pixels are square, the principal point is the crop's centre, and the top of the picture
is the camera's +Y. In the input's pixels:

```
fx = fy = (w / 2) / tan(fov_x_deg / 2)        cx = x + w / 2        cy = y + h / 2
```

A point `p` of the file's scene is at `q = inverse(to_mesh) · p` in the camera's frame. It is in front of the camera
when `q.z < 0`, and it lands at `u = cx + fx · q.x / −q.z`, `v = cy − fy · q.y / −q.z` in the picture.

**When it is reported.** Every successful `mesh.generate` job on an offer that states `supports.camera: true`
reports `effective.camera`, or says why it can't. An offer that doesn't state it doesn't report one. The camera is a
fact of the run, not a request: it follows `x-pixal3d.fov` or whatever else set it, and the client reads what ran.

**When no camera maps to the picture** (amended in v0.20.1). A model can run without reading the picture through its
camera: Pixal3D, when the matte finds no object in an opaque picture, stretches the whole picture to a square, and no
pinhole maps that onto the image plane. The job still succeeds, since the mesh is still a mesh of the picture. It
reports no `effective.camera` and warns **`camera_unavailable`**, saying why. An engine MUST NOT report a camera that
doesn't map the picture as above, and MUST NOT warn `camera_unavailable` beside a camera. A client that needs the
camera can retry with a cut-out picture or another seed.

### Mesh §4.1: `supports.camera`

A new key, `supports.camera` on `generate` offers: boolean, absent `false`, a **Fact**: the offer reads the picture
through a pinhole camera and reports it. There is no request parameter, so it gates nothing; a client that needs the
camera names an offer that states it.

### Schemas and kits

- `supports.schema.json`: `generate_supports.camera`, boolean.
- `vocabulary.schema.json`: `$defs/camera`, the shape of `effective.camera` (not a parameter): closed, the three keys
  required, `to_mesh` 16 numbers, `crop` 4, `fov_x_deg` in (0, 180). The schema can't say the matrix is rigid; the
  kit and the suite check that.
- The two schema validators (MESCore's and `tools/validate.py`) gain `exclusiveMaximum`.
- Mesh §5: the warning `camera_unavailable` (v0.20.1).
- MESCore: `MeshProfile.SupportsKey.camera`, `MeshProfile.Effective.camera`, `MeshProfile.WarningCode.cameraUnavailable`
  (v0.20.1), and `MeshCamera`: read and written as
  JSON, `problems` (the shape and the rigidity), `placed(scale:offset:)` (the camera after §1.4's placement, the one
  implementation of `s·c + t`), the intrinsics, and `project(_:)` (the formula above).
- The mock: `mock-trellis` states `supports.camera: true` and reports a camera in front of the object, its crop a
  padded square around the cut-out (past the picture's edges for the suite's ball), composed through its own
  placement with `placed(scale:offset:)`. `mock-mesh-open` states nothing.

### Not proposed

- **Several views of one object** (§7). vrmx-studio asked about posed views (front, back, left, right, a camera
  each). Each view would carry a camera like this one, but views are inputs, and that is a larger change. It stays
  "later".
- **A request parameter for the camera.** A model's own field of view stays its extension (`x-pixal3d.fov`). A
  vocabulary `fov_x_deg` parameter is additive once a second model takes one.
- **The camera on `generate_part` or `rig`.** A part comes back in the body's coordinates (§3.3) and a rig keeps its
  input; neither has a picture's camera to report yet.
- **Distortion.** A pinhole is all the models have.
- **Failing a job that has no camera** (`input_invalid`, a reason such as `no_subject`), asked as option (b) in
  AB-A-0396. The mesh is still useful, a client that doesn't need the camera would lose it, and the warning tells one
  that does why it is missing.

## Compatibility

Additive. An offer that doesn't state `supports.camera` is unchanged and still conforms: MESH-019 is skipped.
v0.20.1 relaxes the rule for a run that has no camera to report, and adds a warning code; a client that read v0.20.0
as "always a camera" checks for `effective.camera` before using it. A client
that ignores `effective.camera` is unchanged. An engine that states the key takes on the shape, the frame and the
rigidity. The minor version is bumped: v0.20.0.

## Conformance

**MESH-019**, when a `generate` offer states `supports.camera: true`. Every such offer runs, named (named-only offers
included, since the models that read a camera often are), at its cheapest tier and fewest faces:
- `effective.camera` is present and valid against `$defs/camera`, and the matrix is rigid (last row `0 0 0 1`, the
  3×3 orthonormal with determinant +1, to 1e-3). Or, from v0.20.1, it is absent and the job warns
  `camera_unavailable`; then the checks below that need a camera are skipped for that offer. A camera beside
  `camera_unavailable`, or neither, fails.
- The centre of the mesh's bounds is in front of the camera (`q.z < 0`). A matrix in the model's frame, before
  placement, or transposed, fails this for the suite's ball.
- Where the offer is deterministic and the descriptor takes `placement` and `size_m`, a second run with the same seed,
  `grounded` and `size_m: 2`, has the same rotation and the camera at the same place relative to the bounds, scaled:
  `(c₂ − centre₂) / longest₂ = (c₁ − centre₁) / longest₁`, to 1e-3. That is the placement composed into `to_mesh`.
- A `generate` offer that doesn't state the key reports no `effective.camera`.

## Alternatives considered

- **Intrinsics (`fx, fy, cx, cy`) in the input's pixels** instead of `fov_x_deg` and `crop`. They carry the same
  information when pixels are square. The crop says more plainly what the model looked at, and a field of view is what
  Pixal3D takes and returns. The formula above converts.
- **The world-to-camera (view) matrix.** The camera-to-world matrix is what the package returns and what a glTF camera
  node holds; its inverse is one call.
- **A glTF `camera` node in the file.** It would travel with the file, but §1.1 keeps the file to the mesh, a viewer
  would open on that camera rather than its own, and the crop has no place in glTF. A client that wants the node makes
  it from `effective.camera`.
- **The matrix in the model's own frame, with the placement beside it.** Every client would compose the two, and get
  it wrong in its own way. The engine knows its placement; Gaea also reports it, host-only, as `x-gaea.placement`.
- **The scale folded into the matrix.** It would no longer be a camera pose, and a glTF camera node can't take it.

## Decision

Accepted on 2026-12-09, for Gaea's AB-A-0396. It landed in MESKit v0.20.0, and v0.20.1 added `camera_unavailable`
for the run Gaea found with no camera to report (option (a) of AB-A-0396's question). Gaea composes its placement root into
`to_mesh`, and gaea-plugin-trellis2 passes the package's camera and crop through GPP once mlx-3d adds the crop
(AB-A-0395).
