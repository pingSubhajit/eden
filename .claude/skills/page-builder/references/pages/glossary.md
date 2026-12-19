# Glossary Pages

## Shared Responsibility

Glossary pages (`seo-discovery` focus) establish shared domain language by indexing maintained terminology and giving each meaningful concept a crisp, authoritative definition, mechanism, example, and disambiguation. Every entry must resolve real reader or buyer ambiguity rather than manufacturing thin URLs.

## Modes

- **Glossary index (`glossary-index`):** organize maintained terms alphabetically, by category, or by domain cluster with fast jump/filter navigation and concise definitions that route cleanly to term pages.
- **Glossary term (`glossary-term`):** deliver one canonical definition, explain how the concept works in practice with a concrete example, disambiguate it from adjacent or confused terms, and link to deeper learning or product paths.

## Boundaries

- **Anti-thin pSEO & anti-cannibalization threshold:** require every `glossary-term` page to clear a meaningful depth bar (crisp canonical definition, practical mechanism/example, disambiguation against sibling terms, and genuine internal references). Never generate 50-word stub pages, swapped-keyword duplicates, or entries that cannibalize existing `docs-article`, `article`, or `product-capability` SERP intents.
- **Documentation (`documentation.md`):** owns procedural how-to guides, configuration steps, and troubleshooting.
- **Article (`article.md`):** owns long-form narrative tutorials, opinion, and original research.
- **FAQ (`faq.md`):** owns direct operational Q&A rather than canonical term definitions.

## Sections

- **Core:** term or glossary title, crisp above-the-fold canonical definition, mechanism/how-it-works explanation, concrete domain example, disambiguation ("vs." adjacent terms).
- **Common:** alphabetical/category navigation (`glossary-index`), breadcrumbs, table of contents (`glossary-term`), related terms, links to relevant docs or articles.
- **Conditional:** scoped term filter/search, visual diagram or formula, industry standard/specification citations, subtle product context CTA when directly relevant.

## Product Adaptation

- **Developer & Technical Domains:** pair concise definitions with real syntax, architecture diagrams, protocol constraints, and links to `docs-article` or `api-reference`.
- **SaaS, Finance, Legal & Regulated Domains:** clarify exact industry terminology, acronyms, and compliance distinctions without offering unverified legal or financial advice.

## States, Accessibility & Compliance

- Handle zero-match index filtering, missing letter buckets (disabled or omitted rather than empty dead links), and long multi-word term wrapping.
- Maintain WCAG 2.2 keyboard navigation for A–Z jump bars and filter controls, visible focus states, and `aria-live="polite"` announcements for live term-filter counts.
- Ensure definitions and cited standards are factually accurate, neutral, and free of disguised promotional claims or fabricated statistics.

## Structured Data & Indexing

- Emit `DefinedTermSet` (`glossary-index`) and `DefinedTerm` (`glossary-term`, linked via `inDefinedTermSet`) JSON-LD alongside `BreadcrumbList` where applicable.
- Index substantive term pages (`index, follow`) with primary definitions rendered in initial HTML; apply `noindex` or merge into the index any stub terms that fail the anti-thin depth threshold or duplicate another canonical page's intent.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `cta-section`, `grid`, `howto-section`, `list`, `navigation-menu`, `social-share`, `table-of-contents`, `tabs`, `task-input`
- **Verify:** definition clarity, mechanism/example/disambiguation completeness, zero keyword cannibalization against docs/blog, A–Z and filter keyboard behavior, empty filter recovery, canonical URLs, and valid `DefinedTermSet`/`DefinedTerm` structured data.
