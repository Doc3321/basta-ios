import EponaKit
import SwiftUI

// "מוצרים" (the web's `/shop/catalog`, `CatalogScreen.tsx`): every product with its photo,
// category, price, daily stock and options, and the full product sheet: names and
// descriptions in Hebrew and English, price, category, daily stock, max per order, lead time,
// tags, allergens, when it is sold (always / weekdays / dates), option groups with price
// changes, hidden, the punch card, up to eight photos and "צילום מוצר" (the AI drafts the text
// from a photo; the price is always the owner's). Saves the whole product (`PUT`).

// MARK: shared helpers

enum WeekdayName {
    /// 0 = Sunday, in the app's language.
    static func name(_ day: Int, short: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: AppLocale.current == .en ? "en_US" : "he_IL")
        let list = short ? calendar.shortWeekdaySymbols : calendar.weekdaySymbols
        return list.indices.contains(day) ? list[day] : String(day)
    }
}

/// A business day as a date picker's value (noon in Jerusalem, so it never slips a day).
func dayPickerBinding(_ day: Binding<LocalDate>) -> Binding<Date> {
    Binding(
        get: { JerusalemTime.start(of: day.wrappedValue).addingTimeInterval(12 * 3600) },
        set: { day.wrappedValue = JerusalemTime.day(of: $0) })
}

/// Minutes after midnight as a time picker's value (shown on a UTC clock, so 08:00 is 08:00).
func minutesPickerBinding(_ minutes: Binding<Int>) -> Binding<Date> {
    Binding(
        get: { ClockMinutes.date(minutes.wrappedValue) },
        set: { minutes.wrappedValue = ClockMinutes.minutes($0) })
}

/// Camera or library for one photo, from a confirmation menu.
private struct PhotoSource: ViewModifier {
    @Binding var asking: Bool
    let title: LocalizedStringKey
    let picked: (Data) -> Void
    @State private var camera = false
    @State private var library = false

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: $asking, titleVisibility: .visible) {
                if CameraCapture.hasCamera {
                    Button("photo.take") { camera = true }
                }
                Button("control.employee.photoLibrary") { library = true }
                Button("action.cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    if let captured { picked(captured.jpeg) }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $library) {
                CameraCapture(source: .photoLibrary) { captured in
                    library = false
                    if let captured { picked(captured.jpeg) }
                }
            }
    }
}

extension View {
    fileprivate func photoSource(_ asking: Binding<Bool>, title: LocalizedStringKey, picked: @escaping (Data) -> Void) -> some View {
        modifier(PhotoSource(asking: asking, title: title, picked: picked))
    }
}

// MARK: the catalog

struct ShopCatalogScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: CatalogModel?

    var body: some View {
        Group {
            if let model { ShopCatalogView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("catalog.title"))
        .task { if model == nil { model = CatalogModel(api: app.api) } }
    }
}

/// Which product the sheet edits (nil id = a new one).
struct ProductEditTarget: Identifiable, Hashable {
    let productID: UUID?
    let initial: ShopProductDetailOut?
    var id: String { productID?.uuidString ?? "new" }
}

