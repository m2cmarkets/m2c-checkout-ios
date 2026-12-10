import AuthenticationServices
import Foundation
import SafariServices
import UIKit
import XCTest
@testable import M2CCheckout

@MainActor
final class ConfigTests: XCTestCase {
    private let returns = ReturnURLs(
        success: URL(string: "mygame://checkout/return")!,
        cancel: URL(string: "mygame://checkout/cancel")!
    )

    // The test bundle registers no URL types, so the public initializer would
    // reject every custom return scheme. Rejection tests pass the schemes as
    // registered so only the rule under test can throw.
    private let registered: Set<String> = ["mygame"]

    func testM2CStatusRequiresPublishableKey() {
        XCTAssertThrowsError(
            try M2CCheckoutClient(
                config: .init(returnURLs: returns, statusSource: .m2c),
                registeredURLSchemes: registered
            )
        )
    }

    func testURLStatusAcceptsBackendModeWithoutKey() {
        XCTAssertNoThrow(
            try M2CCheckoutClient(
                config: .init(
                    returnURLs: returns,
                    statusSource: .url(template: "https://merchant.example/status/{request_id}")
                ),
                registeredURLSchemes: ["mygame"]
            )
        )
    }

    func testSubscribeIsExplicitlyRejected() {
        XCTAssertThrowsError(
            try M2CCheckoutClient(
                config: .init(returnURLs: returns, statusSource: .subscribe),
                registeredURLSchemes: registered
            )
        )
    }

