# Homepage

## Responsibility

A Homepage (`homepage`) identifies the product or organization, establishes its primary value, and routes mixed first-time and returning visitors toward the next meaningful destination. It is not a single-source campaign landing page or an exhaustive directory of every feature.

## Boundaries

- **Hub-first internal link discipline:** route deep module, solution, pricing, and editorial details through canonical hub pages rather than stuffing exhaustive sub-page directories onto the root.
- **Dedicated Campaigns (`landing.md`, `campaign.md`):** isolate single-offer paid traffic, promotions, contests, events, and waitlists on their own pages rather than hijacking the root entry.
- **Capabilities & Solutions (`product-capability.md`, `service-solution.md`):** delegate deep module specifications, workflow walkthroughs, and segment packaging to dedicated pages.
- **Commercial & Trust Detail (`pricing.md`, `enterprise.md`, `about.md`):** summarize price entry and trust signals on the homepage while keeping full plan comparisons, security packets, and company history in their canonical destinations.

## Sections

- **Core:** **5-Second Clarity Formula** (who it is for, core value/outcome, and concrete primary action above the fold) plus **Dual-Path Architecture** (high-intent conversion shortcuts for ready buyers alongside guided exploration paths for evaluators) and global continuation.
- **Common:** real product evidence, major capabilities or categories, trust signals, representative use cases.
- **Conditional:** live task input or demo, featured customer stories, latest content, newsletter signup, concise FAQ.

Section order follows the visitor's recognition and evaluation needs. Visible regions do not require a one-to-one mapping to source components.

## Product Adaptation

- **SaaS:** clarify product, target buyer, outcome, and proof, then route cleanly to product pages, pricing, or signup.
- **AI tool:** expose a real `task-input` or faithful interactive demonstration when immediate utility defines the product.
- **Ecommerce:** foreground category and product discovery, active verified promotions, trust, and fulfillment expectations.
- **Publication:** foreground editorial identity, current coverage, section routing, and subscription options.
- **Portfolio:** foreground person or studio identity, selected work, role, and direct contact routing.

## States, Accessibility & Compliance

- **States & Navigation:** verify 5-second first-viewport clarity, empty/loading/error states for any live input or feed, mobile reading order, and unbroken global header/footer destinations; avoid `carousel` widgets that hide primary positioning or proof.
- **WCAG 2.2 / EAA:** keep keyboard focus visible and unobstructed by sticky headers or banners (SC `2.4.11`), enforce `>=24x24px` target sizes (`2.5.8`), respect `prefers-reduced-motion`, and announce dynamic input or banner changes via `aria-live`.
- **Compliance & Truthfulness:** provide symmetric `Accept`/`Reject` consent parity and honor Global Privacy Control (GPC); disclose live AI interactions or synthetic media (EU AI Act Art. 50); prohibit fabricated metrics, unverified certifications, or fake testimonials (FTC 16 CFR Parts 465 & 255).

## Structured Data & Indexing

- **Indexing:** set canonical root URL with `index, follow` and aligned Open Graph/social preview metadata.
- **Visible DOM & Schema:** render primary H1, value proposition, and core links in initial HTML for search and AI/GEO parsing; emit `Organization` and `WebSite` JSON-LD (include `SearchAction` only when real site search exists, noting Google retired the **Sitelinks Search Box in Nov 2024**—optional Schema.org semantics only), plus `SoftwareApplication` or `Product` summaries where accurate.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `cta-section`, `faq-section`, `footer`, `grid`, `hero`, `logo`, `navigation-menu`, `newsletter-signup`, `task-input`, `testimonials`, `trust-signals`
- **Avoid:** `carousel`
- **Verify:** 5-second above-the-fold clarity without prior product knowledge, Dual-Path shortcuts vs. exploration, hub-first internal link discipline, destination links, long/missing copy, mobile hierarchy, keyboard tabbing past sticky chrome, consent parity, `SearchAction` caveat & structured data validity, and factual backing for every prominent claim.
