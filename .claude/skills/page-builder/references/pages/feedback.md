# Feedback Page

## Responsibility

A Feedback page (`feedback`) collects product feature requests, workflow suggestions, and improvement votes through a structured, deduplicated intake flow connected to public planning (`Feedback -> Roadmap -> Changelog`). It is never a substitute for customer support, bug triage, or security reporting.

## Boundaries

- **Support / Contact (`contact`) & Security (`security`):** own account help, billing disputes, outages, urgent bug emergencies, security vulnerabilities, and legal complaints; display a prominent pre-submit boundary redirecting urgent issues out of Feedback.
- **Roadmap (`roadmap`):** displays approved future stages (`Planned`, `In Progress`, `Shipped`, `Not Planned`) without calendar-date commitments.
- **Changelog (`changelog-index`):** records shipped updates and closes the loop with requesters.
- **Disclosure (`disclosure`):** owns commercial, sponsorship, and AI-methodology transparency.

## Sections

- **Core:** intake scope and urgent-support boundary banner, duplicate-search / existing-request check before submit, minimal request form, submission confirmation/receipt, triage expectations (no calendar promises).
- **Common:** category/area selector, existing-request list with Roadmap-aligned status badges, links to `roadmap` and `changelog`.
- **Conditional:** upvote controls (only when backed by live identity/persistence), status/area filters, PII/sensitive-data warning, moderation FAQ.

## Product Adaptation

- **SaaS & Web Apps:** omit marketing `hero` clutter when users arrive to submit or vote; enforce real-time search-as-you-type deduplication against existing items before enabling final submission.
- **Developer Tools & APIs:** include surface/SDK tag, workflow impact field, and optional link to public issue trackers where used.

## States, Accessibility & Compliance

- Provide client/server validation, spam/rate limiting, duplicate-merge suggestions, loading/empty states, and error recovery without losing drafted text.
- Warn users not to paste credentials, API keys, or sensitive PII into public feedback boards; disclose moderation and privacy terms before submission.
- Maintain explicit form labels, `aria-live="polite"` search/submission feedback, keyboard-operable voting/filtering, and `>=24x24px` targets.

## Structured Data & Indexing

- Apply `noindex, follow` on uncurated user-submitted request portals or duplicate/filtered query URLs to prevent thin UGC spam indexing; keep a clean canonical `/feedback` URL if the landing hub itself is curated.
- Do not emit `FAQPage` or `Review` schema for user feature suggestions.

## Components & Verification

- **Bricks:** `announcement-banner`, `breadcrumb`, `cta-section`, `faq-section`, `footer`, `list`, `modal`, `tabs`, `task-input`
- **Avoid:** `hero`
- **Verify:** urgent-support/security deflection banner, deduplication search before create, no calendar-date promises, PII warning, persistence/abuse limits, receipt and error-retention states, and Roadmap/Changelog links.
