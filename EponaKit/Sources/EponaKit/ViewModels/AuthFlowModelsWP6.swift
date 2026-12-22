import Foundation
import Observation

// The sign-in flows beyond email + password, as the web's `SmsLoginForm`, `PasswordResetForms`,
// `VerifyEmailForm`, `InviteAcceptForm`, `EmployeeJoin`, `PartnerJoin` and `TeamJoin`. Each ends
// in the same cookie session as the password sign-in (`SessionModel.adopt`), so the second-factor
// phases follow exactly as after a password.

extension SessionModel {
    /// A session the API just created outside the password screen (texted code, invite, join
    /// link): the usual phases follow (`ok` → signed in, else the second factor).
    public func adopt(_ me: MeOut) { apply(me) }
}

/// An invite link's preview: loading, ready, gone (used, cancelled or never valid) or failed.
public enum LinkLoad<Value: Sendable & Equatable>: Sendable, Equatable {
    case loading
    case ready(Value)
    case gone
    case failed(APIError)

    public var value: Value? {
        if case .ready(let v) = self { return v }
        return nil
    }

    /// 404 / 410 / `invite-invalid` mean the link can't be used; anything else may pass on retry.
    static func from(_ error: APIError) -> LinkLoad {
        if let p = error.problem, p.status == 404 || p.status == 410 || p.key == "invite-invalid" {
            return .gone
        }
        return .failed(error)
    }
}

// MARK: office sign-in with a texted code

/// The phone verified on the account → captcha → a 6-digit code → a session
/// (`POST /v1/auth/login/sms/start|verify`). A number no account has, or a
/// text that couldn't go out, is the first step's problem.
@MainActor
@Observable
public final class SmsSignInModel {
    public var phone = ""
    public var code = ""
    /// "67": the code went out to the number ending so.
    public private(set) var hint: String?
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var sent: Bool { hint != nil }
    public var canSend: Bool { !busy && AuthInput.looksLikeMobile(phone) }
    public var canVerify: Bool { !busy && AuthInput.code(code).count == 6 }

    public func start() async {
        guard canSend else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            hint = try await api.send(API.startSmsLogin(SmsLoginStartIn(phone: AuthInput.phone(phone)))).phoneHint
        } catch {
            problem = APIError.from(error)
        }
    }

    public func verify(into session: SessionModel) async {
        guard canVerify else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let me = try await api.send(API.verifySmsLogin(SmsLoginVerifyIn(
                phone: AuthInput.phone(phone), code: AuthInput.code(code))))
            session.adopt(me)
        } catch {
            problem = APIError.from(error)
            // A refused code is cleared, so the next one (typed or filled in) verifies by itself.
            code = ""
        }
    }

    public func startOver() {
        hint = nil
        code = ""
        problem = nil
    }
}

// MARK: password reset

/// Forgot password: the account's email or verified mobile → the texted code + a new password
/// (`/password/forgot` → `/password/reset/sms`); or the emailed link's token + a new password
/// (`/password/reset`). Every answer is the same whether or not the account exists.
@MainActor
@Observable
public final class PasswordResetModel {
    public enum Step: Equatable, Sendable {
        /// Asking for the email or phone.
        case ask
        /// The code went out (if it matched): code + new password.
        case code(ResetIdentity)
        /// From the emailed link: new password only.
        case link(token: String)
        case done
    }

    /// Field problems found before sending (the web's inline errors).
    public enum FieldIssue: Equatable, Sendable { case code, tooShort, mismatch }

    public private(set) var step: Step
    public var identifier = ""
    public var code = ""
    public var password = ""
    public var confirm = ""
    public private(set) var issues: Set<FieldIssue> = []
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, linkToken: String? = nil) {
        self.api = api
        self.step = linkToken.map { .link(token: $0) } ?? .ask
    }

    public var canAsk: Bool { !busy && ResetIdentity(typed: identifier).plausible }

    public func requestCode() async {
        guard canAsk else { return }
        let identity = ResetIdentity(typed: identifier)
        busy = true
        problem = nil
        defer { busy = false }
        do {
            _ = try await api.send(API.forgotPassword(identity.forgotBody))
            code = ""
            step = .code(identity)
        } catch {
            problem = APIError.from(error)
        }
    }

    public func submit() async {
        var found: Set<FieldIssue> = []
        if case .code = step, AuthInput.code(code).count != 6 { found.insert(.code) }
        if password.count < AuthInput.minPassword { found.insert(.tooShort) }
        if confirm != password { found.insert(.mismatch) }
        issues = found
        guard found.isEmpty, !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            switch step {
            case .code(let identity):
                _ = try await api.send(API.resetPasswordWithCode(PasswordSmsResetIn(
                    identity: identity, code: AuthInput.code(code), newPassword: password)))
            case .link(let token):
                _ = try await api.send(API.resetPassword(PasswordResetIn(token: token, newPassword: password)))
            case .ask, .done:
                return
            }
            password = ""
            confirm = ""
            step = .done
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "Try a different email or number" (also after an expired link).
    public func startOver() {
        step = .ask
        code = ""
        password = ""
        confirm = ""
        issues = []
        problem = nil
    }
}

