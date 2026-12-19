# Campaign Pages

## Shared Responsibility

Campaign pages support a time-bound promotion, event, launch, contest, waitlist, or offer with a defined audience, primary action, state lifecycle, and verified success path.

## Modes

- **Promotion (`promotion`):** explain a time-bound offer, eligibility, net value, exclusions, redemption steps, and exact expiration.
- **Contest (`contest`):** explain prize, eligibility, entry method, official rules, winner selection, timing, and required disclosures.
- **Event (`event`):** explain schedule, venue or stream access, speakers, capacity, registration, attendance delivery, and post-event state.
- **Waitlist (`waitlist`):** set accurate launch expectations, collect only necessary fields, and confirm next steps.

## Boundaries

- **Evergreen & Ad Landers (`landing.md`):** route evergreen acquisition or offer-specific ad pages without time or capacity state machines to `landing.md`.
- **Pricing & Legal (`pricing.md`, `legal-policy.md`, `disclosure.md`):** keep standard plan tiers in `pricing.md` and link extensive official contest rules or terms to dedicated legal/disclosure pages when needed.

## Sections

- **Core:** campaign identity and status banner; offer, event, or contest details; primary entry or registration action; timing and eligibility rules.
- **Common:** schedule or step breakdown, trust signals, speaker/prize/reward specifics, FAQ, social sharing.
- **Conditional:** capacity indicator, regional restrictions, post-campaign archive or interim waitlist capture, calendar/access delivery modal.

## Product Adaptation

- **SaaS & AI tools:** emphasize beta waitlists, product launch events, or verified seasonal billing offers with explicit renewal terms.
- **Ecommerce:** emphasize verified promotional codes, inventory limits, shipping cutoffs, and return exclusions.
- **Community & Developer ecosystems:** emphasize hackathons, webinars, office hours, and transparent contest judging criteria.

## States, Accessibility & Compliance

- **State Lifecycle:** design explicit `scheduled`, `active`, `ended`, `unavailable`, `capacity-reached`, and `archived` states with clear `aria-live` updates.
- **WCAG 2.2 / EAA:** keep focus unobstructed by `announcement-banner` or `modal` overlays (SC `2.4.11`), enforce `>=24x24px` targets (`2.5.8`), and respect `prefers-reduced-motion`.
- **Compliance & Truthfulness:** derive urgency strictly from verified timestamps or real inventory—never fabricated countdowns or participant counts (FTC 16 CFR Parts 465 & 255, UK ASA/CMA); enforce consent parity + GPC, bot/abuse protection, and EU AI Act Art. 50 disclosure where AI powers entry or media.

## Structured Data & Indexing

- **Retired one-off campaigns:** return HTTP `410 Gone` (or `404`) and prune internal links and sitemaps—never bulk-301 expired campaigns to the homepage (Soft 404).
- **Recurring campaigns & waitlists:** reuse a stable, dateless URL (`index, follow`) and switch between active and interim waitlist states; mark short-lived paid-only variants `noindex, follow`.
- **Schema & Visible DOM:** render dates, time zones, eligibility, and state in initial HTML; emit `Event` (with accurate `eventStatus` and `Offers`) or `Offer` / `WebPage` JSON-LD matching live availability.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `comparison-table`, `cta-section`, `faq-section`, `grid`, `hero`, `howto-section`, `list`, `modal`, `social-share`, `task-input`, `trust-signals`
- **Avoid:** `carousel`
- **Verify:** time-zone rendering, eligibility rules, state transitions (`scheduled` to `ended`), capacity caps, consent parity, abuse controls, confirmation/calendar delivery, expired `410`/`404` handling, and analytics.
