# Settings Page

## Responsibility

A Settings page configures persistent account, workspace, security, notification, integration, and developer preferences whose effects span beyond a single object or task. It provides structured, scope-aware administration rather than acting as a dumping ground for unrelated workflows.

## Boundaries

- Own `web-app` configuration (`settings`), including profile/workspace preferences, notifications, appearance, integrations, API keys/webhooks, members/roles, security/MFA, custom domains, data export, and workspace danger-zone actions.
- Route subscription plans, seat/usage/credit metering, overage limits, invoices, tax IDs, and payment methods strictly out of `settings.md` to `billing.md`.
- Route single-record authoring to `create-edit.md` and first-run setup to `onboarding.md`.

## Sections

- **Core:** `Navigation Menu` or category `Sidebar` across setting groups, explicit scope indicator (personal vs workspace/org), current authoritative values, and clear immediate-apply or explicit save controls.
- **Common:** Account/workspace profile, notification preferences, appearance/locale, connected integrations, and data privacy/export controls.
- **Conditional:** API keys and webhooks, members and RBAC roles, SSO/MFA/session security, custom domains, and irreversible danger-zone actions (transfer, archive, delete).

## Product Adaptation

- **Developer Tools:** Emphasize scoped API tokens, rotation/revocation, webhook signing secrets, and environment defaults.
- **Collaboration Products:** Emphasize workspace membership, role permissions, guest policies, and notification digests.
- **Analytics Platforms:** Emphasize tracking sources, attribution windows, retention schedules, and reporting defaults.
- **Simple Products:** Omit empty enterprise sections rather than showing disabled placeholder categories.

## States, Accessibility & Compliance

- Clearly show inherited org defaults vs overridden settings, propagation delays, permission-locked controls, secret masking/one-time reveal, and step-up reauthentication before sensitive security or danger-zone mutations.
- Meet WCAG 2.2 AA: logical tab/section navigation, clear save/error `aria-live` announcements, accessible toggle switches and confirmation modals, non-obscured focus (`2.4.11`), and `>=24x24px` touch targets (`2.5.8`).
- Enforce symmetric privacy/consent controls and audit logging for role, security, domain, and API-key changes.

## Structured Data & Indexing

- Enforce `noindex, nofollow` and `Cache-Control: private, no-store` on all authenticated `settings` routes and sub-tabs.
- Never leak workspace IDs, webhooks, or invite parameters into indexable URLs or Schema.org markup.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `modal`, `navigation-menu`, `sidebar`, `tabs`.
- **Avoid:** `carousel`, `hero`, `testimonials`.
- **Verify:** Personal vs workspace scope isolation, inherited vs overridden values, immediate vs deferred save feedback, secret reveal/rotation, reauthentication gates, destructive confirmation, deep-link tab routing, and clean handoff to `billing.md`.
