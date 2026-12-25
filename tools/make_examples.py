#!/usr/bin/env python3
"""Writes examples/v0/*.json: realistic MES messages that tools/validate.py checks against the schemas.

The values are illustrative. Model defaults (Z-Image Turbo: 8 steps, guidance 0; Klein 4B: 4 steps, guidance 1.0)
come from the ML[X] Image Server catalog; hashes and ids are made up but well-formed.
"""
import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "examples" / "v0"
H = lambda s: hashlib.sha256(s.encode()).hexdigest()  # noqa: E731

MIT = {"spdx": "MIT", "commercial_use": True,
       "terms_url": "https://huggingface.co/inclusionAI/Ming-Image-0.1-Design-Layer/blob/main/LICENSE"}
APACHE = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://www.apache.org/licenses/LICENSE-2.0"}
QWEN_RESEARCH = {"spdx": "LicenseRef-Qwen-Research", "commercial_use": False,
                 "terms_url": "https://huggingface.co/Qwen/Qwen-Image-2.1/blob/main/LICENSE",
                 "notice": "Research or evaluation use only.", "accepted_required": True}
ENGINE = {"id": "eng_6f1c2a", "name": "Studio Image Engine", "implementation": "pixel-agency-image-engine", "version": "0.1.0"}

examples = {
    "engine-info.json": {
        "id": "eng_6f1c2a",
        "name": "Studio Image Engine",
        "implementation": {"name": "pixel-agency-image-engine", "version": "0.1.0",
                           "url": "https://github.com/xocialize/pixel-agency-image-engine"},
        "base_versions": ["0.1"],
        "profiles": [{"id": "image", "versions": ["0.1"]}],
        "auth": "paired",
        "tls": {"fingerprint_sha256": H("engine-cert")},
        "features": ["uploads", "grants", "sse", "websocket", "mcp", "previews", "pairing"],
        "limits": {"max_upload_bytes": 268435456, "max_inline_bytes": 8388608, "max_queued_jobs_per_client": 32},
        "retention": {"outputs_ttl_s": 3600, "job_record_ttl_s": 86400},
    },
    "pairing-request.json": {"client_id": "cli_9a7b", "client_name": "Sam's Desktop",
                             "client_key": "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE4x7", "client_nonce": "q1w2e3r4t5y6u7i8o9p0a1s2d3f4g5h6"},
    "pairing-created.json": {"pairing_id": "pair_31f0", "engine_nonce": "z9x8c7v6b5n4m3l2k1j0h9g8f7d6s5a4",
                             "expires_at": "2026-10-09T18:05:00Z"},
    "pairing-approved.json": {"token": "mes_tok_" + H("token")[:40], "client_id": "cli_9a7b"},
    "operations-image-fill.json": {
        "etag": "\"ops-" + H("ops")[:12] + "\"",
        "operations": [{
            "operation": "image.fill",
            "profile": "image",
            "profile_version": "0.1",
            "title": "Generative fill",
            "summary": "Fill the white part of the mask; everything else stays exactly as it was.",
            "inputs": [
                {"name": "image", "kind": "image", "required": True, "max": 1,
                 "media_types": ["image/png", "image/jpeg", "image/heic"]},
                {"name": "mask", "kind": "mask", "required": True, "max": 1, "media_types": ["image/png"]},
                {"name": "prompt", "kind": "text", "required": False},
            ],
            "params": {
                "type": "object",
                "additionalProperties": False,
                "properties": {
                    "quality": {"enum": ["draft", "standard", "best"], "default": "standard",
                                "x-mes-ui": {"label": "Quality", "widget": "picker", "order": 1}},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 0.75,
                                 "x-mes-ui": {"label": "Strength", "widget": "slider", "order": 2}},
                    "seed": {"type": "integer", "minimum": 0, "maximum": 9007199254740991,
                             "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}},
                },
            },
            "outputs": [{"name": "image", "kind": "image", "media_types": ["image/png"], "min": 1, "max": 1}],
            "limits": {"max_width": 4096, "max_height": 4096, "max_megapixels": 16},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                # Image §2.1 (RFC 0012): each offer says whether it paints the prompt; the port's licence is beside the weights'.
                {"id": "lama", "title": "LaMa", "license": APACHE, "port_license": "Apache-2.0", "memory_class": "small",
                 "speed_class": "fast", "quality_tiers": ["draft"], "supports": {"prompt": False}},
                {"id": "klein-4b", "title": "FLUX.2 Klein 4B", "license": APACHE, "port_license": "MIT", "memory_class": "medium",
                 "speed_class": "fast", "quality_tiers": ["standard"], "default": True, "supports": {"prompt": True}},
                {"id": "qwen-image-edit", "title": "Qwen-Image-Edit", "license": APACHE, "memory_class": "xlarge",
                 "speed_class": "slow", "quality_tiers": ["best"], "supports": {"prompt": True}},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-request-generate.json": {
        "operation": "image.generate",
        "inputs": {"prompt": "a lighthouse on a cliff at dusk, oil painting"},
        "params": {"size": {"width": 1000, "height": 750}, "quality": "standard", "seed": 42},
        "policy": {"license": "commercial-use", "remote": "forbid"},
        "client_ref": "ticket_8812",
    },
    "job-request-fill-upload.json": {
        "operation": "image.fill",
        "inputs": {"image": {"upload": "upl_a1"}, "mask": {"upload": "upl_a2"}, "prompt": "a red umbrella"},
        "params": {"quality": "standard"},
        "policy": {"license": "commercial-use"},
    },
    "job-request-fill-grant.json": {
        "operation": "image.fill",
        "inputs": {
            "image": {"grant": {"url": "https://sams-mac.local:51234/grants/g_77/0", "token": "gr_" + H("g0")[:32],
                                "media_type": "image/png", "bytes": 2483021, "sha256": H("photo")}},
            "mask": {"grant": {"url": "https://sams-mac.local:51234/grants/g_77/1", "token": "gr_" + H("g1")[:32],
                               "media_type": "image/png", "bytes": 40211, "sha256": H("mask")}},
            "prompt": "a red umbrella",
        },
        "params": {"quality": "best", "seed": 7},
        "client_ref": "ticket_8813",
    },
    "job-request-segment-points.json": {
        "operation": "image.segment",
        "inputs": {"image": {"upload": "upl_b1"},
                   "points": {"data": [{"x": 0.42, "y": 0.55, "label": "include"},
                                       {"x": 0.9, "y": 0.1, "label": "exclude"}]}},
        "params": {"count": 1},
    },
    "upload.json": {"upload_id": "upl_a1", "media_type": "image/png", "bytes": 2483021, "sha256": H("photo"),
                    "expires_at": "2026-10-09T18:00:00Z"},
    "job-holding-generate.json": {
        "id": "job_01J9ZK",
        "operation": "image.generate",
        "client_ref": "ticket_8812",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "z-image-turbo", "title": "Z-Image Turbo", "license": APACHE},
                 "effective": {"quality": "standard", "size": {"width": 1008, "height": 752}, "seed": 42,
                               "model_params": {"steps": 8, "guidance": 0.0}}},
        "progress": {"stage": "finishing", "fraction": 1.0},
        "warnings": [{"code": "size_snapped", "message": "1000×750 → 1008×752 (model grid)", "param": "size"}],
        "result": {
            "outputs": [{"index": 0, "name": "images", "kind": "image", "media_type": "image/png", "bytes": 1893340,
                         "sha256": H("out0"), "href": "/mes/v0/jobs/job_01J9ZK/outputs/0", "width": 1008, "height": 752}],
            "effective": {"quality": "standard", "size": {"width": 1008, "height": 752}, "seed": 42,
                          "model_params": {"steps": 8, "guidance": 0.0}},
            "provenance": {"engine": ENGINE, "operation": "image.generate", "profile_version": "0.1",
                           "model": {"id": "z-image-turbo", "title": "Z-Image Turbo", "license": APACHE},
                           "seed": 42,
                           "timings": {"received_at": "2026-10-09T17:00:00Z", "started_at": "2026-10-09T17:00:01Z",
                                       "finished_at": "2026-10-09T17:00:13Z", "queue_ms": 900, "prepare_ms": 0,
                                       "run_ms": 12100}},
        },
        "retention": {"outputs_expire_at": "2026-10-09T18:00:13Z", "record_expires_at": "2026-10-10T17:00:13Z"},
        "created_at": "2026-10-09T17:00:00Z",
        "updated_at": "2026-10-09T17:00:13Z",
    },
    "job-holding-describe.json": {
        "id": "job_01J9ZM",
        "operation": "image.describe",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "mage-vl", "title": "Mage-VL", "license": APACHE}, "effective": {"language": "en"}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "description", "kind": "data", "media_type": "application/json",
                         "bytes": 182, "sha256": H("desc"), "href": "/mes/v0/jobs/job_01J9ZM/outputs/0",
                         "value": {"caption": "A white lighthouse on a rocky cliff at sunset.",
                                   "alt_text": "Lighthouse on a cliff under an orange sky",
                                   "tags": ["lighthouse", "cliff", "sunset", "coast"], "language": "en"}}],
            "effective": {"language": "en"},
            "provenance": {"engine": ENGINE, "operation": "image.describe", "profile_version": "0.1",
                           "model": {"id": "mage-vl", "title": "Mage-VL", "license": APACHE},
                           "timings": {"received_at": "2026-10-09T17:02:00Z", "run_ms": 1400}},
        },
        "retention": {"outputs_expire_at": "2026-10-09T18:02:02Z", "record_expires_at": "2026-10-10T17:02:02Z"},
        "created_at": "2026-10-09T17:02:00Z",
        "updated_at": "2026-10-09T17:02:02Z",
    },
    # Image §3.5 (RFC 0014): a question, answered as text, with the JSON it held.
    "job-request-describe-question.json": {
        "operation": "image.describe",
        "inputs": {"image": {"upload": "upl_d3"},
                   "question": "Read the dress in this picture. Reply with JSON only, no other text: "
                               "{\"sleeve\": \"none, cap, short puff, short straight or long\", "
                               "\"skirt\": \"straight, A-line, half circle or full circle\", "
                               "\"length\": \"above knee, knee, below knee, midi or ankle\", "
                               "\"neckline\": \"round, square, V or boat\"}"},
        "model": "mage-vl",
    },
    "job-holding-describe-question.json": {
        "id": "job_01JG01",
        "operation": "image.describe",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "mage-vl", "title": "Mage-VL", "license": APACHE}, "effective": {"language": "en"}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "description", "kind": "data", "media_type": "application/json",
                         "bytes": 236, "sha256": H("desc-question"), "href": "/mes/v0/jobs/job_01JG01/outputs/0",
                         "value": {"answer": "```json\n{\"sleeve\": \"short puff\", \"skirt\": \"full circle\", "
                                             "\"length\": \"knee\", \"neckline\": \"round\"}\n```",
                                   "json": {"sleeve": "short puff", "skirt": "full circle", "length": "knee", "neckline": "round"},
                                   "language": "en"}}],
            "effective": {"language": "en"},
            "provenance": {"engine": ENGINE, "operation": "image.describe", "profile_version": "0.1",
                           "model": {"id": "mage-vl", "title": "Mage-VL", "license": APACHE},
                           "timings": {"received_at": "2026-12-07T17:00:00Z", "run_ms": 6200}},
        },
        "retention": {"outputs_expire_at": "2026-12-07T18:00:07Z", "record_expires_at": "2026-12-08T17:00:07Z"},
        "created_at": "2026-12-07T17:00:00Z",
        "updated_at": "2026-12-07T17:00:07Z",
    },
    "job-failed.json": {
        "id": "job_01J9ZP",
        "operation": "image.fill",
        "client_ref": "ticket_8813",
        "state": "purged",
        "outcome": "failed",
        "warnings": [],
        "error": {"code": "input_fetch_failed", "message": "The grant for input 'image' was refused (401).",
                  "param": "image", "job": "job_01J9ZP"},
        "retention": {"record_expires_at": "2026-10-10T17:05:00Z"},
        "created_at": "2026-10-09T17:04:58Z",
        "updated_at": "2026-10-09T17:05:00Z",
    },
    "event-progress.json": {"type": "job.progress", "job": "job_01J9ZK", "seq": 14, "time": "2026-10-09T17:00:07Z",
                            "data": {"stage": "running", "step": 4, "steps": 8, "fraction": 0.5}},
    "event-output-ready.json": {
        "type": "job.output_ready", "job": "job_01J9ZK", "seq": 22, "time": "2026-10-09T17:00:13Z",
        "data": {"outputs": [{"index": 0, "name": "images", "kind": "image", "media_type": "image/png",
                              "bytes": 1893340, "sha256": H("out0"), "href": "/mes/v0/jobs/job_01J9ZK/outputs/0",
                              "width": 1008, "height": 752}]}},
    "event-ended.json": {"type": "job.ended", "job": "job_01J9ZP", "seq": 3, "time": "2026-10-09T17:05:00Z",
                         "data": {"outcome": "failed",
                                  "error": {"code": "input_fetch_failed", "message": "The grant for input 'image' was refused (401)."}}},
    "error-policy-unmet.json": {"error": {
        "code": "policy_unmet",
        "message": "No model for image.generate permits commercial use with the requested size.",
        "reason": "qwen-image-2.1 is LicenseRef-Qwen-Research (commercial_use: false)",
        "request_id": "req_5d2"}},
    "health.json": {"status": "ok", "queue_depth": 2, "running": "job_01J9ZK", "resident_models": ["z-image-turbo"],
                    "resident_until": {"z-image-turbo": "2026-10-09T17:15:07Z"}, "x-pixelagency.workers": 1,
                    "memory": {"headroom_bytes": 21474836480, "class": "large", "idle_unload_s": 900}, "estimated_wait_s": 18},
    "model-offer-research.json": {"id": "qwen-image-2.1", "title": "Qwen-Image 2.1", "license": QWEN_RESEARCH,
                                  "memory_class": "large", "speed_class": "standard", "quality_tiers": ["best"],
                                  "notes": "Write the prompt in English or Chinese. Put text to render in quotes."},
    # Adapters (Base §6.3): an image.edit offer with a plain adapter and an in-context one whose two slots are filled,
    # in order, from the request's `images` (Image §1.10).
    "model-offer-adapters.json": {
        "id": "klein-4b", "title": "FLUX.2 Klein 4B", "license": APACHE, "memory_class": "medium", "speed_class": "fast",
        "quality_tiers": ["standard"], "default": True, "max_adapters": 2,
        "adapters": [
            {"id": "consistence-edit", "title": "Consistent edit", "kind": "plain",
             "strength": {"min": 0, "max": 1.5, "default": 0.6}, "license": APACHE,
             "notes": "Keeps faces and identity through larger edits."},
            {"id": "refcontrol-pose", "title": "Pose from a skeleton", "kind": "ic",
             "slots": [{"role": "pose", "kind": "image", "notes": "An OpenPose skeleton."},
                       {"role": "reference", "kind": "image", "notes": "The subject to repose."}],
             "strength": {"min": 0, "max": 1.5, "default": 1.0}, "license": APACHE,
             "notes": "Put the skeleton first in images, then the subject."},
        ],
    },
    "job-request-edit-adapters.json": {
        "operation": "image.edit",
        "inputs": {"images": [{"upload": "upl_c1"}, {"upload": "upl_c2"}],
                   "instruction": "the woman from the second image, standing in this pose, studio light"},
        "params": {"quality": "standard", "seed": 11, "prompt_enhance": "off"},
        "adapters": [{"id": "refcontrol-pose"}, {"id": "consistence-edit", "strength": 0.8}],
        "policy": {"license": "commercial-use"},
    },
    # Prompt enhancement (Image §1.9): the prompt was rewritten by a helper model, reported in effective and provenance.
    "job-holding-generate-enhanced.json": {
        "id": "job_01J9ZR",
        "operation": "image.generate",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "z-image-turbo", "title": "Z-Image Turbo", "license": APACHE},
                 "effective": {"quality": "standard", "seed": 7, "prompt_enhance": "auto"}},
        "warnings": [{"code": "prompt_rewritten", "param": "prompt",
                      "message": "The prompt was rewritten for Z-Image Turbo with its profile on Qwen3.5-4B; "
                                 "prompt_enhance off sends a prompt as typed."}],
        "result": {
            "outputs": [{"index": 0, "name": "images", "kind": "image", "media_type": "image/png", "bytes": 1720311,
                         "sha256": H("out-enh"), "href": "/mes/v0/jobs/job_01J9ZR/outputs/0", "width": 1024, "height": 1024}],
            "effective": {"quality": "standard", "size": {"width": 1024, "height": 1024}, "seed": 7, "prompt_enhance": "auto",
                          "prompt": "A white lighthouse on a granite cliff at dusk, its lamp just lit, waves breaking "
                                    "below, warm orange sky fading to violet, oil painting with visible brushstrokes.",
                          "model_params": {"steps": 8, "guidance": 0.0}},
            "provenance": {"engine": ENGINE, "operation": "image.generate", "profile_version": "0.1",
                           "model": {"id": "z-image-turbo", "title": "Z-Image Turbo", "license": APACHE},
                           "helpers": [{"id": "qwen3.5-4b", "title": "Qwen3.5-4B (int4)", "role": "prompt_enhance",
                                        "license": APACHE}],
                           "seed": 7,
                           "timings": {"received_at": "2026-10-19T17:00:00Z", "run_ms": 14800}},
        },
        "retention": {"outputs_expire_at": "2026-10-19T18:00:15Z", "record_expires_at": "2026-10-20T17:00:15Z"},
        "created_at": "2026-10-19T17:00:00Z",
        "updated_at": "2026-10-19T17:00:15Z",
    },
    # The preview (Image §3.1): the rewrite as data, for the client to show and edit before it runs image.generate.
    "job-holding-enhance-prompt.json": {
        "id": "job_01J9ZS",
        "operation": "image.enhance_prompt",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "qwen3.5-4b", "title": "Qwen3.5-4B (int4)", "license": APACHE},
                 "effective": {"target_operation": "image.generate", "target_model": "z-image-turbo", "seed": 7}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "enhanced", "kind": "data", "media_type": "application/json",
                         "bytes": 214, "sha256": H("enhanced"), "href": "/mes/v0/jobs/job_01J9ZS/outputs/0",
                         "value": {"prompt": "A white lighthouse on a granite cliff at dusk, its lamp just lit, waves "
                                             "breaking below, warm orange sky fading to violet, oil painting with "
                                             "visible brushstrokes.",
                                   "applied": True}}],
            "effective": {"target_operation": "image.generate", "target_model": "z-image-turbo", "seed": 7},
            "provenance": {"engine": ENGINE, "operation": "image.enhance_prompt", "profile_version": "0.1",
                           "model": {"id": "qwen3.5-4b", "title": "Qwen3.5-4B (int4)", "license": APACHE},
                           "seed": 7,
                           "timings": {"received_at": "2026-10-19T16:59:50Z", "run_ms": 2100}},
        },
        "retention": {"outputs_expire_at": "2026-10-19T17:59:53Z", "record_expires_at": "2026-10-20T16:59:53Z"},
        "created_at": "2026-10-19T16:59:50Z",
        "updated_at": "2026-10-19T16:59:53Z",
    },
    "job-holding-edit-adapters.json": {
        "id": "job_01J9ZT",
        "operation": "image.edit",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "klein-4b", "title": "FLUX.2 Klein 4B", "license": APACHE},
                 "effective": {"quality": "standard", "seed": 11, "prompt_enhance": "off"}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "image", "kind": "image", "media_type": "image/png", "bytes": 1302877,
                         "sha256": H("out-pose"), "href": "/mes/v0/jobs/job_01J9ZT/outputs/0", "width": 768, "height": 1024}],
            "effective": {"quality": "standard", "seed": 11, "prompt_enhance": "off",
                          "model_params": {"steps": 4, "guidance": 1.0}},
            "provenance": {"engine": ENGINE, "operation": "image.edit", "profile_version": "0.1",
                           "model": {"id": "klein-4b", "title": "FLUX.2 Klein 4B", "license": APACHE},
                           "adapters": [{"id": "refcontrol-pose", "title": "Pose from a skeleton", "revision": "a41c09e",
                                         "license": APACHE, "strength": 1.0},
                                        {"id": "consistence-edit", "title": "Consistent edit", "revision": "77d2b10",
                                         "license": APACHE, "strength": 0.8}],
                           "seed": 11,
                           "timings": {"received_at": "2026-10-19T17:10:00Z", "run_ms": 9300}},
        },
        "retention": {"outputs_expire_at": "2026-10-19T18:10:10Z", "record_expires_at": "2026-10-20T17:10:10Z"},
        "created_at": "2026-10-19T17:10:00Z",
        "updated_at": "2026-10-19T17:10:10Z",
    },
    # Image §3.2 (RFC 0004): Ming-Image Design-Layer narrows layer_count to its measured 12 and offers the composite;
    # output leaves out JPEG, which carries no alpha.
    "operations-image-decompose.json": {
        "etag": "\"ops-" + H("ops-decompose")[:12] + "\"",
        "operations": [{
            "operation": "image.decompose",
            "profile": "image",
            "profile_version": "0.1",
            "title": "Decompose into layers",
            "summary": "A flat design as editable RGBA layers, front-most first, that composite back to it.",
            "inputs": [
                {"name": "image", "kind": "image", "required": True, "max": 1,
                 "media_types": ["image/png", "image/jpeg", "image/webp"]},
                {"name": "prompt", "kind": "text", "required": False},
            ],
            "params": {
                "type": "object",
                "additionalProperties": False,
                "properties": {
                    "layer_count": {"type": "integer", "minimum": 1, "maximum": 12,
                                    "x-mes-ui": {"label": "Layers", "widget": "stepper", "order": 0}},
                    "outputs": {"type": "array", "minItems": 1, "maxItems": 2,
                                "items": {"enum": ["layers", "composite"]}, "default": ["layers"],
                                "x-mes-ui": {"label": "Outputs", "widget": "picker", "order": 1, "advanced": True}},
                    "quality": {"enum": ["draft", "standard", "best"], "default": "standard",
                                "x-mes-ui": {"label": "Quality", "widget": "picker", "order": 2,
                                             "help": "Draft works at 512 px, standard and best at 1024 px."}},
                    "seed": {"type": "integer", "minimum": 0, "maximum": 9007199254740991,
                             "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}},
                    "output": {"type": "object", "additionalProperties": False,
                               "properties": {"media_type": {"enum": ["image/png", "image/webp"]}, "bit_depth": {"enum": [8]}}},
                    "prompt_enhance": {"enum": ["auto", "on", "off"], "default": "auto",
                                       "x-mes-ui": {"label": "Plan the layers", "widget": "picker", "advanced": True}},
                },
            },
            "outputs": [{"name": "layers", "kind": "image", "media_types": ["image/png", "image/webp"], "min": 1, "max": 12},
                        {"name": "composite", "kind": "image", "media_types": ["image/png", "image/webp"], "min": 0, "max": 1}],
            "limits": {"max_width": 4096, "max_height": 4096, "max_megapixels": 16},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                {"id": "ming-image-layer", "title": "Ming-Image 0.1 Design-Layer (int8)", "license": MIT,
                 "memory_class": "large", "speed_class": "slow", "quality_tiers": ["draft", "standard", "best"],
                 "default": True,
                 "notes": "Write the plan front-most first, one line per layer: \"Layer 1: the headline. Layer 2: …\". "
                          "Up to 12 layers."},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-holding-decompose.json": {
        "id": "job_01J9ZV",
        "operation": "image.decompose",
        "state": "holding",
        "outcome": "succeeded",
        "plan": {"model": {"id": "ming-image-layer", "title": "Ming-Image 0.1 Design-Layer (int8)", "license": MIT},
                 "effective": {"quality": "standard", "seed": 42, "layer_count": 3, "outputs": ["layers", "composite"],
                               "prompt_enhance": "off"}},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": i, "name": name, "kind": "image", "media_type": "image/png", "bytes": size,
                 "sha256": H(f"layer-{i}"), "href": f"/mes/v0/jobs/job_01J9ZV/outputs/{i}", "width": 2160, "height": 3840}
                for i, (name, size) in enumerate([("layers", 412877), ("layers", 1530442), ("layers", 6120931),
                                                  ("composite", 7012284)])
            ],
            "effective": {"quality": "standard", "seed": 42, "layer_count": 3, "outputs": ["layers", "composite"],
                          "prompt_enhance": "off", "model_params": {"bucket": 1024, "steps": 12, "guidance": 2.0}},
            "provenance": {"engine": ENGINE, "operation": "image.decompose", "profile_version": "0.1",
                           "model": {"id": "ming-image-layer", "title": "Ming-Image 0.1 Design-Layer (int8)", "license": MIT},
                           "seed": 42,
                           "timings": {"received_at": "2026-10-30T17:00:00Z", "run_ms": 118400}},
        },
        "retention": {"outputs_expire_at": "2026-10-30T18:02:00Z", "record_expires_at": "2026-10-31T17:02:00Z"},
        "created_at": "2026-10-30T17:00:00Z",
        "updated_at": "2026-10-30T17:02:00Z",
    },
}

