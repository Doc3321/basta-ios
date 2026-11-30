import Foundation

// The AI helper on the home screens ("עוזר AI", `app/modules/copilot`, the web's
// `components/copilot`): someone writes or says what they need; the API reads it into a guide
// (the screen to open) or up to three proposed actions on existing endpoints, which run only
// when the person taps confirm (`CopilotLogic.isAllowed`). Above it, today's likely mistakes.

/// Who the helper speaks for: the managers' office or an employee's station.
public enum CopilotMode: String, OpenEnum, CaseIterable {
    case manager, employee
    case unknown
    public static var unknownValue: CopilotMode { .unknown }
}

public enum CopilotReplyKind: String, OpenEnum, CaseIterable {
    case action, guide, clarify
    case notAllowed = "not_allowed"
    case unknown
    public static var unknownValue: CopilotReplyKind { .unknown }
}

public enum CopilotActionKind: String, OpenEnum, CaseIterable {
    case saleMethod = "sale_method"
    case saleCancel = "sale_cancel"
    case saleQuantity = "sale_quantity"
    case giveStock = "give_stock"
    case takeBack = "take_back"
    case waste, restock
    case setPrice = "set_price"
    case expense
    case unknown
    public static var unknownValue: CopilotActionKind { .unknown }
}

public enum CopilotCheckKind: String, OpenEnum, CaseIterable {
    case duplicateSale = "duplicate_sale"
    case oddQuantity = "odd_quantity"
    case receiptsWaiting = "receipts_waiting"
    case saleRequests = "sale_requests"
    case stockReports = "stock_reports"
    case unknown
    public static var unknownValue: CopilotCheckKind { .unknown }
}

/// What a "clarify" answer still needs.
public enum CopilotMissing: String, OpenEnum, CaseIterable {
    case product, quantity, worker, sale, amount, method, stand
    case unknown
    public static var unknownValue: CopilotMissing { .unknown }
}

/// spec: CopilotAskIn
public struct CopilotAskIn: Codable, Sendable, Hashable {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case text }
}

/// spec: CopilotSaleLineOut
public struct CopilotSaleLineOut: Codable, Sendable, Hashable {
    public let name: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case name, quantity }
}

/// The sale a proposal or a check is about.
/// spec: CopilotSaleOut
public struct CopilotSaleOut: Codable, Sendable, Hashable, Identifiable {
    public let branchName: String
    public let id: UUID
    public let items: [CopilotSaleLineOut]
    /// `cash` | `bit` | `paybox` | `card`.
    public let method: String
    public let soldAt: Date
    public let totalAgorot: Int
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, items, method
        case branchName = "branch_name"
        case soldAt = "sold_at"
        case totalAgorot = "total_agorot"
        case workerName = "worker_name"
    }
}

/// One proposed action: the existing endpoint, method and body the confirm tap sends (the body
/// carries the proposal's own `client_uuid`, so a repeated tap returns the same result).
/// spec: CopilotActionOut
public struct CopilotActionOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int?
    public let body: [String: JSONValue]
    public let branchName: String?
    /// What the worker holds now (give / take back).
    public let held: Int?
    /// `POST` | `PATCH`.
    public let httpMethod: String
    public let kind: CopilotActionKind
    public let label: String?
    public let newMethod: String?
    public let oldPriceAgorot: Int?
    public let oldQuantity: Int?
    public let path: String
    public let productName: String?
    public let quantity: Int?
    /// An employee's fix: it becomes a request a manager approves.
    public let requestOnly: Bool?
    public let sale: CopilotSaleOut?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body, held, kind, label, path, quantity, sale
        case amountAgorot = "amount_agorot"
        case branchName = "branch_name"
        case httpMethod = "http_method"
        case newMethod = "new_method"
        case oldPriceAgorot = "old_price_agorot"
        case oldQuantity = "old_quantity"
        case productName = "product_name"
        case requestOnly = "request_only"
        case workerName = "worker_name"
    }
}

/// `POST /v1/copilot/ask`: a guide, proposed actions, what's missing, or not allowed.
/// spec: CopilotReplyOut
public struct CopilotReplyOut: Codable, Sendable, Hashable {
    public let actions: [CopilotActionOut]?
    public let intent: String
    public let kind: CopilotReplyKind
    public let missing: [CopilotMissing]?
    public let mode: CopilotMode?
    /// The office screen to open (a web office path).
    public let path: String?
    public let topic: String?
    /// A name the server couldn't match ("לא מצאתי את ״…״").
    public let unmatched: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actions, intent, kind, missing, mode, path, topic, unmatched
    }
}

/// One likely mistake today, with its fix ready (or its screen).
/// spec: CopilotCheckOut
public struct CopilotCheckOut: Codable, Sendable, Hashable {
    public let action: CopilotActionOut?
    public let count: Int?
    public let kind: CopilotCheckKind
    public let path: String?
    public let productName: String?
    public let quantity: Int?
    public let sale: CopilotSaleOut?
    /// The product's usual quantity on a line (odd quantity).
    public let usual: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case action, count, kind, path, quantity, sale, usual
        case productName = "product_name"
    }
}

/// `GET /v1/copilot/checks`.
/// spec: CopilotChecksOut
public struct CopilotChecksOut: Codable, Sendable, Hashable {
    public let checks: [CopilotCheckOut]
    public let mode: CopilotMode

    enum CodingKeys: String, CodingKey, CaseIterable { case checks, mode }
}
