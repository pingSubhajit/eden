# Changelog Pages

## Shared Responsibility

Changelog pages communicate verified shipped product changes in chronological order. They close the `Feedback -> Roadmap -> Changelog` loop without promising unshipped work, duplicating raw developer commit logs, or turning every patch into a marketing essay.

## Modes

- **Index (`changelog-index`):** scannable chronological stream filtered by date, `type` (`Feature`, `Improvement`, `Fix`, `Breaking`, `Security`), `tier`, or `plans`, with concise summaries, stable entry links, and pagination.
- **Entry (`changelog-entry`):** single shipped release detailing release date, affected users, plan/`tier` availability, limitations, migration or action steps, supporting media, and preserved amendment/correction dates.

## Boundaries

- **Roadmap (`roadmap`) & Feedback (`feedback`):** own future stages and user intake; Changelog records shipped releases only and links back to closed Roadmap/Feedback items.
- **Documentation (`docs-article`):** owns evergreen reference manuals; Changelog links to updated docs rather than duplicating full guides.

## Sections

- **Core:** chronological release entries, `type`/`tier`/`plans` taxonomy badges, release date, concrete change summary, amendment/correction notice when edited.
- **Common:** category/plan filters, detail permalinks, RSS/Atom feed link, links to Roadmap, Feedback, and related Documentation.
- **Conditional:** media/screenshots, migration instructions, API/SDK version tags, social share, release-notes digest signup.

## Product Adaptation

- **SaaS & Developer Platforms:** emphasize `type` (`Breaking`, `API`, `Security`), plan/`tier` eligibility, migration snippets, and deprecation timelines.
- **Consumer & Creator Apps:** emphasize clear user-facing workflows, before/after media, and platform availability (web, desktop, mobile).

## States, Accessibility & Compliance

- Never invent unshipped capabilities, backdate launches, or silently rewrite history—always preserve explicit amendment/correction dates on modified entries.
- Provide `aria-live="polite"` feedback when filters update the list, accessible `<time datetime="...">` tags, keyboard-operable filter tabs, and descriptive alt text on release screenshots.
- Exclude draft or `internal`/`confidential` releases at build/query time.

## Structured Data & Indexing

- Indexable canonical URLs (`index, follow`) for `changelog-index` (with clean pagination rel/canonical rules) and each `changelog-entry`, paired with a valid RSS/Atom feed.
- Emit `Article` / `TechArticle` (or `BlogPosting`) + `BreadcrumbList` JSON-LD on entry pages with accurate `datePublished` and `dateModified` matching visible DOM dates.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `cta-section`, `footer`, `list`, `social-share`, `tabs`
- **Verify:** real release-source parity, draft exclusion, `type`/`tier`/`plans` filter accuracy, preserved amendment dates, valid RSS/Atom XML, canonical pagination, Index-to-Entry links, and Roadmap/Feedback loop closure.
