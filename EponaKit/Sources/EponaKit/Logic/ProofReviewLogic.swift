import Foundation

/// One row of the manager's ✓/✗ list on a payment photo.
public enum ChecklistState: String, Sendable, Hashable {
    case ok, fail
    /// Needs a person (no AI credits, unreadable, not a confirmation).
    case review
    /// Not on the photo (no payment time or reference printed).
    case missing
    /// Doesn't apply: a cash photo has nothing to read, a card has no app.
    case skip
}

public enum ChecklistKey: String, Sendable, Hashable, CaseIterable {
    case amount, provider, time, reference, capture
}

public struct ChecklistRow: Sendable, Hashable {
    public let key: ChecklistKey
    public let state: ChecklistState
}

/// What the model read from the photo against the sale (amount, app, payment time, reference)
/// and when the photo was taken, from the verification's reasons (`payment_proof/logic.py`).
/// Mirrors `payment-proof/logic.ts::proofChecklist`. Empty until the check ran.
public enum ProofChecklist {
    public static func rows(
        method: String?, status: ProofStatus, reasons: [String], extraction: ExtractionOut?
    ) -> [ChecklistRow] {
        if status == .awaitingPhoto || status == .processing || status == .unknown { return [] }
        let codes = Set(reasons)
        let capture = ChecklistRow(key: .capture, state: codes.contains("capture_time_far") ? .fail : .ok)
        if method == "cash" {
            return [
                ChecklistRow(key: .amount, state: .skip),
                ChecklistRow(key: .provider, state: .skip),
                ChecklistRow(key: .time, state: .skip),
                ChecklistRow(key: .reference, state: .skip),
                capture,
            ]
        }
        let unread = extraction == nil || codes.contains("credits_exhausted")
            || codes.contains("ai_unavailable") || codes.contains("not_a_confirmation")
        let amount: ChecklistState = codes.contains("amount_mismatch")
            ? .fail
            : (codes.contains("amount_partial") || codes.contains("amount_unreadable") || unread) ? .review : .ok
        let provider: ChecklistState
        if method != "bit" && method != "paybox" {
            provider = .skip
        } else if codes.contains("provider_mismatch") {
            provider = .fail
        } else if codes.contains("provider_unreadable") || unread {
            provider = .review
        } else {
            provider = .ok
        }
        // Mirrors the web's checklist (`payment-proof/logic.ts`): a payment time more than 3
        // minutes from the photo, another day or an old file fails the time row.
        let timeFails = ["time_outside_window", "paid_far_from_photo", "date_mismatch", "file_old"]
            .contains(where: codes.contains)
        let timeReview = unread || codes.contains("date_unreadable") || codes.contains("date_missing")
        let time: ChecklistState = timeFails
            ? .fail
            : timeReview ? .review : (extraction?.paidAt != nil ? .ok : .missing)
        let reference: ChecklistState = codes.contains("duplicate_reference")
            || codes.contains("duplicate_payment")
            ? .fail
            : unread ? .review : (extraction?.reference != nil ? .ok : .missing)
        return [
            ChecklistRow(key: .amount, state: amount),
            ChecklistRow(key: .provider, state: provider),
            ChecklistRow(key: .time, state: time),
            ChecklistRow(key: .reference, state: reference),
            capture,
        ]
    }

    public static func rows(_ d: ProofDetailOut) -> [ChecklistRow] {
        rows(method: d.method, status: d.status, reasons: d.reasons.map(\.code), extraction: d.extraction)
    }
}

/// The payment methods the screens mark (`components/payments/method-meta.ts`): Bit and PayBox
/// as their name in their colour, cash green, a card neutral.
public enum PayMethodKind: String, Sendable, Hashable, CaseIterable {
    case cash, bit, paybox, card

    public init?(api value: String?) {
        guard let value, let kind = PayMethodKind(rawValue: value) else { return nil }
        self = kind
    }

    /// The provider's name shown as text in its chip (never its logo artwork).
    public var wordmark: String? {
        switch self {
        case .bit: "bit"
        case .paybox: "PayBox"
        case .cash, .card: nil
        }
    }

    public var symbol: String {
        switch self {
        case .cash: "banknote"
        case .bit: "iphone"
        case .paybox: "wallet.bifold"
        case .card: "creditcard"
        }
    }
}
