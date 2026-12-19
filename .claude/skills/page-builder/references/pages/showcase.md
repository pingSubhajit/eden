# Showcase Page

## Responsibility

A Showcase page (`showcase`) presents attributable work created by customers, community members, or users of a product so visitors can discover real outputs, judge creative or technical possibilities, and follow valid paths to the work, creator, template, or product.

## Boundaries

- **4-tier proof & adjacent pages:** Showcase demonstrates *user-created output*, complementing the **4-tier proof ladder** (`Section -> Testimonials Wall -> Customer Story -> Case Study` in `testimonials.md` and `case-study.md`). Keep single-studio/individual work in `portfolio.md` and reusable starting artifacts in `template.md`.
- **No implied endorsement:** never convert scraped work, internal concepts, or unverified company logos into implied customer endorsements.

## Sections

- **Core:** showcase purpose and eligibility; discoverable collection of work; clear creator attribution; valid item destination or detail view.
- **Common:** category/format `tabs` or filters, featured selections, product/feature context tags, related examples, product CTA.
- **Conditional:** community submission path (`task-input` or `modal`), moderation/curation rules, creator `author-bio`, template reuse link, `social-share`, takedown/report action.

## Product Adaptation

- **Design, AI & Creator tools:** highlight prompt/workflow or format metadata cleanly, distinguish community outputs from official templates, and link directly to live preview or cloneable templates when permitted.
- **Developer & no-code platforms:** group community apps/plugins by stack or use case and link to repositories or live demos.

## States, Accessibility & Compliance

- **States & `carousel` / `masonry` discipline:** handle empty filter results, moderation pending/removed items, and broken external links gracefully (`aria-live` result counts); avoid `carousel` when it hides attributable creator proof or gallery items (prefer `grid` or accessible `masonry` with logical keyboard DOM order, SC `2.4.11`, `2.5.8`, and `2.5.7` single-pointer controls).
- **Third-party embed deleted-post fallback:** cache approved static metadata (title, creator attribution, date, permitted thumbnail) or hide removed entries so deleted social/external embeds never render broken frames.
- **Compliance & Truthfulness:** enforce creator consent, media rights, and removal workflows; disclose AI-generated showcase items (EU AI Act Art. 50); honor FTC 16 CFR Parts 465 & 255 regarding sponsored/paid community showcases.

## Structured Data & Indexing

- **Indexing:** index (`index, follow`) the main showcase and curated category hubs; apply canonical tags or `noindex` on thin multi-facet filter/sort query URLs.
- **Schema & Visible DOM:** render work titles, creator credits, and descriptions in initial HTML for search and AI/GEO discovery; emit `CollectionPage` with `CreativeWork` / `ImageGallery` items and `author` / `creator` attribution.

## Components & Verification

- **Bricks:** `accordion`, `author-bio`, `card`, `carousel` (secondary item media only), `cta-section`, `grid`, `masonry`, `modal`, `social-share`, `tabs`, `task-input`.
- **Verify:** test creator consent, attribution links, media rights, deleted-embed fallbacks, moderation/removal flows, keyboard order on `masonry`, filter `aria-live`, responsive crops, and metadata.
