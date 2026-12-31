import EponaKit
import SwiftUI

// The quote builder (web `components/quotes/QuoteBuilder.tsx`): a new quote or an edit of one,
// with the event, the customer (repeat customer lookup), lines from the catalog or free, fees,
// deposit, validity, terms, photos, templates and "describe the event" (AI, catalog items only).
// Plus the coming events (`/v1/quotes/fulfilments`) and the quote's documents.

// MARK: dates and times on the business clock

enum WP2Time {
    /// A business day as the date picker's value (noon, so no zone shift moves the day).
    static func date(_ day: LocalDate) -> Date { JerusalemTime.start(of: day).addingTimeInterval(12 * 3600) }

    static func day(_ date: Date) -> LocalDate { JerusalemTime.day(of: date) }

    /// An optional day: on/off plus the picker's value.
    static func binding(_ value: Binding<LocalDate?>) -> Binding<Date> {
        Binding(
            get: { date(value.wrappedValue ?? JerusalemTime.today()) },
            set: { value.wrappedValue = day($0) })
    }

    static func isSet(_ value: Binding<LocalDate?>, fallback: LocalDate) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? (value.wrappedValue ?? fallback) : nil })
    }

    /// "HH:mm" on the Jerusalem clock as the time picker's value.
    static func time(_ value: Binding<String?>) -> Binding<Date> {
        Binding(
            get: {
                let start = JerusalemTime.start(of: JerusalemTime.today())
                guard let t = QuoteBuilderRules.parseTime(value.wrappedValue) else { return start.addingTimeInterval(10 * 3600) }
                return start.addingTimeInterval(TimeInterval(t.hour * 3600 + t.minute * 60))
            },
            set: { value.wrappedValue = JerusalemTime.clock($0) })
    }

    static func timeSet(_ value: Binding<String?>) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? (value.wrappedValue ?? "10:00") : nil })
    }
}

// MARK: the builder

/// Hosts the builder in a sheet with its own model; `saved` gets the server's quote.
struct QuoteBuilderSheet: View {
    @Environment(AppModel.self) private var app
    let quote: QuoteOut?
    let saved: (QuoteOut) -> Void
    @State private var model: QuoteBuilderModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    QuoteBuilderView(model: model, saved: saved)
                } else {
                    ProgressView()
                }
            }
        }
        .task {
            if model == nil {
                let m = QuoteBuilderModel(api: app.api, quote: quote)
                model = m
                await m.load()
            }
        }
    }
}

