# Template Pages

## Shared Responsibility

Template pages let users discover, evaluate, preview, and adopt reusable starting artifacts. Every page must connect its preview directly to a real copy, customize, download, install, or workspace-creation flow.

## Modes

- **Template hub (`template-hub`):** organize templates by job-to-be-done, format, host platform, audience, or style with meaningful discovery filters and realistic previews.
- **Template detail (`template-detail`):** display the actual template preview, intended use, included structure/parts, compatibility, license/rights, update state, and primary adoption action.

## Boundaries

- **Reusable starter artifact:** a Template is not automatically a programmatic SEO page, a static downloadable `resource.md`, an interactive calculator/AI `tool.md`, or a generic marketing `landing.md`.
- **Programmatic scale upstream:** if templates are generated from structured data at scale, the publishing topology remains an upstream site-layer concern while Pagina enforces each resulting page's real value and anti-thin threshold (never thin swapped-keyword variants).

## Sections

- **Core:** template identity and intended use, live/visual preview, real adoption action (copy, use in workspace, download, install), compatibility and included parts.
- **Common:** category/platform filters (`template-hub`), breadcrumbs, setup/customization steps (`howto-section`), license/pricing tier, related templates.
- **Conditional:** multi-screen/variant preview carousel or tabs, version/changelog note, author/creator attribution, FAQ, conversion CTA.

## Product Adaptation

- **SaaS & Workspace Apps (Docs, Boards, Forms, Workflows):** prioritize one-click "Use template" flows that preserve template selection across login/signup redirects into the created workspace artifact.
- **Developer & Design Systems:** specify exact framework/tool versions, package dependencies, file manifest, and license terms (MIT, commercial, seat-gated).
- **Content & Spreadsheet Starters:** provide clean format previews (CSV, Notion, Figma, PDF) and clear customization instructions.

## States, Accessibility & Compliance

- Handle zero-match filter states, broken/missing preview fallbacks, auth-handoff redirects (resuming the chosen template after sign-in), and plan-gated or deprecated templates cleanly.
- Ensure preview carousels/tabs support keyboard navigation, `>=24x24px` controls, single-pointer alternatives (`2.5.7`), and `prefers-reduced-motion`, plus `aria-live="polite"` announcements on hub filter changes.
- State exact license, attribution, and plan requirements truthfully; never label paid/locked templates as free or fabricate usage counts.

## Structured Data & Indexing

- Emit `CollectionPage` / `ItemList` on `template-hub` and `CreativeWork` / `SoftwareApplication` (when software/code starter) on `template-detail`.
- Index distinct, substantive templates (`index, follow`) with initial-HTML descriptions and included-parts summaries; `noindex, follow` duplicate filter permutations or thin programmatic variations that lack unique starter substance.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `carousel`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `masonry`, `navigation-menu`, `tabs`, `task-input`.
- **Verify:** hub filters and empty states, real preview rendering, source-file/download integrity, compatibility and license accuracy, auth-preserving adoption flows, related-template relevance, keyboard/carousel accessibility, and duplicate/thin-variant indexing guards.
