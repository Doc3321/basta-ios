import Foundation

/// The comparison's date ranges and its display helpers (the web's `chain/chain-logic.ts`:
/// `presetRange`, `change`, `share`). Pure, explicit `today`.
public enum ComparePreset: String, CaseIterable, Sendable, Hashable {
    case days7 = "7d"
    case days28 = "28d"
    case month
    case lastMonth

    public func range(today: LocalDate) -> (start: LocalDate, end: LocalDate) {
        switch self {
        case .days7: return (JerusalemTime.adding(days: -6, to: today), today)
        case .days28: return (JerusalemTime.adding(days: -27, to: today), today)
        case .month: return (LocalDate(year: today.year, month: today.month, day: 1), today)
        case .lastMonth:
            let lastPrev = JerusalemTime.adding(days: -1, to: LocalDate(year: today.year, month: today.month, day: 1))
            return (LocalDate(year: lastPrev.year, month: lastPrev.month, day: 1), lastPrev)
        }
    }
}

public enum CompareMath {
    /// The relative change vs the previous period; nil without a previous amount.
    public static func change(_ now: Int, _ before: Int) -> Double? {
        before == 0 ? nil : Double(now - before) / Double(before)
    }

    /// `part / whole`, 0 when there's nothing.
    public static func share(_ part: Int, _ whole: Int) -> Double {
        whole > 0 ? Double(part) / Double(whole) : 0
    }

    /// The comparison's average basket, rounded to the shekel like the web's KPI.
    public static func averageBasket(_ salesAgorot: Int, transactions: Int) -> Int {
        guard transactions > 0 else { return 0 }
        return Int((Double(salesAgorot) / Double(transactions) / 100).rounded()) * 100
    }

    /// The bar length of a stand against the leader (0…1).
    public static func bar(_ salesAgorot: Int, rows: [BranchStatsOut]) -> Double {
        let top = max(1, rows.map(\.salesAgorot).max() ?? 1)
        return Double(max(0, salesAgorot)) / Double(top)
    }
}

/// The office team's role choice: owner, staff with the default permissions, or staff with a
/// role (custom or a stand bundle). Mirrors the web's `StaffManager.tsx` single select.
public enum StaffRoleChoice: Hashable, Sendable, Identifiable {
    case owner
    case staff
    case role(UUID)

    public var id: String {
        switch self {
        case .owner: "owner"
        case .staff: "staff"
        case .role(let id): "role:\(id.uuidString)"
        }
    }

    public init(member: StaffOut) {
        if member.isOwner { self = .owner } else if let id = member.roleId { self = .role(id) } else { self = .staff }
    }

    /// The PATCH / invite body fields.
    public var role: String { self == .owner ? "owner" : "staff" }
    public var roleId: UUID? { if case .role(let id) = self { id } else { nil } }

    /// The choices a viewer may pick: owner only for owners (or when it is already the value).
    public static func options(roles: [StaffRoleOut], canGrantOwner: Bool, current: StaffRoleChoice? = nil) -> [StaffRoleChoice] {
        var out: [StaffRoleChoice] = []
        if canGrantOwner || current == .owner { out.append(.owner) }
        out.append(.staff)
        out += roles.map { .role($0.id) }
        return out
    }
}

public enum StaffRules {
    /// Who can change a member (the web: an owner's row only by an owner; never yourself).
    public static func canEdit(_ member: StaffOut, viewerIsOwner: Bool, viewerUserID: UUID?) -> Bool {
        if member.userId == viewerUserID { return false }
        return !member.isOwner || viewerIsOwner
    }

    /// "שליחת קוד כניסה": owners, for an active member with a verified sign-in number.
    public static func canSendCode(_ member: StaffOut, viewerIsOwner: Bool, viewerUserID: UUID?) -> Bool {
        viewerIsOwner && member.isActive && member.signinPhoneHint != nil && member.userId != viewerUserID
    }

    /// The invite form's address check (the API validates it again).
    public static func plausibleEmail(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = t.firstIndex(of: "@"), at != t.startIndex else { return false }
        let domain = t[t.index(after: at)...]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") && !t.contains(" ")
    }
}