// MARK: email verification

/// The emailed link's landing: confirming takes a tap (mail scanners that open links don't use
/// up the single-use token).
@MainActor
@Observable
public final class EmailVerifyModel {
    public let token: String
    public private(set) var done = false
    public private(set) var busy = false
    /// A new link went to the signed-in account's email.
    public private(set) var resent = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, token: String) {
        self.api = api
        self.token = token
    }

    public func confirm() async {
        guard !busy, !done else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            _ = try await api.send(API.confirmEmailVerification(EmailVerifyIn(token: token)))
            done = true
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Signed in only: a fresh link (the old one expired or was used).
    public func resend() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.sendEmailVerification())
            resent = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

// MARK: office staff invite

/// `/invite?token=…`: new people create an account (name + password), existing ones confirm
/// with their password; the answer is a session (`POST /v1/invites/accept`).
@MainActor
@Observable
public final class StaffInviteModel {
    public let token: String
    public private(set) var invite: LinkLoad<InvitePreviewOut> = .loading
    public var name = ""
    public var password = ""
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, token: String) {
        self.api = api
        self.token = token
    }

    public func load() async {
        invite = .loading
        do {
            let out = try await api.send(API.previewInvite(token))
            invite = .ready(out)
        } catch {
            invite = LinkLoad.from(APIError.from(error))
        }
    }

    public var ready: Bool {
        guard let invite = invite.value, !busy else { return false }
        if invite.hasAccount { return !password.isEmpty }
        return AuthInput.collapse(name).count >= 2 && password.count >= AuthInput.minPassword
    }

    public func accept(into session: SessionModel) async {
        guard ready, let invite = invite.value else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let me = try await api.send(API.acceptInvite(InviteAcceptIn(
                token: token, password: password,
                name: invite.hasAccount ? nil : AuthInput.collapse(name))))
            session.adopt(me)
        } catch {
            problem = APIError.from(error)
        }
    }
}

// MARK: a stand employee's invite

/// `/join/employee/<token>`: the business's name and logo, the phone prefilled, the station SMS
/// sign-in; the code with the token uses the invite and opens the station.
@MainActor
@Observable
public final class EmployeeJoinModel {
    public let token: String
    public private(set) var invite: LinkLoad<EmployeeInvitePreviewOut> = .loading
    public var phone = ""
    public var code = ""
    public private(set) var sent = false
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, token: String) {
        self.api = api
        self.token = token
    }

    public func load() async {
        invite = .loading
        do {
            let out = try await api.send(API.previewEmployeeInvite(token))
            invite = .ready(out)
            if phone.isEmpty { phone = AuthInput.localPhone(out.phone) }
        } catch {
            invite = LinkLoad.from(APIError.from(error))
        }
    }

    public var canSend: Bool { !busy && phone.filter(\.isNumber).count >= 9 }
    public var canVerify: Bool { !busy && AuthInput.code(code).count == 6 }

    public func start() async {
        guard canSend else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            _ = try await api.send(API.startStationLogin(StationAuthStartIn(phone: AuthInput.phone(phone))))
            sent = true
        } catch {
            problem = APIError.from(error)
        }
    }

    public func verify(into session: SessionModel) async {
        guard canVerify else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            // The code works once: after it was accepted, a retry only reads who signed in.
            if !accepted {
                _ = try await api.send(API.verifyStationJoin(StationJoinVerifyIn(
                    phone: AuthInput.phone(phone), code: AuthInput.code(code), inviteToken: token)))
                accepted = true
            }
            let me = try await api.send(API.getMe())
            session.adopt(me)
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The texted code was accepted; only reading who signed in is left.
    private var accepted = false

    public func otherNumber() {
        accepted = false
        sent = false
        code = ""
        problem = nil
    }
}

// MARK: a partner's invite

/// `/join/partner/<token>`: a code texted to the invited number (captcha), then the code and a
/// password and name for a new account; an account already on that number joins with the code
/// alone (`.../accept` → an owner session).
@MainActor
@Observable
public final class PartnerJoinModel {
    public let token: String
    public private(set) var invite: LinkLoad<PartnerInvitePreviewOut> = .loading
    public private(set) var hint: String?
    public var code = ""
    public var name = ""
    public var password = ""
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, token: String) {
        self.api = api
        self.token = token
    }

    public func load() async {
        invite = .loading
        do {
            let out = try await api.send(API.previewPartnerInvite(token))
            invite = .ready(out)
            if name.isEmpty { name = out.name }
        } catch {
            invite = LinkLoad.from(APIError.from(error))
        }
    }

    public var sent: Bool { hint != nil }
    public var existing: Bool { invite.value?.hasAccount ?? false }

    public var ready: Bool {
        guard !busy, AuthInput.code(code).count == 6 else { return false }
        return existing || (password.count >= AuthInput.minPassword && AuthInput.collapse(name).count >= 2)
    }

    public func start() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            hint = try await api.send(API.startPartnerInvite(token)).phoneHint
        } catch {
            problem = APIError.from(error)
        }
    }

    public func accept(into session: SessionModel) async {
        guard ready else { return }
        busy = true
        problem = nil
        defer { busy = false }
        let body = existing
            ? PartnerAcceptIn(code: AuthInput.code(code))
            : PartnerAcceptIn(code: AuthInput.code(code), name: AuthInput.collapse(name), password: password)
        do {
            let me = try await api.send(API.acceptPartnerInvite(token, body))
            session.adopt(me)
        } catch {
            problem = APIError.from(error)
        }
    }

    public func newCode() {
        hint = nil
        code = ""
        problem = nil
    }
}

