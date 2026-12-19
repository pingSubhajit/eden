# Roadmap Page

## Responsibility

A public Roadmap page (`roadmap`) communicates approved future product direction and stage within the `Feedback -> Roadmap -> Changelog` loop without exposing confidential plans or turning exploration into contractual delivery promises. Never treat stages (`Planned`, `In Progress`, `Shipped`, `Not Planned`) as fixed calendar delivery commitments.

## Boundaries

- **Feedback (`feedback`):** owns raw feature-request intake, duplicate checking, and demand signals; Roadmap links there rather than acting as an unmoderated inbox.
- **Changelog (`changelog-index`):** owns shipped release history; `Shipped` roadmap items must link to their shipped Changelog entries.
- **Contact (`contact`) & Security (`security`):** own urgent support, billing disputes, bug emergencies, and vulnerability reports—never route incidents into Roadmap or Feedback.

## Sections

- **Core:** scope and expectation disclaimer (no calendar-date guarantees), standardized status columns (`Planned`, `In Progress`, `Shipped`, `Not Planned`), approved roadmap items, update ownership/last-reviewed date.
- **Common:** links to `feedback` intake (with deduplication prompt) and `changelog-index`, product-area tags, plain-language problem summaries.
- **Conditional:** area/status filters, item detail modal/drawer, voting or subscriber alerts (only with live persistence/identity).

## Product Adaptation

- **SaaS & Developer Tools:** organize by product surface or workflow using approved roadmap data; keep lightweight unless live voting, deduplication, and notifications are explicitly backed.
- **Open Source & Community Products:** link public milestones to repository issues or discussions while preserving non-binding stage language.

## States, Accessibility & Compliance

- Exclude `internal`, `confidential`, or unapproved Contextus items; enforce `Not Planned` closures cleanly instead of leaving stale items indefinitely `In Progress`.
- Use semantic lists/headings inside columns, keyboard-accessible tabs/filters and modals (`Esc` + focus return), non-color status badges, and `>=24x24px` interactive targets (WCAG `2.5.8`).
- Route new user requests through deduplication search in `feedback` before creating duplicate roadmap items.

## Structured Data & Indexing

- Clean canonical URL with `index, follow` for durable public roadmaps (or `noindex` if customer-portal gated); avoid `Event` or product-offer schema that implies binding release dates.
- Use `WebPage` / `CollectionPage` JSON-LD with accurate `dateModified` matching visible review dates.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `cta-section`, `footer`, `grid`, `list`, `modal`, `tabs`.
- **Verify:** no calendar-date promises, valid `Planned`/`In Progress`/`Shipped`/`Not Planned` transitions, confidential exclusion, deduplicated Feedback routing, Roadmap-to-Changelog links, stale-item hygiene, and mobile column stacking.
