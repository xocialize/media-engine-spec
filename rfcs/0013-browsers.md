# RFC 0013: Browsers from an allowlisted origin (CORS preflight, headers, Private Network Access)

| | |
|---|---|
| **Status** | Accepted (2026-12-05) |
| **Affects** | Base 0.1 (§3.2, §3.3, §17); MESEngineKit; the conformance suite (BASE-004, BASE-007) |
| **Author** | xocialize |
| **Context** | Gaea AB-A-0385, for vrmx-studio's AB-A-0384: the web hair editor, served at `http://127.0.0.1:5185` and later `https://vrmxstudio.com`, calls Gaea's `image.edit` from the page |

## Problem

Base §3.2 told an engine to refuse an `Origin` outside its allowlist, and said nothing about an origin inside it.
A browser needs more than not being refused:

- **A preflight.** Every `fetch` that sends `MES-Version`, `Authorization` or a JSON body is preflighted with
  `OPTIONS`. MESEngineKit v0.17.0 had no `OPTIONS` route, so Gaea 1.14.0 answered the preflight 404 and the browser
  never sent the request.
- **The CORS headers on the reply.** Without `Access-Control-Allow-Origin` the page can't read even a request that
  needs no preflight. Without `Access-Control-Expose-Headers` it can't read `MES-Request-Id` or a new job's
  `Location`.
- **Private Network Access.** A public `https` page calling `127.0.0.1` makes Chrome add
  `Access-Control-Request-Private-Network: true` to the preflight, and it refuses the call unless the reply allows
  it. `https://vrmxstudio.com` calling Gaea on the user's Mac is that case.
- **The list could only be set at launch.** `EngineConfiguration.allowedOrigins` was read once, so an operator's
  change needed a restart.

## Proposal

### Base §3.2

For an origin on the allowlist, an engine MUST answer as the CORS protocol expects:

1. **Preflight.** `OPTIONS` on any path under `{path}` is 204 with `Access-Control-Allow-Origin` (that origin, never
   `*`), `Access-Control-Allow-Methods` (at least `GET, POST, DELETE`), `Access-Control-Allow-Headers` (every request
   header the engine reads beyond the safelisted ones: at least `Authorization`, `Content-Type`, `MES-Version`,
   `Idempotency-Key`), `Access-Control-Max-Age` and `Vary: Origin`. It also sends
   `Access-Control-Allow-Private-Network: true` when asked. A preflight needs no token and no `MES-Version`, because
   a browser sends neither. The open-mode loopback rule still applies.
2. **Every other reply** to that origin, including errors, event streams and output downloads, carries
   `Access-Control-Allow-Origin`, `Vary: Origin` and `Access-Control-Expose-Headers`, which names at least
   `MES-Request-Id`, `MES-Version`, `Location`, `ETag`, `Retry-After`, `Content-Range` and `Accept-Ranges`.
3. **No credentials.** `Access-Control-Allow-Credentials` is never sent. A page sets `Authorization` itself; cookies
   play no part.

The rules that were already there stay: an origin off the list is refused with 403 `origin_not_allowed`, its
preflight included; the default list is empty; `null` and wildcards never match, even when listed (AB-L-0218). A
request without `Origin` gets none of these headers, so a native client sees exactly what it saw before. An engine
MAY let its operator change the list while it runs.

§3.3 lists the preflight with the endpoints that need no token. §17 notes that an allowlisted origin can do whatever
a local client can in `open` mode, so an operator should list only origins they control.

### MESEngineKit

- `CORSMiddleware`, outermost, adds `Access-Control-Allow-Origin`, `Vary: Origin` and `Access-Control-Expose-Headers`
  to every response for an allowlisted `Origin`. That covers responses built from thrown errors, a paired-mode 401,
  304s, SSE, file downloads and interceptor-injected replies. With no `Origin`, or an origin off the list, it changes
  nothing.
- `GuardMiddleware` answers the preflight. It runs after the origin check and the open-mode loopback check, and
  before the version check and paired auth.
- The header lists are fixed and taken from what the routes read and write. They are not an echo of
  `Access-Control-Request-Headers`.
- `MESEngineServer.setAllowedOrigins(_:)` and `MESEngineServer.allowedOrigins` give the live list. Both middlewares
  read it on every request. `EngineConfiguration.allowedOrigins` becomes the list's first value.
- `mes-mock-engine --allow-origin <origin>`, which can be repeated.

## Compatibility

This is additive for clients. A native client sends no `Origin`, and its replies are byte for byte what v0.17.0 sent:
the same headers and the same 404 for an `OPTIONS`.

An engine with an empty list (the default) behaves exactly as before: an `OPTIONS` carrying an `Origin` was already
refused with 403 by the origin check. An engine that lists origins now answers their pages.

Engines on other stacks have a new MUST, which BASE-007 checks when given an allowlisted origin. The minor version is
bumped: v0.18.0.

## Conformance

- **BASE-004** also sends a preflight from an origin outside the list and expects 403 `origin_not_allowed` with no
  `Access-Control-Allow-Origin`. It checks that `Origin: null` and `Origin: *` are refused.
- **BASE-007** is new. It runs when the suite is given an allowlisted origin (`mes-conformance engine … --origin
  <origin>`). It checks the preflight (204, origin, methods, headers, Private Network, no token) and that a GET and a
  404 are readable by that origin. The suite can't know an engine's list, so without `--origin` the test is skipped.

## Alternatives considered

- **Echo `Access-Control-Request-Headers`.** That would allow any header a page asks for, including ones the engine
  never reads. A fixed list says what the engine actually uses, and a test can check it.
- **Answer preflights for any origin and refuse only the real request.** That gains nothing, because the real
  request is refused anyway. It would also make a preflight the one request §3.2's refusal doesn't cover. The
  preflight is refused with 403, as it already was and as AB-A-0385 asked.
- **`Access-Control-Allow-Origin: *` on an open-mode engine.** AB-L-0218 forbids wildcards. Any website could then
  drive a local engine.
- **A route per path for `OPTIONS`.** The guard already sees every request, including unrouted ones, so one check
  covers every path.

## Decision

Accepted on 2026-12-05, for Gaea's AB-A-0385. It landed in MESKit v0.18.0. Gaea adds the operator's setting
(`gaea origins …`, `--allow-origin`, a Settings field) and applies changes with `setAllowedOrigins(_:)` in the first
Gaea release on this tag (AB-A-0384).
