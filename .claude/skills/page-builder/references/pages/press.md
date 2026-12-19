# Press And Media Pages

## Shared Responsibility

Press pages serve journalists, analysts, partners, and visitors needing attributable company facts, approved brand assets, official announcements, or third-party coverage without presenting paid placements as independent journalism.

## Modes

- **Press Hub (`press-hub`):** current verified company boilerplate, leadership facts, press contact, recent releases, and routes to media kit and coverage.
- **Media Kit (`media-kit`):** downloadable official marks (`logo` brick), product screenshots, executive portraits, asset usage rights, trademark rules, formats, and freshness dates.
- **Press Coverage (`press-coverage`):** curated attributable third-party mentions with publication name, date, and clear disclosure if any mention is sponsored.
- **Press Release (`press-release`):** single dated announcement with authoritative source identity, factual claims, media contact, related assets, and archival clarity.

## Boundaries

- **About (`about`):** owns brand narrative and editorial/data-site transparency; Press owns media-facing assets and announcements.
- **Disclosure (`disclosure`) & Legal Policy (`legal-policy`):** own sponsorship/paid-placement rules and trademark/media privacy terms—link directly to both.

## Sections

- **Core:** press/media contact, verified company facts or release body, asset usage rights/attribution rules, publication or effective date.
- **Common:** downloadable asset blocks (`logo` variants, screenshots), press release archive, coverage links, cross-links to `disclosure` and `legal-policy`.
- **Conditional:** executive bios, boilerplate copy-to-clipboard button, social share, archival/correction notice on older releases.

## Product Adaptation

- **SaaS & Tech:** provide SVG/PNG logo packs (light/dark/monochrome), high-res UI screenshots, and concise product boilerplate.
- **Consumer Brands & Media:** include founder/spokesperson photography, packaging/event imagery, and regional PR contacts.

## States, Accessibility & Compliance

- State explicit asset usage rights, clear-space/color restrictions, and prohibited modifications alongside every download; verify file format, resolution, and non-broken download links.
- Distinguish earned editorial coverage from paid/sponsored placements per `disclosure.md` (FTC 16 CFR Part 255).
- Provide descriptive alt text for logos/portraits, keyboard-accessible copy/download buttons (`aria-live="polite"` copy confirmation), and `>=24x24px` targets.

## Structured Data & Indexing

- Clean canonical URLs (`index, follow`) across `press-hub`, `media-kit`, `press-coverage`, and each `press-release` (`noindex` only on raw binary asset wrappers if applicable).
- Align `Organization` (`logo`, `contactPoint`) on hub/kit pages and `NewsArticle` + `BreadcrumbList` JSON-LD on `press-release` pages with exact `headline`, `datePublished`, `dateModified`, and `publisher`.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `cta-section`, `footer`, `grid`, `hero`, `howto-section`, `list`, `logo`, `navigation-menu`, `social-share`, `table-of-contents`, `tabs`, `task-input`, `trust-signals`.
- **Verify:** `logo` brick presence on `press-hub`/`media-kit`, explicit asset usage rights, valid download binaries, `NewsArticle`/`Organization` schema parity, links to `disclosure` and `legal-policy`, quote approval, and fresh company metrics.
