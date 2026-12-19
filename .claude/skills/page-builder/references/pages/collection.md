# Collection Page

## Responsibility

A Collection page enables signed-in `web-app` users to find, filter, sort, compare, select, and act across many operational objects of the same domain. It separates high-density object discovery and bulk workflows from single-object inspection and editing.

## Boundaries

- Scope strictly to **signed-in `web-app` object management** (`collection`).
- Do **not** use this contract for public-facing discovery catalogs: route storefront product catalogs to `commerce.md`, editorial article archives to `blog-index.md`, and multi-seller or public directories to `marketplace-directory.md`.
- Route individual object inspection to `detail.md` and object creation/editing to `create-edit.md`.

## Sections

- **Core:** Collection identity and scope header, search/filter discovery controls, and structured object results (`List` or `Grid`).
- **Common:** Faceted filters, sort controls, result count, primary create CTA, pagination or virtualization, and row/card selection.
- **Conditional:** Bulk action bar, saved views, CSV/JSON import-export, list/grid/board view switchers, and inline summary totals.

## Product Adaptation

- **CRM:** Emphasize record ownership, pipeline stage, recency, and multi-select bulk reassignment or stage updates.
- **Content Management (CMS):** Emphasize publication status, author, scheduled/updated timestamps, and review queues.
- **Ecommerce Admin:** Emphasize SKU inventory, price, variant counts, and order fulfillment state.
- **Marketplace Admin / Operations:** Emphasize moderation queue state, media previews, SLA timers, and exception flags.

## States, Accessibility & Compliance

- Handle empty collection vs zero-filter-match states distinctly, plus large datasets, partial failures, long unwrapped values, permission-gated rows/bulk actions, and destructive bulk confirmations.
- Reuse an established data-grid library when virtualization, column pinning/resizing, or multi-row keyboard selection is required; meet WCAG 2.2 AA with roving tabindex or accessible table semantics, `2.5.7` single-pointer alternatives for any drag-reorder controls, `>=24x24px` targets (`2.5.8`), and `aria-live` announcements for filter counts and bulk action outcomes.

## Structured Data & Indexing

- Enforce `noindex, nofollow` and private cache headers on signed-in `web-app` collection routes and URL-persisted filter queries.
- Do not emit public `ItemList` or `CollectionPage` SEO markup on private authenticated workspaces.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `grid`, `list`, `sidebar`, `tabs`
- **Avoid:** `hero`
- **Verify:** Large-dataset pagination/virtualization, URL query-state persistence, return-scroll/filter restoration from `detail.md`, permission-restricted bulk actions, destructive confirmation dialogs, keyboard table navigation, and responsive card fallbacks.
