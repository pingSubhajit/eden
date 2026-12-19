# Status Page

## Responsibility

A Status page (`status`) communicates live service health, affected components, active incidents, scheduled maintenance, and incident history from a real operational source. It must never display static green indicators to imply live uptime when telemetry is missing or stale.

## Boundaries

- **System Error (`system-error`):** owns inline `403`/`500`/`503` failure shells inside the product; Status serves as the decoupled destination linked from `503` maintenance and outage notices.
- **Contact (`contact`) / Changelog (`changelog-index`):** own customer support tickets and shipped product changes; Status owns availability and incidents only.

## Sections

- **Core:** overall system state banner, component health list, active incidents with updates, last-verified timestamp and time zone.
- **Common:** historical incident log, scheduled maintenance windows, RSS/Atom/webhook or email subscription controls, support escalation link.
- **Conditional:** regional/cloud-zone breakdown, third-party dependency states, uptime metrics, postmortem links, authenticated tenant-specific notices.

## Product Adaptation

- **SaaS & APIs:** break down core surfaces (web app, API, auth, webhooks, billing, regions) using an existing monitoring feed or lightweight page-local adapter; never silently build a full observability platform.
- **Ecommerce & Media:** highlight checkout, search, CDN, and customer-portal availability during peak events.

## States, Accessibility & Compliance

- Support all real operational states—operational, degraded performance, partial outage, major outage, maintenance, and **telemetry-source unavailable** (fail honestly with an unknown/stale warning rather than green fallback).
- Use `aria-live="polite"` for live status updates without stealing focus, pair status colors with explicit text/icons, and format timestamps with explicit UTC/local time zones.
- Only offer RSS, webhook, or email subscriptions when backed by real delivery pipelines.

## Structured Data & Indexing

- Keep the primary `/status` hub cleanly decoupled from the main app runtime (or hosted independently) with a self-referencing canonical URL; apply `index, follow` for durable public trust hubs or `noindex, follow` if ephemeral/internal, and never mirror `system-error` `503` headers on `/status` itself.
- Keep incident feeds/permalinks stable without duplicate query-string canonicals; avoid forced `Product` or `Service` review schema.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `footer`, `list`, `navigation-menu`, `tabs`.
- **Verify:** telemetry-source failure fallback, partial outage vs. maintenance states, `aria-live` updates, non-color status clarity, time-zone accuracy, real subscription endpoints, decoupled availability during main-app `503`, and mobile readability.
