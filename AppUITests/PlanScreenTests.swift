import StoreKitTest
import XCTest

/// Buying, restoring and seeing the business's plan against a local App Store
/// (`BastaPlans.storekit`) and the replayed demo business. Run by `scripts/walk-screens.sh --plans`.
final class PlanScreenTests: XCTestCase {
    private var app: XCUIApplication!
    private var session: SKTestSession!
    private var folder = URL(fileURLWithPath: "/tmp")
    private var locale = "he"
    private static var opened = false

    override func setUpWithError() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["WALK_DIR"], env["WALK_PLANS"] == "1" else { throw XCTSkip("Run scripts/walk-screens.sh --plans") }
        locale = env["WALK_LOCALE"] ?? "he"
        folder = URL(fileURLWithPath: dir).appendingPathComponent("plans-\(locale)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        session = try SKTestSession(configurationFileNamed: "BastaPlans")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        app = XCUIApplication()
    }

    /// `pays`: how the server says the business pays now.
    private func open(pays: String, more: String = #""units":null"#) throws {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:3000/__role")!)
        request.httpMethod = "POST"
        request.httpBody = Data(#"{"role":"owner","signed_in":true,"plan":"\#(pays)","plan_key":null,"interval":"month",\#(more)}"#.utf8)
        let sent = expectation(description: "role")
        URLSession.shared.dataTask(with: request) { _, _, _ in sent.fulfill() }.resume()
        wait(for: [sent], timeout: 10)
        app.launchArguments = (locale == "en" ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_IL"] : ["-AppleLanguages", "(he)", "-AppleLocale", "he_IL"])
            + ["-EponaStoreShots", "YES", "-EponaTab", "more"]
        if !Self.opened {
            // A new install's first launch signs in and may show its welcome cards.
            app.launch()
            Thread.sleep(forTimeInterval: 8)
            app.terminate()
            Self.opened = true
        }
        app.launch()
        Thread.sleep(forTimeInterval: 2)
        tap("more.settings")
        tap("settings.plan")
    }

    private func tap(_ id: String) {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        _ = element.waitForExistence(timeout: 15)
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        if !(element.exists && element.isHittable) { shoot("missing-\(id)") }
        XCTAssertTrue(element.exists && element.isHittable, "\(id) is not on the screen")
        element.tap()
    }

    private func shoot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.72)?
            .write(to: folder.appendingPathComponent("\(name).jpg"))
    }

    func testBuyAndRestore() throws {
        try open(pays: "none")
        let pro = app.buttons["plan.buy.pro"]
        XCTAssertTrue(pro.waitForExistence(timeout: 20), "No plans on sale")
        shoot("1-choose")
        app.swipeUp()
        shoot("2-choose-bottom")
        app.swipeDown()
        tap("plan.buy.pro")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: pro)
        wait(for: [gone], timeout: 20)  // it became "your plan"
        XCTAssertEqual(session.allTransactions().count, 1)
        for _ in 0..<4 { app.swipeDown() }
        shoot("3-bought")
        for _ in 0..<4 { app.swipeUp() }
        shoot("4-manage")
        // A new phone: nothing bought here is lost.
        try open(pays: "none")
        for _ in 0..<4 { app.swipeUp() }
        tap("plan.restore")
        for _ in 0..<4 { app.swipeDown() }
        shoot("5-restored")
        XCTAssertEqual(session.allTransactions().count, 1)
    }

    /// Priced by stands: the size starts at what is open, and the price follows it. The test store
    /// charges a made-up 10 for each one.
    func testASizeForTheStands() throws {
        try open(pays: "none", more: #""units":"stand","count":2,"trial":true"#)
        XCTAssertTrue(app.buttons["plan.buy.size"].waitForExistence(timeout: 20), "No size on sale")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '20'")).firstMatch.exists)
        shoot("7-stands-trial")
        try open(pays: "apple", more: #""units":"stand","count":3,"trial":false,"paid_for":2"#)
        XCTAssertTrue(app.buttons["plan.buy.size"].waitForExistence(timeout: 20))
        shoot("8-stands-too-small")
        try open(pays: "none", more: #""units":"barber","count":3,"trial":true"#)
        XCTAssertTrue(app.buttons["plan.buy.size"].waitForExistence(timeout: 20))
        shoot("9-barbers-trial")
    }

    func testAWebPayerIsNotSoldAPlan() throws {
        try open(pays: "web")
        XCTAssertFalse(app.buttons["plan.buy.pro"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plan.restore"].exists)
        shoot("6-pays-on-the-web")
    }
}