struct QuoteBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: QuoteBuilderModel
    let saved: (QuoteOut) -> Void
    @State private var sheet: BuilderSheet?
    @State private var templateName: String?
    @State private var draftNotice: Int?

    enum BuilderSheet: String, Identifiable {
        case customers, catalog, describe, templates, photo
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            if let problem = model.problem {
                ProblemBanner(error: problem)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if let count = draftNotice {
                NoticeBannerText(text: Text("quotes.builder.draftAdded \(count)"))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task(id: count) {
                        try? await Task.sleep(for: .seconds(4))
                        draftNotice = nil
                    }
            }
            if model.isNew && !model.templates.isEmpty { templateSection }
            QuoteEventSection(model: model)
            customerSection
            itemsSection
            QuoteFeesSection(model: model)
            QuotePhotosSection(model: model) { sheet = .photo }
            Section("quotes.builder.terms") {
                TextField("quotes.builder.terms", text: $model.terms, axis: .vertical).lineLimit(3...8)
            }
            QuoteTotalsSection(model: model)
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(model.isNew ? Text("quotes.builder.newTitle") : Text("quotes.builder.editTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.busy == .save)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.editable {
                SettingsSaveBar(busy: model.busy == .save, enabled: model.busy == nil, title: "quotes.builder.save") {
                    Task {
                        if let out = await model.save() {
                            saved(out)
                            dismiss()
                        }
                    }
                }
            }
        }
        .sheet(item: $sheet) { which in sheetContent(which) }
        .alert(Text("quotes.builder.saveTemplate"), isPresented: Binding(get: { templateName != nil }, set: { if !$0 { templateName = nil } })) {
            TextField("quotes.builder.templateName", text: Binding(get: { templateName ?? "" }, set: { templateName = $0 }))
            Button("action.save") {
                let name = templateName ?? ""
                Task { await model.saveTemplate(name: name) }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: draftNotice) { _, new in new != nil }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("action.cancel") { dismiss() }
        }
        if model.editable {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { sheet = .describe } label: { IconLabel(title: "quotes.builder.describe", symbol: "sparkles") }
                    Button { templateName = model.title } label: { IconLabel(title: "quotes.builder.saveTemplate", symbol: "square.on.square") }
                    if !model.templates.isEmpty {
                        Button { sheet = .templates } label: { IconLabel(title: "quotes.builder.templates", symbol: "list.bullet.rectangle") }
                    }
                } label: {
                    BrandIcon("ellipsis.circle")
                }
                .accessibilityLabel(Text("quotes.builder.more"))
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ which: BuilderSheet) -> some View {
        switch which {
        case .customers:
            NavigationStack { QuoteCustomerSearch(model: model) { sheet = nil } }
        case .catalog:
            NavigationStack { QuoteCatalogPicker(model: model) { sheet = nil } }
        case .describe:
            NavigationStack {
                QuoteDescribeSheet(model: model) { count in
                    sheet = nil
                    if count > 0 { draftNotice = count }
                }
            }
            .presentationDetents([.medium, .large])
        case .templates:
            NavigationStack { QuoteTemplatesSheet(model: model) { sheet = nil } }
        case .photo:
            CameraCapture(source: .photoLibrary) { photo in
                sheet = nil
                if let photo { Task { await model.addPhoto(photo.jpeg) } }
            }
            .ignoresSafeArea()
        }
    }

    private var templateSection: some View {
        Section {
            Picker("quotes.builder.fromTemplate", selection: $model.templateId) {
                Text("quotes.builder.noTemplate").tag(UUID?.none)
                ForEach(model.templates) { t in
                    Text(verbatim: t.name + " · " + fmt.money(t.totalAgorot)).tag(UUID?.some(t.id))
                }
            }
        } footer: {
            if model.templateId != nil { Text("quotes.builder.templateHint") }
        }
    }

    private var customerSection: some View {
        Section("quotes.builder.customer") {
            Button { sheet = .customers } label: {
                IconLabel(title: "quotes.builder.repeat", symbol: "person.crop.circle.badge.clock")
            }
            TextField("quotes.builder.contactName", text: $model.contactName)
                .textContentType(.name)
            TextField("quotes.builder.phone", text: $model.contactPhone)
                .keyboardType(.phonePad)
                .ltrInput(.leading)
                .textContentType(.telephoneNumber)
            TextField("quotes.builder.email", text: $model.contactEmail)
                .keyboardType(.emailAddress)
                .ltrInput(.leading)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("quotes.builder.company", text: $model.companyName)
            TextField("quotes.builder.companyVatId", text: Binding(
                get: { model.companyVatId }, set: { model.companyVatId = QuoteBuilderRules.vatId($0) }))
                .keyboardType(.numberPad)
                .ltrInput(.leading)
        }
    }

    private var itemsSection: some View {
        Section {
            if !model.products.isEmpty {
                Button { sheet = .catalog } label: { IconLabel(title: "quotes.builder.fromCatalog", symbol: "square.grid.2x2") }
            }
            ForEach($model.lines) { $line in
                QuoteLineEditor(line: $line)
            }
            .onDelete { model.removeLines(at: $0) }
            .onMove { model.moveLines(from: $0, to: $1) }
            Button { model.addLine() } label: { IconLabel(title: "quotes.builder.customLine", symbol: "plus") }
        } header: {
            Text("quotes.builder.items")
        } footer: {
            if model.linesMissing {
                Text("quotes.builder.errorLines").foregroundStyle(BrandColor.danger)
            }
        }
    }
}

