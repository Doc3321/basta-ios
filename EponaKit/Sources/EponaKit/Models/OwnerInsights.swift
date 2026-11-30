import Foundation

// Owner insights (`app/modules/owner_insights`, `docs/runbooks/owner-insights.md`): the weekly
// supplier order, the evening voice summary and the weekly accountant report. Every number comes
// from the business's own records; every sentence is a template, never a model.

// MARK: the weekly supplier order

/// The supplier the order goes to (the WhatsApp link is opened by the owner; Epona sends nothing).
/// spec: OrderSupplierOut
public struct OrderSupplierOut: Codable, Sendable, Hashable {
    public let name: String?
    /// E.164 ("+972541234567").
    public let phone: String?

    public init(name: String?, phone: String?) {
        self.name = name
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case name, phone }
}

/// spec: OrderSupplierIn
public struct OrderSupplierIn: Codable, Sendable, Hashable {
    public let name: String?
    /// Any Israeli form ("054-1234567"); stored E.164. Empty clears it.
    public let phone: String?

    public init(name: String, phone: String) {
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        self.phone = String(Bidi.strip(phone).trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case name, phone }
}

/// One product of next week's order: the suggestion and why.
/// spec: SupplierOrderLineOut
public struct SupplierOrderLineOut: Codable, Sendable, Hashable, Identifiable {
    public let changePct: Int?
    public let confidence: String
    public let explainEn: String
    public let explainHe: String
    public let forecast: Int
    public let leftoverUsed: Int
    public let nameEn: String
    public let nameHe: String
    public let previousSold: Int
    public let previousSupplied: Int?
    public let productId: UUID
    public let recommended: Int

    public var id: UUID { productId }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    public func explain(locale: String) -> String {
        locale == "en" && !explainEn.isEmpty ? explainEn : explainHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case changePct = "change_pct"
        case confidence
        case explainEn = "explain_en"
        case explainHe = "explain_he"
        case forecast
        case leftoverUsed = "leftover_used"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case previousSold = "previous_sold"
        case previousSupplied = "previous_supplied"
        case productId = "product_id"
        case recommended
    }
}

/// `GET /v1/owner-insights/supplier-order`: next Sunday–Saturday, with the saved supplier.
/// spec: SupplierOrderOut
public struct SupplierOrderOut: Codable, Sendable, Hashable {
    /// The business's name, for the message.
    public let business: String
    public let confidence: String
    public let end: LocalDate
    public let lines: [SupplierOrderLineOut]
    public let start: LocalDate
    public let supplier: OrderSupplierOut
    public let unitEn: String
    public let unitHe: String
    public let units: Int

    public func unit(locale: String) -> String {
        locale == "en" ? unitEn : unitHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case business, confidence, end, lines, start, supplier
        case unitEn = "unit_en"
        case unitHe = "unit_he"
        case units
    }
}

// MARK: the evening voice summary

/// "הקשב לסיכום": a short script (he/en) from the End of Day report and the numbers it reads.
/// spec: DayVoiceOut
public struct DayVoiceOut: Codable, Sendable, Hashable {
    public let bestStand: String?
    public let bestWorker: String?
    public let day: LocalDate
    public let missingUnits: Int
    public let netAgorot: Int
    public let revenueAgorot: Int
    public let textEn: String
    public let textHe: String
    public let units: Int

    public func text(locale: String) -> String {
        locale == "en" && !textEn.isEmpty ? textEn : textHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bestStand = "best_stand"
        case bestWorker = "best_worker"
        case day
        case missingUnits = "missing_units"
        case netAgorot = "net_agorot"
        case revenueAgorot = "revenue_agorot"
        case textEn = "text_en"
        case textHe = "text_he"
        case units
    }
}

// MARK: the weekly accountant report

/// spec: AccountantIn
public struct AccountantIn: Codable, Sendable, Hashable {
    /// nil clears it (no more weekly emails); left out of the JSON, which the API reads as null.
    public let email: String?

    public init(email: String?) {
        let text = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.email = text.isEmpty ? nil : text
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case email }
}

/// The last weekly report: an `accountant_week` export job (xlsx) and whether it was emailed.
/// spec: AccountantReportOut
public struct AccountantReportOut: Codable, Sendable, Hashable {
    public let createdAt: Date
    public let end: LocalDate
    public let filename: String?
    public let jobId: UUID
    public let sendError: String?
    public let sentAt: Date?
    public let sentToSet: Bool
    public let start: LocalDate
    /// `queued`, `running`, `done` or `failed`.
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case end, filename
        case jobId = "job_id"
        case sendError = "send_error"
        case sentAt = "sent_at"
        case sentToSet = "sent_to_set"
        case start, status
    }
}

/// spec: AccountantOut
public struct AccountantOut: Codable, Sendable, Hashable {
    public let email: String?
    public let last: AccountantReportOut?
    /// The Sunday the next report starts.
    public let nextStart: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case email, last
        case nextStart = "next_start"
    }
}
