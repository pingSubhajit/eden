# Portfolio Pages

## Shared Responsibility

Portfolio pages help visitors evaluate an individual creator's or studio's capabilities through selected work and attributable context. Presentation must clearly state the creator's specific role, collaborators, constraints, and whether a project was shipped or remained a concept.

## Modes

- **Portfolio index (`portfolio-index`):** introduce the practice and organize selected work by capability, sector, medium, or outcome.
- **Project detail (`portfolio-project`):** document one project's context, creator role, collaborators, process, artifacts, decisions, outcome, shipped vs concept status, and permitted media.
- **Profile or resume (`profile-resume`):** present identity, focus, chronological experience, selected credentials, availability, and a direct contact or hiring path—**explicitly avoid `masonry` and `carousel` on resumes** so recruiters, screen readers, and AI parsers read experience linearly without obscured items or erratic columns.

## Boundaries

- **Showcase & Case Studies (`showcase.md`, `case-study.md`):** Showcase curates multi-user community output around a product; Case Study documents a vendor's customer outcomes along the **4-tier proof ladder**; Portfolio presents one creator's or studio's own authored work.
- **Author Profile (`author-profile.md`):** route editorial byline archives to `author-profile.md`.

## Sections

- **Core:** practice/person identity and positioning; selected work or chronological experience; attributable role and outcome context; contact or hiring CTA.
- **Common:** discipline/sector filters, project `article-content-layout` walkthrough, `author-bio`, credentials `list`, `breadcrumb`, `social-share`.
- **Conditional:** client `testimonials` (with explicit approval), downloadable resume link, availability status indicator, secondary media gallery.

## Product Adaptation

- **Individual designers/engineers:** emphasize personal contribution vs team scope, design/technical trade-offs, and direct resume/contact clarity.
- **Studios/agencies:** emphasize client sector, engagement scope, team capabilities, and verified shipped outcomes.

## States, Accessibility & Compliance

- **Media, Embeds & `carousel` discipline:** avoid `carousel` when it hides attributable project proof, credits, or key artifacts (and never use `carousel` or `masonry` on `profile-resume`); maintain static permitted screenshots/descriptions as fallback when external live-site embeds or social posts go offline.
- **WCAG 2.2 & Truthfulness:** keep focus unobstructed (SC `2.4.11`), `>=24x24px` targets (`2.5.8`), `prefers-reduced-motion`, and descriptive `alt` text; uphold FTC 16 CFR Parts 465 & 255 truthfulness by never exaggerating roles, fabricating metrics, or publishing NDA-restricted client work without permission.

## Structured Data & Indexing

- **Indexing:** set canonical `index, follow` on public portfolio index, project pages, and resume (`noindex` confidential/password-gated client work).
- **Schema & Visible DOM:** render roles, dates, skills, and project outcomes in initial HTML for search, ATS, and AI/GEO parsing; emit `CollectionPage` (`portfolio-index`), `CreativeWork` / `Article` (`portfolio-project`), and `Person` / `ProfilePage` (`profile-resume`) with `BreadcrumbList`.

## Components & Verification

- **Bricks:** `article-content-layout`, `author-bio`, `breadcrumb`, `card`, `carousel`, `cta-section`, `grid`, `hero`, `list`, `masonry`, `social-share`, `tabs`, `testimonials`, `trust-signals`.
- **Avoid:** `carousel`, `masonry` (on profile-resume).
- **Verify:** role/collaborator accuracy, client permissions, shipped vs concept labeling, deleted-embed fallbacks, linear resume readability without `masonry`/`carousel`, downloadable CV freshness, and accessibility.
