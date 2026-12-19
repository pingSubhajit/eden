# Landing Page

## Responsibility

A Dedicated Landing Page converts a defined audience arriving from a campaign, ad, email, or partner link toward one primary outcome while preserving source-to-page message continuity.

## Boundaries

Industry usage separates three meanings of "landing page":
1. **Analytics entry page:** any first pageview in a session (homepage, article, docs, product).
2. **Broad commercial landing page:** any conversion-focused commercial page (`feature`, `capability`, `comparison`, `use-case`, `tool`, `pricing`) receiving paid or organic buyer traffic—distinguishing conversion pages from editorial `article` or `documentation` pages.
3. **Dedicated Landing Page (`landing`):** an isolated page built specifically for a traffic source, ad group, or single offer using a **Stripped Header** (omitting distracting top-level site navigation) rather than the **Minimal Header** used on broad commercial landing pages.

- **Routing rule:** when acquisition targets an existing Feature, Comparison, Use Case, Tool, or Pricing intent, use that canonical page type's contract first and apply landing conversion checks (`noindex, follow` if running a duplicate paid-only variant). Use `landing` only for standalone campaign or channel assets outside durable product models.
- **Time-boxed campaigns (`campaign.md`):** route promotions, contests, events, and waitlists with schedule or capacity state machines to `campaign.md`.

## Sections

- **Core:** promise and primary action; source/intent match; mechanism or offer; attributable proof.
- **Common:** benefits, objection handling, focused use case, product demonstration, trust signals.
- **Conditional:** comparison table, calculator or task input, lead form, FAQ, qualification, restrained secondary path.

Page length follows decision complexity rather than a fixed section count. Do not invent urgency, scarcity, testimonials, or capabilities.

## Product Adaptation

- **SaaS:** connect audience pain, workflow, product evidence, and signup or demo booking.
- **AI / Utility Tools:** make the real `task-input` primary when trying the tool drives conversion.
- **Ecommerce:** connect campaign offer, featured products, fulfillment terms, and direct purchase.
- **Services:** foreground client fit, delivery process, verifiable evidence, and qualified contact capture.

## States, Accessibility & Compliance

- **States:** handle form validation, loading, submission error, and confirmation destinations cleanly with `aria-live` status announcements and preserved query/campaign attribution.
- **WCAG 2.2 / EAA:** satisfy **`3.3.7` (Redundant Entry)** by reusing or auto-populating previously supplied session/campaign inputs in multi-step flows, keep focus unobstructed by sticky CTAs or banners (SC `2.4.11`), enforce `>=24x24px` interactive targets (`2.5.8`), and respect `prefers-reduced-motion`.
- **Compliance & Truthfulness:** provide symmetric `Accept`/`Reject` consent parity and honor GPC; prohibit fake countdowns, fabricated scarcity, or synthetic/undisclosed reviews (FTC 16 CFR Parts 465 & 255, UK ASA/CMA); disclose AI demos or synthetic media (EU AI Act Art. 50).

## Structured Data & Indexing

- **Evergreen PPC / acquisition URLs:** use clean, dateless URLs with `index, follow` when targeting durable commercial search demand.
- **Paid-only or duplicated ad variants:** apply `<meta name="robots" content="noindex, follow">` and proper canonicalization so ad-copy variants never cannibalize evergreen product or comparison pages.
- **Visible DOM & Schema:** render primary promise, offer terms, and proof in initial HTML for ad crawlers and AI/GEO parsing; emit `WebPage` plus verified `Product`, `SoftwareApplication`, or `Offer` schema only when real.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `modal`, `newsletter-signup`, `task-input`, `testimonials`, `trust-signals`
- **Avoid:** `carousel` (avoid hiding proof or competing messages)
- **Verify:** ad/source message match, Stripped vs. Minimal Header discipline, single primary CTA, WCAG `3.3.7` Redundant Entry, form/success states, mobile reading order, `noindex`/canonical alignment, UTM preservation, performance, and evidence backing.
