# Pricing Page

## Responsibility

A pricing page (`pricing`) helps a qualified visitor understand how the product is charged, compare meaningful plan options, estimate total commitment, and choose a clear next step. It does not invent pricing strategy or conceal material fees and limits behind decorative comparison UI.

## Boundaries

- **Enterprise (`enterprise.md`):** own standard self-serve tiers and the Enterprise entry link on Pricing, routing custom contracts, SSO/SCIM, SLA, and procurement review to `enterprise.md`.
- **Programs & Commerce (`program.md`, `commerce.md`, `commerce-checkout.md`):** delegate student/startup/nonprofit eligibility to `program.md` and physical/SKU catalog and checkout flows to `commerce.md` / `commerce-checkout.md`.
- **Capabilities & Comparisons (`product-capability.md`, `comparison.md`):** summarize plan entitlements here without turning Pricing into a full feature encyclopedia or competitor battlecard.

## Sections

- **Core:** pricing model explanation, transparent purchasable options with total fees, meaningful tier differences, primary conversion action.
- **Common:** billing-period toggle, usage caps and inclusions, overage rules, FAQ, enterprise path, trust signals.
- **Conditional:** interactive usage/credit estimator, regional currency selector, paid add-ons, startup/nonprofit qualifiers, migration/onboarding notes.

## Product Adaptation

- **SaaS:** compare seat or workspace subscriptions with explicit billing cycles, renewal terms, and feature gates.
- **AI tools:** clarify credit, token, or hybrid subscription-plus-usage models—defining unit consumption, rate limits, reset windows, and overage behavior.
- **Developer & infrastructure tools:** specify request, bandwidth, compute, or seat meters, free-tier ceilings, and hard vs soft caps.
- **Ecommerce:** expose prices directly on product pages rather than forcing a standalone pricing table.

## States, Accessibility & Compliance

- **States & Controls:** ensure billing toggles, currency switchers, and usage calculators update prices coherently and announce changes via `aria-live`; keep mobile comparison scannable without hiding decisive limits.
- **WCAG 2.2 / EAA:** maintain visible focus past sticky plan headers (SC `2.4.11`), `>=24x24px` target sizes (`2.5.8`), and keyboard-operable `accordion` / `tabs` disclosures.
- **Compliance & Truthfulness:** display upfront total annual billing amounts alongside monthly-equivalent anchors (anti-sticker-shock), state upfront EU/UK B2C VAT-inclusive vs. B2B VAT-exclusive pricing, and ban drip pricing, pre-checked add-ons, and fake urgency/discounts (FTC 16 CFR Parts 465 & 255, UK ASA/CMA); match live billing configuration.
- **Auto-Renewal & Cancellation Disclosures:** state renewal terms and provide symmetric, easy cancellation—although the federal FTC Click-to-Cancel rule was vacated, enforcement continues under FTC Section 5 / ROSCA, state auto-renewal laws (e.g., CA Bus. & Prof. Code §17602), the EU Consumer Rights Directive (2023/2673, applicable June 19, 2026), and the UK DMCC Act (subscription rules slated for January 2027).

## Structured Data & Indexing

- **Visible DOM & AI/GEO:** render all plan names, prices, billing units, usage caps, and key differences in initial HTML / visible DOM—never trap decisive pricing inside JS-only tooltips or collapsed DOM—so search and AI crawlers parse them accurately.
- **Indexing & Schema:** use canonical `index, follow` and emit `SoftwareApplication` or `Product` with `Offer` / `AggregateOffer` (`price`, `priceCurrency`, `availability`) matching live billing; mark visible Q&A with `FAQPage` semantics only as valid Schema.org data (noting May 2026 retirement of Google `FAQPage` rich results).

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `modal`, `tabs`, `testimonials`, `trust-signals`.
- **Avoid:** `carousel`.
- **Verify:** billing periods, upfront annual totals, EU/UK VAT-inclusive vs. excl.-VAT disclosures, credit/overage math, long labels, mobile comparison, keyboard navigation, checkout/sales links, cancellation disclosures, structured data parity, and agreement with live billing config.
