import EponaKit
import PhotosUI
import SwiftUI

// The links from emails and texts that open the app (Associated Domains, `applinks:` on the
// office host): office staff invites (`/invite`), stand employee, partner and team join links
// (`/join/*`), the emailed password reset and email verification. Each is the web page's flow
// (`InviteAcceptForm`, `EmployeeJoin`, `PartnerJoin`, `TeamJoin`, `VerifyEmailForm`) natively.

extension AppModel {
    /// A universal link on the office host: a sign-in flow as a sheet, an office path as the
    /// same in-app destination a push opens, anything else ignored.
    func handle(universalLink url: URL) {
        switch AuthLink.target(for: url, officeHost: environment.officeHost) {
        case .auth(let link):
            authLink = link
        case .office(let path):
            // Signed out (or still starting): it waits and opens right after the sign-in.
            open(webPath: path)
        case .ignore:
            break
        }
    }
}

/// The sheet `RootView` shows for `AppModel.authLink`.
struct AuthLinkSheet: View {
    @Environment(AppModel.self) private var app
    let link: AuthLink

    var body: some View {
        switch link {
        case .forgotPassword:
            PasswordResetFlow(token: nil) { app.authLink = nil }
        case .resetPassword(let token):
            PasswordResetFlow(token: token) { app.authLink = nil }
        case .verifyEmail(let token):
            AuthLinkFrame { EmailVerifyScreen(token: token) }
        case .staffInvite(let token):
            AuthLinkFrame { InviteGate { StaffInviteScreen(token: token) } }
        case .employeeInvite(let token):
            AuthLinkFrame { InviteGate { EmployeeJoinScreen(token: token) } }
        case .partnerInvite(let token):
            AuthLinkFrame { InviteGate { PartnerJoinScreen(token: token) } }
        case .teamInvite(let token):
            AuthLinkFrame { InviteGate { TeamJoinScreen(token: token) } }
        }
    }
}

/// A navigation frame with a close button; closes by itself once a sign-in started here lands
/// (the session leaves "signed out": signed in, or the second factor next).
private struct AuthLinkFrame<Content: View>: View {
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: Content
    @State private var startedSignedOut: Bool?

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.close", systemImage: "xmark") { app.authLink = nil }
                    }
                }
        }
        .interactiveDismissDisabled(app.session.busy)
        .onAppear { if startedSignedOut == nil { startedSignedOut = app.session.phase == .signedOut } }
        .onChange(of: app.session.phase) { _, phase in
            if startedSignedOut == true, phase != .signedOut, phase != .restoring { app.authLink = nil }
        }
    }
}

/// Invites make a new session, so they start signed out: someone signed in (perhaps as another
/// person) signs out first, on purpose. While the app is still restoring, it waits.
private struct InviteGate<Content: View>: View {
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: Content
    @State private var signingOut = false

    var body: some View {
        switch app.session.phase {
        case .restoring:
            ZStack {
                Backdrop()
                ProgressView().controlSize(.large)
            }
        case .signedOut:
            content
        case .signedIn, .secondFactor, .setupSecondFactor:
            AuthColumn {
                AuthHeading(title: Text("signIn.link.signedInTitle"), subtitle: Text("signIn.link.signedInBody"))
                if let name = app.session.me?.user.name {
                    Label { Text(verbatim: name) } icon: { Image(systemName: "person.crop.circle") }
                        .foregroundStyle(BrandColor.ink)
                }
                AuthPrimaryButton(title: Text("signIn.link.signOutContinue"), busy: signingOut, enabled: true) {
                    signingOut = true
                    Task {
                        await app.signOut()
                        signingOut = false
                    }
                }
                Button("signIn.link.keep") { app.authLink = nil }
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Loading / gone / failed states of an invite preview.
private struct LinkLoadView<Value: Sendable & Equatable, Content: View>: View {
    let load: LinkLoad<Value>
    let goneTitle: LocalizedStringKey
    let goneBody: LocalizedStringKey
    let retry: () -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch load {
        case .loading:
            ZStack {
                Backdrop()
                ProgressView().controlSize(.large)
            }
        case .gone:
            AuthColumn {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 40))
                    .foregroundStyle(BrandColor.inkMuted)
                    .accessibilityHidden(true)
                AuthHeading(title: Text(goneTitle), subtitle: Text(goneBody))
            }
        case .failed(let error):
            AuthColumn {
                ProblemBanner(error: error, retry: retry)
            }
        case .ready(let value):
            content(value)
        }
    }
}

// MARK: email verification

private struct EmailVerifyScreen: View {
    @Environment(AppModel.self) private var app
    let token: String

