import Foundation
import Observation

/// Sign-in exactly like the web office (`app/modules/auth/router.py`): email + password, then the
/// second factor (authenticator app or a texted code), or its first setup. The session is the
/// office cookie; switching business is `POST /v1/auth/switch-business`.
@MainActor
@Observable
public final class SessionModel {
    public enum Phase: Equatable, Sendable {
        case restoring
        case signedOut
        /// Password accepted; the account has a second factor to enter.
        case secondFactor
        /// Password accepted; the account has no second factor yet (required for the office).
        case setupSecondFactor
        case signedIn
    }

    public private(set) var phase: Phase = .restoring
    public private(set) var me: MeOut?
    public private(set) var busy = false
    public var problem: APIError?
    /// Signed in from the Keychain copy because the network was down (the till keeps working).
    public private(set) var offline = false
    /// Where a texted code went ("•••• 4567"), after `sendSmsCode`.
    public private(set) var smsHint: String?
    public private(set) var appSetup: MfaSetupOut?
    /// Employee sign-in: a code was texted to this phone (the API answers the same either way).
    public private(set) var phoneCodeSent = false

    /// The texted code was accepted but the answer after it was lost: "sign in" goes on from there.
    public private(set) var phoneVerified = false
    /// The authenticator key couldn't be prepared: the setup screen offers "try again".
    public private(set) var appSetupFailed = false
    private var preparingApp = false

    private let api: APIClient
    private let store: any SecureStore
    private let onSignOut: @MainActor () async -> Void

    public init(api: APIClient, store: any SecureStore, onSignOut: @escaping @MainActor () async -> Void = {}) {
        self.api = api
        self.store = store
        self.onSignOut = onSignOut
    }

    public var capabilities: Capabilities { Capabilities(business: me?.business) }
    public var business: ActiveBusinessOut? { me?.business }
    public var businesses: [BusinessOut] { me?.businesses ?? [] }
    public var methods: [MfaMethod] { me?.user.mfaMethods ?? [.app] }
    public var hasSms: Bool { methods.contains(.sms) }
    public var hasApp: Bool { methods.contains(.app) }

    private static let meKey = "session.me"

    /// While the app runs on the kept copy of `me`: asks again every few seconds, so the offline
    /// look goes by itself once the network is back.
    public func watchOffline(every interval: Duration = .seconds(15)) async {
        while !Task.isCancelled, offline {
            try? await Task.sleep(for: interval)
            if Task.isCancelled || !offline { return }
            if (try? await api.send(API.getMe())) != nil { offline = false }
        }
    }

    /// App launch: ask the API who we are with the restored cookie.
    public func restore() async {
        do {
            let me = try await api.send(API.getMe())
            apply(me)
            offline = false
        } catch .unauthenticated {
            // Ended while the app was closed: what waits on the phone is still theirs.
            if let last = cachedMe() { keepUnsentOwner(last) }
            phase = .signedOut
        } catch {
            // No answer, or the server answered with something other than "signed out" (a 5xx
            // while it restarts, a body that didn't decode): a valid session stays signed in on
            // the last `me` instead of dropping to the sign-in screen.
            if let cached = cachedMe(), cached.mfa == .ok {
                self.me = cached
                phase = .signedIn
                offline = true
            } else {
                phase = .signedOut
            }
        }
    }

    /// The API answered again (a flush or a refresh went through): the offline look goes.
    public func markOnline() {
        offline = false
    }

    public func signIn(email: String, password: String) async {
        await run {
            // One field: an email, or the phone of an account without one (partners).
            let me = try await self.api.send(API.login(LoginIn(
                identifier: email, password: password)))
            self.apply(me)
        }
    }

    /// Which provider buttons to show (`GET /v1/auth/options`); none until it answers.
    public private(set) var providers: SignInProviders = .none
    /// The deployment sends SMS codes (`AuthOptionsOut.sms`): the office SMS-code sign-in shows.
    public private(set) var smsSignIn = false

    /// Asks until the API answers (offline at launch, a blip): 1 s, 2 s, 4 s … up to 30 s apart,
    /// so the Apple / Google buttons appear without leaving the screen. Stops when the screen's
    /// task is cancelled.
    public func loadProviders() async {
        var pause = 1
        while !Task.isCancelled {
            if let options = try? await api.send(API.getAuthOptions()) {
                providers = SignInProviders(options)
                smsSignIn = options.sms
                return
            }
            try? await Task.sleep(for: .seconds(pause))
            pause = min(pause * 2, 30)
        }
    }

    /// The Google sheet came back to `epona-business://auth/google`: redeem the one-time code
    /// with this flow's PKCE verifier. The session cookie lands in the API client's cookie jar
    /// (mirrored to the Keychain), then the usual second-factor phases follow.
    public func finishGoogleSignIn(callback: URL, pkce: PKCE) async {
        switch GoogleHandoff.parse(callback) {
        case .code(let code):
            await run {
                let me = try await self.api.send(API.exchangeNativeSignIn(
                    NativeExchangeIn(code: code, codeVerifier: pkce.verifier)))
                self.apply(me)
            }
        case .failed(let reason):
            problem = GoogleHandoff.problem(for: reason)
        }
    }

    /// Sign in with Apple: the identity token and the raw nonce whose hash the request carried.
    public func signInWithApple(identityToken: String, nonce: AppleNonce) async {
        await run {
            let me = try await self.api.send(API.signInWithApple(
                AppleSignInIn(identityToken: identityToken, nonce: nonce.raw)))
            self.apply(me)
        }
    }

