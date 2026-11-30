import Foundation
import Testing
@testable import EponaKit

/// Editing a product from the stand app: the price the owner types, the patch that carries only
/// what changed (and null only to clear a category or a section), and the model's calls.
struct ProductEditLogicTests {
    static let category = UUID(uuidString: "7a000000-0000-4000-8000-000000000001")!
    static let section = UUID(uuidString: "7e000000-0000-4000-8000-000000000001")!
    static let photo1 = UUID(uuidString: "7f400001-0000-4000-8000-000000000001")!
    static let photo2 = UUID(uuidString: "7f400002-0000-4000-8000-000000000001")!
    static let fresh = UUID(uuidString: "7f400003-0000-4000-8000-000000000001")!

    static let original = ProductDraft(
        nameHe: "ורדים אדומים", nameEn: "Red roses", priceText: "70", categoryId: category,
        sectionId: section, soldOut: false, photoIds: [photo1, photo2])

    static func encoded(_ patch: ShopProductPatch) throws -> [String: Any] {
        let data = try APICoding.encoder().encode(patch)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func priceParsing() {
        #expect(ProductPrice.parse("70") == 7000)
        #expect(ProductPrice.parse("12.5") == 1250)
        #expect(ProductPrice.parse("12.05") == 1205)
        #expect(ProductPrice.parse("₪1,250.90") == 125_090)
        #expect(ProductPrice.parse(" 0 ") == 0)
        #expect(ProductPrice.parse("") == nil)
        #expect(ProductPrice.parse("abc") == nil)
        #expect(ProductPrice.parse("1.234") == nil)
        #expect(ProductPrice.parse("-5") == nil)
        #expect(ProductPrice.parse("100000") == 10_000_000)
        #expect(ProductPrice.parse("100000.01") == nil)
    }

    @Test func priceTextRoundTrips() {
        for agorot in [0, 500, 1250, 1205, 7000, 125_090] {
            #expect(ProductPrice.parse(ProductPrice.text(agorot)) == agorot)
        }
    }

    @Test func nothingChangedIsAnEmptyPatch() throws {
        var same = Self.original
        same.nameHe = "  ורדים אדומים "
        same.priceText = "70.00"
        let patch = try ProductPatchDiff.patch(from: Self.original, to: same).get()
        #expect(patch.isEmpty)
        #expect(try Self.encoded(patch).isEmpty)
    }

    @Test func onlyChangedFieldsGoOut() throws {
        var edited = Self.original
        edited.priceText = "75.5"
        edited.soldOut = true
        let patch = try ProductPatchDiff.patch(from: Self.original, to: edited).get()
        #expect(patch.priceAgorot == 7550)
        #expect(patch.posSoldOut == true)
        #expect(patch.nameHe == nil)
        let body = try Self.encoded(patch)
        #expect(Set(body.keys) == ["price_agorot", "pos_sold_out"])
        #expect(body["price_agorot"] as? Int == 7550)
        #expect(body["pos_sold_out"] as? Bool == true)
    }

    @Test func namesAreTrimmed() throws {
        var edited = Self.original
        edited.nameHe = " ורדים לבנים "
        edited.nameEn = ""
        let body = try Self.encoded(try ProductPatchDiff.patch(from: Self.original, to: edited).get())
        #expect(body["name_he"] as? String == "ורדים לבנים")
        #expect(body["name_en"] as? String == "")
        #expect(body.count == 2)
    }

    @Test func clearingTheCategorySendsNull() throws {
        var edited = Self.original
        edited.categoryId = nil
        let patch = try ProductPatchDiff.patch(from: Self.original, to: edited).get()
        #expect(patch.clearsCategory)
        let body = try Self.encoded(patch)
        #expect(Set(body.keys) == ["category_id"])
        #expect(body["category_id"] is NSNull)
    }

    @Test func changingTheCategoryAndSection() throws {
        var start = Self.original
        start.categoryId = nil
        start.sectionId = nil
        var edited = start
        edited.categoryId = Self.category
        edited.sectionId = Self.section
        let patch = try ProductPatchDiff.patch(from: start, to: edited).get()
        #expect(!patch.clearsCategory)
        #expect(!patch.clearsSection)
        let body = try Self.encoded(patch)
        #expect((body["category_id"] as? String)?.lowercased() == Self.category.uuidString.lowercased())
        #expect((body["pos_section_id"] as? String)?.lowercased() == Self.section.uuidString.lowercased())

        var noSection = Self.original
        noSection.sectionId = nil
        let cleared = try Self.encoded(try ProductPatchDiff.patch(from: Self.original, to: noSection).get())
        #expect(cleared["pos_section_id"] is NSNull)
        #expect(cleared["category_id"] == nil)
    }

    @Test func photoChanges() throws {
        #expect(ProductPatchDiff.photoIds([Self.photo1], .keep) == nil)
        #expect(ProductPatchDiff.photoIds([Self.photo1, Self.photo2], .remove) == [])
        #expect(ProductPatchDiff.photoIds([], .remove) == nil)
        #expect(ProductPatchDiff.photoIds([Self.photo1, Self.photo2], .replace(Self.fresh)) == [Self.fresh, Self.photo2])
        #expect(ProductPatchDiff.photoIds([], .replace(Self.fresh)) == [Self.fresh])
        let body = try Self.encoded(try ProductPatchDiff.patch(from: Self.original, to: Self.original, photo: .remove).get())
        #expect(Set(body.keys) == ["photo_ids"])
        #expect((body["photo_ids"] as? [Any])?.isEmpty == true)
    }

    @Test func invalidDraftsAreRefused() {
        var noName = Self.original
        noName.nameHe = "   "
        #expect(ProductPatchDiff.validate(noName) == .nameRequired)
        var badPrice = Self.original
        badPrice.priceText = "7.777"
        #expect(ProductPatchDiff.validate(badPrice) == .priceInvalid)
        #expect(throws: ProductEditError.priceInvalid) { try ProductPatchDiff.patch(from: Self.original, to: badPrice).get() }
    }

    @Test func patchDecodesNullAsClear() throws {
        let cleared = try APICoding.decoder().decode(ShopProductPatch.self, from: Data(#"{"category_id":null,"price_agorot":100}"#.utf8))
        #expect(cleared.clearsCategory)
        #expect(!cleared.clearsSection)
        #expect(cleared.priceAgorot == 100)
        let absent = try APICoding.decoder().decode(ShopProductPatch.self, from: Data("{}".utf8))
        #expect(!absent.clearsCategory)
        #expect(absent.isEmpty)
    }
}

@MainActor
@Suite("Product edit model")
struct ProductEditModelTests {
    static let product = UUID(uuidString: "7b000000-0000-4000-8000-000000000001")!
    static let productOut = """
    {"archived":false,"id":"7b000000-0000-4000-8000-000000000001","name_en":"Roses","name_he":"ורדים",
     "photos":[{"id":"7f400003-0000-4000-8000-000000000001","status":"processing","url":null}],"price_agorot":7550}
    """
    static let file = #"{"content_type":"image/jpeg","filename":"photo.jpg","id":"7f400003-0000-4000-8000-000000000001","purpose":"product_photo","size":1200,"status":"pending","url":"/api/v1/files/x"}"#

    @Test func updateUploadsThePhotoThenPatchesOnlyTheChanges() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/files", .json(201, Self.file))
        t.on("PATCH", "/v1/shop/products/7b000000-0000-4000-8000-000000000001", .json(200, Self.productOut))
        let model = ProductsModel(api: makeClient(t))
        var edited = ProductEditLogicTests.original
        edited.priceText = "75.50"
        let ok = await model.update(Self.product, from: ProductEditLogicTests.original, to: edited,
                                    newPhoto: Data([0xFF, 0xD8, 0xFF]), removePhoto: false)
        #expect(ok)
        #expect(model.problem == nil)
        #expect(model.revision == 1)
        let upload = try #require(t.requests(to: "/v1/files").first)
        #expect(upload.url?.query == "purpose=product_photo")
        let request = try #require(t.requests(to: "/v1/shop/products/7b000000-0000-4000-8000-000000000001").first)
        #expect(request.httpMethod == "PATCH")
        let body = json(request)
        #expect(Set(body.keys) == ["price_agorot", "photo_ids"])
        let photos = try #require(body["photo_ids"] as? [String])
        #expect(photos.map { $0.lowercased() } == [
            "7f400003-0000-4000-8000-000000000001", ProductEditLogicTests.photo2.uuidString.lowercased(),
        ])
    }

