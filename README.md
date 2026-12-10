# M2C Checkout for iOS

For HTTPS checkout or shop-session returns, register each exact origin under
**Mobile return origins** on the publishable key in Credentials. The SDK requires
HTTPS with both live and test keys; HTTP return URLs, including loopback, are not
supported. Empty registration blocks HTTPS returns. Paths and queries belong in
the return URL, not the origin registration. Custom schemes remain separately
registered and can be used for local testing.

Shop sessions use the sibling `M2CShopSessionClient`. They create one vendor
storefront browsing session, launch it without waiting for a return, and offer
an optional one-shot status read. Purchases remain authoritative through your
signed merchant webhook.

`M2CCheckout` is the headless iOS checkout SDK. It supports backend-created
checkout sessions and mobile publishable-key auctions on iOS 14 and newer.
Add `https://github.com/m2cmarkets/m2c-checkout-ios.git` in Swift Package
Manager, select the `M2CCheckout` product, choose a released semantic version,
and import `M2CCheckout`.

Current version: `0.13.0`.

See [DEPLOYMENT.md](DEPLOYMENT.md) for the complete dashboard, return-routing,
status-endpoint, release-build, and TestFlight or App Store deployment setup.

## Test app

Open `Examples/CheckoutSample/CheckoutSample.xcodeproj` to run the local-package
smoke-test app. Enter a `pub_test_` key whose registered mobile return scheme is
`m2csample`, then use it to start checkout, exercise an eligible billing
fallback, resume an interrupted flow, or recheck the last request's status.
The on-screen log shows every SDK state and terminal result. Use sandbox data
only.

```swift
let returnURLs = ReturnURLs(
    success: URL(string: "mygame://checkout/return")!,
    cancel: URL(string: "mygame://checkout/cancel")!
)

let client = try M2CCheckoutClient(
    config: .init(
        publishableKey: "pub_test_...",
        returnURLs: returnURLs,
        statusSource: .m2c
    )
)

let result = try await client.start(
    request: .init(
        productID: "gems_100",
  quantity: 1,
        reference: "order_123"
    ),
    presentationContext: presentationProvider
)
```

Forward custom-scheme and Universal Link returns from the app or scene delegate.
Checkout opens in the device's default browser by default, so these calls are
how the SDK learns that the buyer came back:

```swift
M2CCheckoutClient.handleOpenURL(url, returnURLs: returnURLs)
M2CCheckoutClient.handleUserActivity(userActivity, returnURLs: returnURLs)
```

For custom-scheme returns, register the scheme in the app target's
`CFBundleURLTypes`:

```xml
<key>CFBundleURLTypes</key>
<array>
  <dict>
    <key>CFBundleURLSchemes</key>
    <array>
      <string>mygame</string>
    </array>
  </dict>
</array>
```

The default browser and the in-app Safari view can return only through a
registered scheme, so the client fails with `invalidRequest` when a custom
return scheme is missing from `CFBundleURLTypes`. A `privateBrowsing` session
and HTTPS returns need no registration. The check reads the main bundle, so a
process whose main bundle is not your app, such as a unit test the app does not
host, rejects every custom return scheme. Create the client from an app-hosted
test, or use HTTPS return URLs there.

The SDK observes background and active lifecycle events for external-browser
returns. The `notifyDidEnterBackground()` and `notifyDidBecomeActive()` methods
remain available for unusual lifecycle bridges, but normal UIKit and SwiftUI
apps do not need to call them. Universal Links require an Associated Domains
entitlement and matching AASA paths for both the success and cancel URLs.

Call `tryResume()` after recreating the client at app launch. A pending recovery
must be resumed before `start`; a new start fails with `invalidRequest` instead
of replacing the earlier checkout record.

The M2C status backstop is opt-in: set `statusBackstop.enabled` and supply a
publishable key. URL and callback primaries keep precedence. Processing or
retryable primary errors become eligible after `statusBackstop.threshold`;
actionable errors and task cancellation propagate. Short ambiguous-return polls
reserve time for one final M2C read within their existing timeout, even before
that threshold. Recovery uses the saved URL template as its primary.

