# MES R0 — build plan

| | |
|---|---|
| **Goal** | MES-PRD R0: a client written only from the spec documents drives an engine with no other knowledge of it |
| **Status** | R0a done (drafts in review). **R0b done** (R0b.1–R0b.3): open and paired modes, pairing, DNS-SD, the WebSocket channel, the MCP binding, mock engine. **R0c done** (R0c.1–R0c.3): MESClientKit, MESInProcess, the `mes` CLI and MESFormsUI. **R0d done:** the conformance suite: engines (`mes-conformance engine`; the mock conforms) and clients (`mes-conformance client`; the `mes` CLI conforms). 53 tests. **R0 is complete:** Lite (L1) and the Image Engine (ENG R1) can start. |
| **Source** | `ml(x)/PixelAgency/Docs/MES-PRD.md` §7.3 (deliverables DLV-1 to DLV-9) and §13 (phasing) |

## Steps

```mermaid
flowchart LR
  A["R0a · Spec drafts<br/>Base 0.1 · Image 0.1<br/>schemas · examples · validator"] --> REV{{"Your review"}}
  REV --> B["R0b · MESCore + MESEngineKit<br/>+ mock engine"]
  B --> C["R0c · MESClientKit + MESFormsUI<br/>+ mes CLI"]
  C --> D["R0d · Conformance suite v0.1"]
  D --> X["Exit: Lite (L1) and the<br/>Image Engine (ENG R1) start"]
```

### R0a: specification drafts (done, in review)

| Deliverable | Where | Check |
|---|---|---|
| Base 0.1 | `spec/base.md` | Review |
| Image profile 0.1 | `spec/profiles/image.md` | Review |
| JSON Schemas | `schemas/v0/` (13 files) | `tools/validate.py`: every `$ref` resolves |
| Examples | `examples/v0/` (19 messages) | Each validates against its schema |
| Profile rules | `operations.json` + vocabulary | Descriptors may use only vocabulary parameters |
| Negative tests | `tools/test_validator.py` | 24 mutations, all rejected |

**Exit:** your review of the two documents. Changes are made in place while the version is 0.1.

### R0b: MESCore, MESEngineKit, mock engine

**R0b.1 (done, 2026-10-09):**
- **MESCore:**
  - Codable types for every schema.
  - A Swift JSON Schema subset validator, matching `tools/validate.py`.
  - The bundled Image operations table and vocabulary, kept identical to `schemas/v0` by a test.
  - The pairing code, matching an independent Python computation.
- **MESEngineKit** serves open mode (loopback only):
  - engine info, operations (with ETag), descriptors and health;
  - uploads: streamed, hashed, `Content-Digest` checked, single-use;
  - jobs: validation against descriptors, model choice by policy and tier, the run slot, wait, release, confirm;
  - ranged outputs, SSE with `Last-Event-ID` replay and heartbeat;
  - grants: same-host, no redirects, checksum checked;
  - the spool with the §13 rules: inputs gone after the run, outputs gone on confirm, release or TTL, crash sweep at
    start;
  - the origin guard, version negotiation, and §12 error bodies.
- **MockEngineCore / `mes-mock-engine`:** all 13 Image operations, with descriptors generated from the profile's own
  tables.

**R0b.1 tests:** 16 in all.
- **MESCore (6):** examples round-trip and validate in Swift, and the code agrees with the profile tables.
- **Engine (10):** every response is validated against the schemas, over live HTTP:
  - IMAGE-001 to IMAGE-004;
  - policy and validation refusals;
  - cancellation and slot hand-off;
  - TTL expiry, the crash sweep;
  - grants: good, wrong token, bad checksum, host rule.

**R0b.2 (done, 2026-10-09):**
- **`paired` mode:**
  - a self-signed P-256 TLS identity, kept in the state directory (never the spool);
  - the pairing endpoints (`POST pairings`, `POST pairings/{id}/confirm` with `Prefer: wait`, `DELETE pairings/self`);
  - the 6-digit code from both fingerprints, with operator approval through `pairingApproval`;
  - bearer tokens stored only as hashes, and per-client job ownership.
- **DNS-SD:** `_mes-engine._tcp` with the §3.1 TXT keys, advertised on the local machine only when the engine is
  loopback-bound.
- **`mes-mock-engine`:** `--paired`, `--approve prompt|auto`, `--state`, `--no-advertise`.
- **4 new tests,** 20 in all, over real TLS with a pinning URLSession client:
  - the same code on both screens, then tokens and ownership;
  - a declined pairing (403) and an undecided one (202);
  - unpairing (401);
  - a restart keeps the certificate and pairings, and a wrong pin is refused;
  - the TXT record.
- **Live:** `dns-sd -L` shows the TXT record, and the served certificate's fingerprint equals `tls.fingerprint_sha256`.

