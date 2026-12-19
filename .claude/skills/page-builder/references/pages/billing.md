# Billing And Usage Page

## Responsibility

A Billing And Usage page gives signed-in `web-app` account owners and finance admins complete visibility and self-service control over subscriptions, metered consumption, invoices, tax identity, and payment methods. Every number, limit, renewal date, and cancellation effect must reflect the authoritative billing provider.

## Boundaries

- Own `billing` inside `web-app`, covering subscription plans, seat/usage/AI-credit/token metering, overage alerts and spend caps, payment methods, tax IDs/billing contacts, and invoice history.
- Route non-financial workspace configuration (roles, SSO, API keys, notifications) to `settings.md`, public marketing plan evaluation to `pricing.md`, and physical/cart transactions to `commerce-checkout.md`.

## Sections

- **Core:** Billing navigation / section nav, active plan summary (tier, cycle, next renewal, exact recurring total, end-of-period vs. immediate revocation behavior), and comparison table or plan-change controls for upgrades, downgrades, and cancellation.
- **Common:** Usage and seat/AI-credit/token metering cards or lists with cycle reset dates, spend-cap/overage alert controls, payment-method summary, billing/tax ID details, downloadable invoice list, and clear CTA actions.
- **Conditional:** Announcement banner for failed payment / grace-period / webhook-sync-lag / near-cap warnings, credit top-up or spend-cap modal, EU CRD 2023/2673 two-step electronic withdrawal control for eligible consumer subscriptions, proration preview accordion, and billing FAQ.

## Product Adaptation

- **SaaS / Collaboration:** Emphasize active vs billable seat counts, proration previews when adding/removing seats, and annual-vs-monthly cycle clarity.
- **AI Tools / Developer Platforms:** Emphasize token, compute, or AI-credit burn rates, included quota vs pay-as-you-go overage rates, hard/soft spend caps, and threshold alerts.
- **Operations / Analytics:** Emphasize ingestion/event volume meters, retention add-ons, and finance-ready PDF invoices with VAT/GST/EIN tax IDs.

## States, Accessibility & Compliance

- Enforce **transparent total costs** (display base plan, per-seat/unit rates, taxes, and proration before confirming any upgrade or add-on), **click-to-cancel / downgrade parity** (canceling or downgrading must be at least as direct, online, and friction-free as subscribing, clearly stating end-of-period access vs. immediate entitlement revocation), and an **EU CRD (Directive (EU) 2023/2673) two-step electronic withdrawal button** where EU consumer distance-contract subscriptions are offered.
- Enforce **step-up re-authentication and CSRF protection** for high-risk mutations (subscription cancellation, payment-method replacement, billing-owner transfer), isolate card entry inside PCI-compliant tokenized provider elements, handle **async webhook / billing-portal sync-lag** states with clear pending indicators instead of stale active/canceled labels, and handle past-due/dunning states, 3DS failures, quota-exhausted blocks, and non-billing-admin read-only views clearly.
- Meet WCAG 2.2 AA: accessible metering progress semantics, keyboard-operable plan comparison tables, non-obscured focus (`2.4.11`), `>=24x24px` targets (`2.5.8`), and `aria-live` updates on proration or spend-cap saves.

## Structured Data & Indexing

- Enforce strict `noindex, nofollow` and `Cache-Control: private, no-store` on all `billing` routes, invoice download endpoints, and customer-portal return URLs.
- Do not emit public `Offer` or `Product` Schema.org markup on private tenant billing surfaces.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `comparison-table`, `cta-section`, `faq-section`, `list`, `modal`, `navigation-menu`, `sidebar`
- **Avoid:** `carousel`, `hero`
- **Verify:** Seat/credit/token meter accuracy, overage alert & spend-cap enforcement, proration math before confirmation, PCI payment-method update & dunning recovery, async webhook/portal sync-lag state, step-up re-auth & CSRF guards, EU CRD 2023/2673 withdrawal & end-of-period vs. immediate revocation clarity, non-admin permission locks, and direct online cancel/downgrade parity.
