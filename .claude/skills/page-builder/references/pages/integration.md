# Integration, Plugin And Connector Pages

## Shared Responsibility

Integration pages explain how the product works with another product, host platform, or external data source. Integration is the umbrella; a plugin installs into a host environment, while a connector emphasizes credentialed authentication and structured data exchange.

## Modes

- **Integration index (`integration-index`):** organize ecosystem connections by category, connected product, capability, and real availability status (live, beta, planned, deprecated, partner-owned).
- **Integration detail (`integration-detail`):** explain a general product-to-product integration's prerequisites, authentication, setup, limitations, ownership, and removal.
- **Plugin detail (`plugin-detail`):** specify host application compatibility, host versions, install/update lifecycle, permissions, and host-side behavior.
- **Connector detail (`connector-detail`):** specify field mapping, sync direction (one-way or bidirectional), sync cadence/latency, conflict resolution, and rate limits.

## Boundaries

- **Product Interface (`product-interface.md`):** owns first-party access surfaces (`api`, `mcp`, `cli`, `browser-extension`) rather than partner-specific integrations.
- **Marketplace Directory (`marketplace-directory.md`):** owns multi-vendor open directory listings and third-party submission workflows.
- **Use Case (`use-case.md`):** owns broader cross-tool job workflows; integration pages own the technical contract and setup between systems.

## Sections

- **Core:** connected product/host identity and ownership status, supported use cases, prerequisites and permissions/scopes, authentication and setup steps, limitations and removal/revocation path.
- **Common:** category/search discovery (`integration-index`), data direction or host-compatibility matrix, error/troubleshooting notes, support/docs handoff.
- **Conditional:** beta/deprecation banner, field-mapping table (`connector-detail`), OAuth vs API-key setup tabs, partner attribution, FAQ, conversion CTA.

## Product Adaptation

- **SaaS & Data Platforms:** prioritize OAuth scope clarity, sync frequency, schema/field mapping, conflict behavior, and rate-limit expectations.
- **Developer & IDE/Host Ecosystems:** foreground exact host version ranges, package/manifest install steps, lifecycle hooks, and security sandbox boundaries.
- **Planned or Partner-Owned Entries:** label `planned`, `beta`, `deprecated`, or `partner-owned` explicitly; never present roadmap or partner-maintained items as first-party GA guarantees.

## States, Accessibility & Compliance

- Support zero-result index filtering, deprecated/sunset integration notices, expired OAuth or sync-error recovery guidance, and missing partner logos.
- Maintain WCAG 2.2 keyboard navigation across category filters, tabs, and mapping tables, with `aria-live="polite"` announcements for index filter counts.
- Disclose exact data access scopes, third-party data transfer boundaries, and partner support responsibility truthfully (no fabricated "official" or "verified" partner badges).

## Structured Data & Indexing

- Emit `CollectionPage` / `ItemList` on `integration-index` and `SoftwareApplication` (plus optional `HowTo` on detail pages where setup steps are real, noting that Google retired `HowTo` rich results in Sept 2023—valid Schema.org semantics only, no Google rich snippets).
- Index live integration pages (`index, follow`); prevent thin stub pages for `planned` integrations from polluting search by keeping them concise inside the index or applying `noindex` until substantive documentation exists.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `modal`, `navigation-menu`, `tabs`, `task-input`, `trust-signals`
- **Verify:** real availability/status labels, OAuth/credential scopes, setup and revoke flows, field-mapping and sync limits, host version compatibility, index-to-detail routing, filter accessibility, and metadata/schema alignment.
