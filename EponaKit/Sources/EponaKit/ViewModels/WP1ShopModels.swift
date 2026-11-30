import Foundation
import Observation

// View models for the shop's back office: one order's sheet with its actions, the products
// catalog and the full product editor, and the shop's setup (settings, sale days with pickup
// and delivery, the punch card). The rules are pure in `WP1ShopLogic.swift`.

// MARK: one order

/// The order sheet (`GET /v1/shop/orders/{id}`): the staff note, paid at the stall, refund
/// (managers, after a confirmation), a message to a gift's recipient and the moves. Every
/// answer replaces the order here and on the board.
@MainActor
@Observable
public final class OrderDetailModel {
    public enum Action: Sendable, Hashable { case note, paid, refund, message, move }

    public let orderID: UUID
    public private(set) var order: ShopOrderOut?
    public private(set) var loading = false
    /// The action running now (its button shows progress, the others wait).
    public private(set) var running: Action?
    public var problem: APIError?
    /// The refund reached the payment provider and it refused (502): nothing changed.
    public private(set) var refundProviderFailed = false
    /// After a successful action, for the screen's confirmation (and haptic).
    public private(set) var done: Action?
    public private(set) var doneCount = 0

    private let api: APIClient
    private let board: OrdersBoardModel?

    public init(api: APIClient, orderID: UUID, board: OrdersBoardModel? = nil) {
        self.api = api
        self.orderID = orderID
        self.board = board
        order = board?.orders.first(where: { $0.id == orderID })
    }

