# Learning Catalog Pages

## Shared Responsibility

Learning Catalog pages help prospective learners discover, compare, and enroll in structured courses. Curriculum scope, prerequisites, instructor credentials, pricing, and credential types must match live course offerings without fabricated learner outcomes.

## Modes

- **Course catalog (`course-catalog`):** support discovery by subject, skill level, format, duration, instructor, price, and enrollment availability with helpful empty/zero-match states.
- **Course detail (`course-detail`):** present learning outcomes, target audience, prerequisites, syllabus/curriculum, instructor credentials, format/access window, price, credential type, and enrollment path.

## Boundaries

- **Learning Workspace (`learning-workspace.md`):** owns post-enrollment `learning-dashboard`, `lesson`, `assessment`, and `certificate` delivery.
- **Commerce Checkout (`commerce-checkout.md`):** owns cart, checkout, payment authorization, and order confirmation; `course-detail` hands paid enrollment off to `commerce-checkout.md` rather than duplicating transaction contracts.
- **Documentation (`documentation.md`) & Resource (`resource.md`):** own task references and standalone assets rather than structured enrollment curricula.

## Sections

- **Core:** catalog discovery controls and course grid (`course-catalog`), or syllabus, learning outcomes, prerequisites, price, and enroll CTA (`course-detail`).
- **Common:** navigation menu, category sidebar, breadcrumbs, instructor attribution (`testimonials` / `trust-signals` when verified), and delivery/credential summary.
- **Conditional:** prerequisite callouts, cohort schedule tabs, course preview accordion, promotional `carousel` when reviewing multi-slide syllabus previews, and enrollment FAQ.

## Product Adaptation

- **Self-Paced Academy & Developer Certification:** emphasize hands-on lab previews, prerequisite clarity, estimated completion time, and recognized credential outcomes.
- **Cohort & Enterprise Training:** highlight live cohort windows, seat/team purchasing paths, syllabus depth, and instructor authority.

## States, Accessibility & Compliance

- Handle zero-match catalog filters, closed/waitlisted cohorts, prerequisite warnings, localized currency/tax clarity, and missing course thumbnails gracefully.
- Meet WCAG 2.2 AA: keyboard-operable filter controls and syllabus accordions, `aria-live="polite"` filter count announcements, non-obscured focus (`2.4.11`), and `>=24x24px` interactive targets (`2.5.8`).
- Enforce FTC 16 CFR Part 465 truthful review/testimonial rules: prohibit fabricated student counts, unverified career-outcome guarantees, or undisclosed paid endorsements.

## Structured Data & Indexing

- Emit `ItemList` on `course-catalog` and `Course` (plus `LearningResource` / `Offer` where real) on `course-detail`, noting explicitly that Google retired standalone **Course Info rich results in 2025–2026**—keep Schema.org accurate for semantic discovery without promising Google Course Info rich snippets.
- Index canonical `course-catalog` and `course-detail` pages (`index, follow`); apply `noindex, follow` to multi-facet filter combinations and internal sort/search query permutations.

## Components & Verification

- **Bricks:** `accordion`, `breadcrumb`, `card`, `carousel`, `cta-section`, `grid`, `list`, `navigation-menu`, `sidebar`, `tabs`, `task-input`, `testimonials`, `trust-signals`
- **Verify:** filter/level/price parity, prerequisite and syllabus completeness, instructor attribution, enrollment handoff to `commerce-checkout.md`, zero fabricated learner outcomes, keyboard navigation, canonical/`noindex` filter rules, and `Course`/`ItemList` schema parity.
