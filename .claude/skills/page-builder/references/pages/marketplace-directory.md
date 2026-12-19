# Marketplace And Directory Pages

## Shared Responsibility

Marketplace and directory pages help users discover, compare, evaluate, and act on third-party or multi-provider listings. They must clearly separate platform assertions, provider-supplied facts, user reviews, paid placement, and transactional responsibility.

## Modes

- **`marketplace-home`:** Orient buyers and providers across top categories, supply/demand CTAs, marketplace trust model, and live featured inventory.
- **`directory-index`:** Provide systematic taxonomy-driven discovery across categories, locations, integrations, or attributes with facet filters, sorting, and empty-market handling.
- **`listing-detail` (transactional marketplace variant):** Present one third-party offer, provider identity, live availability/pricing, terms, verified reviews, and checkout or booking handoff.
- **`listing-detail` (informational directory variant):** Present one listed entity, attributable attributes, freshness timestamp, claimed ownership status, and external outbound or inquiry routing.
- **`listing-submission`:** Collect a new or claimed listing with eligibility rules, verification evidence, moderation timeline, fee disclosure, and update ownership.

## Boundaries

- Use `commerce.md` and `commerce-checkout.md` when the site itself is the merchant-of-record owning SKU checkout.
- Use Marketplace modes when multiple sellers transact through or alongside the platform; use Directory modes when the site routes or informs without implying verification, live stock, or platform endorsement that does not exist.

## Sections

- **Core:** Search/filter task input, category taxonomy navigation, and listing result grid/list (`marketplace-home`, `directory-index`); attributable entity header, evidence, and primary action (`listing-detail`, transactional or informational variant); structured submission workflow (`listing-submission`).
- **Common:** Breadcrumbs, sidebar facets, trust/verification badges, provider profile summary, reviews/ratings, and disclosure notices.
- **Conditional:** Geographic map/list toggle, sponsored slot indicators, claim-this-listing trigger, abuse report modal, and submission status FAQ.

## Product Adaptation

- **Marketplace:** Prioritize price/availability freshness, seller ratings, escrow or dispute policies, and transaction handoff clarity.
- **Directory & Ecosystem:** Prioritize taxonomy completeness, last-verified dates, outbound attribution, duplicate suppression, and claim/edit workflows.

## States, Accessibility & Compliance

- Handle empty markets, zero-result facet combinations, stale/unclaimed listings, duplicate detection, moderation pending/rejected states, and provider permission boundaries.
- Enforce **FTC 16 CFR Part 465** (and Part 255) compliance: visibly label all `Sponsored` or `Promoted` placements and paid ranking boosts near the listing, preserve truthful un-suppressed reviews, and disclose material connections.
- Meet WCAG 2.2 AA: keyboard-operable filter drawers, `aria-live` result count updates, accessible pagination, and `>=24x24px` touch targets (`2.5.8`).

## Structured Data & Indexing

- Emit `CollectionPage` + `ItemList` on canonical `marketplace-home` and `directory-index` pages, and `Product` / `SoftwareApplication` (plus `LocalBusiness` / `Organization` when appropriate) with `AggregateRating` on eligible `listing-detail` pages (transactional or informational variant).
- Apply `noindex` and clean canonical URLs to parameterized facet combinations, sort orders, search queries, and `listing-submission` pages to avoid crawl bloat.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `carousel`, `cta-section`, `faq-section`, `grid`, `howto-section`, `list`, `modal`, `navigation-menu`, `sidebar`, `tabs`, `task-input`, `testimonials`, `trust-signals`.
- **Avoid:** `carousel` (on listing-submission).
- **Verify:** Sponsored-ranking disclosure visibility, marketplace vs directory trust claims, facet canonical/`noindex` rules, duplicate/stale listing handling, claim verification, abuse reporting, and mobile filter usability.
