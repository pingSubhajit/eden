# Use Case Pages

## Shared Responsibility

Use Case pages connect a concrete workflow or job-to-be-done (`Actor + Context/Trigger + Job + Workflow + Output`) to real product capabilities, attributable proof, and an intent-matched next action.

## Modes

- **Index (`use-case-index`):** orient visitors across workflows or practitioner roles along one coherent organizational axis and route them into relevant detail pages.
- **Detail (`use-case-detail`):** establish the actor and job, triggering problem, step-by-step product workflow, concrete outputs, evidence, limitations, and primary CTA.

## Boundaries

- **Primary axis & practitioner roles:** organize primarily by workflow/task; handle individual practitioner role pages (e.g., *For Designers*, *For Developers*) here when they center on concrete workflows and PLG self-serve adoption rather than inventing separate Audience pages.
- **Solutions & Enterprise (`service-solution.md`, `enterprise.md`):** route organization-level buying segments (By Industry, By Company Size, By Department) to Solution pages and security/procurement to Enterprise. Smaller products may combine or choose between Use Cases and Solutions—match CTAs to buyer readiness (interactive tour/trial vs sales demo) and enforce the anti-Scaled-Content-Abuse gate (never duplicate boilerplate across swapped keywords).
- **Features & Docs (`product-capability.md`, `documentation.md`, `article.md`):** explain scenario workflows and outcomes without duplicating full UI reference specs or long-form blog tutorials.

## Sections

- **Core:** actor, trigger, and job statement; current friction; step-by-step workflow and product output; intent-matched conversion action.
- **Common:** index navigation cards, capability highlights, attributable proof or customer quote, limitations/prerequisites, FAQ.
- **Conditional:** role-to-workflow `comparison-table`, interactive workflow `tabs`, related case studies and templates.

## Product Adaptation

- **SaaS & PLG tools:** pair the scenario workflow with real UI states and a self-serve trial or template entry CTA.
- **AI tools:** show verified prompt/input-to-output examples with explicit quality bounds and realistic human review steps.
- **B2B services / hybrid:** link workflow execution to team onboarding or consultation when setup requires assistance.

## States, Accessibility & Compliance

- **States & WCAG 2.2:** keep workflow `tabs`, step disclosures, and index filters keyboard-operable with unobstructed focus (SC `2.4.11`), `>=24x24px` targets (`2.5.8`), `prefers-reduced-motion`, and `aria-live` announcements on filter/tab changes.
- **Compliance & Truthfulness:** disclose interactive AI workflow previews or synthetic outputs (EU AI Act Art. 50); use only real product capabilities and attributable outcomes (FTC 16 CFR Parts 465 & 255).

## Structured Data & Indexing

- **Indexing:** maintain one canonical `index, follow` page per genuinely distinct workflow; consolidate or `noindex` thin role/keyword permutations.
- **Visible DOM & Schema:** render the workflow steps, inputs, outputs, and constraints in initial HTML for search and AI/GEO parsing; emit `WebPage` (and `HowTo` for genuine step-by-step instructions as valid Schema.org semantics only—Google retired `HowTo` rich snippets in September 2023) plus `BreadcrumbList`.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `navigation-menu`, `tabs`, `task-input`, `testimonials`, `trust-signals`.
- **Verify:** axis consistency, real product capabilities, index-to-detail links, absence of boilerplate keyword swaps, CTA readiness fit, canonical metadata, and mobile scannability.
