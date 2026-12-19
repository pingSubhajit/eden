# Enterprise Page

## Responsibility

An Enterprise page (`enterprise`) is a standalone commercial and risk-reduction decision page for large organizations evaluating procurement, security, governance, reliability, deployment, and custom commercial terms across all five buying-committee stakeholders (Executive Sponsor, IT/Admin, InfoSec/Compliance, Legal, and Procurement). It is not an inflated SMB homepage or a generic solution summary.

## Boundaries

- **Homepage (`homepage.md`):** routes mixed visitors; Enterprise serves Executive Sponsors (ROI/risk), IT/Admin (identity/deployment), InfoSec/Compliance (controls), Legal (MSA/DPA), and Procurement (commercial terms).
- **Pricing (`pricing.md`):** owns standard self-serve tiers and the Enterprise entry point.
- **Trust Center (`trust-security-compliance.md`):** owns complete certifications, controls, subprocessor lists, and policies; Enterprise summarizes procurement-relevant assurance and links to canonical Trust pages.
- **Solutions & Case Studies (`service-solution.md`, `case-study.md`):** own vertical/department packaging and detailed enterprise adoption narratives.

## Sections

- **Core:** enterprise value proposition and executive ROI context (Exec Sponsor); identity, governance, and deployment controls (IT/Admin: SSO/SAML, SCIM, RBAC, audit logs); InfoSec/Compliance assurance and reliability SLA; Legal and Procurement readiness; sales-assisted conversion path.
- **Common:** scale/volume readiness, integration and migration support, dedicated onboarding/customer success, attributable enterprise customer proof.
- **Conditional:** Legal MSA/DPA redlining options, Procurement PO/Net-30 invoicing and cloud marketplace private offers, compliance matrix, architecture overview, executive FAQ.

## Product Adaptation

- **SaaS & AI tools:** emphasize tenant/data isolation, zero-data-retention or model-training boundaries, SSO/SCIM, auditability, and regional data residency.
- **Developer & infrastructure products:** emphasize throughput SLAs, VPC/BYOK or self-hosted deployment, dedicated support tiers, and API governance.
- **Truthfulness constraint:** omit any deployment mode, certification, or SLA not verified in the project context; keep `planned`/`confidential` items unpublished.

## States, Accessibility & Compliance

- **States & WCAG 2.2:** handle sales/security-packet request forms with clear validation, loading, error, and confirmation states (`aria-live`); keep focus visible past sticky nav or modals (SC `2.4.11`), enforce `>=24x24px` targets (`2.5.8`), and honor `prefers-reduced-motion`.
- **Compliance & Truthfulness:** enforce symmetric `Accept`/`Reject` consent parity + GPC; verify every SSO/SCIM, SLA, and compliance claim against live project facts (FTC 16 CFR Part 465, UK ASA/CMA); avoid hiding security or customer proof inside auto-advancing carousels.

## Structured Data & Indexing

- **Indexing:** set canonical `index, follow` on `/enterprise` (or project route) with executive-focused title/description and social preview.
- **Visible DOM & Schema:** render SSO/SCIM, RBAC, SLA, and deployment details in initial HTML so procurement reviewers and AI/GEO crawlers parse them directly; emit `WebPage`, `SoftwareApplication`, and `Organization` `ContactPoint` JSON-LD.

## Components & Verification

- **Bricks:** `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `modal`, `tabs`, `testimonials`, `trust-signals`
- **Avoid:** `carousel` (avoid obscuring security or customer proof)
- **Verify:** all 5 buying-committee stakeholders addressed (Exec Sponsor, IT/Admin, InfoSec/Compliance, Legal MSA/DPA redlining, Procurement PO/Net-30/cloud marketplace private offers), verified certifications/SSO/SCIM/SLA/deployment claims, form consent, metadata, and mobile readability.
