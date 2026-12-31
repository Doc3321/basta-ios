import AuthenticationServices
import EponaKit
import SwiftUI

/// "Continue with Google" and Sign in with Apple under the email form. Both sign in existing
/// office accounts only (by verified email); no account is ever created from the app. Apple's
/// button is Apple's own control and style (black / white by appearance); only Google's follows
/// the design system's glass, with Google's unaltered "G" on a white tile and the "Continue with
/// Google" wording from Google's branding guidelines. Google is never shown without Apple
/// (guideline 4.8, `SignInProviders`).
struct ProviderButtons: View {
    let providers: SignInProviders
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @State private var google = GoogleWebSignIn()
    @State private var appleNonce: AppleNonce?

    var body: some View {
        VStack(spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                Rectangle().fill(BrandColor.line).frame(height: 1)
                Text("signIn.or")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                Rectangle().fill(BrandColor.line).frame(height: 1)
            }
            .accessibilityHidden(true)

            if providers.apple {
                SignInWithAppleButton(.continue) { request in
                    let nonce = AppleNonce.generate()
                    appleNonce = nonce
                    request.requestedScopes = [.email]
                    request.nonce = nonce.hashed
                } onCompletion: { result in
                    finishApple(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 52)
                .clipShape(.capsule)
                .disabled(app.session.busy)
            }

            if providers.google {
                Button(action: continueWithGoogle) {
                    HStack(spacing: Space.s3) {
                        GoogleMark()
                            .frame(width: 18, height: 18)
                            .padding(6)
                            .background(.white, in: .circle)
                        Text("signIn.google")
                            .font(.body.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.brandSecondary)
                .controlSize(.large)
                .disabled(app.session.busy)
            }
        }
    }

    private func continueWithGoogle() {
        let pkce = PKCE.generate()
        let url = GoogleHandoff.startURL(environment: app.environment, pkce: pkce)
        Task {
            switch await google.start(url: url) {
            case .success(let callback):
                await app.session.finishGoogleSignIn(callback: callback, pkce: pkce)
            case .failure(.cancelled):
                break
            case .failure(.failed):
                app.session.showProviderFailure("google")
            }
        }
    }

    private func finishApple(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken,
                  let token = String(data: data, encoding: .utf8),
                  let nonce = appleNonce
            else {
                app.session.showProviderFailure("apple")
                return
            }
            appleNonce = nil
            Task { await app.session.signInWithApple(identityToken: token, nonce: nonce) }
        case .failure(let error):
            appleNonce = nil
            if (error as? ASAuthorizationError)?.code != .canceled {
                app.session.showProviderFailure("apple")
            }
        }
    }
}

/// Google's "G" mark, drawn as vectors from Google's published sign-in logo (48 × 48 grid). Its
/// four colours are Google's and must not change (Google's branding guidelines), so they are the
/// one place in the app that doesn't come from the brand tokens.
struct GoogleMark: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 48
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }

            var red = Path()
            red.move(to: pt(24, 9.5))
            red.addCurve(to: pt(33.21, 13.1), control1: pt(27.54, 9.5), control2: pt(30.71, 10.72))
            red.addLine(to: pt(40.06, 6.25))
            red.addCurve(to: pt(24, 0), control1: pt(35.9, 2.38), control2: pt(30.47, 0))
            red.addCurve(to: pt(2.56, 13.22), control1: pt(14.62, 0), control2: pt(6.51, 5.38))
            red.addLine(to: pt(10.54, 19.41))
            red.addCurve(to: pt(24, 9.5), control1: pt(12.43, 13.72), control2: pt(17.74, 9.5))
            red.closeSubpath()

            var blue = Path()
            blue.move(to: pt(46.98, 24.55))
            blue.addCurve(to: pt(46.6, 20), control1: pt(46.98, 22.98), control2: pt(46.83, 21.46))
            blue.addLine(to: pt(24, 20))
            blue.addLine(to: pt(24, 29.02))
            blue.addLine(to: pt(36.94, 29.02))
            blue.addCurve(to: pt(32.16, 36.2), control1: pt(36.36, 31.98), control2: pt(34.68, 34.5))
            blue.addLine(to: pt(39.89, 42.2))
            blue.addCurve(to: pt(46.98, 24.55), control1: pt(44.4, 38.02), control2: pt(46.98, 31.84))
            blue.closeSubpath()

            var yellow = Path()
            yellow.move(to: pt(10.53, 28.59))
            yellow.addCurve(to: pt(9.77, 24), control1: pt(10.05, 27.14), control2: pt(9.77, 25.6))
            yellow.addCurve(to: pt(10.53, 19.41), control1: pt(9.77, 22.4), control2: pt(10.04, 20.86))
            yellow.addLine(to: pt(2.55, 13.22))
            yellow.addCurve(to: pt(0, 24), control1: pt(0.92, 16.46), control2: pt(0, 20.12))
            yellow.addCurve(to: pt(2.56, 34.78), control1: pt(0, 27.88), control2: pt(0.92, 31.54))
            yellow.addLine(to: pt(10.53, 28.59))
            yellow.closeSubpath()

            var green = Path()
            green.move(to: pt(24, 48))
            green.addCurve(to: pt(39.89, 42.19), control1: pt(30.48, 48), control2: pt(35.93, 45.87))
            green.addLine(to: pt(32.16, 36.19))
            green.addCurve(to: pt(24, 38.49), control1: pt(30.01, 37.64), control2: pt(27.24, 38.49))
            green.addCurve(to: pt(10.53, 28.58), control1: pt(17.74, 38.49), control2: pt(12.43, 34.27))
            green.addLine(to: pt(2.55, 34.77))
            green.addCurve(to: pt(24, 48), control1: pt(6.51, 42.62), control2: pt(14.62, 48))
            green.closeSubpath()

            context.fill(red, with: .color(GoogleMark.red))
            context.fill(blue, with: .color(GoogleMark.blue))
            context.fill(yellow, with: .color(GoogleMark.yellow))
            context.fill(green, with: .color(GoogleMark.green))
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    // Google's logo colours (#EA4335, #4285F4, #FBBC05, #34A853).
    static let red = Color(red: 234 / 255, green: 67 / 255, blue: 53 / 255)
    static let blue = Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255)
    static let yellow = Color(red: 251 / 255, green: 188 / 255, blue: 5 / 255)
    static let green = Color(red: 52 / 255, green: 168 / 255, blue: 83 / 255)
}
