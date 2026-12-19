# Authentication Page

## Responsibility

An Authentication page establishes, verifies, restores, or resumes user identity across sign-in, sign-up, password reset, MFA/passkey verification, SSO, and invitation acceptance. It is an operational identity boundary rather than a marketing landing form.

## Boundaries

- Own `auth` identity flows across `web-app` and storefront login entry points.
- Route post-authentication workspace setup and first-run activation to `onboarding.md`, and ongoing profile/security preferences to `settings.md`.
- Keep product positioning concise; never fabricate social proof, unverified trust seals, or promotional claims inside authentication forms.

## Sections

- **Core:** Identity identifier input, credential/SSO/passkey controls, validation feedback, primary submit CTA, and recovery/mode-switch links.
- **Common:** Sign-in vs sign-up mode toggle, OAuth/SSO provider buttons, email/OTP verification step, password reset flow, and terms/privacy acknowledgement.
- **Conditional:** Workspace invitation context, MFA/TOTP challenge, MFA backup-code or lost-device recovery flow, passkey enrollment prompt, organization/tenant selector, and regional eligibility notice.

## Product Adaptation

- **SaaS / Collaboration / Developer Tools:** Emphasize enterprise SSO/SAML routing, workspace domain detection, and invite-acceptance context.
- **Ecommerce / Consumer:** Support fast guest-to-account linking, magic links or passkeys, and clean post-auth return to checkout or wishlist.

## States, Accessibility & Compliance

- Enforce **WCAG 2.2 `3.3.8` (Accessible Authentication)**: never disable paste into password, OTP, or verification fields; support password managers via standard `autocomplete` attributes (`username`, `current-password`, `new-password`, `one-time-code`), passkeys, or email links; and never gate authentication behind cognitive puzzle-only CAPTCHAs without accessible non-cognitive alternatives.
- Enforce **account enumeration safety**: return uniform, generic messages on sign-in failures, password resets, and duplicate checks so attackers cannot probe whether a sensitive email/account exists.
- Enforce **session and request integrity**: protect state-changing auth endpoints against CSRF, validate OAuth `state` and PKCE (`code_verifier`) on callback, rotate session identifiers upon sign-in and privilege escalation, and provide a verifiable MFA backup-code or lost-device recovery path so users are not permanently locked out.
- Handle rate limits, expired invitations/tokens, OAuth cancellation, redirect-URI allowlisting (open-redirect prevention), and keyboard-trapped modal avoidance; use modals only when route, focus, deep-link, and recovery behavior remain coherent.

## Structured Data & Indexing

- Enforce strict `noindex, nofollow` and `Cache-Control: no-store` on all authentication, reset, verification, and invite-token routes so session parameters or private tenant contexts are never indexed.
- Do not emit marketing `Product` or `Organization` rich-result markup on transactional auth flows.

## Components & Verification

- **Bricks:** `announcement-banner`, `cta-section`, `modal`, `task-input`, `trust-signals`
- **Avoid:** `carousel`, `hero`
- **Verify:** Password/OTP paste allowance, password-manager autofill, WCAG `3.3.8` challenge alternatives, generic enumeration-safe errors, CSRF and OAuth `state`/PKCE validation, session-ID rotation, MFA backup-code/lost-device recovery, rate-limit cooldowns, expired invite handling, redirect allowlisting, and narrow-screen keyboard flow.
