import AuthenticationServices
import EponaKit
import SwiftUI

/// The office sign-in: email + password (the same `POST /v1/auth/login` as the web), "Continue
/// with Google" and Sign in with Apple (existing accounts only), then the second factor; stand
/// employees switch to their phone sign-in. New businesses are opened on the web; this app signs
/// in only.
struct SignInView: View {
    @State private var employee = false

    var body: some View {
        if employee {
            EmployeeSignInView { employee = false }
                .transition(.opacity)
        } else {
            OfficeSignInView { employee = true }
                .transition(.opacity)
        }
    }
}

struct OfficeSignInView: View {
    let employee: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    @Environment(\.openURL) private var openURL
    @State private var webPage: WebPage?
    /// Forgot password, in the app (`PasswordResetFlow`).
    @State private var forgot = false
    /// The office SMS-code sign-in instead of the password (when the API sends SMS).
    @State private var method: Method = .password
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @FocusState private var field: Field?

    enum Field { case email, password }
    enum Method: Hashable { case password, sms }

    var body: some View {
        let session = app.session
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    BrandMark()
                        .padding(.top, Space.s12)
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("signIn.title")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(BrandColor.ink)
                        Text("signIn.subtitle")
                            .font(.body)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    if session.smsSignIn {
                        Picker("signIn.method.label", selection: $method) {
                            Text("signIn.method.password").tag(Method.password)
                            Text("signIn.method.sms").tag(Method.sms)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: method) { _, _ in session.problem = nil }
                    }
                    if session.smsSignIn && method == .sms {
                        SmsSignInForm()
                        // Google / Apple refusals land on the session.
                        if let problem = session.problem { ProblemBanner(error: problem) }
                    } else {
                    VStack(spacing: Space.s3) {
                        TextField("field.emailOrPhone", text: $email)
                            .accessibilityIdentifier("signIn.email")
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($field, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { field = .password }
                            .environment(\.layoutDirection, .leftToRight)
                            .fieldStyle()
                        HStack {
                            Group {
                                if showPassword {
                                    TextField("field.password", text: $password)
                                } else {
                                    SecureField("field.password", text: $password)
                                }
                            }
                            .textContentType(.password)
                            .accessibilityIdentifier("signIn.password")
                            .focused($field, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(submit)
                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                            .accessibilityLabel(showPassword ? Text("field.hidePassword") : Text("field.showPassword"))
                        }
                        .fieldStyle()
                    }
                    if let problem = session.problem {
                        ProblemBanner(error: problem)
                        if session.noAccount {
                            Button {
                                openURL(app.environment.officeWeb.appendingPathComponent("signup"))
                            } label: {
                                Label("signIn.noAccount.open", systemImage: "safari")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    Button(action: submit) {
                        HStack {
                            if session.busy { ProgressView().tint(theme.onAccent) }
                            Text("signIn.submit")
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .accessibilityIdentifier("signIn.submit")
                    .disabled(session.busy || email.isEmpty || password.isEmpty)
                    .sensoryFeedback(.error, trigger: session.problem != nil) { _, new in new }
                    }

                    if session.providers.any {
                        ProviderButtons(providers: session.providers)
                    }

                    HStack {
                        Button("signIn.forgot") { forgot = true }
                        Spacer()
                        // Opening a business happens in Safari, outside the app: the web office
                        // holds the plans (App Store guideline 3.1.1).
                        Button("signIn.openBusiness") {
                            openURL(app.environment.officeWeb.appendingPathComponent("signup"))
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)

                    Button(action: employee) {
                        Label("signIn.employee", systemImage: "iphone.and.arrow.forward")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.glass)
                }
                .padding(.horizontal, Space.s6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { field = .email }
        .task { await app.session.loadProviders() }
        .sheet(item: $webPage) { page in
            SafariSheet(url: page.url).ignoresSafeArea()
        }
        .sheet(isPresented: $forgot) {
            PasswordResetFlow { forgot = false }
        }
    }

    private func submit() {
        guard !email.isEmpty, !password.isEmpty else { return }
        Task { await app.session.signIn(email: email, password: password) }
    }
}

/// The app's mark: the Basta AI icon artwork in a rounded tile.
struct BrandMark: View {
    var body: some View {
        HStack(spacing: Space.s3) {
            Image("BastaLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)
            Text("brand.name")
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(BrandColor.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Text fields on a raised surface with a visible border (inputs aren't glass).
    func fieldStyle() -> some View {
        padding(.horizontal, Space.s4)
            .frame(minHeight: 52)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong.opacity(0.6), lineWidth: 1))
    }
}
