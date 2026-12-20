import EponaKit
import SwiftUI

/// The office sign-in with a texted code (`SmsLoginForm.tsx`): the mobile verified on the
/// account → a 6-digit code → a session. An authenticator-app account still asks for its code
/// next (the usual second-factor screen); an SMS second factor on that number is in.
struct SmsSignInForm: View {
    @Environment(AppModel.self) private var app

    var body: some View { SmsSignInHost(api: app.api) }
}

private struct SmsSignInHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: SmsSignInModel
    @FocusState private var focused: Bool

    init(api: APIClient) { _model = State(initialValue: SmsSignInModel(api: api)) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if !model.sent {
                Text("signIn.sms.intro")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AuthPhoneField(title: "signIn.sms.phone", text: $model.phone, disabled: model.sent)
                .focused($focused)
            if !model.sent {
                AuthHint(text: Text("signIn.sms.phoneHint"))
            }
            if let hint = model.hint {
                AuthHint(text: Text("signIn.sms.sent \(Bidi.ltr(hint))"))
                AuthCodeField(title: "signIn.sms.code", text: $model.code)
                    .onChange(of: model.code) { _, value in
                        if value.count == 6 { verify() }
                    }
                AuthHint(text: Text("signIn.sms.codeHint"))
            }
            if let problem = model.problem {
                AuthProblemBanner(error: problem, webFallback: app.environment.officeWeb.appendingPathComponent("login"))
            }
            AuthPrimaryButton(
                title: model.sent ? Text("signIn.sms.submit") : Text("signIn.sms.send"),
                busy: model.busy,
                enabled: model.sent ? model.canVerify : model.canSend
            ) {
                model.sent ? verify() : send()
            }
            .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
            if model.sent {
                AuthHint(text: Text("signIn.sms.noCode"))
                Button("signIn.sms.other") { model.startOver() }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
        .onAppear { focused = true }
        .autoSendCode(for: AutoSend.mobile(model.phone, when: !model.sent)) { await model.start() }
    }

    private func send() {
        Task { await model.start() }
    }

    private func verify() {
        Task { await model.verify(into: app.session) }
    }
}
