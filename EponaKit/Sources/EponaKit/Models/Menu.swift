import Foundation

// The workers' menu and combinations (`app/modules/shop/menu_router.py`, `combos.py`,
// `docs/runbooks/shop.md`): the owner's sections and tiles on the till, combinations at the
// owner's price (never a discount), and what they sold. Money is integer agorot.

public enum MenuTileType: String, OpenEnum, CaseIterable {
    case product, combo
    case unknown
    public static var unknownValue: MenuTileType { .unknown }
}

/// spec: MenuOut
public struct MenuOut: Codable, Sendable, Hashable {
    /// The colour tokens a tile may take (`menu-logic.ts::TILE_COLORS`).
    public let colors: [String]
    public let layout: [MenuLayoutSection]
    public let sections: [MenuSectionOut]
    public let tiles: [MenuTileOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case colors, layout, sections, tiles }
}

/// spec: MenuLayoutSection
public struct MenuLayoutSection: Codable, Sendable, Hashable {
    public let items: [MenuTileRef]?
    /// nil: the tiles placed in no section.
    public let sectionId: UUID?

    public init(sectionId: UUID?, items: [MenuTileRef]) {
        self.sectionId = sectionId
        self.items = items
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case items
        case sectionId = "section_id"
    }
}

/// spec: MenuTileRef
public struct MenuTileRef: Codable, Sendable, Hashable {
    public let id: UUID
    public let type: MenuTileType

    public init(id: UUID, type: MenuTileType) {
        self.id = id
        self.type = type
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case id, type }
}

/// spec: MenuSectionOut
public struct MenuSectionOut: Codable, Sendable, Hashable, Identifiable {
    public let color: String?
    public let id: UUID
    public let nameEn: String
    public let nameHe: String
    public let position: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case color, id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case position
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: MenuTileOut
public struct MenuTileOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let barcode: String?
    public let branchIds: [UUID]?
    public let categoryId: UUID?
    public let color: String?
    public let components: [ComboComponentOut]?
    public let id: UUID
    public let kind: String?
    public let labelEn: String?
    public let labelHe: String?
    public let listTotalAgorot: Int?
    public let nameEn: String
    public let nameHe: String
    public let photoIds: [UUID]?
    public let photoStatus: String?
    public let photoUrl: String?
    public let priceAgorot: Int
    public let sectionId: UUID?
    public let sku: String?
    public let soldOut: Bool
    public let sort: Int
    public let suggest: Bool?
    public let type: MenuTileType

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, barcode
        case branchIds = "branch_ids"
        case categoryId = "category_id"
        case color, components, id, kind
        case labelEn = "label_en"
        case labelHe = "label_he"
        case listTotalAgorot = "list_total_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoIds = "photo_ids"
        case photoStatus = "photo_status"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case sectionId = "section_id"
        case sku
        case soldOut = "sold_out"
        case sort, suggest, type
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    /// A tile's place in the layout ("product:<id>" / "combo:<id>").
    public var ref: MenuTileRef { MenuTileRef(id: id, type: type) }
}

/// spec: ComboComponentOut
public struct ComboComponentOut: Codable, Sendable, Hashable {
    public let nameEn: String
    public let nameHe: String
    public let priceAgorot: Int
    public let productId: UUID
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case quantity
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: MenuLayoutIn
public struct MenuLayoutIn: Codable, Sendable, Hashable {
    public let sections: [MenuLayoutSection]

    public init(sections: [MenuLayoutSection]) { self.sections = sections }

    enum CodingKeys: String, CodingKey, CaseIterable { case sections }
}

/// spec: MenuSectionIn
public struct MenuSectionIn: Codable, Sendable, Hashable {
    public let color: String?
    public let nameEn: String?
    public let nameHe: String

