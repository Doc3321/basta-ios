import Foundation

// The AI helper ("עוזר AI"): the screens' pure helpers, mirroring the web's
// `components/copilot/copilot-logic.ts`. The API (`app/modules/copilot`) reads the words, matches
// names, checks the role and builds every proposal; the app only decides whether a confirm tap
// may send it (the same allow-list as the web) and how to word it.

public enum CopilotLogic {
    /// Endpoints a proposal may call: the existing ones for sale fixes, stock, prices and
    /// expenses (`copilot-logic.ts::ALLOWED`). `{id}` is a lowercase UUID (`[0-9a-f-]{36}`).
    /// Anything else the API might name is shown but never sent.
    public static let allowedPaths: [String] = [
        "/v1/stall-ops/sales/{id}/edit",
        "/v1/stall-ops/sales/{id}/cancel",
        "/v1/station/sales/{id}/correction-requests",
        "/v1/stall-ops/stations/issue",
        "/v1/stall-ops/stations/take-back",
        "/v1/station/waste",
        "/v1/station/restock",
        "/v1/shop/products/{id}",
        "/v1/stall-ops/profit/entries",
    ]

    /// Only these two methods are ever proposed.
    public static func method(_ raw: String) -> HTTPMethod? {
        switch raw {
        case "POST": .post
        case "PATCH": .patch
        default: nil
        }
    }

    public static func isAllowed(method: String, path: String) -> Bool {
        guard self.method(method) != nil else { return false }
        return allowedPaths.contains { matches(path, pattern: $0) }
    }

    public static func isAllowed(_ action: CopilotActionOut) -> Bool {
        isAllowed(method: action.httpMethod, path: action.path)
    }

    /// The whole path against one pattern, segment by segment (no query, no empty segments).
    static func matches(_ path: String, pattern: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        let want = pattern.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == want.count else { return false }
        for (part, w) in zip(parts, want) {
            if w == "{id}" {
                guard part.count == 36,
                      part.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) || $0 == "-" })
                else { return false }
            } else if part != w {
                return false
            }
        }
        return true
    }

    /// "2 × ורד אדום, 1 × זר כלה" (the first three lines, "…" after).
    public static func saleItems(_ sale: CopilotSaleOut) -> String {
        let shown = sale.items.prefix(3).map { "\($0.quantity) × \($0.name)" }.joined(separator: ", ")
        return sale.items.count > 3 ? shown + "…" : shown
    }

    /// The examples, three per mode (the web's `copilot.examples.<mode>.<a|b|c>`).
    public static let managerExamples = ["copilot.examples.manager.a", "copilot.examples.manager.b", "copilot.examples.manager.c"]
    public static let employeeExamples = ["copilot.examples.employee.a", "copilot.examples.employee.b", "copilot.examples.employee.c"]

    public static func examples(_ mode: CopilotMode?) -> [String] {
        self.mode(mode) == .employee ? employeeExamples : managerExamples
    }

    /// The helper's side: anything unknown reads as the managers' (like the web's default).
    public static func mode(_ mode: CopilotMode?) -> CopilotMode {
        mode == .employee ? .employee : .manager
    }

    /// The topics with their own guide copy (`copilot.guide.<mode>.<topic>`).
    public static let managerTopics: Set<String> = [
        "sell", "open_day", "add_stock", "transfer", "day_end", "close_register", "add_worker",
        "add_stand", "add_product", "fix_sale", "sale_requests", "stock_reports", "profit", "shifts",
        "competitions", "restock", "report_waste", "my_sales", "handover", "team", "learn",
    ]
    public static let employeeTopics: Set<String> = [
        "sell", "close_register", "day_end", "restock", "add_stock", "report_waste", "my_sales",
        "fix_sale", "sale_requests", "shifts", "handover", "team", "competitions", "transfer", "open_day",
    ]

    /// The guide copy's key for a topic, or the mode's general one (the web's `guideText`).
    public static func guideKey(mode: CopilotMode?, topic: String) -> String {
        let m = self.mode(mode)
        let known = m == .employee ? employeeTopics : managerTopics
        let pick = known.contains(topic) ? topic : (m == .employee ? "my_sales" : "learn")
        return ["copilot", "guide", m.rawValue, pick].joined(separator: ".")
    }

    /// Something worth asking: 2–600 characters once trimmed (`CopilotAskIn`).
    public static func canAsk(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.count >= 2 && words.count <= 600
    }

    /// Where "פתח את המסך" goes: the app's own screen when it has one, else the office page.
    public enum Destination: Sendable, Hashable {
        case app(DeepLink)
        case web(URL)
    }

    public static func destination(path: String?, officeWeb: URL) -> Destination? {
        guard let path, path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        let route = DeepLink.route(forWebPath: path)
        if route != .notifications { return .app(route) }
        guard let url = URL(string: path, relativeTo: officeWeb)?.absoluteURL else { return nil }
        return .web(url)
    }
}
