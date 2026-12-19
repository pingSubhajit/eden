# Search Results Page

## Responsibility

A Search Results page (`search-results`) helps visitors or authenticated users locate specific content, records, or capabilities across a site or application, refine results through facets, understand ranking or match scope, and recover cleanly when nothing matches.

## Boundaries

- **Index & Catalog Pages (`blog-index.md`, `integration.md`, `commerce.md`, `documentation.md`):** own scoped browsing of a single collection; `search-results` owns cross-site or multi-entity query resolution.
- **Tool (`tool.md`):** owns generative or computational workflows; if an AI answer/summary sits above search results, it must stay grounded in real retrieved items rather than inventing unverified answers.
- **Site-wide Search Architecture:** global header search inputs and indexing infrastructure live upstream; Pagina owns the results page contract, states, controls, and accessibility.

## Sections

- **Core:** persistent pre-filled search input (`task-input`), query echo and disambiguation ("Results for `<query>`", active scope, total count), ordered result list/cards with highlighted context, pagination or load-more continuation.
- **Common:** facet filters (content type, category, date, status, author) with active-filter chips and "Clear all", sort selector, zero-result recovery block.
- **Conditional:** spell correction / "Did you mean…" suggestion, semantic vs keyword transparency label or toggle, grounded AI summary with inline citations, quick-jump to exact-match entities.

## Product Adaptation

- **Public Web (`public-web`):** search across docs, blog, templates, integrations, and product pages; emphasize clear content-type badges (Docs, Blog, API, Template), URL/breadcrumb context, and fast navigation into the destination page.
- **Web App (`web-app`):** search across user workspace objects (projects, files, tickets, contacts); respect tenant/RBAC permissions strictly so unauthorized objects never leak in counts or snippets, and preserve workspace navigation (`sidebar`).

## States, Accessibility & Compliance

- **Zero-result recovery:** never show a dead-end blank screen; state the unmatched query and active filters clearly, offer one-click filter relaxation, spelling/synonym alternatives, and top-level browse paths.
- Handle empty query submission, overly broad queries, slow/timeout backend errors, stale/partial index states, and rapid re-query race conditions (cancel/ignore stale responses).
- **Input & Snippet Sanitization:** escape all echoed query strings and sanitize highlighted `<mark>` result snippets server/client-side to prevent reflected XSS.
- **Accessibility:** announce updated result counts and filter changes via `aria-live="polite"` without moving focus away from the search input or active filter; ensure `>=24x24px` filter/pagination targets and WCAG 2.2 keyboard navigation.
- **Semantic vs keyword transparency:** when combining vector/semantic ranking or AI synthesis with exact lexical search, label match mode clearly and cite only real retrieved results (EU AI Act Art. 50 transparency; zero hallucinated snippets).

## Structured Data & Indexing

- Emit `SearchResultsPage` JSON-LD (paired with `BreadcrumbList` if applicable; optional `SearchAction` on site-root `WebSite` provides Schema.org semantics only—Google retired Sitelinks Search Box rich results in November 2024).
- **Mandatory default `noindex, follow`:** internal search result URLs (`/search?q=...`) must default to `<meta name="robots" content="noindex, follow">` to prevent search-index bloat, parameter crawl traps, and thin user-query spam pages—do **not** block `/search` with `robots.txt` `Disallow: /search`, which prevents crawlers from seeing the `noindex, follow` directive.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `cta-section`, `grid`, `list`, `navigation-menu`, `sidebar`, `tabs`, `task-input`.
- **Avoid:** `carousel`, `hero`.
- **Verify:** query echo escaping and `<mark>` snippet XSS sanitization, zero-result recovery, facet URL synchronization and clear-all behavior, semantic/keyword transparency, `aria-live` result-count announcements, RBAC isolation in `web-app` mode, stale-response cancellation, and `noindex, follow` without `robots.txt` `Disallow: /search`.
