# Resource Pages

## Shared Responsibility

Resource pages help visitors discover, evaluate, and obtain maintained educational or practical assets such as guides, research reports, checklists, kits, and calculators-by-download. Content strategy decides which assets exist; Pagina builds their website contracts and delivery surfaces.

## Modes

- **Resource hub (`resource-hub`):** orient visitors across resource formats, core themes, and flagship assets without collapsing into duplicate card rows.
- **Resource category (`resource-category`):** browse one resource type or topic with scoped filters, pagination, and helpful category framing.
- **Resource detail (`resource-detail`):** explain one open asset's purpose, preview/contents, attribution, publication/update status, usage instructions, and related resources.
- **Gated resource (`gated-resource`):** collect only justified fields, record explicit unbundled consent, and deliver the promised asset through a verifiable success path.

## Boundaries

- **Article (`article.md`):** owns open editorial reading without packaged asset delivery.
- **Template (`template.md`):** owns copyable/customizable workspace or code starting points.
- **Tool (`tool.md`):** owns interactive on-page computation rather than downloadable files.
- **Learning (`learning.md`):** owns structured multi-unit courses, assessments, and certificates.

## Sections

- **Core:** resource identity and format, clear scope/table-of-contents preview, attribution and currency/update date, primary access or delivery mechanism.
- **Common:** category/format navigation, breadcrumbs, asset metadata (file type, length, version), related resources.
- **Conditional:** gated request form with explicit consent controls (`gated-resource`), visual excerpt/sample pages, author/researcher bio, deprecation/archived notice.

## Product Adaptation

- **B2B Research & Whitepapers:** highlight methodology, publication date, sample findings, and honest form-to-download delivery (immediate download link plus optional email copy).
- **Operational Toolkits & Checklists:** foreground format compatibility, version history, and practical implementation context.
- **Open vs Gated Balance:** never gate trivial one-page checklists behind invasive multi-step sales forms when ungated access builds stronger trust.

## States, Accessibility & Compliance

- Handle empty/filtered collections, expired or withdrawn assets (explain replacement or archive status instead of silent 404s), repeat form submissions, and download failures.
- Enforce **symmetric consent compliance**: no pre-checked marketing opt-in boxes, separate required asset-delivery consent from optional marketing communications, and honor Global Privacy Control signals.
- Meet WCAG 2.2 form validation, keyboard focus, `>=24x24px` target sizes, accessible PDF/document alternatives (HTML summary or tagged PDF), and `aria-live="polite"` submission/filter announcements.

## Structured Data & Indexing

- Emit `CollectionPage` / `ItemList` on `resource-hub` and `resource-category`; emit `DigitalDocument`, `Report`, or `CreativeWork` on `resource-detail` and `gated-resource` with accurate `isAccessibleForFree` / access metadata.
- Index public hubs, categories, and substantive resource landing pages (`index, follow`); apply `noindex, nofollow` to tokenized post-submission download/thank-you URLs and `noindex` to expired assets.

## Components & Verification

- **Bricks:** `accordion`, `author-bio`, `breadcrumb`, `card`, `cta-section`, `faq-section`, `grid`, `list`, `modal`, `navigation-menu`, `newsletter-signup`, `sidebar`, `social-share`, `tabs`, `task-input`, `trust-signals`.
- **Verify:** taxonomy deduplication, empty/large collections, working asset URLs, version/update dates, minimal justified form fields, unbundled consent parity, repeat-request delivery, localized variants, withdrawn-asset handling, and thank-you URL `noindex` rules.