**R0b.3 (done, 2026-10-09):**
- **MCP binding (§15)** at `{path}/mcp`: swift-sdk 0.12.1 `Server` + `StatefulHTTPServerTransport`, one session per
  `Mcp-Session-Id`, bound to the client that opened it (paired tokens apply).
  - One tool per descriptor (`image.fill` → `image_fill`). The input schema is the descriptor's `params` with
    `x-` hints stripped, the inputs as data: URLs or `upload:<id>` (`data` inputs take the vocabulary's JSON),
    and `model` (an enum, each model's licence in the description), `wait_s` (0–300, default 50) and `policy`.
  - A call submits, waits with `notifications/progress` (0–100), and returns a text summary (model, licence,
    warnings, output URLs, expiry), an image preview (the output itself if PNG/JPEG ≤ 1 MB, else a ≤ 1024 px
    JPEG), a `resource_link` per output, and the Job as `structuredContent`. Failures are `isError` results
    carrying the §12 code.
  - Helpers `mes_list_operations`, `mes_get_job` (waits up to `wait_s` for the job to finish),
    `mes_cancel_job`, `mes_confirm_job`. Nothing is confirmed automatically.
- **WebSocket channel (§11)** at `{path}/ws`: subscribe to job ids (replayed from the first event) or `"*"`
  (the client's jobs plus `engine.health`, sent on subscribe and every heartbeat); unsubscribe; cancel; ping/pong;
  `error` frames. The upgrade runs through the same router, so the origin guard and paired auth apply.
- **`idleTimeout`** (default 60 s) closes keep-alive connections idle between requests.
- **Fixed:** `JobRegistry.waitForChange` awaited an unstructured deadline task inside its task group, so every
  long poll (`GET jobs/{id}?wait=`) ran to its full deadline even after the job changed.
- **Spec clarifications** (base.md §11, §15): `error` frames; replay on subscribe; duplicate delivery and
  `(job, seq)`; per-connection `seq` for engine events; refused upgrades are a 4xx; progress may arrive on the
  standalone GET stream.
- **8 new tests,** 28 in all: MCP through the swift-sdk client (tools from descriptors, generate with progress,
  preview and link, data-URL fill, tool errors, a job outliving `wait_s`, cancel); WebSocket through
  URLSessionWebSocketTask (`"*"`, replay and cancel, origin refused, paired tokens and ownership); idle timeout.
- **Live:** `curl` MCP handshake → 17 tools → `image_generate` result; `101 Switching Protocols` on `{path}/ws`.
- **Known gaps:**
  - swift-sdk 0.12.1 routes every server notification to the standalone GET stream, so progress reaches only
    clients that open it (Claude Code and the swift-sdk client with `streaming: true` do).
  - ~~hummingbird-websocket adds its idle timer only after the upgrade decision, which needs a complete request
    head, so a client that never finishes its head holds its connection.~~ **Fixed 2026-10-09 (AB-T-0211):**
    `requestHeadTimeout` (default 10 s). See the hardening note below R0c.3.
  - A refused upgrade answers 400 (hummingbird-websocket's failed-upgrade path), not the 403 a plain request gets.

One Swift package, `MESKit`, in this repo. Its products:

| Product | Contents | Builds on |
|---|---|---|
| **MESCore** | `Codable` types for every schema; the vocabulary; the operations table; validation helpers. No networking. | Foundation |
| **MESEngineKit** | The engine side of Base:<br/>• HTTP routes (engine info, operations, jobs, uploads, outputs, confirm, health);<br/>• SSE with `Last-Event-ID` and a 15 s heartbeat; WebSocket;<br/>• spool and retention sweeper (§13), including the crash sweep;<br/>• pairing (P-256 keys, the HMAC code); `open` mode, loopback only;<br/>• the origin guard; DNS-SD advertisement; the MCP binding.<br/>Engine authors implement one protocol: `operations` plus `run(job)`. | Hummingbird 2 (the ML[X] Image Server runs 2.27) and hummingbird-websocket; swift-sdk (MCP) 0.12.x; CryptoKit; `dns_sd` (the Image Server's `Bonjour.swift` approach) |
| **MockEngine** (executable) | Offers all 13 Image operations with synthetic but rule-abiding results. For example, `fill` changes only the white-mask pixels, `upscale` is exactly ×scale, and `describe` returns canned JSON. Deterministic per seed. | MESEngineKit |

**Exit:**
1. The mock engine passes the Base and Image rules it can be tested on with `curl` and SSE.
2. Its descriptors and messages validate against `schemas/v0` (a test in the package runs the same examples).
3. A crash test (kill during `running`) leaves no spooled media after relaunch.

### R0c: MESClientKit, MESFormsUI, `mes` CLI

| Product | Contents | Builds on |
|---|---|---|
| **MESClientKit** | The client side of Base:<br/>• discovery (NWBrowser) and pairing, with pinned TLS through the URLSession delegate;<br/>• descriptors (with ETag), jobs, uploads, outputs, confirm and release;<br/>• SSE and WebSocket events as `AsyncSequence`s;<br/>• `Retry-After`, idempotency keys, and an optional grant server for custody-keeping clients;<br/>• a pluggable transport, so an app can register an **in-process engine** (Desktop's built-in ForgeCore, DESK:RUN-9). | Foundation, Network |
| **MESFormsUI** | SwiftUI forms from descriptor `params`, following the `x-mes-ui` hints:<br/>• widgets: enum → picker, bounded number → slider or stepper, seed → seed field, `size` → size field, string → text or textarea, boolean → toggle;<br/>• groups, order and advanced sections;<br/>• model offers shown with their licence;<br/>• extensions shown as an optional section. | SwiftUI, DesignScaffold tokens |
| **`mes` CLI** | `discover`, `pair`, `ops`, `run <operation> --input name=file --param k=v`, `jobs`, `get`, `confirm`, `release` | MESClientKit, swift-argument-parser |

**Exit:** `mes run image.fill` against the mock engine works end to end, from discovery and pairing through confirm,
and a MESFormsUI preview renders every mock descriptor.

**R0c.1 (done, 2026-10-09): MESClientKit and MESInProcess.**
- **`MESEngineCore` split out of MESEngineKit.** It holds `MediaEngine`, the job registry, the spool and
  retention, grant fetching and `EngineConfiguration`, with no networking stack. Cross-module internals are
  `package`. MESEngineKit re-exports it, and MockEngineCore now depends only on it.
- **MESClientKit** (Foundation, CryptoKit and Network only, so Lite stays light):
  - `EngineConnection`, the transport-neutral client protocol, with `run`, `follow`, `input(contentsOf:)`
    (inline under the engine's limit, else upload) and `downloadAll`.
  - `HTTPEngineConnection`:
    - open mode, or paired with the engine certificate pinned (SHA-256 of the DER) and a bearer token;
    - `MES-Version` on every request;
    - retries `busy` and `no_capacity` per `Retry-After`;
    - an `operations` ETag cache;
    - uploads carry `Content-Digest`, and downloads are checked against the output's SHA-256;
    - SSE parsed byte by byte (`AsyncBytes.lines` drops the blank lines that end events), resuming with
      `Last-Event-ID`;
    - errors are `MESClientError.engine(MESError, status, retryAfter)`.
  - `EventChannel`: the WebSocket client, with subscribe, unsubscribe, cancel, ping, and messages as events,
    pong or error.
  - `Pairing`: `begin` trusts the certificate on first use, checks it against `tls.fingerprint_sha256`, sends
    the key and nonce, and computes the code. `confirm(wait:)` returns approved or awaiting. `unpair`.
    `ClientIdentity` and the persistable `PairedEngine` support it.
  - `EngineBrowser` and `DiscoveredEngine`: NWBrowser with TXT parsing; `resolve()` returns a base URL.
  - `GrantServer`: a GET-only HTTP listener on Network.framework, with a random bearer token per grant, the
    SHA-256 and size in the grant, and `revoke`.
- **MESInProcess:** `InProcessEngine`, the same `EngineConnection` over the job registry with no sockets, for
  Desktop's built-in ForgeCore (DESK:RUN-9). Errors map to the same `MESClientError` statuses.
- **Found and fixed:**
  - NWBrowser doesn't report services on the DNS-SD local-only pseudo-interface. Loopback engines now register
    on `lo0` (still this machine only), and base.md §3.1 says SHOULD.
  - Resolved addresses describe themselves as `127.0.0.1%lo0`, so URL hosts are now formatted from raw bytes.
- **9 new tests, 37 in all.** They cover:
  - fill end to end (upload and inline inputs, events, a checked download, confirm, then 410);
  - §12 errors, `busy` with `Retry-After`, and idempotency;
  - SSE resume after a given seq;
  - the event channel;
  - a grant served and fetched, with a wrong token (401) and revocation (404);
  - DNS-SD discovery and resolve;
  - pairing (the same code, the pinned connection, `wss`, a wrong pin, unpair, decline);
  - in-process generate, upscale and errors.

**R0c.2 (done, 2026-10-09): the `mes` CLI** (swift-argument-parser, on MESClientKit only).
- **Commands:**
  - `discover`, `pair`, `unpair`, `engines`;
  - `info`, `ops`, `describe <operation>`;
  - `run <operation> -i name=value… -p name=value…` with `--model`, `--commercial-only`, `--allow-remote`,
    `-o`, `--no-confirm` and `--json`;
  - `jobs`, `get`, `download`, `confirm`, `release`.
- **Engine choice:** `--engine` takes a URL, or a paired or discovered engine's id or name. The default is
  `$MES_ENGINE`, then the only paired engine, then the only engine discovered. A paired engine found by discovery
  keeps its pin at its new address.
- **Inputs follow the descriptor.** Text is taken as is, media as file paths (inline under the engine's limit, else
  uploaded), and data as JSON. Repeating a name gives several values. Parameters are JSON when they parse, and
  `size` also takes `WxH`.
- **State:** the client identity (P-256 key, 0600) and pairings live in `--state-dir`, `$MES_HOME` or
  `~/Library/Application Support/mes`.
- **Exit check:** `tools/smoke-cli.sh` runs a paired loopback mock that approves automatically. The run goes
  discover → pair by name → `generate` → `matte` (on the generated image) → `fill` (image plus the matte's mask)
  → `jobs` → `download` (byte-identical) → `confirm` → `unpair` (afterwards `ops` is refused).

**R0c.3 (done, 2026-10-09): MESFormsUI** (SwiftUI and DesignScaffold 0.25: tokens, `SectionHeader`,
`cardSurface`, `LabeledSlider`). R0c's exit criteria are met.
- **Schema to widget.** The `x-mes-ui` hint picks the widget when it fits the schema; otherwise the schema's
  shape decides. Supported widgets:
  - picker (segmented when there are ≤ 4 short options with a default; otherwise a menu with an
    "engine default" entry);
  - multi-select, toggle, slider, stepper, seed (with a dice button; empty means random), size (W × H with
    presets), aspect, colour (`#rrggbb`), text and textarea, integer and number;
  - nested objects; `oneOf` variants (pick one, then edit its fields, which start out valid);
  - a JSON fallback.

  Without order hints, required properties keep the schema's order.
- **`OperationFormModel`** (`@Observable`):
  - values are set by path, and clearing the last nested value removes the object;
  - only values the person set are sent;
  - text inputs; a model choice and policy;
  - extensions, which start from their defaults;
  - validation issues mapped to the top-level field;
  - `missingInputs` and `request(media:)`.
- **Views:**
  - `OperationForm` and `OperationFormContent`: inputs (text areas, plus host-supplied media slots), model
    offers each with a `LicenseLine` (SPDX, a commercial-use dot, a Terms link), the commercial-only and
    remote-allowed toggles, parameters by group, a collapsible Advanced section, and Extensions.
  - Model rows aren't buttons, so the Terms link works inside them.
- **`mes-forms-gallery`:** in a window, an operations sidebar, the form, and the live `JobRequest`.
  `--snapshot <dir>` writes every mock descriptor's form as PNG, light and dark, with advanced fields,
  extensions and `oneOf` variants open (examples in `docs/images/`).
- **Mock:** `image.generate` declares an `x-mock.grain` extension (slider, toggle, colour) and records it in
  `effective.extensions`.
- **Found and fixed:**
  - Flexible-height text editors made fitting sizes wrong, so textareas are now a fixed 64 pt.
  - AppKit clamps windows to the screen, so a taller form was cropped in snapshots; the snapshot window opts
    out.
  - `app.run()` inside an async main's main-actor job never services the main queue, so the gallery's
    top-level code is synchronous.
  - `cacheDisplay` doesn't draw vibrancy materials. Check the live window with `screencapture -l`.
- **7 new tests, 44 in all:**
  - every field of every mock descriptor and of its extension gets a real widget (never the JSON fallback);
  - hint and schema mapping, order and labels;
  - paths and issues;
  - `oneOf` initial values validate;
  - extension defaults and the policy's model exclusion;
  - **every mock descriptor's default form makes a request the in-process engine accepts and runs (13 of
    13)**;
  - edited values (size, seed, quality, an extension, a canvas variant) reach the engine.

**Hardening (done, 2026-10-09, AB-T-0211): the first-request-head deadline.**
- **The fix:** `HeadDeadlineHandler` sits at the front of every connection's pipeline. It closes the connection
  `requestHeadTimeout` (default 10 s) after it opens, unless the pipeline has made its decision by then: either
  Hummingbird's `HTTPConnectionStateHandler` is present (a head was parsed, and the idle timeout takes over) or
  NIO's `WebSocketFrameEncoder` is (the connection upgraded, and pings take over).
- **What it covers:** silent clients, slowloris, malformed heads that stop the parser, and TLS handshakes that
  never start or finish.
- **How it's built:** the server channel is now composed from public types (`HTTP1WebSocketUpgradeChannel`, then
  `TLSChannel`, then `HeadDeadlineChannel`). Hummingbird keeps `HTTPServerBuilder.buildChildChannel`
  package-internal, so an existing builder can't be wrapped.
- **Verified:**
  - 2 new tests, 46 in all. With a 1 s deadline: a silent connection, half a head, and a malformed head with a
    body all close in under 3 s, while an upgraded socket answers pings after 1.6 s and a 3 s long poll
    completes. In paired mode, a connection that never starts TLS closes, and a real client still connects.
  - Live on `mes-mock-engine`: the silent, half-head and malformed connections closed at 10.0 s; a clean
    keep-alive connection stays open under the 60 s idle timeout. Before the fix, all of them were open
    indefinitely.

### R0d: conformance suite v0.1

| Product | Contents |
|---|---|
| **`mes-conformance engine <url>`** | Runs the BASE-nnn and IMAGE-nnn tests, for the features and operations the engine claims, and writes a JSON + Markdown report. Retention is checked by observation: for example, 410 after confirm, and nothing reachable after TTL. |
| **`mes-conformance client`** | Runs the mock engine in scenario mode (errors, `Retry-After`, slow jobs, expiries) and checks a client's behaviour from its requests. |

**Exit:** the mock engine passes all its tests, and the `mes` CLI passes the client tests. R0 is then done, and Lite
(L1) and the Image Engine (ENG R1) can start.

**R0d.1 (done, 2026-10-09): engine conformance.**
- **The catalogue:** [`docs/CONFORMANCE.md`](CONFORMANCE.md), generated by `mes-conformance list`. It has 29 BASE
  tests:
  - the handshake, versioning, the origin guard;
  - paired auth and TLS identity;
  - descriptors and their ETag;
  - the job lifecycle, request errors, idempotency, long polls, job lists;
  - outputs (ETag, byte ranges), confirm and release (410);
  - uploads (digest, single use), grants (bearer, wrong SHA-256);
  - SSE (framing, resume), WebSocket;
  - health, retention limits and observed expiry;
  - MCP tools, pairing.

  And IMAGE-001 to IMAGE-009. IMAGE-009 (descriptors match the operations table) codifies the profile's existing
  prose; spec/profiles/image.md §5 now lists it.
- **Gating:** each test runs only when it applies (a claimed feature, the mode, an offered operation). Otherwise it's
  skipped with a reason.
- **Probing:** the probes speak raw HTTP (the `Wire`, with certificate pinning and no URL cache), not MESClientKit,
  so statuses, headers and framing are what's tested.
- **Media:** test images are made in memory (an sRGB gradient, a grey mask, an EXIF-rotated JPEG, a Display P3 PNG).
  Outputs are decoded to pixels.
- **Schemas:** bundled from `schemas/` (`tools/sync-schemas.sh`; a test keeps the copies identical).
- **`mes-conformance engine <url>`:** open mode, `--pair` (pairs as part of the run, then BASE-090 unpairs at the
  end), `--paired-state` (a `mes pair`), or `--token` with `--pin`. Also `--only`, `--max-ttl-wait` and
  `--grant-host`. It writes `report.json` and `report.md`, and exits 0 when the engine conforms.
- **Found and fixed:**
  - **The engine (and §7.3):** `?wait` on a job already holding waited for the next change, which is its expiry.
    So a client polling just after completion stalled for the whole wait. Held and purged jobs now answer at once.
    The full suite against the mock dropped from 72 s to 3 s, and the engine tests from 25 s to 20 s.
  - **Wire and client kit:** URLSession's URL cache answered the engine's 304 as a cached 200. Both the suite's
    wire and MESClientKit now run without a URL cache.
  - **§7.1:** a request that breaks its descriptor's structure (a required input missing, fewer values than
    `min`, mutually exclusive parameters) is 400 `invalid_request`; 422 is for well-formed requests the engine
    can't accept. This is the line the engine and IMAGE-008 already drew.
  - **Stricter Image checks:** IMAGE-005 also requires upright outputs with no orientation flag (§1.4), and
    IMAGE-006 requires the output to be tagged sRGB (§1.3). The mock passes both.
- **Verified:**
  - 5 new tests, 51 in all:
    - the mock in open mode: every applicable test passes, with BASE-005, 006, 071 and 090 skipped with their
      reasons;
    - observed expiry (BASE-071 alone with a 3 s TTL);
    - paired mode with `--pair`: everything passes, BASE-005, 006, 052, 080 and 090 included;
    - **a deliberately broken engine fails exactly IMAGE-001 and IMAGE-002**, and Base still conforms;
    - the bundled schemas are the repo's.
  - Live CLI against `mes-mock-engine`: open mode 34 passed, 0 failed, 4 skipped; paired with `--pair` 37 passed,
    0 failed, 1 skipped (BASE-071, at a 3600 s TTL).

**R0d.2 (done, 2026-10-09): client conformance. R0 is complete.**
- **Scenario mode:** `EngineConfiguration.interceptor` sees every request first, with its body, and may answer it
  instead of the engine. `responseObserver` sees every final status. Both are documented as being for conformance
  scenarios and debugging, and are nil in production. `logLevel` quiets short-lived engines.
- **`mes-conformance client`:** seven scenarios, each a fresh mock engine on loopback:
  - `normal` (about a second, with progress);
  - `busy` (429, Retry-After: 2) and `no-capacity` (503, Retry-After: 2);
  - `failed`, and `cancelled` (the suite, acting as the engine's operator, cancels the job while it runs);
  - `unknown-error` (a 422 with a code from a future spec);
  - `gone` (outputs answer 410).

  The client does one task per scenario and is judged from the engine's side: the recorded requests and their
  timing, the jobs it left holding, its exit status. That gives eleven checks, CLIENT-001 to CLIENT-023 (see
  [CONFORMANCE.md](CONFORMANCE.md)). SHOULDs, such as sending `MES-Version` or reusing an Idempotency-Key, are
  reported as notes, not failures.
- **Clients under test:** the default is `mes`, the executable beside `mes-conformance`. `--command` takes any
  command-line client as a shell template with `{url}`, `{prompt}` and `{out}`. The run writes
  `client-report.json` and `client-report.md`.
- **BASE-002 tightened:** the engine MUST echo `MES-Version` on responses (§2 rule 4), and now the test requires it.
  `MES-Request-Id` is a SHOULD, reported as a note.
- **Verified:**
  - 2 new tests, 53 in all. **The `mes` CLI passes all 11 client checks** in about 9 s, which is the R0d exit.
  - A naive curl client (polls in a tight loop, never confirms, ignores Retry-After, always exits 0) fails
    CLIENT-003, 004, 010, 011, 020, 021 and 022, and still passes 002 and 005 (its request is valid and it does
    fetch the output).
  - The client test needs `mes` built (`swift build --product mes`).

## Platforms and versions

- **Platform:** macOS 26+ and Swift 6 strict concurrency, matching the fleet. MESCore stays Foundation-only so a Linux
  build is possible later (MES-PRD OQ-5: Python kits come next for other platforms).
- **Dependencies:** pinned by tag, never by local path. The versions start from what the ML[X] Image Server proved:
  Hummingbird 2.27, swift-sdk 0.12.1, swift-argument-parser 1.5+.

## Publishing

Published 2026-10-10 as a public repository, [xocialize/media-engine-spec](https://github.com/xocialize/media-engine-spec)
(MES-PRD OQ-1), with the first tagged draft, `v0.1.0`: Base 0.1 and Image 0.1. Consumers depend on it by URL at a
tag.

Patch releases (MESKit only; the spec is unchanged):
- **`v0.1.1`** (2026-10-11): MESClientKit answers TLS trust at the task level, so event streams work on paired engines.
- **`v0.1.2`** (2026-10-11): SIGTERM ends an engine process promptly. `MESEngineServer.run` bounds the graceful stop
  (`EngineConfiguration.shutdownGracePeriod`, 5 s), so an open event stream or a slow upload no longer holds it up
  indefinitely. Apps that embed the server opt out of signal handling (`handlesShutdownSignals = false`).
- **`v0.1.3`** (2026-10-11): an `output` an operation doesn't offer, such as bit depth 16 where only 8 is offered, is
  refused with 422 `unsupported_parameter` as Image §1.2 says, not `out_of_limits` (AB-T-0231). New conformance test
  IMAGE-010 checks it.

Minor releases (Base 0.1 gains optional fields; old engines and clients still validate):
- **`v0.2.0`** (2026-10-18): a model offer MAY carry `notes`, short usage guidance such as prompting rules (Base §6
  rule 5; `ModelOffer.notes`, at most 1000 characters). The MCP binding's tool description now puts each offer's
  `license.notice` and `notes` on that model's line (Base §15), so an agent sees the terms and the guidance before it
  names the model; the `model` parameter keeps the short line. MESFormsUI shows notes as the model row's help
  (AB-A-0186).
- **`v0.4.0`** (2026-10-19; AB-A-0194, AB-D-0155; PRs #1 and #2): prompt enhancement and adapters. Base and Image
  stay 0.1 drafts; everything new is optional, except that an engine that rewrites prompts must now say so.
  - **Adapters** (Base §6.3): a model offer lists the adapters it takes (`adapters`, `max_adapters`: id, title,
    `plain` or `ic` with ordered `slots`, a strength range, a licence). A request asks for them by id
    (`adapters: [{id, strength?}]`), and an adapter implies its model. Provenance lists them with their licences and
    strengths, and `policy.license: commercial-use` covers them. MESEngineCore checks a request's adapters and chooses
    the model by them (`RunContext.adapters`); the MCP binding takes an `adapters` argument and lists each adapter under
    its model.
  - **Helpers** (Base §10.1): `provenance.helpers` names models that shaped a result without producing it, such as a
    prompt enhancer, with a role; the licence policy covers them too (`helper_skipped_by_policy`). Engines report them
    in `RunOutput.helpers`.
  - **Warning codes** (Base §10.1): an engine MAY use a code no registry defines; clients accept any code.
  - **Operations** (Base §6 rule 6): an engine offers only operations a profile defines.
  - **Prompt enhancement** (Image §1.9): `prompt_enhance` (`auto`, `on`, `off`) on every prompted operation. An engine
    that may rewrite a prompt declares it, warns `prompt_rewritten`, reports the text in `effective.prompt` (or
    `effective.instruction`), and names a separate enhancer in `provenance.helpers` (role `prompt_enhance`);
    `prompt_enhance_ignored` and `prompt_enhance_failed` say when it couldn't.
  - **`image.enhance_prompt`** (Image §3.1): the preview. It takes a prompt, the target operation and model, and
    returns `{prompt, applied, size?}` for the client to show and edit, then run with `prompt_enhance: off`.
  - **Adapter slots** (Image §1.10): an `ic` adapter's slots fill from `references` (generate) or `images` (edit).
  - **Conformance:** BASE-013, BASE-029 and IMAGE-011 to IMAGE-013. The mock offers all of it: three adapters on
    generate, `mock-enhancer`, and `prompt_enhance: on` rewrites.
  - **MCP progress, fixed** (Base §15): progress could be lost for a whole session.
    - The swift-sdk client sends its first standalone GET with the `Last-Event-ID` of initialize's priming event, and
      the transport then resumed that POST stream instead of opening the standalone one. The engine now drops a
      `Last-Event-ID` from a session's first GET.
    - Progress sent before the stream opens now waits and goes out once it does.
- **`v0.5.0`** (2026-10-27; AB-A-0207, Gaea G-7, G-14, G-16, G-18, G-19): MESKit for Gaea, a server whose models are
  plugins that each run in a process of their own. The spec is unchanged.
  - **MESEngineUI, Plugins page:** an engine attaches an `EnginePluginBackend` (`console.attach(backend, plugins:)`) and
    the console gains a Plugins section. Add a plugin by Git repo URL, see its version and a newer release, update it,
    roll it back, switch it or any of its models on and off, and remove it. A plugin signed by a team that isn't
    trusted yet comes back as `PluginInstallOutcome.needsTrust`, and the operator trusts the team or declines. The
    trusted teams are listed, and any but the engine's own can be removed. Types: `EnginePlugin`, `EngineTeam`,
    `EngineTrustedTeam`, `PluginTrustRequest`, `EngineUpdate`.
  - **MESEngineUI, System page across processes:** `SystemMonitorStore(processes:)` takes an `EngineProcessSource`:
    `.currentProcess` (the default, as before), `.processes` (the engine lists its host and worker pids, read with
    `proc_pid_rusage` `ri_phys_footprint`), or `.readings` (the engine supplies the numbers). The Memory tab shows one
    row per process and the total, and the footprint history is the total. `processSource` can be set after the engine
    starts its workers. `SystemTab` is public and the selected tab lives on the store (`store.tab`).
  - **`EngineModel`:** `plugin`, `version` and `update`. The Models page shows them, links a model to its plugin, and
    its Download action is documented as download without load (Gaea's GPP `materialize`).
  - **`ModelEnablement` behind `ModelEnablementStore`:** `init(store:)` loads from any store (Gaea's is its database)
    and throws what the store throws; `JSONFileEnablementStore` is the default and `init(file:)` is unchanged, as is the
    JSON.
  - **MESClientKit, `EnginePicker`:** for a client that knows several servers. Per job it keeps the candidates that
    offer the operation, the named model (or one that serves the requested tier) and the requested adapters, and that
    are reachable and not `unavailable`. It ranks the pinned server first, then by jobs ahead (waiting plus running),
    counting `loadPenalty` (2) more where the model isn't resident. `EnginePin.prefer` falls back and `.only` refuses.
    `EngineCandidate.available(pairings:discovered:)` keeps only paired engines that discovery sees.
  - **Galleries and tests:** `mes-console-gallery` puts the mock's models in two mock plugins and runs two real worker
    processes, so the Plugins page and the per-process System page work over the mock engine. `--snapshot <dir>`
    renders the pages offscreen. New tests: the picker against two live mock servers that offer different models, and
    a new MESEngineUITests target (the Plugins page model, process readings, enablement stores). 89 tests pass (72
    before); the mock engine still conforms (39 passed, 5 skipped in open mode) and so does `mes` (11 of 11).
  - **Source changes for consumers:** `ConsoleSection` gains `.plugins`, so an exhaustive `switch` over it needs a case.
    Iterate `console.sections` instead of `ConsoleSection.allCases`.
- **`v0.6.0`** (2026-10-30; AB-A-0228, [RFC 0004](../rfcs/0004-image-decompose.md) accepted, amended): `image.decompose`
  joins the Image 0.1 draft, for layer-decomposition models such as Ming-Image 0.1 Design-Layer (MLXEngine
  `layerDecompose`, contract 1.48.0). Additive; Base and Image stay 0.1 drafts.
  - **The operation** (Image §3.2): an `image` and an optional `prompt` (the layer plan, front-most first) in; `layers`
    out, front-most first with the background last, each straight-alpha RGBA at the input's size; `composite`, the
    model's own reconstruction, on request (`outputs: ["layers", "composite"]`).
  - **Vocabulary** (Image §2): `layer_count` (1–32, narrowed by the descriptor; exact, or refused), and `outputs` gains
    `decompose_outputs`. `effective.layer_count` is always reported. A count the prompt states meets the same rules.
  - **Refusals:** `layer_count` above the maximum is 422 `out_of_limits`; `outputs` without `layers` is 400
    `invalid_request`; an `outputs` value the descriptor doesn't list is 422 `unsupported_parameter`. That last one is
    a kit change that reaches `matte` too: MESEngineCore used to answer it `out_of_limits`. Schema errors on an array
    item now name the parameter (`outputs`), not the item (`outputs[1]`).
  - **Mock:** a background layer (the input) behind one vertical band per layer, up to 8, recomposing to the input
    exactly; the composite on request; `output` without JPEG. A plan's "Layer N" lines state a count.
  - **Conformance:** IMAGE-014 (count, size, alpha, `effective.layer_count`, the composite), IMAGE-015 (the refusals)
    and IMAGE-016 (the recomposition error, reported, never failed). IMAGE-010 now runs on the mock, against
    decompose's narrowed `output`. Examples: `operations-image-decompose.json`, `job-holding-decompose.json`.
    93 tests pass (89 before); `mes-mock-engine` conforms with 43 passed and 4 skipped in open mode (39 and 5
    before), IMAGE-016 reporting an error of 0.00/255; `mes` still passes 11 of 11 and `tools/smoke-cli.sh` end to end.
  - **Source changes for consumers:** `ImageProfile.operations` has 15 operations, and `ImageProfile.Param.layerCount`
    is new. A client or test that counted 14 operations, or switched exhaustively over the mock's operation ids, needs
    the new one.
- **`v0.6.1`** (2026-10-30; AB-A-0231, Gaea AB-T-0390): the suite is usable with slow but correct models. Ming-Image
  Design-Layer takes about 6 minutes for a 4-layer decompose at its 1024 bucket, and the suite waited 180 s per job, so
  IMAGE-003, -014 and -016 failed on a working engine, and IMAGE-004 failed queued behind them.
  - **`mes-conformance engine --job-timeout <s>`** (default 180; `Probe.Options.jobTimeout`): how long each job may
    run before its test fails. `run` and `settle` default to it, and the long poll waits no longer than the time left.
  - **A job that times out is released** (`DELETE jobs/{id}`), and the failure says so, so later tests don't queue
    behind it.
  - **Decompose is asked at `draft`** where the descriptor offers that tier and takes `quality` (IMAGE-003's decompose
    case, IMAGE-014, IMAGE-016): a probe needs the shape of the result, not its finish. Ming's draft is its 512
    bucket, about 1 minute.
  - **Tests:** a slow decompose fails at a 1 s job timeout and is released, then passes IMAGE-003, -014 and -016 at
    30 s, every run at `draft`. 94 tests pass (93 before). No spec or schema change.
- **`v0.7.0`** (2026-10-30; Gaea phase G2): **Audio 0.1**, and the three Base features audio needs. RFCs
  [0001](../rfcs/0001-assets.md), [0002](../rfcs/0002-streamed-output.md) and [0003](../rfcs/0003-offer-supports-and-voices.md)
  are accepted with amendments (each RFC's Decision section). Base and Image stay 0.1 drafts; everything new is optional.
  - **Audio 0.1** ([`spec/profiles/audio.md`](../spec/profiles/audio.md), from the evaluation's Direction): five generative
    operations, `audio.design_voice`, `audio.speak` (a preset voice, a cloned one, or the model's own), `audio.edit_speech`
    (one edit, AuK's set of fourteen kinds), `audio.generate` (sounds, exact lengths) and `audio.compose` (A-10: songs,
    instrumentals, `cover`/`repaint`/`extend`, an ABC score, timestamps). One label set: 17 emotions with aliases, 9
    styles, 10 cues in one inline syntax (`[laugh]`, `[pause 1.5s]`), 8 lyrics section tags. Seeds are 0 – 2³²−1.
    Licence notices go with results and into the file (A-8, A-9, for Audio). Schemas in
    `schemas/v0/profiles/audio/`: `operations.json`, `operations.schema.json`, `vocabulary.schema.json`,
    `supports.schema.json` (the offer keys and limit fields per operation) and `job-request.schema.json`.
  - **What each offer supports** (Base §6.4, §6.5; RFC 0003): `supports` and `limits` on a model offer, keys typed by
    Base (`stream`, `seed`, `voices`) and the profiles, each a Gate, Warn or Fact. A request implies the offers that
    admit it; a named model that doesn't is 422; a request with no tier may run at a tier that admits it. Voice lists
    by `GET {path}/operations/{op}/models/{model}/voices` (ETag) and `mes_list_voices`; `provenance.voice`; the
    `voice` widget. Image gains `negative_prompt`, `composite` and `max_layer_count` (Image §2.1).
  - **Assets** (Base §8.1, §13 rule 6; RFC 0001): `POST/GET/DELETE {path}/assets`, `{"asset": id}` inputs, `asset:<id>`
    over MCP, `max_asset_ttl_s` and `max_asset_bytes_per_client`; an engine may keep what it derives from an asset
    for its life, keyed by the asset, never by bytes.
  - **Streamed output** (Base §11; RFC 0002, reversing OQ-6 for output): `stream: [{output, encoding?}]`,
    `plan.streams`, `job.output_chunk` events (`pcm_s16le`, `pcm_f32le`); the output is exactly the chunks; the final
    chunk only after success; release is barge-in. Progress gains `phase` and `media_s`; outputs gain `sample_rate`,
    `channels` and `bit_depth`.
  - **MESKit:** `AudioProfile` and `ProfileTable` (shared with Image), `WAVFile`, `ProfileRules` and
    `OfferRequirement` (the kit applies every gate, the request-readable limits and the Warn keys; it removes cues a
    model can't perform), `MediaEngine.voices(operation:model:)` and `assetRemoved(_:)`, `RunContext.streams`,
    `.assets` and `.voice`, `RunReporter.chunk(_:samples:final:)` and `progress(phase:mediaSeconds:)`,
    `ProducedOutput.audio(…)` and `.streamed(_:)`. A new progress phase always passes the throttle (AB-A-0156). MCP
    results inline audio of at most 1 MB.
  - **Mock:** `MockAudioEngine` (tones, noise and chords that obey the profile: three `speak` offers, one streaming,
    three preset voices, two editors, three composers with the evaluation's licence postures) and `MockMediaEngine`,
    which `mes-mock-engine` now serves: Image's 15 operations and Audio's 5.
  - **Conformance:** AUDIO-001 to AUDIO-014; BASE-014 to BASE-018 (supports and voices), BASE-032 to BASE-035
    (assets), BASE-053 to BASE-057 (streaming). The report and CLI say "Audio 0.1: conforms". Every audio test asks
    for an offer's cheapest tier, so `--job-timeout` covers slow models. Examples: `operations-audio-speak.json`,
    `operations-audio-edit-generate.json`, `operations-audio-compose.json`, `voices-kokoro.json`, `asset.json`,
    `job-request-speak-stream.json`, `job-request-edit-speech.json`, `job-request-compose.json`,
    `event-output-chunk.json`, `job-holding-speak.json` and `job-holding-compose.json`.
    102 tests pass (94 before); `mes-mock-engine` conforms with 69 passed and 6 skipped in open mode (BASE-034 also
    passes with `--max-ttl-wait 80`): Base, Image and Audio 0.1.
  - **Source changes for consumers:** `Feature` gains `assets` and `streaming`, `EventType` gains `outputChunk`, and
    `InputValue` gains `asset`, so exhaustive `switch`es over them need a case. `MediaEngine` gains two requirements
    with defaults. `ImageProfile.OperationSpec` and `.Table` are now `ProfileOperationSpec` and `ProfileTable`
    (aliases kept). MCP lists five helpers, not four. `Descriptor.Limits` keeps profile fields in `profile`.
    `mes-mock-engine` is named "MES Mock Engine" (was "MES Mock Image Engine"); `MockImageEngine` alone is unchanged.
    `mes` still passes 11 of 11 and `tools/smoke-cli.sh` end to end.

- **`v0.8.0`** (2026-10-30; for Gaea G2 and Gaea Lab, AB-A-0232): **the client side of Audio 0.1**, so a
  client built on MESKit drives what v0.7.0 added to engines. No spec or schema change.
  - **MESClientKit:** `EngineConnection` gains `createAsset(contentsOf:mediaType:ttlSeconds:)`, `assets()`,
    `asset(_:)`, `deleteAsset(_:)`, `voices(operation:model:)` and `sample(of:)`, each with a default that answers as an
    engine without the feature (404 `not_found`), so older conformers still compile. `HTTPEngineConnection` sends
    assets with `Content-Digest`, revalidates voice lists by ETag per offer, and fetches a voice's `sample` only from
    the engine's own origin. `AssetLibrary` (an actor) keeps files as assets by content, reuses one while it lives, and
    on 422 `input_invalid` naming an input with its assets creates them again and submits once more (§8.1).
    Streaming: `OutputChunk` (`samples`, and the plan's `format`), `ChunkReader` (each output's chunks in order and
    once, the format from `job.plan`, a gap an error, a job that ends unfinished `StreamIncomplete`),
    `outputChunks(job:output:after:)` as an `AsyncThrowingStream` over SSE (resuming from a snapshot's
    `plan.streams`), `EventChannel.outputChunks(job:output:)` over the WebSocket, `runStreaming`/`followStreaming`
    (a chunk callback, then the held job; a cancelled one returns its outcome), and `WAVStreamWriter`, which writes
    chunks to WAV as they arrive in §10.1's format, so the file equals the engine's output. `MediaType.infer` spells
    `.wav` as `audio/wav` and `.m4a` as `audio/mp4`, as the Audio profile lists them.
  - **MESInProcess:** assets and voice lists from the registry; chunks arrive through `events`/`outputChunks` with no
    sockets.
  - **MESFormsUI** (now on MESClientKit): the `voice` widget (`FieldWidget.voice`, from the hint or a string parameter
    named `voice`) picks from the effective model's list through `OperationFormModel.voiceSource`
    (`VoiceSource(engine:)`), reloaded when the model changes, with each voice's languages, tags, notes, licence and
    sample; a voice the model doesn't list is an issue. `stream` and `canStream` put `stream` in the request ("Stream
    as it's made" in the model section). `AudioInputWell` (choose or drop a file, play it), `AudioPlayerView` (play,
    scrub, the file's format), `AudioPlayback`, and `PCMStreamPlayer`, which plays chunks as they arrive on
    AVAudioEngine. `mes-forms-gallery` shows Audio's five forms with the mock's voices.
  - **`mes`:** `mes voices <op> <model>`; `mes assets` (`list`, `add <file> --ttl`, `rm <id>…`); media inputs as
    `asset:<id>` or `asset:<file>` (kept for `--asset-ttl`, sent again if the engine lost it); `mes run --stream`
    (`--stream-encoding`) writes each streamed output to `<job>-<output>.stream.wav` as chunks arrive, removed if the
    job fails; `mes describe` names models that stream or have voices, and the streamable outputs.
  - **Tests:** assets, `AssetLibrary` re-creation, voices and ETag, streaming over SSE (and resuming), `runStreaming`
    in both encodings with the written file equal to the output, purged replays without samples, cancellation, the
    WebSocket with overlapping subscriptions, `ChunkReader`, the same in process, and the forms' voices, streaming,
    PCM conversion and views rendered offscreen. 117 tests pass (102 before). `tools/smoke-cli.sh` adds the audio
    leg: a designed voice kept as an asset, `audio.speak --stream` whose streamed file equals the downloaded output
    byte for byte, the asset by id, `mes assets rm`, and a preset voice. `mes` still passes 11 of 11.
  - **Source changes for consumers:** `FieldWidget` gains `.voice`, so exhaustive `switch`es over it need a case.
    MESFormsUI depends on MESClientKit. `EngineConnection`'s new requirements have defaults.

- **`v0.9.0`** (2026-10-31; Gaea phase G3 order 1, AB-A-0235): **Video 0.1**, its evaluation, and what Base needs for
  it ([RFC 0005](../rfcs/0005-video-in-base.md), accepted). Base, Image and Audio stay 0.1 drafts; everything new is
  optional, except that a client must now show a licence's `notice` with results in every profile (A-8, which was
  Audio's).
  - **Evaluation** ([`docs/VIDEO-EVALUATION.md`](VIDEO-EVALUATION.md)): what LTX 2.5 (`MLXLTX25Package`, four tiers),
    SeedVR2, FlashVSR and RIFE do, read from their packages, and MLXToolKit's video request types; Gaea PRD §10 and
    Engines-PRD §6. Its Decisions bind the plugins: seconds in requests and frames in results; one AAC track inside a
    video, `soundtrack` as the output's audio, transformations keeping the source's audio (the engine remuxes it, since
    none of the frame-stream packages does); MP4 or QuickTime on the wire; LTX's tiers as offers; previews as frames;
    users' acceptance for licences that bind users. §7 lists what each package does that breaks a rule, and §8 what
    MLXEngine and the packages need.
  - **Video 0.1** ([`spec/profiles/video.md`](../spec/profiles/video.md)): `video.generate` (text; a first and last
    frame; keyframes at times; a soundtrack to follow; subject references and `ic` adapter slots by kind),
    `video.extend`, `video.retake` (picture, sound or both), `video.upscale` (`content` required, exact size) and
    `video.interpolate` ((N − 1) × factor + 1 frames). Vocabulary: `duration_s`, `fps`, `size` / `aspect` +
    `resolution`, `keyframe_times`, `audio`, `after_s`/`before_s`, `start_s`/`end_s`, `retake`, `scale`, `content`,
    `factor`, `seed`, `quality`, `output` (`{media_type, codec}`), `prompt_enhance`. Grids are Facts
    (`frame_step`, `size_step`) and snaps warn. Supports keys, limit fields and twelve warning codes. Generated
    clips MUST say they are AI-generated in the file; transformations keep an input's marking. Schemas in
    `schemas/v0/profiles/video/`: `operations.json`, `operations.schema.json`, `vocabulary.schema.json`,
    `supports.schema.json` and `job-request.schema.json`.
  - **Base** (RFC 0005): outputs gain `frames`, and a video output's `sample_rate`/`channels` are its audio track's,
    present exactly when it has one (B-1); `job.preview` gains a schema with `output`, `at_s` and `frame` (B-2);
    §10.2 takes A-8 and A-9 for every profile, with a table of where each format keeps the licence (B-3), says
    AI-content markings, watermarks and provenance manifests travel (B-5), and adds `user_accept_required` with
    `policy.accepted`: such an offer runs only for a request that lists its `spdx`, else 422 `policy_unmet` with
    `reason: "terms_not_accepted"` (B-4). Audio §1.12 points to Base.
  - **MESKit:** `VideoProfile` (the table, vocabulary, keys, limit fields, `FrameStep`, size and aspect helpers);
    `VideoProfileRules` (structure, gates, the request-readable limits, warnings), wired into `ProfileRules` and
    `MediaEngine.validate`; `Output.frames`, `License.userAcceptRequired`, `Policy.accepted`, and the kit's policy
    refusals naming the terms to accept (models, adapters, and now voices' own licences); `ProducedOutput.video(…)`;
    `RunReporter.preview(_:mediaType:output:atSeconds:frame:)`; the MCP model lines and `policy.accepted` argument;
    `ProfileOperationSpec.exclusiveParams` and `adapterInputs`. `mes run --accept <spdx>`; `mes describe` names
    models whose users accept terms; video outputs print frames, rate and sound.
  - **Mock:** `MockVideoEngine` and `Clips` (MP4 with H.264 or HEVC and AAC, written and read with AVFoundation, comment
    and copyright items). Offers shaped like the fleet's: `mock-ltx-compact` (default, `draft`, one stage) and
    `mock-ltx-standard` (two stages, keyframes, previews, adapters) under a licence each user accepts, `mock-video-open`
    (Apache-2.0, silent), `mock-seedvr2`, `mock-flashvsr` (live action only) and `mock-rife`. `MockMediaEngine` serves
    all three profiles' 25 operations.
  - **MESFormsUI:** `VideoInputWell`, `VideoPlayerView` (AppKit's `AVPlayerView`), `VideoFacts`, `FramePreviewStrip`,
    `FramePreviews` (a running job's stills from its events), `FrameThumbnails`, `LicenseAcceptances` and
    `LicenseAcceptanceView`; a form sends `policy.accepted` for what its user accepted, and a named model awaiting
    acceptance is an issue. A `numberList` widget for `keyframe_times`. The gallery shows the video forms.
  - **Conformance:** VIDEO-001 to VIDEO-015 and BASE-019, sized for `--job-timeout` on the cheapest tier (256×256, 9
    frames at 24 fps; a 128×96, 17-frame H.264 + AAC fixture). The report and CLI say "Video 0.1: conforms". Examples:
    `operations-video-generate.json`, `operations-video-upscale-interpolate.json`, `job-request-video-generate.json`,
    `job-request-video-retake.json`, `job-holding-video-generate.json`, `event-preview-frame.json`,
    `error-terms-not-accepted.json`; eight new negative tests (54 in all).
    134 tests pass (117 before); `mes-mock-engine` conforms with 85 passed and 6 skipped in open mode: Base, Image,
    Audio and Video 0.1. `tools/smoke-cli.sh` adds a video leg (generate with `--accept`, refused without it,
    interpolate the result); `mes` still passes the client suite.
  - **Source changes for consumers:** `FieldWidget` gains `.numberList`, so exhaustive `switch`es over it need a case.
    `ProfileOperationSpec` gains two optional fields, `Output`'s initializer a `frames` argument (defaulted), `License`'s
    a `userAcceptRequired` argument (defaulted), `Policy`'s an `accepted` argument (defaulted). `RunReporter.init` gains
    an optional `framePreview` sink. `MockMediaEngine` has a `video` member, and its descriptors include five video
    operations: a test that counted 20 operations needs 25. An offer whose licence sets `user_accept_required` no
    longer runs for clients that don't send `policy.accepted`.

- **`v0.9.1`** (2026-11-01; AB-A-0244, for Gaea's release CI, AB-T-0409): MESKit builds and its tests pass on Xcode 26
  (Swift 6.3) as well as Xcode 27 (Swift 6.4); the spec is unchanged. `.github/workflows/build.yml` builds every product
  in release, then the tests, on GitHub's `macos-26` runner with its newest Xcode, for every push and tag.
  - **Swift 6.3:** `WAVFile`'s 32-bit decoders read each word through a helper with typed parts (6.3 can't type-check
    the four shifted bytes in reasonable time); MCP's `mes_list_operations` and `mes_list_voices` pass
    `structuredContent` as a typed `Value?`, so 6.3 picks swift-sdk's non-generic initializer, as 6.4 does, rather
    than the generic one that throws.
  - **macOS 26:** `Clips.read` runs its blocking sample loops on a queue of its own: there the reader needs a
    cooperative thread to make progress, and three clips read at once on the runner's three cores took every one and
    waited for ever. `Clips.write` writes MP4 as M4V (Apple's MP4, `video/mp4` by Video §1.1), because macOS 26's
    writer leaves the iTunes items, the comment `©cmt` and the copyright, out of a `.mp4`; on macOS 26 the mock failed
    VIDEO-013 against itself. An engine that writes MP4 with AVFoundation on macOS 26 has the same problem.

- **`v0.10.0`** (2026-11-05; Gaea G5 order 3, AB-A-0250): **separation, and what AuK's editor needs**
  ([RFC 0006](../rfcs/0006-audio-separate-and-auk-edits.md), accepted). Audio stays a 0.1 draft and every change is
  additive: a 0.9 client never sends the new values, and the new keys default to today's behaviour.
  - **`audio.separate`** (Audio §3.6, gap S-1): a mixture in, one audio output per stem out, named by the stem and the
    mixture's length. Stems are a registered set: AuK's `speaker`, `singing` and `voices`, and the music separators'
    `vocals`, `instrumental`, `drums`, `bass` and `other` (G-29: HTDemucs and Mel-Band-RoFormer make `vocals` and
    `instrumental`). `stems` asks for some (absent: the offer's, less `speaker`); `speaker` picks one speaker,
    `{ordinal}` or `{saying}`. Every offer states `supports.stems` and `supports.stem_method` (`masked`, or
    `regenerated`: AuK's stems are made again, so nothing may be derived by subtraction), and `speaker_selection`
    gates the pick. `max_duration_s` bounds the mixture (AuK 30 s). The speaker stem without a pick, a pick without it,
    and a stem twice are 400.
  - **`edit_speech`:** a `dereverb` kind (S-2); a `hum` cue (S-3); `supports.cue_placement` (`edge`, `inline`) gates
    where an `add_cue` goes (S-4); `supports.remove_all_cues` lets an offer refuse a `remove_cue` with no cue, as AuK
    does (S-6, found in AuK's surfaces); `target_duration_s` fits an edited take to a length, gated by
    `supports.target_duration` and bounded by `max_duration_s` (S-5).
  - **Schemas:** `operations.json` gains `audio.separate` with stem outputs (an output field, `stem`), and
    `target_duration_s` on `edit_speech`; the vocabulary gains `stem`, `stems`, `speaker`, `hum` and `dereverb`;
    `supports.schema.json` gains `separate_supports` (with `stems` and `stem_method` required), `separate_limits` and
    the three `edit_speech` keys; the job request schema takes `audio.separate`.
  - **MESKit:** `AudioProfile.stems`, `cuePlacements`, `speakerSelections`, `stemMethods`, `editFields` and the new
    `Param` and `SupportsKey` names; `ProfileOperationSpec.IO.stem`. `AudioProfileRules` applies the new 400s and gates
    and the limit on `target_duration_s`, and the plan names the stems a separation makes (`effective.stems`);
    `RunContext.stems` tells an engine which to make, in order. Clients: `JobResult.output(named:)`,
    `JobResult.stems`, `EngineConnection.downloadStems`.
  - **Mock:** `mock-separator` (default; masked vocals and instrumental, 44.1 kHz stereo), `mock-separator-voices`
    (`named_only`; regenerated speaker, singing and voices, picked either way, ≤ 30 s) and `mock-separator-flash`
    (regenerated, picked only by words); `mock-editor-research` takes AuK's shape (edge-only cues, one kind removed at
    a time, `hum`, `dereverb`, fitting to a length). `MockMediaEngine` serves 26 operations.
  - **MESFormsUI:** the Audio fields follow the request's offers: `stems` lists what they make, `speaker` the pick
    kinds they take, and `edit` shows its kind, then only that kind's fields, with labels, cues and placements
    narrowed to the model. The form says before sending what an engine would refuse (the speaker stem without a pick,
    a stem or edit the chosen model lacks, a length it can't fit, every cue on an editor that removes one kind).
  - **Conformance:** AUDIO-015 (each offer's stems: names, facts, the mixture's length, `effective.stems`), AUDIO-016
    (stem and pick gates, the 400s), AUDIO-017 (an over-long mixture is `out_of_limits`, at submission or as the job's
    error), AUDIO-018 (cue placement, removing every cue, `target_duration_s`); AUDIO-001 reads stem outputs, AUDIO-002
    requires `stems` and `stem_method`. A separator whose stems are short fails AUDIO-015 and nothing else. Examples:
    `operations-audio-separate.json` (HTDemucs-like and AuK offers), `job-request-separate.json`,
    `job-holding-separate.json`, `job-request-edit-speech-fit.json`, and AuK's real `edit_speech` offer; nine new
    negative tests (63 in all). `tools/smoke-cli.sh` adds a separation leg. 142 tests pass (134 before);
    `mes-mock-engine` conforms with 89 passed and 6 skipped in open mode: Base, Image, Audio and Video 0.1.
  - **The conformance tool.** Build it from the tag: `swift build -c release --product mes-conformance`, then
    `.build/release/mes-conformance engine <url>`. A `mes-conformance` built before `v0.10.0` doesn't know
    `audio.separate` and fails AUDIO-001 on an engine that offers it.
  - **Source changes for consumers:** `AudioProfile.cues` and `editKinds` gain a value each, and `MockMediaEngine`'s
    descriptors gain one operation (26). `MockAudioEngine`'s `mock-editor-research` now refuses an inline cue and a
    `remove_cue` without a cue.

- **`v0.10.1`** (2026-11-05; AB-A-0252, for Gaea's G5 exit): **every job request the conformance suite sends carries
  users' acceptance.** The spec and MESKit are unchanged. Before, only `minimalRequest` added it, so a test that built
  its own request naming a model got 422 `policy_unmet` (`terms_not_accepted`) from an offer whose licence has
  `user_accept_required` before the check it meant to make: against Gaea with AuK enabled, BASE-015, BASE-016,
  BASE-056, AUDIO-006, AUDIO-008, AUDIO-009 and AUDIO-015 to AUDIO-018 failed. Now `Probe.connect` sets
  `Wire.jobDefaults`, which `Wire.json` applies to every `JobRequest` posted to `jobs`: `Probe.acceptance(d,
  request.policy)` adds each licence of the operation's offers and adapters whose users must accept it to
  `policy.accepted`, keeping what the request already says. BASE-019's request without acceptance passes
  `defaults: false`, so it still probes the refusal. A mock test serves every Audio offer under a licence that needs
  acceptance: BASE-015, -016, -019, -056 and every AUDIO test pass, and with the default removed, the named-model ones
  fail on `policy_unmet`. 143 tests pass (142 before).

- **`v0.11.0`** (2026-11-09; AB-A-0261, Gaea's fourth profile): **Mesh 0.1, and what Base needs for 3D**
  ([RFC 0007](../rfcs/0007-mesh.md), accepted). Base stays a 0.1 draft; every change is additive.
  - **Base:** the `mesh` kind (`model/gltf-binary`); a mesh output's facts (`vertices`, `faces`, `bounds` REQUIRED;
    `texture_size` exactly when textured, `joints` exactly when skinned); `license.attribution`, words a client shows
    verbatim wherever it shows a notice and an engine writes into the file (TRELLIS.2: `LicenseRef-DINOv3`, "Built with
    DINOv3"; a model built from parts states the governing part's licence and every part's attribution); GLB's row in
    §10.2 rule 2's table; profiles may register error reasons; MCP model lines and result summaries carry attributions.
  - **Mesh 0.1** ([`spec/profiles/mesh.md`](../spec/profiles/mesh.md)): `mesh.generate` (one image → a GLB and a
    `preview` PNG; `seed`, `quality`, `resolution`, `max_faces`, `texture` atlas or vertex colours, `texture_size`,
    `background`, `placement` centred or grounded, `size_m`, `on_flat`) and `mesh.rig` (a GLB → the same geometry,
    vertex for vertex, with one skin; `skeleton` a registered template, `vrm_humanoid` first, or the model's own).
    Conventions: everything in the file, no required extensions, triangles with normals, +Y up, metres, the front facing
    +Z, fitted to `size_m`. A result whose thinnest extent is under 0.08 of its longest (AB-R-0059's card) warns
    `flat_result`, or fails 422 `input_invalid`, reason `degenerate_result`, with `on_flat: fail`. `supports`:
    `background_removal`, `resolutions`, `textures`, `texture_sizes`, `maps`, `skeletons`, `auto_skeleton`,
    `max_influences`, `deterministic`; limits `min_faces`, `max_faces`, `max_texture_size`, `max_input_faces`,
    `max_joints`. MESH-001 to MESH-012.
  - **Schemas, examples, validator:** `schemas/v0/profiles/mesh/`; six examples (TRELLIS.2- and SkinTokens-shaped
    offers, a generate and a rig job, a flat result refused); `tools/validate.py` checks a preview per mesh, placement
    against `size_m`, a flat result warned, joints on rig results, offers' gate lists within the descriptor, and
    registered reasons on their codes. 54 examples; 89/89 mutations rejected (63 before).
  - **MESKit:** `Kind.mesh`, the facts on `Output`, `MeshBounds`, `License.attribution`, `MeshProfile` and `GLB` (read,
    write, facts, the conventions' problems) in MESCore; `MeshProfileRules` (400s, gates, limits) and, for every engine,
    the kit reads a mesh output's facts from its GLB and applies the flatness check (`ProducedOutput.mesh(url)` is all
    an engine returns); `MockMeshEngine` (an icosphere coloured from the image, a preview rendered in software, a
    two-offer rig with `vrm_humanoid`); `JobResult.meshes`, `preview(for:)`, `EngineConnection.downloadMesh`;
    MESFormsUI `MeshView`, `MeshScene`, `MeshFacts`, `MeshInputWell`, and the attribution on `LicenseLine`;
    MESEngineUI shows an offer's attribution on its model card; `mes` prints mesh facts and saves `.glb`.
  - **Why SceneKit:** macOS has no GLB loader (ModelIO's `canImportFileExtension("glb")` is false, `SCNScene(url:)`
    refuses it, Quick Look has no glTF generator), and RealityKit's materials can't show per-vertex colour, which
    TRELLIS.2 writes. `MeshScene` builds SceneKit geometry from MESCore's reader; the preview PNG covers what it can't
    read (Draco, meshopt). Output viewers live in MESFormsUI next to the audio and video players: MESEngineUI is the
    operator's console and shows jobs, not their media.
  - **Source changes for consumers:** `Kind` gains `.mesh`, so exhaustive `switch`es over it need a case.
    `MockMediaEngine`'s descriptors gain two operations.

- **`v0.12.0`** (2026-11-09; AB-A-0260, from Craft Anything, Gaea's first real client): **`prepare_ms`, and the idle
  policy on `/health`.** Base stays a 0.1 draft; both are additive.
  - **`prepare_ms`** (Base §10.1): the registry measures the time a running job spends in progress stage `preparing`
    (Gaea 1.3 reports downloads and loads there; the normalizer maps ModelProgress `downloading`/`loading` to it) and
    reports it as `prepare_ms`, with `run_ms` the rest. The client had seen 531 s of `run_ms` that was a 19 GB download.
    It is measured before progress throttling, so a short preparation still counts. No engine API change.
  - **`GET /health`** (Base §14): `memory.idle_unload_s` (the engine's idle policy), `resident_until` (when each resident
    model unloads if it stays idle) and `x-<vendor>.<name>` members. `MediaEngine.health(_:)` (default: unchanged) lets an
    engine fill them, and its memory, over the kit's status, queue and resident models.
  - **Source changes for consumers:** `Health` encodes and decodes its `extensions` itself; its memberwise init gains
    defaulted parameters.
  - 163 tests pass (160 before); `tools/test_validator.py` 92/92. The other part of AB-A-0260, RGB PNGs for opaque
    pictures, is pixel-agency-normalizer v0.3.1.

- **`v0.13.0`** (2026-11-11; AB-A-0269, from mlx-audio's SAM-Audio port, for its Gaea plugin): **`audio.separate` by
  description, and an offer's watermark** ([RFC 0008](../rfcs/0008-separate-described-target.md)).
  - **Audio §3.6:** `describe` names the sound to separate in a few words; the stems `target` (that sound) and
    `residual` (the mixture without it) join the registry; `spans` (`{start_s, end_s, present}`, 1 to 32, not
    overlapping) say where the sound is heard or isn't. Gates `supports.described_target` and `supports.spans`.
    `describe` beside a labelled stem or a speaker pick, `target` or `residual` without `describe`, `spans` without
    `describe`, and a backwards or overlapping span are 400; a span past the mixture's end is `out_of_limits`, at
    submission or as the job's error, never clipped. `effective.describe` and `effective.spans` report what ran.
  - **Base §6.4:** `supports.watermark`, a Fact naming the scheme whose watermark every output of an offer carries
    (`audioseal`). Not a licence notice.
  - **MESKit:** `SeparationSpan`; `AudioProfileRules` applies the 400s, both gates and the default stems;
    `RunContext.describe`, `.spans` and `checkSpans(mixtureSeconds:sampleRate:)` (the engine calls it once it has read
    the mixture); `JobResult.describedSound` and `separationSpans`; `ModelOffer.watermark`; the mock's
    `mock-separator-described`; MESFormsUI's description field (with the few-words hint), spans editor and watermark
    on the model row, each only for offers that state them.
  - **Source changes for consumers:** `FieldWidget` gains `.spans` (an exhaustive `switch` over it needs the case);
    `AudioProfile.stems` has two more labels.
  - AUDIO-019 to AUDIO-021; AUDIO-002 checks the new keys against `stems`; AUDIO-015 runs labelled stems only.
  - 172 tests pass (163 before); `tools/validate.py` OK with 56 examples; `tools/test_validator.py` 101/101; the mock
    conforms with 104 passed, 6 skipped. The engine contract's side is AB-A-0268 (mlx-engine), open; the MES shape
    doesn't wait on it.

- **`v0.14.0`** (2026-11-13; AB-A-0280, from Gaea's AB-T-0482, for HairDeck and mlx-3d's `gaea-plugin-hairdeck`): **a
  part made to fit a body, `mesh.generate_part`** ([RFC 0009](../rfcs/0009-mesh-generate-part.md)).
  - **Mesh §3.3:** `image` and `body` (the rigged GLB or `.vrm` the part goes on, read and never changed, not held to
    §1.1–1.2) give a rigged part in the body's coordinates: one skin whose root joint is the body's bone by name and
    place (for `hair`, the head), chain bones and `VRMC_springBone` with `physics`, never placed, scaled, decimated or
    checked for flatness. Parameters `part`, `subject_box` (shares of the upright image), `physics`, `texture`, `seed`,
    `quality`. Gates `supports.parts` (required), `subject_box` (`required` or `optional`), `physics`, `textures`,
    `background_removal`. `texture` gains `none` for the whole profile.
  - **Refusals:** a malformed box is 400, ahead of the descriptor's schema; a box to an offer that takes none, no box
    where one is required, an unlisted part or texture, and `physics: true` without the key are 422; an opaque picture
    to an offer that can't cut it out, and a body that isn't a GLB or has no head bone, are refused at submission or
    as the job's error.
  - **Base §6.1:** the `box` widget.
  - **MESKit:** `SubjectBox`; `GLB.bodyBone(for:)`, `humanoidBone(_:)` and `worldMatrix(node:)`;
    `MeshProfileRules`' gates, `partDefaults` and `subjectBoxSupport`; `ProfileRules.validateStructure`; the flat check
    by the table's `places` flag; the mock's `mock-hairdeck` and `mock-part-finder`, and `MockMeshEngine.bodyGLB()`, a
    small VRM 1.0 figure; MESFormsUI's `ImageBoxPicker`, the box row, a form that follows the offers, and `.vrm` in
    `MeshInputWell`; `MediaType.infer` sends a `.vrm` as `model/gltf-binary`.
  - **Source changes for consumers:** `FieldWidget` gains `.box` (an exhaustive `switch` over it needs the case);
    `MeshProfile.textures` has a third value; `MeshProfile.operations` has a third operation, so an engine that
    builds a descriptor per table entry serves it as soon as a model offers it.
  - MESH-013 to MESH-018; MESH-001 to 003, 005, 009 and 010 run on the new operation; Base's upload, grant and asset
    tests send a part the cut-out ball when nothing else takes a picture.
  - 193 tests pass (172 before); `tools/validate.py` OK with 58 examples; `tools/test_validator.py` 122/122; the mock
    conforms with 110 passed, 6 skipped; `tools/smoke-cli.sh` makes hair for a rigged mesh sent as a `.vrm`. A test
    engine that centres and scales a part fails MESH-013 and MESH-014 alone. Not run here: Gaea's host and
    HairDeck against the suite (Gaea 1.7.0 adopts this release; it needs `effective.background` for MESH-016).

- **`v0.15.0`** (2026-11-15; Gaea's AB-A-0291 and AB-A-0292, the operator's decisions of that day, asked by mlx-3d in
  AB-A-0279): **where something is in a picture, and one subject cut out.**
  - **`image.locate`** ([RFC 0010](../rfcs/0010-image-locate.md), Image §3.4): `image` and a required `prompt` give
    `boxes`, a `data` output whose value is a list of `{x, y, width, height, label?, score?}`, best first, at most
    `count` (1 to 64, default 1). An empty list is a success with the warning `nothing_found`. `supports.scores: false`
    says an offer gives no scores; `limits.max_count` says how many boxes it returns. Image §1.11 states boxes and
    points once: shares of the upright image from its top-left corner, as `image.segment`'s points and Mesh's
    `subject_box` already were.
  - **`subject` on `image.matte`** ([RFC 0011](../rfcs/0011-matte-subject.md), Image §3.3): `{box}` or `{points}`, one
    form. The mask and the extract cover that subject alone; without it nothing changes. Gate `supports.subject`
    (`box`, `points`); a malformed subject is 400 ahead of the schema; a segmenter beside the matting model is a
    helper with the role `subject`; a subject that selects nothing succeeds with `nothing_found`.
  - **MESKit:** `LocatedBox`, `JobResult.boxes`, `ImageSubject`, `ImagePoint`, `SubjectBox.overlap` / `.clipped`
    (MESCore); `ImageProfileRules.finish`, which keeps every engine's boxes inside the image, best first and at most
    `count`, and warns `nothing_found`; the subject's gate and `RunContext.subject` (MESEngineCore); the mock's
    `mock-pointer` and `mock-matte-plain`; MESFormsUI's `points` widget and a matte form that follows the offers. Image
    has a `supports.schema.json` now.
  - **Conformance:** IMAGE-017 to IMAGE-021. The suite makes two more pictures: two balls on white, and a plain white
    one.
  - **Suite fixes.** IMAGE-007 runs on an Image operation and keeps the request's own parameters (AB-A-0280: on a
    server whose only seeded operation was `mesh.generate_part` it sent no `subject_box`, and failed Image for an
    engine with no Image offers). A minimal request gives `audio.separate` a description where its offers separate
    only by one, and names the model where an operation's every offer is `named_only`; BASE-019 builds an Audio
    request from the named offer (AB-A-0273). IMAGE-006 reads the colour profile from a colour output, not a mask.
  - **Base §7.1:** a job request with a member Base doesn't define is 400 `invalid_request` naming it, never accepted
    and dropped (AB-A-0245: `model_params` beside `params` ran with defaults). `JobRequest.unknownField(in:)`;
    BASE-021 sends one.
  - **Base §15:** an MCP tool takes `extensions` when its descriptor declares any, a property per extension with its
    schema, so an agent can send an engine's own values (AB-A-0196, item 1: `x-pixelagency.creative`).
  - **Mesh §1.3** says the object's front faces +Z, its own front, and no longer that the picture's view is what a
    camera on +Z sees (AB-A-0264; RFC 0007's history has the measurement).
  - **Source changes for consumers:** `FieldWidget` gains `.points` (an exhaustive `switch` over it needs the case);
    `ImageProfile.operations` has a sixteenth operation, and `image.matte`'s vocabulary has `subject`, so an engine
    that builds a descriptor per table entry and offers every vocabulary parameter must offer `subject` only where an
    offer has `supports.subject`. Gaea's example plugin URLs in the mocks name `xocialize-code` (AB-A-0221).
  - 209 tests pass (193 before); `tools/validate.py` OK with 65 examples; `tools/test_validator.py` 142/142; the mock
    conforms with 115 passed, 6 skipped; `tools/smoke-cli.sh` locates and cuts out a subject end to end; release build
    green. An engine that boxes the whole picture fails IMAGE-018 alone, and one that ignores a subject fails IMAGE-020
    alone. Not run here: a real locating model (none is ported), Gaea's host, and the Forge pack's BiRefNet and SAM 2.1
    through pixel-agency-normalizer v0.4.0.

- **`v0.15.1`** (2026-11-29; mlx-image's AB-A-0348, answered by Gaea and approved by the operator that day): **what an
  unset parameter and an empty seed field mean.**
  - **Base §6.1** gains three rules. A hint never changes a parameter: its name, type, range, `default` and meaning
    are the schema's and its definition's. A client MUST NOT send a value the user didn't set, except the schema's own
    `default`, and SHOULD leave the parameter out; absence means what the parameter's definition says. A `seed` widget
    sends a random value only when the user asks for one, and an empty seed field leaves the parameter out. No engine
    changes: this is what Gaea and MESFormsUI already did. gaea-plugin-fibo2's `x-fibo2.seed` (default 0, the same
    matte every time) is the case that asked.
  - **MESFormsUI:** `SeedEditor`'s empty field shows the schema's `default` where there is one, and its clear button
    reads "Use the default (0)"; a seed without a default keeps "Random" and "Random each run". The dice picks within
    the schema's `minimum` and `maximum`.
  - 210 tests pass (209 before).

- **`v0.16.0`** (2026-11-29; Gaea's AB-A-0305, from the operator's ask of 2026-11-16 that an engine's own update be
  hard to miss): **a place for the engine's own update in MESEngineUI.**
  - **`EngineConsoleModel`:** `engineUpdate: EngineUpdate?` (the type the Plugins page uses), `engineUpdateStaged`
    (downloaded, installs once no job is running) and `onEngineUpdate`, the engine's own action, set in any order. Also
    `engineUpdateActionTitle` ("Update to Gaea 1.10.0…"), `engineUpdateHeadline`, `canUpdateEngine` and
    `updateEngine()`.
  - **`EngineConsoleView`:** a banner above every page (and above "The engine stopped"): the version, the notes or
    "It installs once no job is running.", a Release Notes link when the update has a `url`, and an "Update…" button
    ("Details…" once staged) when `onEngineUpdate` is set.
  - **`EngineStatusItemController`:** a dot on the engine's icon, cut out of the glyph so it shows in a template
    image; the icon is drawn whenever an update is known, also beside CPU, GPU and memory readings. The menu gains
    "Update to <name> <version>…" above "Open Queue". The item's tooltip and accessibility text name the update.
  - **Add a Plugin sheet:** a backend that throws `EngineUpdateRequired(neededVersion:message:)` gets an
    "Update <name>…" button beside Cancel, which closes the sheet and runs the engine's action.
  - **Additive:** no initializer or protocol requirement changed; with `engineUpdate` nil the console and the menu
    are as they were (the gallery's Plugins and Models snapshots match v0.15.1's but for the port; the live window
    with the update cleared shows no banner and the menu no item).
  - **Gallery:** `mes-console-gallery` shows an update; its button stages it; an Engine Update menu switches between
    none, available and staged; `example/needs-newer-engine` fails an add with the typed error; `--snapshot` adds
    `console-engine-update`, `-staged` and `-none`.
  - 215 tests pass (210 before). Seen running (AppProbe on the gallery): the banner, the menu item above "Open
    Queue", one click from the banner, the menu item and the sheet's button to the action, and nothing left with the
    update cleared. The dot on the real menu bar wasn't captured (the status item can't be screenshot); it was read
    from an 8× render of the icon and the item's accessibility text.

- **`v0.17.0`** (2026-11-29; Gaea's AB-A-0357, AB-A-0358 and AB-A-0359, for PixelAgencyEditor's provenance, AB-A-0352):
  **what ran, and whether an offer uses the prompt** ([RFC 0012](../rfcs/0012-what-ran.md)).
  - **Base §10.1, the quant and the port's licence:** `provenance.model` and each helper gain optional `quant` (the
    stored precision of the weights that ran: `bf16`, `int8`, …) and `port_license` (the SPDX id of the code that ran
    the model). `port_license` is outside the `license` object and takes no part in notices or policy. A model offer
    may state `port_license` too.
  - **Base §10.1, a fallback:** `provenance.model` names the model that produced the output. When that isn't the
    chosen model, `provenance.substituted_for {id, title?}` names the chosen one, with no licence, and the job warns
    `model_fallback` (now a Base code). The operator decided this shape on 2026-11-29: only the producing model's terms
    govern the result. The producing model is under the request's policy (§10.3).
  - **Image §4:** helper role `seam` (a model that repainted the band where `extend`'s new content meets the
    original); `prompt_ignored` registered.
  - **Image §2.1:** `supports.prompt` on `fill` and `extend` offers, a boolean Warn key. A descriptor with a `prompt`
    input states it on every offer; absent (an older engine) is "not stated".
  - **MESCore:** `ModelRef.quant` and `.portLicense`, the same on `HelperRef`, `ModelOffer.portLicense`,
    `SubstitutedModel`, `Provenance.substitutedFor`, `BaseWarningCode.modelFallback`,
    `ImageProfile.WarningCode.promptIgnored`, `SupportsKey.prompt`, `HelperRole.seam`.
  - **MESEngineCore:** `RunOutput.quants`, `.portLicenses` (by model id, as `revisions`) and `.producedBy`.
    `JobRegistry` fills a helper's `revision`, `quant` and `port_license` by id when it states none.
  - **MESEngineKit:** the MCP summary names the model from `provenance` once there is a result.
  - **Mock:** `fill` and `extend` offer `mock` and `mock-inpaint`; the prompt `unpaintable` falls back; a prompted
    `extend` names its seam helper.
  - **Conformance:** IMAGE-022; BASE-020 allows a plan and a provenance that name different models only with
    `substituted_for` and `model_fallback`.
  - **Compatibility:** additive for a client that decodes leniently. A client that validates against the 0.16 schemas
    rejects a result or descriptor carrying the new fields (`ModelRef`, `HelperRef`, `ModelOffer` and `Provenance` are
    closed objects). A fallback's result names another model in `provenance.model` than it did.
  - 223 tests pass (215 before); the example validator rejects 150 mutations (142 before). Not run: a real engine.
    Gaea fills the fields (AB-T-0729).

- **`v0.18.0`** (2026-12-05; Gaea's AB-A-0385, for vrmx-studio's web hair editor, AB-A-0384): **browsers from an
  allowlisted origin** ([RFC 0013](../rfcs/0013-browsers.md)).
  - **Base §3.2:** for an origin on the allowlist an engine answers the preflight (`OPTIONS` on any path under
    `{path}`: 204 with `Access-Control-Allow-Origin` set to that origin, `-Allow-Methods`, `-Allow-Headers`, `-Max-Age`,
    `Vary: Origin`, and `Access-Control-Allow-Private-Network: true` when asked). The preflight needs no token and no
    `MES-Version`. Every other reply to that origin, errors, SSE and downloads included, carries
    `Access-Control-Allow-Origin`, `Vary: Origin` and `Access-Control-Expose-Headers` (`MES-Request-Id`, `Location`, …).
    `Access-Control-Allow-Credentials` is never sent.
  - **Unchanged:** an origin off the list is refused with 403 `origin_not_allowed`, its preflight included; the list
    is empty by default; `null` and wildcards never match, even when listed (AB-L-0218). A request without `Origin`
    gets byte for byte what it got from v0.17.0. §3.3 lists the preflight with the endpoints that need no token; §17
    says to allowlist only origins the operator controls.
  - **MESEngineKit:** `CORSMiddleware`, outermost, adds the headers. `GuardMiddleware` answers the preflight after the
    origin and loopback checks, ahead of version negotiation and paired auth. `MESEngineServer.setAllowedOrigins(_:)`
    and `.allowedOrigins` hold the live list, so a host applies an operator's change without a restart.
    `EngineConfiguration.allowedOrigins` is the list's first value.
  - **Mock:** `mes-mock-engine --allow-origin <origin>` (repeatable).
  - **Conformance:** BASE-004 also refuses an outside origin's preflight, and `Origin: null` and `*`. BASE-007 is new:
    given an allowlisted origin (`mes-conformance engine … --origin <origin>`), it checks the preflight and that a GET
    and a 404 are readable by that origin. Without `--origin` it is skipped.
  - 231 tests pass (223 before); the release build is green; the example validator still rejects 150 of 150
    mutations; `mes-conformance` against the mock with `--origin`: 117 passed, 0 failed. Not run: a real engine or a
    real browser. Gaea adds the operator's setting (AB-A-0384).

- **`v0.19.0`** (2026-12-07; Gaea's AB-A-0391, for vrmx-studio's AB-A-0390: Mage-VL reads a dress picture into a
  sewing-pattern schema): **a question on `image.describe`, answered as text** ([RFC 0014](../rfcs/0014-describe-question.md)).
  - **Image §3.5:** `describe` takes an optional text input, `question`, sent to the model as typed (never rewritten;
    a `language` other than `en` may add one sentence asking for that language). With it, `description` is
    `{answer, json?, language}`: the reply as text, and `json` when the whole reply, one surrounding code fence
    stripped, is a JSON object or array. `caption`, `alt_text` and `tags` are then absent. An empty question is 400.
    Without a question nothing changes.
  - **Image §2.1:** `supports.question` on describe offers, boolean, absent `false`, a Gate: a question to an offer
    without it is 422 `unsupported_parameter` (`param: "question"`), and an unnamed one goes to an offer that has it.
    A descriptor lists `question` only when an offer takes it. No max-tokens parameter: a model's cap goes in its
    offer's `notes`, and a reply cut at the cap succeeds without `json`.
  - **Schemas:** `operations.json` (the input), `vocabulary.schema.json` (`description` is one of two closed shapes),
    `supports.schema.json` (`question`).
  - **MESCore:** `ImageProfile.Input.question`, `.Output.description`, `.SupportsKey.question`, `ImageProfile.describe`,
    and `describeAnswer(_:language:)` and `describeJSON(_:)`, the shape and the JSON rule for any engine.
    **MESEngineCore:** the gate and the empty-question refusal.
  - **Mock:** the default describe offer answers (a fenced JSON block when asked for JSON); `mock-captioner` takes no
    question. Examples: `job-request-describe-question.json`, `job-holding-describe-question.json`.
  - **Conformance:** IMAGE-023 (skipped when describe has no `question` input). The suite's minimal describe request
    leaves the question out, so other tests see the caption.
  - 238 tests pass (231 before); the release build is green; the example validator still rejects 150 of 150
    mutations, and validates 69 examples; `mes-conformance` against the mock with `--origin`: 118 passed, 0 failed.
    Not run: a real VLM. pixel-agency-normalizer 0.7.0 answers questions on its image-analysis models; Gaea moves to
    both (AB-A-0390).

- **`v0.20.0`** (2026-12-09; Gaea's AB-A-0396, for vrmx-studio's AB-A-0394: a garment drawn on a known-camera render
  of a reference body, made into a mesh by Pixal3D and put back on the body by the camera alone): **the camera through
  which `mesh.generate` read the picture** ([RFC 0015](../rfcs/0015-mesh-camera.md)).
  - **Mesh §3.1:** a result from an offer with `supports.camera: true` reports `effective.camera`:
    `{fov_x_deg, to_mesh, crop}`. `to_mesh` is the camera-to-world matrix, 16 numbers row-major (translation at 3, 7,
    11; last row `0 0 0 1`), in the returned file's scene frame after every node transform and the §1.4 placement,
    glTF's camera convention (looks down −Z, +Y up), rigid (placement moves the camera to `s·c + t` and keeps its
    rotation). `crop` is `[x, y, w, h]` in pixels of the upright input as sent, possibly past its edges;
    `fov_x_deg` spans its width. Square pixels, principal point at the crop's centre: `fx = fy = (w/2)/tan(fov/2)`.
  - **Mesh §4.1:** `supports.camera` on `generate` offers, boolean, absent `false`, a Fact (there is no request
    parameter). An offer without it reports no camera.
  - **Schemas:** `supports.schema.json` (`generate_supports.camera`), `vocabulary.schema.json` (`$defs/camera`, the
    shape of `effective.camera`, not a parameter). Both schema validators gain `exclusiveMaximum`.
  - **MESCore:** `MeshProfile.SupportsKey.camera`, `MeshProfile.Effective.camera`, and `MeshCamera` (JSON both ways,
    `problems`, `placed(scale:offset:)` for composing a model's camera with the placement, `intrinsics`,
    `cameraFrame(_:)`, `project(_:)`).
  - **Mock:** `mock-trellis` states `supports.camera` and reports a 40° camera in front of the object over a square
    crop 1.6 times the cut-out (past the suite's ball's edges), composed with its placement; `mock-mesh-open` reports
    none. Example: `job-holding-mesh-generate-camera.json` (Pixal3D-shaped). The example validator checks a camera's
    shape, rigidity and that the mesh is in front of it.
  - **Conformance:** MESH-019 (skipped when no generate offer states the key). Every offer with the key runs, named,
    named-only offers included: the camera valid and rigid, the mesh's centre in front of it, and, where the offer is
    deterministic and takes `placement` and `size_m`, the same rotation and relative place when grounded at 2 m.
  - 245 tests pass (238 before); the example validator rejects 157 of 157 mutations and validates 70 examples.
    Not run: a real camera model. Gaea composes its placement into `to_mesh` and gaea-plugin-trellis2 passes Pixal3D's
    camera through; the crop comes from mlx-3d (AB-A-0395). §7's several views stay later.

- **`v0.20.1`** (2026-12-09; Gaea's question on AB-A-0396): **a run with no camera to report**
  ([RFC 0015](../rfcs/0015-mesh-camera.md), amended).
  - **Mesh §3.1, §5:** when an offer with `supports.camera` has no camera that maps the picture on a run (Pixal3D
    stretches an opaque picture whose matte found nothing to a square), the job succeeds without `effective.camera`
    and warns `camera_unavailable`. A camera that doesn't map the picture is never reported, and the warning never
    comes beside a camera. Option (a) of Gaea's question: the mesh is still useful, and failing the job would take it
    from clients that don't need the camera.
  - **MESCore:** `MeshProfile.WarningCode.cameraUnavailable`.
  - **Conformance:** MESH-019 accepts no camera with `camera_unavailable` (and skips the placement step for that
    offer); a camera beside the warning, or neither, fails. The example validator rejects the warning beside a camera.
  - 246 tests pass (245 before); the example validator rejects 158 of 158 mutations. gaea-plugin-trellis2 0.4.0
    already does this.

- **`v0.21.0`** (2026-12-25; AB-A-0438, for the GEM-X port): **Motion 0.1**, a sixth profile, with one operation,
  `motion.capture` ([RFC 0016](../rfcs/0016-motion.md)): a video of one person to how they move.
  - **Base:** the kind `motion`, reporting `duration_s`, `fps`, `frames` and `bones` (new). A profile's operations table
    may say an output is not required (`contacts`), and a descriptor lists it when an offer makes it.
  - **Motion §1:** the output is a VRM Animation 1.0 (`model/gltf-binary`, saved as `.vrma`): +Y up, metres, facing +Z
    towards the camera, the floor at 0, a T-pose at rest, evenly spaced keys; a bone the model doesn't read is left out;
    the AI-content mark and the licence's attribution in the file.
  - **Motion §3:** `start_s`, `end_s` (never shortened to fit), `subject` (a point on the person at a moment), `camera`
    (`still`, `free`), `fov_x_deg`; nobody there is `input_invalid` with reason `person_not_found`; a gap is reported in
    `effective.lost` with the warning `person_lost`.
  - **MESCore:** `MotionProfile`, `MotionFile` (reads, writes and checks a clip), `MotionSubject`, `MotionSpan`,
    `MotionContacts`, `JobResult.motions`, `.contacts`, `.personLost`. **MESEngineCore:** `ProducedOutput.motion`,
    `MotionProfileRules` (`span(…)` and `personNotFound(…)` are for engines to call), the facts filled from the file.
    **MESClientKit:** `downloadMotion`, `MediaType.fileExtension(of:)`. **MESFormsUI:** the form follows the offers and
    says before sending what a model won't take.
  - **Source changes:** `Kind` gains `.motion`, so a client that switches over every kind needs a new case.
  - **Mock:** `mock-gem` and `mock-mocap-open`, which read the blue shirt of a person the kit draws (`DrawnPeople`).
  - **Conformance:** MOTION-001 to MOTION-012, `Report.conformsToMotion`, and `mes-conformance person <file>`, which writes
    the suite's video. Twelve engines with one thing wrong each fail the tests that name it, and no other Motion test.
  - 260 tests pass (246 before); the example validator rejects 186 of 186 mutations and validates 76 examples;
    `tools/smoke-cli.sh` passes. Thirteen clips written by the GEM-X port follow Motion §1 as they are, and Apple's Vision
    and GEM-X both find the drawn person. The suite against a local Gaea 1.18.0: 71 passed, 0 failed with the demo
    plugin's stand-in, and 40 passed, 0 failed with GEM-X itself (not published), MOTION-001 to 012 in both.

## Next: Image after 0.1

- **A model for `image.locate`:** Open Vision Banana 4B needs an MLX port (mlx-image); mlx-3d's twelve pictures with
  reference boxes are the yardstick (RFC 0010). Gaea's demo plugin carries a stand-in meanwhile.
- **A subject in words** on `image.matte` waits for that model: a client asks `image.locate` and sends the box.
- **A box refined by exclude points** (both forms of `subject` at once) is additive when a client needs it.

## Next: Mesh after 0.1

- **Gaea's plugins** (AB-T-0467): TRELLIS.2 as a `mesh.generate` offer (Y-up export, placement, the attribution, the
  preview render), SkinTokens as `mesh.rig` when its port lands (its `vroid` class as `vrm_humanoid`; check the joint
  list against `configs/skeleton/vroid.yaml`). HairDeck as the first `mesh.generate_part` offer (AB-T-0482, mlx-3d's
  `gaea-plugin-hairdeck`), on Gaea 1.7.0.
- **Parts after hair** (Mesh §3.3): `garment` and `accessory` are reserved; each is registered with its first model
  and the bones it hangs from. A part from a point cloud (the engine contract's second source) needs its own RFC.
- **Later** (Mesh §7): several views, a turntable video, Draco and meshopt or USDZ as `output` options, text → 3D,
  `mesh.edit` when TRELLIS.2's mesh encoder runs off CUDA (AB-B-0027), animation.

## Next: Video after 0.1

- **The packages** (evaluation §8): typed time spans, keyframes and `content` in MLXToolKit; audio passthrough in
  `frame-stream-native` and an audio switch in LTX; a frame hook for previews; run progress in SeedVR2 and RIFE;
  RIFE's weights through the engine; typed LTX adapters (AB-A-0197).
- **Later operations** (Video §7): `video.edit`, slow motion, talking heads and character animation, speech with a
  chosen voice inside a video, streamed segments, HDR.
- **A-6** (`commercial_use: conditional`) is still open; LTX follows MiniMax's accepted-terms precedent.

## Next: Audio after 0.1

- **MESFormsUI:** record an audio input in place (the well picks, drops and plays files today).
- **Base §10.2** takes A-8 and A-9 for every profile (Audio already applies them, Audio §1.12); A-6
  (`commercial_use: conditional`) is still open.
- **The MLXEngine adapter** needs the engine-side work of the evaluation's §6: voice lists, declared cues, languages
  and sample rates per surface, a canonical seed, streaming in the best-tier packages, and a per-asset voice handle.
- **Later operations:** `audio.speak_dialog`, `audio.enhance` (Audio §7). Separation shipped in `v0.10.0`; the
  fleet's HTDemucs and Mel-Band-RoFormer ports can follow AuK as `separate` offers (`masked`, `vocals` and
  `instrumental`). Separation by description shipped in `v0.13.0`; SAM-Audio's Gaea plugin follows (AB-T-0470). The Video profile shares
  time with Audio (evaluation §7): `duration_s`, `sample_rate`, `media_s` and streamed chunks are in Base now.
