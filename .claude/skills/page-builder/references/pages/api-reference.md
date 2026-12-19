# API Reference Page

## Responsibility

An API Reference page (`api-reference`) documents callable endpoints, RPC methods, SDK operations, or webhooks from an authoritative machine-readable schema so developers can construct valid requests, authenticate safely, handle errors, and verify responses accurately.

## Boundaries

- **API Product Overview (`product-interface.md`):** owns the human-facing `api` introduction, capabilities, authentication overview, and first-success onboarding.
- **Documentation (`documentation.md`):** owns Diataxis tutorials, how-to workflows, and conceptual architecture guides (`docs-home`, `docs-article`).
- **Changelog (`changelog.md`):** owns versioned release notes, deprecations, and breaking-change timelines.
- **Schema SSOT:** parameter names, types, defaults, enum values, scopes, and response shapes must derive from the canonical OpenAPI, JSON Schema, GraphQL, or Protobuf spec rather than drifting hand-typed prose.

## Sections

- **Core:** operation identity (method, path/operation ID, stability/version badge, `Sunset` deprecation date when applicable), summary, authentication/scope requirements, request schema (path, query, headers, body), response schemas and status codes.
- **Common:** synchronized multi-language `curl` and official SDK code snippets, copy actions, error-code matrix, rate-limit/idempotency notes, sidebar/breadcrumb navigation.
- **Conditional:** webhook payload and cryptographic signature verification guide, interactive try-it sandbox, pagination/cursor rules, deprecation/migration callout (`Deprecation` and `Sunset` HTTP headers), raw OpenAPI/Markdown download link.

## Product Adaptation

- **REST & GraphQL APIs:** synchronize path/query/body parameter editors with live multi-language `curl` and SDK snippets; display pagination, filtering, and idempotency-key contracts explicitly.
- **Webhook & Event Surfaces:** document event types, retry/backoff schedules, replay protection, and constant-time HMAC/signature verification steps with raw-body caveats.
- **SDK-First Platforms:** pair typed SDK method signatures alongside wire HTTP/gRPC payloads without inventing unshipped SDK helpers.

## States, Accessibility & Compliance

- **Live vs. mock sandbox & CORS/proxy redaction boundary:** any interactive "Try It" runner must clearly separate mock/sandbox environments from live production endpoints, guard destructive methods (`POST`/`PUT`/`PATCH`/`DELETE`) with explicit confirmation or sandbox keys, enforce explicit browser CORS boundaries or use a stateless docs proxy that strips/redacts `Authorization` bearer tokens and API keys from server logs and error telemetry, mask secrets in copyable snippets, and never persist user credentials in URL params or public storage.
- **Versioning & deprecation mechanics:** surface API version selectors alongside `Deprecation` and RFC 8594 `Sunset` response header behavior, migration timelines, and breaking-change notices without hiding discontinued parameters prematurely.
- Handle schema validation errors, 401/403 scope mismatches, 429 rate-limit headers, network timeouts, and long JSON payload expansion gracefully.
- Enforce clean code copy hygiene, keyboard-accessible parameter accordions/tabs, `aria-live="polite"` status announcements on request execution, and WCAG 2.2 focus visibility under sticky endpoint headers.

## Structured Data & Indexing

- Emit `APIReference` or `TechArticle` JSON-LD with `BreadcrumbList` aligned to the canonical API version and operation name.
- Keep latest stable reference operations indexable (`index, follow`) with initial-HTML parameter/response definitions so crawlers and LLM tools can parse them; mark deprecated/EOL version subtrees `noindex, follow` or canonicalize per host versioning policy, and expose OpenAPI / `llms.txt` links where supported.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `howto-section`, `sidebar`, `table-of-contents`, `tabs`, `task-input`
- **Avoid:** `hero`
- **Verify:** OpenAPI/schema parity, multi-language snippet synchronization, auth/scope/error-code accuracy, webhook signature verification accuracy, try-it live-vs-mock and CORS/proxy bearer-token redaction safeguards, `Sunset`/version header mechanics, clean copy actions, keyboard navigation, and `APIReference`/`TechArticle` structured data.
