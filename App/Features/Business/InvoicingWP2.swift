import EponaKit
import SwiftUI

// Invoicing beyond the list (web `components/invoicing`): a manual document ("מסמך חדש"), a
// credit note for an issued document, and the settings: the business on documents, automatic
// issuing, and the invoicing provider. Provider credentials are write-only, as on the web: typed
// into empty fields, sent once, cleared, never shown again (only "connected" and the API's hint).

enum InvoicingCopy {
    static func method(_ m: InvoicePaymentMethod) -> LocalizedStringResource {
        switch m {
        case .cash: "invoices.method.cash"
        case .card: "invoices.method.card"
        case .bit: "invoices.method.bit"
        case .transfer, .unknown: "invoices.method.transfer"
        case .online: "invoices.method.online"
        case .cheque: "invoices.method.cheque"
        }
    }

    static func kind(_ k: BusinessKind) -> LocalizedStringResource {
        switch k {
        case .exempt: "invoices.settings.kind.exempt"
        case .licensed, .unknown: "invoices.settings.kind.licensed"
        case .company: "invoices.settings.kind.company"
        }
    }

    static func kindHint(_ k: BusinessKind) -> LocalizedStringResource {
        switch k {
        case .exempt: "invoices.settings.kindHint.exempt"
        default: "invoices.settings.kindHint.vat"
        }
    }

    static func auto(_ m: InvoiceAutoMode) -> LocalizedStringResource {
        switch m {
        case .off, .unknown: "invoices.settings.auto.off"
        case .perSale: "invoices.settings.auto.perSale"
        case .dailySummary: "invoices.settings.auto.dailySummary"
        }
    }

    static func provider(_ p: InvoiceProvider) -> LocalizedStringResource {
        switch p {
        case .demo, .unknown: "invoices.settings.provider.demo"
        case .morning: "invoices.settings.provider.morning"
        case .icount: "invoices.settings.provider.icount"
        }
    }
}

// MARK: a manual document