# The Audio profile (spec/profiles/audio.md) and Base's assets, streaming and per-offer supports (v0.7.0).
AUDIO_ENGINE = {"id": "eng_gaea01", "name": "Studio Gaea", "implementation": "gaea", "version": "0.9.0"}
KOKORO = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://huggingface.co/hexgrad/Kokoro-82M"}
MOSS = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://www.apache.org/licenses/LICENSE-2.0"}
INDEX = {"spdx": "LicenseRef-Bilibili-Model-Use", "commercial_use": True,
         "terms_url": "https://huggingface.co/IndexTeam/IndexTTS-2.5/blob/main/LICENSE", "accepted_required": True}
QWEN_TTS = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://www.apache.org/licenses/LICENSE-2.0"}
EDITX = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://huggingface.co/stepfun-ai/Step-Audio-EditX"}
AUK = {"spdx": "LicenseRef-Qwen-Research", "commercial_use": False, "terms_url": "https://huggingface.co/Qwen/Qwen2.5-Omni-3B/blob/main/LICENSE",
       "notice": "AuK needs the Qwen2.5-Omni-3B encoder, under the Qwen Research License: research or evaluation use only, not commercial use.",
       "accepted_required": True, "user_accept_required": True}
ACE = {"spdx": "MIT", "commercial_use": True, "terms_url": "https://github.com/ace-step/ACE-Step-1.5/blob/main/LICENSE"}
YUE = {"spdx": "CC-BY-NC-4.0", "commercial_use": False, "terms_url": "https://huggingface.co/m-a-p/YuE2-3B/blob/main/LICENSE",
       "accepted_required": True,
       "notice": "YuE2-3B by M-A-P (huggingface.co/m-a-p/YuE2-3B), CC BY-NC 4.0. Non-commercial use only: don't sell, license or monetize songs made with it, or use them in paid or client work."}
MINIMAX = {"spdx": "LicenseRef-MiniMax-Music3-Community", "commercial_use": True,
           "terms_url": "https://huggingface.co/MiniMaxAI/MiniMax-Music3/blob/main/LICENSE", "accepted_required": True,
           "notice": "Made with MiniMax-Music3 (huggingface.co/MiniMaxAI/MiniMax-Music3), under the MiniMax-Music3 Community License."}
COVERS = "Covers and supplied lyrics may need the original song's rights; this model's licence doesn't grant them."
AUDIO_TYPES = ["audio/wav", "audio/flac", "audio/mpeg", "audio/mp4"]
OUTPUT = {"type": "object", "additionalProperties": False, "minProperties": 1,
          "properties": {"media_type": {"enum": ["audio/wav", "audio/flac"]}, "sample_rate": {"type": "integer", "minimum": 8000, "maximum": 192000},
                         "bit_depth": {"enum": [16, 24]}, "channels": {"type": "integer", "minimum": 1, "maximum": 2}},
          "x-mes-ui": {"label": "Format", "advanced": True}}