/// The event: title, type, venue, date and time, the note to the customer.
private struct QuoteEventSection: View {
    @Bindable var model: QuoteBuilderModel

    var body: some View {
        Section {
            TextField("quotes.builder.titleField", text: $model.title)
                .onChange(of: model.title) { _, v in if !v.isEmpty { model.titleMissing = false } }
            if model.titleMissing {
                Text("quotes.builder.errorTitle").font(.caption).foregroundStyle(BrandColor.danger)
            }
            Picker("quotes.builder.eventType", selection: $model.eventType) {
                ForEach([EventType.wedding, .barMitzvah, .conference, .office, .hotel, .`private`, .other], id: \.self) { e in
                    Text(QuoteCopy.event(e)).tag(e)
                }
            }
            TextField("quotes.builder.venue", text: $model.venue)
            Toggle("quotes.builder.hasDate", isOn: WP2Time.isSet($model.eventDate, fallback: JerusalemTime.today()))
            if model.eventDate != nil {
                DatePicker("quotes.builder.date", selection: WP2Time.binding($model.eventDate), displayedComponents: .date)
                    .environment(\.timeZone, JerusalemTime.zone)
            }
            Toggle("quotes.builder.hasTime", isOn: WP2Time.timeSet($model.eventTime))
            if model.eventTime != nil {
                DatePicker("quotes.builder.time", selection: WP2Time.time($model.eventTime), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, JerusalemTime.zone)
            }
            TextField("quotes.builder.intro", text: $model.intro, axis: .vertical).lineLimit(2...6)
        } header: {
            Text("quotes.builder.event")
        } footer: {
            Text("quotes.builder.introHint")
        }
    }
}

/// One line: description, details, quantity, unit price and its total.
private struct QuoteLineEditor: View {
    @Environment(\.fmt) private var fmt
    @Binding var line: DraftLine

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            TextField("quotes.builder.description", text: $line.description)
                .font(.body.weight(.semibold))
            TextField("quotes.builder.details", text: $line.details)
                .font(.subheadline)
            HStack(spacing: Space.s3) {
                TextField("quotes.builder.qty", text: Binding(
                    get: { line.quantity }, set: { line.quantity = QuoteBuilderRules.digits($0, max: 6) }))
                    .keyboardType(.numberPad)
                    .ltrInput(.leading)
                    .frame(maxWidth: 70)
                    .monospacedDigit()
                TextField("quotes.builder.unitPrice", text: $line.price)
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                    .monospacedDigit()
                Spacer(minLength: Space.s2)
                Text(fmt.money(line.totalAgorot)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s1)
    }
}

/// Delivery, setup, discount, deposit, validity and VAT.
private struct QuoteFeesSection: View {
    @Bindable var model: QuoteBuilderModel

    var body: some View {
        Section("quotes.builder.fees") {
            amountField("quotes.builder.delivery", text: $model.delivery)
            amountField("quotes.builder.setup", text: $model.setup)
            amountField("quotes.builder.discount", text: $model.discount)
            LabeledContent("quotes.builder.deposit") {
                TextField("30", text: Binding(
                    get: { model.depositPct }, set: { model.depositPct = QuoteBuilderRules.digits($0, max: 3) }))
                    .keyboardType(.numberPad)
                    .ltrInput(.trailing)
                    .monospacedDigit()
            }
            Toggle("quotes.builder.hasValidUntil", isOn: WP2Time.isSet($model.validUntil, fallback: JerusalemTime.adding(days: 14, to: JerusalemTime.today())))
            if model.validUntil != nil {
                DatePicker("quotes.builder.validUntil", selection: WP2Time.binding($model.validUntil), displayedComponents: .date)
                    .environment(\.timeZone, JerusalemTime.zone)
            }
            Toggle("quotes.builder.pricesIncludeVat", isOn: $model.inclusive)
                .disabled(model.rateBps == 0)
        }
    }