    @Test func nothingChangedSendsNothing() async {
        let t = MockTransport()
        let model = ProductsModel(api: makeClient(t))
        let ok = await model.update(Self.product, from: ProductEditLogicTests.original, to: ProductEditLogicTests.original,
                                    newPhoto: nil, removePhoto: false)
        #expect(ok)
        #expect(t.requests.isEmpty)
        #expect(model.revision == 0)
    }

    @Test func deleteInACombinationKeepsTheProblemWithItsDetail() async {
        let t = MockTransport()
        t.on("DELETE", "/v1/shop/products/7b000000-0000-4000-8000-000000000001", .json(409, """
        {"type":"urn:epona:problem:product-in-combo","title":"In a combination","status":409,"detail":"זר חתונה, מארז ולנטיין"}
        """))
        let model = ProductsModel(api: makeClient(t))
        #expect(await model.delete(Self.product) == false)
        #expect(model.problem?.problem?.key == "product-in-combo")
        #expect(model.problem?.problem?.detail == "זר חתונה, מארז ולנטיין")
        #expect(model.revision == 0)
    }

    @Test func deleteThenRestoreFromTheArchive() async {
        let t = MockTransport()
        t.on("DELETE", "/v1/shop/products/7b000000-0000-4000-8000-000000000001", .json(204, ""))
        t.on("GET", "/v1/shop/products", .json(200, "[\(Self.productOut.replacingOccurrences(of: #""archived":false"#, with: #""archived":true"#))]"))
        t.on("POST", "/v1/shop/products/7b000000-0000-4000-8000-000000000001/restore", .json(200, Self.productOut))
        let model = ProductsModel(api: makeClient(t))
        #expect(await model.delete(Self.product))
        #expect(model.revision == 1)
        await model.loadArchived()
        #expect(model.archived.map(\.id) == [Self.product])
        #expect(model.archived.first?.archived == true)
        #expect(t.requests(to: "/v1/shop/products").first?.url?.query == "archived=true")
        #expect(await model.restore(Self.product))
        #expect(model.archived.isEmpty)
        #expect(model.revision == 2)
    }
}
