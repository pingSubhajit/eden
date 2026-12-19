# Commerce Merchandising Pages

## Shared Responsibility

Commerce merchandising pages help shoppers discover, compare, evaluate, and save real products before checkout. Price, availability, variants, delivery expectations, policies, and customer reviews must come from authoritative commerce systems rather than static copy.

## Modes

- **`commerce-catalog`:** Category-aware browse, keyword search, faceted filtering, sorting, merchandising slots, pagination, and helpful empty or zero-result states.
- **`commerce-product`:** One purchasable SKU or variant family with media gallery, variant selectors, live price and currency, stock status, delivery expectations, return policies, verified reviews, and add-to-cart or buy actions.
- **`wishlist`:** Persistent saved products that clearly communicate sign-in vs local persistence, stock changes, price deltas since save, variant validity, and move-to-cart actions.

## Boundaries

- Own pre-checkout product discovery, evaluation, and saved-item lists (`commerce-catalog`, `commerce-product`, `wishlist`) on `public-web` (and `web-app` for signed-in `wishlist`).
- Route `cart`, `checkout`, `order-confirmation`, and `order-tracking` execution to `commerce-checkout.md`.
- Route multi-seller or non-merchant discovery to `marketplace-directory.md`, and internal back-office inventory or SKU management to `collection.md`, `detail.md`, and `create-edit.md`.

## Sections

- **Core:** Catalog search/filter bar and product grid (`commerce-catalog`), product media, price, variant selection, availability, and primary purchase CTA (`commerce-product`), or saved product list with move-to-cart (`wishlist`).
- **Common:** Category navigation, breadcrumb trail, trust and shipping/return assurances, customer reviews, specifications, and size/fit or compatibility guidance.
- **Conditional:** Announcement banners for verified promotions, comparison drawers, recently viewed items, back-in-stock notifications, and product FAQ.

## Product Adaptation

- **Ecommerce:** Emphasize variant availability, size/color swatches, fulfillment speed, shipping thresholds, and cross-sell compatibility.
- **Marketplace (merchant-of-record hybrid):** Clarify fulfillment owner, seller warranty, and return handler per SKU when multiple fulfillment sources exist.

## States, Accessibility & Compliance

- Handle out-of-stock variants, discontinued SKUs, currency/locale switching, stale cache price discrepancies, and empty filter or wishlist states with clear recovery paths.
- Meet WCAG 2.2 AA: keyboard-accessible variant swatches, non-obscured sticky focus (`2.4.11`), `>=24x24px` target sizes (`2.5.8`), `aria-live` price/stock announcements, and `prefers-reduced-motion` gallery controls.
- Enforce **FTC 16 CFR Part 465** truthful review compliance: prohibit fake, AI-generated, or undisclosed insider reviews, clearly label incentivized reviews, and never suppress negative reviews or manipulate aggregate ratings; prohibit fabricated countdown timers or fake scarcity counts.

## Structured Data & Indexing

- Emit `Product` + `Offer` (price, currency, availability, shipping/return policy) + `AggregateRating` / `Review` Schema.org JSON-LD on `commerce-product`, and `CollectionPage` / `ItemList` on canonical `commerce-catalog` pages.
- Guard crawl budget with self-referencing canonicals on valid products and clean category pages; apply `noindex` (or canonicalization) to multi-facet filter combinations, internal search results, sort permutations, and user-specific `wishlist` routes—never leak `noindex` onto valid canonical products.

## Components & Verification

- **Bricks:** `accordion`, `announcement-banner`, `breadcrumb`, `card`, `carousel`, `cta-section`, `faq-section`, `grid`, `list`, `modal`, `navigation-menu`, `sidebar`, `tabs`, `task-input`, `testimonials`, `trust-signals`
- **Avoid:** `carousel` (wishlist only)
- **Verify:** Variant-to-inventory races, currency and locale formatting, review disclosure labels, canonical vs. faceted `noindex` headers, wishlist auth/guest merge, and small-screen add-to-cart ergonomics.
