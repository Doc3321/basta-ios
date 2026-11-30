import Foundation
import Observation

// "שותפים" (`stall_ops/partners.py`, the web's `components/control/Partners.tsx`): the owners of
// the business, partner invites still open (resend, cancel), "הוספת שותף/ה" (name + mobile → a
// link by SMS, also shown to copy or share), and taking owner rights away. Granting or removing
// owner rights needs the owner's second factor from the last 10 minutes: on 403
// `reverify-required` the screen asks for it (`POST /v1/auth/reverify`), then sends again.

/// The partners screen.
@MainActor
@Observable
public final class PartnersModel {
    public private(set) var data: PartnersOut?
    public private(set) var busyID: UUID?
    public var problem: APIError?
    /// The link that just went out again (resend), for the share sheet.
    public var sent: PartnerInviteSentOut?
    /// A short banner after a change ("{name} עכשיו מנהל/ת").
    public var notice: Notice?
    /// The second-factor step before an owner change.
    public let verify: ReverifyStep

    public enum Notice: Sendable, Equatable {
        case cancelled
        case resent(String)
        case manager(String)
        case removed(String)
    }

    private let api: APIClient

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.verify = ReverifyStep(api: api, hasPassword: hasPassword, hasSms: hasSms)
    }

    public func load() async {
        do {
            data = try await api.send(API.listPartners())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func resend(_ invite: PartnerInviteOut) async {
        busyID = invite.id
        defer { busyID = nil }
        do {
            sent = try await api.send(API.resendPartnerInvite(invite.id))
            notice = .resent(invite.name)
            problem = nil
            await load()
        } catch {
            handle(error) { [weak self] in await self?.resend(invite) }
        }
    }

    public func cancel(_ invite: PartnerInviteOut) async {
        busyID = invite.id
        defer { busyID = nil }
        do {
            _ = try await api.send(API.cancelPartnerInvite(invite.id))
            notice = .cancelled
            problem = nil
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Takes `owner`'s rights away. Returns true once done.
    @discardableResult
    public func remove(_ owner: PartnerOut, to: PartnerRemoval) async -> Bool {
        busyID = owner.id
        defer { busyID = nil }
        do {
            _ = try await api.send(API.removePartner(owner.membershipId, PartnerRemoveIn(to: to)))
            notice = to == .manager ? .manager(owner.name) : .removed(owner.name)
            problem = nil
            await load()
            return true
        } catch {
            handle(error) { [weak self] in _ = await self?.remove(owner, to: to) }
            return false
        }
    }

    private func handle(_ error: any Error, retry: @escaping @MainActor () async -> Void) {
        let failure = APIError.from(error)
        if MakeOwnerModel.needsReverify(failure) {
            verify.ask(then: retry)
        } else {
            problem = failure
        }
    }
}

/// "הוספת שותף/ה": the form, the second factor when needed, then the link that went out.
@MainActor
@Observable
public final class AddPartnerModel {
    public enum Phase: Sendable, Equatable { case form, sent }

    public var name = ""
    public var phone = ""
    public private(set) var phase: Phase = .form
    public private(set) var busy = false
    public private(set) var result: PartnerInviteSentOut?
    public var problem: APIError?
    public let verify: ReverifyStep

    private let api: APIClient
    private let locale: String

    public init(api: APIClient, locale: String, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.locale = locale
        self.verify = ReverifyStep(api: api, hasPassword: hasPassword, hasSms: hasSms)
    }

    public var canSend: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
            && PartnerPhone.isValid(phone) && !busy
    }

    public func submit() async {
        busy = true
        defer { busy = false }
        problem = nil
        do {
            result = try await api.send(API.invitePartner(PartnerInviteIn(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                phone: phone,
                locale: locale)))
            phase = .sent
        } catch {
            let failure = APIError.from(error)
            if MakeOwnerModel.needsReverify(failure) {
                verify.ask { [weak self] in await self?.submit() }
            } else {
                problem = failure
            }
        }
    }
}

/// A fresh second factor (password when the account has one + an app or texted code), then the
/// request that asked for it again.
@MainActor
@Observable
public final class ReverifyStep {
    public private(set) var asking = false
    public var password = ""
    public var code = ""
    public private(set) var busy = false
    public private(set) var smsHint: String?
    public var problem: APIError?
    public let hasPassword: Bool
    public let hasSms: Bool

    private var retry: (@MainActor () async -> Void)?
    private let api: APIClient

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.hasPassword = hasPassword
        self.hasSms = hasSms
    }

    public var canVerify: Bool {
        code.filter(\.isNumber).count >= 6 && (!hasPassword || !password.isEmpty) && !busy
    }

    public func ask(then retry: @escaping @MainActor () async -> Void) {
        self.retry = retry
        problem = nil
        asking = true
    }

    public func dismiss() {
        asking = false
        retry = nil
        code = ""
        password = ""
    }

    public func sendCode() async {
        do {
            smsHint = try await api.send(API.sendSmsMfaCode()).phoneHint
        } catch {
            problem = APIError.from(error)
        }
    }

    public func confirm() async {
        busy = true
        problem = nil
        do {
            _ = try await api.send(API.reverify(ReverifyIn(code: code.filter(\.isNumber), password: hasPassword ? password : nil)))
        } catch {
            busy = false
            problem = APIError.from(error)
            return
        }
        busy = false
        let next = retry
        dismiss()
        await next?()
    }
}
