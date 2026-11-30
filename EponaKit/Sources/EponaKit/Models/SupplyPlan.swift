import Foundation

// "מה להביא ולאן" (`GET /v1/ops/supply/plan`, `ops_rules/supply_plan.py`): for each product, how
// much each stand needs that day and where it comes from, nearest first (a stand nearby with
// spare, then the supplier in whole packs). Every number is the server's; moving stock is the
// shop's `POST /v1/shop/stock/transfer`, one tap per move.

/// spec: SupplyOrderPlanOut
public struct SupplyOrderPlanOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let hasMap: Bool
    public let orders: [PlanSupplierOrderOut]
    public let products: [PlanProductOut]
    public let supplierUnits: Int
    public let transfers: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case hasMap = "has_map"
        case orders, products
        case supplierUnits = "supplier_units"
        case transfers
    }
}

/// spec: PlanSupplierOrderOut
public struct PlanSupplierOrderOut: Codable, Sendable, Hashable {
    public let lines: [PlanOrderLineOut]
    public let supplier: PlanSupplierOut

    enum CodingKeys: String, CodingKey, CaseIterable { case lines, supplier }
}

/// spec: PlanOrderLineOut
public struct PlanOrderLineOut: Codable, Sendable, Hashable {
    public let packSize: Int
    public let packs: Int
    public let product: String
    public let productId: UUID
    public let units: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case packSize = "pack_size"
        case packs, product
        case productId = "product_id"
        case units
    }
}

/// spec: PlanSupplierOut
public struct PlanSupplierOut: Codable, Sendable, Hashable {
    public let name: String?
    public let packSize: Int
    public let phone: String?
    public let supplierId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case packSize = "pack_size"
        case phone
        case supplierId = "supplier_id"
    }
}

/// spec: PlanProductOut
public struct PlanProductOut: Codable, Sendable, Hashable, Identifiable {
    public let category: String?
    public let fromStands: Int
    public let lines: [PlanLineOut]
    public let need: Int
    public let product: String
    public let productId: UUID
    public let supplier: PlanSupplierOut
    public let supplierPacks: Int
    public let supplierUnits: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case category
        case fromStands = "from_stands"
        case lines, need, product
        case productId = "product_id"
        case supplier
        case supplierPacks = "supplier_packs"
        case supplierUnits = "supplier_units"
    }
}

/// spec: PlanLineOut
public struct PlanLineOut: Codable, Sendable, Hashable, Identifiable {
    public let branch: String
    public let branchId: UUID
    public let explainEn: String
    public let explainHe: String
    public let forecast: Int
    public let fromStands: Int
    public let moves: [PlanMoveOut]
    public let need: Int
    public let sentenceEn: String
    public let sentenceHe: String
    public let stock: Int
    public let supplierPacks: Int
    public let supplierUnits: Int

    public var id: UUID { branchId }

    public func sentence(_ locale: AppLocale) -> String { locale == .en ? sentenceEn : sentenceHe }
    public func explain(_ locale: AppLocale) -> String { locale == .en ? explainEn : explainHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branch
        case branchId = "branch_id"
        case explainEn = "explain_en"
        case explainHe = "explain_he"
        case forecast
        case fromStands = "from_stands"
        case moves, need
        case sentenceEn = "sentence_en"
        case sentenceHe = "sentence_he"
        case stock
        case supplierPacks = "supplier_packs"
        case supplierUnits = "supplier_units"
    }
}

/// spec: PlanMoveOut
public struct PlanMoveOut: Codable, Sendable, Hashable {
    public let fromBranch: String
    public let fromBranchId: UUID
    public let km: Double
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fromBranch = "from_branch"
        case fromBranchId = "from_branch_id"
        case km, quantity
    }
}

/// spec: ShopStockTransferIn
public struct ShopStockTransferIn: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let fromBranchId: UUID
    public let note: String?
    public let productId: UUID
    public let quantity: Int
    public let toBranchId: UUID

    public init(productId: UUID, day: LocalDate, from: UUID, to: UUID, quantity: Int, note: String?) {
        self.productId = productId
        self.day = day
        self.fromBranchId = from
        self.toBranchId = to
        self.quantity = quantity
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case fromBranchId = "from_branch_id"
        case note
        case productId = "product_id"
        case quantity
        case toBranchId = "to_branch_id"
    }
}

/// spec: ShopStockTransferOut
public struct ShopStockTransferOut: Codable, Sendable, Hashable {
    public let createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
    }
}
