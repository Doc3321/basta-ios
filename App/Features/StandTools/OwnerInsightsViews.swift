import AVFoundation
import EponaKit
import SwiftUI
import UIKit

// Owner insights (the web's `components/owner-insights`): "how much more you can earn today" on
// the control center, the weekly supplier order, the accountant report and the evening voice
// summary. Every number is the server's; every sentence a template.

// MARK: "How much more you can earn today"

/// The transfer suggestions that add revenue (the server's conservative estimate, rounded
/// down), the three biggest with their sentence, "אשר העברה" in one tap through the existing
/// `POST /v1/stall-ops/transfers/batch` (the receiving stand confirms on arrival) and "פרטים"
/// (the transfer sheet, to change the quantities).
struct EarnMoreCard: View {
    @Environment(\.fmt) private var fmt
    let control: ControlOut
    let model: ControlCenterModel
    let canAct: Bool
    let details: (StandTransferSuggestionOut) -> Void
    /// One client uuid per suggestion and product, kept for retries (a replay creates nothing twice).
    @State private var uuids: [String: [UUID: String]] = [:]
    @State private var busy: String?

    private static let shown = 3

    var body: some View {
        let list = EarnMore.earning(control.suggestions)
        if EarnMore.shows(control) {
            Card {
                HStack(alignment: .top, spacing: Space.s3) {
                    BrandIcon("chart.line.uptrend.xyaxis")
                        .font(.sans(19))
                        .foregroundStyle(BrandColor.meadowStrong)
                        .frame(width: 40, height: 40)
                        .background(BrandColor.meadowSoft, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Space.s1) {
                            Text("earn.title").sectionTitle()
                            InfoTip("earn.info")
                        }
                        Text("earn.total \(fmt.money((control.earnMoreShekels ?? 0) * 100))")
                            .font(.display(22, relativeTo: .title2))
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.meadowStrong)
                    }
                }
                ForEach(list.prefix(Self.shown)) { s in
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text(verbatim: EarnMore.sentence(s, locale: AppLocale.current.rawValue))
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Space.s2) {
                            Button("earn.details") { details(s) }
                                .buttonStyle(.brandSecondary)
                                .controlSize(.small)
                            if canAct {
                                Button {
                                    Task { await approve(s) }
                                } label: {
                                    HStack(spacing: Space.s1) {
                                        if busy == EarnMore.key(s) { ProgressView().controlSize(.small) }
                                        Label("earn.approve", icon: "arrow.left.arrow.right")
                                    }
                                }
                                .buttonStyle(.brandPrimary)
                                .controlSize(.small)
                                .disabled(busy != nil)
                            }
                        }
                    }
                    .padding(.vertical, Space.s1)
                }
                if list.count > Self.shown {
                    Text("earn.more \(list.count - Self.shown)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
    }

    private func approve(_ s: StandTransferSuggestionOut) async {
        let key = EarnMore.key(s)
        let ids = uuids[key] ?? TransferAlert.clientUUIDs(s)
        uuids[key] = ids
        busy = key
        defer { busy = nil }
        // The suggested quantities, pending until the receiving stand confirms (never "done").
        if await model.approve(s, clientUUID: ids[s.productId] ?? ClientUUID.make("stx"), clientUUIDs: ids) {
            uuids[key] = nil
        }
    }
}

// MARK: the weekly supplier order

struct SupplierOrderScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { SupplierOrderHost(api: app.api) }
}

private struct SupplierOrderHost: View {
    @State private var model: SupplierOrderModel

    init(api: APIClient) { _model = State(initialValue: SupplierOrderModel(api: api)) }

    var body: some View { SupplierOrderView(model: model) }
}

