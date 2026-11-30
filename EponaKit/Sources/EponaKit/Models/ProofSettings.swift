import Foundation

// Stand payment settings (`app/modules/payment_proof/router.py`, `payments:manage`; the web's
// `components/payment-proof/PaymentSettings.tsx` + `ReceivingNumbers.tsx`): which till sales need
// a photo of the payment confirmation, the checks' tolerances, GPS and gallery, the alerts, the
// receiving account's names and the Bit/PayBox numbers. The gateway credentials (Grow, PayPlus,
// Cardcom) stay on the web.

/// spec: ProofSettingsOut
public struct ProofSettingsOut: Codable, Sendable, Hashable {
    /// The name the receiving account shows in Bit / PayBox (up to five).
    public let accountNames: [String]?
    /// The older single receiving number (also in `accountPhones`).
    public let accountPhone: String?
    public let accountPhones: [String]?
    public let alertPush: Bool?
    public let alertWhatsappPhone: String?
    public let amountToleranceAgorot: Int?
    public let captureWindowMinutes: Int?
    /// Cash from this amount needs a photo; nil = never.
    public let cashThresholdAgorot: Int?
    public let galleryAllowed: Bool?
    public let gpsEnabled: Bool?
    public let gpsRadiusM: Int?
    public let missingGraceMinutes: Int?
    public let nearDuplicateBits: Int
    /// `bit` | `paybox` | `card`.
    public let photoMethods: [String]?
    public let timeWindowMinutes: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accountNames = "account_names"
        case accountPhone = "account_phone"
        case accountPhones = "account_phones"
        case alertPush = "alert_push"
        case alertWhatsappPhone = "alert_whatsapp_phone"
        case amountToleranceAgorot = "amount_tolerance_agorot"
        case captureWindowMinutes = "capture_window_minutes"
        case cashThresholdAgorot = "cash_threshold_agorot"
        case galleryAllowed = "gallery_allowed"
        case gpsEnabled = "gps_enabled"
        case gpsRadiusM = "gps_radius_m"
        case missingGraceMinutes = "missing_grace_minutes"
        case nearDuplicateBits = "near_duplicate_bits"
        case photoMethods = "photo_methods"
        case timeWindowMinutes = "time_window_minutes"
    }
}

/// `PUT /v1/payments/proof-settings`: every rule field is sent (an absent one goes back to the
/// server's default). The receiving numbers are left out on purpose: they change only through
/// `PUT .../phones`, and the API keeps them when the request doesn't carry them.
/// spec: ProofSettingsIn
public struct ProofSettingsIn: Codable, Sendable, Hashable {
    public var accountNames: [String]?
    public var alertPush: Bool?
    public var alertWhatsappPhone: String?
    public var amountToleranceAgorot: Int?
    public var captureWindowMinutes: Int?
    public var cashThresholdAgorot: Int?
    public var galleryAllowed: Bool?
    public var gpsEnabled: Bool?
    public var gpsRadiusM: Int?
    public var missingGraceMinutes: Int?
    public var photoMethods: [String]?
    public var timeWindowMinutes: Int?

    public init(
        photoMethods: [String], cashThresholdAgorot: Int?, amountToleranceAgorot: Int, timeWindowMinutes: Int,
        captureWindowMinutes: Int, gpsEnabled: Bool, gpsRadiusM: Int, galleryAllowed: Bool,
        missingGraceMinutes: Int, alertPush: Bool, alertWhatsappPhone: String?, accountNames: [String]
    ) {
        self.photoMethods = photoMethods
        self.cashThresholdAgorot = cashThresholdAgorot
        self.amountToleranceAgorot = amountToleranceAgorot
        self.timeWindowMinutes = timeWindowMinutes
        self.captureWindowMinutes = captureWindowMinutes
        self.gpsEnabled = gpsEnabled
        self.gpsRadiusM = gpsRadiusM
        self.galleryAllowed = galleryAllowed
        self.missingGraceMinutes = missingGraceMinutes
        self.alertPush = alertPush
        self.alertWhatsappPhone = alertWhatsappPhone
        self.accountNames = accountNames
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accountNames = "account_names"
        case alertPush = "alert_push"
        case alertWhatsappPhone = "alert_whatsapp_phone"
        case amountToleranceAgorot = "amount_tolerance_agorot"
        case captureWindowMinutes = "capture_window_minutes"
        case cashThresholdAgorot = "cash_threshold_agorot"
        case galleryAllowed = "gallery_allowed"
        case gpsEnabled = "gps_enabled"
        case gpsRadiusM = "gps_radius_m"
        case missingGraceMinutes = "missing_grace_minutes"
        case photoMethods = "photo_methods"
        case timeWindowMinutes = "time_window_minutes"
    }
}

/// Every number Bit/PayBox payments may be sent to, replacing the stored list (empty = no
/// number check). Sent as typed; the API normalizes each one (422 `payment-proof-phone`).
/// spec: ReceivingPhonesIn
public struct ReceivingPhonesIn: Codable, Sendable, Hashable {
    public let phones: [String]

    public init(phones: [String]) { self.phones = phones }

    enum CodingKeys: String, CodingKey, CaseIterable { case phones }
}

/// spec: ReceivingPhonesOut
public struct ReceivingPhonesOut: Codable, Sendable, Hashable {
    /// Waiting receipts the server approved at once (sent to a newly added number).
    public let approved: Int
    public let phones: [String]

    enum CodingKeys: String, CodingKey, CaseIterable { case approved, phones }
}
