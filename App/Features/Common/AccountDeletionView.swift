import EponaKit
import SwiftUI

/// Delete my account (App Store guideline 5.1.1(v)), for owners and staff, in the app: what it
/// means first (the businesses left; a business owned alone is suspended), a fresh check
/// (password + code, or the texted code for phone sign-in accounts), then for good. An owner
/// whose business has other members or a paid plan sees the steps instead (transfer ownership,
/// cancel the plan), never silent data loss.
struct AccountDeletionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var model: AccountDeletionModel?
    @State private var password = ""
    @State private var code = ""
    @State private var confirmed = false

    var body: some View {
        SitePage(title: Text("deleteAccount.title")) {
            SiteSections {
                if let m = model {
                    content(m)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task {
            let user = app.session.me?.user
            let m = AccountDeletionModel(api: app.api, hasPassword: user?.hasPassword ?? true, hasSms: app.session.hasSms)
            model = m
            await m.load()
        }
    }

    @ViewBuilder
    private func content(_ m: AccountDeletionModel) -> some View {
        if let problem = m.problem { Section { ProblemBanner(error: problem) } }
        switch m.phase {
        case .loading:
            ProgressView()
        case .review:
            review(m)
        case .verify, .deleting:
            verify(m)
        case .deleted:
            Section {
                Label("deleteAccount.done", icon: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
            }
        }
    }

    @ViewBuilder
    private func review(_ m: AccountDeletionModel) -> some View {
        Section {
            Text("deleteAccount.intro")
        }
        if let a = m.assessment {
            if a.platformAdmin {
                Section { Text("deleteAccount.platformAdmin").foregroundStyle(BrandColor.danger) }
            }
            if !a.blockers.isEmpty {
                Section {
                    ForEach(a.blockers, id: \.self) { b in
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text(b.businessName).font(.headline)
                            switch b.reason {
                            case .otherMembers:
                                Text("deleteAccount.blockMembers \(b.otherMembers ?? 0)")
                            case .paidPlan, .unknown:
                                Text("deleteAccount.blockPlan")
                            }
                        }
                    }
                    Button("deleteAccount.openOffice", systemImage: "safari") {
                        openURL(app.environment.officeWeb.appendingPathComponent("settings"))
                    }
                } header: {
                    Text("deleteAccount.blockedHeader")
                } footer: {
                    Text("deleteAccount.blockedFooter")
                }
            }
            if !a.leaves.isEmpty {
                Section("deleteAccount.leaves") {
                    ForEach(a.leaves, id: \.businessId) { b in Text(b.businessName) }
                }
            }
            if !a.suspends.isEmpty {
                Section {
                    ForEach(a.suspends, id: \.businessId) { b in Text(b.businessName) }
                } header: {
                    Text("deleteAccount.suspends")
                } footer: {
                    Text("deleteAccount.suspendsFooter")
                }
            }
            if m.allowed {
                Section {
                    Toggle("deleteAccount.understand", isOn: $confirmed)
                    Button("deleteAccount.continue", role: .destructive) { m.continueToVerify() }
                        .disabled(!confirmed)
                } footer: {
                    Text("deleteAccount.permanent")
                }
            }
        }
        Section {
            Link(destination: app.environment.privacyURL(locale: .current)) {
                Label("settings.privacy", systemImage: "hand.raised")
            }
        }
    }

    @ViewBuilder
    private func verify(_ m: AccountDeletionModel) -> some View {
        Section {
            if m.hasPassword {
                SecureField("field.password", text: $password)
                    .textContentType(.password).fieldStyle()
            }
            TextField("deleteAccount.code", text: $code)
                .keyboardType(.numberPad)
                .ltrInput(.leading)
                .textContentType(.oneTimeCode).fieldStyle()
            if m.hasSms {
                Button("deleteAccount.sendCode", systemImage: "message") { Task { await m.sendCode() } }
                    .autoSendCode(for: m.smsHint == nil ? "reverify" : nil) { await m.sendCode() }
                if let hint = m.smsHint { Text("mfa.smsSent \(hint)").font(.footnote).foregroundStyle(BrandColor.inkMuted) }
            }
        } header: {
            Text("deleteAccount.verifyHeader")
        } footer: {
            Text(m.hasSms ? LocalizedStringKey("deleteAccount.verifySms") : LocalizedStringKey("deleteAccount.verifyApp"))
        }
        Section {
            Button(role: .destructive) {
                Task {
                    if await m.confirm(code: code, password: password) {
                        await app.accountDeleted()
                    }
                }
            } label: {
                HStack {
                    if m.phase == .deleting { ProgressView() }
                    Text("deleteAccount.confirm")
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(code.filter(\.isNumber).count < 6 || (m.hasPassword && password.isEmpty) || m.phase == .deleting)
        }
    }
}
