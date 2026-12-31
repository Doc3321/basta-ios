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
    /// "הוספת מלאי": who gets it, then the adding sheet for them.
    @State private var picking = false
    @State private var adding: AddTarget?
    @State private var suggestion: StandTransferSuggestionOut?
    @State private var reports: StockReportsModel?

    struct AddTarget: Identifiable {
        let worker: UUID
        let branch: UUID
        var id: UUID { worker }
    }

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
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text("stockHub.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("stockHub.subtitle").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                    }
                    if let problem = products.problem {
                        ProblemBanner(error: problem) { Task { await reload() } }
                    }
                    quick(caps)
                    suggestions(caps)
                    productGrid(caps)
                    stands(caps)
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .navigationTitle(Text("tab.stock"))
            .navigationBarTitleDisplayMode(.inline)
            .siteTopBar { await reload(all: true) }
            .navigationDestination(for: ControlRoute.self) { route in
                ControlDestination(route: route, scope: scope)
            }
            .navigationDestination(for: ChainTodayView.Route.self) { route in
                if case .stand(let id) = route {
                    StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
                }
            }
            .refreshable { await reload(all: true) }
            .task { await reload() }
            .task { await watchReports() }
            .sheet(isPresented: $picking) {
                PickEmployeeSheet(employees: scope.employees) { row in
                    picking = false
                    adding = AddTarget(worker: row.workerId, branch: row.branchId)
                }
            }
            .sheet(item: $adding) { target in
                AddStockSheet(model: StockIssueModel(api: app.api, addingFor: target.worker, branch: target.branch)) {
                    Task {
                        await control.load()
                        await scope.employees.load()
                    }
                }
            }
            .sheet(item: $suggestion) { s in TransferSuggestionSheet(model: control, suggestion: s) }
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

    /// `all`: the refresh button and the pull also read the stands again.
    private func reload(all: Bool = false) async {
        let caps = app.session.capabilities
        if caps.manageShop || caps.shop { await products.loadMenu() }
        if caps.ops || caps.supply { await products.loadCards() }
        if caps.ops, all || control.control == nil { await control.load() }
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

    private func watchReports() async {
        guard app.session.capabilities.supply else { return }
        if reports == nil { reports = StockReportsModel(api: app.api) }
        while !Task.isCancelled {
            await reports?.loadPendingCount()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    // MARK: actions

    /// `.cc-quick`: the stock's actions as two columns of tiles, each with its own icon colour.
    private func quick(_ caps: Capabilities) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s2), count: 2), spacing: Space.s2) {
            if caps.supply {
                NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                    QuickTile(title: "stockHub.openDay", symbol: "shippingbox.fill", hue: .meadow)
                }
                Button { picking = true } label: {
                    QuickTile(title: "stockHub.addStock", symbol: "shippingbox.and.arrow.backward", hue: .rose)
                }
                NavigationLink(value: ControlRoute.manualTransfer(from: nil, to: nil)) {
                    QuickTile(title: "stockHub.move", symbol: "shuffle", hue: .meadow)
                }
            }
            if caps.ops || caps.supply {
                NavigationLink(value: ControlRoute.transfers) {
                    QuickTile(title: "stockHub.transfers", symbol: "arrow.left.arrow.right", hue: .lilac,
                              count: control.control?.pendingTransfers.count ?? 0)
                }
            }
            if caps.supply {
                NavigationLink(value: ControlRoute.stockReports) {
                    QuickTile(title: "stockHub.reports", symbol: "checkmark.seal", hue: .sun, count: reports?.pendingCount ?? 0)
                }
            }
            if caps.manageShop {
                NavigationLink { HubDestination(entry: .stands, scope: scope) } label: {
                    QuickTile(title: "stockHub.manageStands", symbol: "storefront", hue: .sky)
                }
                Button { newProduct = true } label: {
                    QuickTile(title: "stockHub.newProduct", symbol: "plus", hue: nil)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func suggestions(_ caps: Capabilities) -> some View {
        if caps.ops, let all = control.control?.suggestions, !all.isEmpty {
            VStack(alignment: .leading, spacing: Space.s3) {
                title("stockHub.suggestions", "lightbulb", .sun)
                ForEach(all.prefix(3)) { s in
                    Button { suggestion = s } label: {
                        HStack(spacing: Space.s3) {
                            BrandIcon("lightbulb").font(.sans(20)).foregroundStyle(AccentHue.sun.color)
                                .frame(width: 40, height: 40)
                                .background(AccentHue.background(for: AccentHue.sun.color), in: .circle)
                            Text(verbatim: s.sentence(locale: locale))
                                .font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                                .foregroundStyle(BrandColor.ink).accessibilityHidden(true)
                        }
                        .padding(.horizontal, Space.s4).padding(.vertical, Space.s3)
                        .background(BrandColor.danger.opacity(0.06), in: .rect(cornerRadius: Radius.lg))
                        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.danger.opacity(0.3), lineWidth: 1))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .brandSection()
        }
    }

    private func title(_ key: LocalizedStringKey, _ symbol: String, _ hue: AccentHue) -> some View {
        HStack(spacing: Space.s2) {
            AccentChip(symbol: symbol, color: hue.color, size: 28)
            Text(key).sectionTitle().accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: what is left

    /// "הדוכנים": the dot, the name and what is left; each opens its supply screen.
    @ViewBuilder
    private func stands(_ caps: Capabilities) -> some View {
        if caps.ops, let c = control.control, !control.stands.isEmpty {
            let unit = c.thresholds.unit(locale: locale)
            VStack(alignment: .leading, spacing: Space.s3) {
                title("stockHub.stands", "storefront", .sky)
                VStack(spacing: 0) {
                    ForEach(control.stands) { s in
                        NavigationLink(value: ControlRoute.standSupply(s.branchId)) { StandLeftRow(stand: s, unit: unit) }
                            .buttonStyle(.plain)
                        if s.id != control.stands.last?.id { BrandColor.line.frame(height: 1) }
                    }
                }
            }
            .brandSection()
        }
    }

    // MARK: products

    /// "המוצרים": the photos three in a row, a tap edits; under each "מה נמכר היום".
    @ViewBuilder
    private func productGrid(_ caps: Capabilities) -> some View {
        if caps.manageShop || caps.shop || caps.ops || caps.supply {
            VStack(alignment: .leading, spacing: Space.s3) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s2) {
                        title("stockHub.products", "camera.macro", .rose)
                        Spacer(minLength: 0)
                        tools(caps)
                    }
                    VStack(alignment: .leading, spacing: Space.s1) {
                        title("stockHub.products", "camera.macro", .rose)
                        tools(caps)
                    }
                }
                if products.menu != nil, products.products.isEmpty {
                    emptyProducts(caps)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s2, alignment: .top)], spacing: Space.s2) {
                        tiles(caps)
                    }
                }
            }
            .brandSection()
        }
    }

    @ViewBuilder
    private func tools(_ caps: Capabilities) -> some View {
        if caps.manageShop {
            HStack(spacing: Space.s1) {
                NavigationLink { ArchivedProductsView(products: products) } label: {
                    Label("control.archive.title", icon: "archivebox").lineLimit(1)
                }
                Button { newProduct = true } label: { Label("stockHub.newProduct", icon: "plus").lineLimit(1) }
            }
            .buttonStyle(.brandGhost)
            .controlSize(.small)
            .fixedSize()
        }
    }

    @ViewBuilder
    private func tiles(_ caps: Capabilities) -> some View {
        if products.menu != nil {
            ForEach(products.products) { tile in
                StockTile(
                    name: tile.name(locale: locale), photo: tile.photoUrl, priceAgorot: tile.priceAgorot,
                    processing: tile.photoUrl == nil && !(tile.photoIds ?? []).isEmpty,
                    uploading: products.uploadingPhoto == tile.id,
                    edit: caps.manageShop ? { editing = tile } : nil,
                    showDay: caps.ops ? { dayFor = ProductDayTarget(id: tile.id, branch: nil) } : nil,
                    addPhoto: caps.manageShop && tile.photoUrl == nil && (tile.photoIds ?? []).isEmpty
                        ? { photoFor = tile.id; photoMenu = true } : nil)
            }
        } else if !products.cards.isEmpty {
            ForEach(products.cards) { card in
                StockTile(name: card.name(locale: locale), photo: card.photoUrl, priceAgorot: card.priceAgorot,
                            showDay: caps.ops ? { dayFor = ProductDayTarget(id: card.productId, branch: nil) } : nil)
            }
        } else {
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 150)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func emptyProducts(_ caps: Capabilities) -> some View {
        VStack(spacing: Space.s2) {
            Text("stockHub.noProducts").font(.sansBold(16)).foregroundStyle(BrandColor.ink)
            Text("stockHub.noProductsBody").font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                .multilineTextAlignment(.center)
            if caps.manageShop {
                Button("stockHub.newProduct") { newProduct = true }.buttonStyle(.brandPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s4)
    }
}

/// `.cc-quick__btn`: the icon in its soft square above, the words under it, a count when waiting.
/// Without a hue it is the filled green one.
struct QuickTile: View {
    let title: LocalizedStringKey
    let symbol: String
    let hue: AccentHue?
    var count = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let hue {
                AccentChip(symbol: symbol, color: hue.color, size: 34)
            } else {
                BrandIcon(symbol).font(.sans(22)).frame(height: 34)
            }
            Spacer(minLength: 0)
            Text(title).font(.sansBold(16)).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(hue == nil ? BrandColor.onMeadow : BrandColor.ink)
        .padding(Space.s3)
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity, alignment: .leading)
        .background(hue == nil ? BrandColor.meadow : BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg)
            .strokeBorder(hue == nil ? BrandColor.meadow : BrandColor.line, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Text(verbatim: String(count)).font(.sans(13, relativeTo: .caption)).monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(BrandColor.surfaceSunken, in: .capsule)
                    .padding(Space.s3)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// `a.cc-stand`: the status dot (a halo when red, a ring before anything was handed out), the
/// stand and "2 מתוך 9 זרים", one line per counting word.
struct StandLeftRow: View {
    let stand: ControlStandOut
    let unit: String

    var body: some View {
        let groups = stand.byUnit ?? []
        HStack(spacing: Space.s3) {
            dot
            Text(verbatim: stand.name).font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                if groups.count > 1 {
                    ForEach(groups) { g in
                        fraction(g.left ?? 0, g.supplied ?? 0, AppLocale.current.rawValue == "en" ? g.unitEn : g.unitHe)
                    }
                } else {
                    fraction(stand.left, stand.supplied, unit)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, Space.s2)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func fraction(_ left: Int, _ supplied: Int, _ word: String) -> some View {
        StockFraction(left: left, supplied: supplied, unit: word)
            .font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.inkMuted)
    }

    @ViewBuilder private var dot: some View {
        let none = stand.status == .notHanded || stand.status == .unknown
        Circle()
            .fill(none ? Color.clear : stand.status.color)
            .overlay { if none { Circle().strokeBorder(BrandColor.lineStrong, lineWidth: 2) } }
            .frame(width: 12, height: 12)
            .background { if stand.status == .urgent { Circle().fill(BrandColor.danger.opacity(0.18)).padding(-4) } }
            .padding(.horizontal, 4)
            .accessibilityLabel(Text(stand.status.label))
    }
}

/// `.cc-ptile`: a product's photo, name and price (a tap edits it), and "מה נמכר היום" under.
struct StockTile: View {
    @Environment(\.fmt) private var fmt
    let name: String
    let photo: String?
    let priceAgorot: Int
    var processing = false
    var uploading = false
    var edit: (() -> Void)?
    var showDay: (() -> Void)?
    var addPhoto: (() -> Void)?

    var body: some View {
        VStack(spacing: Space.s1) {
            if let edit {
                Button(action: edit) { face }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("control.product.editHint"))
            } else {
                face
            }
            if processing {
                Text("control.product.checking").font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted)
            }
            if let showDay {
                pill("control.productDay.open", "chart.bar", showDay)
                    .accessibilityLabel(Text("control.productDay.openFor \(name)"))
            }
            if let addPhoto { pill("control.product.addPhoto", "camera", addPhoto) }
        }
        .padding(Space.s2)
        .frame(maxWidth: .infinity)
        .background(BrandColor.surface, in: .rect(cornerRadius: Radius.md))
    }

    private var face: some View {
        VStack(spacing: Space.s1) {
            ProductThumb(name: name, path: photo, size: 72)
                .overlay { if uploading { ProgressView() } }
            Text(verbatim: name).font(.sansBold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .lineLimit(2).multilineTextAlignment(.center)
            Text(fmt.money(priceAgorot)).font(.sans(13, relativeTo: .caption)).monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func pill(_ title: LocalizedStringKey, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: Space.s1) {
                BrandIcon(icon).font(.sans(14))
                Text(title).lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.sansSemibold(14, relativeTo: .footnote))
            .foregroundStyle(BrandColor.meadowStrong)
            .padding(.horizontal, Space.s2)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(BrandColor.meadowSoft, in: .rect(cornerRadius: 22))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// "למי להוסיף מלאי?": today's employees with a station, red first.
struct PickEmployeeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let employees: EmployeesModel
    let pick: (EmployeeRowOut) -> Void

    var body: some View {
        let rows = employees.rows.filter { !$0.closed }
        let unit = employees.unit(locale: AppLocale.current.rawValue)
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if let problem = employees.problem, employees.employees == nil {
                        ProblemBanner(error: problem) { Task { await employees.load() } }
                    } else if employees.employees == nil {
                        EmployeeRowsSkeleton()
                    } else if rows.isEmpty {
                        Text("stockHub.pickNone").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    }
                    ForEach(rows) { r in
                        Button { pick(r) } label: {
                            HStack(spacing: Space.s3) {
                                WorkerFace(name: r.name, photo: r.photoUrl, size: 40, id: r.workerId)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: r.name).font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                                    Text(verbatim: r.branchName).font(.sans(14, relativeTo: .footnote))
                                        .foregroundStyle(BrandColor.inkMuted)
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                LeftPill(left: r.left, supplied: r.supplied, status: r.status, unit: unit, lines: r.leftLines ?? [])
                            }
                            .padding(.vertical, Space.s2)
                            .frame(minHeight: 64)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        BrandColor.line.frame(height: 1)
                    }
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .navigationTitle(Text("stockHub.pickTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close") { dismiss() } }
            }
            .task { await employees.load() }
        }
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
