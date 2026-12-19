# Author Profile Page

## Responsibility

An Author Profile page (`author-page`) centers on one real human contributor or accountable organizational publisher to establish identity, verifiable domain expertise, attributable work, and verification context across brand blogs, creator sites, and news publications.

## Boundaries

- **Inline Byline & `author-bio` component:** article and publication templates project a concise summary linked to the full Author Profile URL; maintain one canonical author record rather than hand-copying biographies per article.
- **About (`about.md`):** owns company/site identity, team directory, and organizational transparency; Author Profile owns one contributor's credentials and archive.
- **Community & Portfolio (`community.md`, `portfolio.md`):** own forum `member-profile` or personal `profile-resume` sites rather than editorial authorship.
- **No fabricated or AI personas:** represent real accountable humans or explicitly labeled organizational entities; never invent fictional credentials or present an AI model as a `Person`. When contributors depart, preserve historical bylines transparently rather than silently reassigning past articles.

## Sections

- **Core:** contributor name, role/affiliation, biographical expertise and verifiable credentials, attributable article archive (`post-collection`).
- **Common:** portrait/avatar (with initials fallback), breadcrumbs, topical expertise areas, official external profile links (`sameAs`).
- **Conditional:** editorial/conflict-of-interest disclosures, featured or cornerstone articles, co-author/reviewer distinction, newsletter or official contact path, archive pagination.

**Shared source != shared string projection:** derive the short inline byline, the `author-bio` card summary, and the full Author Profile credential narrative from one canonical contributor record without repeating the exact same string everywhere.

## Product Adaptation

- **News & YMYL / Regulated Domains:** foreground editorial role, beat, professional credentials, reviewer distinctions, and correction/contact accountability.
- **SaaS & Engineering Blogs:** highlight technical role, area of ownership, open-source or speaking links (`sameAs`), and technical series.
- **Creator Sites:** emphasize personal voice, flagship essays, and subscription continuity.

## States, Accessibility & Compliance

- Handle zero-article (newly onboarded contributor), single-article, paginated large-archive, missing-avatar, and former-contributor status states cleanly.
- Maintain WCAG 2.2 keyboard navigation, descriptive alt text for portraits, `>=24x24px` pagination targets, and visible focus states; avoid carousels that hide article archives.
- Verify every credential, affiliation, and external `sameAs` link against real records (FTC/ASA truthfulness; EU AI Act transparency if AI tools assisted editorial workflows).

## Structured Data & Indexing

- Emit `ProfilePage` with `mainEntity` typed as `Person` (for real humans) or `Organization` (for institutional desks), populated with verified `name`, `jobTitle`, `url`, `image`, and `sameAs` links.
- Index active contributor profiles (`index, follow`) with clean paginated canonicals; apply `noindex, follow` only if an internal stub has zero published works and zero substantive bio.

## Components & Verification

- **Bricks:** `author-bio`, `breadcrumb`, `card`, `cta-section`, `newsletter-signup`, `post-collection`, `social-share`, `trust-signals`
- **Avoid:** `carousel`
- **Verify:** name/role consistency across byline, bio card, and profile page, shared-source projection without duplicate copy, historical byline preservation, valid `ProfilePage` + `Person`/`Organization` + `sameAs` JSON-LD, missing-avatar fallback, pagination, and canonical URLs.
