# Learning Workspace Pages

## Shared Responsibility

Learning Workspace pages deliver enrolled instruction, track learner progress, administer protected assessments, and verify earned credentials. Entitlements, prerequisites, progress state, scoring integrity, and completion records must stay synchronized with authoritative learning systems.

## Modes

- **Learning dashboard (`learning-dashboard`):** show enrolled courses, completion progress, upcoming deadlines, recent activity, and a single clear resume action.
- **Lesson (`lesson`):** deliver one instructional unit with module orientation, learning content, downloadable resources, completion tracking, prev/next navigation, and accessible media/transcripts.
- **Assessment (`assessment`):** present instructions, attempt limits, timer/accommodations, questions, autosave/progress, submission, scoring/review, and recovery without exposing protected answer keys client-side.
- **Certificate (`certificate`):** provide verifiable completion evidence (with learner privacy consent) showing issuer, learner, course, issue date, verification ID/URL, and revocation state—with zero carousels or promotional testimonials.

## Boundaries

- **Learning Catalog (`learning-catalog.md`):** owns public course discovery (`course-catalog`) and pre-enrollment course specifications (`course-detail`).
- **Commerce Checkout (`commerce-checkout.md`):** owns paid enrollment checkout and order confirmation; workspace pages verify active entitlement rather than processing payments.

## Sections

- **Core:** mode identity and curriculum orientation, primary learner task (resume, study, complete assessment, verify credential), progress/status context.
- **Common:** course navigation/sidebar, breadcrumbs, table of contents, unit lists, downloadable resources, accessible media/transcripts, and trust verification details.
- **Conditional:** prerequisite or entitlement gate banner, assessment timer & extended-time accommodation controls, attempt history modal, offline/reconnect banner, and certificate share/revoke controls.

## Product Adaptation

- **Self-Paced Academy & Developer Certification:** emphasize resumable lesson progress, interactive lab instructions, zero answer-key leaks, and verifiable credential IDs.
- **Cohort & Enterprise Training:** highlight cohort deadlines, org seat entitlements, deadline reminders, and accessible exam accommodations.

## States, Accessibility & Compliance

- Handle un-enrolled/locked prerequisites, **offline/reconnect autosave** in lessons and assessments, expired attempts, and revoked/invalid certificate IDs cleanly.
- **Assessment integrity & accommodations:** provide visible countdown timers with `aria-live="polite"` milestone warnings (not every second), server-enforced answer keys with zero client-side leaks, autosave on reconnect, and extended-time/untimed accessibility accommodations.
- Provide captions, audio descriptions, and full text transcripts for video/audio lessons; meet WCAG 2.2 keyboard navigation and `>=24x24px` targets (`2.5.8`); honor learner privacy consent before making `certificate` views public.

## Structured Data & Indexing

- Apply strict `noindex, nofollow` and private cache headers to authenticated `learning-dashboard`, `lesson`, `assessment`, and private `certificate` routes.
- Allow indexing only for explicitly learner-opted-in public `certificate` verification pages (with `EducationalOccupationalCredential` JSON-LD matching visible issuer, recipient, issue date, and revocation status).

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `article-content-layout`, `breadcrumb`, `card`, `cta-section`, `grid`, `howto-section`, `list`, `modal`, `navigation-menu`, `sidebar`, `table-of-contents`, `tabs`, `task-input`, `trust-signals`
- **Avoid:** `carousel` (zero carousels or promotional testimonials on certificates)
- **Verify:** entitlement and prerequisite gates, progress sync, assessment autosave/reconnect and timer accommodations, zero client-side answer-key leaks, media captions/transcripts, `certificate` verification/revocation and privacy consent, and `noindex, nofollow` enforcement.
