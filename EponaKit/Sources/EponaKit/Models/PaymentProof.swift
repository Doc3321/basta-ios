import Foundation

// Payment proof at the till and Pay by QR (`app/modules/payment_proof`,
// `docs/runbooks/payment-proof.md`, `docs/runbooks/payments-israel.md`), and the owner/staff
// account deletion (`app/modules/privacy/staff_account.py`).

public enum ProofStatus: String, OpenEnum, CaseIterable {
    case awaitingPhoto = "awaiting_photo"
    case processing, verified
    case needsReview = "needs_review"
    case flagged
    case unknown
    public static var unknownValue: ProofStatus { .unknown }
}

public enum ProofPhotoStatus: String, OpenEnum, CaseIterable {
    case processing, ready, failed, none
    case unknown
    public static var unknownValue: ProofPhotoStatus { .unknown }
}

public enum ProofReview: String, OpenEnum, CaseIterable {
    case approved, rejected
    case unknown
    public static var unknownValue: ProofReview { .unknown }
}

public enum ReasonSeverity: String, OpenEnum, CaseIterable {
    case flag, review, info
    case unknown
    public static var unknownValue: ReasonSeverity { .unknown }
}

/// spec: PosProofRulesOut
public struct PosProofRulesOut: Codable, Sendable, Hashable {
    public let cashThresholdAgorot: Int?
    public let galleryAllowed: Bool
    public let gateway: String
    public let gatewayDemo: Bool
    public let gpsEnabled: Bool
    public let photoMethods: [String]

    public init(photoMethods: [String], cashThresholdAgorot: Int?, gpsEnabled: Bool = false, galleryAllowed: Bool = false) {
        self.photoMethods = photoMethods
        self.cashThresholdAgorot = cashThresholdAgorot
        self.gpsEnabled = gpsEnabled
        self.galleryAllowed = galleryAllowed
        self.gateway = "demo"
        self.gatewayDemo = true
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cashThresholdAgorot = "cash_threshold_agorot"
        case galleryAllowed = "gallery_allowed"
        case gateway
        case gatewayDemo = "gateway_demo"
        case gpsEnabled = "gps_enabled"
        case photoMethods = "photo_methods"
    }
}

/// spec: ProofReasonOut
public struct ProofReasonOut: Codable, Sendable, Hashable {
    public let code: String
    public let severity: ReasonSeverity

    enum CodingKeys: String, CodingKey, CaseIterable { case code, severity }
}

/// spec: ProofStatusOut
public struct ProofStatusOut: Codable, Sendable, Hashable {
    public let duplicate: Bool?
    public let id: UUID
    public let reasons: [ProofReasonOut]
    public let saleClientUuid: String
    public let status: ProofStatus

    enum CodingKeys: String, CodingKey, CaseIterable {
        case duplicate, id, reasons
        case saleClientUuid = "sale_client_uuid"
        case status
    }
}

/// spec: ExtractionOut
public struct ExtractionOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int?
    public let confidence: String?
    /// The payment time printed on the confirmation.
    public let paidAt: Date?
    public let provider: String?
    /// Who the money was sent to, as printed.
    public let recipientName: String?
    public let recipientPhone: String?
    public let reference: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case confidence
        case paidAt = "paid_at"
        case provider
        case recipientName = "recipient_name"
        case recipientPhone = "recipient_phone"
        case reference
    }
}

/// The earlier proof a duplicate repeats, for the side-by-side view. Outside the viewer's
/// stands (`inScope == false`) only its time and amount come back.
/// spec: DuplicateOfOut
public struct DuplicateOfOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int?
    public let branchName: String?
    public let capturedAt: Date?
    public let inScope: Bool
    public let method: String?
    /// Signed, only once the photo is clean.
    public let photoUrl: String?
    public let proofId: UUID?
    /// duplicate_image | near_duplicate | duplicate_reference
    public let reason: String
    public let receivedAt: Date?
    public let saleId: UUID?
    public let soldAt: Date?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchName = "branch_name"
        case capturedAt = "captured_at"
        case inScope = "in_scope"
        case method
        case photoUrl = "photo_url"
        case proofId = "proof_id"
        case reason
        case receivedAt = "received_at"
        case saleId = "sale_id"
        case soldAt = "sold_at"
        case workerName = "worker_name"
    }

    /// When the earlier sale happened (or its photo arrived).
    public var when: Date? { soldAt ?? receivedAt }
}

