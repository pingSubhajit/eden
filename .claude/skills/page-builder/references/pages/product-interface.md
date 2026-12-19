# Product Interface Pages

## Shared Responsibility

Product Interface pages explain one concrete way to access, install, connect, or operate the product and guide visitors to a verified first successful run. All six surfaces share this onboarding goal while enforcing distinct installation, transport, permission, and runtime trust contracts.

## Modes

- **API (`api`):** capabilities, auth model (using explicit placeholders such as `$YOUR_API_KEY`—never live keys), SDK or request quickstart optimized for Time to First Call (TTFC), explicit live-vs-mock sandbox toggle guard, rate/usage limits, key/console path, and link to `api-reference.md`.
- **Desktop app (`desktop-app`):** OS/CPU architectures, signed installers/checksums, system requirements, install/auto-update/uninstall behavior.
- **Mobile app (`mobile-app`):** official app stores, OS/region support, optional QR handoff with Universal Links / Android App Links fallback to store or mobile web, runtime permissions, and account continuity.
- **Browser extension (`browser-extension`):** supported browsers, store or enterprise deployment, Manifest V3 least-privilege host-permission disclosure, current-page access scope, and update/removal.
- **MCP (`mcp`):** remote Streamable HTTP vs local `stdio` transport, OAuth or scoped token consent, copyable client config snippets, tool-list capability table, and prompt-injection/destructive-tool trust boundaries.
- **CLI (`cli`):** package manager or binary install, shell/OS support, auth flow, first verified command, upgrade and uninstall.

## Boundaries

- **5-way API surface separation:** `api` (this contract: human-facing API Product adoption) != Developer Portal (`docs-home` / console overview) != Docs (`documentation.md`: Diataxis guides) != API Reference (`api-reference.md`: schema-driven endpoints) != Use Case (`use-case.md`: end-to-end business workflows).
- **Integrations (`integration.md`):** own third-party ecosystem connectors and host plugins rather than the product's own first-party access surfaces.

## Sections

- **Core:** surface identity and supported environments, capability overview, acquisition/connection setup, verified first-success step, troubleshooting/docs handoff.
- **Common:** Hero, primary install/connect CTA, tabbed OS/client/language instructions, requirements/permissions summary, trust/security notes.
- **Conditional:** MCP tool-list capability table (read vs write/destructive classification), copyable client JSON/CLI snippets, QR mobile handoff, checksum/signature verification, release channel selector, FAQ.

## Product Adaptation

- **MCP Servers & Agentic Surfaces:** explicitly contrast remote Streamable HTTP URL setup with local `stdio` command execution; document OAuth/scoped token consent, list exposed tools with read/write/destructive trust boundaries and prompt-injection mitigation guidance, and provide copyable snippets for real supported clients.
- **Desktop, Mobile & Extensions:** never claim unverified OS builds, store listings, notarization, or enterprise MDM distribution; surface exact permission rationales before install.

## States, Accessibility & Compliance

- Handle unsupported OS/browser detection gracefully (allow manual platform switching), missing/archived release links, auth failure, and token revocation/uninstall paths.
- Enforce clean copy hygiene on CLI/MCP config snippets with `aria-live="polite"` copy feedback, keyboard-accessible OS/client tabs, and WCAG 2.2 focus visibility.
- Disclose runtime telemetry, credential storage, and human-in-the-loop approval requirements for destructive MCP/CLI actions truthfully (no unverified security badges).

## Structured Data & Indexing

- Emit `SoftwareApplication` (with accurate `applicationCategory`, `operatingSystem`, `softwareVersion`, and `downloadUrl`/`installUrl` when applicable) or `WebAPI` / `TechArticle` for `api` and `mcp` where appropriate.
- Index canonical surface pages (`index, follow`) with core install requirements and capabilities visible in initial HTML.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `comparison-table`, `cta-section`, `faq-section`, `hero`, `howto-section`, `tabs`, `trust-signals`.
- **Verify:** real versions, package names, store/download URLs, checksums, OS/browser matrices, 5-way API boundary adherence, TTFC and `$YOUR_API_KEY` placeholder hygiene, live-vs-mock sandbox guard, Manifest V3 host-permission disclosure, Universal/App Links fallback, MCP transport/OAuth/tool-table/trust-boundary completeness, uninstall/revocation instructions, and `SoftwareApplication` schema validity.
