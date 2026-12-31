import UIKit
import XCTest

/// Opens every main screen against the replayed demo businesses (`demo-api/replay.py`) and saves
/// what a person sees, page by page, so each one can be looked at before a release. Run by
/// `scripts/walk-screens.sh`, which picks who is signed in (`WALK_ROLE`), the language
/// (`WALK_LOCALE`) and the folder (`WALK_DIR`). Skipped without them.
final class ScreenWalkTests: XCTestCase {
    private var app: XCUIApplication!
    private var role = ""
    private var locale = ""
    private var folder = URL(fileURLWithPath: "/tmp")

    override func setUpWithError() throws {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        guard let role = env["WALK_ROLE"], let dir = env["WALK_DIR"] else {
            throw XCTSkip("Run scripts/walk-screens.sh")
        }
        self.role = role
        locale = env["WALK_LOCALE"] ?? "he"
        folder = URL(fileURLWithPath: dir).appendingPathComponent("\(role)-\(locale)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        app = XCUIApplication()
        addUIInterruptionMonitor(withDescription: "System") { alert in
            for label in ["Don’t Allow", "Don't Allow", "אל תאפשר", "OK", "אישור"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
    }

    // MARK: screens by link

    private var tabs: [String] {
        switch role {
        case "owner": ["today", "employees", "sale", "stock", "more"]
        case "worker": ["station", "pos", "me", "more"]
        default: ["calendar", "more"]
        }
    }

    private var links: [String] {
        switch role {
        case "owner":
            ["/ops/employees", "/ops/closes", "/ops/day-end", "/ops/day-end/history", "/ops/transfers",
             "/ops/transfers/new", "/ops/transfers/history", "/ops", "/ops/handovers", "/ops/open-day",
             "/ops/competitions", "/ops/rankings", "/ops/partners", "/ops/requests", "/ops/shifts",
             "/ops/stock-reports", "/ops/sale-corrections", "/ops/preview", "/ops/profit", "/ops/discounts",
             "/ops/supplier-order", "/ops/accountant", "/ops/settings", "/payments/proofs", "/payments/proof-settings",
             "/payments", "/chain/transfers", "/chain/supply", "/chain/rules", "/chain/branches", "/chain/decisions",
             "/chain/compare", "/shop/menu", "/shop/catalog", "/shop/shifts", "/shop/workers", "/shop/setup",
             "/reach", "/preorders", "/exports", "/audit", "/settings/staff", "/settings/account", "/settings/branding",
             "/app-builder", "/team", "/learn", "/notifications"]
        case "worker":
            ["/station/performance", "/station/restock", "/station/requests", "/station/shifts", "/station/team",
             "/station/wallet", "/settings/account"]
        case "salon": ["/settings/account", "/notifications"]
        default: ["/settings/account"]
        }
    }

    func testScreens() throws {
        // The first screen as it really opens, with whatever cards lie over it.
        launch([], clean: false)
        shoot("00-first-open", pages: 1)
        for (i, tab) in tabs.enumerated() {
            launch(["-EponaTab", tab])
            shoot(String(format: "%02d-tab-%@", i + 1, tab), pages: 4)
        }
        for (i, link) in links.enumerated() {
            launch(["-EponaScreen", link])
            let name = link.dropFirst().replacingOccurrences(of: "/", with: "_")
            shoot(String(format: "%02d-%@", i + 10, name), pages: 3)
        }
    }

    // MARK: every row of More and Settings

    func testMenus() throws {
        launch(["-EponaTab", "more"])
        walkRows(prefix: "more", skipping: ["settings"])
        launch(["-EponaTab", "more"])
        let settings = app.descendants(matching: .any).matching(identifier: "more.settings").firstMatch
        guard bring(settings) else { return XCTFail("No Settings in More") }
        settings.tap()
        settle()
        walkRows(prefix: "settings", skipping: [])
    }

    /// Opens each row that pushes a screen, saves it, and comes back.
    private func walkRows(prefix: String, skipping: [String]) {
        var seen: Set<String> = []
        var n = 0
        for page in 0..<6 {
            let rows = app.collectionViews.firstMatch.buttons.allElementsBoundByIndex
                .filter { $0.exists && $0.isHittable }.map { ($0.label, $0.identifier) }
            for (label, id) in rows where !label.isEmpty && seen.insert(label).inserted {
                if id == "more.settings" || isExit(label) { continue }
                let row = app.collectionViews.firstMatch.buttons[label].firstMatch
                guard row.exists, row.isHittable else { continue }
                row.tap()
                settle()
                if app.state != .runningForeground { app.activate(); settle(); continue }
                n += 1
                shoot(String(format: "%@-%02d", prefix, n), pages: 2, note: label)
                goBack()
            }
            let before = app.screenshot().pngRepresentation
            app.swipeUp()
            settle()
            if app.screenshot().pngRepresentation == before, page > 0 { break }
        }
    }

    /// Rows that leave the app or sign out.
    private func isExit(_ label: String) -> Bool {
        ["התנתקות", "יציאה", "Sign out", "שפה", "Language", "מדיניות", "Privacy", "התראות מהאפליקציה"]
            .contains { label.contains($0) }
    }

    private func goBack() {
        let bar = app.navigationBars.firstMatch
        for id in ["BackButton", "סגירה", "Close", "ביטול", "Cancel"] {
            let b = bar.buttons[id]
            if b.exists, b.isHittable { b.tap(); settle(); return }
        }
        if bar.buttons.firstMatch.exists { bar.buttons.firstMatch.tap() }
        settle()
    }

    // MARK: main flows

    func testFlows() throws {
        switch role {
        case "owner": sell(tab: "sale"); transfer(); closeDay()
        case "worker": sell(tab: "pos")
        default: book()
        }
    }

    private func sell(tab: String) {
        launch(["-EponaTab", tab])
        let add = app.buttons.matching(identifier: "sale.tile.add").firstMatch
        if tab == "sale" {
            guard add.waitForExistence(timeout: 10) else { shoot("flow-sale-0-stuck", pages: 1); return XCTFail("No product to sell") }
            add.tap()
            settle()
            shoot("flow-sale-1-basket", pages: 1)
            let cash = app.buttons["sale.pay.cash"]
            XCTAssertTrue(cash.waitForExistence(timeout: 5) && cash.isEnabled, "Cash can't be tapped")
            cash.tap()
            XCTAssertTrue(app.staticTexts["sale.lastSaved"].waitForExistence(timeout: 10), "The sale was not confirmed")
            shoot("flow-sale-2-saved", pages: 1)
        } else {
            settle()
            shoot("flow-sale-1", pages: 2)
        }
    }

    private func transfer() {
        launch(["-EponaScreen", "/ops/transfers/new"])
        shoot("flow-transfer-1", pages: 2)
    }

    private func closeDay() {
        launch(["-EponaScreen", "/ops/day-end"])
        for _ in 0..<8 { app.swipeUp() }
        settle()
        shoot("flow-dayend-bottom", pages: 1)
    }

    private func book() {
        launch(["-EponaTab", "calendar"])
        let plus = app.navigationBars.buttons.allElementsBoundByIndex.last
        plus?.tap()
        settle()
        shoot("flow-book-1", pages: 2)
    }

    /// Signed out: the sign-in screen, the wrong-field states and the employee's way in.
    func testSignIn() throws {
        launch([])
        shoot("signin-1", pages: 2)
        let rows = app.buttons.allElementsBoundByIndex.filter { $0.isHittable }.map(\.label)
        for (i, label) in rows.enumerated() where !label.isEmpty && !label.contains("Apple") && !label.contains("Google") {
            launch([])
            let b = app.buttons[label].firstMatch
            guard b.waitForExistence(timeout: 5), b.isHittable, b.isEnabled else { continue }
            b.tap()
            settle()
            shoot(String(format: "signin-2-%02d", i), pages: 1, note: label)
        }
        launch([])
        let email = app.textFields["signIn.email"]
        guard email.waitForExistence(timeout: 10) else { return XCTFail("No sign-in screen") }
        email.tap()
        email.typeText("owner@demo.example")
        let password = app.secureTextFields["signIn.password"]
        password.tap()
        password.typeText("made-up-password")
        shoot("signin-3-filled", pages: 1)
        app.buttons["signIn.submit"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15), "The tabs did not open after signing in")
        settle()
        shoot("signin-4-inside", pages: 1)
    }

    // MARK: helpers

    private func launch(_ arguments: [String], clean: Bool = true) {
        app.terminate()
        let language = locale == "en" ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_IL"]
            : ["-AppleLanguages", "(he)", "-AppleLocale", "he_IL"]
        app.launchArguments = language + (clean ? ["-EponaStoreShots", "YES"] : []) + arguments
        app.launch()
        settle()
    }

    /// Waits for the spinners to go, then a moment for the last animation.
    private func settle() {
        let end = Date().addingTimeInterval(8)
        Thread.sleep(forTimeInterval: 0.9)
        while Date() < end, app.activityIndicators.firstMatch.exists { Thread.sleep(forTimeInterval: 0.3) }
        Thread.sleep(forTimeInterval: 0.5)
    }

    private func bring(_ element: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if element.exists, element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func shoot(_ name: String, pages: Int, note: String? = nil) {
        var last = Data()
        for page in 1...pages {
            let shot = XCUIScreen.main.screenshot()
            let png = shot.pngRepresentation
            // The status bar is fixed, so an equal picture means the end of the screen.
            if png == last { break }
            last = png
            let file = pages == 1 ? name : "\(name)~\(page)"
            try? shot.image.jpegData(compressionQuality: 0.72)?
                .write(to: folder.appendingPathComponent("\(file).jpg"))
            if page < pages { app.swipeUp(velocity: .fast); Thread.sleep(forTimeInterval: 1.1) }
        }
        if let note {
            let line = "\(name)\t\(note.replacingOccurrences(of: "\n", with: " "))\n"
            let index = folder.appendingPathComponent("index.tsv")
            let old = (try? Data(contentsOf: index)) ?? Data()
            try? (old + Data(line.utf8)).write(to: index)
        }
    }

    /// Clipped text and controls too small to tap, as Apple's own audit sees them.
    func testAudit() throws {
        var lines: [String] = []
        let screens = tabs.map { ["-EponaTab", $0] } + links.map { ["-EponaScreen", $0] }
        for arguments in screens {
            launch(arguments)
            try? app.performAccessibilityAudit(for: [.textClipped, .hitRegion, .sufficientElementDescription]) { issue in
                lines.append("\(arguments[1])\t\(issue.compactDescription)\t\(issue.element?.label.prefix(80) ?? "")\t\(issue.element.map { "\($0.frame)" } ?? "")")
                return true
            }
        }
        try? Data(lines.joined(separator: "\n").utf8).write(to: folder.appendingPathComponent("audit.tsv"))
    }
}
