# Comparison Page

## Responsibility

A Comparison page (`comparison`) helps an active buyer evaluate credible alternatives against explicit, verifiable criteria. It differs from an editorial alternatives article and must clearly self-identify the publishing vendor without fabricating competitor weaknesses, inventing reviews, or disguising advertising as neutral research.

## Boundaries

- **Taxonomy (4 comparison types):** support **Vs** (1:1 head-to-head), **Alternatives** (1:N replacement options), **Multi-way** (N-way matrix across category peers), and **Method / Approach** (comparing paradigms such as self-hosted vs managed or manual vs automated).
- **Migration (`migration.md`):** handle buyers who have already decided to switch and need field mapping, exports, and rollback steps on Migration pages, linking from Comparison pages as a continuation path.
- **Pricing & Editorial (`pricing.md`, `article.md`):** keep canonical self-serve billing on Pricing and broad educational essays in Articles.

## Sections

- **Core:** explicit vendor self-identification; comparison subject and target buyer; explicit evaluation criteria; factual comparison summary; "best for" fit guidance; intent-matched CTA.
- **Common:** structured comparison matrix, detailed workflow/pricing differences, switching/migration link, attributable customer proof, FAQ.
- **Conditional:** dated verification methodology, interactive TCO/usage comparison `tabs`, multi-alternative shortlist cards.

## Product Adaptation

- **SaaS & AI tools:** follow a **complaint-discovery + primary-doc fact-verification** workflow—identify real switching pain from attributable user feedback, then verify every competitor price, tier limit, integration, and capability against official primary docs and changelogs with verification dates.
- **Intent-matched CTAs:** route ready switchers to self-serve trials or importers (`migration.md`) and complex enterprise evaluators to architecture/demo calls.

## States, Accessibility & Compliance

- **Accessibility (WCAG 2.2 / EAA):** render accessible horizontal scroll or mobile stacked rows without stripping columns from DOM; keep sticky table headers from obscuring focus (SC `2.4.11`) and ensure `>=24x24px` filter/tab targets (`2.5.8`).
- **Compliance & Truthfulness (Lanham Act §43(a) / EU Directive 2006/114/EC / FTC 16 CFR Parts 465 & 255):** substantiate every comparative claim with dated primary documentation; label unverified competitor gaps explicitly as `"Not publicly documented"` rather than `"Not supported"`; prohibit fabricated flaws, fake reviews, cherry-picked outdated pricing, or undisclosed bias; and state who each option fits best rather than declaring a rigged universal winner.

## Structured Data & Indexing

- **Visible DOM & AI/GEO:** use true HTML semantic tables (`<table>`, `<thead>`, `<tbody>`, `<th scope="col|row">`) in initial HTML so screen readers, search engines, and AI/GEO crawlers extract comparisons accurately.
- **Indexing & Schema:** apply canonical `index, follow` for durable search-intent comparisons; emit `WebPage` / `Product` / `SoftwareApplication` clarity (avoid synthetic `AggregateRating` markup unless backed by verified user reviews).

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `tabs`, `testimonials`, `trust-signals`
- **Verify:** explicit vendor self-identification, verification dates, primary-doc substantiation (Lanham Act §43(a) / EU 2006/114/EC), `"Not publicly documented"` labeling for unverified gaps, trademark compliance, semantic HTML table accessibility, intent-matched CTAs, and links to migration or product pages.