    var body: some View { EmailVerifyHost(api: app.api, token: token) }
}

private struct EmailVerifyHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: EmailVerifyModel

    init(api: APIClient, token: String) { _model = State(initialValue: EmailVerifyModel(api: api, token: token)) }

    var body: some View {
        AuthColumn {
            if model.done {
                AuthDoneCard(title: Text("signIn.verify.doneTitle"), message: Text("signIn.verify.doneBody"))
                AuthPrimaryButton(title: Text("signIn.verify.continue"), busy: false, enabled: true) {
                    app.authLink = nil
                }
            } else {
                AuthHeading(title: Text("signIn.verify.title"), subtitle: Text("signIn.verify.body"))
                if let problem = model.problem {
                    AuthProblemBanner(error: problem)
                    // A fresh link goes to the signed-in account's email; signed out, from the office.
                    if app.session.phase == .signedIn {
                        if model.resent {
                            AuthHint(text: Text("signIn.verify.resent"))
                        } else {
                            Button("signIn.verify.resend") { Task { await model.resend() } }
                                .buttonStyle(.glass)
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        AuthHint(text: Text("signIn.verify.requestNew"))
                    }
                }
                AuthPrimaryButton(title: Text("signIn.verify.submit"), busy: model.busy, enabled: true) {
                    Task { await model.confirm() }
                }
            }
        }
        .navigationTitle(Text("signIn.verify.title"))
        .sensoryFeedback(.success, trigger: model.done) { _, new in new }
    }
}

// MARK: office staff invite

private struct StaffInviteScreen: View {
    @Environment(AppModel.self) private var app
    let token: String

    var body: some View { StaffInviteHost(api: app.api, token: token) }
}

private struct StaffInviteHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: StaffInviteModel

    init(api: APIClient, token: String) { _model = State(initialValue: StaffInviteModel(api: api, token: token)) }

    var body: some View {
        LinkLoadView(load: model.invite, goneTitle: "signIn.invite.invalidTitle", goneBody: "signIn.invite.invalidBody",
                     retry: { Task { await model.load() } }) { invite in
            form(invite)
        }
        .navigationTitle(Text("signIn.invite.navTitle"))
        .task { if model.invite == .loading { await model.load() } }
    }

    @ViewBuilder private func form(_ invite: InvitePreviewOut) -> some View {
        AuthColumn {
            AuthHeading(
                title: Text("signIn.invite.title \(invite.businessName)"),
                subtitle: Text("signIn.invite.body \(Bidi.ltr(invite.email)) \(roleName(invite.role))"))
            Text(invite.hasAccount ? LocalizedStringKey("signIn.invite.existing") : LocalizedStringKey("signIn.invite.new"))
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
            Text(verbatim: invite.email)
                .environment(\.layoutDirection, .leftToRight)
                .foregroundStyle(BrandColor.inkMuted)
                .fieldStyle()
                .accessibilityLabel(Text("signIn.invite.email"))
            if !invite.hasAccount {
                TextField("signIn.invite.name", text: $model.name)
                    .textContentType(.name)
                    .fieldStyle()
            }
            AuthPasswordField(title: "field.password", text: $model.password, isNew: !invite.hasAccount)
            if !invite.hasAccount {
                AuthHint(text: Text("signIn.reset.passwordHint"))
            }
            if let problem = model.problem { AuthProblemBanner(error: problem) }
            AuthPrimaryButton(
                title: invite.hasAccount ? Text("signIn.invite.submitExisting \(invite.businessName)") : Text("signIn.invite.submitNew"),
                busy: model.busy, enabled: model.ready
            ) {
                Task { await model.accept(into: app.session) }
            }
            .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
        }
    }