    private func amountField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField("₪", text: text)
                .keyboardType(.decimalPad)
                .ltrInput(.trailing)
                .monospacedDigit()
        }
    }
}

/// Inspiration photos (up to six): the saved ones, a remove button each, and "add".
private struct QuotePhotosSection: View {
    @Bindable var model: QuoteBuilderModel
    let add: () -> Void

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s2) {
                    ForEach(model.photos) { photo in thumb(photo) }
                    if model.busy == .photo {
                        ProgressView().frame(width: 72, height: 72)
                    }
                    if model.canAddPhoto {
                        Button(action: add) {
                            VStack(spacing: Space.s1) {
                                BrandIcon("photo.on.rectangle").font(.title3)
                                Text("quotes.builder.addPhoto").font(.caption2)
                            }
                            .frame(width: 72, height: 72)
                            .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, Space.s1)
            }
        } header: {
            Text("quotes.builder.photos")
        }
    }

    private func thumb(_ photo: QuotePhotoOut) -> some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.meadowSoft)
                if let url = photo.url {
                    SignedThumb(path: url, size: 72, circle: false)
                } else {
                    BrandIcon("hourglass").foregroundStyle(BrandColor.inkMuted)
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(.rect(cornerRadius: Radius.md))
            Button { model.removePhoto(photo) } label: {
                BrandIcon("xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, BrandColor.ink.opacity(0.7))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("quotes.builder.removePhoto"))
        }
    }
}

/// The live summary: items, fees, discount, before VAT, VAT, total and the deposit.
private struct QuoteTotalsSection: View {
    @Environment(\.fmt) private var fmt
    let model: QuoteBuilderModel

    var body: some View {
        let totals = model.totals
        let input = model.body
        Section("quotes.builder.totals") {
            row("quotes.builder.subtotal", fmt.money(totals.lines))
            if let d = input.deliveryFeeAgorot, d > 0 { row("quotes.builder.delivery", fmt.money(d)) }
            if let s = input.setupFeeAgorot, s > 0 { row("quotes.builder.setup", fmt.money(s)) }
            if let x = input.discountAgorot, x > 0 { row("quotes.builder.discount", fmt.signedMoney(-x)) }
            if model.rateBps > 0 {
                row("quotes.builder.net", fmt.money(totals.net))
                row("quotes.builder.vat", fmt.money(totals.vat))
            }
            HStack {
                Text("quotes.builder.total").font(.headline)
                Spacer()
                Text(fmt.money(totals.total, always: true)).font(.headline).monospacedDigit()
            }
            row("quotes.builder.depositAmount", fmt.money(totals.deposit))
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(BrandColor.inkMuted)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.subheadline)
    }
}

// MARK: the builder's sheets

/// "לקוח חוזר": customers from earlier quotes, searched as you type.
private struct QuoteCustomerSearch: View {
    let model: QuoteBuilderModel
    let done: () -> Void
    @State private var query = ""
    @State private var results: [QuoteCustomerOut]?

