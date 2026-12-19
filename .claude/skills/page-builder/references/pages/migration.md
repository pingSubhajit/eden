# Migration Pages

## Shared Responsibility

Migration pages guide users moving data, workflows, or teams from a source platform or format into the product. They are distinct from Comparison pages: the visitor is preparing to execute or scope a switch rather than merely choosing between alternatives.

## Modes

- **Index (`migration-index`):** present supported source platforms/formats, movable entity types, automated vs assisted migration paths, broad technical limitations, and direct routes to source-specific guides.
- **Detail (`migration-detail`):** specify one source system, prerequisites, entity/field and capability mapping, automatic vs manual scope, unsupported data, preparation, execution steps, validation, rollback/recovery, and support ownership.

## Boundaries

- **Comparison (`comparison.md`):** evaluate *whether* to switch on Comparison pages; document *how* to move data safely on Migration pages.
- **Documentation & Enterprise (`documentation.md`, `enterprise.md`):** link exhaustive CLI/API reference schemas to Documentation and custom white-glove enterprise onboarding contracts to Enterprise.

## Sections

- **Core:** source-to-target scope and prerequisites; entity/field mapping summary; step-by-step migration execution; validation and rollback path; support/import CTA.
- **Common:** supported-source index grid, automated vs manual scope breakdown, known unsupported items or rate limits, FAQ.
- **Conditional:** deprecation or version `announcement-banner`, method `tabs` (CSV vs API vs native importer), migration assistance contact modal.

## Product Adaptation

- **SaaS & productivity:** detail workspaces, permissions, comments, attachments, redirects, and duplicate-handling rules.
- **Developer & data platforms:** detail auth tokens, API rate limits, schema transformations, idempotency keys, downtime windows, and checksum validation.
- **AI tools:** clarify prompt/history portability, fine-tune/embedding compatibility, and asset retention differences.

## States, Accessibility & Compliance

- **States & WCAG 2.2:** communicate interactive importer/checklist progress, errors, and validation outcomes via `aria-live`; provide single-pointer alternatives for any field-mapping controls (SC `2.5.7`), unobstructed focus (`2.4.11`), and `>=24x24px` targets (`2.5.8`).
- **Truthfulness & Safety:** require confirmed migration capability—never promise "100% lossless" or "all-data" migration where gaps exist (FTC 16 CFR Part 465); surface destructive-overwrite and rollback warnings clearly before execution.

## Structured Data & Indexing

- **Indexing:** set canonical `index, follow` for supported source guides (`migration-detail`) and `/migrate` index (`migration-index`); prune or redirect deprecated source guides cleanly.
- **Visible DOM & Schema:** render field-mapping tables and steps in initial HTML for search and AI/GEO parsing; emit `HowTo` (for verified step-by-step guides as valid Schema.org semantics only—Google retired `HowTo` rich snippets in September 2023) or `TechArticle` / `WebPage` with `BreadcrumbList`.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `howto-section`, `tabs`.
- **Verify:** test confirmed export/API paths, auth and rate-limit guidance, duplicate handling, media/redirect fidelity, validation and rollback steps, version differences, semantic tables, and current support ownership.
