import EponaKit
import SwiftUI

/// The workers' menu: sections in order, each tile in its place (drag in Edit, or the row's
/// menu), a tile's text, colour, price, shown and sold out, combinations (the owner sets their
/// price), what the combinations sold, and a read-only preview of a worker's screens.
struct MenuEditorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: MenuEditorModel
    @State private var sheet: Sheet?
    @State private var newProduct = false
    /// A product open in the edit sheet (`shop:manage`): name, price, category, section, photo,
    /// sold out, delete.
    @State private var editingProduct: MenuTileOut?
    @State private var deletedProduct: DeletedProduct?

    enum Sheet: Identifiable {
        case section(MenuSectionOut?), tile(MenuTileOut), combo(ComboOut?)
        var id: String {
            switch self {
            case .section(let s): "section-\(s?.id.uuidString ?? "new")"
            case .tile(let t): "tile-\(t.id.uuidString)"
            case .combo(let c): "combo-\(c?.id.uuidString ?? "new")"
            }
        }
    }

    var body: some View {
        let isOwner = app.session.capabilities.isOwner
        List {
            Section {
                Text("menu.subtitle").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                NavigationLink(value: MenuRoute.report) { Label("menu.report.title", icon: "chart.bar") }
                NavigationLink(value: MenuRoute.preview) { Label("menu.asWorker", icon: "eye") }
                if app.session.capabilities.manageShop, let scope = app.scope {
                    NavigationLink {
                        ArchivedProductsView(products: scope.products)
                    } label: {
                        Label("control.archive.title", icon: "archivebox")
                    }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if model.menu == nil && model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
            ForEach(model.columns) { column in
                Section {
                    if column.refs.isEmpty {
                        Text("menu.emptySection").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(column.refs, id: \.self) { ref in
                        if let tile = model.tile(ref) {
                            row(tile, ref: ref, column: column, isOwner: isOwner)
                        }
                    }
                    .onMove { from, to in
                        var refs = column.refs
                        refs.move(fromOffsets: from, toOffset: to)
                        Task { await model.reorder(column.sectionId, refs) }
                    }
                } header: {
                    header(column)
                } footer: {
                    if column.sectionId == nil { Text("menu.unplacedHint") }
                }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.menu"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if app.session.capabilities.manageShop {
                        Button("control.product.new", systemImage: "plus.square") { newProduct = true }
                    }
                    Button("menu.addSection", systemImage: "rectangle.stack.badge.plus") { sheet = .section(nil) }
                    if isOwner {
                        Button("menu.addCombo", systemImage: "square.stack.3d.up.badge.automatic") { sheet = .combo(nil) }
                    }
                } label: {
                    BrandIcon("plus")
                }
                .accessibilityLabel(Text("menu.add"))
            }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .disabled(model.busy && model.menu == nil)
        .refreshable { await model.load() }
        .task { await model.load() }
        .sensoryFeedback(.success, trigger: model.saved)
        .navigationDestination(for: MenuRoute.self) { route in
            switch route {
            case .report: ComboReportView(model: model)
            case .preview: WorkerPreviewList(model: model)
            }
        }
        .sheet(isPresented: $newProduct) {
            if let scope = app.scope {
                // The new product lands in the chosen section; the menu reloads with it.
                NewProductSheet(products: scope.products)
            }
        }
        .sheet(item: $editingProduct) { tile in
            if let scope = app.scope {
                NewProductSheet(products: scope.products, editing: tile, deleted: { id, name in
                    deletedProduct = DeletedProduct(id: id, name: name)
                })
            }
        }
        .modifier(MenuUndoToast(deleted: $deletedProduct))
        .sheet(item: $sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .section(let s): MenuSectionSheet(model: model, section: s)
                case .tile(let t): MenuTileSheet(model: model, tile: t)
                case .combo(let c): ComboSheet(model: model, combo: c)
                }
            }
        }
    }

    @ViewBuilder
    private func header(_ column: MenuColumn) -> some View {
        if let id = column.sectionId, let section = model.section(id) {
            HStack(spacing: Space.s2) {
                if let color = MenuColor(token: section.color) {
                    Circle().fill(color.color).frame(width: 10, height: 10).accessibilityHidden(true)
                }
                Text(section.name(locale: fmt.locale.rawValue))
                Spacer()
                Menu {
                    Button("menu.editSection", systemImage: "pencil") { sheet = .section(section) }
                    Button("menu.moveSectionUp", systemImage: "arrow.up") { Task { await model.moveSection(id, by: -1) } }
                    Button("menu.moveSectionDown", systemImage: "arrow.down") { Task { await model.moveSection(id, by: 1) } }
                } label: {
                    BrandIcon("ellipsis.circle")
                }
                .accessibilityLabel(Text("menu.editSection"))
            }
        } else {
            Text("menu.unplaced")
        }
    }

    private func row(_ tile: MenuTileOut, ref: MenuTileRef, column: MenuColumn, isOwner: Bool) -> some View {
        Button {
            if tile.type == .combo {
                if isOwner, let combo = model.combo(tile.id) { sheet = .combo(combo) }
            } else if app.session.capabilities.manageShop {
                editingProduct = tile
            } else {
                sheet = .tile(tile)
            }
        } label: {
            MenuTileRow(tile: tile)
        }
        .buttonStyle(.plain)
        .swipeActions {
            if tile.type == .product {
                Button(tile.soldOut ? LocalizedStringKey("menu.backInStock") : LocalizedStringKey("menu.soldOut"),
                       systemImage: tile.soldOut ? "arrow.uturn.backward" : "xmark.bin") {
                    Task { await model.setSoldOut(tile, !tile.soldOut) }
                }
                .tint(tile.soldOut ? BrandColor.success : BrandColor.danger)
            }
        }
        .contextMenu {
            if tile.type == .product, app.session.capabilities.manageShop {
                Button("control.product.edit", systemImage: "pencil") { editingProduct = tile }
                Button("menu.tileSettings", systemImage: "slider.horizontal.3") { sheet = .tile(tile) }
            }
            Button("menu.moveUp", systemImage: "arrow.up") { Task { await model.moveTile(ref, by: -1) } }
            Button("menu.moveDown", systemImage: "arrow.down") { Task { await model.moveTile(ref, by: 1) } }
            Menu {
                ForEach(model.sections) { s in
                    if s.id != column.sectionId {
                        Button(s.name(locale: fmt.locale.rawValue)) { Task { await model.moveTile(ref, to: s.id) } }
                    }
                }
                if column.sectionId != nil {
                    Button("menu.unplaced") { Task { await model.moveTile(ref, to: nil) } }
                }
            } label: {
                Label("menu.moveTo", icon: "folder")
            }
        }
    }
}

