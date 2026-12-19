# Documentation Pages

## Shared Responsibility

Documentation pages help users learn, complete tasks, understand concepts, and recover from problems. Pagina owns individual page contracts; a future Website Layer owns docs-wide information architecture, navigation topology, and version policy.

## Modes

- **Docs home (`docs-home`):** orient by audience, workflow, and Diataxis task mode; expose scoped docs search, clear quickstarts, and active product/version scope.
- **Docs article (`docs-article`):** complete one task or explain one concept with prerequisites, ordered steps, runnable examples, expected outcomes, failure recovery, and next links.

## Boundaries

- **Diataxis separation:** keep tutorials, how-to guides, and conceptual explanations distinct from marketing pitches (`landing.md`, `product-capability.md`) and raw specification tables.
- **API Reference (`api-reference.md`):** owns endpoint, parameter, auth/scope, error-code, and webhook reference pages generated from schemas.
- **Glossary (`glossary.md`):** owns canonical domain terminology (`glossary-index`, `glossary-term`).
- **API Product Overview (`product-interface.md`):** owns the human-facing `api` introduction and adoption path.

## Sections

- **Core:** docs/version identity, task or concept orientation, primary instructional content or quickstart paths, next-step continuation.
- **Common:** sidebar hierarchy, breadcrumbs, scoped docs search (`task-input`), on-page table of contents, copyable code blocks, helpfulness/feedback control.
- **Conditional:** version switcher, prerequisites/permissions callouts, tabbed framework/OS examples, troubleshooting/recovery steps, raw Markdown / `llms.txt` AI-discoverability link, stale-version banner.

## Product Adaptation

- **Developer & Platform Docs:** support multi-language/SDK tabs, version switching with explicit URL/canonical behavior, deep-linked heading anchors, and clean CLI/code copy ergonomics.
- **SaaS & End-User Help Centers:** emphasize UI task steps, role/permission prerequisites, visual state expectations, and support escalation paths.

## States, Accessibility & Compliance

- Handle empty/no-match docs search, deprecated or EOL version notices, missing/removed anchor targets, and long code/table overflow.
- Enforce **code copy hygiene**: copy actions must copy clean executable code (omitting line numbers, decorative shell prompts when unintended, and terminal output blocks) and announce copy success via `aria-live="polite"`.
- Maintain WCAG 2.2 keyboard navigation across sidebar trees, tabs, and scrollable code blocks (`tabindex="0"` where needed), with focus not obscured by sticky headers.
- Do not document unshipped/internal flags as live user capabilities unless clearly labeled by version/beta status.

## Structured Data & Indexing

- Emit `TechArticle` (or `HowTo` for strict step-by-step guides, noting that Google retired `HowTo` rich results in Sept 2023—valid Schema.org semantics only, no Google rich snippets) and `BreadcrumbList` JSON-LD aligned with visible hierarchy.
- Expose AI/LLM-friendly raw Markdown links or `/llms.txt` discovery references where supported by the host docs site; apply canonical tags pointing latest or versioned URLs per host policy, and `noindex` deprecated/EOL version trees when appropriate to prevent stale search dominance.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `grid`, `howto-section`, `navigation-menu`, `sidebar`, `table-of-contents`, `tabs`, `task-input`
- **Avoid:** `hero`
- **Verify:** active version switching, stale notices, Diataxis task clarity, runnable examples, copy-button hygiene, code/table overflow, deep-link anchors, keyboard sidebar/tab navigation, `llms.txt`/Markdown links, and `TechArticle`/`BreadcrumbList` validity.