SEED = {"type": "integer", "minimum": 0, "maximum": 4294967295, "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}}
QUALITY = {"enum": ["draft", "standard", "best"], "default": "standard", "x-mes-ui": {"label": "Quality", "widget": "picker"}}
EMOTIONS = ["neutral", "happy", "sad", "angry", "afraid", "disgusted", "surprised", "calm", "melancholic", "excited",
            "humorous", "confused", "empathetic", "embarrassed", "depressed", "cold", "admiring"]

examples.update({
    "operations-audio-speak.json": {
        "etag": "\"ops-" + H("audio-ops")[:12] + "\"",
        "operations": [{
            "operation": "audio.speak", "profile": "audio", "profile_version": "0.1", "title": "Speak",
            "summary": "Text to speech: a preset voice, a cloned voice, or the model's own.",
            "inputs": [
                {"name": "text", "kind": "text", "required": True},
                {"name": "voice_ref", "kind": "audio", "required": False, "max": 1, "media_types": AUDIO_TYPES},
                {"name": "voice_ref_text", "kind": "text", "required": False},
            ],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "voice": {"type": "string", "minLength": 1, "maxLength": 128, "pattern": "^[A-Za-z0-9_.:-]+$",
                          "x-mes-ui": {"label": "Voice", "widget": "voice"}},
                "language": {"type": "string", "pattern": "^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$", "x-mes-ui": {"label": "Language"}},
                "emotion": {"type": "object", "additionalProperties": False, "minProperties": 1,
                            "properties": {"label": {"enum": EMOTIONS}, "description": {"type": "string", "minLength": 1, "maxLength": 500},
                                           "intensity": {"type": "number", "minimum": 0, "maximum": 1}},
                            "x-mes-ui": {"label": "Emotion"}},
                "target_duration_s": {"type": "number", "exclusiveMinimum": 0, "maximum": 600, "x-mes-ui": {"label": "Fit to (s)", "advanced": True}},
                "seed": SEED, "quality": QUALITY, "output": OUTPUT,
            }},
            "outputs": [{"name": "audio", "kind": "audio", "media_types": ["audio/wav", "audio/flac"], "min": 1, "max": 1,
                         "stream": {"encodings": ["pcm_s16le", "pcm_f32le"]}}],
            "limits": {"max_duration_s": 300, "max_text_chars": 8000, "max_voice_ref_s": 60},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                {"id": "kokoro-82m", "title": "Kokoro 82M", "license": KOKORO, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["draft"], "notes": "English only, ten preset voices; one pass of up to 512 tokens, longer text is split at sentences.",
                 "supports": {"seed": False, "voices": 10, "default_voice": True, "languages": ["en-US", "en-GB"], "sample_rate": 24000},
                 "limits": {"max_text_chars": 2000}},
                {"id": "moss-tts-nano", "title": "MOSS-TTS-Nano 100M", "license": MOSS, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["draft", "standard"], "default": True,
                 "notes": "Clones from the clip alone; references over 60 s are trimmed.",
                 "supports": {"stream": True, "voice_ref": True, "languages": ["en", "zh", "ja", "ko", "es", "fr", "de"],
                              "cues": ["pause"], "sample_rate": 48000}},
                {"id": "indextts-2.5", "title": "IndexTTS 2.5", "license": INDEX, "memory_class": "medium", "speed_class": "standard",
                 "quality_tiers": ["best"],
                 "notes": "Commercial use needs a separate licence above 100M monthly users or RMB 1B revenue.",
                 "supports": {"voice_ref": True, "languages": ["zh", "en", "ja", "es", "ar"],
                              "emotions": ["neutral", "happy", "angry", "sad", "afraid", "disgusted", "melancholic", "surprised", "calm"],
                              "emotion_intensity": True, "target_duration": True, "sample_rate": 22050}},
                {"id": "qwen3-tts-1.7b-base", "title": "Qwen3-TTS 1.7B (clone)", "license": QWEN_TTS, "memory_class": "medium",
                 "speed_class": "standard", "quality_tiers": ["best"],
                 "notes": "Give the reference's transcript: similarity is about 0.89 with it and 0.75 without.",
                 "supports": {"voice_ref": True, "voice_ref_text": "optional", "languages": ["zh", "en", "ja", "ko", "de", "fr", "es", "it", "pt", "ru"],
                              "emotions": ["neutral", "happy", "angry", "sad", "afraid", "disgusted", "melancholic", "surprised", "calm"],
                              "emotion_description": True, "styles": ["normal", "whisper", "gentle", "serious", "warm", "narration"],
                              "sample_rate": 24000},
                 "limits": {"max_voice_ref_s": 30}},
            ],
            "remote": {"possible": False},
        }],
    },
    "voices-kokoro.json": {"etag": "\"voices-" + H("kokoro-voices")[:12] + "\"", "voices": [
        {"id": "af_heart", "title": "Heart", "languages": ["en-US"], "tags": ["female", "american", "warm"],
         "sample": "/mes/v0/operations/audio.speak/models/kokoro-82m/voices/af_heart/sample"},
        {"id": "af_bella", "title": "Bella", "languages": ["en-US"], "tags": ["female", "american"]},
        {"id": "bm_george", "title": "George", "languages": ["en-GB"], "tags": ["male", "british", "narration"]},
    ]},
    "asset.json": {"asset_id": "ast_7m2k9q", "media_type": "audio/wav", "bytes": 961244, "sha256": H("narrator-reference"),
                   "created_at": "2026-10-30T17:00:00Z", "expires_at": "2026-11-06T17:00:00Z"},
    "job-request-speak-stream.json": {
        "operation": "audio.speak",
        "inputs": {"text": "The tide comes in twice a day. [pause 0.5s] Mind the rocks.", "voice_ref": {"asset": "ast_7m2k9q"}},
        "params": {"emotion": {"label": "calm"}, "language": "en", "quality": "standard"},
        "stream": [{"output": "audio", "encoding": "pcm_s16le"}],
        "policy": {"license": "commercial-use"},
        "client_ref": "line-0042",
    },
    "event-output-chunk.json": {"type": "job.output_chunk", "job": "job_01JA02", "client_ref": "line-0042", "seq": 9,
                                "time": "2026-10-30T17:01:02Z",
                                "data": {"output": "audio", "index": 3, "offset_s": 1.5, "final": False, "data": "AAABAP7/AAD/fwCA"}},
    "job-holding-speak.json": {
        "id": "job_01JA01", "operation": "audio.speak", "client_ref": "narration-intro", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "kokoro-82m", "title": "Kokoro 82M", "license": KOKORO},
                 "effective": {"voice": "bm_george", "quality": "draft", "language": "en-GB"}},
        "warnings": [{"code": "seed_ignored", "message": "Kokoro 82M doesn't use a seed; its result doesn't depend on one.", "param": "seed"},
                     {"code": "cue_unsupported", "message": "Kokoro 82M can't perform [cough]; it was removed.", "param": "text"}],
        "result": {
            "outputs": [{"index": 0, "name": "audio", "kind": "audio", "media_type": "audio/wav", "bytes": 412844, "sha256": H("speak-out"),
                         "href": "/mes/v0/jobs/job_01JA01/outputs/0", "duration_s": 8.6, "sample_rate": 24000, "channels": 1, "bit_depth": 16}],
            "effective": {"voice": "bm_george", "quality": "draft", "language": "en-GB"},
            "provenance": {"engine": AUDIO_ENGINE, "operation": "audio.speak", "profile_version": "0.1",
                           "model": {"id": "kokoro-82m", "title": "Kokoro 82M", "revision": "f3ff3571", "license": KOKORO},
                           "voice": {"id": "bm_george", "title": "George"},
                           "timings": {"received_at": "2026-10-30T17:00:00Z", "run_ms": 1210}},
        },
        "retention": {"outputs_expire_at": "2026-10-30T18:00:02Z", "record_expires_at": "2026-10-31T17:00:02Z"},
        "created_at": "2026-10-30T17:00:00Z", "updated_at": "2026-10-30T17:00:02Z",
    },
    "operations-audio-edit-generate.json": {
        "etag": "\"ops-" + H("audio-ops-2")[:12] + "\"",
        "operations": [
            {"operation": "audio.edit_speech", "profile": "audio", "profile_version": "0.1", "title": "Edit speech",
             "summary": "One edit to a spoken take: its feeling, its delivery, a cue, the words, or the noise.",
             "inputs": [{"name": "audio", "kind": "audio", "required": True, "max": 1, "media_types": AUDIO_TYPES},
                        {"name": "transcript", "kind": "text", "required": False}],
             "params": {"type": "object", "additionalProperties": False, "required": ["edit"], "properties": {
                 "edit": {"type": "object", "required": ["kind"], "additionalProperties": False, "x-mes-ui": {"label": "Edit"},
                          "properties": {"kind": {"enum": ["emotion", "style", "add_cue", "remove_cue", "replace_text", "insert_text",
                                                           "remove_text", "speed", "pitch", "volume", "timbre", "de_accent", "denoise",
                                                           "dereverb", "trim_silence"]},
                                         "emotion": {"enum": EMOTIONS}, "style": {"enum": ["normal", "whisper", "shout", "gentle", "serious", "warm", "narration", "conversational", "news"]},
                                         "cue": {"enum": ["laugh", "cough", "sigh", "breath", "gasp", "clear_throat", "hesitation", "sob", "sniff", "pause", "hum"]},
                                         "at": {"enum": ["start", "end"]}, "text": {"type": "string", "minLength": 1, "maxLength": 2000},
                                         "with": {"type": "string", "maxLength": 2000}, "anchor": {"type": "string", "minLength": 1, "maxLength": 2000},
                                         "position": {"enum": ["before", "after"]}, "factor": {"type": "number", "minimum": 0.25, "maximum": 4},
                                         "semitones": {"type": "number", "minimum": -12, "maximum": 12},
                                         "gain_db": {"type": "number", "minimum": -40, "maximum": 40},
                                         "description": {"type": "string", "minLength": 1, "maxLength": 500}}},
                 "target_duration_s": {"type": "number", "exclusiveMinimum": 0, "maximum": 90,
                                       "x-mes-ui": {"label": "Fit to (s)", "advanced": True,
                                                    "help": "How long the edited take should be. Needs a model that fits edits to a length."}},
                 "seed": SEED, "quality": QUALITY, "output": OUTPUT}},
             "outputs": [{"name": "audio", "kind": "audio", "media_types": ["audio/wav"], "min": 1, "max": 1},
                         {"name": "transcript", "kind": "data", "media_types": ["application/json"], "min": 0, "max": 1}],
             "limits": {"max_duration_s": 90},
             "quality_tiers": ["standard"],
             "models": [
                 {"id": "step-audio-editx", "title": "Step-Audio-EditX (int8)", "license": EDITX, "memory_class": "large",
                  "speed_class": "standard", "quality_tiers": ["standard"], "default": True,
                  "notes": "Give the take's transcript. The take is made again, so its length changes.",
                  "supports": {"edits": ["emotion", "style", "add_cue", "denoise", "trim_silence"],
                               "emotions": ["happy", "sad", "angry", "afraid", "disgusted", "surprised", "excited", "neutral", "humorous",
                                            "confused", "empathetic", "embarrassed", "depressed", "cold", "admiring"],
                               "styles": ["whisper", "shout", "gentle", "serious", "warm", "narration", "conversational", "news", "normal"],
                               "cues": ["laugh", "sigh", "breath", "hesitation"], "transcript": "required", "keeps_length": False,
                               "sample_rate": 24000},
                  "limits": {"max_duration_s": 90}},
                 {"id": "auk", "title": "AuK", "license": AUK, "memory_class": "large", "speed_class": "standard",
                  "quality_tiers": ["standard"], "named_only": True,
                  "notes": "Needs no transcript. Content and speed edits change the length: give target_duration_s to fit a cue. "
                           "Sounds are added at the start or end only. Speed, pitch and volume snap to its trained steps.",
                  "supports": {"edits": ["emotion", "style", "add_cue", "remove_cue", "replace_text", "insert_text", "remove_text",
                                         "speed", "pitch", "volume", "timbre", "de_accent", "denoise", "dereverb"],
                               "emotions": ["happy", "sad", "angry", "afraid", "disgusted", "surprised", "calm", "excited"],
                               "styles": ["whisper", "normal"], "cues": ["breath", "laugh", "cough", "hum"],
                               "cue_placement": ["edge"], "remove_all_cues": False, "target_duration": True,
                               "transcript": "unused", "keeps_length": False, "languages": ["en", "zh"], "sample_rate": 24000},
                  "limits": {"max_duration_s": 30}},
             ],
             "remote": {"possible": False}},
            {"operation": "audio.generate", "profile": "audio", "profile_version": "0.1", "title": "Generate a sound",
             "summary": "Foley, ambience, creatures and effects from a description: sounds, not voices.",
             "inputs": [{"name": "prompt", "kind": "text", "required": True}],
             "params": {"type": "object", "additionalProperties": False, "properties": {
                 "negative_prompt": {"type": "string", "maxLength": 4000, "x-mes-ui": {"label": "Avoid", "widget": "textarea", "advanced": True}},
                 "duration_s": {"type": "number", "exclusiveMinimum": 0, "maximum": 30, "x-mes-ui": {"label": "Length (s)", "widget": "slider"}},
                 "count": {"type": "integer", "minimum": 1, "maximum": 4, "default": 1, "x-mes-ui": {"label": "Count", "widget": "stepper"}},
                 "seed": SEED, "quality": QUALITY, "output": OUTPUT}},
             "outputs": [{"name": "sounds", "kind": "audio", "media_types": ["audio/wav", "audio/flac"], "min": 1, "max": 4}],
             "limits": {"max_duration_s": 30, "max_count": 4},
             "quality_tiers": ["draft", "standard", "best"],
             "models": [{"id": "moss-soundeffect-2.0", "title": "MOSS-SoundEffect 2.0 (int4)", "license": MOSS, "memory_class": "large",
                         "speed_class": "standard", "quality_tiers": ["draft", "standard", "best"], "default": True,
                         "notes": "Captions in English or Chinese. It always makes 30 s and crops, so a 2 s sound costs as much as a 30 s one.",
                         "supports": {"languages": ["en", "zh"], "sample_rate": 48000, "channels": 1},
                         "limits": {"max_duration_s": 30}}],
             "remote": {"possible": False}},
        ],
    },
    "job-request-edit-speech.json": {
        "operation": "audio.edit_speech",
        "inputs": {"audio": {"upload": "upl_c9"}, "transcript": "I can't believe you did that."},
        "params": {"edit": {"kind": "emotion", "emotion": "surprised"}, "seed": 7},
    },
    "job-request-edit-speech-fit.json": {
        "operation": "audio.edit_speech",
        "inputs": {"audio": {"asset": "ast_7m2k9q"}},
        "params": {"edit": {"kind": "replace_text", "text": "on Tuesday", "with": "first thing on Wednesday morning"},
                   "target_duration_s": 4.2, "seed": 3},
        "model": "auk",
        "policy": {"accepted": ["LicenseRef-Qwen-Research"]},
    },
    "operations-audio-compose.json": {
        "etag": "\"ops-" + H("audio-compose")[:12] + "\"",
        "operations": [{
            "operation": "audio.compose", "profile": "audio", "profile_version": "0.1", "title": "Compose a song",
            "summary": "A song from a description of its style, with lyrics or as an instrumental; or a rework of a recording.",
            "inputs": [{"name": "caption", "kind": "text", "required": True}, {"name": "lyrics", "kind": "text", "required": False},
                       {"name": "score", "kind": "text", "required": False},
                       {"name": "reference", "kind": "audio", "required": False, "max": 1, "media_types": AUDIO_TYPES},
                       {"name": "source", "kind": "audio", "required": False, "max": 1, "media_types": AUDIO_TYPES}],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "duration_s": {"type": "number", "exclusiveMinimum": 0, "maximum": 600, "x-mes-ui": {"label": "Length (s)", "widget": "slider"}},
                "language": {"type": "string", "pattern": "^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$", "x-mes-ui": {"label": "Sung in"}},
                "planning": {"enum": ["full", "melody", "off"], "x-mes-ui": {"label": "Plan a score", "widget": "picker", "advanced": True}},
                "edit": {"type": "object", "required": ["kind"], "additionalProperties": False, "x-mes-ui": {"label": "Rework"},
                         "properties": {"kind": {"enum": ["cover", "repaint", "extend"]}, "strength": {"type": "number", "minimum": 0, "maximum": 1},
                                        "start_s": {"type": "number", "minimum": 0}, "end_s": {"type": "number", "exclusiveMinimum": 0},
                                        "before_s": {"type": "number", "minimum": 0}, "after_s": {"type": "number", "minimum": 0}}},
                "anchors": {"type": "object", "additionalProperties": False, "minProperties": 1, "x-mes-ui": {"label": "Anchors", "advanced": True},
                            "properties": {"bpm": {"type": "number", "minimum": 20, "maximum": 300},
                                           "key": {"type": "string", "pattern": "^[A-G](#|b)? (major|minor)$"},
                                           "time_signature": {"type": "string", "pattern": "^[1-9][0-9]?/(1|2|4|8|16)$"}}},
                "timestamps": {"type": "boolean", "default": False, "x-mes-ui": {"label": "Time the lyrics", "widget": "toggle"}},
                "seed": SEED, "quality": QUALITY, "output": OUTPUT}},
            "outputs": [{"name": "song", "kind": "audio", "media_types": ["audio/wav", "audio/flac"], "min": 1, "max": 1},
                        {"name": "score", "kind": "text", "media_types": ["text/vnd.abc"], "min": 0, "max": 1},
                        {"name": "timestamps", "kind": "data", "media_types": ["application/json"], "min": 0, "max": 1}],
            "limits": {"max_duration_s": 600, "min_duration_s": 10, "max_repaint_s": 90},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                {"id": "ace-step-1.5", "title": "ACE-Step 1.5", "default": True, "quality_tiers": ["draft", "standard"],
                 "memory_class": "large", "speed_class": "fast", "license": ACE,
                 "notes": "Write the caption yourself and set language: the planner's own captions can drift off-topic or into the wrong language. " + COVERS,
                 "supports": {"languages": ["en", "zh", "ja", "ko", "es", "fr", "de", "it", "pt", "ru"], "instrumental": True, "reference": True,
                              "edits": ["cover", "repaint", "extend"], "anchors": ["bpm", "key", "time_signature"], "timestamps": True,
                              "sample_rate": 48000, "channels": 2},
                 "limits": {"min_duration_s": 10, "max_duration_s": 600, "max_repaint_s": 90}},
                {"id": "yue2-3b", "title": "YuE2 3B", "named_only": True, "quality_tiers": ["standard", "best"], "memory_class": "large",
                 "speed_class": "slow", "license": YUE, "notes": COVERS,
                 "supports": {"languages": ["en", "zh"], "score": "optional", "sample_rate": 48000, "channels": 2},
                 "limits": {"max_duration_s": 360}},
                {"id": "minimax-music3", "title": "MiniMax Music 3", "quality_tiers": ["standard", "best"], "memory_class": "xlarge",
                 "speed_class": "standard", "license": MINIMAX,
                 "notes": "Commercial use needs MiniMax's written authorization only above USD 20M aggregate yearly revenue from products that use it (licence §3.2). Anyone offering this engine as a hosted service must keep safeguards against infringing outputs (§4). " + COVERS,
                 "supports": {"languages": ["en", "zh"], "instrumental": True, "sample_rate": 44100, "channels": 2},
                 "limits": {"max_duration_s": 300}},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-request-compose.json": {
        "operation": "audio.compose",
        "inputs": {"caption": "Nineties britpop, jangly guitars, a hopeful male vocal, 118 bpm.",
                   "lyrics": "[verse]\nThe trains run late on Sunday\nWe wait out by the line\n[chorus - anthemic, full band]\nAnd we'll be fine\nWe'll be fine\n[bridge]\nHold on\n[outro]\nWe'll be fine"},
        "params": {"duration_s": 150, "language": "en", "anchors": {"bpm": 118, "key": "E major"}, "timestamps": True,
                   "seed": 2026, "quality": "standard"},
        "policy": {"license": "commercial-use"},
    },
    "job-holding-compose.json": {
        "id": "job_01JA09", "operation": "audio.compose", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "ace-step-1.5", "title": "ACE-Step 1.5", "license": ACE},
                 "effective": {"duration_s": 150, "language": "en", "anchors": {"bpm": 118, "key": "E major"}, "timestamps": True,
                               "seed": 2026, "quality": "standard"}},
        "progress": {"stage": "finishing", "fraction": 1},
        "warnings": [{"code": "song_truncated", "message": "The song reached 150 s during the bridge; the outro wasn't sung.", "param": "duration_s"}],
        "result": {
            "outputs": [
                {"index": 0, "name": "song", "kind": "audio", "media_type": "audio/wav", "bytes": 57600044, "sha256": H("song"),
                 "href": "/mes/v0/jobs/job_01JA09/outputs/0", "duration_s": 150.0, "sample_rate": 48000, "channels": 2, "bit_depth": 16},
                {"index": 1, "name": "timestamps", "kind": "data", "media_type": "application/json", "bytes": 412, "sha256": H("ts"),
                 "href": "/mes/v0/jobs/job_01JA09/outputs/1",
                 "value": {"lines": [{"text": "The trains run late on Sunday", "start_s": 12.4, "end_s": 16.1},
                                     {"text": "We wait out by the line", "start_s": 16.3, "end_s": 20.0},
                                     {"text": "And we'll be fine", "start_s": 41.2, "end_s": 44.0}]}},
            ],
            "effective": {"duration_s": 150, "language": "en", "anchors": {"bpm": 118, "key": "E major", "time_signature": "4/4"},
                          "timestamps": True, "seed": 2026, "quality": "standard",
                          "model_params": {"checkpoint": "turbo", "steps": 8, "planner": "1.7b"}},
            "provenance": {"engine": AUDIO_ENGINE, "operation": "audio.compose", "profile_version": "0.1",
                           "model": {"id": "ace-step-1.5", "title": "ACE-Step 1.5", "license": ACE}, "seed": 2026,
                           "timings": {"received_at": "2026-10-30T17:10:00Z", "run_ms": 61200}},
        },
        "retention": {"outputs_expire_at": "2026-10-30T18:11:02Z", "record_expires_at": "2026-10-31T17:11:02Z"},
        "created_at": "2026-10-30T17:10:00Z", "updated_at": "2026-10-30T17:11:02Z",
    },
})