`canceled` and `pendingTimeout` describe the client flow, not proof that payment
did not happen. Dismissal, a cancel return, or timeout clears SDK recovery state
and permits another explicit checkout; task cancellation after exposure keeps
recovery and blocks another start until `tryResume()` resolves it. Keep the
original request ID on your backend and reconcile that payment before retrying
the same logical order. Deduplicate fulfillment by order as well as webhook
event, and distinguish a new intended purchase from a retry of an uncertain one.
Status recovery never invokes the merchant's native payment fallback.

## Shop sessions

```swift
let sessions = try M2CShopSessionClient(
    config: M2CSessionConfig(publishableKey: "pub_test_...")
)

do {
    let handle = try await sessions.startShopSession(
        ShopSessionRequest(
            currency: "USD",
            returnURL: URL(string: "mygame://shop/closed")
        ),
        from: presentingViewController
    )
    let status = try await sessions.readShopSessionStatus(sessionID: handle.sessionID)
    print("\(status.completedPurchases) purchases reported")
} catch let error as M2CCheckoutError {
    // Show the game's built-in store as the natural fallback.
}
```

Forward the session return from the app or scene delegate. A matching return
dismisses the SDK-owned in-app Safari controller. It is not classified as a
purchase result.

```swift
M2CShopSessionClient.handleOpenURL(url)
M2CShopSessionClient.handleUserActivity(userActivity)
```

For live sessions, M2C forwards the normalized `segments` and `returnURL` values
verbatim to every eligible bidding vendor, not only the winner. Segments must
come from M2C's fixed list (`SupportedSegment` in `openapi.yaml`); any other
value is rejected. Treat every eligible vendor as a third-party recipient.
Never include personal or sensitive customer attributes, secrets, or session
tokens in the return URL, and keep it token-free.
If you provide a custom-scheme URL, register its scheme on the mobile
publishable key and in your app target. The SDK does not classify it as success
or cancel and does not refresh status automatically. After forwarding the link,
refresh entitlements from your backend. Use a route distinct from checkout
returns. A session-only integration does not need checkout return URLs, polling,
persistence, or fallback configuration.

Shop-session browser behavior differs from the checkout return flow described
below. The default, `.externalBrowser`, opens the device's default browser.
`.inApp` presents `SFSafariViewController` when you pass a presenter and opens
the default browser when you pass none. Shop sessions are never private: both
surfaces can keep vendor website data, and `privateBrowsing` does not apply to
them. The SDK cannot read or manipulate browser-managed data, so test the vendor
and device combinations you intend to support.

## Checkout browser modes

`browserMode` selects what opens. `privateBrowsing` is a separate switch and is
off by default.

| `browserMode` | `privateBrowsing` | What opens | Browser state |
|---|---|---|---|
| `.externalBrowser` (default) | `false` | The device's default browser | The browser's normal state, including any vendor sign-in the buyer already has there. |
| `.inApp` | `false` | `SFSafariViewController` | Website data the system keeps for this app's in-app Safari view, so a returning buyer can stay signed in at the vendor. That data is per app and is not shared with Safari. |
| `.inApp` | `true` | Private `ASWebAuthenticationSession` | Starts without saved website data and keeps none afterwards. Requires custom-scheme return URLs. |

With the default browser the app moves to the background and the SDK cannot see
the redirect. The buyer returns through your custom scheme or Universal Link,
and the app must forward that URL with `handleOpenURL` or `handleUserActivity`
as shown above. When the buyer comes back without a return URL, the SDK polls
the status source for the outcome.

`privateBrowsing` is opt-in. It requires `browserMode: .inApp` and custom-scheme
success and cancel URLs, because a private session can only return through a
custom scheme. Any other combination fails with `invalidRequest` when the client
is created, or at `start` for return URLs supplied on the request. The SDK never
opens a non-private browser in its place.

