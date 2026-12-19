# Tool Pages

## Shared Responsibility

Tool pages let a visitor complete a bounded interactive task directly on the page. The working input-to-output experience is primary; explanatory and commercial content must support task completion rather than burying or gatekeeping it.

## Modes

- **Tool hub (`tool-hub`):** organize calculators, checkers, converters, analyzers, or AI utilities by user task with clear descriptions and direct entry links.
- **Tool detail (`tool-detail`):** deliver one working utility with validated inputs, transparent constraints, active processing/streaming state, clear output, error recovery, and relevant continuation.

## Boundaries

- **Product Capability (`product-capability.md`):** explains ongoing product features; a Tool page performs actual bounded work.
- **Template (`template.md`) & Resource (`resource.md`):** own reusable starter artifacts and downloadable static assets rather than interactive computation.
- **Unjustified signup gate:** deliver the promised bounded output before asking for signup; only require authentication when tied to verified compute quotas, saved workspaces, or private data.

## Sections

- **Core:** task identity and constraints, working input surface (`task-input` or `agent-workspace`), live output/result area with export/copy actions.
- **Common:** example inputs or prompt presets, usage/rate limits, how-it-works explanation, error/recovery guidance, related tools or product next step.
- **Conditional:** AI model selector and version label, citation/grounding panel, anonymous-to-authenticated quota handoff banner, FAQ, privacy/retention summary.

## Product Adaptation

- **Deterministic Calculators & Checkers:** emphasize instant validation, transparent formulas/assumptions, shareable/copyable outputs, and responsive numeric/file inputs.
- **AI Tools & Playgrounds:** provide model selector and version label, prompt presets/examples, explicit token/file-size/rate limits, streaming partial output, abort/cancel and retry controls, citation/grounding display for retrieved facts, clear safety/moderation refusal states, and anonymous-to-authenticated quota handoff that preserves the user's current input/draft.

## States, Accessibility & Compliance

- Handle validation errors, empty submissions, file-size/token limit exceeded, rate-limit exhaustion, abort/cancel, network timeouts, and moderation refusals cleanly without losing user input.
- For streaming AI outputs, use throttled/polite `aria-live="polite"` status announcements (e.g., started, completed, cancelled, failed) rather than announcing every streamed token; keep focus stable and controls `>=24x24px` with visible WCAG 2.2 focus.
- Disclose AI generation/uncertainty and **prompt/input data-retention policy** clearly (EU AI Act Art. 50; state whether inputs are logged, ephemeral, or excluded from model training).

## Structured Data & Indexing

- Emit `WebApplication` or `SoftwareApplication` on `tool-detail` (and `CollectionPage`/`ItemList` on `tool-hub`) with accurate `applicationCategory`, `operatingSystem: "All"`, and truthful pricing/free-tier `Offer`.
- Index canonical tool pages (`index, follow`) with initial-HTML task descriptions, limits, and examples so crawlers understand the utility; `noindex` ephemeral shareable result URLs containing user-generated inputs.

## Components & Verification

- **Bricks:** `accordion`, `agent-workspace`, `announcement-banner`, `card`, `chat-panel`, `cta-section`, `faq-section`, `grid`, `howto-section`, `modal`, `navigation-menu`, `tabs`, `task-input`.
- **Verify:** input validation, loading/streaming/abort/retry states, quota handoff preservation, model/version labels, grounding citations, moderation refusals, data-retention disclosures, mobile input ergonomics, `aria-live` streaming politeness, and `WebApplication` schema validity.
