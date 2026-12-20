import EponaKit
import SwiftUI

/// מלאי, the stand layout's Stock tab: the day opening, adding stock, transfers between stands
/// and "+ מוצר חדש"; what is left at every stand; the products with their photos ("הוסף תמונה"
/// on the ones without, for owners; a tap opens the product to edit or delete it), and
/// "מוצרים בארכיון".
struct StockHubView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let scope: BusinessScope
    @State private var newProduct = false
    /// The product open in the edit sheet (owners, `shop:manage`).
    @State private var editing: MenuTileOut?
    /// "מה נמכר היום": one product's day (`ops:read`).
    @State private var dayFor: ProductDayTarget?
    /// The product just deleted, while its undo toast shows.
    @State private var deletedProduct: DeletedProduct?
    @State private var photoFor: UUID?
    @State private var photoMenu = false
    @State private var camera = false
    @State private var library = false

    private var locale: String { AppLocale.current.rawValue }
    private var products: ProductsModel { scope.products }
    private var control: ControlCenterModel { scope.control }

    var body: some View {
        let caps = app.session.capabilities
        NavigationStack {
            List {
                if let problem = products.problem {
                    ProblemBanner(error: problem) { Task { await reload() } }
                        .listRowBackground(Color.clear)
                }
                actions(caps)
                stands(caps)
                productList(caps)
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle(Text("tab.stock"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                if caps.manageShop {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { newProduct = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel(Text("control.product.new"))
                    }
                }
            }
            .navigationDestination(for: ControlRoute.self) { route in
                ControlDestination(route: route, scope: scope)
            }
            .navigationDestination(for: ChainTodayView.Route.self) { route in
                if case .stand(let id) = route {
                    StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
                }
            }
            .refreshable { await reload() }
            .task { await reload() }
            .sheet(item: $dayFor) { target in
                ProductDayView(target: target)
            }
            .sheet(isPresented: $newProduct) {
                NewProductSheet(products: products)
            }
            .sheet(item: $editing) { tile in
                NewProductSheet(products: products, editing: tile, deleted: { id, name in
                    deletedProduct = DeletedProduct(id: id, name: name)
                })
            }
            .productUndoToast($deletedProduct, products: products)
            .confirmationDialog("control.product.addPhoto", isPresented: $photoMenu, titleVisibility: .visible) {
                if CameraCapture.hasCamera {
                    Button("photo.take") { camera = true }
                }
                Button("control.employee.photoLibrary") { library = true }
                Button("action.cancel", role: .cancel) { photoFor = nil }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    attach(captured)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $library) {
                CameraCapture(source: .photoLibrary) { captured in
                    library = false
                    attach(captured)
                }
            }
        }
    }

    private func reload() async {
        let caps = app.session.capabilities
        if caps.manageShop || caps.shop { await products.loadMenu() }
        if caps.ops || caps.supply { await products.loadCards() }
        if caps.ops, control.control == nil { await control.load() }
    }

    private func attach(_ captured: CapturedPhoto?) {
        guard let captured, let id = photoFor else {
            photoFor = nil
            return
        }
        photoFor = nil
        Task {
            if await products.addPhoto(id, jpeg: captured.jpeg) { await scope.productsChanged() }
        }
    }

    // MARK: actions

    @ViewBuilder
    private func actions(_ caps: Capabilities) -> some View {
        Section {
            if caps.supply {
                NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                    StockActionRow(title: "control.openDay", detail: "control.stock.openDayDetail", symbol: "sunrise",
                                   color: AccentHue.meadow.color)
                }
                NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                    StockActionRow(title: "control.employee.addStock", detail: "control.stock.addDetail", symbol: "plus.square.on.square",
                                   color: AccentHue.teal.color)
                }
            }
            if caps.supply {
                NavigationLink(value: ControlRoute.manualTransfer(from: nil, to: nil)) {
                    StockActionRow(title: "control.manual.open", detail: "control.manual.openDetail",
                                   symbol: "arrow.triangle.swap", color: AccentHue.meadow.color)
                }
            }
            if caps.ops || caps.supply {
                NavigationLink(value: ControlRoute.transfers) {
                    StockActionRow(title: "control.transfersTitle", detail: "control.stock.transfersDetail",
                                   symbol: "arrow.left.arrow.right", color: AccentHue.sky.color,
                                   badge: control.control?.pendingTransfers.count ?? 0)
                }
            }
            // "דיווחי מלאי": employees' waste / returns / short deliveries waiting for approval.
            if caps.supply {
                NavigationLink(value: ControlRoute.stockReports) { StockReportsActionRow() }
            }
            if caps.manageShop {
                Button { newProduct = true } label: {
                    StockActionRow(title: "control.product.new", detail: "control.stock.productDetail", symbol: "plus.circle",
                                   color: AccentHue.plum.color)
                }
                .buttonStyle(.plain)
                NavigationLink {
                    ArchivedProductsView(products: products)
                } label: {
                    StockActionRow(title: "control.archive.title", detail: "control.stock.archiveDetail", symbol: "archivebox",
                                   color: AccentHue.sky.color)
                }
                NavigationLink {
                    ProductCategoriesScreen()
                } label: {
                    StockActionRow(title: "control.categories.title", detail: "control.categories.detail", symbol: "tag",
                                   color: AccentHue.teal.color)
                }
            }
        } header: {
            if caps.supply || caps.ops || caps.manageShop {
                ChipSectionHeader(title: "control.stock.actions", symbol: "bolt", color: AccentHue.meadow.color)
            }
        }
    }

    // MARK: what is left

    @ViewBuilder
    private func stands(_ caps: Capabilities) -> some View {
        if caps.ops, let c = control.control {
            let unit = c.thresholds.unit(locale: locale)
            Section {
                if c.nothingHandedOut {
                    Text("control.emptyBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                } else {
                    // A stand opens its own supply screen (ניהול מלאי לדוכן).
                    ForEach(control.stands) { s in
                        NavigationLink(value: ControlRoute.standSupply(s.branchId)) {
                            ControlStandRow(stand: s, unit: unit)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: Space.s4))
                }
            } header: {
                ChipSectionHeader(title: "control.standsTitle", symbol: "mappin.and.ellipse", color: AccentHue.sky.color) {
                    if c.bunchesSupplied > 0 {
                        Text("control.fraction \(c.bunchesLeft) \(c.bunchesSupplied) \(unit)")
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    // MARK: products

    @ViewBuilder
    private func productList(_ caps: Capabilities) -> some View {
        Section {
            if caps.manageShop || caps.shop, products.menu != nil {
                if products.products.isEmpty {
                    emptyProducts(caps)
                }
                ForEach(products.products) { tile in
                    ProductRow(
                        name: tile.name(locale: locale), photo: tile.photoUrl, priceAgorot: tile.priceAgorot,
                        missingPhoto: tile.photoUrl == nil && (tile.photoIds ?? []).isEmpty,
                        processing: tile.photoUrl == nil && !(tile.photoIds ?? []).isEmpty,
                        canAddPhoto: caps.manageShop, uploading: products.uploadingPhoto == tile.id,
                        showDay: caps.ops ? { dayFor = ProductDayTarget(id: tile.id, branch: nil) } : nil
                    ) {
                        photoFor = tile.id
                        photoMenu = true
                    }
                    .contentShape(.rect)
                    .onTapGesture {
                        if caps.manageShop { editing = tile }
                    }
                    .accessibilityAddTraits(caps.manageShop ? .isButton : [])
                    .accessibilityHint(caps.manageShop ? Text("control.product.editHint") : Text(verbatim: ""))
                }
            } else if !products.cards.isEmpty {
                ForEach(products.cards) { card in
                    ProductRow(name: card.name(locale: locale), photo: card.photoUrl, priceAgorot: card.priceAgorot,
                               missingPhoto: card.photoUrl == nil, processing: false, canAddPhoto: false, uploading: false,
                               showDay: caps.ops ? { dayFor = ProductDayTarget(id: card.productId, branch: nil) } : nil) {}
                }
            } else if caps.manageShop || caps.shop || caps.ops || caps.supply {
                ForEach(0..<3, id: \.self) { _ in
                    ProductRow(name: "ורדים אדומים", photo: nil, priceAgorot: 7000, missingPhoto: false, processing: false,
                               canAddPhoto: false, uploading: false) {}
                        .redacted(reason: .placeholder)
                }
            }
        } header: {
            ChipSectionHeader(title: "control.stock.products", symbol: "tag", color: AccentHue.teal.color)
        } footer: {
            if caps.manageShop, products.withoutPhoto > 0 {
                Text("control.stock.withoutPhoto \(products.withoutPhoto)")
            }
        }
    }

    @ViewBuilder
    private func emptyProducts(_ caps: Capabilities) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.stock.noProducts").font(.headline).foregroundStyle(BrandColor.ink)
            if caps.manageShop {
                Button("control.product.new") { newProduct = true }
                    .buttonStyle(.glass)
            }
        }
        .padding(.vertical, Space.s2)
    }
}

/// An action row: an icon in a soft square, the title, a muted line, a count when waiting.
struct StockActionRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    /// The icon chip's colour (one per action, from the decorative palette).
    var color: Color = BrandColor.meadow
    var badge = 0

    var body: some View {
        HStack(spacing: Space.s3) {
            AccentChip(symbol: symbol, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                Text(detail).font(.footnote).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
            }
            Spacer(minLength: Space.s2)
            if badge > 0 {
                Text(verbatim: String(badge))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, Space.s2)
                    .padding(.vertical, 2)
                    .background(BrandColor.surfaceSunken, in: .capsule)
                    .foregroundStyle(BrandColor.ink)
            }
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A product: photo (or a calm placeholder), name, price; "הוסף תמונה" for owners when it has
/// none, "checking" while a new photo is scanned.
struct ProductRow: View {
    @Environment(\.fmt) private var fmt
    let name: String
    let photo: String?
    let priceAgorot: Int
    let missingPhoto: Bool
    let processing: Bool
    let canAddPhoto: Bool
    let uploading: Bool
    /// Opens the product's day ("מה נמכר היום"); nil hides the button.
    var showDay: (() -> Void)? = nil
    let addPhoto: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: name, path: photo, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink).lineLimit(2)
                Text(fmt.money(priceAgorot)).font(.footnote).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            if uploading {
                ProgressView()
            } else if processing {
                Text("control.product.checking").font(.caption).foregroundStyle(BrandColor.inkMuted)
            } else if missingPhoto, canAddPhoto {
                Button(action: addPhoto) {
                    Label("control.product.addPhoto", systemImage: "camera")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            if let showDay {
                Button(action: showDay) {
                    Label("control.productDay.open", systemImage: "chart.bar")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .accessibilityLabel(Text("control.productDay.openFor \(name)"))
            }
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}