/// "מסמך חדש": type, payment method, customer, lines, a note; issued at once.
struct ManualDocumentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: InvoicesModel
    @State private var docType: InvoiceDocType = .invoiceReceipt
    @State private var method: InvoicePaymentMethod = .transfer
    @State private var customer = ""
    @State private var vatId = ""
    @State private var email = ""
    @State private var remarks = ""
    @State private var lines: [DraftLine] = [DraftLine()]
    @State private var customerMissing = false
    @State private var linesMissing = false
    @State private var saving = false

    private var types: [InvoiceDocType] { InvoiceDocRules.manualTypes(model.allowed) }
    private var total: Int { lines.reduce(0) { $0 + $1.totalAgorot } }

    var body: some View {
        Form {
            Section {
                if !types.isEmpty {
                    Picker("invoices.manual.type", selection: $docType) {
                        ForEach(types, id: \.self) { t in Text(InvoiceCopy.type(t)).tag(t) }
                    }
                }
                Picker("invoices.manual.method", selection: $method) {
                    ForEach(InvoicePaymentMethod.offered, id: \.self) { m in Text(InvoicingCopy.method(m)).tag(m) }
                }
            } footer: {
                Text("invoices.manual.body")
            }
            Section {
                TextField("invoices.manual.customer", text: $customer)
                if customerMissing {
                    Text("invoices.manual.errorCustomer").font(.caption).foregroundStyle(BrandColor.danger)
                }
                TextField("invoices.manual.vatId", text: Binding(get: { vatId }, set: { vatId = QuoteBuilderRules.vatId($0) }))
                    .keyboardType(.numberPad)
                    .ltrInput(.leading)
                TextField("invoices.manual.email", text: $email)
                    .keyboardType(.emailAddress)
                    .ltrInput(.leading)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("invoices.manual.vatIdHint")
            }
            Section {
                ForEach($lines) { $line in
                    VStack(alignment: .leading, spacing: Space.s2) {
                        TextField("invoices.manual.description", text: $line.description)
                        HStack(spacing: Space.s3) {
                            TextField("invoices.manual.qty", text: Binding(
                                get: { line.quantity }, set: { line.quantity = QuoteBuilderRules.digits($0, max: 6) }))
                                .keyboardType(.numberPad)
                                .ltrInput(.leading)
                                .frame(maxWidth: 70)
                            TextField("invoices.manual.price", text: $line.price).keyboardType(.decimalPad)
                                .ltrInput(.leading)
                            Spacer(minLength: Space.s2)
                            Text(fmt.money(line.totalAgorot)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                .onDelete { offsets in
                    if lines.count > 1 { lines.remove(atOffsets: offsets) }
                }
                Button { lines.append(DraftLine()) } label: { IconLabel(title: "invoices.manual.addLine", symbol: "plus") }
                HStack {
                    Text("invoices.manual.total").font(.headline)
                    Spacer()
                    Text(fmt.money(total, always: true)).font(.headline).monospacedDigit()
                }
            } header: {
                Text("invoices.manual.lines")
            } footer: {
                if linesMissing { Text("invoices.manual.errorLines").foregroundStyle(BrandColor.danger) }
            }
            Section {
                TextField("invoices.manual.remarks", text: $remarks, axis: .vertical).lineLimit(1...4)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .siteGround()
        .navigationTitle(Text("invoices.manual.title"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await issue() }
                } label: {
                    if saving { ProgressView() } else { Text("invoices.manual.issue") }
                }
                .disabled(saving)
            }
        }
        .onAppear { if let first = types.first, !types.contains(docType) { docType = first } }
    }

    private func issue() async {
        let good = lines.compactMap { $0.documentLine }
        customerMissing = customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        linesMissing = good.isEmpty
        guard !customerMissing, !linesMissing else { return }
        var body = ManualDocumentIn(customerName: String(customer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)), lines: good)
        body.docType = types.contains(docType) ? docType : types.first
        body.paymentMethod = method
        body.customerVatId = MoneyInput.clean(vatId)
        body.customerEmail = MoneyInput.clean(email)
        body.remarks = MoneyInput.clean(remarks)
        saving = true
        let out = await model.create(body)
        saving = false
        if out != nil { dismiss() }
    }
}

// MARK: a credit note

/// "הפקת זיכוי": confirms with an optional reason; it cancels the document in the books.
struct CreditNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: InvoicesModel
    let doc: InvoiceDocumentOut
    @State private var reason = ""
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                Text("invoices.credit.confirm \(String(localized: InvoiceCopy.type(doc.docType))) \(doc.number ?? "")")
                TextField("invoices.credit.reason", text: $reason)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .siteGround()
        .navigationTitle(Text("invoices.credit.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .destructive) {
                    Task {
                        saving = true
                        let ok = await model.credit(doc, reason: String(reason.prefix(300)))
                        saving = false
                        if ok { dismiss() }
                    }
                } label: {
                    if saving { ProgressView() } else { Text("invoices.credit.issue") }
                }
                .disabled(saving)
            }
        }
    }
}

// MARK: settings

/// Business details, automatic issuing, the provider (connect / test / disconnect) and the
/// legal values in force today.
struct InvoicingSettingsScreen: View {
    @Environment(AppModel.self) private var app
    let invoices: InvoicesModel
    @State private var model: InvoicingSettingsModel?

    var body: some View {
        Group {
            if let model {
                InvoicingSettingsView(model: model, invoices: invoices)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text("invoices.settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil {
                let m = InvoicingSettingsModel(api: app.api)
                model = m
                await m.load()
            }
        }
    }
}

struct InvoicingSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: InvoicingSettingsModel
    let invoices: InvoicesModel
    @State private var disconnecting = false

