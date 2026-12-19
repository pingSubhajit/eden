# Commerce Checkout And Order Pages

## Shared Responsibility

Commerce checkout and order pages execute high-stakes purchase commitments and post-purchase fulfillment visibility. Line items, quantities, shipping rates, taxes, promotions, payment authorization, and order events must stay synchronized with authoritative transactional systems.

## Modes

- **`cart`:** Preserve selected items and variants, expose editable quantities and line-item totals, explain promo codes and shipping thresholds, and provide a reliable route to checkout.
- **`checkout`:** Collect required identity, shipping, billing, and payment inputs across recoverable steps with live cost recalculation and an explicit final purchase commitment.
- **`order-confirmation`:** Confirm the completed order once via an idempotent state (or display a clear pending-confirmation state during async payment / webhook lag), summarize items, payment method, and receipt details, and explain next fulfillment steps.
- **`order-tracking`:** Display real-time fulfillment status, carrier events, support routes, and permitted self-service actions (cancel, return, EU B2C electronic withdrawal, address update) without exposing another customer's data.

## Boundaries

- Own `cart`, `checkout`, `order-confirmation`, and `order-tracking` across `public-web` and authenticated `web-app` order views.
- Route pre-purchase discovery, SKU comparison, and saved wishlists to `commerce.md`, and SaaS subscription plan/seat/invoice management to `billing.md`.

## Sections

- **Core:** Line-item list with totals (`cart`), stepped or accordion identity/delivery/payment form with order summary and place-order CTA (`checkout`), receipt summary (`order-confirmation`), or shipment timeline (`order-tracking`).
- **Common:** Promo/gift-card entry, shipping method selector, tax/fee breakdown, trust and security assurances, and customer support entry.
- **Conditional:** Express wallet buttons, guest-vs-account sign-in prompt, delivery instructions, order-lookup verification form, and return/cancellation modals.

## Product Adaptation

- **Ecommerce:** Support guest checkout alongside account sign-in, physical shipping address validation, split-shipment visibility, and carrier tracking links.
- **Marketplace:** Surface per-seller fulfillment groups, split shipping fees, and seller-specific delivery windows or dispute paths clearly before final payment.

## States, Accessibility & Compliance

- Support guest vs. authenticated checkout without forced registration; isolate card entry in PCI-compliant tokenized payment iframes/SDKs; enforce **cart-to-checkout price, stock, and tax drift re-confirmation** before final authorization when totals or availability change; handle **async payment / webhook-lag pending-confirmation states** on `order-confirmation`; and handle promo-code failure reasons, payment declines, and idempotent double-submit prevention.
- Comply with **WCAG 2.2 AA** including **`3.3.7` (Redundant Entry)** by auto-populating or offering one-click reuse of previously entered contact/shipping/billing data across steps, non-obscured sticky focus (`2.4.11`), `>=24x24px` targets (`2.5.8`), and `aria-live` total/error announcements.
- Show exact total price (subtotal, shipping, taxes, fees) before final confirmation without pre-checked add-ons or hidden fees, and provide an **EU Consumer Rights Directive (Directive (EU) 2023/2673, applicable June 19, 2026) two-step electronic withdrawal button** on `order-tracking` for eligible EU B2C distance contracts.

## Structured Data & Indexing

- Enforce strict `noindex, nofollow` (meta robots and/or `X-Robots-Tag`) and `Cache-Control: private, no-store` on `cart`, `checkout`, `order-confirmation`, and tokenized `order-tracking` routes.
- Do not emit public product `Offer` indexing signals on transactional states; protect order-tracking URLs with signed tokens or session authentication so PII is never exposed.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `cta-section`, `faq-section`, `howto-section`, `list`, `modal`, `task-input`, `trust-signals`
- **Avoid:** `carousel`, `hero`
- **Verify:** Idempotent payment submission, PCI iframe focus/tab order, guest-to-account cart merge, cart-to-checkout price/stock/tax drift re-confirmation, async webhook-lag pending confirmation, EU CRD 2023/2673 two-step withdrawal button, promo-code rejection states, 3DS/wallet cancellation recovery, order-tracking authorization boundaries, and mobile checkout completion.
