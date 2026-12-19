# Trust, Security, And Compliance Pages

## Shared Responsibility

This family helps prospects, customers, auditors, and procurement teams verify how a product handles security, privacy, compliance, subprocessors, and data processing using approved evidence and live operational facts. It must never fabricate controls, unverified SOC 2 / ISO certifications, legal positions, or security guarantees.

## Modes

- **Trust Center (`trust-center`):** routes reviewers to current security, privacy, compliance, availability, and procurement-evidence hubs.
- **Security (`security`):** details architecture, encryption/access controls, shared-responsibility boundaries, and RFC 9116 vulnerability disclosure (`/.well-known/security.txt` with mandatory `Contact`, `Expires`, and `Encryption` fields).
- **Compliance (`compliance`):** states applicable frameworks, exact certification status, audit scope, dates, and NDA-gated procurement-pack requests.
- **Privacy Center (`privacy-center`):** summarizes data practices, user privacy rights, GPC/consent controls, and verified DSAR intake.
- **Subprocessor List (`subprocessor-list`):** lists active subprocessors, processing purpose, region/location, and RSS/email change-notification subscriptions.
- **Data Processing (`data-processing`):** documents DPA access, data residency, retention, deletion timelines, transfer mechanisms, and customer controls.

## Boundaries

- **Legal Policy (`legal-policy`):** owns binding Terms, Privacy Policy, Cookie Policy, and AUP; this family links to them without duplicating full contract text.
- **Product Capability (`feature-detail`) & Status (`status`):** own product marketing features and live incident telemetry.

## Sections

- **Core:** mode purpose, verified controls/facts with scope and effective dates, authoritative escalation or evidence-request path.
- **Common:** shared-responsibility summary, cross-mode navigation, `security.txt` / DSAR / DPA links, last-reviewed timestamp.
- **Conditional:** gated procurement-pack request form, subprocessor change-notification RSS/email signup, compliance scope comparison table, FAQ.

## Product Adaptation

- **Early-Stage / SaaS:** state actual implemented controls (TLS, encryption at rest, RBAC, backups) honestly; never imply SOC 2 Type II, ISO 27001, or HIPAA compliance unless audited and active.
- **Enterprise B2B:** connect Compliance, Subprocessor List, and Data Processing cleanly with identity-verified NDA gating for pen-test/audit PDFs.

## States, Accessibility & Compliance

- Protect confidential audit reports and pen-tests behind authenticated/NDA-gated procurement workflows; never expose private artifacts in public bundles or unauthenticated URLs.
- Require identity verification and disclose statutory DSAR timelines (**GDPR: 1 month**; **CPRA: 45 calendar days**) on privacy-rights intake; provide real RSS/email notification delivery on `subprocessor-list` with clear advance-notice windows.
- Maintain semantic tables (`<th scope>`), accessible `task-input` forms, keyboard navigation, and `>=24x24px` interactive targets.

## Structured Data & Indexing

- Keep public overview pages (`trust-center`, `security`, `compliance`, `privacy-center`, `subprocessor-list`, `data-processing`) cleanly canonical (`index, follow`); apply `noindex, nofollow` to gated NDA download portals and DSAR confirmation screens.
- Render `subprocessor-list` tables (entity, purpose, region, effective date) in initial HTML for auditability, search, and AI/GEO parsing; emit `WebPage` + `BreadcrumbList` JSON-LD with accurate `dateModified` matching verified review timestamps.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `comparison-table`, `cta-section`, `faq-section`, `footer`, `grid`, `list`, `modal`, `navigation-menu`, `newsletter-signup`, `table-of-contents`, `task-input`, `trust-signals`.
- **Avoid:** `carousel`.
- **Verify:** zero fabricated certifications/scope, RFC 9116 `/.well-known/security.txt` (`Contact`, `Expires`, `Encryption`), gated procurement pack access control, DSAR verification and GDPR/CPRA SLA disclosure, initial-HTML `subprocessor-list` tables with live RSS/email alerts, effective dates, and legal/security sign-off.