/// spec: ProofOut
public struct ProofOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int?
    public let branchName: String?
    public let createdAt: Date
    public let duplicateOf: DuplicateOfOut?
    public let extraction: ExtractionOut?
    public let hasLocation: Bool
    public let id: UUID
    public let method: String?
    public let photoStatus: ProofPhotoStatus
    public let reasons: [ProofReasonOut]
    public let review: ProofReview?
    public let soldAt: Date?
    public var status: ProofStatus
    public let workerId: UUID?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchName = "branch_name"
        case createdAt = "created_at"
        case duplicateOf = "duplicate_of"
        case extraction
        case hasLocation = "has_location"
        case id, method
        case photoStatus = "photo_status"
        case reasons, review
        case soldAt = "sold_at"
        case status
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// spec: ProofDetailOut
public struct ProofDetailOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int?
    public let branchName: String?
    public let capturedAt: Date?
    public let createdAt: Date?
    public let distanceM: Double?
    public let duplicateOf: DuplicateOfOut?
    /// The camera's own time (EXIF), when it wrote one.
    public let exifAt: Date?
    public let extraction: ExtractionOut?
    public let gpsRadiusM: Int?
    public let id: UUID
    public let lines: [ProofLineOut]
    public let method: String?
    public let photoStatus: ProofPhotoStatus
    /// A signed link, only once the photo is clean.
    public let photoUrl: String?
    public let reasons: [ProofReasonOut]
    public let review: ProofReview?
    public let reviewNote: String?
    public let soldAt: Date?
    public let source: String?
    public let status: ProofStatus
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchName = "branch_name"
        case capturedAt = "captured_at"
        case createdAt = "created_at"
        case distanceM = "distance_m"
        case duplicateOf = "duplicate_of"
        case exifAt = "exif_at"
        case extraction
        case gpsRadiusM = "gps_radius_m"
        case id, lines, method
        case photoStatus = "photo_status"
        case photoUrl = "photo_url"
        case reasons, review
        case reviewNote = "review_note"
        case soldAt = "sold_at"
        case source, status
        case workerName = "worker_name"
    }
}

/// spec: ProofLineOut
public struct ProofLineOut: Codable, Sendable, Hashable {
    public let name: String
    public let quantity: Int
    public let unitPriceAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, quantity
        case unitPriceAgorot = "unit_price_agorot"
    }
}

/// spec: ProofSummaryOut
public struct ProofSummaryOut: Codable, Sendable, Hashable {
    public let awaitingPhoto: Int
    public let flagged: Int
    public let needsReview: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case awaitingPhoto = "awaiting_photo"
        case flagged
        case needsReview = "needs_review"
    }

    /// The review queue's badge.
    public var toReview: Int { flagged + needsReview }
}

/// spec: ReviewIn
public struct ReviewIn: Codable, Sendable, Hashable {
    public let decision: ProofReview
    public let note: String?

    public init(decision: ProofReview, note: String?) {
        self.decision = decision
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case decision, note }
}

/// spec: RecheckIn
public struct RecheckIn: Codable, Sendable, Hashable {
    public let after: UUID?

    public init(after: UUID?) { self.after = after }

    enum CodingKeys: String, CodingKey, CaseIterable { case after }
}

/// spec: RecheckOut
public struct RecheckOut: Codable, Sendable, Hashable {
    public let checked: Int
    public let approved: Int
    public let next: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable { case checked, approved, next }
}

/// spec: BulkReviewIn
public struct BulkReviewIn: Codable, Sendable, Hashable {
    public let decision: ProofReview?
    /// needs_review | flagged | queue
    public let status: String?
    public let note: String?
    public let branchId: UUID?

    public init(decision: ProofReview? = .approved, status: String?, note: String?, branchId: UUID? = nil) {
        self.branchId = branchId
        self.decision = decision
        self.status = status
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case decision, status, note
        case branchId = "branch_id"
    }
}

/// spec: BulkReviewOut
public struct BulkReviewOut: Codable, Sendable, Hashable {
    public let updated: Int
    public let remaining: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case updated, remaining }
}

/// spec: LiveTotalsOut
public struct LiveTotalsOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let branches: [GroupTotalOut]
    public let count: Int
    public let day: LocalDate
    public let flagged: Int
    public let gatewayAgorot: Int
    public let methods: [MethodTotalOut]
    public let workers: [GroupTotalOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branches, count, day, flagged
        case gatewayAgorot = "gateway_agorot"
        case methods, workers
    }
}

/// spec: GroupTotalOut
public struct GroupTotalOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let byMethod: [String: Int]
    public let count: Int
    public let id: UUID?
    public let name: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case byMethod = "by_method"
        case count, id, name
    }
}