    func testUnsafePollPoliciesAreRejected() {
        let policies = [
            PollPolicy(timeout: 0, delays: [0]),
            PollPolicy(timeout: .nan, delays: [0]),
            PollPolicy(timeout: .infinity, delays: [0]),
            PollPolicy(timeout: 2_147_483.648, delays: [0]),
            PollPolicy(timeout: 1, delays: [-1]),
            PollPolicy(timeout: 1, delays: [.nan]),
            PollPolicy(timeout: 1, delays: [2_147_483.648])
        ]
        for policy in policies {
            XCTAssertThrowsError(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: returns,
                        statusSource: .callback { _ in .processing },
                        poll: policy
                    ),
                    registeredURLSchemes: registered
                )
            ) { error in
                XCTAssertEqual((error as? M2CCheckoutError)?.code, .invalidRequest)
            }
        }
    }

    func testAmbiguousReturnURLsAreRejected() {
        let pairs = [
            ReturnURLs(
                success: URL(string: "mygame://checkout/return?outcome=success")!,
                cancel: URL(string: "mygame://checkout/return?outcome=cancel")!
            ),
            ReturnURLs(
                success: URL(string: "mygame://checkout/return/complete")!,
                cancel: URL(string: "mygame://checkout/return")!
            )
        ]
        for pair in pairs {
            XCTAssertThrowsError(
                try M2CCheckoutClient(
                    config: .init(returnURLs: pair, statusSource: .callback { _ in .processing }),
                    registeredURLSchemes: registered
                )
            )
        }
    }

    func testInAppModeRequiresOneCustomReturnScheme() {
        for privateBrowsing in [false, true] {
            XCTAssertThrowsError(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: ReturnURLs(
                            success: URL(string: "success-app://checkout/return")!,
                            cancel: URL(string: "cancel-app://checkout/cancel")!
                        ),
                        statusSource: .callback { _ in .processing },
                        browserMode: .inApp,
                        privateBrowsing: privateBrowsing
                    ),
                    registeredURLSchemes: ["success-app", "cancel-app"]
                )
            )
        }
    }

    // The default browser and the Safari view can only return through a scheme
    // the app registered; the private session and https returns need none.
    func testCustomReturnSchemeMustBeRegisteredOutsideThePrivateSession() {
        let httpsReturns = ReturnURLs(
            success: URL(string: "https://merchant.example/checkout/return")!,
            cancel: URL(string: "https://merchant.example/checkout/cancel")!
        )
        for mode in [BrowserMode.externalBrowser, .inApp] {
            XCTAssertThrowsError(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: returns,
                        statusSource: .callback { _ in .processing },
                        browserMode: mode
                    ),
                    registeredURLSchemes: ["othergame"]
                )
            ) { error in
                let checkoutError = error as? M2CCheckoutError
                XCTAssertEqual(checkoutError?.code, .invalidRequest)
                XCTAssertEqual(
                    checkoutError?.message,
                    "return URL scheme mygame is not registered in the app's CFBundleURLTypes, so the browser cannot return to the app"
                )
            }
            XCTAssertNoThrow(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: returns,
                        statusSource: .callback { _ in .processing },
                        browserMode: mode
                    ),
                    registeredURLSchemes: ["MyGame"]
                )
            )
            XCTAssertNoThrow(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: httpsReturns,
                        statusSource: .callback { _ in .processing },
                        browserMode: mode
                    ),
                    registeredURLSchemes: []
                )
            )
        }
        XCTAssertThrowsError(
            try M2CCheckoutClient(
                config: .init(
                    returnURLs: ReturnURLs(
                        success: URL(string: "mygame://checkout/return")!,
                        cancel: URL(string: "othergame://checkout/cancel")!
                    ),
                    statusSource: .callback { _ in .processing }
                ),
                registeredURLSchemes: ["mygame"]
            )
        ) { error in
            XCTAssertEqual((error as? M2CCheckoutError)?.code, .invalidRequest)
        }
        XCTAssertNoThrow(
            try M2CCheckoutClient(
                config: .init(
                    returnURLs: returns,
                    statusSource: .callback { _ in .processing },
                    browserMode: .inApp,
                    privateBrowsing: true
                ),
                registeredURLSchemes: []
            )
        )
    }

    func testRegisteredSchemesAreReadFromTheBundleURLTypes() {
        let urlTypes: [[String: Any]] = [
            ["CFBundleURLName": "checkout", "CFBundleURLSchemes": ["mygame", "mygame-dev"]],
            ["CFBundleURLName": "no-schemes"],
            ["CFBundleURLSchemes": ["other"]]
        ]

        XCTAssertEqual(
            M2CCheckoutClient.urlSchemes(fromURLTypes: urlTypes),
            ["mygame", "mygame-dev", "other"]
        )
        XCTAssertEqual(M2CCheckoutClient.urlSchemes(fromURLTypes: nil), [])
    }

    // Every other test injects the registered schemes, so only this one fails
    // if the public initializer stops reading them from the app bundle. The
    // test host registers no URL types, so a custom return scheme must throw.
    func testPublicInitializerChecksTheSchemesInTheMainBundle() {
        XCTAssertThrowsError(
            try M2CCheckoutClient(
                config: .init(returnURLs: returns, statusSource: .callback { _ in .processing })
            )
        ) { error in
            let checkoutError = error as? M2CCheckoutError
            XCTAssertEqual(checkoutError?.code, .invalidRequest)
            XCTAssertEqual(
                checkoutError?.message,
                "return URL scheme mygame is not registered in the app's CFBundleURLTypes, so the browser cannot return to the app"
            )
        }
    }

    func testDefaultsOpenTheDefaultBrowserWithoutPrivateBrowsing() {
        let checkout = M2CCheckoutConfig(
            returnURLs: returns,
            statusSource: .callback { _ in .processing }
        )
        XCTAssertEqual(checkout.browserMode, .externalBrowser)
        XCTAssertFalse(checkout.privateBrowsing)
        XCTAssertEqual(
            M2CSessionConfig(publishableKey: "pub_test_key").browserMode,
            .externalBrowser
        )
    }

    func testPresentationRoutesCoverEveryModeAndReturnType() throws {
        let httpsReturn = URL(string: "https://merchant.example/checkout/return")!
        let customReturn = URL(string: "mygame://checkout/return")!

        for callbackURL in [httpsReturn, customReturn] {
            XCTAssertEqual(
                try browserPresentationRoute(
                    callbackURL: callbackURL,
                    mode: .externalBrowser,
                    privateBrowsing: false
                ),
                .external
            )
            XCTAssertEqual(
                try browserPresentationRoute(
                    callbackURL: callbackURL,
                    mode: .inApp,
                    privateBrowsing: false
                ),
                .safariViewController
            )
        }
        XCTAssertEqual(
            try browserPresentationRoute(
                callbackURL: customReturn,
                mode: .inApp,
                privateBrowsing: true
            ),
            .authenticationSession
        )
    }

    func testPrivateBrowsingNeverRoutesToAnotherSurface() {
        let httpsReturn = URL(string: "https://merchant.example/checkout/return")!
        let customReturn = URL(string: "mygame://checkout/return")!

        XCTAssertThrowsError(
            try browserPresentationRoute(
                callbackURL: httpsReturn,
                mode: .inApp,
                privateBrowsing: true
            )
        ) { error in
            XCTAssertEqual((error as? M2CCheckoutError)?.code, .invalidRequest)
        }
        for callbackURL in [httpsReturn, customReturn] {
            XCTAssertThrowsError(
                try browserPresentationRoute(
                    callbackURL: callbackURL,
                    mode: .externalBrowser,
                    privateBrowsing: true
                )
            ) { error in
                XCTAssertEqual((error as? M2CCheckoutError)?.code, .invalidRequest)
            }
        }
    }

    func testPrivateBrowsingConfigRejectsExternalBrowserAndHTTPSReturns() {
        let httpsReturns = ReturnURLs(
            success: URL(string: "https://merchant.example/checkout/return")!,
            cancel: URL(string: "https://merchant.example/checkout/cancel")!
        )
        let mixedReturns = ReturnURLs(
            success: URL(string: "mygame://checkout/return")!,
            cancel: URL(string: "https://merchant.example/checkout/cancel")!
        )
        let rejected: [(ReturnURLs, BrowserMode, String)] = [
            (returns, .externalBrowser, "privateBrowsing requires browserMode .inApp"),
            (
                httpsReturns,
                .inApp,
                "privateBrowsing requires custom-scheme return URLs; an https return URL cannot return to a private session"
            ),
            (
                mixedReturns,
                .inApp,
                "privateBrowsing requires custom-scheme return URLs; an https return URL cannot return to a private session"
            )
        ]
        for (returnURLs, mode, message) in rejected {
            XCTAssertThrowsError(
                try M2CCheckoutClient(
                    config: .init(
                        returnURLs: returnURLs,
                        statusSource: .callback { _ in .processing },
                        browserMode: mode,
                        privateBrowsing: true
                    )
                )
            ) { error in
                let checkoutError = error as? M2CCheckoutError
                XCTAssertEqual(checkoutError?.code, .invalidRequest)
                XCTAssertEqual(checkoutError?.message, message)
            }
        }
        XCTAssertNoThrow(
            try M2CCheckoutClient(
                config: .init(
                    returnURLs: returns,
                    statusSource: .callback { _ in .processing },
                    browserMode: .inApp,
                    privateBrowsing: true
                )
            )
        )
        XCTAssertNoThrow(
            try M2CCheckoutClient(
                config: .init(
                    returnURLs: httpsReturns,
                    statusSource: .callback { _ in .processing },
                    browserMode: .inApp
                )
            )
        )
    }

    func testPersistentPresentationRejectsMissingVisibleHost() async {
        let presenter = SystemBrowserPresenter()
        do {
            _ = try await presenter.open(
                checkoutURL: URL(string: "https://vendor.example/pay")!,
                callbackURL: URL(string: "mygame://checkout/return")!,
                mode: .inApp,
                privateBrowsing: false,
                presentationContext: DetachedPresentationProvider(),
                onExposed: {}
            )
            XCTFail("expected presentation failure")
        } catch let error as M2CCheckoutError {
            XCTAssertEqual(error.code, .invalidRequest)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testPersistentPresentationRejectsTransitioningHost() async {
        let host = DismissingCheckoutViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let driver = TestSafariPresentationDriver()
        let presenter = SystemBrowserPresenter(safariPresentationDriver: driver)

        do {
            _ = try await presenter.open(
                checkoutURL: URL(string: "https://vendor.example/pay")!,
                callbackURL: URL(string: "mygame://checkout/return")!,
                mode: .inApp,
                privateBrowsing: false,
                presentationContext: AttachedPresentationProvider(host: host),
                onExposed: {}
            )
            XCTFail("expected presentation failure")
        } catch let error as M2CCheckoutError {
            XCTAssertEqual(error.code, .invalidRequest)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertNil(driver.capturedViewController)
    }

    func testPersistentPresentationReconcilesSafariDismissalRace() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }

        let presentation = await startPersistentPresentation(
            callbackURL: URL(string: "mygame://checkout/return")!
        )
        defer { presentation.window.isHidden = true }
        let safari = try XCTUnwrap(
            presentation.driver.capturedViewController
        )
        presentation.driver.recordUserDismissal()
        presentation.presenter.safariViewControllerDidFinish(safari)

        switch try await presentation.result.value {
        case .ambiguous:
            break
        case .returned, .dismissed:
            XCTFail("Safari dismissal must reconcile the return race")
        }
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(presentation.driver.isPresented)
    }

    func testPersistentPresentationReceivesCustomSchemeReturn() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }
        let returns = ReturnURLs(
            success: URL(string: "mygame://checkout/return")!,
            cancel: URL(string: "mygame://checkout/cancel")!
        )
        let returnedURL = URL(
            string: "mygame://checkout/return?request_id=req_custom_presenter"
        )!
        ProcessCoordinator.shared.bindReturn(
            requestID: "req_custom_presenter",
            returnURLs: returns
        )
        let presentation = await startPersistentPresentation(callbackURL: returns.success)
        defer { presentation.window.isHidden = true }
        let safari = try XCTUnwrap(
            presentation.driver.capturedViewController
        )

        XCTAssertTrue(M2CCheckoutClient.handleOpenURL(returnedURL, returnURLs: returns))
        switch try await presentation.result.value {
        case .returned(let url):
            XCTAssertEqual(url, returnedURL)
        case .dismissed, .ambiguous:
            XCTFail("expected custom-scheme return")
        }
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(presentation.driver.isPresented)
    }

    func testPersistentPresentationReceivesUniversalLinkReturn() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }
        let returns = ReturnURLs(
            success: URL(string: "https://merchant.example/checkout/return")!,
            cancel: URL(string: "https://merchant.example/checkout/cancel")!
        )
        let returnedURL = URL(
            string: "https://merchant.example/checkout/return?request_id=req_link_presenter"
        )!
        ProcessCoordinator.shared.bindReturn(
            requestID: "req_link_presenter",
            returnURLs: returns
        )
        let presentation = await startPersistentPresentation(callbackURL: returns.success)
        defer { presentation.window.isHidden = true }
        let safari = try XCTUnwrap(
            presentation.driver.capturedViewController
        )
        let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        activity.webpageURL = returnedURL

        XCTAssertTrue(M2CCheckoutClient.handleUserActivity(activity, returnURLs: returns))
        switch try await presentation.result.value {
        case .returned(let url):
            XCTAssertEqual(url, returnedURL)
        case .dismissed, .ambiguous:
            XCTFail("expected Universal Link return")
        }
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(presentation.driver.isPresented)
    }

    func testPersistentPresentationCancellationSettlesAndReleasesDelegate() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }
        let presentation = await startPersistentPresentation(
            callbackURL: URL(string: "mygame://checkout/return")!
        )
        defer { presentation.window.isHidden = true }
        let safari = try XCTUnwrap(
            presentation.driver.capturedViewController
        )

        presentation.result.cancel()
        do {
            _ = try await presentation.result.value
            XCTFail("expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(presentation.driver.isPresented)
    }

    func testPersistentPresentationCancellationSettlesWhenExposureCallbackStalls() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }

        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let attempted = expectation(description: "Safari presentation attempted")
        let driver = TestSafariPresentationDriver(completesPresentation: false)
        driver.onPresentationAttempted = { attempted.fulfill() }
        let presenter = SystemBrowserPresenter(safariPresentationDriver: driver)
        let result = Task { @MainActor in
            try await presenter.open(
                checkoutURL: URL(string: "https://vendor.example/pay")!,
                callbackURL: URL(string: "mygame://checkout/return")!,
                mode: .inApp,
                privateBrowsing: false,
                presentationContext: AttachedPresentationProvider(host: host),
                onExposed: { XCTFail("stalled presentation must not be exposed") }
            )
        }
        defer { result.cancel() }
        await fulfillment(of: [attempted], timeout: 2)
        let safari = try XCTUnwrap(driver.capturedViewController)

        result.cancel()
        do {
            _ = try await result.value
            XCTFail("expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(driver.isPresented)
    }

    func testPersistentPresentationRefusalFailsWithoutCompletion() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }

        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let settled = expectation(description: "refused Safari presentation settled")
        let driver = TestSafariPresentationDriver(
            completesPresentation: false,
            activatesPresentation: false
        )
        let presenter = SystemBrowserPresenter(safariPresentationDriver: driver)
        let result = Task { @MainActor () -> Error? in
            defer { settled.fulfill() }
            do {
                _ = try await presenter.open(
                    checkoutURL: URL(string: "https://vendor.example/pay")!,
                    callbackURL: URL(string: "mygame://checkout/return")!,
                    mode: .inApp,
                    privateBrowsing: false,
                    presentationContext: AttachedPresentationProvider(host: host),
                    onExposed: { XCTFail("refused presentation must not be exposed") }
                )
                return nil
            } catch {
                return error
            }
        }
        await fulfillment(of: [settled], timeout: 2)
        result.cancel()

        let error = await result.value
        XCTAssertEqual((error as? M2CCheckoutError)?.code, .invalidRequest)
        let safari = try XCTUnwrap(driver.capturedViewController)
        XCTAssertNil(safari.delegate)
        XCTAssertFalse(driver.isPresented)
    }

    func testPersistentPresentationSurvivesBackgroundAndForeground() async throws {
        try ProcessCoordinator.shared.begin()
        defer { ProcessCoordinator.shared.finish() }
        let returns = ReturnURLs(
            success: URL(string: "mygame://checkout/return")!,
            cancel: URL(string: "mygame://checkout/cancel")!
        )
        let returnedURL = URL(
            string: "mygame://checkout/return?request_id=req_background_presenter"
        )!
        ProcessCoordinator.shared.bindReturn(
            requestID: "req_background_presenter",
            returnURLs: returns
        )
        let presentation = await startPersistentPresentation(callbackURL: returns.success)
        defer { presentation.window.isHidden = true }

        ProcessCoordinator.shared.didEnterBackground()
        ProcessCoordinator.shared.didBecomeActive()
        try await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertTrue(presentation.driver.isPresented)
        XCTAssertTrue(M2CCheckoutClient.handleOpenURL(returnedURL, returnURLs: returns))
        switch try await presentation.result.value {
        case .returned(let url):
            XCTAssertEqual(url, returnedURL)
        case .dismissed, .ambiguous:
            XCTFail("backgrounding must not settle an in-process Safari checkout")
        }
        XCTAssertFalse(presentation.driver.isPresented)
    }

    private func startPersistentPresentation(
        callbackURL: URL
    ) async -> (
        presenter: SystemBrowserPresenter,
        driver: TestSafariPresentationDriver,
        window: UIWindow,
        result: Task<BrowserOutcome, Error>
    ) {
        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        let exposed = expectation(description: "Safari checkout exposed")
        var didExpose = false
        let driver = TestSafariPresentationDriver()
        let presenter = SystemBrowserPresenter(safariPresentationDriver: driver)
        let result = Task { @MainActor in
            try await presenter.open(
                checkoutURL: URL(string: "https://vendor.example/pay")!,
                callbackURL: callbackURL,
                mode: .inApp,
                privateBrowsing: false,
                presentationContext: AttachedPresentationProvider(host: host),
                onExposed: {
                    didExpose = true
                    exposed.fulfill()
                }
            )
        }
        await fulfillment(of: [exposed], timeout: 2)
        if !didExpose {
            result.cancel()
            _ = try? await result.value
        }
        XCTAssertNotNil(driver.capturedViewController)
        XCTAssertTrue(driver.isPresented)
        return (presenter, driver, window, result)
    }
}

