# Blog Index

## Responsibility

A Blog Index (`blog-index`) helps readers understand a brand, SaaS, or creator blog's editorial scope, discover relevant articles, and continue browsing. It derives every list, filter, and summary from the real post collection rather than inventing editorial categories or featured slots.

## Boundaries

- **Publication & News (`publication.md`):** owns multi-section newsrooms (`publication-home`, `publication-topic`) with time-sensitive beats and live reporting.
- **Article (`article.md`):** owns the individual reading experience; the index routes into articles without reproducing full article bodies.
- **Author Profile (`author-profile.md`):** owns one contributor's credentials and attributable article archive.
- **Search Results (`search-results.md`):** owns sitewide query-driven search results; blog search or filtering here stays scoped to the blog collection.

## Sections

- **Core:** publication identity and editorial scope; article discovery collection with real dates, authors, taxonomy, and routes; pagination or continuation.
- **Common:** featured or latest lead slot (deduplicated against the main stream or clearly labeled), category/tag navigation, card summaries.
- **Conditional:** scoped search or topic filter, author directory link, newsletter signup, editorial series or curated reading paths.

**Shared source != shared string projection:** project distinct, purpose-fitted strings from each post's canonical source across `title`, card `dek`/`excerpt`, and destination `article` TLDR/body rather than blindly truncating opening body paragraphs into duplicate card snippets.

## Product Adaptation

- **SaaS & Developer Blogs:** emphasize educational topic clusters, release/engineering tags, and product-adjacent learning paths without turning the index into a product catalog.
- **Creator Publications:** foreground author voice, recurring series, and reader subscription continuity.
- **Small Catalogs:** omit empty category tabs, sparse tag clouds, and multi-column featured grids when only a handful of posts exist.

## States, Accessibility & Compliance

- Handle zero-post, single-post, large-archive, missing-cover-image, long-title, and disabled-taxonomy states cleanly.
- Maintain WCAG 2.2 keyboard link order, `>=24x24px` pagination/filter targets, visible focus under sticky headers, and `aria-live` announcements when client-side topic filters update the visible list.
- Avoid fabricated subscriber counts, fake "trending" badges, or pre-checked newsletter consent boxes.

## Structured Data & Indexing

- Emit `CollectionPage` (and `Blog` / `ItemList` where appropriate) aligned with canonical visible entries.
- Index the canonical blog root (`index, follow`) with clean paginated URLs and self-referencing or clean page-level canonicals; apply `noindex, follow` to low-value tag combinations, empty archive pages, or internal filter query permutations.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `grid`, `navigation-menu`, `newsletter-signup`, `post-collection`
- **Verify:** empty, single-post, and multi-page archives, missing-image fallbacks, long-headline wrapping, duplicate featured/latest entries, keyboard and filter announcements, canonical/robots metadata, and valid `CollectionPage` structured data.
