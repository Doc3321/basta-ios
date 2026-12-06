import UIKit
import XCTest

/// The launch smoke test (docs/runbooks/app-store-submission.md → 8): sign in with the review
/// account, turn on alerts from the one-time card, sell once at the till, and open the rating
/// ask from Settings, against the Debug build (production) on a fresh simulator.
///
/// The account comes ONLY from the environment: `xcodebuild` passes `TEST_RUNNER_REVIEW_EMAIL`,
/// `TEST_RUNNER_REVIEW_PASSWORD` and `TEST_RUNNER_REVIEW_CODE` to this runner as `REVIEW_EMAIL`,
/// `REVIEW_PASSWORD` and `REVIEW_CODE`. They are never typed with `typeText` (XCTest writes typed
/// text into the result bundle's activity log): each goes through the pasteboard and ⌘V, the
/// pasteboard is cleared right after, no screenshot is taken while one is on screen, failure
/// messages never include a field's value, and the scheme captures no automatic screenshots.
final class EponaBusinessUITests: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Hebrew, like the store screenshots; the labels below are the Hebrew copy.
        app.launchArguments += ["-AppleLanguages", "(he)", "-AppleLocale", "he_IL"]
    }

    override func tearDownWithError() throws {
        UIPasteboard.general.items = []
    }

    // MARK: the smoke test

    func testLaunchSmoke() throws {
        let account = try reviewAccount()
        // The system's notification prompt, whichever language the simulator speaks.
        let monitor = addUIInterruptionMonitor(withDescription: "Notifications") { alert in
            Self.allow(alert)
        }
        defer { removeUIInterruptionMonitor(monitor) }

        app.launch()
        step("1 Sign in") {
            signIn(account)
            snapshot("1-signed-in")
        }
        step("2 Turn on alerts") {
            let enable = app.buttons["pushPrimer.enable"]
            XCTAssertTrue(enable.waitForExistence(timeout: 20), "The \"turn on alerts\" card did not appear")
            snapshot("2a-alerts-card")
            enable.tap()
            acceptNotificationPrompt()
            XCTAssertTrue(waitGone(enable, timeout: 10), "The alerts card stayed after \"הפעלה\"")
            snapshot("2b-alerts-on")
        }
        step("3 One sale at the till") {
            openTill()
            let add = app.buttons.matching(identifier: "sale.tile.add").firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 30), "No product tile to sell on the till")
            snapshot("3a-till")
            add.tap()
            let cash = app.buttons["sale.pay.cash"]
            XCTAssertTrue(cash.waitForExistence(timeout: 10), "No cash button on the till")
            XCTAssertTrue(waitEnabled(cash, timeout: 10), "The cash button stayed disabled after adding a product")
            cash.tap()
            let saved = app.staticTexts["sale.lastSaved"]
            let queued = app.staticTexts["sale.lastQueued"]
            XCTAssertTrue(saved.waitForExistence(timeout: 30),
                          queued.exists ? "The sale was queued offline instead of saved" : "The sale was not confirmed (\"המכירה נשמרה\")")
            snapshot("3b-sale-saved")
        }
        step("4 Settings → \"דרגו את האפליקציה\"") {
            openSettings()
            let rate = element("settings.rateApp")
            XCTAssertTrue(scrollTo(rate), "\"דרגו את האפליקציה\" is not in Settings")
            snapshot("4a-settings")
            rate.tap()
            for n in 1...5 {
                XCTAssertTrue(app.buttons["rating.star.\(n)"].waitForExistence(timeout: 10), "Star \(n) did not appear")
            }
            snapshot("4b-rating-stars")
        }
    }

    /// Signs in only (no other step), for `scripts/app-store-screenshots.sh`: leaves the session in
    /// the simulator's Keychain with the alerts card answered ("לא עכשיו"), so the screenshots are
    /// clean. Already signed in: nothing to do.
    func testSignInForScreenshots() throws {
        let account = try reviewAccount()
        app.launch()
        if !app.tabBars.firstMatch.waitForExistence(timeout: 8) {
            signIn(account)
        }
        let later = app.buttons["pushPrimer.later"]
        if later.waitForExistence(timeout: 8) { later.tap() }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "The tabs did not open after sign-in")
    }

    // MARK: steps

    private struct Account {
        let email: String
        let password: String
        let code: String
    }

    private func reviewAccount() throws -> Account {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["REVIEW_EMAIL"], !email.isEmpty,
              let password = env["REVIEW_PASSWORD"], !password.isEmpty,
              let code = env["REVIEW_CODE"], !code.isEmpty
        else {
            throw XCTSkip("Set TEST_RUNNER_REVIEW_EMAIL, TEST_RUNNER_REVIEW_PASSWORD and TEST_RUNNER_REVIEW_CODE (see apps/ios/README or the runbook).")
        }
        return Account(email: email, password: password, code: code)
    }

    private func signIn(_ account: Account) {
        let email = app.textFields["signIn.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 30),
                      app.tabBars.firstMatch.exists ? "Already signed in: the run needs a fresh simulator (see the command)" : "The sign-in screen did not appear")
        snapshot("1a-sign-in-empty")
        paste(account.email, into: email, what: "the email")
        let password = app.secureTextFields["signIn.password"].exists
            ? app.secureTextFields["signIn.password"] : app.textFields["signIn.password"]
        paste(account.password, into: password, what: "the password")
        app.buttons["signIn.submit"].tap()

        // The second factor: the review account's code comes by "SMS" (fixed, none is sent).
        // An account without a second factor opens the tabs straight away.
        let code = app.textFields["mfa.code"]
        let tabs = app.tabBars.firstMatch
        let deadline = Date().addingTimeInterval(40)
        while !code.exists, !tabs.exists, Date() < deadline { usleep(500_000) }
        if tabs.exists { return }
        guard code.exists else {
            // What the screen says (the app's own words, never what was typed).
            let shown = app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).filter { !$0.isEmpty }
            XCTFail("Neither the second-factor screen nor the tabs appeared (wrong email or password?). On screen: \(shown.joined(separator: " | "))")
            return
        }
        let send = app.buttons["mfa.sendCode"]
        if send.waitForExistence(timeout: 3) {
            send.tap()
            // The send round trip resets the field when it answers: paste after it, not during it.
            sleep(4)
        }
        // Six digits verify by themselves. A slow simulator can still clear the field under the
        // paste, so an empty field after a wait gets the code again (at most three tries).
        for _ in 0..<3 {
            if tabs.exists { break }
            if code.exists, isEmpty(code) { paste(account.code, into: code, what: "the code") }
            if tabs.waitForExistence(timeout: 15) { break }
        }
        XCTAssertTrue(tabs.waitForExistence(timeout: 20), "The tabs did not open after the code (wrong code?)")
    }

    private func openTill() {
        let bar = app.tabBars.firstMatch
        for label in ["רישום מכירה", "קופה"] where bar.buttons[label].exists {
            bar.buttons[label].tap()
            return
        }
        // Owners whose bar is full find the till in More.
        bar.buttons["עוד"].tap()
        let till = app.buttons["קופה"]
        XCTAssertTrue(scrollTo(till), "No till in the tab bar or in More")
        till.tap()
    }

    private func openSettings() {
        app.tabBars.firstMatch.buttons["עוד"].tap()
        let settings = element("more.settings")
        XCTAssertTrue(scrollTo(settings), "No Settings in More")
        settings.tap()
    }

    // MARK: helpers

    /// Any element by its accessibility identifier (rows, links and buttons alike).
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func step(_ name: String, _ body: () -> Void) {
        XCTContext.runActivity(named: name) { _ in body() }
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Puts a secret into a field without `typeText`: pasteboard + ⌘V, then the pasteboard is
    /// cleared. Checks only that the field is no longer empty, never its value.
    private func paste(_ secret: String, into field: XCUIElement, what: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No field for \(what)")
        field.tap()
        UIPasteboard.general.string = secret
        defer { UIPasteboard.general.items = [] }
        app.typeKey("v", modifierFlags: .command)
        if isEmpty(field) {
            // No hardware-keyboard paste: the edit menu's Paste.
            field.press(forDuration: 1.2)
            let paste = app.menuItems.matching(NSPredicate(format: "label IN %@", ["Paste", "הדבק"])).firstMatch
            if paste.waitForExistence(timeout: 3) { paste.tap() }
        }
        XCTAssertFalse(isEmpty(field), "Could not paste \(what) into its field")
    }

    private func isEmpty(_ field: XCUIElement) -> Bool {
        // A field that is gone was consumed (six digits verify by themselves and the screen moves on).
        guard field.exists else { return false }
        let value = field.value as? String ?? ""
        if value.isEmpty || value == field.placeholderValue { return true }
        // The code field: on iPad an empty field reports a variant of its placeholder (which itself
        // has a "6" in it), so it counts as filled only once it holds most of a code's digits.
        if field.identifier == "mfa.code" { return value.filter(\.isNumber).count < 4 }
        return false
    }

    /// Taps the allow button of the notification prompt, from the monitor or SpringBoard.
    private func acceptNotificationPrompt() {
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 10) {
            Self.allow(alert)
        } else {
            // The monitor fires on the next interaction with the app.
            app.swipeDown(velocity: .slow)
        }
    }

    @discardableResult
    private static func allow(_ alert: XCUIElement) -> Bool {
        for label in ["Allow", "אפשר", "אישור", "OK"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            return true
        }
        return false
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [enabled], timeout: timeout) == .completed
    }

    /// Scrolls the screen until the element is hittable (lists and forms load rows lazily).
    private func scrollTo(_ element: XCUIElement, attempts: Int = 8) -> Bool {
        if element.waitForExistence(timeout: 8), element.isHittable { return true }
        for _ in 0..<attempts {
            app.swipeUp(velocity: .slow)
            if element.exists, element.isHittable { return true }
        }
        return element.exists && element.isHittable
    }
}