# The Video profile (spec/profiles/video.md) and RFC 0005 (frames, previews, users' acceptance), v0.9.0. The offers
# follow docs/VIDEO-EVALUATION.md §6: LTX 2.5 one offer per tier, SeedVR2, FlashVSR, RIFE.
VIDEO_ENGINE = {"id": "eng_gaea01", "name": "Studio Gaea", "implementation": "gaea", "version": "0.10.0"}
LTX = {"spdx": "LicenseRef-LTX-2-Community", "commercial_use": True,
       "terms_url": "https://huggingface.co/Lightricks/LTX-2/blob/main/LICENSE", "accepted_required": True, "user_accept_required": True,
       "notice": "LTX-2 Community License: the use restrictions of its Attachment A apply to you; entities with USD 10M or more in "
                 "annual revenue need a commercial licence from Lightricks; say that content made with it is machine-generated."}
SEEDVR2 = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://huggingface.co/ByteDance-Seed/SeedVR2-3B"}
FLASHVSR = {"spdx": "Apache-2.0", "commercial_use": True, "terms_url": "https://github.com/OpenImagingLab/FlashVSR"}
RIFE = {"spdx": "MIT", "commercial_use": True, "terms_url": "https://github.com/hzwer/Practical-RIFE"}
VIDEO_TYPES = ["video/mp4", "video/quicktime"]
VSEED = {"type": "integer", "minimum": 0, "maximum": 9007199254740991, "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}}
VOUTPUT = {"type": "object", "additionalProperties": False, "minProperties": 1,
           "properties": {"media_type": {"enum": ["video/mp4"]}, "codec": {"enum": ["h264", "hevc"]}},
           "x-mes-ui": {"label": "Format", "advanced": True}}
LTX_GRID = {"multiple": 8, "offset": 1}
LTX_SOUND = {"audio": True, "sample_rate": 48000, "channels": 2, "negative_prompt": False, "frame_step": LTX_GRID}
LTX_NOTES = "Describe the shot, its motion and its sound in a paragraph; there is no negative prompt."

examples.update({
    "operations-video-generate.json": {
        "etag": "\"ops-" + H("video-ops")[:12] + "\"",
        "operations": [{
            "operation": "video.generate", "profile": "video", "profile_version": "0.1", "title": "Generate a clip",
            "summary": "Text, a first or last frame, keyframes and a soundtrack to video, with sound.",
            "inputs": [
                {"name": "prompt", "kind": "text", "required": True},
                {"name": "first_frame", "kind": "image", "required": False, "max": 1, "media_types": ["image/png", "image/jpeg"]},
                {"name": "last_frame", "kind": "image", "required": False, "max": 1, "media_types": ["image/png", "image/jpeg"]},
                {"name": "keyframes", "kind": "image", "required": False, "max": 5, "media_types": ["image/png", "image/jpeg"]},
                {"name": "soundtrack", "kind": "audio", "required": False, "max": 1, "media_types": AUDIO_TYPES},
                {"name": "control", "kind": "video", "required": False, "max": 1, "media_types": VIDEO_TYPES},
            ],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "duration_s": {"type": "number", "exclusiveMinimum": 0, "maximum": 20, "x-mes-ui": {"label": "Duration (s)"}},
                "fps": {"type": "number", "minimum": 1, "maximum": 60, "x-mes-ui": {"label": "Frame rate"}},
                "size": {"type": "object", "required": ["width", "height"], "additionalProperties": False,
                         "properties": {"width": {"type": "integer", "minimum": 64, "maximum": 1920},
                                        "height": {"type": "integer", "minimum": 64, "maximum": 1088}},
                         "x-mes-ui": {"label": "Size", "widget": "size"}},
                "aspect": {"type": "string", "pattern": "^[1-9][0-9]*:[1-9][0-9]*$", "x-mes-ui": {"label": "Aspect", "widget": "aspect"}},
                "resolution": {"type": "integer", "minimum": 64, "maximum": 1088, "x-mes-ui": {"label": "Resolution", "advanced": True}},
                "keyframe_times": {"type": "array", "minItems": 1, "maxItems": 5, "items": {"type": "number", "exclusiveMinimum": 0},
                                   "x-mes-ui": {"label": "Keyframe times (s)", "advanced": True}},
                "audio": {"type": "boolean", "x-mes-ui": {"label": "Sound", "widget": "toggle"}},
                "seed": VSEED, "quality": QUALITY, "output": VOUTPUT,
            }},
            "outputs": [{"name": "video", "kind": "video", "media_types": ["video/mp4"], "min": 1, "max": 1}],
            "limits": {"max_width": 1920, "max_height": 1088, "max_duration_s": 20, "max_frames": 481, "min_width": 64, "min_height": 64,
                       "max_keyframes": 5, "max_soundtrack_s": 20},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                {"id": "ltx-2.5-compact24", "title": "LTX 2.5 compact24", "license": LTX, "memory_class": "medium", "speed_class": "slow",
                 "quality_tiers": ["draft"], "default": True,
                 "notes": LTX_NOTES + " One stage: no keyframes or last frame. A first frame or soundtrack limits the size to 512×288.",
                 "supports": {**LTX_SOUND, "first_frame": True, "soundtrack": True, "size_step": 32, "deterministic": False},
                 "limits": {"max_width": 704, "max_height": 512, "max_frames": 121, "max_duration_s": 5, "min_width": 64, "min_height": 64,
                            "max_soundtrack_s": 5}},
                {"id": "ltx-2.5-standard64", "title": "LTX 2.5 standard64", "license": LTX, "memory_class": "large", "speed_class": "slow",
                 "quality_tiers": ["standard", "best"], "notes": LTX_NOTES,
                 "adapters": [{"id": "ltx-union-control", "title": "LTX IC-LoRA union control", "kind": "ic",
                               "slots": [{"role": "control", "kind": "video", "notes": "A pose, depth or edge clip; which one picks the signal."}],
                               "strength": {"min": 0, "max": 2, "default": 1}, "license": LTX}],
                 "supports": {**LTX_SOUND, "first_frame": True, "last_frame": True, "keyframes": True, "soundtrack": True,
                              "size_step": 64, "deterministic": False},
                 "limits": {"max_width": 1280, "max_height": 704, "max_frames": 161, "max_duration_s": 6.7, "max_keyframes": 5,
                            "min_width": 64, "min_height": 64}},
                {"id": "ltx-2.5-max128", "title": "LTX 2.5 max128", "license": LTX, "memory_class": "xlarge", "speed_class": "slow",
                 "quality_tiers": ["best"], "notes": LTX_NOTES + " bf16, streamed from disk: needs storage of about 1 GB/s.",
                 "supports": {**LTX_SOUND, "first_frame": True, "last_frame": True, "keyframes": True, "soundtrack": True,
                              "size_step": 64, "deterministic": True},
                 "limits": {"max_width": 1920, "max_height": 1088, "max_frames": 481, "max_duration_s": 20, "max_keyframes": 5,
                            "min_width": 64, "min_height": 64}},
            ],
            "remote": {"possible": False},
        }],
    },
    "operations-video-upscale-interpolate.json": {
        "etag": "\"ops-" + H("video-ops-2")[:12] + "\"",
        "operations": [
            {"operation": "video.upscale", "profile": "video", "profile_version": "0.1", "title": "Upscale a video",
             "inputs": [{"name": "video", "kind": "video", "required": True, "max": 1, "media_types": VIDEO_TYPES}],
             "params": {"type": "object", "additionalProperties": False, "required": ["content"], "properties": {
                 "scale": {"enum": [2, 4], "x-mes-ui": {"label": "Scale", "widget": "picker"}},
                 "content": {"enum": ["live_action", "drawn"], "x-mes-ui": {"label": "Content", "widget": "picker"}},
                 "seed": VSEED, "quality": QUALITY, "output": VOUTPUT}},
             "outputs": [{"name": "video", "kind": "video", "media_types": ["video/mp4"], "min": 1, "max": 1}],
             "limits": {"max_width": 3840, "max_height": 2160, "max_source_s": 60},
             "quality_tiers": ["draft", "standard", "best"],
             "models": [
                 {"id": "seedvr2-int8", "title": "SeedVR2 3B (int8)", "license": SEEDVR2, "memory_class": "medium", "speed_class": "slow",
                  "quality_tiers": ["draft", "standard"], "default": True, "notes": "×2 natively. Fine for drawn and live-action video.",
                  "supports": {"scales": [2, 4], "content": ["live_action", "drawn"]}},
                 {"id": "seedvr2-fp16", "title": "SeedVR2 3B (fp16)", "license": SEEDVR2, "memory_class": "large", "speed_class": "slow",
                  "quality_tiers": ["best"], "supports": {"scales": [2, 4], "content": ["live_action", "drawn"]}},
                 {"id": "flashvsr", "title": "FlashVSR", "license": FLASHVSR, "memory_class": "large", "speed_class": "standard",
                  "quality_tiers": ["standard"],
                  "notes": "×4 natively; live action only (it invents texture on drawings and graphics). Credits: FlashVSR, DiffSynth-Studio, Wan2.1, TAEHV.",
                  "supports": {"scales": [2, 4], "content": ["live_action"]}, "limits": {"max_width": 1920, "max_height": 1152}},
             ],
             "remote": {"possible": False}},
            {"operation": "video.interpolate", "profile": "video", "profile_version": "0.1", "title": "Interpolate frames",
             "inputs": [{"name": "video", "kind": "video", "required": True, "max": 1, "media_types": VIDEO_TYPES}],
             "params": {"type": "object", "additionalProperties": False, "properties": {
                 "factor": {"type": "integer", "minimum": 2, "maximum": 8, "x-mes-ui": {"label": "Factor", "widget": "stepper"}},
                 "fps": {"type": "number", "minimum": 1, "maximum": 240, "x-mes-ui": {"label": "Target frame rate"}},
                 "quality": QUALITY, "output": VOUTPUT}},
             "outputs": [{"name": "video", "kind": "video", "media_types": ["video/mp4"], "min": 1, "max": 1}],
             "limits": {"max_factor": 8, "max_fps": 240, "max_source_s": 120},
             "quality_tiers": ["standard"],
             "models": [{"id": "rife-4.25", "title": "RIFE 4.25", "license": RIFE, "memory_class": "small", "speed_class": "fast",
                         "quality_tiers": ["standard"], "default": True, "notes": "Integer factors 2–8; tiled above 1080p.",
                         "supports": {"seed": False}}],
             "remote": {"possible": False}},
        ],
    },
    "job-request-video-generate.json": {
        "operation": "video.generate",
        "inputs": {"prompt": "A paper kite climbs over a green hill at golden hour; grass ripples; wind and distant birds.",
                   "first_frame": {"upload": "upl_7k2m"}, "soundtrack": {"asset": "ast_wind01"}},
        "params": {"aspect": "16:9", "resolution": 288, "fps": 24, "seed": 77, "quality": "draft"},
        "policy": {"accepted": ["LicenseRef-LTX-2-Community"]},
    },
    "job-request-video-retake.json": {
        "operation": "video.retake",
        "inputs": {"video": {"upload": "upl_9q1x"}, "prompt": "The kite turns blue and dives."},
        "params": {"start_s": 2.0, "end_s": 3.5, "retake": "picture", "quality": "draft"},
        "model": "ltx-2.5-compact24",
        "policy": {"accepted": ["LicenseRef-LTX-2-Community"]},
    },
    "job-holding-video-generate.json": {
        "id": "job_01JB11", "operation": "video.generate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "ltx-2.5-compact24", "title": "LTX 2.5 compact24", "license": LTX},
                 "effective": {"aspect": "16:9", "resolution": 288, "fps": 24, "seed": 77, "quality": "draft"}},
        "progress": {"stage": "finishing", "phase": "mux", "step": 1, "steps": 1},
        "warnings": [
            {"code": "soundtrack_fitted", "message": "The soundtrack (5.2 s) was cut to the clip's 5.04 s (121 frames).", "param": "soundtrack"},
        ],
        "result": {
            "outputs": [{"index": 0, "name": "video", "kind": "video", "media_type": "video/mp4", "bytes": 1843207, "sha256": H("clip"),
                         "href": "/mes/v0/jobs/job_01JB11/outputs/0", "width": 512, "height": 288, "fps": 24, "frames": 121,
                         "duration_s": 5.041666666666667, "sample_rate": 48000, "channels": 2}],
            "effective": {"aspect": "16:9", "resolution": 288, "size": {"width": 512, "height": 288}, "fps": 24, "frames": 121,
                          "duration_s": 5.041666666666667, "audio": True, "seed": 77, "quality": "draft",
                          "model_params": {"tier": "compact24", "stages": 1, "steps": 8}},
            "provenance": {"engine": VIDEO_ENGINE, "operation": "video.generate", "profile_version": "0.1",
                           "model": {"id": "ltx-2.5-compact24", "title": "LTX 2.5 compact24", "revision": "v0.20.0", "license": LTX},
                           "seed": 77, "timings": {"received_at": "2026-10-31T20:00:00Z", "queue_ms": 12, "prepare_ms": 21400, "run_ms": 66100}},
        },
        "retention": {"outputs_expire_at": "2026-10-31T21:01:30Z", "record_expires_at": "2026-11-01T20:01:30Z"},
        "created_at": "2026-10-31T20:00:00Z", "updated_at": "2026-10-31T20:01:30Z",
    },
    "event-preview-frame.json": {
        "type": "job.preview", "job": "job_01JB11", "seq": 41, "time": "2026-10-31T20:01:02Z",
        "data": {"media_type": "image/jpeg", "output": "video", "at_s": 2.5, "frame": 60, "data": "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAAEDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAf/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFAEBAAAAAAAAAAAAAAAAAAAAAP/EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AL+AD//Z"},
    },
    "error-terms-not-accepted.json": {
        "error": {"code": "policy_unmet", "reason": "terms_not_accepted", "param": "policy", "request_id": "req_4c1d",
                  "message": "LTX 2.5 compact24 is under LicenseRef-LTX-2-Community, whose terms bind each user: show them its notice and "
                             "terms (https://huggingface.co/Lightricks/LTX-2/blob/main/LICENSE), and once they accept, list "
                             "LicenseRef-LTX-2-Community in policy.accepted."},
    },
})

