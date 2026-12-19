# Publication And News Pages

## Shared Responsibility

Publication pages serve multi-section editorial outlets and news organizations, helping readers discover and assess timely reporting while preserving accountable bylines, publication and update timestamps, corrections, and source distinctions.

## Modes

- **Publication home (`publication-home`):** express current editorial priorities, lead stories, sections, formats, and subscription paths without turning into an uncurated card wall.
- **Publication topic (`publication-topic`):** maintain a coherent beat or subject archive with topical context, chronology, and related coverage.
- **News article (`news-article`):** present one reported story with headline, dek, byline, timestamps, body, primary evidence, visible corrections, and sharing or entitlement paths.
- **Live coverage (`live-coverage`):** append attributable, timestamped updates in reverse-chronological or explicit selectable order, distinguishing confirmed facts from developing reports and exposing live/concluded status.

## Boundaries

- **Brand/SaaS Blogs (`blog-index.md`, `article.md`):** own evergreen brand and educational content (`BlogPosting`) rather than breaking news reporting.
- **Author Profile (`author-profile.md`):** owns individual journalist/editor credentials and archives.
- **Press Room (`press.md`):** owns corporate announcements (`press-hub`, `press-release`) and `media-kit`, not independent editorial reporting.

## Sections

- **Core:** editorial masthead/section context, story or live-stream identity, accountable bylines, explicit timestamps (`datePublished`, `dateModified`), reported body or live entries.
- **Common:** visual lead media with rights/credit captions, topic/section navigation, inline corrections or editor notes, related coverage, subscription/newsletter path.
- **Conditional:** live status indicator and auto-update controls, key takeaways/timeline, source document links, paywall/entitlement gate, reader sharing.

**Shared source != shared string projection:** project distinct, accurate strings across home/topic card headlines, deks, `news-article` leads, and `live-coverage` key-update summaries from the canonical story record without introducing distortion or identical truncation.

## Product Adaptation

- **Breaking & Live Desks:** prioritize scannable timestamps with explicit time zones, clear "Last updated" markers, and explicit distinction between verified reporting and developing updates.
- **Subscription & Member Publications:** integrate metering or subscriber gates cleanly while keeping headline, summary, and correction transparency intact.

## States, Accessibility & Compliance

- Support active live updates, concluded live blogs, retracted/corrected articles, archived reporting, paywall/entitlement states, and missing-media fallbacks.
- For `live-coverage`, make live-update announcements polite and user-controllable (`aria-live="polite"` with pause/manual-refresh option) so screen readers and reading position are never hijacked; meet WCAG 2.2 target size and sticky-header focus rules.
- Never hide corrections, backdate reporting, strip archived reporting silently, or fabricate urgency/live badges on static content.

## Structured Data & Indexing

- Emit `NewsArticle` (`news-article`), `LiveBlogPosting` with `coverageStartTime`/`coverageEndTime` and `liveBlogUpdate` entries (`live-coverage`), or `CollectionPage` (`publication-home`, `publication-topic`).
- Preserve visible timestamps, bylines, and correction logs in initial HTML; manage paywall structured data (`isAccessibleForFree`, `hasPart`) truthfully without cloaking.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `article-content-layout`, `author-bio`, `card`, `grid`, `list`, `navigation-menu`, `newsletter-signup`, `post-collection`, `sidebar`, `social-share`, `table-of-contents`, `tabs`.
- **Verify:** timezone-explicit timestamps, bylines, visible corrections, source links, media captions/rights, paywall states, live-update ordering and pause controls, canonical identity, topic pagination, and `NewsArticle`/`LiveBlogPosting` validity.
