import Foundation
import Testing
@testable import EponaKit

@Suite("Google and Apple sign-in")
struct FederatedSignInTests {
    @Test func pkceMatchesTheRFC7636Example() {
        // RFC 7636, appendix B.
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(PKCE.method == "S256")
    }

    @Test func generatedVerifiersAreFreshAndUrlSafe() {
        let a = PKCE.generate(), b = PKCE.generate()
        #expect(a.verifier != b.verifier)
        #expect(a.verifier.count == 43)
        #expect(a.challenge.count == 43)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        #expect(a.verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
        #expect(a.challenge == PKCE.challenge(for: a.verifier))
    }

    @Test func appleNonceIsHashedAsHexSha256() {
        // SHA-256("abc"), FIPS 180-2.
        #expect(AppleNonce(raw: "abc").hashed == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let nonce = AppleNonce.generate()
        #expect(nonce.raw != AppleNonce.generate().raw)
        #expect(nonce.hashed.count == 64)
    }

    @Test func startUrlCarriesTheChallengeOnly() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let url = GoogleHandoff.startURL(environment: .production, pkce: pkce)
        #expect(url.absoluteString == "https://app.eponaapp.com/api/v1/auth/google/start?native=ios&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256")
        #expect(!url.absoluteString.contains(pkce.verifier))
    }

    @Test func callbackParsing() {
        #expect(GoogleHandoff.parse(URL(string: "epona-business://auth/google?code=abc123")!) == .code("abc123"))
        #expect(GoogleHandoff.parse(URL(string: "epona-business://auth/google?error=cancelled")!) == .failed("cancelled"))
        #expect(GoogleHandoff.parse(URL(string: "epona-business://auth/google")!) == .failed("failed"))
        #expect(GoogleHandoff.parse(URL(string: "other-app://auth/google?code=abc")!) == .failed("failed"))
        #expect(GoogleHandoff.parse(URL(string: "epona-business://auth/apple?code=abc")!) == .failed("failed"))
        #expect(GoogleHandoff.problem(for: "cancelled") == nil)
        #expect(GoogleHandoff.problem(for: "unavailable")?.problem?.key == "google-unavailable")
        #expect(GoogleHandoff.problem(for: "expired")?.problem?.key == "google-failed")
    }

    @Test func providerButtonsFollowTheOptions() throws {
        let decode = { (body: String) in
            try APICoding.decoder().decode(AuthOptionsOut.self, from: Data(body.utf8))
        }
        let off = SignInProviders(try decode(#"{"apple":false,"google":false,"sms":true}"#))
        #expect(!off.google && !off.apple && !off.any)
        let both = SignInProviders(try decode(#"{"apple":true,"google":true,"sms":true}"#))
        #expect(both.google && both.apple)
        let appleOnly = SignInProviders(try decode(#"{"apple":true,"google":false,"sms":false}"#))
        #expect(appleOnly.apple && !appleOnly.google)
        // Guideline 4.8 (App Store builds): never Google without Sign in with Apple next to it.
        let options = try decode(#"{"apple":false,"google":true,"sms":false}"#)
        let googleOnly = SignInProviders(options, requireApple: true)
        #expect(!googleOnly.google && !googleOnly.any)
        // Debug builds show Google on its own.
        let debugGoogle = SignInProviders(options, requireApple: false)
        #expect(debugGoogle.google && !debugGoogle.apple)
        #expect(SignInProviders(nil) == .none)
    }
}

@MainActor
@Suite("Session: Google and Apple")
struct FederatedSessionTests {
    @Test func googleCodeIsRedeemedWithTheVerifier() async {
        let t = MockTransport()
        t.on("GET", "/v1/auth/options", .json(200, #"{"apple":true,"google":true,"sms":true}"#))
        t.on("POST", "/v1/auth/native/exchange", .json(200, Sample.me(mfa: "verify")))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        #expect(session.providers == .none)
        await session.loadProviders()
        #expect(session.providers.google && session.providers.apple)

        let pkce = PKCE.generate()
        await session.finishGoogleSignIn(callback: URL(string: "epona-business://auth/google?code=one-time")!, pkce: pkce)
        #expect(session.phase == .secondFactor)
        let sent = json(t.requests(to: "/v1/auth/native/exchange").first!)
        #expect(sent["code"] as? String == "one-time")
        #expect(sent["code_verifier"] as? String == pkce.verifier)
    }

    @Test func noAccountOffersOpeningABusiness() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/native/exchange", problem(404, "google-no-account"))
        t.on("POST", "/v1/auth/apple", problem(404, "apple-no-account"))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.finishGoogleSignIn(callback: URL(string: "epona-business://auth/google?code=x")!, pkce: .generate())
        #expect(session.noAccount)
        #expect(session.phase != .signedIn)
        await session.signInWithApple(identityToken: "token", nonce: AppleNonce(raw: "raw-nonce"))
        #expect(session.noAccount)
        let apple = json(t.requests(to: "/v1/auth/apple").first!)
        #expect(apple["identity_token"] as? String == "token")
        #expect(apple["nonce"] as? String == "raw-nonce")
    }

    @Test func cancelledSheetSaysNothing() async {
        let t = MockTransport()
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.finishGoogleSignIn(callback: URL(string: "epona-business://auth/google?error=cancelled")!, pkce: .generate())
        #expect(session.problem == nil)
        #expect(t.requests.isEmpty)
        await session.finishGoogleSignIn(callback: URL(string: "epona-business://auth/google?error=expired")!, pkce: .generate())
        #expect(session.problem?.problem?.key == "google-failed")
    }

    @Test func appleSignInLandsInSetupWhenNoSecondFactor() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/apple", .json(200, Sample.me(mfa: "setup")))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.signInWithApple(identityToken: "token", nonce: .generate())
        #expect(session.phase == .setupSecondFactor)
    }
}
