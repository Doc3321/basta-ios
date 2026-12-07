import EponaKit
import SwiftUI

// "סליקה לתשלום ב-QR" (web `payment-proof/PaymentSettings.tsx::GatewayCard`): the gateway's
// state, the provider, its credential fields, sandbox, test and disconnect. Credentials are
// write-only, as on the web: typed into empty fields, sent once, cleared, never shown again
// (the screen shows "connected" with the API's account hint only).

enum GatewayCopy {
    static func provider(_ p: GatewayProvider) -> LocalizedStringResource {
        switch p {
        case .demo, .unknown: "gateway.setup.provider.demo"
        case .grow: "gateway.setup.provider.grow"
        case .payplus: "gateway.setup.provider.payplus"
        case .cardcom: "gateway.setup.provider.cardcom"
        }
    }

    static func field(_ key: String) -> LocalizedStringKey {
        switch key {
        case "user_id": "gateway.setup.field.userId"
        case "page_code": "gateway.setup.field.pageCode"
        case "api_key": "gateway.setup.field.apiKey"
        case "secret_key": "gateway.setup.field.secretKey"
        case "payment_page_uid": "gateway.setup.field.paymentPageUid"
        case "terminal_number": "gateway.setup.field.terminalNumber"
        case "api_name": "gateway.setup.field.apiName"
        default: LocalizedStringKey(key)
        }
    }

    static func notice(_ n: GatewayModel.Busy) -> LocalizedStringResource {
        switch n {
        case .save: "gateway.setup.saved"
        case .disconnect: "gateway.setup.disconnected"
        case .test: "gateway.setup.testOk"
        }
    }
}

/// The gateway part of the stand payment settings; makes and loads its own model.
struct PaymentGatewaySection: View {
    @Environment(AppModel.self) private var app
    @State private var model: GatewayModel?

    var body: some View {
        Group {
            if let model {
                PaymentGatewayRows(model: model)
            } else {
                Section("gateway.setup.title") { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .task {
            if model == nil {
                let m = GatewayModel(api: app.api)
                model = m
                await m.load()
            }
        }
    }
}

private struct PaymentGatewayRows: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: GatewayModel
    @State private var disconnecting = false

    var body: some View {
        Section {
            if let notice = model.notice {
                NoticeBannerText(text: Text(GatewayCopy.notice(notice)))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task(id: notice) {
                        try? await Task.sleep(for: NoticeTiming.dwell)
                        model.notice = nil
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if let g = model.gateway {
                state(g)
                Picker("gateway.setup.provider", selection: Binding(get: { model.provider }, set: { model.choose($0) })) {
                    ForEach(GatewayRules.connectable, id: \.self) { p in Text(GatewayCopy.provider(p)).tag(p) }
                }
                ForEach(model.keys, id: \.self) { key in field(key) }
                Toggle("gateway.setup.sandbox", isOn: $model.sandbox)
                Text("gateway.setup.secretNote").font(.caption).foregroundStyle(BrandColor.inkMuted)
                if let test = model.test {
                    ToneBadge(
                        text: test.ok ? Text("gateway.setup.testOk") : Text("gateway.setup.testFailed \(test.message)"),
                        tone: test.ok ? .success : .danger)
                }
                actions(g)
            }
        } header: {
            Text("gateway.setup.title")
        } footer: {
            Text("gateway.setup.body")
        }
        .confirmationDialog(Text("gateway.setup.disconnectTitle"), isPresented: $disconnecting, titleVisibility: .visible) {
            Button("gateway.setup.disconnect", role: .destructive) { Task { await model.disconnect() } }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("gateway.setup.disconnectBody")
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new != nil }
    }

    private func state(_ g: GatewayOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                if g.connected {
                    ToneBadge(text: Text("gateway.setup.connected \(g.accountHint.map { Bidi.ltr($0) } ?? "")"), tone: .success)
                } else {
                    ToneBadge(text: Text("gateway.setup.notConnected"), tone: .neutral)
                }
                Text(GatewayCopy.provider(g.provider)).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if let at = g.lastTestAt {
                Text("gateway.setup.lastTest \(fmt.dateTime(at))").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    @ViewBuilder
    private func field(_ key: String) -> some View {
        let binding = Binding(get: { model.fields[key] ?? "" }, set: { model.fields[key] = $0 })
        if GatewayRules.isSecret(key) {
            SecureField(GatewayCopy.field(key), text: binding)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .environment(\.layoutDirection, .leftToRight)
        } else {
            TextField(GatewayCopy.field(key), text: binding)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func actions(_ g: GatewayOut) -> some View {
        HStack(spacing: Space.s2) {
            Button {
                Task { await model.save() }
            } label: {
                HStack(spacing: Space.s1) {
                    if model.busy == .save { ProgressView().controlSize(.small) }
                    Text("gateway.setup.save")
                }
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canSave)
            Button {
                Task { await model.runTest() }
            } label: {
                HStack(spacing: Space.s1) {
                    if model.busy == .test { ProgressView().controlSize(.small) }
                    Text("gateway.setup.test")
                }
            }
            .buttonStyle(.glass)
            .disabled(model.busy != nil)
            if g.connected {
                Button("gateway.setup.disconnect", role: .destructive) { disconnecting = true }
                    .buttonStyle(.glass)
                    .disabled(model.busy != nil)
            }
        }
        .controlSize(.small)
    }
}
