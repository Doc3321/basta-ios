import Foundation

/// What the signed-in person may open, from `/v1/auth/me` permissions (owners hold every
/// permission, `app/core/auth.py`). The API checks every call again; this only shapes the UI.
public struct Capabilities: Sendable, Hashable {
    public let permissions: Set<String>
    public let role: String

    public init(business: ActiveBusinessOut?) {
        permissions = Set(business?.permissions ?? [])
        role = business?.role ?? ""
    }

    public init(permissions: Set<String>, role: String) {
        self.permissions = permissions
        self.role = role
    }

    public var isOwner: Bool { role == "owner" }

    /// Chain control, stands, alerts (`chain:read`).
    public var chain: Bool { permissions.contains("chain:read") }
    /// Orders board, reports, forecast and the supplier sheet (`shop:read`).
    public var shop: Bool { permissions.contains("shop:read") }
    public var manageShop: Bool { permissions.contains("shop:manage") }
    /// "Ask your business" (`shop:read` + `ai:use`, charged in AI credits).
    public var ask: Bool { shop && permissions.contains("ai:use") }
    /// The evening briefing (`settings:manage`, as the API requires).
    public var briefing: Bool { permissions.contains("settings:manage") }
    /// The till (`pos:sell`).
    public var sell: Bool { permissions.contains("pos:sell") }

    /// A stand employee (`stall_employee` bundle): their own station only, never beyond it
    /// (`permissions.employee_only` on the API).
    public var employee: Bool {
        permissions.contains("station:self") && !chain && !shop && !ops && !permissions.contains("finance:read")
    }
    /// A barber (`booking:self`, `permissions.CALENDAR_ONLY` on the API): their own calendar only.
    public var calendarOnly: Bool { permissions.contains("booking:self") && !permissions.contains("booking:read") }
    /// Every calendar (`booking:read`).
    public var calendars: Bool { permissions.contains("booking:read") }

    /// A barbershop's own layout: the calendar first, none of the stands' screens. By the type the
    /// owner chose, never guessed from the switched-on features: every business can take
    /// appointments, and all the other types keep the stands' layout.
    public func salonLayout(type: String?) -> Bool {
        calendars && !employee && type == "hair"
    }

    /// The live employee board and the close review (`ops:read`; deciding needs `ops:manage`).
    public var ops: Bool { permissions.contains("ops:read") }
    public var manageOps: Bool { permissions.contains("ops:manage") }
    /// The supply request queue (`supply:manage`).
    public var supply: Bool { permissions.contains("supply:manage") }
    /// Payment proof review (`shop:manage`, as the API's review endpoint requires).
    public var reviewProofs: Bool { manageShop }
    /// Today's totals by method (`payments:read`).
    public var payments: Bool { permissions.contains("payments:read") }
    /// Closing a branch's day (`ops:manage` or `finance:manage`).
    public var closeBranch: Bool { manageOps || permissions.contains("finance:manage") }
    /// Staff sign-ins: the employee-app invites and the team invite link (`staff:manage`, as
    /// `stall_ops/invites.py` requires; owners hold it).
    public var manageStaff: Bool { permissions.contains("staff:manage") }
    /// "מחשבון רווח": whoever sees the money (`finance:read`) and owners (the web's `canSeeProfit`).
    public var profit: Bool { isOwner || permissions.contains("finance:read") }
    /// The business's own Epona plan (`billing:manage`, as the API requires).
    public var managePlan: Bool { permissions.contains("billing:manage") }
    /// "צור תחנה": owners and whoever manages the shop (the web's `canManageStands`).
    public var manageStands: Bool { isOwner || manageShop }
    /// Anything on the managers' stall screens.
    public var stallManager: Bool { ops || supply || reviewProofs || payments }

    /// Managers and owners land on the control center; sellers on the till.
    public var home: Home {
        if calendarOnly { return .calendar }
        if employee { return .station }
        if chain { return .chain }
        if shop { return .orders }
        if sell { return .pos }
        return .none
    }

    public enum Home: Sendable { case chain, orders, pos, station, calendar, none }

    /// Every tab this person could have, in order.
    private var candidates: [AppTab] {
        if calendarOnly { return [.calendar] }
        if employee { return [.station, .me] + (sell ? [.pos] : []) + [.wallet, .closeDay] }
        var out: [AppTab] = []
        if chain { out.append(.today) }
        if stallManager { out.append(.ops) }
        if shop { out.append(.orders) }
        if sell { out.append(.pos) }
        if chain || shop { out.append(.insights) }
        return out
    }

    /// The tab bar for this person, in order: at most four plus More, so iOS never folds tabs
    /// into its own "More". When there are more, the till steps into More first (owners and
    /// managers rarely sell), then the last ones. "Ask your business" lives at the top of Insights.
    public var tabs: [AppTab] {
        // The website's bar on /station: five tabs, no More (the top bar holds the rest).
        if employee { return candidates }
        var out = candidates
        while out.count > 4 {
            if let till = out.firstIndex(of: .pos) { out.remove(at: till) } else { out.removeLast() }
        }
        return out + [.more]
    }

    /// Screens that didn't fit the tab bar; More lists them.
    public var overflow: [AppTab] { candidates.filter { !tabs.contains($0) } }

    // MARK: the stand app's tab bar

    /// Owners and managers of a business that sells at its stands only (`channels.online` false,
    /// known from `/v1/chain/today`, so `chain:read`) with the control center (`ops:read`) get
    /// the stand tab bar. Employees keep their station tabs.
    public var standLayoutEligible: Bool { !employee && chain && ops }

    /// בית (the control center) · עובדים · רישום מכירה (the till, prominent in the middle) ·
    /// מלאי (day opening, add stock, transfers, products) · עוד. A tab shows only with its
    /// permission; the middle one needs `pos:sell`.
    public var standTabs: [AppTab] {
        var out: [AppTab] = [.today, .employees]
        if sell { out.append(.sale) }
        if supply || ops || manageShop { out.append(.stock) }
        return out + [.more]
    }

    /// What More lists in the stand layout: the managers' stall screens, insights, orders.
    public var standOverflow: [AppTab] {
        var out: [AppTab] = []
        if stallManager { out.append(.ops) }
        if chain || shop { out.append(.insights) }
        return out
    }
}

public enum AppTab: String, Sendable, Hashable, CaseIterable {
    case today, ops, orders, pos, insights, station, me, more
    /// The stand layout's own tabs.
    case employees, sale, stock
    /// "תורים": a barber's only tab, and a barbershop's first.
    case calendar
    /// A stand employee's own: "ארנק" and "סגירת קופה".
    case wallet, closeDay
}