/// spec: MethodTotalOut
public struct MethodTotalOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    /// `recorded` at the till, or `gateway` (paid by QR through the PSP).
    public let channel: String
    public let count: Int
    public let method: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case channel, count, method
    }
}

// MARK: Pay by QR

public enum QrStatus: String, OpenEnum, CaseIterable {
    case pending, paid, cancelled, expired
    case unknown
    public static var unknownValue: QrStatus { .unknown }
}

/// spec: QrCheckoutIn
public struct QrCheckoutIn: Codable, Sendable, Hashable {
    public let amountAgorot: Int?
    public let branchId: UUID?
    public let clientUuid: String
    public let items: [QrItemIn]?
    public let shiftUuid: String?

    public init(clientUuid: String, items: [QrItemIn], amountAgorot: Int? = nil, branchId: UUID?, shiftUuid: String?) {
        self.clientUuid = clientUuid
        self.items = items
        self.amountAgorot = amountAgorot
        self.branchId = branchId
        self.shiftUuid = shiftUuid
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case items
        case shiftUuid = "shift_uuid"
    }
}

/// spec: QrItemIn
public struct QrItemIn: Codable, Sendable, Hashable {
    public let name: String?
    public let options: [String]?
    public let productId: UUID?
    public let quantity: Int
    public let unitPriceAgorot: Int

    public init(productId: UUID?, quantity: Int, unitPriceAgorot: Int, options: [String], name: String? = nil) {
        self.productId = productId
        self.quantity = quantity
        self.unitPriceAgorot = unitPriceAgorot
        self.options = options
        self.name = name
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, options
        case productId = "product_id"
        case quantity
        case unitPriceAgorot = "unit_price_agorot"
    }
}

/// spec: QrCheckoutOut
public struct QrCheckoutOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let clientUuid: String
    public let demo: Bool
    public let expiresAt: Date
    public let id: UUID
    public let method: String?
    public let paidAt: Date?
    public let payUrl: String
    public let provider: String
    public let saleId: UUID?
    public let status: QrStatus

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case clientUuid = "client_uuid"
        case demo
        case expiresAt = "expires_at"
        case id, method
        case paidAt = "paid_at"
        case payUrl = "pay_url"
        case provider
        case saleId = "sale_id"
        case status
    }
}

// MARK: staff / owner account deletion

/// spec: StaffAccountDeletionOut
public struct StaffAccountDeletionOut: Codable, Sendable, Hashable {
    public let allowed: Bool
    public let blockers: [AccountDeletionBlockerOut]
    public let leaves: [AccountBusinessOut]
    public let platformAdmin: Bool
    public let suspends: [AccountBusinessOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allowed, blockers, leaves
        case platformAdmin = "platform_admin"
        case suspends
    }
}

public enum DeletionBlock: String, OpenEnum, CaseIterable {
    case otherMembers = "other_members"
    case paidPlan = "paid_plan"
    case unknown
    public static var unknownValue: DeletionBlock { .unknown }
}

/// spec: AccountDeletionBlockerOut
public struct AccountDeletionBlockerOut: Codable, Sendable, Hashable {
    public let businessId: UUID
    public let businessName: String
    public let otherMembers: Int?
    public let reason: DeletionBlock

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessId = "business_id"
        case businessName = "business_name"
        case otherMembers = "other_members"
        case reason
    }
}

/// spec: AccountBusinessOut
public struct AccountBusinessOut: Codable, Sendable, Hashable {
    public let businessId: UUID
    public let businessName: String
    public let role: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessId = "business_id"
        case businessName = "business_name"
        case role
    }
}

/// spec: StaffAccountDeleteIn
public struct StaffAccountDeleteIn: Codable, Sendable, Hashable {
    public let confirm: Bool

    public init() { confirm = true }

    enum CodingKeys: String, CodingKey, CaseIterable { case confirm }
}

/// spec: StaffAccountDeletedOut
public struct StaffAccountDeletedOut: Codable, Sendable, Hashable {
    public let businessesLeft: Int
    public let businessesSuspended: Int
    public let deletedAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessesLeft = "businesses_left"
        case businessesSuspended = "businesses_suspended"
        case deletedAt = "deleted_at"
    }
}

/// spec: ReverifyIn
public struct ReverifyIn: Codable, Sendable, Hashable {
    public let code: String
    public let password: String?

    /// Phone sign-in accounts (no password) send the SMS code alone.
    public init(code: String, password: String?) {
        self.code = code
        self.password = password
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, password }
}