    private var canManage: Bool {
        let caps = app.session.capabilities
        return caps.isOwner || caps.permissions.contains("payments:manage")
    }

    var body: some View {
        Form {
            if let notice = model.notice {
                NoticeBannerText(text: Text(Self.notice(notice)))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        model.notice = nil
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if let s = model.settings {
                InvoicingBusinessSection(model: model)
                    .disabled(!canManage)
                InvoicingProviderSection(model: model, settings: s, canManage: canManage) { disconnecting = true }
                rules(s.rules)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .overlay {
            if model.settings == nil && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canManage && model.settings != nil {
                SettingsSaveBar(busy: model.busy == .save, enabled: model.dirty && model.busy == nil) {
                    Task { if let out = await model.save() { invoices.adopt(out) } }
                }
            }
        }
        .confirmationDialog(Text("invoices.settings.disconnectTitle"), isPresented: $disconnecting, titleVisibility: .visible) {
            Button("invoices.settings.disconnect", role: .destructive) { Task { await model.disconnect() } }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("invoices.settings.disconnectBody")
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new != nil }
        .refreshable { await model.load() }
    }

    static func notice(_ n: InvoicingSettingsModel.Busy) -> LocalizedStringResource {
        switch n {
        case .save: "invoices.settings.saved"
        case .connect: "invoices.settings.connectedNotice"
        case .disconnect: "invoices.settings.disconnected"
        case .test: "invoices.settings.testOk"
        }
    }

    private func rules(_ r: InvoicingRulesOut) -> some View {
        Section {
            Label {
                Text("invoices.settings.vat \(percent(r.vatRateBps))")
            } icon: {
                BrandIcon("checkmark.shield").foregroundStyle(BrandColor.meadow)
            }
            if let threshold = r.allocationThresholdAgorot {
                Label {
                    Text("invoices.settings.threshold \(fmt.money(threshold))")
                } icon: {
                    BrandIcon("checkmark.shield").foregroundStyle(BrandColor.meadow)
                }
            }
            if let on = r.nextThresholdOn, let amount = r.nextThresholdAgorot {
                Text("invoices.settings.nextThreshold \(fmt.day(on)) \(fmt.money(amount))")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("invoices.settings.rules")
        } footer: {
            Text("invoices.settings.verify")
        }
    }

    private func percent(_ bps: Int) -> String {
        let whole = bps / 100
        let rest = bps % 100
        let text = rest == 0 ? String(whole) : String(format: "%d.%02d", whole, rest)
        return Bidi.ltr(text + "%")
    }
}

/// The business on documents and automatic issuing.
private struct InvoicingBusinessSection: View {
    @Bindable var model: InvoicingSettingsModel

    var body: some View {
        Section {
            Picker("invoices.settings.kind", selection: $model.businessKind) {
                ForEach([BusinessKind.exempt, .licensed, .company], id: \.self) { k in
                    Text(InvoicingCopy.kind(k)).tag(k)
                }
            }
            Text(InvoicingCopy.kindHint(model.businessKind)).font(.caption).foregroundStyle(BrandColor.inkMuted)
            TextField("invoices.settings.legalName", text: $model.legalName)
            TextField("invoices.settings.vatId", text: Binding(
                get: { model.vatId }, set: { model.vatId = QuoteBuilderRules.vatId($0) }))
                .keyboardType(.numberPad)
                .ltrInput(.leading)
            TextField("invoices.settings.address", text: $model.address)
            TextField("invoices.settings.phone", text: $model.phone).keyboardType(.phonePad)
                .ltrInput(.leading)
            TextField("invoices.settings.email", text: $model.email)
                .keyboardType(.emailAddress)
                .ltrInput(.leading)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("invoices.settings.footer", text: $model.footer)
        } header: {
            Text("invoices.settings.business")
        }
        Section {
            Picker("invoices.settings.autoTitle", selection: $model.autoMode) {
                ForEach([InvoiceAutoMode.off, .perSale, .dailySummary], id: \.self) { m in
                    Text(InvoicingCopy.auto(m)).tag(m)
                }
            }
            Toggle("invoices.settings.pricesIncludeVat", isOn: $model.pricesIncludeVat)
                .disabled(model.businessKind == .exempt)
            Toggle(isOn: $model.sendToCustomer) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("invoices.settings.sendToCustomer")
                    Text("invoices.settings.sendHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        } footer: {
            Text("invoices.settings.autoHint")
        }
    }
}

/// The invoicing provider: state, write-only credentials, test, disconnect.
private struct InvoicingProviderSection: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: InvoicingSettingsModel
    let settings: InvoicingSettingsOut
    let canManage: Bool
    let disconnect: () -> Void

    var body: some View {
        Section {
            HStack(spacing: Space.s2) {
                if settings.connected {
                    ToneBadge(text: Text("invoices.settings.connected \(String(localized: InvoicingCopy.provider(settings.provider)))"), tone: .success)
                } else {
                    ToneBadge(text: Text("invoices.settings.demoMode"), tone: .warning)
                }
                Spacer()
                if let hint = settings.credentialsHint, settings.connected {
                    Text(verbatim: Bidi.ltr(hint)).font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
            if !settings.connected {
                Text("invoices.settings.demoBody").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if canManage { credentials }
            testLine
        } header: {
            Text("invoices.settings.providerTitle")
        } footer: {
            Text("invoices.settings.providerBody")
        }
    }

    @ViewBuilder
    private var credentials: some View {
        Picker("invoices.settings.choose", selection: $model.provider) {
            Text(InvoicingCopy.provider(.morning)).tag(InvoiceProvider.morning)
            Text(InvoicingCopy.provider(.icount)).tag(InvoiceProvider.icount)
        }
        SecureField(model.provider == .icount ? LocalizedStringKey("invoices.settings.keyIcount") : LocalizedStringKey("invoices.settings.key"), text: $model.key)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.oneTimeCode)
        if model.needsSecret {
            SecureField("invoices.settings.secret", text: $model.secret)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
            Toggle("invoices.settings.sandbox", isOn: $model.sandbox)
        }
        Text("invoices.settings.keyHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
        HStack(spacing: Space.s2) {
            Button {
                Task { await model.connect() }
            } label: {
                HStack(spacing: Space.s1) {
                    if model.busy == .connect { ProgressView().controlSize(.small) }
                    Text("invoices.settings.connect")
                }
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canConnect)
            Button {
                Task { await model.runTest() }
            } label: {
                HStack(spacing: Space.s1) {
                    if model.busy == .test { ProgressView().controlSize(.small) }
                    Text("invoices.settings.test")
                }
            }
            .buttonStyle(.brandSecondary)
            .disabled(model.busy != nil)
            if settings.connected {
                Button("invoices.settings.disconnect", role: .destructive, action: disconnect)
                    .buttonStyle(.brandSecondary)
                    .disabled(model.busy != nil)
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private var testLine: some View {
        if let test = model.test {
            testText(ok: test.ok, message: test.message)
        } else if let at = settings.lastTestAt {
            HStack(spacing: Space.s1) {
                Text("invoices.settings.lastTest \(fmt.dateTime(at))")
                Text(verbatim: "·")
                testText(ok: settings.lastTestOk ?? false, message: settings.lastTestMessage ?? "")
            }
            .font(.caption)
            .foregroundStyle(BrandColor.inkMuted)
        }
    }

    private func testText(ok: Bool, message: String) -> some View {
        Group {
            if ok {
                Label("invoices.settings.testOk", icon: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
            } else {
                Label {
                    Text("invoices.settings.testFailed \(message)")
                } icon: {
                    Image(systemName: "xmark.octagon.fill")
                }
                .foregroundStyle(BrandColor.danger)
            }
        }
        .font(.caption)
    }
}
