---
name: page-builder
description: Build a new individual page inside an existing product or application. Use for page types such as home, product, feature, landing, pricing, enterprise, tool, documentation, campaign, article, dashboard, settings, and error pages when the task includes page purpose, structure, content, components, implementation, and verification. Do not use for whole-site information architecture, site-wide navigation planning, or isolated component construction; use page-content-adapter for content-only audits or copy adaptation on existing shared sections.
metadata:
  version: 0.2.0
---

# Page Builder

Build a page that belongs in the target product instead of producing a generic template.

## Start With The Product

Inspect the target route, neighboring pages, product and audience, source content, design system, reusable components, data contracts, framework, rendering model, responsive conventions, metadata, and tests.

Determine:

- the page type and the user task it must complete;
- how users arrive, what they need to understand or do, and where they continue;
- which claims, data, assets, and states are real;
- which existing components and project conventions should be reused;
- the boundary between this page and site-wide decisions.

Ask one concise question when missing information would materially change the page's responsibility, content, data, or primary action. Do not delete the affected section or replace the missing fact with generic copy.

## Load Only Relevant Guidance

Read [references/workflow.md](references/workflow.md) for construction and [references/quality-gates.md](references/quality-gates.md) before final verification. Read [references/delivery-localization.md](references/delivery-localization.md) when routes, deployments, locales, markets, or supporting data capabilities affect the page. Read [references/project-context-integration.md](references/project-context-integration.md) when consuming project context or returning durable facts discovered during the task.

When a matching page reference exists in [references/catalog-index.md](references/catalog-index.md), load only that reference. If the route already exists and the task is copy-only optimization of shared sections, stop and hand off to `page-content-adapter` rather than rebuilding the page. If the page type is absent, use the shared workflow and do not create a permanent catalog entry unless repository maintenance is part of the task.

Adapt section priorities using the page's `surfaces` / `mode` / `variant` in [references/catalog-index.md](references/catalog-index.md) and the reference's `## Product Adaptation` rules without inventing a new page identity. Component recommendations reference stable IDs in [Bricks](https://github.com/kostja94/bricks). Check the target repository first (or Bricks `component-inventory` when available), and consult Bricks `component-builder` only when a required component must be created. Pagina remains usable when Bricks is not installed.

When a shared section needs host-specific copy during construction, apply `page-content-adapter` if installed (otherwise apply the hidden-H1 identity, sibling-swap, fact-fidelity, and projection-deduplication checks alongside [references/quality-gates.md](references/quality-gates.md)). Route existing shared-section copy edits directly to `page-content-adapter`, and route broader positioning, SEO strategy, or non-shared marketing copy/CRO briefs to [Marketing Skills](https://github.com/kostja94/marketing-skills) when available. Instrument analytics or conversion events only through the project's established tracking layer (or [Open Analytics](https://github.com/kostja94/open-analytics) when available).

## Build

1. Define the page contract: purpose, audience, primary task, required truth, inputs, outputs, and exclusions.
2. Establish information hierarchy and content before selecting visual composition.
3. Reuse the target project's components, tokens, layouts, icons, content models, and routing conventions.
4. Implement real states, responsive behavior, accessibility, metadata, and failure handling.
5. Return durable user-confirmed facts and agent-discovered candidates through Contextus when available; otherwise report them without creating a parallel context system.
6. Verify the page in its actual route and product context.

## Boundaries

- Pagina owns one page at a time, including its content structure and component composition.
- Build only new pages. Do not use this skill to audit, optimize, patch, or reconstruct an existing page.
- Page references express durable decisions and acceptance criteria, not fixed visual templates.
- Reusable component behavior belongs in the target design system or a component reference such as Bricks.
- Site maps, global navigation, URL architecture, cross-page journeys, and complete website planning remain outside this skill.
- Do not invent product claims, customer evidence, prices, legal terms, or operational capabilities.
- Do not replace an established stack or design system without a concrete requirement.

## Completion

Report completion structured into **verified/observed**, **inferred**, **implemented/proposed**, and **blocked/unverified**: state the page created, existing conventions and components reused, routes/responsive/accessibility/failure states verified, durable Contextus updates or candidates, and any remaining product decision or material dependency.
