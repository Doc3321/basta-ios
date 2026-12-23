import Foundation

// Appointments ("תורים", `app/modules/scheduling`, the web's `components/engage/office`): the day of
// everyone who can be booked, side by side; booking someone who called, moving, marking and taking
// the money. A barber (`booking:self`) gets their own calendar from the same endpoints.

public enum AppointmentStatus: String, OpenEnum, CaseIterable {
    case booked, done
    case noShow = "no_show"
    case cancelled
    case unknown
    public static var unknownValue: AppointmentStatus { .unknown }
}

/// How a customer paid at the chair (`scheduling/money.py::Method`).
public enum AppointmentPayMethod: String, OpenEnum, CaseIterable {
    case cash, bit, paybox
    case cardTerminal = "card_terminal"
    case transfer, other
    case unknown
    public static var unknownValue: AppointmentPayMethod { .unknown }

    /// What the picker offers.
    public static let offered: [AppointmentPayMethod] = [.cash, .bit, .paybox, .cardTerminal]
}

/// One thing in a person's calendar: an appointment, a class they teach or time off.
/// spec: CalendarItem
public struct CalendarItemOut: Codable, Sendable, Hashable, Identifiable {
    public let endsAt: Date
    public let id: UUID
    public let kind: String
    public let meta: [String: JSONValue]
    public let startsAt: Date
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, meta, title
        case endsAt = "ends_at"
        case startsAt = "starts_at"
    }
}

extension CalendarItemOut {
    public var isAppointment: Bool { kind == "appointment" }
    public var isTimeOff: Bool { kind == "time_off" }
    public var status: AppointmentStatus {
        meta["status"]?.string.map { AppointmentStatus(rawValue: $0) ?? .unknown } ?? .unknown
    }
    /// Who it is for; a class or time off shows its title.
    public var client: String { meta["client"]?.string ?? title }
    public var service: String? { meta["service"]?.string }
    /// The customer tapped "I'm coming".
    public var confirmed: Bool { if case .bool(true)? = meta["confirmed"] { true } else { false } }
    public var priceAgorot: Int? { meta["price_agorot"]?.int }
    public var paidAgorot: Int? { meta["paid_agorot"]?.int }
    public var paidMethod: AppointmentPayMethod? {
        meta["paid_method"]?.string.map { AppointmentPayMethod(rawValue: $0) ?? .unknown }
    }
}

/// spec: StaffCalendar
public struct StaffCalendarOut: Codable, Sendable, Hashable, Identifiable {
    public let items: [CalendarItemOut]
    public let name: String
    public let userId: UUID

    public var id: UUID { userId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case items, name
        case userId = "user_id"
    }
}

/// A service: its length, price and who gives it (nobody listed = anyone).
/// spec: TypeOut
public struct AppointmentTypeOut: Codable, Sendable, Hashable, Identifiable {
    public let durationMin: Int?
    public let id: UUID
    public let name: String
    public let priceAgorot: Int?
    public let staffIds: [UUID]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name
        case durationMin = "duration_min"
        case priceAgorot = "price_agorot"
        case staffIds = "staff_ids"
    }
}

/// Someone who called: found by phone, or a new client.
/// spec: WalkInIn
public struct WalkInIn: Codable, Sendable, Hashable {
    public let name: String
    public let phone: String?

    public init(name: String, phone: String?) {
        self.name = name
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case name, phone }
}

/// spec: StaffAppointmentIn
public struct StaffAppointmentIn: Codable, Sendable, Hashable {
    public let customer: WalkInIn?
    public let notes: String?
    public let staffId: UUID?
    public let startsAt: Date
    public let typeId: UUID

    public init(customer: WalkInIn, notes: String?, staffId: UUID?, startsAt: Date, typeId: UUID) {
        self.customer = customer
        self.notes = notes
        self.staffId = staffId
        self.startsAt = startsAt
        self.typeId = typeId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case customer, notes
        case staffId = "staff_id"
        case startsAt = "starts_at"
        case typeId = "type_id"
    }
}

