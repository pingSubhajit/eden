# Careers Pages

## Shared Responsibility

Careers pages let candidates evaluate the employer, working model, and open roles truthfully, while job detail pages enable understanding and applying for one real open position. They must never fabricate culture claims, benefits, compensation bands, remote flexibility, or hiring timelines.

## Modes

- **Careers Hub (`careers`):** presents verified employer proposition, working model, hiring process, confirmed benefits, accommodations notice, and filterable open roles.
- **Job Detail (`job-detail`):** states live role status, responsibilities, qualifications, location/remote policy, employment type, pay-transparency disclosures, AI-screening notice where used, and working application path.

## Boundaries

- **About (`about`):** owns company mission, leadership, and general brand story; Careers owns hiring, culture evidence, and active roles.
- **Legal Policy (`legal-policy`) & Privacy Center (`privacy-center`):** own candidate privacy notices and EEO/data-retention terms.

## Sections

- **Core:** verified open roles or single-role specification, location/employment type, compensation/pay-transparency band where supplied or required, functioning application flow.
- **Common:** working model (remote/hybrid/onsite), hiring stages, verified benefits, accessibility/accommodations contact, candidate privacy & AI-screening disclosures.
- **Conditional:** department/location filters, team testimonials (real employees only), onboarding FAQ, ATS embed or custom intake endpoint.

## Product Adaptation

- **Startups & Lean Teams:** show real current roles (and an honest "no open roles right now" empty state rather than evergreen fake listings).
- **Enterprise & Multi-Region Employers:** synchronize live ATS feeds, surface jurisdiction-specific salary/benefits disclosures, and route accommodations cleanly.

## States, Accessibility & Compliance

- Include **jurisdictional pay-transparency disclosures** complying with laws such as the **EU Pay Transparency Directive (Directive (EU) 2023/970, applicable June 7, 2026)** (salary range, bonus/equity eligibility, benefits summary) and **EU AI Act Annex III recruitment AI transparency disclosures** (clearly disclose if automated/AI screening, ranking, or evaluation is used, with human-review and accommodation paths).
- **Strict closed-role retirement:** return HTTP `404` or `410` for retired/deleted job URLs—or if retained briefly as an archival notice, mark it explicitly closed, remove apply CTAs, and strip `JobPosting` schema immediately so candidates never apply to dead roles.
- Ensure keyboard-accessible filters, file-upload validation/errors, explicit consent checkboxes, and `>=24x24px` targets.

## Structured Data & Indexing

- Render complete job descriptions, qualifications, location, and pay disclosures in **initial HTML** rather than opaque ATS-only iframes so candidates, assistive tech, and search crawlers can access every role reliably; apply clean canonical URLs (`index, follow`) on `careers` and active `job-detail` pages, and never index closed/filled `job-detail` stubs (`404`/`410` or `noindex`).
- Emit `JobPosting` JSON-LD on active `job-detail` pages only, including mandatory `validThrough`, `datePosted`, `employmentType`, `jobLocation` / `applicantLocationRequirements`, `hiringOrganization`, and `baseSalary` matching visible DOM copy verbatim.

## Components & Verification

- **Bricks:** `card`, `cta-section`, `faq-section`, `footer`, `grid`, `hero`, `howto-section`, `list`, `tabs`, `task-input`, `testimonials`, `trust-signals`
- **Verify:** ATS/role freshness, initial-HTML job rendering, EU 2023/970 pay-transparency & EU AI Act Annex III disclosures, strict `404`/`410` closed-role retirement, `JobPosting` + `validThrough` DOM parity, upload/consent/confirmation states, accommodations path, and localization.
