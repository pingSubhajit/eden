# Case Study Pages

## Shared Responsibility

Case Study pages sit at the top of the **4-tier proof ladder** (`Section -> Testimonials Wall -> Customer Story -> Case Study`), presenting deep, attributable customer evidence so buyers can judge fit, constraints, implementation effort, and verified outcomes. Never expand anonymous quotes into invented narratives.

## Modes

- **Index (`case-study-index`):** organize published customer stories by audience, industry, use case, product, or outcome without reducing stories to unsupported metric cards.
- **Detail (`case-study-detail`):** establish customer identity and context, prior situation, constraints, implementation, product role, measured evidence, outcome, limitations, attribution, and a relevant next step while honoring customer approval policy.

## Boundaries

- **Testimonials (`testimonials.md`):** handle multi-quote proof walls on Testimonials; handle deep single-customer narratives here.
- **Enterprise, Showcase & Portfolio (`enterprise.md`, `showcase.md`, `portfolio.md`):** Enterprise summarizes proof and links here; Showcase displays user-created output galleries; Portfolio represents an individual creator's or studio's own work.

## Sections

- **Core:** customer and context overview; baseline challenge and constraints; implementation and product role; attributable evidence and outcome; limitations and CTA.
- **Common:** index filterable story grid, executive summary metrics (with baseline and timeframe), attributed customer quotes, `trust-signals`, `social-share`, related stories.
- **Conditional:** before/after `comparison-table`, architecture/workflow walkthrough, `author-bio` for the customer/editor, downloadable brief.

## Product Adaptation

- **SaaS & Enterprise:** highlight deployment timeline, integrations, team adoption, security/procurement context, and measurable operational impact.
- **AI & Developer tools:** specify dataset/workload scale, human-in-the-loop controls, latency/quality constraints, and realistic failure boundaries.
- **Services:** clarify engagement scope, client-side prerequisites, and shared delivery credit.

## States, Accessibility & Compliance

- **Proof & Embed Resilience:** avoid `carousel` when it hides attributable proof, metrics, or quotes; if citing third-party social posts or media, maintain an approved static snapshot fallback so deleted posts never break evidence.
- **FTC 16 CFR Parts 465 & 255 / WCAG 2.2:** ban fabricated metrics, unapproved logos, or AI-generated quotes; disclose material incentives/partnerships; keep focus unobstructed (SC `2.4.11`), `>=24x24px` targets (`2.5.8`), `prefers-reduced-motion`, and `aria-live` filter updates.

## Structured Data & Indexing

- **Indexing:** set canonical `index, follow` on approved index and detail URLs; `noindex` or archive unapproved/expired stories cleanly.
- **Schema & Visible DOM:** render metrics, timeframes, quotes, and narrative in initial HTML for search and AI/GEO extraction; emit `Article` (or `WebPage`) with `BreadcrumbList`. Per Google's Self-Serving Reviews policy, `LocalBusiness` and `Organization` self-serving reviews are disqualified—emit `Review` JSON-LD only where a distinct, attributable buyer review of a specific `Product` or `Service` exists.

## Components & Verification

- **Bricks:** `accordion`, `author-bio`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `grid`, `hero`, `navigation-menu`, `social-share`, `tabs`, `task-input`, `testimonials`, `trust-signals`
- **Verify:** publication permission, quote fidelity, metric definitions and periods, deleted-embed fallbacks, sensitive-data redaction, index-to-detail links, localization approvals, and `Article`/`Review` self-serving policy compliance.
