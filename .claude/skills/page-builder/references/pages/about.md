# About Page

## Responsibility

An About page (`about`) establishes who operates the product or publication, why it exists, what value readers or buyers gain (WIIFM), why its claims deserve trust, and how accountability is handled. Separate brand narrative and reader value from editorial or data-site transparency ("nerd box": ownership, funding, independence, methodology, and corrections path).

## Boundaries

- **Author Profile (`author-page`):** owns individual writer/creator bios and bylines; About links to people rather than replacing personal profiles.
- **Disclosure (`disclosure`):** owns full commercial, affiliate, sponsorship, and AI-involvement policies; About summarizes funding and links there.
- **Careers (`careers`) / Press (`press-hub`) / Contact (`contact`):** own open roles, media kits, and routed inquiries.

## Sections

- **Core:** operator identity, reader/customer value narrative (WIIFM), operating model, editorial/product credibility, accountability contact.
- **Common:** founder or team attribution, transparency "nerd box" (funding, ownership, editorial independence, methodology), corrections policy, policy links.
- **Conditional:** verified milestones, governance/advisory roster, press highlights, data-sourcing standards, careers entry.

## Product Adaptation

- **SaaS & Apps:** lead with customer problem, product mission, team accountability, and verifiable trust evidence; solo founders must not invent a plural "we" team voice.
- **Publications & Research/Data Sites:** foreground the transparency "nerd box" (funding sources, editorial independence, review methodology, and correction workflow).
- **Ecommerce & Services:** emphasize sourcing, fulfillment/service standards, leadership accountability, and physical/legal identity.

## States, Accessibility & Compliance

- Use confirmed names, roles, metrics, ownership, and funding; prohibit fabricated origin stories, stock-photo fake teams, or unverified awards.
- Maintain clear heading hierarchy (`h1` to `h3`), readable contrast, `>=24x24px` interactive targets, and descriptive alt text for team or facility photos.
- Provide an accessible corrections or conflict-reporting path and ensure localized entity names, addresses, and registrations match the target market.

## Structured Data & Indexing

- Indexable canonical entry (`index, follow`) with concise meta description summarizing operator identity and purpose.
- Emit `AboutPage` JSON-LD linked via `mainEntity` to `Organization` (or `Person` for solo operators), including verified `sameAs` profiles and `publishingPrinciples` or `correctionsPolicy` where applicable.
- Keep all schema properties consistent with visible DOM facts.

## Components & Verification

- **Bricks:** `author-bio`, `cta-section`, `footer`, `list`, `testimonials`, `trust-signals`
- **Avoid:** `carousel` (avoid hiding accountability facts)
- **Verify:** separation of narrative vs. transparency box, factual attribution, no invented team voice, valid `AboutPage` + `Organization` JSON-LD, policy/people links, localization, mobile reading order, and WCAG 2.2 baseline.