    var body: some View {
        List {
            if let results {
                if results.isEmpty {
                    EmptyState(title: "quotes.builder.noCustomers", message: "quotes.builder.repeatHint", symbol: "person.crop.circle.badge.questionmark")
                        .listRowBackground(Color.clear)
                }
                ForEach(Array(results.enumerated()), id: \.offset) { _, c in
                    Button {
                        model.pick(c)
                        done()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.companyName ?? c.contactName).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                            HStack(spacing: Space.s2) {
                                if c.companyName != nil { Text(c.contactName) }
                                Text("quotes.builder.customerQuotes \(c.quotes)")
                            }
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .siteGround()
        .searchable(text: $query, prompt: Text("quotes.builder.repeat"))
        .navigationTitle(Text("quotes.builder.repeat"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { done() } }
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            results = await model.customers(query)
        }
    }
}

/// "הוספה מהקטלוג": the shop's products with their price; a tap adds a line.
private struct QuoteCatalogPicker: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.locale) private var locale
    let model: QuoteBuilderModel
    let done: () -> Void
    @State private var query = ""

    private var code: String { locale.language.languageCode?.identifier ?? "he" }

    private var visible: [WP2CatalogProduct] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return model.products }
        return model.products.filter { $0.nameHe.localizedCaseInsensitiveContains(q) || ($0.nameEn ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List(visible) { p in
            Button {
                model.add(p, locale: code)
                done()
            } label: {
                HStack {
                    Text(p.name(locale: code)).foregroundStyle(BrandColor.ink)
                    Spacer()
                    Text(fmt.money(p.priceAgorot)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .siteGround()
        .overlay {
            if visible.isEmpty {
                EmptyState(title: "quotes.builder.noProducts", message: "quotes.builder.catalogSearch", symbol: "magnifyingglass")
            }
        }
        .searchable(text: $query, prompt: Text("quotes.builder.catalogSearch"))
        .navigationTitle(Text("quotes.builder.fromCatalog"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { done() } }
        }
    }
}

/// "תארו את האירוע": a few words (and an optional budget) → catalog lines with catalog prices.
private struct QuoteDescribeSheet: View {
    let model: QuoteBuilderModel
    let added: (Int) -> Void
    @State private var text = ""
    @State private var budget = ""

    var body: some View {
        Form {
            Section {
                TextField("quotes.builder.describePlaceholder", text: $text, axis: .vertical).lineLimit(3...8)
                TextField("quotes.builder.budget", text: $budget).keyboardType(.decimalPad)
                    .ltrInput(.leading)
            } header: {
                Text("quotes.builder.describeField")
            } footer: {
                Text("quotes.builder.describeBody")
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .siteGround()
        .navigationTitle(Text("quotes.builder.describeTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { added(0) } }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        if let count = await model.draft(description: text, budget: budget) { added(count) }
                    }
                } label: {
                    if model.busy == .draft { ProgressView() } else { Text("quotes.builder.draft") }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 5 || model.busy != nil)
            }
        }
    }
}

/// The business's templates: pick one for a new quote, delete with a swipe.
private struct QuoteTemplatesSheet: View {
    @Environment(\.fmt) private var fmt
    let model: QuoteBuilderModel
    let done: () -> Void
    @State private var deleting: QuoteTemplateOut?

    var body: some View {
        List {
            ForEach(model.templates) { t in
                Button {
                    if model.isNew { model.templateId = t.id }
                    done()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).foregroundStyle(BrandColor.ink)
                            Text(QuoteCopy.event(t.eventType)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer()
                        Text(fmt.money(t.totalAgorot)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                        if model.templateId == t.id { BrandIcon("checkmark").foregroundStyle(BrandColor.meadow) }
                    }
                }
                .disabled(!model.isNew)
                .swipeActions {
                    Button(role: .destructive) { deleting = t } label: { IconLabel(title: "quotes.builder.deleteTemplate", symbol: "trash") }
                }
            }
        }
        .siteGround()
        .overlay {
            if model.templates.isEmpty {
                EmptyState(title: "quotes.builder.noTemplates", message: "quotes.builder.saveTemplate", symbol: "square.on.square")
            }
        }
        .navigationTitle(Text("quotes.builder.templates"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("action.done") { done() } }
        }
        .confirmationDialog(
            Text("quotes.builder.deleteTemplateTitle"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { t in
            Button("quotes.builder.deleteTemplate", role: .destructive) { Task { await model.deleteTemplate(t) } }
            Button("action.cancel", role: .cancel) {}
        } message: { t in
            Text(verbatim: t.name)
        }
    }
}

// MARK: the board's coming events and the detail's extra actions

/// The next accepted events (`/v1/quotes/fulfilments`), soonest first, each opening its quote.
struct QuoteUpcomingSection: View {
    @Environment(\.fmt) private var fmt
    let fulfilments: [QuoteFulfilmentOut]

    var body: some View {
        Section("quotes.upcoming.title") {
            if fulfilments.isEmpty {
                Text("quotes.upcoming.none").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(fulfilments.prefix(5)) { f in
                NavigationLink(value: QuoteRoute(id: f.quoteId)) { row(f) }
            }
            if fulfilments.count > 5 {
                NavigationLink {
                    QuoteFulfilmentsList(fulfilments: fulfilments)
                } label: {
                    Text("quotes.upcoming.all \(fulfilments.count)")
                }
            }
        }
    }

    private func row(_ f: QuoteFulfilmentOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(spacing: 0) {
                Text(f.day.map { fmt.day($0) } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit()
                if let t = f.time { Text(verbatim: Bidi.ltr(t)).font(.caption2).monospacedDigit().foregroundStyle(BrandColor.inkMuted) }
            }
            .frame(minWidth: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.body.weight(.semibold)).lineLimit(1)
                if let v = f.venue { Text(v).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(1) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every coming event with its items.
private struct QuoteFulfilmentsList: View {
    @Environment(\.fmt) private var fmt
    let fulfilments: [QuoteFulfilmentOut]

    var body: some View {
        List(fulfilments) { f in
            NavigationLink(value: QuoteRoute(id: f.quoteId)) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    HStack {
                        Text(f.title).font(.body.weight(.semibold))
                        Spacer()
                        Text(verbatim: "#\(f.quoteNumber)").monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                    HStack(spacing: Space.s2) {
                        if let d = f.day { Text(fmt.day(d)).monospacedDigit() }
                        if let t = f.time { Text(verbatim: Bidi.ltr(t)).monospacedDigit() }
                        if let v = f.venue { Text(v) }
                    }
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                    ForEach(Array(f.items.enumerated()), id: \.offset) { _, item in
                        if let name = item["description"]?.string {
                            Text(verbatim: "• " + name + (item["quantity"]?.int.map { " × \($0)" } ?? "")).font(.caption)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("quotes.upcoming.title"))
    }
}

/// The detail's "documents" and "edit / duplicate / delete" parts, under the board's moves.
struct QuoteDocumentsSection: View {
    let model: QuotesModel
    let quote: QuoteOut
    let canManage: Bool
    let changed: (QuoteOut) -> Void

    var body: some View {
        let deposit = canManage && QuoteBuilderRules.canInvoiceDeposit(quote)
        let final = canManage && QuoteBuilderRules.canInvoiceFinal(quote)
        let hasDocs = quote.depositDocumentId != nil || quote.finalDocumentId != nil
        if deposit || final || hasDocs {
            Section("quotes.docs.title") {
                if deposit {
                    Button { invoice(.deposit) } label: { IconLabel(title: "quotes.docs.invoiceDeposit", symbol: "doc.badge.plus") }
                        .disabled(model.busy)
                }
                if final {
                    Button { invoice(.final) } label: { IconLabel(title: "quotes.docs.invoiceFinal", symbol: "doc.text.fill") }
                        .disabled(model.busy)
                }
                if let id = quote.depositDocumentId {
                    FilePreviewButton(title: "quotes.docs.depositDocument") { await model.documentPdf(id) }
                }
                if let id = quote.finalDocumentId {
                    FilePreviewButton(title: "quotes.docs.finalDocument") { await model.documentPdf(id) }
                }
            }
        }
    }

    private func invoice(_ kind: QuoteInvoiceKind) {
        Task { if let out = await model.invoice(quote.id, kind: kind) { changed(out) } }
    }
}