# RFC 0006 (v0.10.0): audio.separate, with AuK's regenerated speech stems and HTDemucs's masked music stems.
HTDEMUCS = {"spdx": "MIT", "commercial_use": True, "terms_url": "https://github.com/facebookresearch/demucs/blob/main/LICENSE"}
STEMS = ["speaker", "singing", "voices", "vocals", "instrumental", "drums", "bass", "other", "target", "residual"]
# RFC 0008: SAM-Audio, under Meta's SAM License (custom terms; commercial use allowed; each user accepts, as for LTX)
SAM = {"spdx": "LicenseRef-SAM", "commercial_use": True, "terms_url": "https://github.com/facebookresearch/sam-audio/blob/main/LICENSE",
       "accepted_required": True, "user_accept_required": True,
       "notice": "SAM License: the use restrictions in its terms apply to you."}

examples.update({
    "operations-audio-separate.json": {
        "etag": "\"ops-" + H("audio-separate")[:12] + "\"",
        "operations": [{
            "operation": "audio.separate", "profile": "audio", "profile_version": "0.1", "title": "Separate sources",
            "summary": "Split a recording into its sources: one speaker, the singing, every voice, or a song's vocals and instrumental.",
            "inputs": [{"name": "audio", "kind": "audio", "required": True, "max": 1, "media_types": AUDIO_TYPES}],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "stems": {"type": "array", "minItems": 1, "maxItems": 10,
                          "items": {"enum": ["speaker", "singing", "voices", "vocals", "instrumental", "target", "residual"]},
                          "x-mes-ui": {"label": "Stems", "help": "Absent: every stem the model makes (the speaker needs a pick; "
                                                                 "target and residual need a description)."}},
                "speaker": {"oneOf": [{"title": "By order", "type": "object", "required": ["ordinal"], "additionalProperties": False,
                                       "properties": {"ordinal": {"type": "integer", "minimum": 1, "maximum": 32}}},
                                      {"title": "By words", "type": "object", "required": ["saying"], "additionalProperties": False,
                                       "properties": {"saying": {"type": "string", "minLength": 1, "maxLength": 500}}}],
                            "x-mes-ui": {"label": "Speaker", "help": "The n-th to start talking, or the one who says these words."}},
                "describe": {"type": "string", "minLength": 1, "maxLength": 200, "pattern": "\\S",
                             "x-mes-ui": {"label": "Sound to separate", "widget": "text",
                                          "help": "Name the sound in a few words: speech, dog barking. Sentences don't work."}},
                "spans": {"type": "array", "minItems": 1, "maxItems": 32,
                          "items": {"type": "object", "required": ["start_s", "end_s", "present"], "additionalProperties": False,
                                    "properties": {"start_s": {"type": "number", "minimum": 0},
                                                   "end_s": {"type": "number", "exclusiveMinimum": 0},
                                                   "present": {"type": "boolean"}}},
                          "x-mes-ui": {"label": "Where it is heard", "advanced": True,
                                       "help": "Stretches of the recording where the described sound is heard, or is not."}},
                "seed": SEED, "quality": QUALITY, "output": OUTPUT}},
            "outputs": [{"name": s, "kind": "audio", "media_types": ["audio/wav", "audio/flac"], "min": 0, "max": 1}
                        for s in ["speaker", "singing", "voices", "vocals", "instrumental", "target", "residual"]],
            "limits": {"max_duration_s": 600},
            "quality_tiers": ["draft", "standard"],
            "models": [
                {"id": "htdemucs-ft", "title": "HTDemucs v4 (fine-tuned vocals)", "license": HTDEMUCS, "memory_class": "small",
                 "speed_class": "fast", "quality_tiers": ["standard"], "default": True,
                 "notes": "Music: the vocals, and the instrumental as the mixture minus the vocals.",
                 "supports": {"stems": ["vocals", "instrumental"], "stem_method": "masked", "seed": False,
                              "sample_rate": 44100, "channels": 2},
                 "limits": {"max_duration_s": 600}},
                {"id": "auk-flash", "title": "AuK-Flash", "license": AUK, "memory_class": "large", "speed_class": "fast",
                 "quality_tiers": ["draft"], "named_only": True,
                 "notes": "Picking a later speaker by order is unreliable: name words they say instead. Each stem is made again, "
                          "so none can be subtracted from the mixture.",
                 "supports": {"stems": ["speaker", "singing"], "speaker_selection": ["ordinal", "saying"],
                              "stem_method": "regenerated", "languages": ["en", "zh"], "sample_rate": 24000, "channels": 1},
                 "limits": {"max_duration_s": 30}},
                {"id": "auk", "title": "AuK", "license": AUK, "memory_class": "large", "speed_class": "standard",
                 "quality_tiers": ["standard"], "named_only": True,
                 "notes": "Each stem is made again, so none can be subtracted from the mixture.",
                 "supports": {"stems": ["speaker", "singing", "voices"], "speaker_selection": ["ordinal", "saying"],
                              "stem_method": "regenerated", "languages": ["en", "zh"], "sample_rate": 24000, "channels": 1},
                 "limits": {"max_duration_s": 30}},
                # RFC 0008 (v0.13.0): the sound a client describes, and everything else
                {"id": "sam-audio-base", "title": "SAM-Audio Base", "license": SAM, "memory_class": "medium", "speed_class": "standard",
                 "quality_tiers": ["standard"],
                 "notes": "Name the sound in a few lowercase words: 'speech', 'dog barking'. Sentences don't work. It separates "
                          "general sounds, speech from music, drums and bass; not guitar-like instruments. Both outputs are made "
                          "again, so neither can be subtracted from the mixture.",
                 "supports": {"stems": ["target", "residual"], "described_target": True, "spans": True, "stem_method": "regenerated",
                              "languages": ["en"], "sample_rate": 48000, "channels": 1, "watermark": "audioseal"},
                 "limits": {"max_duration_s": 10}},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-request-separate-described.json": {
        "operation": "audio.separate",
        "inputs": {"audio": {"upload": "upl_e7"}},
        "params": {"describe": "dog barking",
                   "spans": [{"start_s": 1.2, "end_s": 2.0, "present": True}, {"start_s": 6.0, "end_s": 9.5, "present": False}]},
        "policy": {"accepted": ["LicenseRef-SAM"]},
    },
    "job-holding-separate-described.json": {
        "id": "job_01JC03", "operation": "audio.separate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "sam-audio-base", "title": "SAM-Audio Base", "license": SAM},
                 "effective": {"stems": ["target", "residual"], "describe": "dog barking",
                               "spans": [{"start_s": 1.2, "end_s": 2.0, "present": True}, {"start_s": 6.0, "end_s": 9.5, "present": False}],
                               "quality": "standard"}},
        "progress": {"stage": "finishing", "fraction": 1},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": 0, "name": "target", "kind": "audio", "media_type": "audio/wav", "bytes": 960044, "sha256": H("stem-target"),
                 "href": "/mes/v0/jobs/job_01JC03/outputs/0", "duration_s": 10.0, "sample_rate": 48000, "channels": 1, "bit_depth": 16},
                {"index": 1, "name": "residual", "kind": "audio", "media_type": "audio/wav", "bytes": 960044, "sha256": H("stem-residual"),
                 "href": "/mes/v0/jobs/job_01JC03/outputs/1", "duration_s": 10.0, "sample_rate": 48000, "channels": 1, "bit_depth": 16},
            ],
            "effective": {"stems": ["target", "residual"], "describe": "dog barking",
                          "spans": [{"start_s": 1.2, "end_s": 2.0, "present": True}, {"start_s": 6.0, "end_s": 9.5, "present": False}],
                          "seed": 2890114, "quality": "standard"},
            "provenance": {"engine": AUDIO_ENGINE, "operation": "audio.separate", "profile_version": "0.1",
                           "model": {"id": "sam-audio-base", "title": "SAM-Audio Base", "license": SAM}, "seed": 2890114,
                           "timings": {"received_at": "2026-11-11T21:00:00Z", "run_ms": 3800}},
        },
        "retention": {"outputs_expire_at": "2026-11-11T22:00:05Z", "record_expires_at": "2026-11-12T21:00:05Z"},
        "created_at": "2026-11-11T21:00:00Z", "updated_at": "2026-11-11T21:00:05Z",
    },
    "job-request-separate.json": {
        "operation": "audio.separate",
        "inputs": {"audio": {"upload": "upl_d4"}},
        "params": {"stems": ["speaker", "singing"], "speaker": {"saying": "pass me the salt"}, "seed": 12},
        "model": "auk",
        "policy": {"accepted": ["LicenseRef-Qwen-Research"]},
    },
    "job-holding-separate.json": {
        "id": "job_01JC02", "operation": "audio.separate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "auk", "title": "AuK", "license": AUK},
                 "effective": {"stems": ["speaker", "singing"], "speaker": {"saying": "pass me the salt"}, "seed": 12,
                               "quality": "standard"}},
        "progress": {"stage": "finishing", "fraction": 1},
        "warnings": [{"code": "audio_resampled", "message": "The mixture was resampled from 48000 Hz to 24000 Hz.", "param": "audio"}],
        "result": {
            "outputs": [
                {"index": 0, "name": "speaker", "kind": "audio", "media_type": "audio/wav", "bytes": 1032044, "sha256": H("stem-speaker"),
                 "href": "/mes/v0/jobs/job_01JC02/outputs/0", "duration_s": 21.5, "sample_rate": 24000, "channels": 1, "bit_depth": 16},
                {"index": 1, "name": "singing", "kind": "audio", "media_type": "audio/wav", "bytes": 1032044, "sha256": H("stem-singing"),
                 "href": "/mes/v0/jobs/job_01JC02/outputs/1", "duration_s": 21.5, "sample_rate": 24000, "channels": 1, "bit_depth": 16},
            ],
            "effective": {"stems": ["speaker", "singing"], "speaker": {"saying": "pass me the salt"}, "seed": 12, "quality": "standard"},
            "provenance": {"engine": AUDIO_ENGINE, "operation": "audio.separate", "profile_version": "0.1",
                           "model": {"id": "auk", "title": "AuK", "license": AUK}, "seed": 12,
                           "timings": {"received_at": "2026-11-05T21:00:00Z", "run_ms": 38900}},
        },
        "retention": {"outputs_expire_at": "2026-11-05T22:00:40Z", "record_expires_at": "2026-11-06T21:00:40Z"},
        "created_at": "2026-11-05T21:00:00Z", "updated_at": "2026-11-05T21:00:40Z",
    },
})