    /// The sheet or Apple's dialog failed before reaching the API (not a cancel).
    public func showProviderFailure(_ provider: String) {
        problem = .problem(Problem(type: "urn:epona:problem:\(provider)-failed", title: "Failed", status: 400))
    }

    /// No office account for that Google or Apple email: the screen offers "open a business".
    public var noAccount: Bool { SignInProviders.isNoAccount(problem) }

    /// Stand employees: phone → SMS code → a staff session, on the back-office host
    /// (`POST /v1/station/auth/start|verify`). The code to the number the owner registered is
    /// the sign-in, so there's no second factor after it.
    public func startPhoneSignIn(phone: String) async {
        await run {
            _ = try await self.api.send(API.startStationLogin(StationAuthStartIn(phone: phone.filter { $0.isNumber || $0 == "+" })))
            self.phoneCodeSent = true
        }
    }

    public func verifyPhoneSignIn(phone: String, code: String) async {
        await run {
            // The code works once: after it was accepted, a retry only reads who signed in.
            if !self.phoneVerified {
                _ = try await self.api.send(API.verifyStationLogin(StationAuthVerifyIn(
                    phone: phone.filter { $0.isNumber || $0 == "+" }, code: code.filter(\.isNumber))))
                self.phoneVerified = true
            }
            let me = try await self.api.send(API.getMe())
            self.phoneVerified = false
            self.phoneCodeSent = false
            self.apply(me)
        }
    }

    public func resetPhoneSignIn() {
        phoneCodeSent = false
        phoneVerified = false
        problem = nil
    }

    /// Texts a code to the phone on the account (InforU, `scope platform`).
    public func sendSmsCode() async {
        await run {
            let sent = try await self.api.send(API.sendSmsMfaCode())
            self.smsHint = sent.phoneHint
        }
    }

    /// The second step of a sign-in, or finishing authenticator setup.
    public func verify(code: String) async {
        let digits = code.filter(\.isNumber)
        await run {
            let out = try await self.api.send(API.verifyMfa(MfaVerifyIn(code: digits)))
            self.apply(out.me)
        }
    }

    /// Starts authenticator-app enrollment; the screen offers "open in authenticator" with the
    /// otpauth link and the secret to copy.
    public func startAppSetup() async {
        guard !preparingApp else { return }
        preparingApp = true
        appSetupFailed = false
        defer { preparingApp = false }
        await run {
            self.appSetup = try await self.api.send(API.startMfaSetup())
        }
        appSetupFailed = appSetup == nil
    }

    public func startSmsSetup(phone: String) async {
        await run {
            let sent = try await self.api.send(API.startSmsMfa(MfaPhoneIn(phone: phone)))
            self.smsHint = sent.phoneHint
        }
    }

    public func confirmSmsSetup(phone: String, code: String) async {
        await run {
            let out = try await self.api.send(API.confirmSmsMfa(MfaPhoneConfirmIn(code: code.filter(\.isNumber), phone: phone)))
            self.apply(out.me)
        }
    }

    public func switchBusiness(slug: String) async {
        guard slug != me?.business?.slug else { return }
        await run {
            let me = try await self.api.send(API.switchBusiness(SwitchBusinessIn(slug: slug)))
            self.apply(me)
        }
    }

    public func signOut() async {
        _ = try? await api.send(API.logout())
        await expire()
    }

    /// The API said 401 somewhere, or the person signed out: wipe everything local. `keepUnsent`
    /// (a 401 with sales still waiting): the queue, its key and whose it is stay for their next
    /// sign-in; only the person's own sign-out deletes unsent sales.
    public func expire(keepUnsent: Bool = false) async {
        let owner = me
        let key = keepUnsent && owner != nil ? store.data(for: SecureKey.queueKey) : nil
        if key == nil { await onSignOut() }
        store.removeAll()
        if let key, let owner {
            store.set(key, for: SecureKey.queueKey)
            keepUnsentOwner(owner)
        }
        phoneVerified = false
        appSetupFailed = false
        me = nil
        appSetup = nil
        smsHint = nil
        phoneCodeSent = false
        offline = false
        problem = nil
        busy = false
        phase = .signedOut
    }

    /// Whose unsent writes are on the phone after a 401, until `forgetUnsentOwner`.
    public var unsentOwner: UnsentOwner? {
        store.data(for: SecureKey.unsentOwner).flatMap { try? APICoding.decoder().decode(UnsentOwner.self, from: $0) }
    }

    private func keepUnsentOwner(_ me: MeOut) {
        let owner = UnsentOwner(user: me.user.id, business: me.business?.id)
        if let data = try? APICoding.encoder().encode(owner) { store.set(data, for: SecureKey.unsentOwner) }
    }

    public func forgetUnsentOwner() { store.remove(SecureKey.unsentOwner) }

    func apply(_ me: MeOut) {
        self.me = me
        problem = nil
        switch me.mfa {
        case .ok:
            phase = .signedIn
            if let data = try? APICoding.encoder().encode(me) { store.set(data, for: Self.meKey) }
        case .verify:
            phase = .secondFactor
        case .setup, .unknown:
            phase = .setupSecondFactor
        }
    }

    private func cachedMe() -> MeOut? {
        store.data(for: Self.meKey).flatMap { try? APICoding.decoder().decode(MeOut.self, from: $0) }
    }

    private func run(_ work: @MainActor () async throws -> Void) async {
        busy = true
        problem = nil
        defer { busy = false }
        do {
            try await work()
        } catch {
            problem = APIError.from(error)
        }
    }
}
