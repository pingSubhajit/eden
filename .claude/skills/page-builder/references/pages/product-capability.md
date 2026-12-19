# Product And Capability Pages

## Shared Responsibility

Product, capability, and feature pages help buyers evaluate what is offered, what underlying system capabilities do, and how productized features expose them. Every claim must reflect verified product behavior and current plan limits rather than renamed marketing slogans.

## Modes

- **Product (`product-hub`, `product-detail`):** orient across distinct products or editions (`product-hub`) and detail one independently adopted product's workflow, limits, proof, and commercial path (`product-detail`).
- **Capability (`capability-hub`, `capability-detail`):** organize reusable underlying system, AI, or platform primitives (`capability-hub`) and specify inputs, outputs, constraints, exposed features, and technical proof (`capability-detail`).
- **Feature (`feature-hub`, `feature-detail`):** organize productized user-facing modules by workflow (`feature-hub`) and demonstrate UI interaction, inputs, outputs, plan availability, and related use cases (`feature-detail`).

## Boundaries

- **2-pick-1 for focused products:** small or focused products should **pick one layer** (typically `feature-*`) rather than duplicating pages across both Capabilities and Features. Enable both only on multi-surface platforms (e.g., shared models powering Web + API + plugins) or when distinct search intents avoid keyword cannibalization.
- **Naming variance:** AI/platform teams often treat *Capabilities* as engine primitives exposed by *Features*, whereas B2B SaaS often treats *Capabilities* as broad pillars housing granular *Features*. Keep one consistent internal hierarchy per site and prevent sibling SERP overlap.
- **Root-slug decoupling:** page classification depends on page job, not whether URLs sit under `/features/*`, `/capabilities/*`, or root slugs like `/{feature-slug}`.
- **Neighboring contracts:** route scenario workflows to `use-case.md`, org segments to `service-solution.md`, platform surfaces (`api`, `cli`, `mcp`, apps) to `product-interface.md`, and enterprise governance to `enterprise.md`.

## Sections

- **Core:** product/capability/feature identity and scope; concrete mechanism (inputs, workflow, outputs); plan or edition availability; next action.
- **Common:** interactive or visual UI evidence, module/capability breakdown grid, constraints and dependencies, trust signals, related workflows, FAQ.
- **Conditional:** hub-to-detail `breadcrumb` or sub-navigation, specification `comparison-table`, setup `howto-section`, technical proof benchmarks.

## Product Adaptation

- **SaaS & AI platforms:** distinguish live user-facing features from underlying model/engine capabilities and specify model limits, latency/quota boundaries, and workspace permissions.
- **Developer products:** connect feature behavior to API/SDK availability, supported formats, and official documentation links.

## States, Accessibility & Compliance

- **States & WCAG 2.2:** ensure interactive demos, `tabs`, and `accordion` panels support keyboard focus (SC `2.4.11`), `>=24x24px` targets (`2.5.8`), `prefers-reduced-motion`, and `aria-live` state feedback; handle unavailable/beta plan states explicitly.
- **Compliance & Truthfulness:** disclose interactive AI demonstrations or synthetic outputs (EU AI Act Art. 50); never publish `planned`, `internal`, or `confidential` roadmap items as shipped public features; attribute any benchmark or metric accurately.

## Structured Data & Indexing

- **Indexing:** assign unique canonical search intent per hub/detail page (`index, follow`) and consolidate or `noindex` redundant capability/feature twins.
- **Visible DOM & Schema:** render capability specs, constraints, and plan tiers in initial HTML for search and AI/GEO extraction; emit `SoftwareApplication` or `Product` with `BreadcrumbList`.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `navigation-menu`, `tabs`, `task-input`, `trust-signals`.
- **Verify:** check plan availability accuracy, real screenshots/demos, documented constraints, links to pricing and docs, zero sibling cannibalization, mobile behavior, accessibility, and metadata.
