import Foundation

// Manual transfers between stands ("העברת זרים", `stall_ops/manual_transfer.py`): the owner or a
// manager moves bunches from one stand to another and both stands' stock changes at once
// (`POST /v1/stall-ops/transfers/manual`), undone with `POST .../manual/{batch}/undo` while the
// receiving stand still holds it. Mirrors the web's `components/control/ManualTransfer.tsx`.

/// spec: ManualReceiverOut
public struct ManualReceiverOut: Codable, Sendable, Hashable, Identifiable {
    /// Today is closed for them at this stand: nothing can be credited to them until reopened.
    public let closed: Bool
    /// What they hold at this stand today.
    public let left: Int
    public let name: String
    public let number: Int?
    public let onShift: Bool
    public let photoUrl: String?
    public let workerId: UUID

    public var id: UUID { workerId }

    public init(workerId: UUID, name: String, number: Int? = nil, photoUrl: String? = nil,
                onShift: Bool = false, left: Int = 0, closed: Bool = false) {
        self.workerId = workerId
        self.name = name
        self.number = number
        self.photoUrl = photoUrl
        self.onShift = onShift
        self.left = left
        self.closed = closed
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closed, left, name, number
        case onShift = "on_shift"
        case photoUrl = "photo_url"
        case workerId = "worker_id"
    }
}

/// spec: ManualStockOut
public struct ManualStockOut: Codable, Sendable, Hashable {
    public let left: Int
    public let productId: UUID

    public init(productId: UUID, left: Int) {
        self.productId = productId
        self.left = left
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case left
        case productId = "product_id"
    }
}

/// spec: ManualStandOut
public struct ManualStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    /// The stand's own day is closed (its close or End of Day): nothing can leave it.
    public let closedFrom: Bool
    /// Units left at the stand now.
    public let left: Int
    /// What closes today for the default receiver here, to reopen like the day opening.
    public let locks: [DayLockOut]
    public let name: String
    /// Who gets the stock by default when this stand receives (nil: nobody works here today).
    public let receiver: ManualReceiverOut?
    public let receivers: [ManualReceiverOut]
    /// Per product, only what is there.
    public let stock: [ManualStockOut]

    public var id: UUID { branchId }

    public init(branchId: UUID, name: String, left: Int, stock: [ManualStockOut], closedFrom: Bool = false,
                receiver: ManualReceiverOut? = nil, receivers: [ManualReceiverOut] = [], locks: [DayLockOut] = []) {
        self.branchId = branchId
        self.name = name
        self.left = left
        self.stock = stock
        self.closedFrom = closedFrom
        self.receiver = receiver
        self.receivers = receivers
        self.locks = locks
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case closedFrom = "closed_from"
        case left, locks, name, receiver, receivers, stock
    }
}

/// spec: ManualProductOut
public struct ManualProductOut: Codable, Sendable, Hashable, Identifiable {
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let priceAgorot: Int
    public let productId: UUID

    public var id: UUID { productId }