# The Mesh profile (spec/profiles/mesh.md) and RFC 0007 (the mesh kind, mesh facts, licence attribution), v0.11.0. The
# offers follow mlxengine-3d/APP-VALIDATION.md (TRELLIS.2: res512/1024/1536, DINOv3 governs and needs its attribution) and
# CANDIDATES.md (SkinTokens: the vroid class conditions on a template skeleton; num_beams=10).
MESH_ENGINE = {"id": "eng_gaea01", "name": "Studio Gaea", "implementation": "gaea", "version": "1.4.0"}
DINOV3 = {"spdx": "LicenseRef-DINOv3", "commercial_use": True, "terms_url": "https://ai.meta.com/resources/models-and-libraries/dinov3-license/",
          "attribution": "Built with DINOv3",
          "notice": "Built with DINOv3. TRELLIS.2 is MIT; its DINOv3 conditioner is under the DINOv3 License, whose trade-control "
                    "and prohibited-use terms apply."}
SKINTOKENS = {"spdx": "MIT", "commercial_use": True, "terms_url": "https://github.com/VAST-AI-Research/SkinTokens"}
MSEED = {"type": "integer", "minimum": 0, "maximum": 9007199254740991, "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}}
MQUALITY = {"enum": ["draft", "standard", "best"], "default": "standard", "x-mes-ui": {"label": "Quality", "widget": "picker"}}
GLB = ["model/gltf-binary"]
# RFC 0009 (mesh.generate_part), v0.14.0: HairDeck's offer as AB-A-0280 and AB-A-0278 give it.
PART_ENGINE = {"id": "eng_gaea01", "name": "Studio Gaea", "implementation": "gaea", "version": "1.7.0"}
HAIRDECK = {"spdx": "LicenseRef-DINOv3", "commercial_use": True, "terms_url": "https://ai.meta.com/resources/models-and-libraries/dinov3-license/",
            "attribution": "Built with DINOv3",
            "notice": "Built with DINOv3. HairDeck is Apache-2.0; its DINOv3 conditioner is under the DINOv3 License, whose "
                      "trade-control and prohibited-use terms apply."}
_SHARE = {"type": "number", "minimum": 0, "maximum": 1}
_EXTENT = {"type": "number", "exclusiveMinimum": 0, "maximum": 1}
SUBJECT_BOX = {"type": "object", "additionalProperties": False, "required": ["x", "y", "width", "height"],
               "properties": {"x": _SHARE, "y": _SHARE, "width": _EXTENT, "height": _EXTENT},
               "x-mes-ui": {"label": "Where the part is", "widget": "box", "help": "Drag a box around the head: hair and face."}}
PREVIEW_OUT = {"name": "preview", "kind": "image", "media_types": ["image/png"], "min": 1, "max": 1}

examples.update({
    "operations-mesh.json": {
        "etag": "\"ops-" + H("mesh-ops")[:12] + "\"",
        "operations": [
            {"operation": "mesh.generate", "profile": "mesh", "profile_version": "0.1", "title": "Image to 3D",
             "summary": "A textured GLB of the object in a picture, with a preview still.",
             "inputs": [{"name": "image", "kind": "image", "required": True, "max": 1, "media_types": ["image/png", "image/jpeg", "image/webp"],
                         "notes": "One object, ideally whole and well lit. A cut-out PNG is used as it is."}],
             "params": {"type": "object", "additionalProperties": False, "properties": {
                 "seed": MSEED, "quality": MQUALITY,
                 "resolution": {"enum": [512, 1024, 1536], "x-mes-ui": {"label": "Resolution", "widget": "picker", "advanced": True}},
                 "max_faces": {"type": "integer", "minimum": 10000, "maximum": 2000000, "default": 300000,
                               "x-mes-ui": {"label": "Most faces", "widget": "stepper"}},
                 "texture": {"enum": ["atlas", "vertex_colors"], "x-mes-ui": {"label": "Surface", "widget": "picker"}},
                 "texture_size": {"enum": [1024, 2048, 4096], "default": 2048, "x-mes-ui": {"label": "Texture size", "widget": "picker"}},
                 "background": {"enum": ["remove", "keep"], "x-mes-ui": {"label": "Background", "widget": "picker"}},
                 "placement": {"enum": ["centered", "grounded"], "default": "centered", "x-mes-ui": {"label": "Placement", "widget": "picker"}},
                 "size_m": {"type": "number", "exclusiveMinimum": 0, "maximum": 10000, "default": 1, "x-mes-ui": {"label": "Size (m)", "widget": "stepper"}},
                 "on_flat": {"enum": ["warn", "fail"], "default": "warn", "x-mes-ui": {"label": "If the result is flat", "widget": "picker", "advanced": True}}}},
             "outputs": [{"name": "mesh", "kind": "mesh", "media_types": GLB, "min": 1, "max": 1}, PREVIEW_OUT],
             "limits": {"min_faces": 10000, "max_faces": 2000000, "max_texture_size": 4096},
             "quality_tiers": ["draft", "standard", "best"],
             "models": [
                 {"id": "trellis2", "title": "TRELLIS.2", "license": DINOV3, "memory_class": "xlarge", "speed_class": "slow",
                  "quality_tiers": ["draft", "standard", "best"], "default": True,
                  "notes": "Draft runs at 512 (about 12 GB), standard at 1024 (about 24 GB), best at 1536 (about 30 GB).",
                  "supports": {"background_removal": True, "resolutions": [512, 1024, 1536], "textures": ["atlas", "vertex_colors"],
                               "texture_sizes": [1024, 2048, 4096], "maps": ["base_color", "metallic_roughness"]},
                  "limits": {"min_faces": 10000, "max_faces": 2000000, "max_texture_size": 4096}},
             ],
             "remote": {"possible": False}},
            {"operation": "mesh.rig", "profile": "mesh", "profile_version": "0.1", "title": "Rig a mesh",
             "summary": "A skeleton and skin weights for a GLB, its geometry untouched.",
             "inputs": [{"name": "mesh", "kind": "mesh", "required": True, "max": 1, "media_types": GLB}],
             "params": {"type": "object", "additionalProperties": False, "properties": {
                 "skeleton": {"type": "string", "enum": ["vrm_humanoid"], "x-mes-ui": {"label": "Skeleton", "widget": "picker"}},
                 "seed": MSEED, "quality": MQUALITY}},
             "outputs": [{"name": "mesh", "kind": "mesh", "media_types": GLB, "min": 1, "max": 1}, PREVIEW_OUT],
             "limits": {"max_input_faces": 2000000, "max_joints": 128},
             "quality_tiers": ["standard"],
             "models": [
                 {"id": "skintokens", "title": "SkinTokens", "license": SKINTOKENS, "memory_class": "large", "speed_class": "slow",
                  "quality_tiers": ["standard"], "default": True,
                  "notes": "Characters on VRM's humanoid skeleton, or a skeleton of its own for anything else. Time grows with the joints, not the vertices.",
                  "supports": {"skeletons": ["vrm_humanoid"], "auto_skeleton": True, "max_influences": 4, "deterministic": False},
                  "limits": {"max_input_faces": 2000000, "max_joints": 128}},
             ],
             "remote": {"possible": False}},
            {"operation": "mesh.generate_part", "profile": "mesh", "profile_version": "0.1", "title": "Make a part for a character",
             "summary": "Hair for an avatar, read from a picture and placed on the avatar's head, with a preview still.",
             "inputs": [{"name": "body", "kind": "mesh", "required": True, "max": 1, "media_types": GLB,
                         "notes": "The avatar the part goes on: a .vrm (0.x or 1.0) or another rigged GLB. It is read, never changed."},
                        {"name": "image", "kind": "image", "required": True, "max": 1, "media_types": ["image/png", "image/jpeg", "image/webp"],
                         "notes": "The character wearing the part. A cut-out PNG is used as it is."}],
             "params": {"type": "object", "additionalProperties": False, "properties": {
                 "part": {"type": "string", "enum": ["hair"], "x-mes-ui": {"label": "Part", "widget": "picker"}},
                 "subject_box": SUBJECT_BOX,
                 "physics": {"type": "boolean", "x-mes-ui": {"label": "Spring bones", "widget": "toggle"}},
                 "texture": {"enum": ["atlas", "none"], "x-mes-ui": {"label": "Surface", "widget": "picker", "advanced": True}},
                 "seed": MSEED, "quality": {"enum": ["standard"], "default": "standard", "x-mes-ui": {"label": "Quality", "widget": "picker"}}}},
             "outputs": [{"name": "mesh", "kind": "mesh", "media_types": GLB, "min": 1, "max": 1}, PREVIEW_OUT],
             "quality_tiers": ["standard"],
             "models": [
                 {"id": "hairdeck", "title": "HairDeck", "license": HAIRDECK, "memory_class": "medium", "speed_class": "fast",
                  "quality_tiers": ["standard"], "default": True,
                  "notes": "Hair for a VRM avatar. Drag the box around the head: hair and face.",
                  "supports": {"parts": ["hair"], "subject_box": "required", "physics": True, "textures": ["atlas", "none"],
                               "background_removal": True}},
             ],
             "remote": {"possible": False}},
        ],
    },
    "job-request-mesh-generate-part.json": {
        "operation": "mesh.generate_part",
        "inputs": {"image": {"upload": "upl_h41r"}, "body": {"asset": "ast_avatar7"}},
        "params": {"subject_box": {"x": 0.25, "y": 0.1, "width": 0.5, "height": 0.4}, "seed": 7},
    },
    "job-holding-mesh-generate-part.json": {
        "id": "job_01JD0F", "operation": "mesh.generate_part", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "hairdeck", "title": "HairDeck", "license": HAIRDECK},
                 "effective": {"quality": "standard", "seed": 7}},
        "progress": {"stage": "finishing", "phase": "render", "step": 1, "steps": 1},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": 0, "name": "mesh", "kind": "mesh", "media_type": "model/gltf-binary", "bytes": 1482752, "sha256": H("hair-glb"),
                 "href": "/mes/v0/jobs/job_01JD0F/outputs/0", "vertices": 21480, "faces": 14320,
                 "bounds": {"min": [-0.131, 1.214, -0.142], "max": [0.129, 1.602, 0.118]}, "texture_size": 1024, "joints": 35},
                {"index": 1, "name": "preview", "kind": "image", "media_type": "image/png", "bytes": 212440, "sha256": H("hair-preview"),
                 "href": "/mes/v0/jobs/job_01JD0F/outputs/1", "width": 768, "height": 768},
            ],
            "effective": {"part": "hair", "subject_box": {"x": 0.25, "y": 0.1, "width": 0.5, "height": 0.4}, "physics": True,
                          "texture": "atlas", "background": "remove", "quality": "standard", "seed": 7},
            "provenance": {"engine": PART_ENGINE, "operation": "mesh.generate_part", "profile_version": "0.1",
                           "model": {"id": "hairdeck", "title": "HairDeck", "license": HAIRDECK}, "seed": 7,
                           "timings": {"received_at": "2026-11-13T20:00:00Z", "queue_ms": 3, "prepare_ms": 1900, "run_ms": 1100}},
        },
        "retention": {"outputs_expire_at": "2026-11-13T21:00:03Z", "record_expires_at": "2026-11-14T20:00:03Z"},
        "created_at": "2026-11-13T20:00:00Z", "updated_at": "2026-11-13T20:00:03Z",
    },
    "job-request-mesh-generate.json": {
        "operation": "mesh.generate",
        "inputs": {"image": {"upload": "upl_m3sh"}},
        "params": {"quality": "standard", "max_faces": 200000, "texture": "atlas", "texture_size": 2048, "placement": "grounded",
                   "size_m": 1.8, "seed": 42},
    },
    "job-request-mesh-rig.json": {
        "operation": "mesh.rig",
        "inputs": {"mesh": {"asset": "ast_k9glb2"}},
        "params": {"skeleton": "vrm_humanoid"},
    },
    "job-holding-mesh-generate.json": {
        "id": "job_01JD07", "operation": "mesh.generate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "trellis2", "title": "TRELLIS.2", "license": DINOV3},
                 "effective": {"quality": "standard", "resolution": 1024, "max_faces": 200000, "texture": "atlas", "texture_size": 2048,
                               "placement": "grounded", "size_m": 1.8, "seed": 42}},
        "progress": {"stage": "finishing", "phase": "render", "step": 1, "steps": 1},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": 0, "name": "mesh", "kind": "mesh", "media_type": "model/gltf-binary", "bytes": 9412032, "sha256": H("knight-glb"),
                 "href": "/mes/v0/jobs/job_01JD07/outputs/0", "vertices": 118204, "faces": 199870,
                 "bounds": {"min": [-0.412, 0.0, -0.287], "max": [0.412, 1.8, 0.301]}, "texture_size": 2048},
                {"index": 1, "name": "preview", "kind": "image", "media_type": "image/png", "bytes": 301877, "sha256": H("knight-preview"),
                 "href": "/mes/v0/jobs/job_01JD07/outputs/1", "width": 768, "height": 768},
            ],
            "effective": {"quality": "standard", "resolution": 1024, "max_faces": 200000, "texture": "atlas", "texture_size": 2048,
                          "background": "remove", "placement": "grounded", "size_m": 1.8, "seed": 42,
                          "model_params": {"steps": 12, "decimation": 200000}},
            "provenance": {"engine": MESH_ENGINE, "operation": "mesh.generate", "profile_version": "0.1",
                           "model": {"id": "trellis2", "title": "TRELLIS.2", "revision": "v0.10.0", "license": DINOV3}, "seed": 42,
                           "timings": {"received_at": "2026-11-09T18:00:00Z", "queue_ms": 4, "prepare_ms": 2100, "run_ms": 61800}},
        },
        "retention": {"outputs_expire_at": "2026-11-09T19:01:04Z", "record_expires_at": "2026-11-10T18:01:04Z"},
        "created_at": "2026-11-09T18:00:00Z", "updated_at": "2026-11-09T18:01:04Z",
    },
    # RFC 0015, v0.20.0: a model that reads the picture through a camera reports it, in the file's frame after placement.
    "job-holding-mesh-generate-camera.json": {
        "id": "job_01JH01", "operation": "mesh.generate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "pixal3d-1024", "title": "Pixal3D 1024", "license": DINOV3},
                 "effective": {"quality": "best", "max_faces": 200000, "texture": "atlas", "texture_size": 2048,
                               "placement": "grounded", "size_m": 1.8, "seed": 7}},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": 0, "name": "mesh", "kind": "mesh", "media_type": "model/gltf-binary", "bytes": 9120448, "sha256": H("dress-glb"),
                 "href": "/mes/v0/jobs/job_01JH01/outputs/0", "vertices": 101433, "faces": 199912,
                 "bounds": {"min": [-0.505, 0.0, -0.311], "max": [0.505, 1.8, 0.296]}, "texture_size": 2048},
                {"index": 1, "name": "preview", "kind": "image", "media_type": "image/png", "bytes": 288406, "sha256": H("dress-preview"),
                 "href": "/mes/v0/jobs/job_01JH01/outputs/1", "width": 768, "height": 768},
            ],
            "effective": {"quality": "best", "max_faces": 200000, "texture": "atlas", "texture_size": 2048,
                          "background": "alpha", "placement": "grounded", "size_m": 1.8, "seed": 7,
                          "camera": {"fov_x_deg": 20,
                                     "to_mesh": [1, 0, 0, 0, 0, 1, 0, 0.9, 0, 0, 1, 5.6, 0, 0, 0, 1],
                                     "crop": [-48, 0, 1120, 1120]},
                          "model_params": {"steps": 12, "fov": 20}},
            "provenance": {"engine": MESH_ENGINE, "operation": "mesh.generate", "profile_version": "0.1",
                           "model": {"id": "pixal3d-1024", "title": "Pixal3D 1024", "license": DINOV3}, "seed": 7,
                           "timings": {"received_at": "2026-12-09T18:00:00Z", "queue_ms": 3, "prepare_ms": 2400, "run_ms": 88300}},
        },
        "retention": {"outputs_expire_at": "2026-12-09T19:01:31Z", "record_expires_at": "2026-12-10T18:01:31Z"},
        "created_at": "2026-12-09T18:00:00Z", "updated_at": "2026-12-09T18:01:31Z",
    },
    "job-holding-mesh-rig.json": {
        "id": "job_01JD09", "operation": "mesh.rig", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "skintokens", "title": "SkinTokens", "license": SKINTOKENS},
                 "effective": {"skeleton": "vrm_humanoid", "quality": "standard", "seed": 9}},
        "progress": {"stage": "finishing", "phase": "render", "step": 1, "steps": 1},
        "warnings": [{"code": "joints_dropped", "message": "The mesh has no fingers to bind: the 30 finger joints of vrm_humanoid were left out.",
                      "param": "skeleton"}],
        "result": {
            "outputs": [
                {"index": 0, "name": "mesh", "kind": "mesh", "media_type": "model/gltf-binary", "bytes": 10220416, "sha256": H("knight-rigged"),
                 "href": "/mes/v0/jobs/job_01JD09/outputs/0", "vertices": 118204, "faces": 199870,
                 "bounds": {"min": [-0.412, 0.0, -0.287], "max": [0.412, 1.8, 0.301]}, "texture_size": 2048, "joints": 22},
                {"index": 1, "name": "preview", "kind": "image", "media_type": "image/png", "bytes": 298114, "sha256": H("knight-rigged-preview"),
                 "href": "/mes/v0/jobs/job_01JD09/outputs/1", "width": 768, "height": 768},
            ],
            "effective": {"skeleton": "vrm_humanoid", "quality": "standard", "seed": 9, "model_params": {"num_beams": 10, "points": 54000}},
            "provenance": {"engine": MESH_ENGINE, "operation": "mesh.rig", "profile_version": "0.1",
                           "model": {"id": "skintokens", "title": "SkinTokens", "license": SKINTOKENS}, "seed": 9,
                           "timings": {"received_at": "2026-11-09T18:10:00Z", "queue_ms": 2, "run_ms": 291000}},
        },
        "retention": {"outputs_expire_at": "2026-11-09T19:14:51Z", "record_expires_at": "2026-11-10T18:14:51Z"},
        "created_at": "2026-11-09T18:10:00Z", "updated_at": "2026-11-09T18:14:51Z",
    },
    "job-failed-mesh-flat.json": {
        "id": "job_01JD0B", "operation": "mesh.generate", "state": "holding", "outcome": "failed",
        "plan": {"model": {"id": "trellis2", "title": "TRELLIS.2", "license": DINOV3},
                 "effective": {"quality": "draft", "resolution": 512, "on_flat": "fail", "seed": 7}},
        "warnings": [],
        "error": {"code": "input_invalid", "reason": "degenerate_result", "param": "image", "job": "job_01JD0B",
                  "message": "The result is flat: its thinnest extent is 0.0001 of its longest (under 0.08). Try another seed, or a "
                             "picture showing the object's depth."},
        "retention": {"record_expires_at": "2026-11-10T18:20:40Z"},
        "created_at": "2026-11-09T18:20:00Z", "updated_at": "2026-11-09T18:20:40Z",
    },
})

