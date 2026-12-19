# System Error Page

## Responsibility

A System Error page (`system-error`) handles non-404 operational, rate-limit, and access failures—specifically `403` access denied, `429` too many requests, `500` recoverable server/runtime errors, and `503` planned maintenance—by preserving user orientation, protecting state, and offering safe recovery or escalation.

## Boundaries

- **404 (`404`):** owns unknown or removed URLs (`404` / `410`).
- **Status (`status`):** owns live multi-component telemetry, incident timelines, and subscriber updates hosted independently from failing app surfaces.
- **Auth (`auth`):** owns standard sign-in, SSO, and MFA flows when a session expires cleanly (`401`).

## Sections

- **Core:** state-specific status code/explanation (`403`, `429`, `500`, or `503`), safe recovery action, support/escalation path.
- **Common:** request/correlation ID (for `500`), workspace switch or permission-request action (for `403`), rate-limit cooldown/quota guidance (for `429`), `/status` link and maintenance window (for `503`).
- **Conditional:** local draft preservation notice, retry-with-backoff cue, minimal brand header without failing API dependencies.

## Product Adaptation

- **SaaS & Web Apps:** for `403`, guide users to switch accounts/workspaces or request access without confirming whether restricted tenant data exists; for `429`, explain rate/quota limits and retry timing cleanly; for `500`, surface a copyable correlation/request ID and allow retry without wiping unsaved form inputs; for `503`, state maintenance window and link to `/status`.
- **Ecommerce & Public Portals:** protect checkout/cart state during transient `429`/`500`/`503` failures and provide verified support contact so users do not double-submit payments.

## States, Accessibility & Compliance

- Return true HTTP status codes (`403`, `429`, `500`, `503`) and include an HTTP `Retry-After` header (seconds or HTTP-date) on `503` maintenance and `429 Too Many Requests` responses.
- Keep error shells static or dependency-isolated so a database or API outage does not crash the error page itself; never leak stack traces, internal hostnames, or SQL/auth secrets.
- Announce urgent runtime error replacements cleanly (`role="alert"` or deterministic focus on `<h1>`), keep retry/escape controls keyboard-operable (`>=24x24px`), and never rely on color alone.

## Structured Data & Indexing

- **Live canonical URLs returning HTTP `503` or `500` MUST emit `Retry-After` (on `503` and `429`) and `Cache-Control: no-store, max-age=0` with NO `noindex` tag or header** (emitting `noindex` on a temporarily failing canonical route risks search deindexing); `/robots.txt` must continue returning `200 OK` throughout outages or maintenance.
- Apply `X-Robots-Tag: noindex, nofollow` (and `<meta name="robots" content="noindex, nofollow">`) **ONLY** on standalone error-template routes directly reachable at HTTP `200` (e.g., `/500`, `/maintenance`) and private `403` shells.
- Omit `canonical` tags and Schema.org structured data on error responses.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `cta-section`, `faq-section`, `footer`, `list`, `navigation-menu` (render zero-dependency fallback nav if live menus fail).
- **Avoid:** `carousel`, `hero`.
- **Verify:** real `403`/`429`/`500`/`503` HTTP codes, `Retry-After` header on `503` and `429`, correlation ID rendering, preserved input on retry, `no-store` caching without `noindex` on live `500`/`503` URLs, `200 OK` `/robots.txt`, `noindex` only on HTTP-`200` error templates and `403` shells, zero secret/stack-trace leakage, `/status` reachability, and keyboard recovery.