@MainActor
private final class DetachedPresentationProvider: NSObject,
    M2CCheckoutPresentationContextProviding {
    var checkoutPresentingViewController: UIViewController? { nil }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}

@MainActor
private final class AttachedPresentationProvider: NSObject,
    M2CCheckoutPresentationContextProviding {
    let checkoutPresentingViewController: UIViewController?

    init(host: UIViewController) {
        checkoutPresentingViewController = host
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}

@MainActor
private final class TestSafariPresentationDriver: SafariPresentationDriving {
    private(set) var capturedViewController: SFSafariViewController?
    private(set) var isPresented = false
    var onPresentationAttempted: (() -> Void)?
    private let completesPresentation: Bool
    private let activatesPresentation: Bool

    init(
        completesPresentation: Bool = true,
        activatesPresentation: Bool = true
    ) {
        self.completesPresentation = completesPresentation
        self.activatesPresentation = activatesPresentation
    }

    func present(
        _ controller: SFSafariViewController,
        from host: UIViewController,
        completion: @escaping () -> Void
    ) {
        capturedViewController = controller
        isPresented = activatesPresentation
        onPresentationAttempted?()
        if completesPresentation {
            completion()
        }
    }

    func dismiss(
        _ controller: SFSafariViewController,
        animated: Bool,
        completion: (() -> Void)?
    ) {
        XCTAssertTrue(controller === capturedViewController)
        isPresented = false
        completion?()
    }

    func isPresentationActive(
        _ controller: SFSafariViewController,
        from host: UIViewController
    ) -> Bool {
        isPresented && controller === capturedViewController
    }

    func recordUserDismissal() {
        isPresented = false
    }
}

@MainActor
private final class DismissingCheckoutViewController: UIViewController {
    override var isBeingDismissed: Bool { true }
}