    public func load() async {
        loading = order == nil
        defer { loading = false }
        do {
            let fresh = try await api.send(API.getShopOrder(orderID))
            apply(fresh)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func saveNote(_ text: String) async -> Bool {
        guard let order, let patch = OrderActions.notePatch(original: order.staffNote, edited: text) else { return true }
        return await run(.note) { try await self.api.send(API.updateShopOrder(order.id, patch)) }
    }

    @discardableResult
    public func markPaid(_ method: PayMethod) async -> Bool {
        guard let order, OrderActions.canMarkPaid(order) else { return false }
        return await run(.paid) { try await self.api.send(API.markShopOrderPaid(order.id, ShopMarkPaidIn(method: method))) }
    }

    /// 409 `shop-not-paid` (refunded meanwhile: the sheet reloads to show it), 502 the provider
    /// refused (the order stays paid; `refundProviderFailed`).
    @discardableResult
    public func refund() async -> Bool {
        guard let order, OrderActions.canRefund(order) else { return false }
        refundProviderFailed = false
        let ok = await run(.refund) { try await self.api.send(API.refundShopOrder(order.id)) }
        if !ok {
            if problem?.problem?.status == 502 { refundProviderFailed = true }
            if problem?.problem?.status == 409 { await reloadQuietly() }
        }
        return ok
    }

    /// Sends the text; nil channel means it went nowhere (shown as a problem).
    @discardableResult
    public func sendMessage(_ text: String) async -> Bool {
        guard let order, OrderActions.canMessageRecipient(order), let body = OrderActions.message(text) else { return false }
        running = .message
        defer { running = nil }
        do {
            _ = try await api.send(API.messageShopRecipient(order.id, ShopRecipientMessageIn(text: body)))
            problem = nil
            finish(.message)
            await reloadQuietly()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func move(to status: OrderStatus) async -> Bool {
        guard let order, OrderFlow.moves(order.status, fulfilment: order.fulfilment).contains(status) else { return false }
        return await run(.move) { try await self.api.send(API.setShopOrderStatus(order.id, ShopStatusIn(status: status))) }
    }

    private func run(_ action: Action, _ call: @escaping () async throws -> ShopOrderOut) async -> Bool {
        guard running == nil else { return false }
        running = action
        defer { running = nil }
        do {
            let fresh = try await call()
            apply(fresh)
            problem = nil
            finish(action)
            // The action's answer may leave out the history; read it again.
            if fresh.events == nil { await reloadQuietly() }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func finish(_ action: Action) {
        done = action
        doneCount += 1
    }

    private func reloadQuietly() async {
        if let fresh = try? await api.send(API.getShopOrder(orderID)) { apply(fresh) }
    }

    private func apply(_ fresh: ShopOrderOut) {
        order = fresh
        board?.replace(fresh)
    }
}

// MARK: the catalog

/// "מוצרים" (`/shop/catalog`): every product with its category, price, daily stock and
/// options; search by name; categories for the filter and the editor.
@MainActor
@Observable
public final class CatalogModel {
    public private(set) var products: [ShopProductDetailOut]?
    public private(set) var categories: [ShopCategoryOut] = []
    public var problem: APIError?
    public var search = ""
    /// nil = every category.
    public var category: UUID?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            async let list = api.send(API.listShopProductDetails())
            async let cats = api.send(API.listShopCategories())
            products = try await list
            categories = CategoryLogic.sorted((try? await cats) ?? categories)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func categoryName(_ id: UUID?, locale: String) -> String? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })?.name(locale: locale)
    }

    /// The list as shown: the search (Hebrew or English name, tags) and the category filter.
    public var shown: [ShopProductDetailOut] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (products ?? []).filter { p in
            let inCategory = category == nil || p.categoryId == category
            guard inCategory else { return false }
            if term.isEmpty { return true }
            let text = [p.nameHe, p.nameEn, p.tags ?? ""].joined(separator: " ").lowercased()
            return text.contains(term)
        }
    }

    /// After the editor saved or archived a product.
    public func replace(_ product: ShopProductDetailOut) {
        guard var list = products else { return }
        if let i = list.firstIndex(where: { $0.id == product.id }) {
            list[i] = product
        } else {
            list.append(product)
        }
        products = list
    }

    public func remove(_ id: UUID) {
        products?.removeAll { $0.id == id }
    }
}

// MARK: the full product editor

/// One product with everything the web's product sheet has: names and descriptions (he/en),
/// price, category, daily stock, lead time, max per order, tags, allergens, when it is sold,
/// option groups, hidden, the punch card and up to eight photos; "צילום מוצר" drafts the
/// text from a photo (never the price). Saves the whole product (`PUT`, or `POST` for a new one).
@MainActor
@Observable
public final class ProductEditorModel {
    public private(set) var productID: UUID?
    public private(set) var product: ShopProductDetailOut?
    public var form = ProductForm()
    public private(set) var original = ProductForm()
    public private(set) var categories: [ShopCategoryOut] = []
    public private(set) var loading = false
    public private(set) var saving = false
    public private(set) var uploading = 0
    public private(set) var drafting = false
    /// The last photo draft filled the form (the screen says to check it and set the price).
    public private(set) var drafted = false
    public var problem: APIError?
    /// Photos taken in this sheet, shown from the phone until the product is saved.
    public private(set) var localPhotos: [UUID: Data] = [:]

    private let api: APIClient
    private let locale: String

    public init(api: APIClient, productID: UUID?, initial: ShopProductDetailOut? = nil, locale: String) {
        self.api = api
        self.productID = productID
        self.locale = locale
        if let initial {
            product = initial
            form = ProductForm(product: initial)
            original = form
        }
    }

    public var isNew: Bool { productID == nil }
    public var changed: Bool { form != original }
    public var busy: Bool { saving || uploading > 0 || drafting }
    public var canSave: Bool { form.issue == nil && !busy && !loading }

    /// A saved photo's signed link (nil for one taken in this sheet or still being checked).
    public func photoURL(_ id: UUID) -> String? {
        product?.photos.first(where: { $0.id == id })?.url
    }

    public func load() async {
        loading = productID != nil && product == nil
        defer { loading = false }
        async let cats = api.send(API.listShopCategories())
        if let productID {
            do {
                let fresh = try await api.send(API.getShopProduct(productID))
                product = fresh
                // Keep what the owner already typed when the sheet was opened from the list.
                if !changed {
                    form = ProductForm(product: fresh)
                    original = form
                }
                problem = nil
            } catch {
                problem = APIError.from(error)
            }
        }
        categories = CategoryLogic.sorted((try? await cats) ?? categories)
    }

    /// Uploads a photo (`product_photo`) and puts it last (first when it is the only one).
    @discardableResult
    public func addPhoto(_ jpeg: Data) async -> UUID? {
        guard form.photoIds.count < ProductForm.maxPhotos else { return nil }
        uploading += 1
        defer { uploading -= 1 }
        do {
            let file = try await api.send(API.uploadFile(jpeg, purpose: "product_photo"))
            localPhotos[file.id] = jpeg
            if !form.photoIds.contains(file.id) { form.photoIds.append(file.id) }
            problem = nil
            return file.id
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// "צילום מוצר": the photo first, then the draft fills the empty fields.
    public func snap(_ jpeg: Data) async {
        guard let fileID = await addPhoto(jpeg) else { return }
        drafting = true
        defer { drafting = false }
        do {
            let draft = try await api.send(API.draftShopProduct(ProductDraftIn(fileId: fileID, locale: locale)))
            form.apply(draft)
            drafted = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func removePhoto(_ id: UUID) {
        form.photoIds.removeAll { $0 == id }
    }

    /// The photo becomes the main one (first; the till and the shop show it).
    public func makeMain(_ id: UUID) {
        guard let i = form.photoIds.firstIndex(of: id), i > 0 else { return }
        form.photoIds.remove(at: i)
        form.photoIds.insert(id, at: 0)
    }

    public func dismissDraftNote() { drafted = false }

    /// Saves the whole product; the saved product, or nil (the problem is shown).
    public func save() async -> ShopProductDetailOut? {
        let body: ShopProductEditIn
        switch form.build() {
        case .success(let b): body = b
        case .failure:
            problem = .invalidInput
            return nil
        }
        saving = true
        defer { saving = false }
        do {
            let saved: ShopProductDetailOut
            if let productID {
                saved = try await api.send(API.updateShopProduct(productID, body))
            } else {
                saved = try await api.send(API.createShopProductFull(body))
            }
            productID = saved.id
            product = saved
            form = ProductForm(product: saved)
            original = form
            problem = nil
            return saved
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// "העברה לארכיון" (archived when it has history, deleted when never used); 409
    /// `product-in-combo` leaves it and says which combinations.
    public func archive() async -> Bool {
        guard let productID else { return false }
        saving = true
        defer { saving = false }
        do {
            _ = try await api.send(API.deleteShopProduct(productID))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: shop setup

/// "קבלת הזמנות ותשלום" (`/v1/shop/settings`).
@MainActor
@Observable
public final class ShopSettingsModel {
    public var form: ShopSettingsIn?
    public private(set) var saving = false
    public private(set) var savedCount = 0
    public var problem: APIError?
    private var original: ShopSettingsIn?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var changed: Bool { form != nil && form != original }

    public func load() async {
        do {
            let out = try await api.send(API.getShopSettings())
            form = ShopSettingsIn(out)
            original = form
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func save() async -> Bool {
        guard let form else { return false }
        guard case .success(let body) = ShopSettingsRules.clean(form) else {
            problem = .invalidInput
            return false
        }
        saving = true
        defer { saving = false }
        do {
            let out = try await api.send(API.updateShopSettings(body))
            self.form = ShopSettingsIn(out)
            original = self.form
            problem = nil
            savedCount += 1
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "ימי מכירה, איסוף ומשלוחים" (`/v1/shop/fulfilment`), saved as one document.
@MainActor
@Observable
public final class FulfilmentModel {
    public var form: FulfilmentForm?
    public private(set) var branches: [BranchOut] = []
    public private(set) var saving = false
    public private(set) var savedCount = 0
    public var problem: APIError?
    private var original: FulfilmentForm?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var changed: Bool { form != nil && form != original }

    /// The stand a new place or zone starts at (the default one).
    public var defaultBranch: UUID? {
        (branches.first(where: { $0.isDefault == true }) ?? branches.first)?.id
    }

    public func load() async {
        async let list = api.send(API.listShopBranches())
        do {
            let out = try await api.send(API.getShopFulfilment())
            form = FulfilmentForm(out)
            original = form
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        branches = ((try? await list) ?? branches).filter { $0.archivedAt == nil }
    }

    @discardableResult
    public func save() async -> Bool {
        guard let form else { return false }
        guard case .success(let body) = form.build() else {
            problem = .invalidInput
            return false
        }
        saving = true
        defer { saving = false }
        do {
            let out = try await api.send(API.updateShopFulfilment(body))
            self.form = FulfilmentForm(out)
            original = self.form
            problem = nil
            savedCount += 1
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "כרטיסייה" (`/v1/loyalty/program`).
@MainActor
@Observable
public final class LoyaltyModel {
    public var form: LoyaltyProgramIn?
    public var amountText = ""
    public private(set) var saving = false
    public private(set) var savedCount = 0
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getLoyaltyProgram())
            set(LoyaltyProgramIn(out))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var issue: SetupIssue? {
        guard let form else { return nil }
        if case .failure(let issue) = LoyaltyRules.build(form, amountText: amountText) { return issue }
        return nil
    }

    @discardableResult
    public func save() async -> Bool {
        guard let form else { return false }
        guard case .success(let body) = LoyaltyRules.build(form, amountText: amountText) else {
            problem = .invalidInput
            return false
        }
        saving = true
        defer { saving = false }
        do {
            let out = try await api.send(API.updateLoyaltyProgram(body))
            set(LoyaltyProgramIn(out))
            problem = nil
            savedCount += 1
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func set(_ value: LoyaltyProgramIn) {
        form = value
        amountText = value.rewardAmountAgorot.map(HandoverMath.cashInput) ?? ""
    }
}