# RFC 0010 (image.locate) and RFC 0011 (a subject on image.matte). The locate offers are stand-ins (no model in the
# fleet serves it yet); the matte's are the Forge pack's, a matting model beside a segmenter.
BOX = {"type": "object", "required": ["x", "y", "width", "height"], "additionalProperties": False,
       "properties": {"x": {"type": "number", "minimum": 0, "maximum": 1}, "y": {"type": "number", "minimum": 0, "maximum": 1},
                      "width": {"type": "number", "exclusiveMinimum": 0, "maximum": 1},
                      "height": {"type": "number", "exclusiveMinimum": 0, "maximum": 1}}}
POINTS = {"type": "array", "minItems": 1,
          "items": {"type": "object", "required": ["x", "y", "label"], "additionalProperties": False,
                    "properties": {"x": {"type": "number", "minimum": 0, "maximum": 1}, "y": {"type": "number", "minimum": 0, "maximum": 1},
                                   "label": {"enum": ["include", "exclude"]}}}}
LOCATE_ENGINE = {"id": "eng_41c7e0", "name": "Studio Gaea", "implementation": "gaea-mes-media-server", "version": "1.8.0"}
HEAD = {"x": 0.31, "y": 0.04, "width": 0.38, "height": 0.33}
CHARACTER = {"x": 0.22, "y": 0.02, "width": 0.52, "height": 0.96}
examples.update({
    "operations-image-locate-matte.json": {
        "etag": "\"ops-" + H("ops-locate-matte")[:12] + "\"",
        "operations": [{
            "operation": "image.locate", "profile": "image", "profile_version": "0.1",
            "title": "Locate", "summary": "Where the things you name are in a picture, as boxes, best first.",
            "inputs": [
                {"name": "image", "kind": "image", "required": True, "max": 1, "media_types": ["image/png", "image/jpeg", "image/webp"]},
                {"name": "prompt", "kind": "text", "required": True},
            ],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "count": {"type": "integer", "minimum": 1, "maximum": 16, "default": 1,
                          "x-mes-ui": {"label": "Most boxes", "widget": "stepper", "order": 0}},
                "seed": {"type": "integer", "minimum": 0, "maximum": 9007199254740991,
                         "x-mes-ui": {"label": "Seed", "widget": "seed", "advanced": True}},
            }},
            "outputs": [{"name": "boxes", "kind": "data", "media_types": ["application/json"], "min": 1, "max": 1}],
            "limits": {"max_megapixels": 16, "max_count": 16},
            "quality_tiers": ["standard"],
            "models": [
                {"id": "demo-locate", "title": "Demo locator", "license": APACHE, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["standard"], "default": True, "limits": {"max_count": 16},
                 "notes": "A stand-in: boxes the shapes that stand out from the background. English prompts."},
                {"id": "demo-pointer", "title": "Demo pointer", "license": APACHE, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["standard"], "supports": {"scores": False, "seed": False}, "limits": {"max_count": 1},
                 "notes": "A stand-in that points at one thing, without a score."},
            ],
            "remote": {"possible": False},
        }, {
            "operation": "image.matte", "profile": "image", "profile_version": "0.1",
            "title": "Select subject", "summary": "The main subject as a mask, and cut out; or the one subject you box or point at.",
            "inputs": [{"name": "image", "kind": "image", "required": True, "max": 1, "media_types": ["image/png", "image/jpeg", "image/heic"]}],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "outputs": {"type": "array", "minItems": 1, "items": {"enum": ["mask", "extract"]},
                            "x-mes-ui": {"label": "Outputs", "widget": "picker", "order": 0}},
                "subject": {"oneOf": [
                    {"type": "object", "required": ["box"], "additionalProperties": False, "properties": {"box": BOX}},
                    {"type": "object", "required": ["points"], "additionalProperties": False, "properties": {"points": POINTS}}],
                    "x-mes-ui": {"label": "Subject", "order": 1,
                                 "help": "Box the one thing to cut out, or put a point on it. Leave empty for the whole foreground."}},
            }},
            "outputs": [{"name": "mask", "kind": "mask", "media_types": ["image/png"], "min": 0, "max": 1},
                        {"name": "extract", "kind": "image", "media_types": ["image/png"], "min": 0, "max": 1}],
            "limits": {"max_megapixels": 16},
            "quality_tiers": ["draft", "standard", "best"],
            "models": [
                {"id": "birefnet-matte", "title": "BiRefNet", "license": MIT, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["draft", "standard", "best"], "default": True, "supports": {"subject": ["box", "points"]},
                 "notes": "With a subject, SAM 2.1 picks it out and the matte is kept where its mask is."},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-request-locate.json": {
        "operation": "image.locate",
        "inputs": {"image": {"upload": "upl_c7"}, "prompt": "the character's head including the hair"},
        "params": {"count": 1},
    },
    "job-holding-locate.json": {
        "id": "job_01JE01", "operation": "image.locate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "demo-locate", "title": "Demo locator", "license": APACHE}, "effective": {"quality": "standard", "count": 1}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "boxes", "kind": "data", "media_type": "application/json", "bytes": 121,
                         "sha256": H("boxes-head"), "href": "/mes/v0/jobs/job_01JE01/outputs/0",
                         "value": [dict(HEAD, label="the character's head including the hair", score=0.94)]}],
            "effective": {"quality": "standard", "count": 1, "seed": 11},
            "provenance": {"engine": LOCATE_ENGINE, "operation": "image.locate", "profile_version": "0.1",
                           "model": {"id": "demo-locate", "title": "Demo locator", "license": APACHE}, "seed": 11,
                           "timings": {"received_at": "2026-11-15T16:00:00Z", "queue_ms": 1, "run_ms": 640}},
        },
        "retention": {"outputs_expire_at": "2026-11-15T17:00:01Z", "record_expires_at": "2026-11-16T16:00:01Z"},
        "created_at": "2026-11-15T16:00:00Z", "updated_at": "2026-11-15T16:00:01Z",
    },
    "job-holding-locate-nothing.json": {
        "id": "job_01JE02", "operation": "image.locate", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "demo-locate", "title": "Demo locator", "license": APACHE}, "effective": {"quality": "standard", "count": 4}},
        "warnings": [{"code": "nothing_found", "message": "Demo locator found nothing in the picture for the prompt.", "param": "prompt"}],
        "result": {
            "outputs": [{"index": 0, "name": "boxes", "kind": "data", "media_type": "application/json", "bytes": 2,
                         "sha256": H("boxes-none"), "href": "/mes/v0/jobs/job_01JE02/outputs/0", "value": []}],
            "effective": {"quality": "standard", "count": 4, "seed": 3},
            "provenance": {"engine": LOCATE_ENGINE, "operation": "image.locate", "profile_version": "0.1",
                           "model": {"id": "demo-locate", "title": "Demo locator", "license": APACHE}, "seed": 3,
                           "timings": {"received_at": "2026-11-15T16:01:00Z", "queue_ms": 1, "run_ms": 610}},
        },
        "retention": {"outputs_expire_at": "2026-11-15T17:01:01Z", "record_expires_at": "2026-11-16T16:01:01Z"},
        "created_at": "2026-11-15T16:01:00Z", "updated_at": "2026-11-15T16:01:01Z",
    },
    "job-request-matte-subject.json": {
        "operation": "image.matte",
        "inputs": {"image": {"upload": "upl_c7"}},
        "params": {"subject": {"box": CHARACTER}, "outputs": ["mask", "extract"]},
    },
    "job-request-matte-subject-points.json": {
        "operation": "image.matte",
        "inputs": {"image": {"upload": "upl_c7"}},
        "params": {"subject": {"points": [{"x": 0.47, "y": 0.4, "label": "include"}, {"x": 0.9, "y": 0.2, "label": "exclude"}]}},
    },
    "job-holding-matte-subject.json": {
        "id": "job_01JE03", "operation": "image.matte", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {"id": "birefnet-matte", "title": "BiRefNet", "license": MIT},
                 "effective": {"quality": "standard", "subject": {"box": CHARACTER}, "outputs": ["mask", "extract"]}},
        "warnings": [],
        "result": {
            "outputs": [
                {"index": 0, "name": "mask", "kind": "mask", "media_type": "image/png", "bytes": 48120, "sha256": H("matte-mask"),
                 "href": "/mes/v0/jobs/job_01JE03/outputs/0", "width": 1024, "height": 1536},
                {"index": 1, "name": "extract", "kind": "image", "media_type": "image/png", "bytes": 1620331, "sha256": H("matte-extract"),
                 "href": "/mes/v0/jobs/job_01JE03/outputs/1", "width": 1024, "height": 1536},
            ],
            "effective": {"quality": "standard", "subject": {"box": CHARACTER}, "outputs": ["mask", "extract"],
                          "model_params": {"segmenter": "sam21-segment", "segmenter_score": 0.97}},
            "provenance": {"engine": LOCATE_ENGINE, "operation": "image.matte", "profile_version": "0.1",
                           "model": {"id": "birefnet-matte", "title": "BiRefNet", "license": MIT},
                           "helpers": [{"id": "sam21-segment", "title": "SAM 2.1", "license": APACHE, "role": "subject"}],
                           "timings": {"received_at": "2026-11-15T16:02:00Z", "queue_ms": 2, "run_ms": 2300}},
        },
        "retention": {"outputs_expire_at": "2026-11-15T17:02:03Z", "record_expires_at": "2026-11-16T16:02:03Z"},
        "created_at": "2026-11-15T16:02:00Z", "updated_at": "2026-11-15T16:02:03Z",
    },
})