struct ShopCatalogView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: CatalogModel
    @State private var editing: ProductEditTarget?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink {
                    ProductCategoriesScreen { _ in Task { await model.load() } }
                } label: {
                    Label("control.categories.manage", systemImage: "tag")
                }
                if let scope = app.scope {
                    NavigationLink {
                        ArchivedProductsView(products: scope.products)
                    } label: {
                        Label("control.archive.title", systemImage: "archivebox")
                    }
                }
            }
            .listRowBackground(BrandColor.surfaceRaised)
            if !model.categories.isEmpty {
                Section {
                    Picker("catalog.category", selection: $model.category) {
                        Text("catalog.allCategories").tag(UUID?.none)
                        ForEach(model.categories) { c in
                            Text(verbatim: c.name(locale: locale)).tag(UUID?.some(c.id))
                        }
                    }
                }
                .listRowBackground(BrandColor.surfaceRaised)
            }
            productsSection
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .searchable(text: $model.search, prompt: Text("catalog.search"))
        .refreshable { await model.load() }
        .task { if model.products == nil { await model.load() } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = ProductEditTarget(productID: nil, initial: nil)
                } label: {
                    Label("catalog.addProduct", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { target in
            ProductEditorSheet(
                productID: target.productID, initial: target.initial,
                saved: { model.replace($0) },
                archived: { model.remove($0) })
        }
    }

    @ViewBuilder
    private var productsSection: some View {
        if let products = model.products {
            let shown = model.shown
            if products.isEmpty {
                EmptyState(title: "catalog.emptyTitle", message: "catalog.emptyBody", symbol: "shippingbox")
                    .listRowBackground(Color.clear)
            } else if shown.isEmpty {
                EmptyState(title: "catalog.noMatchTitle", message: "catalog.noMatchBody", symbol: "magnifyingglass")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(shown) { p in
                        Button {
                            editing = ProductEditTarget(productID: p.id, initial: p)
                        } label: {
                            CatalogRow(product: p, category: model.categoryName(p.categoryId, locale: locale))
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("catalog.count \(shown.count)")
                }
                .listRowBackground(BrandColor.surfaceRaised)
            }
        } else if model.problem == nil {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                .listRowBackground(Color.clear)
        }
    }
}

struct CatalogRow: View {
    @Environment(\.fmt) private var fmt
    let product: ShopProductDetailOut
    let category: String?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: product.name(locale: locale), path: product.photoUrl, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: product.name(locale: locale))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(2)
                HStack(spacing: Space.s2) {
                    if let category { Text(verbatim: category) }
                    stockText
                    if !product.options.isEmpty {
                        Text("catalog.optionsCount \(product.options.count)")
                    }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: Space.s1) {
                Text(fmt.money(product.priceAgorot)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if product.hidden {
                    ToneBadge(text: Text("catalog.hiddenBadge"), tone: .neutral)
                }
            }
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var stockText: some View {
        if let stock = product.dailyStock {
            Text("catalog.dailyStockShort \(stock)")
        } else {
            Text("catalog.unlimited")
        }
    }
}

// MARK: the product sheet

struct ProductEditorSheet: View {
    @Environment(AppModel.self) private var app
    let productID: UUID?
    let initial: ShopProductDetailOut?
    var saved: (ShopProductDetailOut) -> Void = { _ in }
    var archived: (UUID) -> Void = { _ in }
    @State private var model: ProductEditorModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    ProductEditorForm(model: model, saved: saved, archived: archived)
                } else {
                    ProgressView()
                }
            }
        }
        .interactiveDismissDisabled(model?.changed == true || model?.busy == true)
        .task {
            if model == nil {
                model = ProductEditorModel(api: app.api, productID: productID, initial: initial, locale: AppLocale.current.rawValue)
            }
        }
    }
}

