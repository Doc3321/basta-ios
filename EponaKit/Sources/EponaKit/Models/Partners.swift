import Foundation

// "שותפים" (`stall_ops/partners.py`, the web's `components/control/Partners.tsx`): the owners of
// the business and the partner invites still open. A partner is another owner, invited by SMS
// (name + Israeli mobile, a single-use link valid 7 days); they confirm the phone with a code and
// pick a password (owners always have a password and a second factor; email is optional).

/// One owner of the business.
/// spec: PartnerOut
public struct PartnerOut: Codable, Sendable, Hashable, Identifiable {
    /// nil for accounts without an email (joined by SMS).
    public let email: String?
    public let joinedAt: Date
    public let membershipId: UUID
    public let name: String
    /// E.164, where their sign-in codes go (when SMS codes are on).
    public let phone: String?
    public let status: String
    public let userId: UUID
    public let you: Bool

    public var id: UUID { membershipId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case email, name, phone, status, you
        case joinedAt = "joined_at"
        case membershipId = "membership_id"
        case userId = "user_id"
    }
}

/// A partner invite still open (not used, not cancelled).
/// spec: PartnerInviteOut
public struct PartnerInviteOut: Codable, Sendable, Hashable, Identifiable {
    public let expired: Bool
    public let expiresAt: Date
    public let id: UUID
    public let name: String
    /// E.164.
    public let phone: String
    public let sentAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expired, id, name, phone
        case expiresAt = "expires_at"
        case sentAt = "sent_at"
    }
}

/// `GET /v1/stall-ops/partners` (owners only).
/// spec: PartnersOut
public struct PartnersOut: Codable, Sendable, Hashable {
    public let invites: [PartnerInviteOut]
    public let owners: [PartnerOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case invites, owners }
}

/// "הוספת שותף/ה": name + mobile (any common Israeli form).
/// spec: PartnerInviteIn
public struct PartnerInviteIn: Codable, Sendable, Hashable {
    /// "he" (default) or "en": the text and the join page's language.
    public let locale: String?
    public let name: String
    public let phone: String
    /// Text the link (default); the link is returned either way.
    public let sendSms: Bool?

    public init(name: String, phone: String, locale: String?, sendSms: Bool? = true) {
        self.name = name
        self.phone = phone
        self.locale = locale
        self.sendSms = sendSms
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case locale, name, phone
        case sendSms = "send_sms"
    }
}

/// The invite that went out: the link is always here, to copy or share when the text couldn't go.
/// spec: PartnerInviteSentOut
public struct PartnerInviteSentOut: Codable, Sendable, Hashable, Identifiable {
    public let invite: PartnerInviteOut
    public let smsSent: Bool
    public let url: String

    public var id: UUID { invite.id }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case invite, url
        case smsSent = "sms_sent"
    }
}

/// Taking owner rights away: down to a manager, or out of the business.
public enum PartnerRemoval: String, Codable, Sendable, CaseIterable {
    case manager, remove
}

/// spec: PartnerRemoveIn
public struct PartnerRemoveIn: Codable, Sendable, Hashable {
    public let to: PartnerRemoval

    public init(to: PartnerRemoval) { self.to = to }

    enum CodingKeys: String, CodingKey, CaseIterable { case to }
}

/// The partner sheet's phone check (mirrors the web's `partners-logic.ts::partnerPhoneOk` and the
/// server's `partners._phone`): an Israeli mobile, 05X-XXX-XXXX, +972 5X… or 972 5X….
public enum PartnerPhone {
    public static func isValid(_ raw: String) -> Bool {
        var digits = String(raw.filter { $0.isASCII && $0.isNumber })
        if digits.hasPrefix("00972") { digits.removeFirst(2) }
        if digits.hasPrefix("972") { digits = "0" + digits.dropFirst(3) }
        return digits.count == 10 && digits.hasPrefix("05")
    }
}
