# Service And Solution Pages

## Shared Responsibility

Service and solution pages connect a defined customer situation or organizational segment to a credible delivery path, concrete product capabilities, attributable proof, and commercial next steps.

## Modes

- **Service (`service-hub`, `service-detail`):** organize customer-delivered engagements (`service-hub`) and state target audience, scope, deliverables, delivery process, exclusions, evidence, commercial model, and CTA (`service-detail`).
- **Solution (`solution-hub`, `solution-detail`):** organize outcome-led packages around a primary organizational axis—**By Industry**, **By Company Size**, or **By Department / Team** (`solution-hub`, `solution-detail`)—linking segment constraints and compliance needs to capabilities, workflows, proof, and buying paths.

## Boundaries

- **Enterprise (`enterprise.md`):** route large-organization procurement, SSO/SCIM, security governance, SLA, and custom contracts to the standalone `enterprise` page rather than a generic solution template.
- **Use Cases (`use-case.md`) & Real-World Mixing:** Solutions center on **who buys/operates** (industry, size, department), whereas Use Cases center on **what task/workflow** gets done (absorbing practitioner roles like *For Designers* or *For Developers*). Smaller sites may choose one or combine them—never duplicate thin pages just to fill both nav menus.
- **Programs (`program.md`):** route eligibility-driven discount or ecosystem programs (Students, Startups, Nonprofits) to Program pages.
- **Anti-Scaled-Content-Abuse gate:** create distinct Industry, Size, or Department pages only when workflows, integrations, compliance, proof, or CTAs materially differ; never mass-swap industry or persona nouns across identical boilerplate.

## Sections

- **Core:** segment or service identity and operational context; mapped pain and constraints; solution capabilities or service scope/deliverables; qualified CTA.
- **Common:** hub categorization grid, workflow or engagement steps, attributable customer proof, trust signals, related case studies or use cases, FAQ.
- **Conditional:** segment-specific compliance or integration matrix, timeline and ownership expectations, lead qualification form.

## Product Adaptation

- **SaaS & AI platforms:** ground industry or department pages in real integrations, workspace permissions, data-handling rules, and segment case studies.
- **Agencies & B2B services:** specify service boundaries, discovery-to-handover milestones, client prerequisites, and transparent pricing or scoping models.

## States, Accessibility & Compliance

- **States & WCAG 2.2:** ensure qualification forms and segment filters provide clear loading, validation, error, and confirmation states with `aria-live`; preserve unobstructed keyboard focus (SC `2.4.11`), `>=24x24px` targets (`2.5.8`), and `prefers-reduced-motion`.
- **Compliance & Truthfulness:** provide symmetric consent parity + GPC; prohibit unverified industry certifications, fabricated compliance claims, or unapproved customer logos (FTC 16 CFR Parts 465 & 255).

## Structured Data & Indexing

- **Indexing & Anti-Thin Policy:** index (`index, follow`) only meaningfully differentiated segment or service pages; consolidate or `noindex` overlapping variants that risk Scaled Content Abuse penalties.
- **Visible DOM & Schema:** render segment workflows, scope exclusions, and proof in initial HTML for search and AI/GEO parsing; emit `Service` (for services) or `WebPage` / `SoftwareApplication` plus `BreadcrumbList`.

## Components & Verification

- **Bricks:** `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `navigation-menu`, `testimonials`, `trust-signals`.
- **Verify:** test scope clarity, non-boilerplate segment differentiation, real integration/compliance backing, lead routing, consent parity, proof attribution, and links to case studies and use cases.
