import Foundation
import Observation

/// The business's products for the stand app's owner views (the Stock tab, "+ מוצר חדש" from
/// there and from the menu editor): the workers' menu (`GET /v1/shop/menu`: sections, tiles with
/// their photo) and the control center's product cards. A new product is created with
/// `POST /v1/shop/products` (its photo uploaded first as `product_photo`, like the web catalog)
/// and placed in its section through the menu tile; a photo for an existing product goes
/// through the same tile (`PUT /v1/shop/menu/tiles/{id}` with `photo_ids`). Editing is
/// `PATCH /v1/shop/products/{id}` with only the changed fields (`ProductPatchDiff`), deleting
/// `DELETE` (archived when it has history), and the archive restores. `revision` moves
/// after every change so the till, the day opening and the worker screens reload at once.
@MainActor
@Observable
public final class ProductsModel {
    public private(set) var menu: MenuOut?
    public private(set) var cards: [ProductCardOut] = []
    public private(set) var busy = false
    /// The product whose photo is uploading.
    public private(set) var uploadingPhoto: UUID?
    public private(set) var revision = 0
    /// "מוצרים בארכיון" (`GET /v1/shop/products?archived=true`).
    public private(set) var archived: [ShopProductCreatedOut] = []
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// The menu (`shop:read`/`shop:manage`); quietly nothing when the role can't read it.
    public func loadMenu() async {
        do {
            menu = try await api.send(API.getShopMenu())
            problem = nil
        } catch {
            let failure = APIError.from(error)
            if case .problem(let p) = failure, p.status == 403 || p.status == 404 { return }
            problem = failure
        }
    }

    /// Product cards with photos and prices (`ops:read` or `supply:manage`).
    public func loadCards() async {
        if let out = try? await api.send(API.listStallControlProducts()) { cards = out }
    }

    public var sections: [MenuSectionOut] {
        (menu?.sections ?? []).sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
    }

    /// Products (not combinations) in the menu's order: by section, then each tile's place.
    public var products: [MenuTileOut] {
        let tiles = (menu?.tiles ?? []).filter { $0.type == .product }
        let rank = Dictionary(sections.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return tiles.sorted { a, b in
            let ra = a.sectionId.flatMap { rank[$0] } ?? Int.max
            let rb = b.sectionId.flatMap { rank[$0] } ?? Int.max
            if ra != rb { return ra < rb }
            if a.sort != b.sort { return a.sort < b.sort }
            return a.nameHe < b.nameHe
        }
    }

    public var withoutPhoto: Int { products.filter { $0.photoUrl == nil && ($0.photoIds ?? []).isEmpty }.count }

    /// "+ מוצר חדש": the photo first (when taken), then the product, then its section.
    @discardableResult
    public func create(nameHe: String, priceAgorot: Int?, section: UUID?, category: UUID? = nil, photo: Data?) async -> UUID? {
        guard !busy else { return nil }
        let name = nameHe.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let price = priceAgorot, price >= 0 else {
            problem = .invalidInput
            return nil
        }
        busy = true
        defer { busy = false }
        do {
            var photos: [UUID] = []
            if let photo {
                let file = try await api.send(API.uploadFile(photo, purpose: "product_photo"))
                photos.append(file.id)
            }
            let out = try await api.send(API.createShopProduct(ShopProductIn(nameHe: name, priceAgorot: price, categoryId: category, photoIds: photos)))
            if let section, let id = out.productID {
                // Placing it is a second write; the product exists even if this one fails.
                let fresh = try? await api.send(API.getShopMenu())
                if let tile = fresh?.tiles.first(where: { $0.id == id && $0.type == .product }) {
                    var body = MenuTileIn(tile: tile)
                    body.sectionId = section
                    _ = try? await api.send(API.updateMenuTile(id, body))
                }
            }
            problem = nil
            revision += 1
            await loadMenu()
            await loadCards()
            return out.productID
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    // MARK: editing, deleting, the archive (`shop:manage`)

    /// "שמירה" in edit mode: a new photo uploads first (`product_photo`), then
    /// `PATCH /v1/shop/products/{id}` with only what changed (nothing changed: no call).
    @discardableResult
    public func update(
        _ product: UUID, from original: ProductDraft, to edited: ProductDraft, newPhoto: Data?, removePhoto: Bool
    ) async -> Bool {
        guard !busy else { return false }
        if ProductPatchDiff.validate(edited) != nil {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            var change = ProductPhotoChange.keep
            if let newPhoto {
                let file = try await api.send(API.uploadFile(newPhoto, purpose: "product_photo"))
                change = .replace(file.id)
            } else if removePhoto {
                change = .remove
            }
            guard case .success(let patch) = ProductPatchDiff.patch(from: original, to: edited, photo: change) else {
                problem = .invalidInput
                return false
            }
            if patch.isEmpty {
                problem = nil
                return true
            }
            _ = try await api.send(API.patchShopProduct(product, patch))
            problem = nil
            await changed()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "מחיקת מוצר": archived when it has sales, deleted when never used. 409
    /// `product-in-combo` (the combinations in `detail`) leaves it as it is.
    @discardableResult
    public func delete(_ product: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteShopProduct(product))
            problem = nil
            await changed()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "ביטול" on the toast, or "שחזור" in the archive.
    @discardableResult
    public func restore(_ product: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.restoreShopProduct(product))
            archived.removeAll { $0.id == product }
            problem = nil
            await changed()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "מוצרים בארכיון".
    public func loadArchived() async {
        do {
            archived = try await api.send(API.listArchivedShopProducts()).sorted { $0.nameHe < $1.nameHe }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func changed() async {
        revision += 1
        await loadMenu()
        await loadCards()
    }

    /// "הוסף תמונה" on a product without one: upload, then the tile keeps it.
    @discardableResult
    public func addPhoto(_ product: UUID, jpeg: Data) async -> Bool {
        guard let tile = menu?.tiles.first(where: { $0.id == product && $0.type == .product }) else { return false }
        uploadingPhoto = product
        defer { uploadingPhoto = nil }
        do {
            let file = try await api.send(API.uploadFile(jpeg, purpose: "product_photo"))
            var body = MenuTileIn(tile: tile)
            body.photoIds = Array(([file.id] + (tile.photoIds ?? [])).prefix(8))
            _ = try await api.send(API.updateMenuTile(product, body))
            problem = nil
            revision += 1
            await loadMenu()
            await loadCards()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
