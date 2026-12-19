# Create And Edit Page

## Responsibility

A Create and Edit page lets signed-in `web-app` users author or update one domain object with clear schema rules, validation, persistence, conflict recovery, and completion routing. It is dedicated to structured creation and modification rather than read-only review or account preferences.

## Boundaries

- Own object creation and editing (`create-edit`) inside `web-app`.
- Route read-only record inspection to `detail.md`, multi-item management to `collection.md`, workspace configuration to `settings.md`, and public listing intake to `marketplace-directory.md`.

## Sections

- **Core:** Object form or editor surface, field-level and summary validation, explicit save/publish/cancel persistence controls, and post-save completion path.
- **Common:** Grouped field sections (`Sidebar`, `Tabs`, or `Accordion`), current draft/published status indicator, contextual field guidance, and unsaved-changes guard.
- **Conditional:** Live preview pane, autosave status, version-conflict resolution banner/modal, media uploader, collaborator presence, approval workflow, and publish scheduling.

## Product Adaptation

- **CMS & Creator Tools:** Provide a full document editor workspace (`CMS Editor Workspace`), SEO/metadata drawer, preview mode, revision history, and publish/schedule controls.
- **CRM:** Emphasize structured required fields, relationship pickers, and quick-create vs full-edit parity.
- **Ecommerce Admin:** Emphasize variant matrices, media ordering, pricing/tax attributes, and inventory/fulfillment rules.
- **SaaS:** Keep simple objects in a focused, single-column form instead of an over-engineered workspace shell.

## States, Accessibility & Compliance

- Enforce **unsaved-changes guards** (intercept route changes and tab/window close when dirty, offering save, discard, or stay), **session-expiry draft preservation** (preserve local draft payloads across auth/session timeout and re-login), and **optimistic-conflict guards** (detect stale `ETag`/version mismatches on save and let users compare, reload, or merge without silently overwriting concurrent edits).
- Validate file uploads explicitly across **MIME type, file size, and async malware/content-scan states** (uploading, scanning, passed, quarantined/rejected) before attaching assets to the record.
- Comply with **WCAG 2.2 AA** including **`3.3.7` (Redundant Entry)**: prefill existing object values in edit mode and reuse previously entered user/session inputs in multi-step creation without forcing re-entry; support IME/composition input, accessible error summary links, non-obscured focus (`2.4.11`), and `>=24x24px` targets (`2.5.8`).
- Reuse proven form/editor libraries for complex validation, rich text, uploads, and undo/collaboration.

## Structured Data & Indexing

- Enforce `noindex, nofollow` and `Cache-Control: private, no-store` on authenticated `create-edit` routes and draft previews.
- Do not emit public search Schema.org markup on authoring workspaces.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `cms-editor-workspace`, `modal`, `sidebar`, `tabs`
- **Avoid:** `carousel`, `hero`
- **Verify:** Create vs. edit initialization, required/server validation errors, dirty-navigation prompt, session-expiry draft preservation, optimistic concurrency conflict recovery, autosave interruption, upload MIME/size/async-scan validation, IME/keyboard input, and post-save redirect to `detail.md` or `collection.md`.
