import Foundation
import Observation

/// The payments ledger (`/payments`'s payments tab): this month's totals, the list with a
/// status filter, and a refund for a paid one (managers). The web's `PaymentsPanel.tsx`.
@MainActor
@Observable
public final class PaymentsLedgerModel {
    public private(set) var payments: [PaymentOut]?
    public private(set) var summary: RevenueSummary?
    public private(set) var refunding: UUID?
    /// The status filter (nil = all); change it with `filter(_:)`.
    public private(set) var status: PaymentStatus?
    public var problem: APIError?
    public var refunded: PaymentOut?

    private let api: APIClient
    private let client: UUID?

    public init(api: APIClient, client: UUID? = nil) {
        self.api = api
        self.client = client
    }

    /// The summary covers this month so far (the web's "סיכום החודש עד עכשיו").
    public static func monthStart(today: LocalDate) -> LocalDate {
        LocalDate(year: today.year, month: today.month, day: 1)
    }

    public func load(today: LocalDate = JerusalemTime.today()) async {
        do {
            async let list = api.send(API.listPayments(status: status, client: client))
            async let totals = api.send(API.getRevenueSummary(start: Self.monthStart(today: today)))
            payments = try await list
            summary = try await totals
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func filter(_ status: PaymentStatus?) async {
        guard status != self.status else { return }
        self.status = status
        await load()
    }

    /// Only a paid payment can be refunded (the API checks it again, race-safe).
    public func canRefund(_ p: PaymentOut) -> Bool { p.state == .succeeded && refunding == nil }

    @discardableResult
    public func refund(_ p: PaymentOut) async -> Bool {
        refunding = p.id
        defer { refunding = nil }
        do {
            let out = try await api.send(API.refundPayment(p.id))
            payments = payments?.map { $0.id == out.id ? out : $0 }
            refunded = out
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            // A 409 means it changed meanwhile (refunded by someone else): show the truth.
            await reloadList()
            return false
        }
    }

    private func reloadList() async {
        payments = try? await api.send(API.listPayments(status: status, client: client))
    }
}

/// "השוואת דוכנים" (`/chain/compare`): a preset or custom range, the server's comparison.
@MainActor
@Observable
public final class ChainCompareModel {
    public private(set) var data: ComparisonOut?
    public private(set) var loading = false
    public var problem: APIError?
    public private(set) var preset: ComparePreset?
    public private(set) var start: LocalDate
    public private(set) var end: LocalDate
    public let today: LocalDate

    private let api: APIClient

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.today = today
        let r = ComparePreset.days28.range(today: today)
        start = r.start
        end = r.end
        preset = .days28
    }

    public func choose(_ p: ComparePreset) async {
        let r = p.range(today: today)
        preset = p
        start = r.start
        end = r.end
        await load()
    }

    /// A custom range: never after today, the start never after the end.
    public func setRange(start s: LocalDate, end e: LocalDate) async {
        let endDay = min(e, today)
        start = min(s, endDay)
        end = endDay
        preset = nil
        await load()
    }

    public func load() async {
        loading = true
        defer { loading = false }
        let asked = (start, end)
        do {
            let out = try await api.send(API.getChainComparison(start: start, end: end))
            guard asked == (start, end) else { return }
            data = out
            problem = nil
        } catch {
            guard asked == (start, end) else { return }
            problem = APIError.from(error)
        }
    }
}

/// The office team (`/settings/staff`): members (role, disable/enable, remove, sign-in code),
/// invites (send, revoke) and the roles to choose from. Owner changes and owner invites need a
/// fresh second factor: on 403 `reverify-required` it asks (`ReverifyStep`), then sends again.
@MainActor
@Observable
public final class OfficeStaffModel {
    public private(set) var staff: [StaffOut]?
    public private(set) var invites: [StaffInviteOut] = []
    public private(set) var roles: [StaffRoleOut] = []
    public private(set) var busyID: UUID?
    public private(set) var inviting = false
    public var problem: APIError?
    public var notice: Notice?
    public var email = ""
    public var inviteRole: StaffRoleChoice = .staff
    /// The invite that just went out (its link shows when email isn't set up).
    public private(set) var sent: StaffInviteOut?
    public let verify: ReverifyStep

    public enum Notice: Sendable, Equatable {
        case saved
        case removed(String)
        case codeSent(name: String, hint: String)
        case inviteRevoked
    }

    private let api: APIClient

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.verify = ReverifyStep(api: api, hasPassword: hasPassword, hasSms: hasSms)
    }

    public func load() async {
        do {
            async let s = api.send(API.listStaff())
            async let i = api.send(API.listStaffInvites())
            async let r = api.send(API.listRoles())
            staff = try await s
            invites = (try await i).filter { !$0.accepted }
            roles = (try? await r) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func role(_ id: UUID?) -> StaffRoleOut? { roles.first { $0.id == id } }

    public var canInvite: Bool { StaffRules.plausibleEmail(email) && !inviting }

    public func invite() async {
        inviting = true
        defer { inviting = false }
        problem = nil
        sent = nil
        do {
            let out = try await api.send(API.inviteStaff(StaffInviteIn(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                role: inviteRole.role, roleId: inviteRole.roleId)))
            invites.insert(out, at: 0)
            sent = out
            email = ""
        } catch {
            handle(error) { [weak self] in await self?.invite() }
        }
    }

    public func revoke(_ invite: StaffInviteOut) async {
        busyID = invite.id
        defer { busyID = nil }
        do {
            _ = try await api.send(API.revokeStaffInvite(invite.id))
            invites.removeAll { $0.id == invite.id }
            notice = .inviteRevoked
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func setRole(_ member: StaffOut, _ choice: StaffRoleChoice) async {
        guard choice != StaffRoleChoice(member: member) else { return }
        await update(member, StaffUpdateIn(role: choice.role, roleId: choice.roleId))
    }

    public func setActive(_ member: StaffOut, _ active: Bool) async {
        await update(member, StaffUpdateIn(status: active ? "active" : "disabled"))
    }

    private func update(_ member: StaffOut, _ body: StaffUpdateIn) async {
        busyID = member.membershipId
        defer { busyID = nil }
        problem = nil
        do {
            let out = try await api.send(API.updateStaff(member.membershipId, body))
            staff = staff?.map { $0.membershipId == out.membershipId ? out : $0 }
            notice = .saved
        } catch {
            handle(error) { [weak self] in await self?.update(member, body) }
        }
    }

    public func remove(_ member: StaffOut) async {
        busyID = member.membershipId
        defer { busyID = nil }
        problem = nil
        do {
            _ = try await api.send(API.removeStaff(member.membershipId))
            staff?.removeAll { $0.membershipId == member.membershipId }
            notice = .removed(member.name)
        } catch {
            handle(error) { [weak self] in await self?.remove(member) }
        }
    }

    public func sendLoginCode(_ member: StaffOut) async {
        busyID = member.membershipId
        defer { busyID = nil }
        problem = nil
        do {
            let out = try await api.send(API.sendStaffLoginCode(member.membershipId))
            notice = .codeSent(name: member.name, hint: out.phoneHint)
        } catch {
            problem = APIError.from(error)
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
