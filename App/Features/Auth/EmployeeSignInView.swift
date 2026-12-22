import EponaKit
import SwiftUI

/// Stand employees sign in with the phone number the owner registered and a texted code
/// (`POST /v1/station/auth/start|verify` on the back-office host). The answer is the same
/// whether or not the number belongs to an employee, so the screen never says which.
struct EmployeeSignInView: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    let back: () -> Void
    @State private var phone = ""
    @State private var code = ""
    @FocusState private var focused: Bool

    var body: some View {
        let session = app.session
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    BrandMark().padding(.top, Space.s12)
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("employee.title")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(BrandColor.ink)
                        Text(session.phoneCodeSent ? LocalizedStringKey("employee.codeSubtitle") : LocalizedStringKey("employee.subtitle"))
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    if session.phoneCodeSent {
                        TextField("employee.code", text: $code)
                            .keyboardType(.numberPad)
                            .ltrInput(.leading)
                            .textContentType(.oneTimeCode)
                            .font(.system(.title2, design: .rounded).monospacedDigit())
                            .focused($focused)
                            .fieldStyle()
                            .onChange(of: code) { _, value in
                                if value.filter(\.isNumber).count == 6 { verify() }
                            }
                    } else {
                        TextField("employee.phone", text: $phone)
                            .keyboardType(.phonePad)
                            .ltrInput(.leading)
                            .textContentType(.telephoneNumber)
                            .focused($focused)
                            .fieldStyle()
                    }
                    if let problem = session.problem { ProblemBanner(error: problem) }
                    Button {
                        session.phoneCodeSent ? verify() : start()
                    } label: {
                        HStack {
                            if session.busy { ProgressView().tint(theme.onAccent) }
                            Text(session.phoneCodeSent ? LocalizedStringKey("employee.signIn") : LocalizedStringKey("employee.sendCode"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .disabled(session.busy || (session.phoneCodeSent ? code.filter(\.isNumber).count < 6 : phone.filter(\.isNumber).count < 9))
                    if !session.phoneCodeSent, session.providers.any {
                        // "Continue with Google" with the Gmail the owner added (Apple next to
                        // it, guideline 4.8; the same address works there too).
                        ProviderButtons(providers: session.providers)
                    }
                    HStack {
                        if session.phoneCodeSent {
                            Button("employee.resend") { start() }
                                .disabled(session.busy)
                            Spacer()
                            Button("employee.otherNumber") {
                                code = ""
                                session.resetPhoneSignIn()
                            }
                        } else {
                            Button("employee.officeSignIn") {
                                session.resetPhoneSignIn()
                                back()
                            }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, Space.s6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { focused = true }
        .task { await app.session.loadProviders() }
        // The whole number typed: the code goes out by itself.
        .autoSendCode(for: AutoSend.mobile(phone, when: !session.phoneCodeSent)) {
            await app.session.startPhoneSignIn(phone: phone)
        }
    }

    private func start() {
        Task { await app.session.startPhoneSignIn(phone: phone) }
    }

    private func verify() {
        Task {
            await app.session.verifyPhoneSignIn(phone: phone, code: code)
            // Refused: clear it, so the next code (typed or filled in) verifies by itself.
            // Accepted already (only the answer was lost): the code stays, "sign in" goes on.
            if app.session.problem != nil, !app.session.phoneVerified { code = "" }
        }
    }
}
