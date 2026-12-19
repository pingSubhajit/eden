# Legal Policy Page

## Responsibility

A Legal Policy page (`legal-policy`) renders one approved binding agreement or statutory notice (`Terms`, `Privacy`, `Cookie`, `AUP`, `Refund`, `Shipping`, or linked `Accessibility Statement` for EAA / WCAG 2.2 compliance) on separate routes backed by approved source documents, with stable URL identity, effective dates, readable hierarchy, and cross-surface footer access. Pagina structures and presents approved legal text; it never invents legal obligations, substitutes for counsel, or fabricates unverified compliance claims.

## Boundaries

- **Disclosure (`disclosure`):** owns affiliate, sponsorship, endorsement, and non-binding AI-transparency statements.
- **Trust & Security (`trust-center`, `privacy-center`, `subprocessor-list`, `data-processing`):** own operational evidence, DSAR workflows, and live subprocessor feeds linked from Privacy/Terms.

## Sections

- **Core:** policy title, legal entity/operator identity, effective and last-updated dates, complete approved clauses, legal/privacy contact path.
- **Common:** table of contents, jurisdiction/scope summary, material-change notice, cross-links to sibling policies and Accessibility Statement.
- **Conditional:** AI-product disclosures (prompt retention, model-training opt-out, output non-advice disclaimer, named LLM subprocessors, biometric/sensitive notices), EU B2C distance-contract electronic withdrawal notice/confirmation (Directive (EU) 2023/2673, applicable June 19, 2026), cookie/consent preference trigger, regional addenda (GDPR/UK/CPRA/US states), printable copy, version archive.

## Product Adaptation

- **MVP-to-Enterprise Maturity:** early-stage MVPs publish concise, truthful Terms/Privacy/Cookie/Refund policies matching actual data flows without inventing enterprise DPAs or certifications; mature B2B/SaaS add regional schedules, DPA links, and version diffs.
- **AI-Enabled Products:** explicitly state prompt/output retention, training opt-out, non-advice disclaimers (medical/legal/financial), named LLM subprocessors, and biometric/sensitive-data rules.
- **Ecommerce & B2C Distance Contracts:** foreground clear `Refund`, `Shipping`, cancellation, and statutory warranty terms, plus an accessible electronic withdrawal confirmation/notice for EU B2C distance contracts under Directive (EU) 2023/2673 (applicable June 19, 2026).

## States, Accessibility & Compliance

- Enforce symmetric privacy/cookie consent (`Accept` / `Reject` parity, zero dark-pattern nudges) and honor Global Privacy Control (`Sec-GPC: 1` / `navigator.globalPrivacyControl`) signals for GDPR/CPRA/US state privacy compliance.
- Include EAA / WCAG 2.2 Accessibility Statement disclosures and feedback contact; ensure print-friendly layout, semantic headings, anchor `scroll-margin-top`, and readable line length.
- Flag any unapproved placeholder or AI-drafted legal prose for mandatory human legal review.

## Structured Data & Indexing

- Stable self-referencing canonical URLs (`index, follow` for current policies; `noindex` on superseded historical snapshots) so users and crawlers locate official terms.
- Emit `WebPage` + `BreadcrumbList` JSON-LD with `datePublished` and `dateModified` matching visible DOM effective dates.

## Components & Verification

- **Bricks:** `breadcrumb`, `footer`, `navigation-menu`, `table-of-contents`.
- **Verify:** approved legal text provenance, Accessibility Statement link, AI-disclosure and EU CRD 2023/2673 withdrawal notice completeness when applicable, GPC & consent-symmetry handling, accurate dates, working TOC anchors, print layout, localization review, and exclusion of `disclosure` content.