/// spec: AppointmentOut
public struct AppointmentOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let staffId: UUID
    public let startsAt: Date
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, status
        case staffId = "staff_id"
        case startsAt = "starts_at"
    }
}

/// spec: AppointmentMove
public struct AppointmentMoveIn: Codable, Sendable, Hashable {
    public let staffId: UUID?
    public let startsAt: Date

    public init(staffId: UUID?, startsAt: Date) {
        self.staffId = staffId
        self.startsAt = startsAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case staffId = "staff_id"
        case startsAt = "starts_at"
    }
}

/// spec: AppointmentPatch
public struct AppointmentPatchIn: Codable, Sendable, Hashable {
    public let status: String?

    public init(status: AppointmentStatus) { self.status = status.rawValue }

    enum CodingKeys: String, CodingKey, CaseIterable { case status }
}

/// spec: AppointmentPayIn
public struct AppointmentPayIn: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let method: String

    public init(amountAgorot: Int, method: AppointmentPayMethod) {
        self.amountAgorot = amountAgorot
        self.method = method.rawValue
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case method
        case amountAgorot = "amount_agorot"
    }
}

/// spec: AppointmentPaidOut
public struct AppointmentPaidOut: Codable, Sendable, Hashable {
    public let id: UUID
    public let paidAgorot: Int?
    public let paidMethod: String?
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, status
        case paidAgorot = "paid_agorot"
        case paidMethod = "paid_method"
    }
}

/// Someone on the waiting list for a day.
/// spec: WaitingOut
public struct WaitingOut: Codable, Sendable, Hashable {
    public let client: String
    public let clientId: UUID
    public let service: String
    public let staffId: UUID?
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case client, service, status
        case clientId = "client_id"
        case staffId = "staff_id"
    }
}

/// spec: BarberOut
public struct BarberOut: Codable, Sendable, Hashable, Identifiable {
    public let hasHours: Bool
    public let name: String
    public let phoneHint: String?
    public let upcoming: Int
    public let userId: UUID

    public var id: UUID { userId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, upcoming
        case hasHours = "has_hours"
        case phoneHint = "phone_hint"
        case userId = "user_id"
    }
}

/// spec: BarberIn
public struct BarberIn: Codable, Sendable, Hashable {
    public let locale: String?
    public let name: String
    public let phone: String
    public let sendSms: Bool?

    public init(name: String, phone: String, sendSms: Bool, locale: AppLocale) {
        self.name = name
        self.phone = phone
        self.sendSms = sendSms
        self.locale = locale.rawValue
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case locale, name, phone
        case sendSms = "send_sms"
    }
}

/// spec: BarberAddedOut
public struct BarberAddedOut: Codable, Sendable, Hashable {
    public let loginUrl: String
    public let name: String
    public let smsSent: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case loginUrl = "login_url"
        case smsSent = "sms_sent"
    }
}

/// spec: StaffRevenueOut
public struct StaffRevenueOut: Codable, Sendable, Hashable, Identifiable {
    public let byMethod: [String: Int]
    public let done: Int
    public let name: String
    public let noShow: Int
    public let revenueAgorot: Int
    /// Done, with no payment recorded.
    public let unpaid: Int
    public let userId: UUID

    public var id: UUID { userId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case done, name, unpaid
        case byMethod = "by_method"
        case noShow = "no_show"
        case revenueAgorot = "revenue_agorot"
        case userId = "user_id"
    }
}

/// spec: RevenueOut
public struct RevenueOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    public let revenueAgorot: Int
    public let staff: [StaffRevenueOut]
    public let start: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end, staff, start
        case revenueAgorot = "revenue_agorot"
    }
}

/// What kind of business it is ("hair", "flower_shop", "coach"...).
/// spec: BusinessTypeOut
public struct BusinessTypeOut: Codable, Sendable, Hashable {
    public let key: String

    enum CodingKeys: String, CodingKey, CaseIterable { case key }
}

/// Only the business's type is read here.
/// spec: OnboardingOut
public struct OnboardingOut: Codable, Sendable, Hashable {
    public let businessType: BusinessTypeOut?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessType = "business_type"
    }
}
