# Page Quality Gates

## Product And Content

- The page has one clear job and a recognizable primary path.
- Claims, prices, dates, evidence, legal text, and capabilities come from reliable project sources.
- The page answers the target audience's real decision or task without generic filler.
- Optional sections exist because content and user needs justify them.

## Structure And Composition

- Information hierarchy follows the user's recognition, evaluation, action, and verification needs.
- Sections remain visually distinct without becoming a stack of decorative cards.
- Existing components and design tokens are reused where appropriate.
- Visible sections and technical component boundaries are chosen independently.

## Interaction And States

- Navigation, controls, forms, loading, empty, error, success, and permission states behave coherently.
- **WCAG 2.2 / EAA baseline:** Maintain visible keyboard focus not obscured by sticky headers, banners, or modals (SC `2.4.11`), `>=24x24px` target sizes (`2.5.8`), single-pointer alternatives for drag/reorder interactions (`2.5.7`), non-redundant entry across multi-step flows (`3.3.7`), `prefers-reduced-motion` support, and `aria-live` announcements for dynamic status changes.
- Long content, translations, missing assets, narrow screens, and touch input do not break the layout.

## Compliance And Truthfulness

- Prohibit fabricated urgency, countdown timers, inventory counts, or deceptive pricing (FTC Act Section 5, 16 CFR Part 233, UK ASA/DMCC Act) as well as unverified metrics or fake/AI-generated testimonials and reviews (FTC 16 CFR Parts 465 & 255).
- Enforce symmetric consent controls (`Accept`/`Reject` parity and honor Global Privacy Control signals) and transparent disclosure of AI interactions or synthetic media (EU AI Act Art. 50).
- Never publish unverified certifications or `planned`/`internal`/`confidential` Contextus items as live public promises.

## Web, SEO/GEO, And Delivery

- Render primary value claims, prices, comparisons, and editorial copy in initial HTML / visible DOM so search and AI crawlers can parse them without hidden JS traps.
- Align canonical identity, metadata, indexing rules, social previews, and Schema.org structured data with the page type—separating valid Schema.org semantics from retired Google rich results (`HowTo` retired Sept 2023, `SearchAction` Sitelinks Search Box retired Nov 2024, `Course Info` retired 2025–2026, and `FAQPage` retired May 2026).
- Performance-sensitive media and scripts are justified, sized, and loaded appropriately.
- Analytics and conversion events are added only through the project's established system (or [Open Analytics](https://github.com/kostja94/open-analytics) when available).
- Verify the page in its real product context, and structure completion reports clearly into **verified/observed**, **inferred**, **implemented/proposed**, and **blocked/unverified**.
