import EponaKit
import SwiftUI

/// "החשבון שלכם" (the web's `/settings/account`: `AccountSettings.tsx` + `SigninPhone.tsx`):
/// profile (name, email, language of emails and the back office), password, the mobile for SMS
/// code sign-in, the second factor's status, and the businesses on this account with "link an
/// existing business". Opening a new business stays on the web (App Store 3.1.1).
struct AccountSettingsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: AccountSettingsModel?

    var body: some View {
        Group {
            if let model { AccountSettingsView(model: model) } else { ProgressView() }
        }
        .task {
            if model == nil { model = AccountSettingsModel(api: app.api) }
            await model?.load()
        }
    }
}

struct AccountSettingsView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: AccountSettingsModel
    @State private var confirmRemove = false
    @State private var switching: String?
    @State private var switchOutcome: AppModel.SwitchOutcome = .done

    var body: some View {
        SitePage(title: Text("settings.account.title")) { SiteSections {
            if let problem = model.loadProblem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } }.sitePlain() }
            }
            if let me = model.me {
                profileSection(me)
                passwordSection
                phoneSection(me)
                twoFactorSection(me)
                businessesSection(me)
            } else if model.loadProblem == nil {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 160).sitePlain() }
            }
        } }
        .refreshable { await model.load() }
        .sensoryFeedback(.success, trigger: model.done)
        .sheet(isPresented: Binding(
            get: { model.verify?.asking == true }, set: { if !$0 { model.verify?.dismiss() } })
        ) {
            if let step = model.verify { ReverifySheet(step: step) }
        }
        .confirmationDialog(Text("settings.signinPhone.removeTitle"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("settings.signinPhone.remove", role: .destructive) {
                Task {
                    if await model.removePhone() != nil { await app.session.restore() }
                }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("settings.signinPhone.removeBody")
        }
    }

    // MARK: profile

    private func profileSection(_ me: MeOut) -> some View {
        Section {
            SiteField(label: "settings.profile.name", text: $model.name)
                .textContentType(.name)
            LabeledContent("settings.profile.email") {
                Text(verbatim: me.user.email)
                    .environment(\.layoutDirection, .leftToRight)
                    .foregroundStyle(BrandColor.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("settings.profile.locale").font(.sansSemibold(14, relativeTo: .footnote)).accessibilityHidden(true)
                SiteSegments(label: "settings.profile.locale", value: $model.locale,
                             options: [("he", "settings.profile.localeHe"), ("en", "settings.profile.localeEn")])
            }
            if let problem = model.problem(.profile) { ProblemBanner(error: problem) }
            if model.done == .profile {
                NoticeBannerText(text: Text("settings.profile.saved"))
            }
            Button {
                Task {
                    if await model.saveProfile() != nil { await app.session.restore() }
                }
            } label: {
                busyLabel("settings.profile.save", busy: model.busy == .profile)
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canSaveProfile)
        } header: {
            Text("settings.profile.title")
        } footer: {
            Text("settings.profile.localeHint")
        }
    }

    // MARK: password

    private var passwordSection: some View {
        Section {
            if model.hasPassword {
                SecureField("settings.password.current", text: $model.currentPassword)
                    .textContentType(.password)
                    .fieldStyle()
            } else {
                Text("settings.password.none").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            SecureField("settings.password.new", text: $model.newPassword)
                .textContentType(.newPassword)
                .fieldStyle()
            if model.newPasswordTooShort {
                Text("settings.password.tooShort \(AccountRules.minPassword)")
                    .font(.caption).foregroundStyle(BrandColor.danger)
            }
            if let problem = model.problem(.password) {
                if model.hasPassword, problem.problem?.status == 422 {
                    Label("settings.password.wrong", icon: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(BrandColor.danger)
                } else {
                    ProblemBanner(error: problem)
                }
            }
            if model.done == .password {
                NoticeBannerText(text: Text("settings.password.changed"))
            }
            Button {
                Task { await model.changePassword() }
            } label: {
                busyLabel(model.hasPassword ? "settings.password.change" : "settings.password.set",
                          busy: model.busy == .password)
            }
            .buttonStyle(.brandSecondary)
            .disabled(!model.canChangePassword || model.newPasswordTooShort)
        } header: {
            Text("settings.password.title")
        } footer: {
            Text("settings.password.hint \(AccountRules.minPassword)")
        }
    }

    // MARK: the sign-in mobile

    private func phoneSection(_ me: MeOut) -> some View {
        Section {
            Text("settings.signinPhone.body").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            if let hint = AccountRules.mfaPhoneHint(me.user) {
                Label {
                    Text("settings.signinPhone.mfaPhone \(hint)")
                } icon: {
                    BrandIcon("info.circle")
                }
                .font(.subheadline)
            }
            if model.done == .phone {
                NoticeBannerText(text: Text("settings.signinPhone.saved"))
            }
            if let current = model.signinPhoneHint {
                HStack {
                    Text("settings.signinPhone.current \(current)")
                    Spacer()
                    Button("settings.signinPhone.remove", role: .destructive) { confirmRemove = true }
                        .buttonStyle(.brandSecondary)
                        .controlSize(.small)
                        .disabled(model.busy != nil)
                }
                if let problem = model.problem(.phone) { ProblemBanner(error: problem) }
            } else {
                phoneForm
            }
        } header: {
            Text("settings.signinPhone.title")
        }
    }

    @ViewBuilder
    private var phoneForm: some View {
        TextField("settings.signinPhone.phone", text: $model.phone)
            .keyboardType(.phonePad)
            .ltrInput(.leading)
            .textContentType(.telephoneNumber)
            .fieldStyle()
            .disabled(model.sentHint != nil)
            // The whole number typed: the confirmation code goes out by itself.
            .autoSendCode(for: AutoSend.mobile(model.phone, when: model.sentHint == nil)) { await model.sendCode() }
        if let sent = model.sentHint {
            Text("settings.signinPhone.sent \(sent)").font(.subheadline)
            TextField("settings.signinPhone.code", text: Binding(
                get: { model.code }, set: { model.code = AccountRules.cleanCode($0) }))
                .keyboardType(.numberPad)
                .ltrInput(.leading)
                .textContentType(.oneTimeCode)
                .monospacedDigit()
                .fieldStyle()
        }
        if let problem = model.problem(.phone) {
            if problem.problem?.key == "signin-phone-taken" {
                Label("settings.signinPhone.taken", icon: "exclamationmark.triangle.fill")
                    .font(.subheadline).foregroundStyle(BrandColor.danger)
            } else {
                ProblemBanner(error: problem)
            }
        }
        if model.sentHint == nil {
            Button {
                Task { await model.sendCode() }
            } label: {
                busyLabel("settings.signinPhone.send", busy: model.busy == .phone)
            }
            .buttonStyle(.brandSecondary)
            .disabled(!model.canSendCode)
        } else {
            Button {
                Task {
                    if await model.confirmPhone() != nil { await app.session.restore() }
                }
            } label: {
                busyLabel("settings.signinPhone.confirm", busy: model.busy == .phone)
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canConfirm)
            Button("settings.signinPhone.change") { model.editPhone() }
                .disabled(model.busy != nil)
        }
    }

    // MARK: the second factor

    private func twoFactorSection(_ me: MeOut) -> some View {
        Section {
            HStack(spacing: Space.s2) {
                BrandIcon("checkmark.shield").foregroundStyle(BrandColor.meadow)
                Text("settings.twoFactor.title").font(.body.weight(.semibold))
                Spacer()
                ToneBadge(text: Text(me.user.mfaEnabled ? LocalizedStringKey("settings.twoFactor.on") : LocalizedStringKey("settings.twoFactor.off")),
                          tone: me.user.mfaEnabled ? .success : .warning)
            }
            .accessibilityElement(children: .combine)
            ForEach(me.user.mfaMethods ?? [], id: \.self) { method in
                switch method {
                case .app:
                    Label("settings.twoFactor.app", systemImage: "apps.iphone")
                case .sms:
                    Label {
                        Text("settings.twoFactor.sms \(me.user.mfaPhoneHint ?? "")")
                    } icon: {
                        BrandIcon("message")
                    }
                case .unknown:
                    EmptyView()
                }
            }
        } footer: {
            Text("settings.twoFactor.body")
        }
    }

    // MARK: businesses

    private func businessesSection(_ me: MeOut) -> some View {
        Section {
            SwitchProblem(outcome: switchOutcome)
            ForEach(me.businesses) { b in
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: b.name).font(.body.weight(.semibold))
                        Text(MembershipRoleCopy.name(b.role)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer()
                    if b.id == app.session.business?.id {
                        ToneBadge(text: Text("settings.businesses.current"), tone: .success)
                    } else if switching == b.slug {
                        ProgressView()
                    } else {
                        Button("settings.businesses.switch") {
                            Task {
                                switching = b.slug
                                switchOutcome = await app.switchBusiness(b.slug)
                                switching = nil
                                await model.load()
                            }
                        }
                        .buttonStyle(.brandSecondary)
                        .controlSize(.small)
                        .disabled(switching != nil)
                    }
                }
            }
            NavigationLink {
                LinkBusinessScreen()
            } label: {
                Label("portfolio.link.title", systemImage: "link.badge.plus")
            }
            .buttonStyle(SiteRowStyle())
        } header: {
            Text("settings.businesses.title")
        } footer: {
            Text("settings.businesses.hint")
        }
    }

    private func busyLabel(_ title: LocalizedStringKey, busy: Bool) -> some View {
        Group {
            if busy { ProgressView() } else { Text(title) }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}
