# Testimonials Page

## Responsibility

A Testimonials page (`testimonials`) collects attributable customer evidence in a scannable wall so visitors can evaluate credibility, outcomes, and fit across diverse real buyers. Within the **4-tier proof ladder** (`Section -> Testimonials Wall -> Customer Story -> Case Study`), it serves as Tier 2—broader than an inline product section and lighter than a single-customer case study.

## Boundaries

- **4-tier proof ladder:** keep inline proof snippets on product/pricing pages (`Section`), multi-quote collections here (`Testimonials Wall`), brief narrative spotlights as `Customer Story` entries, and deep problem/constraint/implementation studies in `case-study.md`.
- **Showcase & Portfolio (`showcase.md`, `portfolio.md`):** route user-created output galleries to Showcase and agency/creator self-authored work to Portfolio.

## Sections

- **Core:** curated evidence set; full speaker attribution (name, role, company/context); relevant use context or outcome; path to related product or case study.
- **Common:** category/segment `tabs` or filters, scannable quote cards, supporting metrics with timeframe/scope, `trust-signals`, primary CTA.
- **Conditional:** host-supplied video testimonials (with transcripts/captions), external source links, links to deeper case studies.

## Product Adaptation

- **SaaS & AI tools:** group proof by team size, workflow, or role and preserve exact speaker meaning without turning opinions into guaranteed benchmarks.
- **Ecommerce & consumer products:** surface verified buyer context, usage duration, and clear product variant attribution.
- **B2B services:** pair client quotes with engagement scope and direct links to full `case-study-detail` narratives.

## States, Accessibility & Compliance

- **Deleted-post fallback:** when embedding third-party social or review posts (X, LinkedIn, G2), store an approved static snapshot (quote, author identity, date, archived capture) or cleanly omit unavailable items—never leave broken embed boxes or unverified claims.
- **Why `carousel` is discouraged:** avoid `carousel` when it hides attributable proof; off-slide quotes are invisible to rapid visual scanning, keyboard/screen-reader flow, and initial DOM/AI evaluation, and auto-rotation violates `prefers-reduced-motion` focus comfort.
- **FTC 16 CFR Parts 465 & 255 / WCAG 2.2:** ban fake, synthetic, or AI-generated testimonials; disclose any material connection, incentive, or sponsorship; preserve unobstructed focus (SC `2.4.11`), `>=24x24px` filter/video targets (`2.5.8`), and `aria-live` filter counts.

## Structured Data & Indexing

- **Visible DOM & AI/GEO:** render all visible quotes, attributions, and dates in initial HTML (not trapped inside client-only widgets or collapsed slides).
- **Schema & Indexing:** apply canonical `index, follow`; under Google's Self-Serving Reviews policy, `LocalBusiness` and `Organization` are disqualified from self-serving `Review`/`AggregateRating` rich results, while `Product` and `SoftwareApplication` qualify only for genuine user-submitted ratings (with valid `itemReviewed`, `author`, `datePublished`, and `ratingValue`—never curated testimonials or fabricated `AggregateRating`).

## Components & Verification

- **Bricks:** `card`, `cta-section`, `grid`, `list`, `modal`, `tabs`, `testimonials`, `trust-signals`.
- **Avoid:** `carousel`.
- **Verify:** publication consent, quote fidelity, material-connection disclosures, deleted-embed static fallbacks, video captions/transcripts, stale role/company cleanup, zero hidden carousel proof, and schema alignment.
