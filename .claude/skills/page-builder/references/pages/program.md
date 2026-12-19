# Program Pages

## Shared Responsibility

Program pages explain a structured ecosystem relationship, its value exchange, eligibility, obligations, verification, and application outcome. Startup, student/education, creator, affiliate, referral, and partner programs maintain distinct identities, promises, and URLs even when sharing one contract.

## Modes

- **`startup-program`:** Venture stage, incorporation/funding eligibility, credit/discount duration, verification rules, and application path.
- **`student-program`:** Academic/education eligibility (`.edu` or institution ID verification), regional availability, duration, and renewal/graduation rules.
- **`creator-program`:** Creative fit, product access, editorial **Spotlights** (curated creator showcases) vs time-boxed **Challenges** (rules, deadlines, judging criteria), deliverables, and content rights.
- **`affiliate-program`:** Commission structure, attribution window, payout thresholds, prohibited promotion channels, and mandatory disclosure rules.
- **`referral-program`:** Inviter and invitee rewards, qualification triggers, caps, and self-referral/fraud prevention.
- **`partner-program`:** Agency, technology, or reseller tiers, capability requirements, co-selling terms, certification, and directory listing path.

## Boundaries

- Keep **Creator** and **Affiliate** programs strictly separated on distinct URLs and value propositions: never lead a Creator Hero with affiliate commission percentages or CPA mechanics.
- When a program is paused or capacity-capped, display an honest `on hold` / waitlist notice rather than dead links or unfulfilled signup promises.
- Route actual customer-story editorial to `case-study.md` and general promotional campaigns to `campaign.md`.

## Sections

- **Core:** Audience-specific hero value proposition, program benefits, eligibility & verification requirements, obligations/rules, and primary application or waitlist CTA.
- **Common:** How-to enrollment steps, FAQ, trust signals, participant spotlights or testimonials, and links to binding program terms.
- **Conditional:** Tier comparison table (`partner-program`), challenge rules/deadlines (`creator-program`), payout/attribution schedule (`affiliate-program`), and eligibility check form.

## Product Adaptation

- **SaaS / AI / Developer Tools:** Highlight workspace credits, API quotas, sandbox tiers, and technical partner certification.
- **Commerce / Community:** Highlight creator kits, community challenges, referral store credits, and regional shipping/payout eligibility.

## States, Accessibility & Compliance

- Handle open, `on hold` / waitlist, closed, duplicate-application, ineligible-region, and verification-pending states transparently.
- Enforce **FTC 16 CFR Parts 255 & 465**: require clear, conspicuous material-connection and `#ad`/affiliate disclosures on `affiliate-program`, `referral-program`, and incentivized `creator-program` deliverables; prohibit unverified income claims.
- Meet WCAG 2.2 AA for comparison tables, form validation, focus visibility (`2.4.11`), and `>=24x24px` interactive controls (`2.5.8`).

## Structured Data & Indexing

- Emit `WebPage` (and `Organization` / `Offer` where real non-misleading program terms apply) in JSON-LD on public program landing pages; keep `FAQ` content as visible HTML (without relying on retired Google `FAQPage` rich results).
- Index canonical program hubs while setting `noindex` on post-submission confirmation, portal onboarding, and tokenized referral invite URLs.

## Components & Verification

- **Bricks:** `announcement-banner`, `comparison-table`, `cta-section`, `faq-section`, `hero`, `howto-section`, `task-input`, `testimonials`, `trust-signals`.
- **Verify:** Creator vs Affiliate separation, Spotlights vs Challenges clarity, education/startup verification copy, FTC disclosure links, on-hold / waitlist behavior, duplicate/ineligible region handling, and binding legal term links.
