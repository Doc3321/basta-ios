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
        case "worker": ["station", "me", "pos", "wallet", "closeDay"]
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

    /// The tabs alone, for a quick look while a screen is being worked on.
    func testTabs() throws {
        for (i, tab) in tabs.enumerated() {
            launch(["-EponaTab", tab])
            shoot(String(format: "%02d-tab-%@", i + 1, tab), pages: 7)
        }
    }

    /// Only the opening of a day, for someone whose day is not open yet.
    func testOpening() throws {
        launch([])
        stock()
    }

    /// The owner's screens from the catalog on: the shop's shifts must open.
    func testLinksFromCatalog() throws {
        let from = try XCTUnwrap(links.firstIndex(of: "/shop/catalog"))
        for (i, link) in links.enumerated().dropFirst(from) {
            launch(["-EponaScreen", link])
            shoot(String(format: "%02d-%@", i + 10, link.dropFirst().replacingOccurrences(of: "/", with: "_")), pages: 2)
        }
    }

    /// The App Store's pictures: the simulator's own pixels, as PNG (`--roles owner --tests testStore`).
    func testStore() throws {
        let shots = [("01-today", ["-EponaTab", "today"]), ("02-sale", ["-EponaTab", "sale"]),
                     ("03-stock", ["-EponaTab", "stock"]), ("04-transfers", ["-EponaScreen", "/ops/transfers"]),
                     ("05-day-end", ["-EponaScreen", "/ops/day-end"])]
        for (name, arguments) in shots {
            launch(arguments + ["-EponaStoreShots", "YES"])
            settle()
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
        }
    }

    // MARK: every row of More and Settings

    /// עוד: a tab, or behind the gear of an employee's top bar.
    private func openMore() -> Bool {
        launch(["-EponaTab", role == "worker" ? "station" : "more"])
        guard role == "worker" else { return true }
        return press(app.buttons["station.settings"], "Settings")
    }

    func testMenus() throws {
        launch([]) // as in testFlows: the first launch may still be on the home
        guard openMore() else { return }
        settle()
        walkRows(prefix: "more", skipping: ["settings"])
        guard openMore() else { return }
        settle()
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
            let more = app.scrollViews["more.list"]
            let table = app.collectionViews.firstMatch
            let list = more.exists ? more : table.exists ? table : app.scrollViews.firstMatch
            let rows = list.buttons.allElementsBoundByIndex
                .filter { $0.exists && $0.isHittable }.map { ($0.label, $0.identifier) }
            for (label, id) in rows where !label.isEmpty && seen.insert(label).inserted {
                if id == "more.settings" || isExit(label) { continue }
                let row = list.buttons[label].firstMatch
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
        // The row that only asks iOS for permission is one word; "התראות ועדכונים" is a screen.
        ["התראות", "Notifications"].contains(label)
            || ["התנתקות", "יציאה", "Sign out", "שפה", "Language", "מדיניות", "Privacy", "התראות מהאפליקציה",
                "דרגו", "Rate"].contains { label.contains($0) }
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
        launch([]) // the first launch signs in, and may still be on the home when its tab is asked for
        switch role {
        case "owner": sell(tab: "sale"); transfer(); stock(); closeDay()
        case "worker": sell(tab: "pos"); closeStation()
        default: book()
        }
    }

    private func sell(tab: String) {
        launch(["-EponaTab", tab])
        let add = app.buttons.matching(identifier: "sale.tile.add").firstMatch
        guard add.waitForExistence(timeout: 10) else { shoot("flow-sale-0-stuck", pages: 1); return XCTFail("No product to sell") }
        add.tap()
        settle()
        shoot("flow-sale-1-basket", pages: 1)
        let cash = app.buttons["sale.pay.cash"]
        XCTAssertTrue(cash.waitForExistence(timeout: 5) && cash.isEnabled, "Cash can't be tapped")
        cash.tap()
        XCTAssertTrue(app.staticTexts["sale.lastSaved"].waitForExistence(timeout: 10), "The sale was not confirmed")
        shoot("flow-sale-2-saved", pages: 1)
    }

    /// Bunches from one stand to another: which stand, to which, how many, sure?
    private func transfer() {
        launch(["-EponaScreen", "/ops/transfers/new"])
        shoot("flow-transfer-1-from", pages: 1)
        let rows = app.scrollViews.firstMatch.buttons
        guard let from = rows.allElementsBoundByIndex.first(where: { $0.isEnabled && $0.isHittable }) else {
            return XCTFail("No stand to move from")
        }
        from.tap()
        settle()
        shoot("flow-transfer-2-to", pages: 1)
        let to = rows.matching(NSPredicate(format: "label CONTAINS %@", tr("מקבל/ת:", "Receives:"))).firstMatch
        guard press(to, "a stand to move to") else { return }
        settle()
        guard let plus = onScreen(tr("עוד", "More")) else { shoot("stuck-plus", pages: 1); return XCTFail("Nothing to move") }
        plus.tap()
        shoot("flow-transfer-3-what", pages: 1)
        guard press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label MATCHES %@", tr("העבר ", "Move "), ".*[0-9].*")).firstMatch, "Move") else { return }
        settle()
        shoot("flow-transfer-4-sure", pages: 1)
        guard press(app.buttons[tr("כן, להעביר", "Yes, move them")].firstMatch, "Yes") else { return }
        expect(tr("ההעברה בוצעה", "Transfer done"))
        shoot("flow-transfer-5-done", pages: 1)
    }

    /// Opening a day: the employee, their stand, the bunches, send.
    private func stock() {
        launch(["-EponaScreen", "/ops/open-day"])
        let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", tr("עובד/ת", "Employee"))).firstMatch
        guard press(picker, "the employee picker") else { return }
        settle()
        shoot("flow-stock-1-employee", pages: 1)
        // Someone whose day is not open yet (the demo's employee 130): an opening, not a top-up.
        guard press(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "130")).firstMatch, "an employee") else { return }
        settle()
        guard let more = onScreen(tr("עוד ", "One more "), prefix: true) else { shoot("flow-stock-2-stuck", pages: 1); return XCTFail("No stock to send") }
        more.tap()
        more.tap()
        shoot("flow-stock-2-stock", pages: 1)
        let send = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", tr("פתח יום ושלח", "Open the day and send"))).firstMatch
        guard press(send, "Send") else { return }
        settle()
        for _ in 0..<4 { app.swipeDown() }
        shoot("flow-stock-3-sent", pages: 1)
        expect(tr("יאשר/תאשר", "will confirm receiving"))
    }

    private func closeDay() {
        launch(["-EponaScreen", "/ops/day-end"])
        let plain = app.buttons[tr("סגור יום", "Close Day")].firstMatch
        let anyway = app.buttons[tr("סגירה בכל זאת (אישור מנהל)", "Close anyway (manager approval)")].firstMatch
        for _ in 0..<14 where !(plain.exists && plain.isHittable) && !(anyway.exists && anyway.isHittable) { app.swipeUp() }
        shoot("flow-dayend-1-bottom", pages: 1)
        let blocked = anyway.exists
        guard press(blocked ? anyway : plain, "Close Day") else { return }
        settle()
        if blocked {
            let field = app.descendants(matching: .any).matching(NSPredicate(
                format: "(elementType == %d OR elementType == %d) AND (placeholderValue CONTAINS %@ OR label CONTAINS %@)",
                XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue,
                tr("למה סוגרים", "Why are you"), tr("למה סוגרים", "Why are you"))).firstMatch
            if press(field, "the reason") { field.typeText(tr("נבדק", "Checked")) }
        }
        shoot("flow-dayend-2-sure", pages: 1)
        let bar = app.navigationBars.buttons
        let confirm = bar.matching(NSPredicate(format: "label IN %@", [
            tr("אישור וסגירה", "Confirm and close"), tr("סגור בכל זאת", "Close anyway"), tr("סגור יום", "Close Day")])).firstMatch
        guard press(confirm, "Confirm") else { return }
        settle()
        XCTAssertFalse(confirm.exists, "The day did not close")
        for _ in 0..<8 { app.swipeDown() }
        shoot("flow-dayend-3-closed", pages: 1)
    }

    /// The employee's own close: count, money, send.
    private func closeStation() {
        launch(["-EponaTab", "closeDay"])
        shoot("flow-close-1", pages: 4)
        guard press(app.buttons["station.close.submit"], "Close my till") else { return }
        let sure = app.alerts.buttons[tr("סגירת קופה", "Close till")].firstMatch
        guard press(sure, "Confirm the close") else { return }
        settle()
        shoot("flow-close-2-done", pages: 1)
        expect(tr("היום נסגר", "Your day is closed"))
    }

    private func book() {
        launch(["-EponaTab", "calendar"])
        guard press(app.buttons[tr("קביעת תור ללקוח", "Book for a client")].firstMatch, "Book") else { return }
        settle()
        shoot("flow-book-1-empty", pages: 1)
        let name = app.textFields[tr("שם הלקוח", "Client's name")].firstMatch
        guard press(name, "the client's name") else { return }
        name.typeText(tr("נדב שפירא", "Nadav Shapira"))
        shoot("flow-book-2-filled", pages: 1)
        guard press(app.buttons[tr("שמירה", "Save")].firstMatch, "Save") else { return }
        settle()
        XCTAssertFalse(name.exists, "The appointment was not saved")
        shoot("flow-book-3-saved", pages: 1)
        // A block of the day opens its details (the 10:00–11:30 one is on the first screen).
        guard press(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "11:30")).firstMatch, "an appointment") else { return }
        settle()
        shoot("flow-book-4-details", pages: 1)
    }

    private func tr(_ he: String, _ en: String) -> String { locale == "en" ? en : he }

    /// Taps it once it is on the screen; a missing or disabled control fails the flow with a picture.
    private func press(_ element: XCUIElement, _ what: String) -> Bool {
        _ = element.waitForExistence(timeout: 6)
        guard bring(element), element.isEnabled else {
            shoot("stuck-\(what.replacingOccurrences(of: " ", with: "-"))", pages: 1)
            XCTFail("Can't tap: \(what)")
            return false
        }
        element.tap()
        return true
    }

    private func expect(_ text: String) {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "Never said: \(text)")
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
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'tab.more' OR label IN {'עוד', 'More'}")).firstMatch.waitForExistence(timeout: 15), "The tabs did not open after signing in")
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

    /// The first button with this name that can really be tapped: the screens under a sheet have theirs too.
    private func onScreen(_ label: String, prefix: Bool = false) -> XCUIElement? {
        for _ in 0..<8 {
            let all = app.buttons.matching(NSPredicate(format: prefix ? "label BEGINSWITH %@" : "label == %@", label)).allElementsBoundByIndex
            if let hit = all.first(where: { $0.isHittable && $0.isEnabled }) { return hit }
            app.swipeUp()
        }
        return nil
    }

    private func bring(_ element: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if element.exists, element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    /// The picture without its edges, where the scroll bar fades.
    private func middle(_ shot: XCUIScreenshot) -> Data {
        guard let full = shot.image.cgImage else { return shot.pngRepresentation }
        let edge = full.width / 25
        let part = full.cropping(to: CGRect(x: edge, y: 0, width: full.width - 2 * edge, height: full.height))
        return part.flatMap { UIImage(cgImage: $0).pngData() } ?? shot.pngRepresentation
    }

    /// The screen once its answers are drawn: two equal pictures in a row, ten seconds at most.
    private func settled() -> XCUIScreenshot {
        Thread.sleep(forTimeInterval: 2)
        var shot = XCUIScreen.main.screenshot()
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 1)
            let next = XCUIScreen.main.screenshot()
            if middle(next) == middle(shot) { return next }
            shot = next
        }
        return shot
    }

    private func shoot(_ name: String, pages: Int, note: String? = nil) {
        var last = Data()
        for page in 1...pages {
            let shot = page == 1 ? settled() : XCUIScreen.main.screenshot()
            // The status bar is fixed, so an equal picture means the end of the screen.
            let now = middle(shot)
            if now == last { break }
            last = now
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