    public init(nameHe: String, nameEn: String = "", color: String? = nil) {
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.color = color
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case color
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

/// spec: MenuTileIn
public struct MenuTileIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var barcode: String?
    public var branchIds: [UUID]?
    public var color: String?
    public var labelEn: String?
    public var labelHe: String?
    public var nameEn: String?
    public var nameHe: String
    /// Kept as they are (the photo is changed on the web).
    public var photoIds: [UUID]?
    public var priceAgorot: Int
    public var sectionId: UUID?
    public var sku: String?
    public var soldOut: Bool?

    /// The tile as `PUT /v1/shop/menu/tiles/{id}` takes it, from what the menu answered (the
    /// fields the app doesn't edit go back unchanged).
    public init(tile: MenuTileOut) {
        active = tile.active
        barcode = tile.barcode
        branchIds = tile.branchIds ?? []
        color = tile.color
        labelEn = tile.labelEn
        labelHe = tile.labelHe
        nameEn = tile.nameEn
        nameHe = tile.nameHe
        photoIds = tile.photoIds ?? []
        priceAgorot = tile.priceAgorot
        sectionId = tile.sectionId
        sku = tile.sku
        soldOut = tile.soldOut
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, barcode
        case branchIds = "branch_ids"
        case color
        case labelEn = "label_en"
        case labelHe = "label_he"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoIds = "photo_ids"
        case priceAgorot = "price_agorot"
        case sectionId = "section_id"
        case sku
        case soldOut = "sold_out"
    }
}

/// spec: ComboComponentIn
public struct ComboComponentIn: Codable, Sendable, Hashable {
    public var productId: UUID
    public var quantity: Int

    public init(productId: UUID, quantity: Int) {
        self.productId = productId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case quantity
    }
}

/// spec: ComboIn
public struct ComboIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var branchIds: [UUID]?
    public var color: String?
    public var components: [ComboComponentIn]
    public var labelEn: String?
    public var labelHe: String?
    public var nameEn: String?
    public var nameHe: String
    public var photoId: UUID?
    public var priceAgorot: Int
    public var sectionId: UUID?
    public var suggest: Bool?

    /// A new combination: shown at every stand, suggested on the till.
    public init(nameHe: String, priceAgorot: Int, components: [ComboComponentIn]) {
        self.nameHe = nameHe
        self.nameEn = ""
        self.priceAgorot = priceAgorot
        self.components = components
        self.active = true
        self.suggest = true
        self.branchIds = []
    }

    /// An existing combination as `PUT` takes it (the fields the app doesn't edit unchanged).
    public init(combo: ComboOut) {
        active = combo.active
        branchIds = combo.branchIds
        color = combo.color
        components = combo.components.map { ComboComponentIn(productId: $0.productId, quantity: $0.quantity) }
        labelEn = combo.labelEn
        labelHe = combo.labelHe
        nameEn = combo.nameEn
        nameHe = combo.nameHe
        photoId = combo.photoId
        priceAgorot = combo.priceAgorot
        sectionId = combo.sectionId
        suggest = combo.suggest
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case branchIds = "branch_ids"
        case color, components
        case labelEn = "label_en"
        case labelHe = "label_he"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoId = "photo_id"
        case priceAgorot = "price_agorot"
        case sectionId = "section_id"
        case suggest
    }
}

/// spec: ComboOut
public struct ComboOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let branchIds: [UUID]
    public let color: String?
    public let components: [ComboComponentOut]
    public let id: UUID
    public let labelEn: String?
    public let labelHe: String?
    public let listTotalAgorot: Int
    public let nameEn: String
    public let nameHe: String
    public let photoId: UUID?
    public let photoUrl: String?
    public let priceAgorot: Int
    public let sectionId: UUID?
    public let suggest: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case branchIds = "branch_ids"
        case color, components, id
        case labelEn = "label_en"
        case labelHe = "label_he"
        case listTotalAgorot = "list_total_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoId = "photo_id"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case sectionId = "section_id"
        case suggest
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ComboReportOut
public struct ComboReportOut: Codable, Sendable, Hashable {
    public let combosSold: Int
    public let end: LocalDate
    public let rows: [ComboReportRow]
    public let salesWithCombo: Int
    public let start: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case combosSold = "combos_sold"
        case end, rows
        case salesWithCombo = "sales_with_combo"
        case start
    }
}

/// spec: ComboReportRow
public struct ComboReportRow: Codable, Sendable, Hashable, Identifiable {
    public let comboId: UUID
    public let components: [ComboReportComponent]
    public let listValueAgorot: Int
    public let nameEn: String
    public let nameHe: String
    public let revenueAgorot: Int
    public let sold: Int

