# Changelog

## 0.13.0 - 2026-12-09

- **Breaking:** `BrowserMode` is `.externalBrowser` or `.inApp`, named for what
  opens. `.inAppPreferred` and `.inAppPersistent` are removed: use `.inApp`
  with `privateBrowsing: true` in place of `.inAppPreferred`, and `.inApp` in
  place of `.inAppPersistent`. `.inApp` presents `SFSafariViewController`,
  which lets a returning buyer stay signed in at the vendor.
- **Breaking:** `M2CCheckoutConfig` and `M2CSessionConfig` default to
  `.externalBrowser`, so checkout and shop sessions open in the device's
  default browser unless you set `browserMode`. The default browser can return
  only to a custom scheme the app registers in `CFBundleURLTypes`, or to a
  Universal Link. Forward the return URL with `handleOpenURL` or
  `handleUserActivity`. "App Store rules for external checkout" in the README
  explains the default.
- **Breaking:** `M2CCheckoutClient` fails with `invalidRequest` when a custom
  return scheme is not registered in the app's `CFBundleURLTypes`, at creation
  or at `start` for return URLs supplied on the request. This applies to
  `.externalBrowser` and to `.inApp` without `privateBrowsing`, where the
  browser could not hand the buyer back to the app. HTTPS returns are not
  checked. The check reads the main bundle, so a unit test the app does not
  host must use HTTPS return URLs.
- Private browsing is opt-in through `M2CCheckoutConfig.privateBrowsing` and
  applies to checkout only. It requires `.inApp` and custom-scheme return URLs.
  `privateBrowsing` with `.externalBrowser`, or with an HTTPS success or cancel
  URL, fails with `invalidRequest` instead of opening a non-private browser.
- Document the StoreKit calls an app makes before the SDK where Apple runs an
  external purchase program. The SDK shows no disclosure and calls no StoreKit
  API.

## 0.12.0 - 2026-10-18

- **Breaking:** `AuctionRequest` requires `productID`; `transactionValue`
  and `description` are removed. Register products in Dashboard > Products.
  Quantity defaults to one; currency selects a configured product price.
- **Breaking:** `FallbackContext` replaces `transactionValue`, `currency`,
  and `description` with `productID` and `quantity`. Update fallback handlers
  to map product IDs to StoreKit products.
- Live and test share the catalog. Fulfill from verified merchant webhooks.

## 0.11.1 - 2026-10-12

- Release completed status-read capacity before delivering success or failure,
  so immediate polling and backstop reads can reuse the last available slot.
  Canceled reads retain their slot until the underlying operation finishes.
- Ensure cancellation and timeout tests drain their background status reads,
  with explicit capacity checks to diagnose test isolation failures.

## 0.11.0 - 2026-10-05

- Polling and recovery retain one read permit per primary or backstop request,
  allowing healthy reads while earlier cancellation-insensitive reads finish.
- Opt-in status backstops now handle retryable primary failures and saved URL
  recovery. Short ambiguous-return polls reserve a bounded final backstop read.
- Preserve primary results, actionable errors, task cancellation, and existing
  recovery cleanup. Clarify reconciliation before retrying an uncertain payment.
- Document registered mobile HTTP(S) return origins for checkout and shop sessions.

## 0.10.0 - 2026-10-01

- **Breaking:** `reference` must be an opaque ID: 1-128 ASCII letters, digits,
  `.`, `_`, `:` or `-` after trimming. The SDK now rejects anything else
  client-side instead of sending it; M2C rejects it with `400` either way.
- **Breaking:** Plain-HTTP checkout URLs qualify for the loopback exception only
  when the raw URL text names a loopback host. Percent-encoded hosts and URLs
  with more than one userinfo separator are now rejected.
- M2C now accepts only its fixed segment list (`new_customer`,
  `returning_customer`, `guest`, `verified`, `subscriber`, `trial`, `lapsed`,
  `high_value`) and reduces `referrer` to its origin. The SDK passes segments
  through unchanged, so the list can grow without an SDK release.

## 0.9.0 - 2026-08-30

- Added `M2CShopSessionClient`, return-driven in-app Safari dismissal, immutable
  session handles, and one-shot strict status reads.
- Added the shared session-status vectors and `sessionNotFound` error code.

## 0.8.2 - 2026-08-25

- Aligned the checkout SDK release train and documented the browser-tab session
  bridge. No native shop-session API was added.

## 0.8.1 - 2026-07-29

- Removed the standalone support, security, and contribution documents and
  their README links. No runtime behavior changed in this release.

## 0.8.0 - 2026-07-29

- Aligned the iOS checkout SDK with the browser, Android, and Unity release
  train at version 0.8.0.
- Initial headless iOS checkout client.
- Backend and publishable-key starts, status polling, browser returns, recovery,
  and merchant-owned native billing fallback.
- Automatic external-browser lifecycle return detection, bounded dismissal
  reconciliation, strict callback matching, and merchant status URL handling.
- Opt-in persistence-preferred `SFSafariViewController` checkout with an explicit
  merchant presentation host and return-versus-dismissal reconciliation.
