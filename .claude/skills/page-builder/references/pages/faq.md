# FAQ Page

## Responsibility

A FAQ page (`faq`) provides a maintained destination for recurring, brand-verified questions that span the product, billing, account, or customer journey. It is distinct from a short `faq-section` embedded on commercial pages to resolve local objections.

## Boundaries

- **Community (`community-thread`):** owns multi-user Q&A threads with community answers and voting (`QAPage`); brand-authored FAQs must never use `QAPage` schema.
- **Documentation (`docs-article`) & Legal (`legal-policy`):** own deep technical guides and binding contract clauses; FAQ summarizes briefly and links to the canonical source.
- **Contact (`contact`):** owns direct human escalation when self-serve answers do not resolve an issue.

## Sections

- **Core:** real recurring questions, concise direct answers, logical topic grouping, escalation/contact path.
- **Common:** product capabilities, account & onboarding, billing & refunds, privacy/security summary, troubleshooting links.
- **Conditional:** anchor links, search/filter bar, audience tabs, related docs links, last-reviewed date/ownership.

## Product Adaptation

- **SaaS & Tools:** group by onboarding, plans/billing, integrations, data/security, and cancellation.
- **Ecommerce:** group by sizing/compatibility, shipping, returns, warranties, and payment methods.
- **Publications & Services:** group by membership/subscriptions, editorial methodology, engagement scope, and corrections.

## States, Accessibility & Compliance

- Source questions strictly from support tickets, sales objections, search logs, or confirmed user inputs; never fabricate SEO filler questions or alter legal/pricing meanings when summarizing.
- Render all questions and answers in initial HTML / visible DOM (never inject answers only after JS interaction); use accessible `<details>`/`<summary>` or `aria-expanded` buttons with full keyboard navigation and `>=24x24px` touch targets.
- Support deep-linking via URL fragments so shared `#question-id` links auto-expand and scroll cleanly below sticky headers (WCAG `2.4.11`).

## Structured Data & Indexing

- **Explicit `FAQPage` vs. `QAPage` boundary:** use `FAQPage` (`Question` -> single official `acceptedAnswer`) only for curated single-answer brand FAQs; reserve `QAPage` strictly for open user-generated Q&A forums.
- **May 2026 Rich Result Retirement:** Google fully discontinued `FAQPage` rich results in May 2026; retain clean `FAQPage` JSON-LD only when every item matches visible DOM copy verbatim for semantic clarity, without promising SERP rich snippets or AI citation lifts.
- Keep canonical `index, follow` and avoid splitting trivial one-liners into thin indexable subpages.

## Components & Verification

- **Bricks:** `accordion`, `cta-section`, `faq-section`, `footer`, `navigation-menu`, `tabs`, `task-input`
- **Verify:** real-source provenance, no legal/docs drift, initial-HTML DOM visibility, keyboard/fragment expansion, zero `QAPage` misuse, verbatim schema parity, search/filter empty state, and escalation link.