    public var id: UUID { comboId }
    /// What customers saved against the products' list prices.
    public var savedAgorot: Int { max(0, listValueAgorot - revenueAgorot) }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case comboId = "combo_id"
        case components
        case listValueAgorot = "list_value_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case revenueAgorot = "revenue_agorot"
        case sold
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ComboReportComponent
public struct ComboReportComponent: Codable, Sendable, Hashable {
    public let nameHe: String
    public let productId: UUID
    public let units: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case nameHe = "name_he"
        case productId = "product_id"
        case units
    }
}

// MARK: on the till (`/v1/pos/catalog`)

/// spec: PosCatalogCombo
public struct PosCatalogCombo: Codable, Sendable, Hashable, Identifiable {
    public let color: String?
    public let comboId: UUID
    public let components: [PosComboComponent]
    public let listTotalAgorot: Int
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let posSort: Int
    public let priceAgorot: Int
    /// How many the stand's stock still makes; nil when no component is counted.
    public var remaining: Int?
    public let sectionId: UUID?
    public let suggest: Bool
    public let tileLabelEn: String?
    public let tileLabelHe: String?

    public var id: UUID { comboId }

    public init(
        comboId: UUID, nameHe: String, priceAgorot: Int, listTotalAgorot: Int,
        components: [PosComboComponent], suggest: Bool = true, sectionId: UUID? = nil,
        posSort: Int = 0, remaining: Int? = nil
    ) {
        self.comboId = comboId
        self.nameHe = nameHe
        self.nameEn = ""
        self.priceAgorot = priceAgorot
        self.listTotalAgorot = listTotalAgorot
        self.components = components
        self.suggest = suggest
        self.sectionId = sectionId
        self.posSort = posSort
        self.remaining = remaining
        self.color = nil
        self.photoUrl = nil
        self.tileLabelEn = nil
        self.tileLabelHe = nil
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case color
        case comboId = "combo_id"
        case components
        case listTotalAgorot = "list_total_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case posSort = "pos_sort"
        case priceAgorot = "price_agorot"
        case remaining
        case sectionId = "section_id"
        case suggest
        case tileLabelEn = "tile_label_en"
        case tileLabelHe = "tile_label_he"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    public func tileLabel(locale: String) -> String? {
        let en = tileLabelEn?.isEmpty == false ? tileLabelEn : nil
        let he = tileLabelHe?.isEmpty == false ? tileLabelHe : nil
        return locale == "en" ? (en ?? he) : he
    }
}

/// spec: PosComboComponent
public struct PosComboComponent: Codable, Sendable, Hashable {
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

/// spec: PosMenuSection
public struct PosMenuSection: Codable, Sendable, Hashable, Identifiable {
    public let color: String?
    public let id: UUID
    public let nameEn: String
    public let nameHe: String
    public let position: Int

    public init(id: UUID, nameHe: String, position: Int) {
        self.id = id
        self.nameHe = nameHe
        self.nameEn = ""
        self.position = position
        self.color = nil
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case color, id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case position
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: WorkerOut
public struct ShopWorkerOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    /// Deleted with history ("עובדים שנמחקו", `GET /v1/shop/workers?archived=true`).
    public let archived: Bool?
    public let branchIds: [UUID]
    /// Their Gmail for "Continue with Google".
    public let googleEmail: String?
    /// Signed in to the employee app at least once (phone + SMS code).
    public let hasLogin: Bool?
    public let hasPin: Bool
    public let id: UUID
    public let name: String
    public let number: Int?
    public let onShift: Bool
    public let phone: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, archived
        case branchIds = "branch_ids"
        case googleEmail = "google_email"
        case hasLogin = "has_login"
        case hasPin = "has_pin"
        case id, name, number
        case onShift = "on_shift"
        case phone
    }
}

/// spec: PosComboIn
public struct PosComboIn: Codable, Sendable, Hashable {
    public let comboId: UUID
    public let quantity: Int

    public init(comboId: UUID, quantity: Int) {
        self.comboId = comboId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case comboId = "combo_id"
        case quantity
    }
}
