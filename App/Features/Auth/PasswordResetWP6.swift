import EponaKit
import SwiftUI

/// Forgot password, natively (`PasswordResetForms.tsx`): the account's email or verified mobile
/// → the texted 6-digit code and a new password (`/password/forgot` → `/password/reset/sms`). The
/// emailed reset link (`/reset-password?token=…`, a universal link) opens the new-password step
/// with its token (`/password/reset`). Both sign out every session; then the person signs in.
struct PasswordResetFlow: View {
    @Environment(AppModel.self) private var app
    /// The emailed link's token, or nil to start from "forgot".
    var token: String? = nil
    let close: () -> Void

    var body: some View { PasswordResetHost(api: app.api, token: token, close: close) }
}

private struct PasswordResetHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: PasswordResetModel
    let close: () -> Void

    init(api: APIClient, token: String?, close: @escaping () -> Void) {
        _model = State(initialValue: PasswordResetModel(api: api, linkToken: token))
        self.close = close
    }

    var body: some View {
        NavigationStack {
            AuthColumn {
                switch model.step {
                case .ask: ask
                case .code: newPassword(withCode: true)
                case .link: newPassword(withCode: false)
                case .done: done
                }
            }
            .task { await app.session.loadProviders() }
            .navigationTitle(Text("signIn.forgot.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark", action: close)
                }
            }
            .sensoryFeedback(.success, trigger: model.step == .done) { _, new in new }
            .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
        }
    }

    private var fallback: URL { app.environment.officeWeb.appendingPathComponent("forgot-password") }

    // MARK: who is resetting

    @ViewBuilder private var ask: some View {
        AuthHeading(title: Text("signIn.forgot.title"), subtitle: Text("signIn.forgot.body"))
        TextField("signIn.forgot.identifier", text: $model.identifier)
            .textContentType(.username)
            .keyboardType(.emailAddress)
            .ltrInput(.leading)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.send)
            .onSubmit { Task { await model.requestCode() } }
            .fieldStyle()
            // A full mobile typed: the reset code goes out by itself (an email still taps).
            .autoSendCode(for: AutoSend.mobile(model.identifier)) { await model.requestCode() }
        AuthHint(text: Text("signIn.forgot.identifierHint"))
        if let problem = model.problem {
            AuthProblemBanner(error: problem, webFallback: fallback)
        }
        AuthPrimaryButton(title: Text("signIn.forgot.submit"), busy: model.busy, enabled: model.canAsk) {
            Task { await model.requestCode() }
        }
        otherWays
        Button("signIn.forgot.back", action: close)
            .font(.subheadline.weight(.medium))
            .buttonStyle(.borderless)
            .frame(maxWidth: .infinity)
    }

    // MARK: the code and the new password

    @ViewBuilder private func newPassword(withCode: Bool) -> some View {
        if withCode {
            AuthDoneCard(title: Text("signIn.forgot.sentTitle"), message: Text("signIn.forgot.sentBody"),
                         symbol: "message.fill")
            AuthCodeField(title: "signIn.reset.code", text: $model.code)
            if model.issues.contains(.code) {
                AuthHint(text: Text("signIn.reset.codeInvalid"), error: true)
            }
        } else {
            AuthHeading(title: Text("signIn.reset.title"))
        }
        AuthPasswordField(title: "signIn.reset.password", text: $model.password)
        AuthHint(text: Text("signIn.reset.passwordHint"), error: model.issues.contains(.tooShort))
        AuthPasswordField(title: "signIn.reset.confirm", text: $model.confirm)
        if model.issues.contains(.mismatch) {
            AuthHint(text: Text("signIn.reset.mismatch"), error: true)
        }
        if let problem = model.problem {
            AuthProblemBanner(error: problem, webFallback: fallback)
            if !withCode {
                // The emailed link expired or was used: ask again from here.
                Button("signIn.reset.requestNew") { model.startOver() }
                    .buttonStyle(.brandSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        AuthPrimaryButton(title: Text("signIn.reset.submit"), busy: model.busy, enabled: true) {
            Task { await model.submit() }
        }
        if withCode {
            AuthHint(text: Text("signIn.forgot.noCode"))
            otherWays
            Button("signIn.forgot.startOver") { model.startOver() }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity)
        }
    }

    /// No verified mobile on the account means no code: Google and Apple open the same account.
    @ViewBuilder private var otherWays: some View {
        if app.session.phase == .signedOut, app.session.providers.any {
            AuthHint(text: Text("signIn.forgot.otherWays"))
            ProviderButtons(providers: app.session.providers)
        }
    }

    // MARK: done

    @ViewBuilder private var done: some View {
        AuthDoneCard(title: Text("signIn.reset.doneTitle"), message: Text("signIn.reset.doneBody"))
        AuthPrimaryButton(title: Text("signIn.reset.login"), busy: false, enabled: true, action: close)
    }
}
