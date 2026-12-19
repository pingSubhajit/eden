# Contact Page

## Responsibility

A Contact page (`contact`) routes a user's intent to the right channel and sets clear expectations for response times and next steps. It must never collapse sales, technical support, privacy rights, security disclosures, press, partnerships, and abuse reports into one undifferentiated form.

## Boundaries

- **Feedback (`feedback`):** owns product feature requests and voting; never route urgent bugs or billing disputes there.
- **Trust & Security (`security`, `privacy-center`):** own vulnerability reports (`security.txt`) and formal DSAR intake.
- **Enterprise (`enterprise`) / Press (`press-hub`) / Status (`status`):** own custom procurement intake, media inquiries, and live incident status.

## Sections

- **Core:** intent-based routing options, official channels, required fields per intent, realistic response SLA and hours/time zone.
- **Common:** sales, customer support, general inquiry, partnerships, and press routing links.
- **Conditional:** registered office or legal address, security/abuse escalation, emergency guidance, live `/status` link, interactive intake form.

## Product Adaptation

- **SaaS & B2B:** split self-serve support (docs/in-app ticket) from enterprise sales qualification and security/privacy links.
- **Publications & Media:** separate reader tips, editorial corrections, advertising/sponsorships, and syndication/press contacts.
- **Ecommerce & Services:** clarify order-support channels, return/warranty entry points, service regions, and operating hours.

## States, Accessibility & Compliance

- Implement the smallest working submission endpoint when no backend exists, covering client/server validation, **CSRF protection**, spam/rate-limit controls with **WCAG `3.3.8` non-cognitive/non-puzzle anti-spam alternatives**, consent disclosure, inline errors, success receipt, and retry without losing entered text.
- Use explicit `<label>` associations, `aria-describedby` error hints, `aria-live="polite"` status feedback, visible keyboard focus, and `>=24x24px` targets.
- Disclose privacy notice before submission and never promise 24/7 or regional support that does not exist.

## Structured Data & Indexing

- Clean canonical URL with `index, follow` so users and search engines find authoritative contact channels.
- Emit `ContactPage` JSON-LD paired with `Organization` `contactPoint` entries (`contactType`, `availableLanguage`, `areaServed`, real email/URL) matching visible channels.
- Do not expose personal employee emails in schema unless intentionally public.

## Components & Verification

- **Bricks:** `accordion`, `card`, `chat-panel`, `cta-section`, `footer`, `navigation-menu`, `tabs`, `task-input`, `trust-signals`
- **Verify:** real inbox/endpoint delivery, recipient routing accuracy, validation/error/retry states, CSRF protection, rate limiting, WCAG `3.3.8` non-cognitive anti-spam alternatives, accessible labels and focus order, privacy disclosure, localization, and no unstaffed SLA promises.