    public init(productId: UUID, nameHe: String, nameEn: String = "", photoUrl: String? = nil, priceAgorot: Int = 0) {
        self.productId = productId
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.photoUrl = photoUrl
        self.priceAgorot = priceAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ManualTransferSetupOut
public struct ManualTransferSetupOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    /// The catalog in the stock grid's order.
    public let products: [ManualProductOut]
    /// The caller's stands, by name.
    public let stands: [ManualStandOut]
    public let unitEn: String
    public let unitHe: String

    public init(day: LocalDate, unitHe: String = "זרים", unitEn: String = "bunches",
                stands: [ManualStandOut], products: [ManualProductOut]) {
        self.day = day
        self.unitHe = unitHe
        self.unitEn = unitEn
        self.stands = stands
        self.products = products
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, products, stands
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public func unit(locale: String) -> String { locale == "en" ? unitEn : unitHe }
}

/// spec: ManualTransferLineIn
public struct ManualTransferLineIn: Codable, Sendable, Hashable {
    public let productId: UUID
    public let quantity: Int

    public init(productId: UUID, quantity: Int) {
        self.productId = productId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case quantity
    }
}

/// spec: ManualTransferIn
public struct ManualTransferIn: Codable, Sendable, Hashable {
    /// One per confirmation: a replay answers with the same transfer and moves nothing more.
    public let clientUuid: String
    public let fromBranchId: UUID
    public let lines: [ManualTransferLineIn]
    public let note: String?
    public let toBranchId: UUID
    /// Who receives at the destination (default: the stand's receiver from the setup).
    public let toWorkerId: UUID?

    public init(clientUuid: String, fromBranchId: UUID, toBranchId: UUID, toWorkerId: UUID?,
                lines: [ManualTransferLineIn], note: String? = nil) {
        self.clientUuid = clientUuid
        self.fromBranchId = fromBranchId
        self.toBranchId = toBranchId
        self.toWorkerId = toWorkerId
        self.lines = lines
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientUuid = "client_uuid"
        case fromBranchId = "from_branch_id"
        case lines, note
        case toBranchId = "to_branch_id"
        case toWorkerId = "to_worker_id"
    }
}

/// spec: ManualTransferLineOut
public struct ManualTransferLineOut: Codable, Sendable, Hashable, Identifiable {
    public let fromAfter: Int
    public let fromBefore: Int
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let productId: UUID
    public let quantity: Int
    public let toAfter: Int
    public let toBefore: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fromAfter = "from_after"
        case fromBefore = "from_before"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case productId = "product_id"
        case quantity
        case toAfter = "to_after"
        case toBefore = "to_before"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ManualTransferOut
public struct ManualTransferOut: Codable, Sendable, Hashable {
    /// The undo's id (`POST /transfers/manual/{batch}/undo`).
    public let batch: String
    /// The receiving stand still holds every unit moved and both days are open.
    public let canUndo: Bool
    public let createdAt: Date
    public let day: LocalDate
    public let fromBranchId: UUID
    public let fromName: String
    public let lines: [ManualTransferLineOut]
    public let receiver: ManualReceiverOut?
    public let sentenceEn: String
    public let sentenceHe: String
    /// `accepted` (moved) or `undone`.
    public let status: String
    public let toBranchId: UUID
    public let toName: String
    public let total: Int
    public let transfers: [StandTransferOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case batch
        case canUndo = "can_undo"
        case createdAt = "created_at"
        case day
        case fromBranchId = "from_branch_id"
        case fromName = "from_name"
        case lines, receiver
        case sentenceEn = "sentence_en"
        case sentenceHe = "sentence_he"
        case status
        case toBranchId = "to_branch_id"
        case toName = "to_name"
        case total, transfers
    }

    public var undone: Bool { status == "undone" }

    public func sentence(locale: String) -> String { locale == "en" ? sentenceEn : sentenceHe }
}

/// spec: ManualUndoIn
public struct ManualUndoIn: Codable, Sendable, Hashable {
    public let note: String?

    public init(note: String? = nil) { self.note = note }

    enum CodingKeys: String, CodingKey, CaseIterable { case note }
}

extension API {
    /// The "העברת זרים" screen's data: the caller's stands with what each holds and who receives
    /// there, closed days with their locks, and the catalog (`ops:manage` or `supply:manage`).
    public static func getManualTransferSetup() -> Endpoint<ManualTransferSetupOut> {
        .init(.get, "/v1/stall-ops/transfers/manual/setup")
    }
    /// Moves the stock now, both stands in one transaction (409 `transfer-short`,
    /// `stand-day-closed`, `transfer-no-receiver`; idempotent by `client_uuid`).
    public static func createManualTransfer(_ body: ManualTransferIn) -> Endpoint<ManualTransferOut> {
        .json(.post, "/v1/stall-ops/transfers/manual", body)
    }
    /// The move backwards while the receiving stand still holds it (409 `manual-transfer-sold`,
    /// `manual-transfer-late`, `stand-day-closed`).
    public static func undoManualTransfer(_ batch: String, _ body: ManualUndoIn = ManualUndoIn()) -> Endpoint<ManualTransferOut> {
        let safe = batch.filter { $0.isLetter || $0.isNumber }
        return .json(.post, "/v1/stall-ops/transfers/manual/\(safe)/undo", body)
    }
}

// The day's transfers ("היסטוריית העברות", `stall_ops/transfer_history.py`): every transfer of
// today, newest first, each undoable ("בטל העברה") while the stock is still at the receiving stand.

/// spec: TransferHistoryOut
public struct TransferHistoryOut: Codable, Sendable, Hashable, Identifiable {
    public let canUndo: Bool?
    public let createdByName: String?
    public let decidedByName: String?
    public let transfer: StandTransferOut
    /// Why it can't be undone: `late`, `closed`, `sold`, `scope`, `role`.
    public let undoBlocker: String?
    public let undoneAt: Date?
    public let undoneByName: String?

    public var id: UUID { transfer.id }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canUndo = "can_undo"
        case createdByName = "created_by_name"
        case decidedByName = "decided_by_name"
        case transfer
        case undoBlocker = "undo_blocker"
        case undoneAt = "undone_at"
        case undoneByName = "undone_by_name"
    }
}

/// spec: TransferHistoryListOut
public struct TransferHistoryListOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    /// Units that moved today and stayed moved (undone ones left out).
    public let movedUnits: Int?
    public let transfers: [TransferHistoryOut]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case movedUnits = "moved_units"
        case transfers
    }
}

/// spec: TransferUndoIn
public struct TransferUndoIn: Codable, Sendable, Hashable {
    public let note: String?

    public init(note: String? = nil) { self.note = note }

    enum CodingKeys: String, CodingKey, CaseIterable { case note }
}

extension API {
    /// Today's transfers (`ops:read` or `supply:manage`, the caller's stands).
    public static func listTransferHistory() -> Endpoint<TransferHistoryListOut> {
        .init(.get, "/v1/stall-ops/transfers/history")
    }
    /// "בטל העברה": the stock goes back exactly where it came from (409 `transfer-sold`,
    /// `transfer-late`, `transfer-not-moved`, `stand-day-closed`); undoing twice is a no-op.
    public static func undoStallTransfer(_ transfer: UUID, _ body: TransferUndoIn = TransferUndoIn()) -> Endpoint<TransferHistoryOut> {
        .json(.post, "/v1/stall-ops/transfers/\(id(transfer))/undo", body)
    }
}
