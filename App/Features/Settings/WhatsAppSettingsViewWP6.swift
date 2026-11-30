import EponaKit
import SwiftUI

/// The business's WhatsApp (`WhatsAppSettings.tsx`, `settings:manage`): on/off and what
/// customers can do by message, the number messages come from (the shared one or the business's
/// own WhatsApp Cloud API number: the owner, after a fresh second factor), and the templates
/// WhatsApp approves.
struct WhatsAppSettingsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WhatsAppSettingsHost(
            api: app.api, hasPassword: app.session.me?.user.hasPassword ?? true, hasSms: app.session.hasSms,
            isOwner: app.session.capabilities.isOwner)
    }
}

private struct WhatsAppSettingsHost: View {
    @State private var model: WhatsAppSettingsModel
    let isOwner: Bool

    init(api: APIClient, hasPassword: Bool, hasSms: Bool, isOwner: Bool) {
        _model = State(initialValue: WhatsAppSettingsModel(api: api, hasPassword: hasPassword, hasSms: hasSms))
        self.isOwner = isOwner
    }

    var body: some View { WhatsAppSettingsView(model: model, isOwner: isOwner) }
}

private struct WhatsAppSettingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: WhatsAppSettingsModel
    let isOwner: Bool
    @State private var connecting = false
    @State private var confirmDisconnect = false

    var body: some View {
        Form {
            if model.saveFailed {
                Label("settings.whatsapp.saveFailed", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.danger)
                    .listRowBackground(Color.clear)
                    .task {
                        try? await Task.sleep(for: .seconds(4))
                        model.saveFailed = false
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if let s = model.settings {
                status(s)
                switches(s)
                how
                ownNumber(s)
                templates
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("settings.whatsapp.title"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.settings == nil && model.problem == nil { ProgressView() }
        }
        .sheet(isPresented: $connecting) {
            OwnNumberSheet(model: model) { connecting = false }
        }
        .sheet(isPresented: Binding(get: { model.verify.asking && !connecting }, set: { if !$0 { model.verify.dismiss() } })) {
            ReverifySheet(step: model.verify)
        }
        .confirmationDialog(Text("settings.whatsapp.disconnectTitle"), isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("settings.whatsapp.disconnect", role: .destructive) { Task { await model.disconnect() } }
            Button("action.cancel", role: .cancel) {}
        }
        .refreshable { await model.load() }
        .task { if model.settings == nil { await model.load() } }
    }

    private func status(_ s: WhatsAppSettingsOut) -> some View {
        Section {
            HStack {
                Text("settings.whatsapp.title").font(.headline).foregroundStyle(BrandColor.ink)
                Spacer()
                Text(s.isLive ? LocalizedStringKey("settings.whatsapp.live") : LocalizedStringKey("settings.whatsapp.demo"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, Space.s2)
                    .padding(.vertical, Space.s1)
                    .background(s.isLive ? BrandColor.meadowSoft : BrandColor.hay, in: .capsule)
                    .foregroundStyle(BrandColor.ink)
            }
            if !s.isLive {
                Text("settings.whatsapp.demoBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            LabeledContent("settings.whatsapp.number") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: s.displayPhone.map { fmt.phone($0) } ?? "—")
                        .environment(\.layoutDirection, .leftToRight)
                    Text(s.ownNumber ? LocalizedStringKey("settings.whatsapp.ownNumber") : LocalizedStringKey("settings.whatsapp.sharedNumber"))
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            LabeledContent("settings.whatsapp.optedIn") { Text(verbatim: fmt.number(Double(s.optedIn))).monospacedDigit() }
            LabeledContent("settings.whatsapp.optedOut") { Text(verbatim: fmt.number(Double(s.optedOut))).monospacedDigit() }
        } footer: {
            Text("settings.whatsapp.body")
        }
    }

    private func switches(_ s: WhatsAppSettingsOut) -> some View {
        Section {
            toggle("settings.whatsapp.enabled", "settings.whatsapp.enabledBody", value: s.enabled, field: .enabled)
            toggle("settings.whatsapp.photoLogging", "settings.whatsapp.photoLoggingBody", value: s.photoLogging, field: .photoLogging)
                .disabled(!s.enabled)
            toggle("settings.whatsapp.quickLogging", "settings.whatsapp.quickLoggingBody", value: s.quickLogging, field: .quickLogging)
                .disabled(!s.enabled)
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ body: LocalizedStringKey, value: Bool,
                        field: WhatsAppSettingsModel.Field) -> some View {
        Toggle(isOn: Binding(get: { value }, set: { new in Task { await model.set(field, new) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(BrandColor.ink)
                Text(body).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .disabled(model.busy)
    }

    private var how: some View {
        Section {
            howRow("camera", "settings.whatsapp.howPhotoTitle", "settings.whatsapp.howPhotoBody")
            howRow("scalemass", "settings.whatsapp.howWeightTitle", "settings.whatsapp.howWeightBody")
            howRow("drop", "settings.whatsapp.howWaterTitle", "settings.whatsapp.howWaterBody")
            howRow("bubble.left", "settings.whatsapp.howChatTitle", "settings.whatsapp.howChatBody")
        } header: {
            Text("settings.whatsapp.howTitle")
        } footer: {
            Text("settings.whatsapp.howStop")
        }
    }

    private func howRow(_ symbol: String, _ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(BrandColor.ink)
                Text(body).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(BrandColor.meadow)
        }
    }

    private func ownNumber(_ s: WhatsAppSettingsOut) -> some View {
        Section {
            if s.ownNumber {
                Text("settings.whatsapp.connected \(Bidi.ltr(fmt.phone(s.displayPhone)))\(connectedDate(s.connectedAt))")
                    .font(.subheadline)
            }
            if let problem = model.numberProblem, !connecting {
                AuthProblemBanner(error: problem)
            }
            if isOwner {
                Button(s.ownNumber ? LocalizedStringKey("settings.whatsapp.replace") : LocalizedStringKey("settings.whatsapp.connect"),
                       systemImage: "iphone.gen3") {
                    model.numberProblem = nil
                    connecting = true
                }
                .disabled(model.busy)
                if s.ownNumber {
                    Button("settings.whatsapp.disconnect", systemImage: "arrow.uturn.backward", role: .destructive) {
                        confirmDisconnect = true
                    }
                    .disabled(model.busy)
                }
            } else {
                Text("settings.whatsapp.ownerOnly").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("settings.whatsapp.ownTitle")
        } footer: {
            Text("settings.whatsapp.ownBody")
        }
    }

    private func connectedDate(_ date: Date?) -> String {
        guard let date else { return "" }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: fmt.locale == .en ? "en_US" : "he_IL")))
    }

    @ViewBuilder private var templates: some View {
        if !model.templates.isEmpty {
            Section {
                ForEach(model.templates) { tpl in
                    TemplateRow(template: tpl, english: fmt.locale == .en)
                }
            } header: {
                Text("settings.whatsapp.templatesTitle")
            } footer: {
                Text("settings.whatsapp.templatesBody")
            }
        }
    }
}

private struct TemplateRow: View {
    let template: WhatsAppTemplateOut
    let english: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Text(verbatim: template.name)
                    .font(.subheadline.monospaced())
                    .environment(\.layoutDirection, .leftToRight)
                Spacer()
                Text(template.category == "MARKETING" ? LocalizedStringKey("settings.whatsapp.categoryMarketing") : LocalizedStringKey("settings.whatsapp.categoryUtility"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, Space.s2)
                    .padding(.vertical, 2)
                    .background(template.category == "MARKETING" ? BrandColor.gallopSoft : BrandColor.meadowSoft, in: .capsule)
            }
            if let use = WhatsAppTemplateCopy.use[template.key] {
                Text(use).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Text(verbatim: english ? template.bodyEn : template.bodyHe)
                .font(.footnote)
                .padding(Space.s2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.sm))
            if !variables.isEmpty {
                Text("settings.whatsapp.variables \(variables)").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private var variables: String {
        let names = english || template.variablesHe.isEmpty ? template.variables : template.variablesHe
        return names.enumerated().map { "\(Bidi.ltr("{{\($0.offset + 1)}}")) \($0.element)" }.joined(separator: " · ")
    }
}

/// What each template is for (`whatsapp.settings.templates.use.*`); unknown keys show none.
enum WhatsAppTemplateCopy {
    static let use: [String: LocalizedStringResource] = [
        "client_invite": "settings.whatsapp.use.clientInvite",
        "client_invite_reminder": "settings.whatsapp.use.clientInviteReminder",
        "coach_message": "settings.whatsapp.use.coachMessage",
        "booking_reminder": "settings.whatsapp.use.bookingReminder",
        "class_cancelled": "settings.whatsapp.use.classCancelled",
        "checkin_nudge": "settings.whatsapp.use.checkinNudge",
        "weekly_report": "settings.whatsapp.use.weeklyReport",
        "order_confirmed": "settings.whatsapp.use.orderConfirmed",
        "order_ready": "settings.whatsapp.use.orderReady",
        "order_on_the_way": "settings.whatsapp.use.orderOnTheWay",
        "preorder_pickup_reminder": "settings.whatsapp.use.preorderPickup",
        "business_update": "settings.whatsapp.use.businessUpdate",
    ]
}

/// The business's own Cloud API number (`PUT /v1/whatsapp/number`); a fresh second factor is
/// asked inside this sheet when the API wants one, then it sends again.
private struct OwnNumberSheet: View {
    @Bindable var model: WhatsAppSettingsModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        TextField("settings.whatsapp.phoneNumberId", text: $model.phoneNumberId)
                            .keyboardType(.numberPad)
                            .environment(\.layoutDirection, .leftToRight)
                        Text("settings.whatsapp.phoneNumberIdHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    VStack(alignment: .leading, spacing: Space.s1) {
                        TextField("settings.whatsapp.displayPhone", text: $model.displayPhone)
                            .keyboardType(.phonePad)
                            .environment(\.layoutDirection, .leftToRight)
                        Text("settings.whatsapp.displayPhoneHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    VStack(alignment: .leading, spacing: Space.s1) {
                        SecureField("settings.whatsapp.token", text: $model.accessToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .environment(\.layoutDirection, .leftToRight)
                        Text("settings.whatsapp.tokenHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                } footer: {
                    Text("settings.whatsapp.dialogBody")
                }
                if let problem = model.numberProblem {
                    Section { AuthProblemBanner(error: problem) }
                }
                Section {
                    Button {
                        Task { if await model.connect() { close() } }
                    } label: {
                        HStack(spacing: Space.s2) {
                            if model.busy { ProgressView() }
                            Text("settings.whatsapp.connect")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.canConnect)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle(Text("settings.whatsapp.dialogTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel", action: close) }
            }
            .sheet(isPresented: Binding(get: { model.verify.asking }, set: { if !$0 { model.verify.dismiss() } })) {
                ReverifySheet(step: model.verify)
            }
            // Connected after the second factor's retry: done.
            .onChange(of: model.settings?.connectedAt) { old, new in
                if new != nil, new != old, model.settings?.ownNumber == true { close() }
            }
        }
    }
}