With `.inApp`, custom-scheme success and cancel URLs must use the same scheme.
All modes require an `M2CCheckoutPresentationContextProviding` object. `.inApp`
without `privateBrowsing` presents from its explicit
`checkoutPresentingViewController`; provide the currently visible controller
rather than making the SDK infer one from global windows.

The default browser and the in-app Safari view may leave vendor-controlled
website data on the device. The SDK cannot read or manipulate that data.
Retention, AutoFill, and wallet availability depend on the vendor page, device,
region, and OS. Test each intended vendor and device combination before
describing remember-me, AutoFill, or wallet support.

The SDK never grants an entitlement. Fulfill purchases only from M2C's signed
server webhook. `fallbackStarted` means the merchant's native billing handler
accepted responsibility; it does not mean a StoreKit purchase completed.

## Privacy and data handling

The SDK contains no advertising, cross-app tracking, fingerprinting, or device-ID
code. For client-initiated checkout it sends the transaction context supplied by
the app to M2C and uses the connection IP for server-side country resolution. It
stores only purchase-scoped recovery data in `UserDefaults` and clears that state
after the flow is resolved. A merchant status URL is called only when the app
configures one.

The package includes `PrivacyInfo.xcprivacy`, declaring the SDK's transaction
context and required-reason use of `UserDefaults`. Your app remains responsible
for its complete App Privacy disclosure, privacy notice, retention behavior, and
the behavior of every other component it ships. That review includes vendor
website data retained by the default browser or the in-app Safari view even
though the SDK cannot access it. Review the actual integration and applicable
requirements rather than copying a generic disclosure answer.

## App Store rules for external checkout

The SDK is checkout transport, not a determination that external checkout is
permitted. It shows no disclosure of its own and calls no StoreKit API.

Where Apple runs an external purchase program for a storefront, the app does
the StoreKit work before calling the SDK: check
`ExternalPurchaseCustomLink.isEligible`, show Apple's disclosure sheet with
`showNotice`, and request an external purchase token with `token(for:)` for
your backend to report the purchase with. Apple's calls take no URL and the app
opens the link afterward, so call `start` once the player continues. On some
storefronts and iOS versions Apple has the app build the sheet from Apple's
design instead. Apple's older link entitlement opens a fixed URL declared in
`Info.plist`, which a per-checkout vendor URL cannot satisfy.

Those programs set rules the SDK cannot meet for you. Several require Apple's
in-app purchase to be offered at the same time and as prominently as the
external option, which the native billing fallback alone does not do. They
restrict or gate link-outs for minors, set requirements for the payment
provider, and charge a commission on linked purchases. Some require the link to
open in a web browser app, which is the default `browserMode`; check the terms
for each storefront you ship to before choosing `.inApp`.

The rules vary by storefront, product category, and program, and they are still
changing. Compliance for your category, region, and storefront stays your
responsibility: confirm that each use is permitted and complete any required
entitlement, disclosure, or alternative-billing work before enabling it. Native
billing fallback remains the merchant's own StoreKit integration.

Client-initiated checkout uses your product ID, such as `gems_100`, registered in Dashboard > Products for the key's account. Products, prices, and availability are shared across live and test; credentials, routing, and transactions remain separate. Product IDs are case-sensitive: 1-128 ASCII letters, digits, `.`, `_`, `:` or `-`, starting with a letter or digit. Pass optional currency (`currency` in web, iOS and Android; `Currency` in Unity) to select a configured price; it is required when the product has multiple active currencies and must be an uppercase supported ISO 4217 code. Quantity defaults to one and cannot exceed the configured maximum. M2C resolves the amount and description. Price edits keep your product ID stable and apply to new checkouts in both modes. Generated database and price IDs stay internal. Secret-key backend checkout supports either the same product IDs or raw server-calculated pricing; do not combine product IDs with raw amounts or descriptions. Fulfill from the signed webhook's `catalog_purchase` snapshot; a client reference is not buyer authentication.
