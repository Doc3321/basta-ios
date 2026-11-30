import EponaKit
import SwiftUI

// Shared pieces of the sign-in flows beyond the password (SMS code, reset, invites): the
// problem banner with the flows' own problem copy, the captcha note, the business's brand header
// on join links, and the text fields in the sign-in screen's style.

/// Problem copy of the flows here (the web's `problems.json` keys), then the app-wide copy.
enum AuthProblemCopy {
    static let byKey: [String: LocalizedStringResource] = [
        "captcha-failed": "signIn.problem.captcha",
        "token-expired": "signIn.problem.tokenExpired",
        "invite-invalid": "signIn.problem.inviteInvalid",
        "partner-admin-account": "signIn.problem.partnerAdmin",
        "join-request-exists": "signIn.problem.joinRequestExists",
        "otp-rate-limited": "signIn.problem.otpRateLimited",
        "otp-delivery": "signIn.problem.otpDelivery",
        "bad-phone": "signIn.problem.badPhone",
        "signin-phone-taken": "signIn.problem.phoneTaken",
        "file-type": "signIn.problem.fileType",
        "file-too-large": "signIn.problem.fileTooLarge",
        "contrast": "signIn.problem.contrast",
        "sms-required": "signIn.problem.smsRequired",
        "mfa-required": "signIn.problem.mfaRequired",
    ]

    static func text(for error: APIError) -> LocalizedStringResource? {
        guard let key = error.problem?.key else { return nil }
        return byKey[key]
    }
}

/// `ProblemBanner` with this area's problem copy. When the API's bot check (Turnstile) refuses
/// the app, which can't show the widget, it says so and offers the same step on the web.
struct AuthProblemBanner: View {
    @Environment(\.openURL) private var openURL
    let error: APIError
    /// The web page that does the same step (shown only for a captcha refusal).
    var webFallback: URL? = nil
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let copy = AuthProblemCopy.text(for: error) {
                HStack(alignment: .top, spacing: Space.s3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(BrandColor.danger)
                    Text(copy)
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let retry {
                        Button("action.retry", action: retry)
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                }
                .padding(Space.s3)
                .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                .accessibilityElement(children: .combine)
            } else {
                ProblemBanner(error: error, retry: retry)
            }
            if AuthInput.isCaptchaFailure(error), let webFallback {
                Text("signIn.captcha.note")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                Button {
                    openURL(webFallback)
                } label: {
                    Label("signIn.captcha.web", systemImage: "safari")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
            }
        }
    }
}

/// A full-screen flow on the backdrop: scrollable column, the width of the sign-in screen.
struct AuthColumn<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) { content }
                    .padding(.horizontal, Space.s6)
                    .padding(.vertical, Space.s6)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

/// A title and a line under it.
struct AuthHeading: View {
    let title: Text
    var subtitle: Text? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            title
                .font(.title.weight(.bold))
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                subtitle
                    .font(.body)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Join links show the business's own name and logo, no Epona branding (like the web's `so-join__brand`).
struct JoinBrandHeader: View {
    @Environment(AppModel.self) private var app
    let business: String
    let logoURL: String?
    @State private var logo: UIImage?

    var body: some View {
        HStack(spacing: Space.s3) {
            Group {
                if let logo {
                    Image(uiImage: logo).resizable().scaledToFill()
                } else {
                    Text(verbatim: business.trimmingCharacters(in: .whitespaces).first.map(String.init) ?? "?")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(BrandColor.meadow)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(BrandColor.meadowSoft)
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityHidden(true)
            Text(verbatim: business)
                .font(.title3.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
        }
        .task(id: logoURL) {
            guard let logoURL, !logoURL.isEmpty else { return }
            logo = await app.signedImage(logoURL)
        }
    }
}

/// The primary action with its spinner.
struct AuthPrimaryButton: View {
    @Environment(Theme.self) private var theme
    let title: Text
    let busy: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s2) {
                if busy { ProgressView().tint(theme.onAccent) }
                title
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .disabled(busy || !enabled)
    }
}

/// Phone, code and password fields in the sign-in style (left-to-right digits).
struct AuthPhoneField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var disabled = false

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.phonePad)
            .textContentType(.telephoneNumber)
            .environment(\.layoutDirection, .leftToRight)
            .disabled(disabled)
            .foregroundStyle(disabled ? BrandColor.inkMuted : BrandColor.ink)
            .fieldStyle()
    }
}

struct AuthCodeField: View {
    let title: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .font(.system(.title2, design: .rounded).monospacedDigit())
            .environment(\.layoutDirection, .leftToRight)
            .fieldStyle()
            .onChange(of: text) { _, value in
                let clean = AuthInput.code(value)
                if clean != value { text = clean }
            }
    }
}

struct AuthPasswordField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    /// `.newPassword` lets iOS suggest a strong one.
    var isNew = true
    @State private var shown = false

    var body: some View {
        HStack {
            Group {
                if shown {
                    TextField(title, text: $text)
                } else {
                    SecureField(title, text: $text)
                }
            }
            .textContentType(isNew ? .newPassword : .password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Button {
                shown.toggle()
            } label: {
                Image(systemName: shown ? "eye.slash" : "eye")
                    .foregroundStyle(BrandColor.inkMuted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(shown ? Text("field.hidePassword") : Text("field.showPassword"))
        }
        .fieldStyle()
    }
}

/// A short helper line under a field; red when it's an error.
struct AuthHint: View {
    let text: Text
    var error = false

    var body: some View {
        text
            .font(.footnote)
            .foregroundStyle(error ? BrandColor.danger : BrandColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A calm confirmation block (done states).
struct AuthDoneCard: View {
    let title: Text
    let message: Text
    var symbol = "checkmark.circle.fill"

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(BrandColor.success)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                title.font(.headline).foregroundStyle(BrandColor.ink)
                message.font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }
}