struct ProductEditorForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ProductEditorModel
    let saved: (ShopProductDetailOut) -> Void
    let archived: (UUID) -> Void
    @State private var addingPhoto = false
    @State private var snapping = false
    @State private var confirmArchive = false
    @State private var confirmDiscard = false

    private var locale: String { AppLocale.current.rawValue }
    private var categories: [ShopCategoryOut] {
        model.categories.filter { $0.hidden != true || $0.id == model.form.categoryId }
    }

    var body: some View {
        Form {
            if model.loading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            photosSection
            snapSection
            namesSection
            priceSection
            stockSection
            textSection
            availabilitySection
            ProductOptionsEditor(form: $model.form)
            visibilitySection
            problemSection
            if !model.isNew { archiveSection }
        }
        .navigationTitle(Text(model.isNew ? LocalizedStringKey("catalog.newProduct") : LocalizedStringKey("catalog.editProduct")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") {
                    if model.changed { confirmDiscard = true } else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    if model.saving { ProgressView() } else { Text("action.save") }
                }
                .disabled(!model.canSave)
            }
        }
        .confirmationDialog(Text("catalog.discardTitle"), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("catalog.discard", role: .destructive) { dismiss() }
            Button("catalog.keepEditing", role: .cancel) {}
        }
        .photoSource($addingPhoto, title: "catalog.addPhoto") { jpeg in
            Task { await model.addPhoto(jpeg) }
        }
        .task { await model.load() }
        .sensoryFeedback(.success, trigger: model.drafted) { _, new in new }
    }

    // MARK: photos

    private var photosSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s2) {
                    ForEach(Array(model.form.photoIds.enumerated()), id: \.element) { index, id in
                        photoTile(id, main: index == 0)
                    }
                    if model.uploading > 0 {
                        ProgressView()
                            .frame(width: 84, height: 84)
                            .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                    }
                    if model.form.photoIds.count < ProductForm.maxPhotos {
                        Button {
                            addingPhoto = true
                        } label: {
                            VStack(spacing: Space.s1) {
                                Image(systemName: "photo.on.rectangle").font(.title3)
                                Text("catalog.addPhoto").font(.caption)
                            }
                            .frame(width: 84, height: 84)
                            .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                    }
                }
                .padding(.vertical, Space.s1)
            }
        } header: {
            Text("catalog.photos")
        } footer: {
            Text("catalog.photosHint")
        }
    }

    private func photoTile(_ id: UUID, main: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let data = model.localPhotos[id], let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let url = model.photoURL(id) {
                    SignedThumb(path: url, size: 84, circle: false)
                } else {
                    Image(systemName: "photo").foregroundStyle(BrandColor.inkMuted)
                }
            }
            .frame(width: 84, height: 84)
            .background(BrandColor.surfaceSunken)
            .clipShape(.rect(cornerRadius: Radius.md))
            if main {
                Text("catalog.mainPhoto")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, Space.s1)
                    .padding(.vertical, 2)
                    .background(BrandColor.surfaceRaised, in: .capsule)
                    .padding(Space.s1)
            }
        }
        .contextMenu {
            if !main {
                Button("catalog.makeMain", systemImage: "star") { model.makeMain(id) }
            }
            Button("catalog.removePhoto", systemImage: "trash", role: .destructive) { model.removePhoto(id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(main ? LocalizedStringKey("catalog.mainPhoto") : LocalizedStringKey("catalog.photo")))
        .accessibilityActions {
            if !main { Button("catalog.makeMain") { model.makeMain(id) } }
            Button("catalog.removePhoto") { model.removePhoto(id) }
        }
    }

    private var snapSection: some View {
        Section {
            HStack(alignment: .top, spacing: Space.s3) {
                Image(systemName: "sparkles").foregroundStyle(BrandColor.meadow).accessibilityHidden(true)
                Text("catalog.snapHint").font(.subheadline).foregroundStyle(BrandColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                snapping = true
            } label: {
                HStack {
                    Label("catalog.snap", systemImage: "camera")
                    Spacer()
                    if model.drafting { ProgressView() }
                }
            }
            .disabled(model.busy || model.form.photoIds.count >= ProductForm.maxPhotos)
            if model.drafted {
                Label("catalog.drafted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(BrandColor.success)
                    .font(.subheadline)
            }
        }
        .photoSource($snapping, title: "catalog.snap") { jpeg in
            Task { await model.snap(jpeg) }
        }
    }

    // MARK: fields

    private var namesSection: some View {
        Section("catalog.names") {
            TextField("catalog.nameHe", text: $model.form.nameHe)
            TextField("catalog.nameEn", text: $model.form.nameEn)
                .environment(\.layoutDirection, .leftToRight)
            TextField("catalog.descHe", text: $model.form.descriptionHe, axis: .vertical)
                .lineLimit(2...6)
            TextField("catalog.descEn", text: $model.form.descriptionEn, axis: .vertical)
                .lineLimit(2...6)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var priceSection: some View {
        Section {
            HStack {
                TextField("catalog.price", text: $model.form.priceText)
                    .keyboardType(.decimalPad)
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
            Picker("catalog.category", selection: $model.form.categoryId) {
                Text("catalog.noCategory").tag(UUID?.none)
                ForEach(categories) { c in
                    Text(verbatim: c.name(locale: locale)).tag(UUID?.some(c.id))
                }
            }
        } footer: {
            Text("catalog.priceHint")
        }
    }

    private var stockSection: some View {
        Section {
            numberRow("catalog.dailyStock", text: $model.form.dailyStockText, placeholder: "catalog.unlimited", keyboard: .numberPad)
            numberRow("catalog.maxPerOrder", text: $model.form.maxPerOrderText, placeholder: "catalog.noLimit", keyboard: .numberPad)
            numberRow("catalog.leadHours", text: $model.form.leadHoursText, placeholder: "catalog.noLead", keyboard: .decimalPad)
        } header: {
            Text("catalog.stockAndTime")
        } footer: {
            Text("catalog.stockHint")
        }
    }

    private func numberRow(_ title: LocalizedStringKey, text: Binding<String>, placeholder: LocalizedStringKey, keyboard: UIKeyboardType) -> some View {
        LabeledContent(title) {
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 140)
        }
    }

    private var textSection: some View {
        Section {
            TextField("catalog.tags", text: $model.form.tags)
            TextField("catalog.allergens", text: $model.form.allergens)
        } footer: {
            Text("catalog.tagsHint")
        }
    }

    private var availabilitySection: some View {
        Section {
            Picker("catalog.availability", selection: $model.form.availability) {
                Text("catalog.avail.always").tag(ShopAvailabilityKind.always)
                Text("catalog.avail.weekdays").tag(ShopAvailabilityKind.weekdays)
                Text("catalog.avail.dates").tag(ShopAvailabilityKind.dates)
            }
            .pickerStyle(.segmented)
            if model.form.availability == .weekdays {
                ForEach(0..<7, id: \.self) { day in
                    Toggle(isOn: weekdayBinding(day)) {
                        Text(verbatim: WeekdayName.name(day))
                    }
                }
            }
            if model.form.availability == .dates {
                ForEach($model.form.ranges) { $range in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        DatePicker("catalog.from", selection: dayPickerBinding($range.start), displayedComponents: .date)
                        DatePicker("catalog.to", selection: dayPickerBinding($range.end), displayedComponents: .date)
                    }
                    .swipeActions {
                        Button("catalog.remove", role: .destructive) {
                            model.form.ranges.removeAll { $0.id == range.id }
                        }
                    }
                }
                if model.form.ranges.count < ProductForm.maxRanges {
                    Button("catalog.addRange", systemImage: "plus") {
                        model.form.addRange(from: JerusalemTime.today())
                    }
                }
            }
        } header: {
            Text("catalog.availability")
        } footer: {
            if model.form.availability == .dates { Text("catalog.rangesHint") }
        }
    }

    private func weekdayBinding(_ day: Int) -> Binding<Bool> {
        Binding(
            get: { model.form.weekdays.contains(day) },
            set: { on in
                if on { model.form.weekdays.insert(day) } else { model.form.weekdays.remove(day) }
            })
    }

    private var visibilitySection: some View {
        Section {
            Toggle("catalog.hidden", isOn: $model.form.hidden)
            Toggle("catalog.loyalty", isOn: $model.form.loyalty)
        } footer: {
            Text("catalog.hiddenHint")
        }
    }

    @ViewBuilder
    private var problemSection: some View {
        if let issue = model.form.issue, model.changed || model.isNew {
            Section {
                Label {
                    Text(ProductFormCopy.issue(issue))
                } icon: {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(BrandColor.warning)
                }
                .font(.subheadline)
            }
        }
        if let problem = model.problem {
            Section {
                ProblemBanner(error: problem)
                if problem.problem?.key == "product-in-combo", let detail = problem.problem?.detail, !detail.isEmpty {
                    Text(verbatim: detail).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
    }

    private var archiveSection: some View {
        Section {
            Button("catalog.archive", systemImage: "archivebox", role: .destructive) { confirmArchive = true }
                .disabled(model.busy)
        } footer: {
            Text("catalog.archiveHint")
        }
        .confirmationDialog(Text("catalog.archiveTitle"), isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("catalog.archive", role: .destructive) {
                Task { await archive() }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("catalog.archiveHint")
        }
    }

    // MARK: actions

    private func save() async {
        guard let product = await model.save() else { return }
        saved(product)
        await app.scope?.productsChanged()
        dismiss()
    }

    private func archive() async {
        guard let id = model.productID else { return }
        if await model.archive() {
            archived(id)
            await app.scope?.productsChanged()
            dismiss()
        }
    }
}

/// The option groups ("תוספות ואפשרויות"): a name, required / several, and choices with a
/// price change each (the web's `OptionsEditor`).
struct ProductOptionsEditor: View {
    @Binding var form: ProductForm

    var body: some View {
        ForEach($form.options) { $group in
            Section {
                TextField("catalog.groupName", text: $group.nameHe)
                TextField("catalog.groupNameEn", text: $group.nameEn)
                    .environment(\.layoutDirection, .leftToRight)
                Toggle("catalog.required", isOn: $group.required)
                Toggle("catalog.multi", isOn: $group.multi)
                ForEach($group.choices) { $choice in
                    ChoiceRowView(choice: $choice, canRemove: group.choices.count > 1) {
                        group.choices.removeAll { $0.id == choice.id }
                    }
                }
                if group.choices.count < ProductForm.maxChoices {
                    Button("catalog.addChoice", systemImage: "plus") { group.addChoice() }
                }
                Button("catalog.removeGroup", systemImage: "trash", role: .destructive) {
                    form.options.removeAll { $0.id == group.id }
                }
            } header: {
                Text("catalog.optionGroup")
            }
        }
        Section {
            if form.options.count < ProductForm.maxOptions {
                Button("catalog.addGroup", systemImage: "plus.rectangle.on.rectangle") { form.addOption() }
            }
        } header: {
            if form.options.isEmpty { Text("catalog.options") }
        } footer: {
            Text("catalog.optionsHint")
        }
    }
}

private struct ChoiceRowView: View {
    @Binding var choice: ProductChoiceRow
    let canRemove: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: Space.s2) {
            TextField("catalog.choice", text: $choice.nameHe)
            TextField("catalog.delta", text: $choice.deltaText)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 90)
                .environment(\.layoutDirection, .leftToRight)
            Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            if canRemove {
                Button(role: .destructive, action: remove) {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("catalog.removeChoice"))
            }
        }
    }
}

enum ProductFormCopy {
    static func issue(_ issue: ProductFormIssue) -> LocalizedStringResource {
        switch issue {
        case .nameRequired: "catalog.issue.name"
        case .nameTooLong, .textTooLong: "catalog.issue.tooLong"
        case .priceInvalid: "catalog.issue.price"
        case .dailyStockInvalid: "catalog.issue.dailyStock"
        case .maxPerOrderInvalid: "catalog.issue.maxPerOrder"
        case .leadInvalid: "catalog.issue.lead"
        case .weekdaysEmpty: "catalog.issue.weekdays"
        case .rangesInvalid: "catalog.issue.ranges"
        case .optionNameMissing: "catalog.issue.groupName"
        case .optionChoicesMissing, .tooManyOptions: "catalog.issue.choices"
        case .choiceNameMissing: "catalog.issue.choiceName"
        case .choiceDeltaInvalid: "catalog.issue.delta"
        }
    }
}