enum MenuRoute: Hashable { case report, preview }

/// The undo toast in the menu editor, when the business's product model is there.
private struct MenuUndoToast: ViewModifier {
    @Environment(AppModel.self) private var app
    @Binding var deleted: DeletedProduct?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let scope = app.scope {
            content.productUndoToast($deleted, products: scope.products)
        } else {
            content
        }
    }
}

/// A tile's row in the editor: name, the owner's text, price (and the combination's list
/// total), hidden / sold out badges, the colour.
struct MenuTileRow: View {
    @Environment(\.fmt) private var fmt
    let tile: MenuTileOut

    var body: some View {
        HStack(spacing: Space.s3) {
            RoundedRectangle(cornerRadius: 3)
                .fill(MenuColor(token: tile.color)?.color ?? BrandColor.line)
                .frame(width: 6, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s1) {
                    if tile.type == .combo { Image(systemName: "square.stack.3d.up.fill").font(.caption).foregroundStyle(BrandColor.gallopInk) }
                    Text(tile.name(locale: fmt.locale.rawValue)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                }
                let label = fmt.locale == .en ? (tile.labelEn ?? tile.labelHe) : tile.labelHe
                if let label, !label.isEmpty {
                    Text(label).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
                }
                HStack(spacing: Space.s1) {
                    if !tile.active { ToneBadge(text: Text("menu.hidden"), tone: .neutral) }
                    if tile.soldOut { ToneBadge(text: Text("menu.soldOut"), tone: .danger) }
                    if let ids = tile.branchIds, !ids.isEmpty {
                        Text("menu.someStands \(ids.count)").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(fmt.money(tile.priceAgorot)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let list = tile.listTotalAgorot, list > tile.priceAgorot {
                    Text(fmt.money(list)).font(.caption).strikethrough().foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A colour token picker ("no colour" first).
struct MenuColorPicker: View {
    @Binding var color: MenuColor?

    var body: some View {
        Picker("menu.color.label", selection: $color) {
            Text("menu.color.none").tag(MenuColor?.none)
            ForEach(MenuColor.allCases, id: \.self) { c in
                Label {
                    Text(c.title)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(c.color)
                }
                .tag(MenuColor?.some(c))
            }
        }
    }
}

/// A section: its name (he / en) and colour, or delete it (its tiles move to "no section").
struct MenuSectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: MenuEditorModel
    let section: MenuSectionOut?
    @State private var nameHe = ""
    @State private var nameEn = ""
    @State private var color: MenuColor?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                TextField("menu.sectionName", text: $nameHe, prompt: Text("menu.sectionPlaceholder"))
                TextField("menu.nameEn", text: $nameEn)
                    .environment(\.layoutDirection, .leftToRight)
                MenuColorPicker(color: $color)
            }
            if let section {
                Section {
                    Button("menu.deleteSection", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("menu.deleteSectionHint")
                }
                .confirmationDialog("menu.deleteSection", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("menu.deleteSection", role: .destructive) {
                        Task { if await model.deleteSection(section.id) { dismiss() } }
                    }
                } message: {
                    Text("menu.deleteSectionHint")
                }
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .siteGround()
        .navigationTitle(Text(section == nil ? LocalizedStringKey("menu.addSection") : LocalizedStringKey("menu.editSection")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("action.save") {
                    Task { if await model.saveSection(section?.id, nameHe: nameHe, nameEn: nameEn, color: color) { dismiss() } }
                }
                .disabled(nameHe.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
            }
        }
        .onAppear {
            guard let section else { return }
            nameHe = section.nameHe
            nameEn = section.nameEn
            color = MenuColor(token: section.color)
        }
    }
}

/// One product's tile: names, the text on it, price, colour, menu section, shown / sold out,
/// SKU and barcode. The photo and the stands it shows at stay as they are (web).
struct MenuTileSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: MenuEditorModel
    let tile: MenuTileOut
    @State private var draft: MenuTileIn
    @State private var price: String
    @State private var color: MenuColor?

    init(model: MenuEditorModel, tile: MenuTileOut) {
        self.model = model
        self.tile = tile
        _draft = State(initialValue: MenuTileIn(tile: tile))
        _price = State(initialValue: HandoverMath.cashInput(tile.priceAgorot))
        _color = State(initialValue: MenuColor(token: tile.color))
    }

    var body: some View {
        Form {
            Section {
                TextField("menu.nameHe", text: $draft.nameHe)
                TextField("menu.nameEn", text: text(\.nameEn)).environment(\.layoutDirection, .leftToRight)
            }
            Section {
                TextField("menu.labelHe", text: text(\.labelHe))
                TextField("menu.labelEn", text: text(\.labelEn)).environment(\.layoutDirection, .leftToRight)
            } footer: {
                Text("menu.labelHint")
            }
            Section {
                TextField("menu.price", text: $price)
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                Picker("menu.section", selection: $draft.sectionId) {
                    Text("menu.unplaced").tag(UUID?.none)
                    ForEach(model.sections) { s in Text(s.name(locale: AppLocale.current.rawValue)).tag(UUID?.some(s.id)) }
                }
                MenuColorPicker(color: $color)
            }
            Section {
                Toggle("menu.active", isOn: Binding(get: { draft.active ?? true }, set: { draft.active = $0 }))
                Toggle("menu.soldOut", isOn: Binding(get: { draft.soldOut ?? false }, set: { draft.soldOut = $0 }))
            } footer: {
                Text("menu.soldOutHint")
            }
            Section {
                TextField("menu.sku", text: text(\.sku)).environment(\.layoutDirection, .leftToRight)
                TextField("menu.barcode", text: text(\.barcode))
                    .keyboardType(.numberPad)
                    .ltrInput(.leading)
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .siteGround()
        .navigationTitle(Text("menu.tileTitle \(tile.nameHe)"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("action.save") {
                    Task {
                        var body = draft
                        body.priceAgorot = Money.parse(price) ?? -1
                        body.color = color?.rawValue
                        if await model.saveTile(tile.id, body) { dismiss() }
                    }
                }
                .disabled(Money.parse(price) == nil || model.busy)
            }
        }
    }

    /// A text field over an optional string (empty → nil).
    private func text(_ path: WritableKeyPath<MenuTileIn, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: path] ?? "" }, set: { draft[keyPath: path] = $0.isEmpty ? nil : $0 })
    }
}

/// A combination: name, what's in it (products × quantity), the owner's price against the
/// products separately, suggest on the till, shown, section; or remove it (archived).
struct ComboSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: MenuEditorModel
    let combo: ComboOut?
    @State private var draft: ComboIn
    @State private var price: String
    @State private var confirmArchive = false

    init(model: MenuEditorModel, combo: ComboOut?) {
        self.model = model
        self.combo = combo
        _draft = State(initialValue: combo.map { ComboIn(combo: $0) } ?? ComboIn(nameHe: "", priceAgorot: 0, components: []))
        _price = State(initialValue: combo.map { HandoverMath.cashInput($0.priceAgorot) } ?? "")
    }

    var body: some View {
        let list = MenuLayoutLogic.listTotal(draft.components, tiles: model.productTiles)
        let priceAgorot = Money.parse(price) ?? 0
        Form {
            Section {
                Text("menu.combo.explain").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                TextField("menu.combo.name", text: $draft.nameHe, prompt: Text("menu.combo.namePlaceholder"))
                TextField("menu.nameEn", text: Binding(get: { draft.nameEn ?? "" }, set: { draft.nameEn = $0 }))
                    .environment(\.layoutDirection, .leftToRight)
                TextField("menu.labelHe", text: Binding(get: { draft.labelHe ?? "" }, set: { draft.labelHe = $0.isEmpty ? nil : $0 }))
            }
            Section("menu.combo.components") {
                ForEach(Array(draft.components.enumerated()), id: \.offset) { index, part in
                    HStack {
                        Picker("menu.combo.product", selection: Binding(
                            get: { part.productId },
                            set: { draft.components[index].productId = $0 })) {
                            ForEach(model.productTiles) { t in Text(t.name(locale: fmt.locale.rawValue)).tag(t.id) }
                        }
                        .labelsHidden()
                        Spacer()
                        Stepper(value: Binding(get: { part.quantity }, set: { draft.components[index].quantity = max(1, $0) }), in: 1...99) {
                            Text(String(part.quantity)).monospacedDigit()
                        }
                        .fixedSize()
                    }
                    .swipeActions {
                        Button("menu.combo.removeComponent", systemImage: "trash", role: .destructive) {
                            draft.components.remove(at: index)
                        }
                    }
                }
                if let first = model.productTiles.first {
                    Button("menu.combo.addComponent", systemImage: "plus") {
                        draft.components.append(ComboComponentIn(productId: first.id, quantity: 1))
                    }
                }
            }
            Section {
                TextField("menu.combo.price", text: $price)
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                if list > 0 {
                    Text("menu.combo.listTotal \(fmt.money(list))").font(.footnote)
                    if priceAgorot > 0 && priceAgorot < list {
                        Text("menu.combo.saving \(fmt.money(list - priceAgorot))").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.success)
                    }
                }
            } footer: {
                Text("menu.combo.priceHint")
            }
            Section {
                Toggle("menu.combo.suggest", isOn: Binding(get: { draft.suggest ?? true }, set: { draft.suggest = $0 }))
                Toggle("menu.active", isOn: Binding(get: { draft.active ?? true }, set: { draft.active = $0 }))
                Picker("menu.section", selection: $draft.sectionId) {
                    Text("menu.unplaced").tag(UUID?.none)
                    ForEach(model.sections) { s in Text(s.name(locale: fmt.locale.rawValue)).tag(UUID?.some(s.id)) }
                }
            } footer: {
                Text("menu.combo.suggestHint")
            }
            if let combo {
                Section {
                    Button("menu.combo.archive", systemImage: "archivebox", role: .destructive) { confirmArchive = true }
                }
                .confirmationDialog("menu.combo.archive", isPresented: $confirmArchive, titleVisibility: .visible) {
                    Button("menu.combo.archive", role: .destructive) {
                        Task { if await model.archiveCombo(combo.id) { dismiss() } }
                    }
                }
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .siteGround()
        .navigationTitle(Text(combo == nil ? LocalizedStringKey("menu.combo.newTitle") : LocalizedStringKey("menu.combo.editTitle")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("action.save") {
                    Task {
                        var body = draft
                        body.priceAgorot = priceAgorot
                        if await model.saveCombo(combo?.id, body) { dismiss() }
                    }
                }
                .disabled(draft.nameHe.trimmingCharacters(in: .whitespaces).isEmpty || draft.components.isEmpty || priceAgorot <= 0 || model.busy)
            }
        }
    }
}

/// Combinations sold in the last 30 days: how many, revenue, what customers saved, the
/// products that went out in them.
struct ComboReportView: View {
    @Environment(\.fmt) private var fmt
    let model: MenuEditorModel

    var body: some View {
        List {
            if let r = model.report {
                Section {
                    Text("menu.report.subtitle \(r.combosSold) \(r.salesWithCombo)").font(.subheadline)
                }
                if r.rows.isEmpty {
                    Text("menu.report.none").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(r.rows) { row in
                    Section {
                        LabeledContent("menu.report.sold") { Text(String(row.sold)).monospacedDigit() }
                        LabeledContent("menu.report.revenue") { Text(fmt.money(row.revenueAgorot)).monospacedDigit() }
                        LabeledContent("menu.report.saved") { Text(fmt.money(row.savedAgorot)).monospacedDigit() }
                        ForEach(row.components, id: \.productId) { c in
                            LabeledContent(c.nameHe) { Text("menu.report.units \(c.units)").monospacedDigit() }
                                .font(.footnote)
                        }
                    } header: {
                        Text(row.name(locale: fmt.locale.rawValue))
                    }
                }
            } else if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.loadReport() } }.listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .siteGround()
        .navigationTitle(Text("menu.report.title"))
        .refreshable { await model.loadReport() }
        .task { await model.loadReport() }
    }
}

// MARK: worker preview

/// Pick a worker to see their screens as they do (read-only).
struct WorkerPreviewList: View {
    let model: MenuEditorModel

    var body: some View {
        List {
            Section {
                Text("menu.previewHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Section("menu.chooseWorker") {
                if model.workers.isEmpty { Text("menu.noWorkers").foregroundStyle(BrandColor.inkMuted) }
                ForEach(model.workers) { w in
                    NavigationLink(value: w) {
                        HStack {
                            Text(w.name)
                            Spacer()
                            if w.onShift { ToneBadge(text: Text("status.onShift"), tone: .success) }
                        }
                    }
                }
            }
        }
        .siteGround()
        .navigationTitle(Text("menu.openAsWorker"))
        .navigationDestination(for: ShopWorkerOut.self) { w in WorkerPreviewView(worker: w) }
        .task { await model.loadWorkers() }
    }
}

/// One worker's till and station, exactly as they see them, nothing can be changed.
struct WorkerPreviewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let worker: ShopWorkerOut
    @State private var tab = 0
    @State private var till: MenuPreviewModel?
    @State private var station: StationPreviewModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                Label("menu.previewBanner", icon: "eye")
                    .font(.footnote.weight(.semibold))
                    .padding(Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BrandColor.hay, in: .rect(cornerRadius: Radius.md))
                Picker("menu.previewOf", selection: $tab) {
                    Text("menu.previewTill").tag(0)
                    Text("menu.previewStation").tag(1)
                }
                .pickerStyle(.segmented)
                if tab == 0 {
                    if let till {
                        if let problem = till.problem { ProblemBanner(error: problem) }
                        PosTileGrid(sections: till.sections(locale: fmt.locale))
                    }
                } else if let station {
                    stationPreview(station)
                }
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .navigationTitle(worker.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let t = MenuPreviewModel(api: app.api, worker: worker)
            till = t
            await t.load()
            let s = StationPreviewModel(api: app.api, worker: worker)
            station = s
            await s.load()
        }
    }

    @ViewBuilder
    private func stationPreview(_ m: StationPreviewModel) -> some View {
        if let problem = m.problem { ProblemBanner(error: problem) }
        if let s = m.station {
            Label(s.branchName, systemImage: "storefront").font(.headline)
            HStack(spacing: Space.s3) {
                MetricTile(title: "station.supplied", value: String(s.supplied), symbol: "shippingbox")
                MetricTile(title: "station.sold", value: String(s.sold), symbol: "cart")
                MetricTile(title: "station.left", value: String(s.left), symbol: "tray")
            }
            MetricTile(title: "station.salesToday", value: fmt.money(s.salesAgorot), symbol: "banknote")
            Card {
                ForEach(s.products, id: \.productId) { p in
                    HStack {
                        Text(p.nameHe)
                        Spacer()
                        Text("ops.left \(p.expected) \(p.supplied)").font(.caption).monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
        }
        if let p = m.performance {
            HStack(spacing: Space.s3) {
                MetricTile(title: "me.today", value: fmt.money(p.todayAgorot), symbol: "sun.max")
                MetricTile(title: "me.thisWeek", value: fmt.money(p.weekAgorot), symbol: "calendar")
            }
        }
        if let w = m.wallet {
            MetricTile(title: "menu.previewWallet", value: fmt.money(w.totalAgorot), symbol: "wallet.bifold")
        }
        if !m.requests.isEmpty {
            Card {
                Text("station.requests").font(.subheadline.weight(.semibold))
                ForEach(m.requests) { r in
                    HStack {
                        Text(r.productName)
                        Spacer()
                        Text(String(r.quantity)).monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}
