import EponaKit
import SwiftUI

// "הגדרות תשלומים בדוכן" (`payments:manage`; the web's `PaymentSettings.tsx` +
// `ReceivingNumbers.tsx`): the business's Bit/PayBox receiving numbers (each added or removed at
// once; receipts waiting for a newly added number are approved right away), which till sales
// need a photo of the payment, the checks' windows, gallery and GPS, the receiving account's
// name and the alerts. The Pay by QR gateway credentials stay on the web (a plain note links
// there). Reached from More → Finance and from the payment photos queue.

struct ProofSettingsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { ProofSettingsHost(api: app.api) }
}

private struct ProofSettingsHost: View {
    @State private var model: ProofSettingsModel

    init(api: APIClient) { _model = State(initialValue: ProofSettingsModel(api: api)) }

    var body: some View { ProofSettingsView(model: model) }
}

struct ProofSettingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProofSettingsModel
    @State private var removing: String?

    var body: some View {
        Form {
            if let notice = model.notice {
                NoticeBannerText(text: Self.notice(notice))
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
            if model.settings != nil {
                numbers
            }
            if model.draft != nil {
                photoRules
                checks
                account
                alerts
            }
            Section {
                Label("proof.settings.gatewayNote", systemImage: "qrcode")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                WebEditLink(entry: .proofSettings, title: "proof.settings.gatewayOnWeb")
            } header: {
                Text("proof.settings.gatewayTitle")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("proof.settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.settings == nil && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.draft != nil {
                SettingsSaveBar(busy: model.busy == .save, enabled: model.dirty && model.busy == nil) {
                    Task { await model.save() }
                }
            }
        }
        .confirmationDialog(
            Text("proof.settings.removeTitle \(fmt.phone(removing))"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { phone in
            Button("proof.settings.removeConfirm", role: .destructive) {
                Task { await model.removePhone(phone) }
            }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("proof.settings.removeHint")
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new != nil }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    // MARK: the receiving numbers

    private var numbers: some View {
        Section {
            if model.phones.isEmpty {
                Text("proof.settings.numbersEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(model.phones, id: \.self) { phone in
                HStack(spacing: Space.s3) {
                    Image(systemName: "phone")
                        .foregroundStyle(BrandColor.meadow)
                        .accessibilityHidden(true)
                    Text(verbatim: fmt.phone(phone))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                    Spacer(minLength: Space.s2)
                    Button(role: .destructive) {
                        removing = phone
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.busy != nil)
                    .accessibilityLabel(Text("proof.settings.remove \(fmt.phone(phone))"))
                }
                .swipeActions {
                    Button("proof.settings.removeConfirm", systemImage: "trash", role: .destructive) { removing = phone }
                }
            }
            if model.phones.count < ProofSettingsLogic.maxPhones {
                HStack(spacing: Space.s3) {
                    TextField("proof.settings.addNumber", text: $model.newPhone, prompt: Text(verbatim: "050-000-0000"))
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .environment(\.layoutDirection, .leftToRight)
                        .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                        .submitLabel(.done)
                        .onSubmit { Task { await model.addPhone() } }
                    Button {
                        Task { await model.addPhone() }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.busy == .phones { ProgressView().controlSize(.small) } else { Image(systemName: "plus") }
                            Text("proof.settings.addButton")
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.glass)
                    .disabled(!model.canAddPhone)
                }
            }
            if let problem = model.phonesProblem { ProblemBanner(error: problem) }
        } header: {
            Text("proof.settings.numbersTitle")
        } footer: {
            Text("proof.settings.numbersHint")
        }
    }

    // MARK: the photo rules

    private var draft: Binding<ProofSettingsDraft> {
        // Only read while the form shows (`model.draft` is set by then).
        Binding(get: { model.draft ?? ProofSettingsDraft() }, set: { model.draft = $0 })
    }

    private var photoRules: some View {
        Section {
            ForEach(ProofSettingsLogic.offered(ticked: draft.wrappedValue.photoMethods), id: \.self) { m in
                Toggle(isOn: Binding(
                    get: { draft.wrappedValue.photoMethods.contains(m) },
                    set: { draft.wrappedValue.photoMethods = ProofSettingsLogic.toggled(draft.wrappedValue.photoMethods, m, on: $0) })) {
                    HStack(spacing: Space.s2) {
                        PaymentMark(method: m, style: .icon, decorative: true)
                        Text(OpsCopy.method(m))
                    }
                }
            }
            moneyField("proof.settings.cashFrom", text: draft.cashText)
            if model.issue == .cash {
                Label("proof.settings.moneyInvalid", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(BrandColor.danger)
            }
        } header: {
            Text("proof.settings.photoTitle")
        } footer: {
            Text("proof.settings.photoHint")
        }
    }

    private var checks: some View {
        Section {
            moneyField("proof.settings.tolerance", text: draft.toleranceText)
            if model.issue == .tolerance {
                Label("proof.settings.moneyInvalid", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(BrandColor.danger)
            }
            minutesStepper("proof.settings.timeWindow", value: draft.timeWindowMinutes)
            minutesStepper("proof.settings.captureWindow", value: draft.captureWindowMinutes)
            minutesStepper("proof.settings.grace", value: draft.missingGraceMinutes)
            Toggle(isOn: draft.galleryAllowed) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("proof.settings.gallery")
                    Text("proof.settings.galleryHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Toggle(isOn: draft.gpsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("proof.settings.gps")
                    Text("proof.settings.gpsHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
            if draft.wrappedValue.gpsEnabled {
                Stepper(value: draft.gpsRadiusM, in: ProofSettingsLogic.radiusRange, step: 25) {
                    HStack {
                        Text("proof.settings.radius")
                        Spacer()
                        Text("proof.settings.meters \(draft.wrappedValue.gpsRadiusM)").monospacedDigit()
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        } header: {
            Text("proof.settings.checksTitle")
        }
    }

    private var account: some View {
        Section {
            TextField("proof.settings.accountNames", text: draft.accountNamesText, axis: .vertical)
                .lineLimit(1...3)
        } header: {
            Text("proof.settings.accountTitle")
        } footer: {
            Text("proof.settings.accountHint")
        }
    }

    private var alerts: some View {
        Section {
            Toggle("proof.settings.alertPush", isOn: draft.alertPush)
            TextField("proof.settings.alertPhone", text: draft.alertPhone, prompt: Text(verbatim: "050-000-0000"))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
        } header: {
            Text("proof.settings.alertsTitle")
        } footer: {
            Text("proof.settings.alertPhoneHint")
        }
    }

    // MARK: pieces

    private func moneyField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack(spacing: Space.s1) {
                TextField(title, text: text, prompt: Text(verbatim: "0"))
                    .keyboardType(.decimalPad)
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    private func minutesStepper(_ title: LocalizedStringKey, value: Binding<Int>) -> some View {
        Stepper(value: value, in: ProofSettingsLogic.minutesRange, step: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("proof.settings.minutes \(value.wrappedValue)").monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    static func notice(_ n: ProofSettingsModel.Notice) -> Text {
        switch n {
        case .saved: Text("proof.settings.saved")
        case .phonesSaved(let approved):
            approved > 0 ? Text("proof.settings.numbersApproved \(approved)") : Text("proof.settings.numbersSaved")
        }
    }
}
