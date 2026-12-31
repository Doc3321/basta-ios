import EponaKit
import SwiftUI

/// The second step of a sign-in: a code from the authenticator app, or one texted to the phone
/// on the account. One-time-code autofill fills it from Messages.
struct SecondFactorView: View {
    @Environment(AppModel.self) private var app
    @State private var code = ""
    @State private var method: MfaMethod = .app
    @FocusState private var focused: Bool

    var body: some View {
        let session = app.session
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                        .padding(.top, Space.s12)
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("mfa.verifyTitle").font(.largeTitle.weight(.bold)).foregroundStyle(BrandColor.ink)
                        Text(method == .sms ? LocalizedStringKey("mfa.verifyBodySms") : LocalizedStringKey("mfa.verifyBody"))
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    if session.hasApp && session.hasSms {
                        Picker("mfa.method", selection: $method) {
                            Text("mfa.methodApp").tag(MfaMethod.app)
                            Text("mfa.methodSms").tag(MfaMethod.sms)
                        }
                        .pickerStyle(.segmented)
                    }
                    if method == .sms {
                        Button {
                            Task { await session.sendSmsCode() }
                        } label: {
                            Label(session.smsHint == nil ? LocalizedStringKey("mfa.sendCode") : LocalizedStringKey("mfa.resend"), systemImage: "message")
                        }
                        .buttonStyle(.brandSecondary)
                        .accessibilityIdentifier("mfa.sendCode")
                        if let hint = session.smsHint {
                            Text("mfa.smsSent \(Bidi.ltr(hint))")
                                .font(.footnote)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    CodeField(code: $code)
                        .focused($focused)
                    if let problem = session.problem { ProblemBanner(error: problem) }
                    Button {
                        Task { await session.verify(code: code) }
                    } label: {
                        Text("mfa.verifySubmit").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.brandPrimary)
                    .controlSize(.extraLarge)
                    .disabled(code.filter(\.isNumber).count < 6 || session.busy)
                    Button("mfa.signOut") { Task { await app.signOut() } }
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Space.s6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            method = session.hasApp ? .app : .sms
            focused = true
        }
        .onChange(of: code) { _, new in
            if new.filter(\.isNumber).count == 6 {
                Task {
                    await session.verify(code: new)
                    if session.problem != nil { code = "" }
                }
            }
        }
        // SMS chosen (or the only factor): the code goes out as the screen opens, no tap.
        .autoSendCode(for: method == .sms && session.smsHint == nil ? "mfa" : nil) {
            await app.session.sendSmsCode()
        }
    }
}

/// Six digits, big and spaced, always left-to-right.
struct CodeField: View {
    @Binding var code: String

    var body: some View {
        TextField("mfa.code", text: $code)
            .accessibilityIdentifier("mfa.code")
            .keyboardType(.numberPad)
            .ltrInput(.center)
            .textContentType(.oneTimeCode)
            .font(.system(size: 32, weight: .semibold, design: .monospaced))
            .fieldStyle()
            .onChange(of: code) { _, new in
                let digits = String(new.filter(\.isNumber).prefix(6))
                if digits != new { code = digits }
            }
    }
}

/// The account has no second factor yet; the office requires one. Authenticator app (the
/// otpauth link opens the installed app) or SMS to an Israeli mobile.
struct SetupSecondFactorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var method: MfaMethod = .app
    @State private var phone = ""
    @State private var code = ""

    var body: some View {
        let session = app.session
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("mfa.setupTitle").font(.largeTitle.weight(.bold)).foregroundStyle(BrandColor.ink)
                        Text("mfa.setupBody").foregroundStyle(BrandColor.inkMuted)
                    }
                    .padding(.top, Space.s12)
                    Picker("mfa.method", selection: $method) {
                        Text("mfa.methodApp").tag(MfaMethod.app)
                        Text("mfa.methodSms").tag(MfaMethod.sms)
                    }
                    .pickerStyle(.segmented)

                    if method == .app {
                        if let setup = session.appSetup {
                            Card {
                                Button {
                                    if let url = URL(string: setup.otpauthUri) { openURL(url) }
                                } label: {
                                    Label("mfa.openAuthenticator", systemImage: "key.viewfinder")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.brandSecondary)
                                Text("mfa.secretLabel").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                                Text(setup.secret)
                                    .font(.system(.body, design: .monospaced))
                                    .textSelection(.enabled)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                            CodeField(code: $code)
                            Button {
                                Task { await session.verify(code: code) }
                            } label: {
                                Text("mfa.verify").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.brandPrimary)
                            .controlSize(.extraLarge)
                            .disabled(code.count < 6 || session.busy)
                        } else if session.appSetupFailed {
                            Button {
                                Task { await session.startAppSetup() }
                            } label: {
                                Text("action.retry").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.brandPrimary)
                            .controlSize(.extraLarge)
                            .accessibilityIdentifier("mfa.retrySetup")
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                                .task { await session.startAppSetup() }
                        }
                    } else {
                        TextField("mfa.phone", text: $phone)
                            .keyboardType(.phonePad)
                            .ltrInput(.leading)
                            .textContentType(.telephoneNumber)
                            .fieldStyle()
                        Button {
                            Task { await session.startSmsSetup(phone: phone) }
                        } label: {
                            Text(session.smsHint == nil ? LocalizedStringKey("mfa.sendCode") : LocalizedStringKey("mfa.resend")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.brandSecondary)
                        .disabled(phone.count < 9 || session.busy)
                        if session.smsHint != nil {
                            CodeField(code: $code)
                            Button {
                                Task { await session.confirmSmsSetup(phone: phone, code: code) }
                            } label: {
                                Text("mfa.verify").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.brandPrimary)
                            .controlSize(.extraLarge)
                            .disabled(code.count < 6 || session.busy)
                        }
                    }
                    if let problem = session.problem { ProblemBanner(error: problem) }
                    Button("mfa.signOut") { Task { await app.signOut() } }
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Space.s6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        // A full mobile typed: text the setup code at once.
        .autoSendCode(for: AutoSend.mobile(phone, when: method == .sms && session.smsHint == nil)) {
            await app.session.startSmsSetup(phone: phone)
        }
    }
}