    private func roleName(_ role: String) -> String {
        role == "owner" ? String(localized: "signIn.invite.roleOwner") : String(localized: "signIn.invite.roleStaff")
    }
}

// MARK: a stand employee's invite

private struct EmployeeJoinScreen: View {
    @Environment(AppModel.self) private var app
    let token: String

    var body: some View { EmployeeJoinHost(api: app.api, token: token) }
}

private struct EmployeeJoinHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: EmployeeJoinModel

    init(api: APIClient, token: String) { _model = State(initialValue: EmployeeJoinModel(api: api, token: token)) }

    var body: some View {
        LinkLoadView(load: model.invite, goneTitle: "signIn.join.goneTitle", goneBody: "signIn.join.goneBody",
                     retry: { Task { await model.load() } }) { invite in
            form(invite)
        }
        .navigationTitle(Text("signIn.join.navTitle"))
        .task { if model.invite == .loading { await model.load() } }
    }

    @ViewBuilder private func form(_ invite: EmployeeInvitePreviewOut) -> some View {
        AuthColumn {
            JoinBrandHeader(business: invite.businessName, logoURL: invite.logoUrl)
            AuthHeading(title: Text("signIn.join.hello \(invite.firstName) \(invite.businessName)"),
                        subtitle: Text("signIn.join.lead"))
            AuthPhoneField(title: "employee.phone", text: $model.phone, disabled: model.sent)
            if model.sent {
                AuthCodeField(title: "employee.code", text: $model.code)
                    .onChange(of: model.code) { _, value in
                        if value.count == 6 { Task { await model.verify(into: app.session) } }
                    }
                AuthHint(text: Text("signIn.join.codeHint"))
            }
            if let problem = model.problem { AuthProblemBanner(error: problem) }
            AuthPrimaryButton(
                title: model.sent ? Text("signIn.join.signIn") : Text("employee.sendCode"),
                busy: model.busy, enabled: model.sent ? model.canVerify : model.canSend
            ) {
                Task { if model.sent { await model.verify(into: app.session) } else { await model.start() } }
            }
            if model.sent {
                Button("employee.otherNumber") { model.otherNumber() }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
        // The invite's number is filled in: the code goes out as the link opens.
        .autoSendCode(for: AutoSend.mobile(model.phone, when: !model.sent)) { await model.start() }
    }
}

// MARK: a partner's invite

private struct PartnerJoinScreen: View {
    @Environment(AppModel.self) private var app
    let token: String

    var body: some View { PartnerJoinHost(api: app.api, token: token) }
}

private struct PartnerJoinHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: PartnerJoinModel

    init(api: APIClient, token: String) { _model = State(initialValue: PartnerJoinModel(api: api, token: token)) }

    var body: some View {
        LinkLoadView(load: model.invite, goneTitle: "signIn.partner.goneTitle", goneBody: "signIn.partner.goneBody",
                     retry: { Task { await model.load() } }) { invite in
            form(invite)
        }
        .navigationTitle(Text("signIn.partner.navTitle"))
        .task { if model.invite == .loading { await model.load() } }
    }

    private var fallback: URL {
        app.environment.officeWeb.appendingPathComponent("join/partner/\(model.token)")
    }

    @ViewBuilder private func form(_ invite: PartnerInvitePreviewOut) -> some View {
        AuthColumn {
            JoinBrandHeader(business: invite.businessName, logoURL: invite.logoUrl)
            AuthHeading(
                title: Text("signIn.partner.hello \(invite.name) \(invite.businessName)"),
                subtitle: invite.hasAccount ? Text("signIn.partner.leadExisting") : Text("signIn.partner.lead"))
            if let hint = model.hint {
                AuthHint(text: Text("signIn.partner.sent \(Bidi.ltr(hint))"))
                AuthCodeField(title: "signIn.partner.code", text: $model.code)
                if !invite.hasAccount {
                    TextField("signIn.partner.name", text: $model.name)
                        .textContentType(.name)
                        .fieldStyle()
                    AuthPasswordField(title: "signIn.partner.password", text: $model.password)
                    AuthHint(text: Text("signIn.partner.passwordHint"))
                }
            } else {
                AuthHint(text: Text("signIn.partner.willSend \(Bidi.ltr(invite.phoneHint))"))
            }
            if let problem = model.problem { AuthProblemBanner(error: problem, webFallback: fallback) }
            AuthPrimaryButton(
                title: model.sent ? Text("signIn.partner.join") : Text("signIn.partner.sendCode"),
                busy: model.busy, enabled: model.sent ? model.ready : true
            ) {
                Task { if model.sent { await model.accept(into: app.session) } else { await model.start() } }
            }
            .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
            if model.sent {
                Button("signIn.partner.resend") { model.newCode() }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
        // The code goes to the invited number as the link opens.
        .autoSendCode(for: model.sent ? nil : model.token) { await model.start() }
    }
}

// MARK: a team link

private struct TeamJoinScreen: View {
    @Environment(AppModel.self) private var app
    let token: String

    var body: some View { TeamJoinHost(api: app.api, token: token) }
}

private struct TeamJoinHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: TeamJoinModel
    @State private var pick: PhotosPickerItem?
    @State private var preview: UIImage?

    init(api: APIClient, token: String) { _model = State(initialValue: TeamJoinModel(api: api, token: token)) }

    var body: some View {
        LinkLoadView(load: model.invite, goneTitle: "signIn.team.goneTitle", goneBody: "signIn.team.goneBody",
                     retry: { Task { await model.load() } }) { invite in
            AuthColumn {
                JoinBrandHeader(business: invite.businessName, logoURL: invite.logoUrl)
                switch model.flow {
                case .list: phoneSignIn(invite, listLink: true)
                case .signInOnly: phoneSignIn(invite, listLink: false)
                case .open: openJoin(invite)
                }
            }
        }
        .navigationTitle(Text("signIn.team.navTitle"))
        .task { if model.invite == .loading { await model.load() } }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    private var fallback: URL {
        app.environment.officeWeb.appendingPathComponent("join/team/\(model.token)")
    }

    /// A list link (phone → the link's code → sign-in) or a link that no longer takes new people
    /// (the team's own phone sign-in).
    @ViewBuilder private func phoneSignIn(_ invite: TeamInvitePreviewOut, listLink: Bool) -> some View {
        let open = listLink && invite.acceptsNewPeople
        AuthHeading(
            title: open ? Text("signIn.team.hello \(invite.businessName)") : Text("signIn.team.closedTitle \(invite.businessName)"),
            subtitle: open ? Text("signIn.team.lead") : Text("signIn.team.closedLead"))
        if open {
            AuthHint(text: Text("signIn.team.slots \(invite.slotsLeft)"))
        } else {
            AuthHint(text: Text("signIn.team.closedNote"))
        }
        AuthPhoneField(title: "employee.phone", text: $model.phone, disabled: model.sent)
            // The whole number typed: the code goes out by itself.
            .autoSendCode(for: AutoSend.mobile(model.phone, when: !model.sent)) { await model.sendCode() }
        if model.sent {
            if let hint = model.hint {
                AuthHint(text: Text("signIn.team.sent \(Bidi.ltr(hint))"))
            }
            AuthCodeField(title: "employee.code", text: $model.code)
            AuthHint(text: Text("signIn.join.codeHint"))
        }
        if let problem = model.problem { AuthProblemBanner(error: problem, webFallback: fallback) }
        AuthPrimaryButton(
            title: model.sent ? (open ? Text("signIn.team.join") : Text("signIn.join.signIn")) : Text("employee.sendCode"),
            busy: model.busy, enabled: model.sent ? model.canVerify : model.canSend
        ) {
            Task { if model.sent { await model.verify(into: app.session) } else { await model.sendCode() } }
        }
        if model.sent {
            Button("employee.otherNumber") { model.otherNumber() }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.borderless)
        }
    }

    /// An open link: details (name, phone, optional photo) → the SMS code → the request.
    @ViewBuilder private func openJoin(_ invite: TeamInvitePreviewOut) -> some View {
        switch model.step {
        case .details:
            AuthHeading(title: Text("signIn.team.hello \(invite.businessName)"), subtitle: Text("signIn.team.openLead"))
            steps(current: 0)
            TextField("signIn.team.fullName", text: $model.name)
                .textContentType(.name)
                .fieldStyle()
            AuthPhoneField(title: "employee.phone", text: $model.phone)
            photoPicker
            AuthPrimaryButton(title: Text("signIn.team.next"), busy: false, enabled: model.detailsReady) {
                model.continueToVerify()
            }
        case .verify:
            AuthHeading(title: Text("signIn.team.hello \(invite.businessName)"))
            steps(current: 1)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(verbatim: AuthInput.collapse(model.name)).font(.headline).foregroundStyle(BrandColor.ink)
                Text(verbatim: PhoneText.format(AuthInput.phone(model.phone)))
                    .font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            if let hint = model.hint {
                AuthHint(text: Text("signIn.team.sent \(Bidi.ltr(hint))"))
                AuthCodeField(title: "employee.code", text: $model.code)
            }
            if let problem = model.problem { AuthProblemBanner(error: problem, webFallback: fallback) }
            if model.hint == nil {
                AuthPrimaryButton(title: Text("employee.sendCode"), busy: model.busy, enabled: model.canSend) {
                    Task { await model.sendCode() }
                }
            } else {
                AuthPrimaryButton(title: Text("signIn.team.send"), busy: model.busy, enabled: model.canVerify) {
                    Task { await model.register(into: app.session) }
                }
            }
            Button("signIn.team.back") { model.backToDetails() }
                .buttonStyle(.glass)
                .frame(maxWidth: .infinity)
                // "Next" leads here: the code goes out at once.
                .autoSendCode(for: AutoSend.mobile(model.phone, when: model.hint == nil)) { await model.sendCode() }
        case .done:
            AuthDoneCard(title: Text("signIn.team.doneTitle"), message: Text("signIn.team.doneBody \(invite.businessName)"),
                         symbol: "clock.fill")
            AuthPrimaryButton(title: Text("action.close"), busy: false, enabled: true) { app.authLink = nil }
        }
    }

    private func steps(current: Int) -> some View {
        HStack(spacing: Space.s3) {
            stepChip(index: 0, title: Text("signIn.team.stepDetails"), current: current)
            stepChip(index: 1, title: Text("signIn.team.stepVerify"), current: current)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("signIn.team.stepsLabel"))
    }

    private func stepChip(index: Int, title: Text, current: Int) -> some View {
        HStack(spacing: Space.s1) {
            Image(systemName: index < current ? "checkmark.circle.fill" : (index == current ? "\(index + 1).circle.fill" : "\(index + 1).circle"))
                .foregroundStyle(index <= current ? BrandColor.meadow : BrandColor.inkMuted)
            title
                .font(.subheadline.weight(index == current ? .semibold : .regular))
                .foregroundStyle(index == current ? BrandColor.ink : BrandColor.inkMuted)
        }
    }

    private var photoPicker: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("signIn.team.photo").font(.subheadline.weight(.semibold)).foregroundStyle(BrandColor.ink)
            HStack(spacing: Space.s3) {
                Group {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFill()
                    } else {
                        Image(systemName: "camera")
                            .font(.title2)
                            .foregroundStyle(BrandColor.inkMuted)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(BrandColor.surfaceSunken)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(.circle)
                .accessibilityHidden(true)
                PhotosPicker(selection: $pick, matching: .images) {
                    Label(preview == nil ? LocalizedStringKey("signIn.team.photoAdd") : LocalizedStringKey("signIn.team.photoChange"),
                          systemImage: "photo")
                }
                .buttonStyle(.glass)
                if preview != nil {
                    Button {
                        preview = nil
                        model.photo = nil
                        pick = nil
                    } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("signIn.team.photoRemove"))
                }
            }
            AuthHint(text: Text("signIn.team.photoHint"))
        }
    }

    /// The picked photo, shrunk to a JPEG well under the API's 5 MB.
    private func load(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = PhotoEncoding.jpeg(image, maxSide: 1200)
        else { return }
        preview = image
        model.photo = jpeg
    }
}
