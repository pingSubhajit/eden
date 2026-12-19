# Disclosure Page

## Responsibility

A Disclosure page (`disclosure`) states material commercial relationships, affiliate or sponsorship incentives, editorial independence rules, evaluation/scoring methodology, funding sources, and AI-involvement limitations in plain language where readers, buyers, or regulators require transparency.

## Boundaries

- **Legal Policy (`legal-policy`):** owns binding legal contracts (`Terms`, `Privacy`, `Cookie`, `AUP`, `Refund`, `Shipping`); Disclosure owns commercial, editorial, endorsement, and AI transparency statements rather than contract terms.
- **About (`about`):** presents high-level brand identity and a summary "nerd box", linking here for full disclosure rules.
- **Contextual Dual-Layer Placement Rule:** a standalone `/disclosure` page alone does not satisfy FTC 16 CFR Parts 255 & 465, UK ASA/CMA, or EU AI Act Art. 50. Whenever affiliate links, paid placements, gifted reviews, or AI-generated outputs appear on other pages, clear inline disclosure must also appear immediately adjacent to the affected claim, link, or asset.

## Sections

- **Core:** statement identity and scope, plain-language disclosure of material connections/methodology/AI involvement, effective/updated date, operator contact path.
- **Common:** table of contents, breadcrumb, scope exclusions (what editorial scoring or testing does not cover), corrections or conflict-reporting path.
- **Conditional:** regional regulatory notices, partner/sponsor summary, material-update archive, disclosure FAQ.

## Product Adaptation

- **Publications, Review & Affiliate Sites:** detail affiliate commission rules, gifted-product handling, editorial firewall, testing methodology, and ban on fabricated/AI reviews (FTC 16 CFR Part 465).
- **AI Products & Content Platforms:** disclose where outputs are AI-generated or synthetic (EU AI Act Art. 50), training/evaluation boundaries, and human-review limits.
- **SaaS & Marketplaces:** disclose referral/partner incentives, sponsored directory placements, and ranking criteria.

## States, Accessibility & Compliance

- Render core disclosures visibly in plain language without hiding material terms inside collapsed accordions, tooltips, or deceptive fine print; omit `carousel`.
- Maintain clear heading hierarchy, contrast, keyboard-navigable TOC links, and `scroll-margin-top` for sticky headers (WCAG `2.4.11`).
- Never fabricate editorial independence when commercial relationships exist.

## Structured Data & Indexing

- Clean canonical URL with `index, follow` so regulators, partners, and readers can inspect and cite the authoritative disclosure page.
- Emit `WebPage` JSON-LD with `datePublished`, `dateModified`, and `BreadcrumbList` aligned with visible DOM dates.

## Components & Verification

- **Bricks:** `announcement-banner`, `breadcrumb`, `faq-section`, `footer`, `navigation-menu`, `table-of-contents`
- **Avoid:** `carousel`
- **Verify:** plain-language visibility without hidden toggles, inline contextual disclosures present on affected commercial/AI pages, accurate effective dates, conflict-reporting link, legal review sign-off, and canonical alignment.
