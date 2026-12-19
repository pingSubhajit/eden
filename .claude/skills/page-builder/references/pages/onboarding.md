# Onboarding Page

## Responsibility

An Onboarding page guides newly authenticated users from account creation through first-run workspace activation and initial value realization. It turns abstract setup tasks into an actionable, resumable sequence without trapping users in mandatory marketing tours.

## Boundaries

- Own post-auth first-run activation (`onboarding` on `web-app`), including workspace creation, role tailoring, data-source/integration connection, and team invitations.
- Route identity establishment and invite token validation to `auth.md`, ongoing daily operational overview to `dashboard.md`, and post-setup configuration to `settings.md`.

## Sections

- **Core:** Activation step header with progress state, focused `Task Input` setup controls (workspace name, role/goal selection, integration/data connection, or invite entry), and primary step `CTA Section` (continue, connect, skip/defer).
- **Common:** `How-to Section` setup checklist, `Card` choices for role/template tailoring, and `List` of connected sources or invited teammates.
- **Conditional:** `Modal` for OAuth/API-key connector setup, `Announcement Banner` for import progress or trial limits, and `FAQ Section` for permission/security questions.

## Product Adaptation

- **SaaS / Collaboration:** Prioritize workspace creation, starter template selection, role-tailored defaults, and friction-light teammate invitations.
- **AI Tools / Analytics / Developer Tools:** Prioritize connecting a real data source, repository, or API key, running a sample workflow, and surfacing safe sandbox defaults.
- **CRM / Operations:** Prioritize contact/record import preview, field mapping, and team permission assignment before live sync.

## States, Accessibility & Compliance

- Persist **skip and resume state** server-side with explicit dashboard re-entry for deferred steps so users can skip optional tasks, refresh mid-flow, or return from an external OAuth integration without losing prior inputs or repeating completed work (WCAG 2.2 `3.3.7` Redundant Entry avoidance).
- Enforce OAuth `state` / PKCE validation on external connector callbacks and role-based access control (RBAC) so non-admin invitees are never prompted to configure organization-wide SSO, billing, or workspace-level integrations.
- Handle OAuth connector denials, invalid import files, duplicate workspace slugs, partial teammate invite failures, and permission-restricted setup steps gracefully with retry and defer options.
- Meet WCAG 2.2 AA: announce step transitions and async import/validation status via `aria-live`, keep focus visible (`2.4.11`), ensure `>=24x24px` touch targets (`2.5.8`), and support `prefers-reduced-motion`.

## Structured Data & Indexing

- Scope strictly to authenticated `web-app` sessions with `noindex, nofollow` (and `X-Robots-Tag: noindex`) plus `Cache-Control: private, no-store`.
- Do not emit public search Schema.org markup on user-specific onboarding flows.

## Components & Verification

- **Bricks:** `announcement-banner`, `card`, `cta-section`, `faq-section`, `howto-section`, `list`, `modal`, `task-input`.
- **Avoid:** `carousel`, `hero`.
- **Verify:** Skip-and-resume persistence across reloads, explicit dashboard re-entry for deferred steps, OAuth `state`/PKCE callback restoration, RBAC guarding for non-admin invitees, role-tailored defaults, empty/failed data-source connections, partial invite errors, keyboard step navigation, and clean handoff to `dashboard.md`.