# RFC 0012: what ran. A prompted extend whose model painted the border and whose seam an inpainter bridged, with the
# quant and the port's licence of each; and a fill that fell back, so provenance names the model that produced it.
KLEIN = {"id": "klein-4b", "title": "FLUX.2 Klein 4B", "license": APACHE}
LAMA = {"id": "lama-inpaint", "title": "LaMa", "license": APACHE}
GAEA = {"id": "eng_7c11d0", "name": "Gaea", "implementation": "gaea", "version": "1.13.0"}
examples.update({
    "job-holding-extend-seam.json": {
        "id": "job_01JF10", "operation": "image.extend", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {**KLEIN, "port_license": "MIT"},
                 "effective": {"quality": "standard", "seed": 3, "canvas": {"left": 0, "top": 0, "right": 256, "bottom": 0}}},
        "warnings": [],
        "result": {
            "outputs": [{"index": 0, "name": "image", "kind": "image", "media_type": "image/png", "bytes": 1482210,
                         "sha256": H("extend-seam"), "href": "/mes/v0/jobs/job_01JF10/outputs/0", "width": 1280, "height": 768}],
            "effective": {"quality": "standard", "seed": 3, "canvas": {"left": 0, "top": 0, "right": 256, "bottom": 0},
                          "model_params": {"model": "klein-4b", "steps": 4, "seam": "lama-inpaint"}},
            "provenance": {"engine": GAEA, "operation": "image.extend", "profile_version": "0.1",
                           "model": {**KLEIN, "revision": "0.5.0", "quant": "int8", "port_license": "MIT"},
                           "helpers": [{**LAMA, "role": "seam", "revision": "0.2.2", "quant": "fp16", "port_license": "Apache-2.0"}],
                           "seed": 3,
                           "timings": {"received_at": "2026-11-29T20:00:00Z", "queue_ms": 3, "run_ms": 9200}},
        },
        "retention": {"outputs_expire_at": "2026-11-29T21:00:10Z", "record_expires_at": "2026-11-30T20:00:10Z"},
        "created_at": "2026-11-29T20:00:00Z", "updated_at": "2026-11-29T20:00:10Z",
    },
    "job-holding-fill-fallback.json": {
        "id": "job_01JF11", "operation": "image.fill", "state": "holding", "outcome": "succeeded",
        "plan": {"model": {**KLEIN, "port_license": "MIT"}, "effective": {"quality": "standard", "seed": 3}},
        "warnings": [{"code": "model_fallback",
                      "message": "FLUX.2 Klein 4B didn't paint the area usably twice; LaMa filled it instead."}],
        "result": {
            "outputs": [{"index": 0, "name": "image", "kind": "image", "media_type": "image/png", "bytes": 1203310,
                         "sha256": H("fill-fallback"), "href": "/mes/v0/jobs/job_01JF11/outputs/0", "width": 1024, "height": 768}],
            "effective": {"quality": "standard",
                          "model_params": {"model": "klein-4b", "steps": 4, "rejected": "marker", "fallback": "lama-inpaint"}},
            "provenance": {"engine": GAEA, "operation": "image.fill", "profile_version": "0.1",
                           "model": {**LAMA, "revision": "0.2.2", "quant": "fp16", "port_license": "Apache-2.0"},
                           "substituted_for": {"id": "klein-4b", "title": "FLUX.2 Klein 4B"},
                           "timings": {"received_at": "2026-11-29T20:05:00Z", "queue_ms": 2, "run_ms": 15100}},
        },
        "retention": {"outputs_expire_at": "2026-11-29T21:05:16Z", "record_expires_at": "2026-11-30T20:05:16Z"},
        "created_at": "2026-11-29T20:05:00Z", "updated_at": "2026-11-29T20:05:16Z",
    },
})

# RFC 0016 (the Motion profile), v0.21.0. The offers are stand-ins, as image.locate's were.
MOTION_ENGINE = {"id": "eng_gaea01", "name": "Studio Gaea", "implementation": "gaea", "version": "1.18.0"}
CONTACT_BONES = ["leftFoot", "leftToes", "rightFoot", "rightToes"]


def motion_job(n, effective, outputs, warnings=(), run_ms=61200):
    model = {"id": "demo-motion", "title": "Demo motion reader", "license": APACHE}
    return {
        "id": f"job_01JM{n:02d}", "operation": "motion.capture", "state": "holding", "outcome": "succeeded",
        "plan": {"model": model, "effective": {k: v for k, v in effective.items() if k != "lost"}},
        "progress": {"stage": "finishing", "phase": "export", "step": 1, "steps": 1},
        "warnings": list(warnings),
        "result": {"outputs": outputs, "effective": effective,
                   "provenance": {"engine": MOTION_ENGINE, "operation": "motion.capture", "profile_version": "0.1",
                                  "model": {**model, "revision": "0.1.0", "quant": "fp16"},
                                  "timings": {"received_at": "2026-12-25T18:00:00Z", "queue_ms": 2, "prepare_ms": 1400, "run_ms": run_ms}}},
        "retention": {"outputs_expire_at": "2026-12-25T19:01:03Z", "record_expires_at": "2026-12-26T18:01:03Z"},
        "created_at": "2026-12-25T18:00:00Z", "updated_at": "2026-12-25T18:01:03Z",
    }


def motion_out(n, frames, bones=22, fps=30):
    return {"index": 0, "name": "motion", "kind": "motion", "media_type": "model/gltf-binary", "bytes": 4 * frames * (1 + 3 + 4 * bones) + 9800,
            "sha256": H(f"motion-{n}"), "href": f"/mes/v0/jobs/job_01JM{n:02d}/outputs/0",
            "duration_s": round(frames / fps, 4), "fps": fps, "frames": frames, "bones": bones}


examples.update({
    "operations-motion.json": {
        "etag": "\"ops-" + H("ops-motion")[:12] + "\"",
        "operations": [{
            "operation": "motion.capture", "profile": "motion", "profile_version": "0.1", "title": "Video to motion",
            "summary": "How a person in a video moves, as a clip any humanoid character can play.",
            "inputs": [{"name": "video", "kind": "video", "required": True, "max": 1, "media_types": ["video/mp4", "video/quicktime"],
                        "notes": "One person, whole body in view, filmed in one shot."}],
            "params": {"type": "object", "additionalProperties": False, "properties": {
                "start_s": {"type": "number", "minimum": 0, "x-mes-ui": {"label": "Start (s)", "group": "Span", "order": 0}},
                "end_s": {"type": "number", "exclusiveMinimum": 0, "x-mes-ui": {"label": "End (s)", "group": "Span", "order": 1}},
                "subject": {"type": "object", "additionalProperties": False, "required": ["x", "y"], "properties": {
                    "time_s": {"type": "number", "minimum": 0}, "x": {"type": "number", "minimum": 0, "maximum": 1},
                    "y": {"type": "number", "minimum": 0, "maximum": 1}},
                    "x-mes-ui": {"label": "Who to follow", "help": "A point on the person. Leave empty for the largest person.", "advanced": True}},
                "camera": {"enum": ["still", "free"], "x-mes-ui": {"label": "Camera", "widget": "picker", "advanced": True}},
                "fov_x_deg": {"type": "number", "exclusiveMinimum": 0, "exclusiveMaximum": 180,
                              "x-mes-ui": {"label": "Field of view (degrees)", "advanced": True}}}},
            "outputs": [{"name": "motion", "kind": "motion", "media_types": GLB, "min": 1, "max": 1},
                        {"name": "contacts", "kind": "data", "media_types": ["application/json"], "min": 0, "max": 1}],
            "limits": {"max_duration_s": 60},
            "quality_tiers": ["standard"],
            "models": [
                {"id": "demo-motion", "title": "Demo motion reader", "license": APACHE, "memory_class": "medium", "speed_class": "standard",
                 "quality_tiers": ["standard"], "default": True, "limits": {"max_duration_s": 60},
                 "supports": {"subject": True, "camera": ["still", "free"], "fov": True, "contacts": True, "world_path": True, "cuts": True,
                              "deterministic": True},
                 "notes": "A stand-in. Reads the body without the fingers."},
                {"id": "demo-mime", "title": "Demo mime", "license": APACHE, "memory_class": "small", "speed_class": "fast",
                 "quality_tiers": ["standard"], "limits": {"max_duration_s": 10}, "supports": {"fingers": True},
                 "notes": "A stand-in that reads hands too, but not the way through the room."},
            ],
            "remote": {"possible": False},
        }],
    },
    "job-request-motion-capture.json": {"operation": "motion.capture", "inputs": {"video": {"upload": "upl_d4nce"}}},
    "job-request-motion-span.json": {
        "operation": "motion.capture", "inputs": {"video": {"asset": "ast_r3hearsal"}}, "model": "demo-motion",
        "params": {"start_s": 4, "end_s": 12.5, "subject": {"time_s": 6, "x": 0.31, "y": 0.52}, "camera": "free", "fov_x_deg": 48},
    },
    "job-holding-motion-capture.json": motion_job(1, {"quality": "standard", "start_s": 0, "end_s": 0.2, "camera": "still", "fov_x_deg": 53.1}, [
        motion_out(1, 6),
        {"index": 1, "name": "contacts", "kind": "data", "media_type": "application/json", "bytes": 233, "sha256": H("contacts-1"),
         "href": "/mes/v0/jobs/job_01JM01/outputs/1",
         "value": {"fps": 30, "frames": 6, "bones": CONTACT_BONES,
                   "still": [[0.98, 0.99, 0.97, 0.98], [0.98, 0.99, 0.95, 0.97], [0.97, 0.99, 0.61, 0.82], [0.97, 0.99, 0.12, 0.34],
                             [0.98, 0.99, 0.03, 0.05], [0.98, 0.99, 0.02, 0.02]]}}], run_ms=900),
    "job-holding-motion-lost.json": motion_job(
        2, {"quality": "standard", "start_s": 4, "end_s": 12.5, "camera": "free", "fov_x_deg": 48, "subject": {"time_s": 6, "x": 0.31, "y": 0.52},
            "lost": [{"start_s": 7.2, "end_s": 7.9}]},
        [motion_out(2, 255),
         {"index": 1, "name": "contacts", "kind": "data", "media_type": "application/json", "bytes": 9411, "sha256": H("contacts-2"),
          "href": "/mes/v0/jobs/job_01JM02/outputs/1"}],
        [{"code": "person_lost", "message": "The person was out of sight from 7.2 to 7.9 s; the motion there is a guess."}], run_ms=15300),
    "job-failed-motion-nobody.json": {
        "id": "job_01JM03", "operation": "motion.capture", "state": "holding", "outcome": "failed",
        "plan": {"model": {"id": "demo-motion", "title": "Demo motion reader", "license": APACHE},
                 "effective": {"quality": "standard", "start_s": 0, "end_s": 3, "camera": "still"}},
        "warnings": [],
        "error": {"code": "input_invalid", "reason": "person_not_found", "param": "video", "job": "job_01JM03",
                  "message": "There is no person in the video. Send one with the whole body in view."},
        "retention": {"record_expires_at": "2026-12-26T18:05:02Z"},
        "created_at": "2026-12-25T18:05:00Z", "updated_at": "2026-12-25T18:05:02Z",
    },
})

OUT.mkdir(parents=True, exist_ok=True)
for name, value in examples.items():
    (OUT / name).write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n")
print(f"wrote {len(examples)} examples to {OUT.relative_to(ROOT)}")