// MARK: a team link

/// `/join/team/<token>`. A list link: the phone, then the station code (texted only to a phone
/// on the list; the same answer otherwise), whose token use signs in. An open link: name, phone
/// and an optional photo → an SMS code → a join request a manager approves (or, for someone
/// already on the team, a sign-in). A link that no longer takes new people signs in the team.
@MainActor
@Observable
public final class TeamJoinModel {
    public enum Flow: Equatable, Sendable {
        /// The owner's list: phone → code with the token.
        case list
        /// Open, still taking people: details → code → request.
        case open
        /// No longer taking people: the team's own phone sign-in.
        case signInOnly
    }

    public enum OpenStep: Equatable, Sendable { case details, verify, done }

    public let token: String
    public private(set) var invite: LinkLoad<TeamInvitePreviewOut> = .loading
    public var phone = ""
    public var code = ""
    public var name = ""
    /// JPEG of the optional profile photo (open links).
    public var photo: Data?
    public private(set) var hint: String?
    /// The phone sign-in's code went out (sign-in-only links, which answer without a hint).
    public private(set) var codeSent = false
    public private(set) var step: OpenStep = .details
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, token: String) {
        self.api = api
        self.token = token
    }

    public func load() async {
        invite = .loading
        do {
            let out = try await api.send(API.previewTeamInvite(token))
            invite = .ready(out)
        } catch {
            invite = LinkLoad.from(APIError.from(error))
        }
    }

    public var flow: Flow {
        guard let invite = invite.value else { return .list }
        if invite.isOpen { return invite.acceptsNewPeople ? .open : .signInOnly }
        return .list
    }

    public var sent: Bool { hint != nil || codeSent }
    public var canSend: Bool { !busy && phone.filter(\.isNumber).count >= 9 }
    public var canVerify: Bool { !busy && AuthInput.code(code).count == 6 }
    public var detailsReady: Bool { AuthInput.joinDetailsReady(name: name, phone: phone) }

    /// List and open links: the link's own code (captcha). Sign-in-only: the station code.
    public func sendCode() async {
        guard canSend else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            if flow == .signInOnly {
                _ = try await api.send(API.startStationLogin(StationAuthStartIn(phone: AuthInput.phone(phone))))
                codeSent = true
            } else {
                hint = try await api.send(API.startTeamInvite(token, TeamInviteStartIn(phone: AuthInput.phone(phone)))).phoneHint
            }
        } catch {
            problem = APIError.from(error)
        }
    }

    /// List and sign-in-only links: the station sign-in (with the token for a list link).
    public func verify(into session: SessionModel) async {
        guard canVerify else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            // The code works once: after it was accepted, a retry only reads who signed in.
            if !accepted {
                _ = try await api.send(API.verifyStationJoin(StationJoinVerifyIn(
                    phone: AuthInput.phone(phone), code: AuthInput.code(code),
                    inviteToken: flow == .list ? token : nil)))
                accepted = true
            }
            let me = try await api.send(API.getMe())
            session.adopt(me)
        } catch {
            problem = APIError.from(error)
        }
    }

    public func continueToVerify() {
        guard detailsReady else { return }
        problem = nil
        step = .verify
    }

    public func backToDetails() {
        hint = nil
        code = ""
        problem = nil
        step = .details
    }

    /// Open links: the join request; someone already on the team is signed in instead.
    public func register(into session: SessionModel) async {
        guard canVerify, detailsReady else { return }
        busy = true
        problem = nil
        defer { busy = false }
        var form = MultipartForm()
        form.add("phone", AuthInput.phone(phone))
        form.add("name", AuthInput.collapse(name))
        form.add("code", AuthInput.code(code))
        if let photo { form.add(file: photo, name: "photo") }
        do {
            if !accepted {
                accepted = try await api.send(API.registerTeamInvite(token, form: form)).signedIn == true
            }
            if accepted {
                let me = try await api.send(API.getMe())
                session.adopt(me)
            } else {
                step = .done
            }
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The texted code was accepted; only reading who signed in is left.
    private var accepted = false

    public func otherNumber() {
        accepted = false
        hint = nil
        codeSent = false
        code = ""
        problem = nil
    }
}
