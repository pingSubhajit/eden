# Article Page

## Responsibility

An Article page (`article`) presents one evergreen, educational, or brand-blog entry for focused reading, establishes real authorship credibility (linking to `author-profile.md`), supports rich technical or editorial media, and offers relevant continuation without turning into a product landing page.

## Boundaries

- **News & Live Coverage (`publication.md`):** owns timely news reporting (`news-article`) and developing coverage (`live-coverage`).
- **Author Profile (`author-profile.md`):** owns one contributor's full credentials and archive; articles render only a projected byline and `author-bio` summary linking there.
- **Documentation (`documentation.md`):** owns task-oriented product instructions, prerequisites, and versioned troubleshooting.
- **Commercial Pages (`landing.md`, `product-capability.md`):** own conversion-first offers; educational articles may reference product workflows honestly without disguising sales copy as editorial guidance.

## Sections

- **Core:** canonical article identity (headline, dek, author attribution, publication/update dates) and readable main body.
- **Common:** cover media with captions/alt text, breadcrumbs, inline author context, continuation to related articles.
- **Conditional:** executive TLDR/summary, sticky or inline table of contents, social sharing, tags, citations/references, code/data embeds, newsletter signup, FAQ.

**Shared source != shared string projection:** maintain one canonical article record while projecting distinct copy across the SEO/HTML `<title>`, card `excerpt`, page `dek`, optional `TLDR` block, and opening body lead—never paste identical boilerplate across those slots.

## Product Adaptation

- **SaaS Education & Technical Content:** support syntax-highlighted code blocks with clean copy actions, responsive tables, deep-linked heading anchors, and honest product links.
- **Creator Publications:** foreground first-person perspective, series continuity, and reader subscription paths.
- **Research & Long-Form Essays:** emphasize numbered references, methodology notes, and scannable section anchors.

## States, Accessibility & Compliance

- Support short and multi-thousand-word articles, missing optional cover images or tags, and graceful fallback for third-party embeds.
- Enforce readable measure, semantic heading hierarchy (`h1` -> `h2` -> `h3`), keyboard-reachable heading anchors, horizontal scroll containers with keyboard focus for wide tables/code, and `prefers-reduced-motion` for smooth-scroll TOC links.
- Preserve truthful publication and revision history (`datePublished`, `dateModified`) and disclose sponsored content, affiliate links, or synthetic media (EU AI Act Art. 50).

## Structured Data & Indexing

- Emit `Article` or `BlogPosting` JSON-LD with verified `headline`, `datePublished`, `dateModified`, `author` (`Person`/`Organization` linking to `author-page`), and `image`.
- Index canonical evergreen articles (`index, follow`); render primary body text in initial HTML/DOM for search and AI crawlers, and do not promise retired `FAQPage` rich results when adding conditional FAQ blocks.

## Components & Verification

- **Bricks:** `article-content-layout`, `author-bio`, `breadcrumb`, `faq-section`, `newsletter-signup`, `social-share`, `table-of-contents`
- **Avoid:** `carousel`
- **Verify:** short and long layouts, heading anchors, code/table overflow, embed failures, missing metadata fallbacks, distinct title/dek/TLDR/body projections, keyboard navigation, mobile reading order, canonical/OpenGraph tags, and `Article`/`BlogPosting` validation.