/// "הזמנה שבועית מהספק": next week's order from the forecast, quantities editable, the
/// supplier's name and phone saved once, and "שלח לספק בוואטסאפ" (a wa.me link built here from
/// the edited list, opened by the owner; Epona sends nothing).
struct SupplierOrderView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    @Bindable var model: SupplierOrderModel
    @State private var copied = false

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            if let order = model.order {
                Section {
                    TextField("supplierOrder.supplierName", text: $model.supplierName)
                        .textContentType(.organizationName)
                    TextField("supplierOrder.supplierPhone", text: $model.supplierPhone)
                        .keyboardType(.phonePad)
                        .ltrInput(.leading)
                        .textContentType(.telephoneNumber)
                    Button {
                        Task { await model.saveSupplier() }
                    } label: {
                        HStack {
                            if model.saving { ProgressView().controlSize(.small) }
                            Text("supplierOrder.saveSupplier")
                        }
                    }
                    .disabled(model.saving)
                    if model.supplierSaved {
                        NoticeBanner(text: "supplierOrder.supplierSaved")
                            .task {
                                try? await Task.sleep(for: .seconds(3))
                                model.supplierSaved = false
                            }
                    }
                } header: {
                    Text("supplierOrder.subtitle \(SupplierOrderText.weekRange(order.start, order.end))")
                        .textCase(nil)
                }

                if order.lines.isEmpty {
                    Section { Text("supplierOrder.empty").foregroundStyle(BrandColor.inkMuted) }
                } else {
                    Section {
                        ForEach(order.lines) { line in
                            lineRow(line)
                        }
                        LabeledContent("supplierOrder.totalLabel") {
                            Text(verbatim: "\(model.totalUnits) \(order.unit(locale: locale))")
                                .font(.headline)
                                .monospacedDigit()
                        }
                    } header: {
                        HStack {
                            Text("supplierOrder.lines")
                            Spacer()
                            Text(confidence(order.confidence)).textCase(nil)
                        }
                    }
                }

                let text = message(order)
                Section {
                    Text(verbatim: text)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let url = SupplierOrderText.whatsAppURL(phone: order.supplier.phone, text: text) {
                        Button {
                            openURL(url)
                        } label: {
                            Label("supplierOrder.send", icon: "paperplane.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.brandPrimary)
                    } else {
                        Text("supplierOrder.noPhone").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    Button {
                        UIPasteboard.general.string = Bidi.strip(text)
                        copied = true
                    } label: {
                        Label(copied ? LocalizedStringKey("supplierOrder.copied") : LocalizedStringKey("supplierOrder.copy"),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    ShareLink(item: text) {
                        Label("supplierOrder.share", icon: "square.and.arrow.up")
                    }
                } header: {
                    Text("supplierOrder.preview")
                }
            } else if model.problem == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .siteGround()
        .navigationTitle(Text("supplierOrder.title"))
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private func lineRow(_ line: SupplierOrderLineOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: line.name(locale: locale)).font(.body.weight(.semibold))
                Text("supplierOrder.forecast \(line.forecast) \(line.previousSold)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
                let explain = line.explain(locale: locale)
                if !explain.isEmpty {
                    Text(verbatim: explain).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            Stepper(value: Binding(
                get: { model.quantity(line.productId) },
                set: { model.setQuantity(line.productId, $0) }), in: 0...100_000) {
                Text(String(model.quantity(line.productId))).font(.title3.weight(.semibold)).monospacedDigit()
            }
            .fixedSize()
            .accessibilityLabel(Text("supplierOrder.qtyFor \(line.name(locale: locale))"))
        }
    }

    private func message(_ order: SupplierOrderOut) -> String {
        let range = SupplierOrderText.weekRange(order.start, order.end)
        let greeting = order.supplier.name.flatMap { $0.isEmpty ? nil : $0 }
            .map { String(localized: "supplierOrder.greeting \($0)") } ?? String(localized: "supplierOrder.greetingNoName")
        return SupplierOrderText.message(
            greeting: greeting,
            intro: String(localized: "supplierOrder.intro \(order.business) \(range)"),
            thanks: String(localized: "supplierOrder.thanks"),
            unit: order.unit(locale: locale),
            lines: SupplierOrderText.ordered(order.lines, quantities: model.quantities, locale: locale))
    }

    private func confidence(_ value: String) -> LocalizedStringKey {
        switch value {
        case "high": "supplierOrder.confidence.high"
        case "medium": "supplierOrder.confidence.medium"
        default: "supplierOrder.confidence.low"
        }
    }
}

// MARK: the weekly accountant report

struct AccountantScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { AccountantHost(api: app.api) }
}

private struct AccountantHost: View {
    @State private var model: AccountantModel

    init(api: APIClient) { _model = State(initialValue: AccountantModel(api: api)) }

    var body: some View { AccountantView(model: model) }
}

/// "דוח שבועי לרואה החשבון" (owners): the accountant's email (saved or cleared), the last weekly
/// report (status, when it was sent, the file) and "שלח את השבוע שעבר עכשיו".
struct AccountantView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: AccountantModel

    var body: some View {
        SitePage(title: Text("accountant.title")) {
            SiteSections {
                Section {
                    Text("accountant.subtitle").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                Section {
                    TextField("accountant.email", text: $model.email)
                        .keyboardType(.emailAddress)
                        .ltrInput(.leading)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled().fieldStyle()
                    Button {
                        Task { await model.save() }
                    } label: {
                        HStack {
                            if model.busy { ProgressView().controlSize(.small) }
                            Label("accountant.save", icon: "envelope")
                        }
                    }
                    .disabled(model.busy)
                    if model.report?.email != nil {
                        Button("accountant.clear", role: .destructive) { Task { await model.save(clear: true) } }
                            .disabled(model.busy)
                    }
                } footer: {
                    if let report = model.report {
                        if report.email != nil {
                            Text("accountant.next \(fmt.day(report.nextStart))")
                        } else {
                            Text("accountant.none")
                        }
                    }
                }
                if let notice = model.notice {
                    Section { NoticeBanner(text: noticeText(notice)) }
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            model.notice = nil
                        }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                Section {
                    if let last = model.report?.last {
                        HStack {
                            Text("accountant.lastRange \(SupplierOrderText.weekRange(last.start, last.end))")
                            Spacer()
                            ToneBadge(text: statusText(last.status), tone: AccountantStatus(last.status) == .failed ? .danger : .neutral)
                        }
                        if let sent = last.sentAt {
                            Text("accountant.sentAt \(fmt.dateTime(sent))").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        } else {
                            Text("accountant.notSent").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        }
                        if let error = last.sendError, !error.isEmpty {
                            Text(verbatim: error).font(.caption).foregroundStyle(BrandColor.danger)
                        }
                        if AccountantStatus(last.status) == .done {
                            FilePreviewButton(title: "accountant.download", symbol: "tablecells") { await model.file() }
                        }
                    } else if model.report != nil {
                        Text("accountant.noReport").foregroundStyle(BrandColor.inkMuted)
                    }
                    if model.report?.email != nil {
                        Button {
                            Task { await model.sendNow() }
                        } label: {
                            Label("accountant.sendNow", icon: "paperplane")
                        }
                        .disabled(model.busy)
                    }
                } header: {
                    Text("accountant.last")
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private func noticeText(_ notice: AccountantModel.Notice) -> LocalizedStringResource {
        switch notice {
        case .saved: "accountant.saved"
        case .cleared: "accountant.cleared"
        case .sending: "accountant.sending"
        }
    }

    private func statusText(_ status: String) -> Text {
        switch AccountantStatus(status) {
        case .queued: Text("accountant.status.queued")
        case .running: Text("accountant.status.running")
        case .done: Text("accountant.status.done")
        case .failed: Text("accountant.status.failed")
        }
    }
}

// MARK: the evening voice summary

/// Reads a text aloud with the system's voice for the language (he-IL, else any Hebrew voice).
/// Starts only from a tap; no audio leaves the phone and nothing is recorded.
@MainActor
@Observable
final class SummaryReader: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var speaking = false
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Whether this phone has a voice for the language at all (else the text is only shown).
    static func canSpeak(_ locale: AppLocale) -> Bool { voice(locale) != nil }

    static func voice(_ locale: AppLocale) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        guard let index = SpeechVoice.pick(voices.map(\.language), want: SpeechVoice.language(locale)) else { return nil }
        return voices[index]
    }

    func toggle(_ text: String, locale: AppLocale) {
        if speaking {
            synthesizer.stopSpeaking(at: .immediate)
            speaking = false
            return
        }
        let utterance = AVSpeechUtterance(string: Bidi.strip(text))
        utterance.voice = Self.voice(locale)
        speaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}

/// "סיכום יום" (voice). The full End of Day with the close is `DayEndScreen` (`Control/DayEndView`).
struct DayVoiceScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { DayVoiceHost(api: app.api) }
}

private struct DayVoiceHost: View {
    @State private var model: DayVoiceModel

    init(api: APIClient) { _model = State(initialValue: DayVoiceModel(api: api)) }

    var body: some View { DayEndSummaryView(model: model) }
}

/// "סיכום יום": the day's numbers from the End of Day report and "הקשב לסיכום" (the phone's own
/// voice, he-IL); the text is always shown, and only shown when the phone can't speak it. "סגירת
/// יום" opens the native End of Day (`DayEndScreen`) for the same day.
struct DayEndSummaryView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: DayVoiceModel
    @State private var reader = SummaryReader()

    var body: some View {
        SitePage(title: Text("dayVoice.title")) {
            SiteSections {
                Section {
                    DatePicker("dayVoice.day", selection: Binding(
                        get: { JerusalemTime.start(of: model.day).addingTimeInterval(12 * 3600) },
                        set: { model.day = JerusalemTime.day(of: $0) }),
                        in: ...Date(), displayedComponents: .date)
                        .environment(\.timeZone, JerusalemTime.zone)
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                }
                if let s = model.summary {
                    Section {
                        LabeledContent("dayVoice.revenue") { Text(fmt.money(s.revenueAgorot)).monospacedDigit() }
                        LabeledContent("dayVoice.units") { Text(String(s.units)).monospacedDigit() }
                        LabeledContent("dayVoice.net") { Text(fmt.money(s.netAgorot)).font(.headline).monospacedDigit() }
                        if let stand = s.bestStand { LabeledContent("dayVoice.bestStand") { Text(verbatim: stand) } }
                        if let worker = s.bestWorker { LabeledContent("dayVoice.bestWorker") { Text(verbatim: worker) } }
                        if s.missingUnits > 0 {
                            LabeledContent("dayVoice.missing") {
                                Text(String(s.missingUnits)).monospacedDigit().foregroundStyle(BrandColor.danger)
                            }
                        }
                    }
                    Section {
                        if SummaryReader.canSpeak(.current) {
                            Button {
                                reader.toggle(s.text(locale: AppLocale.current.rawValue), locale: .current)
                            } label: {
                                Label(reader.speaking ? LocalizedStringKey("dayVoice.stop") : LocalizedStringKey("dayVoice.listen"),
                                      systemImage: reader.speaking ? "stop.fill" : "speaker.wave.2.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.brandPrimary)
                        } else {
                            Text("dayVoice.unsupported").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        }
                        Text(verbatim: s.text(locale: AppLocale.current.rawValue))
                            .font(.body)
                            .foregroundStyle(BrandColor.ink)
                            .textSelection(.enabled)
                    } header: {
                        Text("dayVoice.summary")
                    }
                } else if model.loading {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                Section {
                    // The native End of Day for the same day (checklist, the close, reopen).
                    NavigationLink {
                        DayEndScreen(day: model.day)
                    } label: {
                        Label("dayVoice.closeDay", icon: "checkmark.seal")
                    }
                    .buttonStyle(SiteRowStyle())
                }
            }
        }
        .task(id: model.day) {
            reader.stop()
            await model.load()
        }
        .onDisappear { reader.stop() }
    }
}
