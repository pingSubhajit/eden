# Community Pages

## Shared Responsibility

Community pages enable member discovery, peer discussion, Q&A problem solving, profile reputation, and safe participation. They must make audience visibility, authorship, accepted solutions, community guidelines, and moderation status unmistakable.

## Modes

- **`community-home`:** Orient members across active categories, trending or unanswered threads, community rules, and clear routes to browse or start a discussion.
- **`community-topic-index`:** Category- or tag-scoped thread discovery with sorting, search, follow/subscribe controls, pagination, and quiet/empty states.
- **`community-thread`:** Preserve the original post, chronological or ranked replies, authorship roles, reactions, and inline participation controls; also supports the Q&A thread variant (problem statement, reproduction context, accepted/verified solution pinning, upvoting, and unresolved-vs-solved status).
- **`member-profile`:** Present permitted member identity, `author-bio` summary, role badges, contribution history, reputation, and follow/block/report actions.
- **`community-compose`:** Focused post or reply composer with category selection, formatting, attachments, preview, draft recovery, and community-rule confirmation.

## Boundaries

- Own member-driven public or gated discussions (`community-home`, `community-topic-index`, `community-thread`, `member-profile`, `community-compose`).
- Route official product docs to `documentation.md`, structured feature voting portals to `feedback.md`, and official editorial author pages to `author-profile.md`.

## Sections

- **Core:** Community navigation and thread/profile header; primary thread stream, discussion or Q&A thread body, `author-bio` (`member-profile`), or composer (`community-compose`).
- **Common:** Category sidebar, search/filter task input, accepted-answer callout (Q&A variant of `community-thread`), participation/reply actions, and moderation notice banner.
- **Conditional:** Polls, solved/locked/archived state banners, report/flag modal, draft recovery toast, and member activity tabs.

## Product Adaptation

- **Developer Tools / SaaS:** Emphasize `community-thread` Q&A variants with pinned solved answers, syntax-highlighted code blocks, version tags, and staff-verified badges.
- **Education / Creator / Interest Communities:** Emphasize `community-thread` open storytelling, cohort/topic rooms, showcase media, and member recognition.

## States, Accessibility & Compliance

- Enforce authentication, role permissions, rate limits, blocked-user hiding, locked/archived thread states, edit history, deletion tombstones, and moderation/appeal flows with visible abuse reporting.
- Meet WCAG 2.2 AA: semantic heading hierarchy across nested replies, keyboard-accessible voting/reporting/composer controls, non-obscured focus (`2.4.11`), and `aria-live` status updates for post submission or flagging.
- Disclose any AI-generated summaries or automated moderator bots transparently (EU AI Act Art. 50); respect privacy settings on `member-profile`.

## Structured Data & Indexing

- Emit `DiscussionForumPosting` on indexable open-discussion `community-thread` pages, `QAPage` (with `Question` and `Answer` / `acceptedAnswer`) strictly when the `community-thread` uses a single-question/accepted-answer Q&A format (aligning with `faq.md`), and `ProfilePage` on public `member-profile` pages.
- Apply `noindex` to private/auth-gated communities, `community-compose`, user-filtered/sorted views, and low-value or unmoderated/spam/thin threads; index only substantive, moderated public threads meeting minimum content/reply thresholds.

## Components & Verification

- **Bricks:** `announcement-banner`, `author-bio`, `card`, `conversation`, `howto-section`, `list`, `modal`, `navigation-menu`, `sidebar`, `tabs`, `task-input`
- **Avoid:** `carousel`, `hero`
- **Verify:** Private vs. public access controls, accepted-answer pinning on Q&A thread variants, moderation/flagging/appeals, blocked-user filtering, draft persistence, `DiscussionForumPosting` vs. `QAPage` schema validity, and `noindex` thresholds.
