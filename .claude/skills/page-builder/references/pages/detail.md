# Detail Page

## Responsibility

A Detail page presents one signed-in `web-app` domain object, its authoritative state, relationships, history, and context-appropriate actions. It separates read-oriented inspection and operational intervention from list browsing and heavy multi-field editing.

## Boundaries

- Own single-object inspection (`detail`) inside `web-app`.
- Route multi-object filtering and bulk selection to `collection.md`, dedicated form/document authoring to `create-edit.md`, and public storefront or editorial detail pages to `commerce.md`, `marketplace-directory.md`, or `article.md`.

## Sections

- **Core:** Compact object identity header with `Breadcrumb` back to the parent collection, current status badge, primary authoritative fields, and contextual action bar.
- **Common:** Ownership and metadata block, related records, activity timeline, and clear edit/archive paths.
- **Conditional:** `Tabs` or `Accordion` for dense sub-views, side inspection panel, audit history, comments/notes, file attachments, and confirmation `Modal` for destructive actions.

## Product Adaptation

- **CRM:** Emphasize account/deal stage, contact relationships, communication timeline, and next scheduled follow-up.
- **Ecommerce Admin:** Emphasize SKU variants, stock levels across warehouses, pricing rules, and order/fulfillment events.
- **Operations Platforms:** Emphasize live health telemetry, incident events, owner assignment, and safe intervention controls.
- **Content Management (CMS):** Emphasize read-only content preview, publication state, reviewer sign-off, and handoff to the editor.

## States, Accessibility & Compliance

- Handle missing, archived, or deleted objects (`404`/tombstone recovery), stale revisions, partial sub-panel/related-record failures, permission-restricted actions, long unwrapped identifiers, and transitions from unsaved inline edits.
- Meet WCAG 2.2 AA: accessible tab/accordion ARIA patterns, focus return after modal dismissal, non-obscured sticky action bars (`2.4.11`), `>=24x24px` interactive targets (`2.5.8`), and `aria-live` feedback for state mutations.
- Record audit attribution for privileged or destructive operational actions where required.

## Structured Data & Indexing

- Enforce `noindex, nofollow` and `Cache-Control: private` on authenticated `web-app` detail routes so private records, internal IDs, and customer PII never enter search indexes.
- Do not emit public search Schema.org markup on internal workspace objects.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `list`, `modal`, `sidebar`, `tabs`
- **Avoid:** `carousel`, `hero`
- **Verify:** Missing/deleted object states, stale data refresh, partial related-record errors, deep links to specific tabs/sections, destructive action confirmations, keyboard navigation, and preserved return navigation to `collection.md`.
