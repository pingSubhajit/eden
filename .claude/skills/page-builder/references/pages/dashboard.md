# Dashboard

## Responsibility

A Dashboard summarizes current operational state, exposes priorities and exceptions, and routes signed-in users into detailed work. It is not a decorative wall of vanity metrics or a substitute for a dedicated analytics, operations, or authoring workspace.

## Boundaries

- Own the `web-app` overview surface (`dashboard`) that orients users to fresh status, alerts, and next actions.
- Route multi-item filtering and bulk management to `collection.md`, single-record inspection to `detail.md`, first-run setup to `onboarding.md`, and plan/usage/invoice controls to `billing.md`.

## Sections

- **Core:** Current operational state summary, prioritized exceptions or pending tasks, and direct next-action routes.
- **Common:** Recent activity feed, goal or activation progress, saved view switchers, and contextual guidance.
- **Conditional:** Embedded onboarding checklist banner, system/threshold alerts, usage and credit meters, plan/trial status notices, and team activity.

## Product Adaptation

- **SaaS:** Emphasize activation progress, account health, recent workspace objects, and role-relevant shortcuts.
- **Analytics Platforms:** Surface selected KPI snapshots with explicit metric definitions and time windows, while routing deep slicing to dedicated analytics views.
- **Ecommerce Admin:** Emphasize pending orders, low-inventory exceptions, fulfillment delays, and net revenue signals.
- **AI Tools:** Emphasize prompt/task entry, active background jobs, recent outputs, and remaining credit/token balance (linking overage details to `billing.md`).

## States, Accessibility & Compliance

- Define freshness timestamps, signal ownership, time zones, and permissions for every card; handle loading, empty, stale-cache, partial-widget failure, and permission-restricted states independently so one failing widget never blocks the entire dashboard.
- Meet WCAG 2.2 AA: logical landmark and heading order, keyboard-navigable cards and action links, non-obscured focus (`2.4.11`), `>=24x24px` interactive targets (`2.5.8`), and `aria-live` updates for live job/alert changes.
- Avoid fabricated status numbers or misleading uncalibrated sparklines; label simulated or sample workspace data clearly.

## Structured Data & Indexing

- Scope strictly to authenticated `web-app` routes with `noindex, nofollow` (and `X-Robots-Tag: noindex`) and `Cache-Control: private`.
- Do not emit public search Schema.org markup on private workspace dashboards.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `chat-panel`, `comparison-table`, `grid`, `list`, `navigation-menu`, `sidebar`
- **Avoid:** `carousel`, `hero`
- **Verify:** Fresh, stale, loading, empty, partial-error, and permission-restricted states; metric time-zone and definition consistency; alert dismissal persistence; keyboard navigation; and whether users can spot the next action without scanning every panel.
