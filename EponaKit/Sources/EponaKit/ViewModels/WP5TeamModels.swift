import Foundation
import Observation

// View models for the team, roles and account screens (WP5). Each holds its own loading,
// saving and problem state; the screens only show it.

// MARK: the worker's details

/// "עובד/ת חדש/ה" / a worker's details (the web's `WorkerSheet`): name, phone, a PIN (required
/// when new, "empty = unchanged" on an edit), hourly rate and commission for the estimates,
/// stands (shown with more than one), active. An edit `PUT`s every field, then the new PIN.
@MainActor
@Observable
public final class WorkerFormModel {
    public enum Phase: Sendable, Equatable { case loading, ready, missing }

    public let workerID: UUID?
    public var name = ""
    public var phone = ""
    public var pin = ""
    public var rate = ""
    public var commission = ""
    public var active = true
    public var branchIDs: Set<UUID> = []
    public private(set) var branches: [BranchOut] = []
    public private(set) var phase: Phase
    public private(set) var saving = false
    public private(set) var saved: ShopWorkerOut?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, workerID: UUID?) {
        self.api = api
        self.workerID = workerID
        self.phase = workerID == nil ? .ready : .loading
    }

    public var isNew: Bool { workerID == nil }

    /// Only with more than one stand (the web's form).
    public var showsBranches: Bool { branches.count > 1 }

    public var rateValue: WorkerFormRules.Parsed { WorkerFormRules.rate(rate) }
    public var commissionValue: WorkerFormRules.Parsed { WorkerFormRules.commission(commission) }

    public var canSave: Bool {
        guard !saving, phase == .ready, WorkerFormRules.validName(name) else { return false }
        guard WorkerFormRules.validPin(pin, isNew: isNew) else { return false }
        return rateValue != .invalid && commissionValue != .invalid
    }

    /// The stands (active ones, plus any the worker is on) and, on an edit, the worker.
    public func load() async {
        problem = nil
        do {
            let all = try await api.send(API.listShopBranches())
            if let workerID {
                let workers = try await api.send(API.listShopWorkersRated())
                guard let w = workers.first(where: { $0.base.id == workerID }) else {
                    phase = .missing
                    return
                }
                fill(w)
            } else if all.count == 1, let only = all.first {
                branchIDs = [only.id]
            }
            branches = all.filter { $0.active != false || branchIDs.contains($0.id) }
            phase = .ready
        } catch {
            problem = APIError.from(error)
            if phase == .loading, workerID == nil { phase = .ready }
        }
    }

    func fill(_ w: ShopWorkerRated) {
        name = w.base.name
        phone = w.base.phone ?? ""
        active = w.base.active
        rate = WorkerFormRules.rateText(w.extra.hourlyRateAgorot)
        commission = WorkerFormRules.commissionText(w.extra.commissionBps)
        branchIDs = Set(w.base.branchIds)
    }

    private static func number(_ parsed: WorkerFormRules.Parsed) -> Int? {
        if case .value(let v) = parsed { return v }
        return nil
    }

    /// The stands to send, in the list's order (stands not in the list are kept as they were).
    private var orderedBranches: [UUID] {
        let listed = branches.map(\.id).filter { branchIDs.contains($0) }
        let others = branchIDs.filter { id in !branches.contains { $0.id == id } }.sorted { $0.uuidString < $1.uuidString }
        return listed + others
    }

    /// Saves; true when done (the sheet closes).
    @discardableResult
    public func save() async -> Bool {
        guard canSave else { return false }
        saving = true
        defer { saving = false }
        problem = nil
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = WorkerInvites.phone(phone)
        let rateAgorot = Self.number(rateValue)
        let bps = Self.number(commissionValue)
        do {
            if let workerID {
                let body = WorkerUpdateIn(name: cleanName, phone: cleanPhone, active: active,
                                          hourlyRateAgorot: rateAgorot, commissionBps: bps, branchIds: orderedBranches)
                let out = try await api.send(API.updateShopWorker(workerID, body))
                if !pin.isEmpty {
                    _ = try await api.send(API.setShopWorkerPin(workerID, WorkerPinIn(pin: pin)))
                }
                saved = out.base
            } else {
                let body = WorkerCreateRatesIn(name: cleanName, phone: cleanPhone, pin: pin,
                                               hourlyRateAgorot: rateAgorot, commissionBps: bps, branchIds: orderedBranches)
                saved = try await api.send(API.createShopWorkerRated(body)).base
            }
            pin = ""
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "ייצוא" of the workers' report for the period (owners only): the file is downloaded through
/// the session and handed to the share sheet.
@MainActor
@Observable
public final class WorkerExportModel {
    public private(set) var busy = false
    public private(set) var file: URL?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// Downloads the report into the private files folder (`FileStore`, cleared on sign-out);
    /// returns its URL for the share sheet.
    @discardableResult
    public func export(start: LocalDate, end: LocalDate, format: String = "csv", locale: String) async -> URL? {
        busy = true
        defer { busy = false }
        problem = nil
        let fallback = WorkerFormRules.exportFileName(start: start, end: end, format: format)
        let downloaded: DownloadedFile
        do {
            downloaded = try await api.download(
                API.exportWorkerReport(start: start, end: end, format: format, locale: locale), fallbackName: fallback)
        } catch {
            problem = APIError.from(error)
            return nil
        }
        do {
            let url = try FileStore.write(downloaded)
            file = url
            return url
        } catch {
            problem = .decoding(String(describing: error))
            return nil
        }
    }
}

// MARK: roles

/// "תפקידים" (owners; the web's `RolesManager` + the stand role templates): custom roles with
/// their permissions (create, edit, delete) and the stand templates installed in one tap.
@MainActor
@Observable
public final class CustomRolesModel {
    public private(set) var roles: [StaffRoleOut]?
    public private(set) var bundles: [RoleBundleOut] = []
    public private(set) var busyID: UUID?
    public private(set) var installing = false
    public var problem: APIError?
    public var notice: Notice?

    public enum Notice: Sendable, Equatable {
        case saved(String)
        case deleted(String)
        case installed
    }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var custom: [StaffRoleOut] { RoleRules.custom(roles ?? []) }
    public var installed: [StaffRoleOut] { RoleRules.installed(roles ?? []) }
    public var missingBundles: [RoleBundleOut] { RoleRules.missingBundles(bundles) }

    public func load() async {
        do {
            async let r = api.send(API.listRoles())
            async let b = api.send(API.listRoleBundles())
            roles = try await r
            // The templates are a stand-business extra: without them the screen still works.
            bundles = (try? await b) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Creates (`role` nil) or updates a role; true when saved.
    @discardableResult
    public func save(_ role: StaffRoleOut?, name: String, permissions: Set<String>) async -> Bool {
        guard RoleRules.validName(name) else { return false }
        busyID = role?.id ?? UUID()
        defer { busyID = nil }
        problem = nil
        let body = CustomRoleIn(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                permissions: PermissionCatalog.normalized(permissions))
        do {
            if let role {
                let out = try await api.send(API.updateRole(role.id, body))
                roles = roles?.map { $0.id == out.id ? out : $0 }
                notice = .saved(out.name)
            } else {
                let out = try await api.send(API.createRole(body))
                roles = (roles ?? []) + [out]
                notice = .saved(out.name)
            }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func delete(_ role: StaffRoleOut) async {
        busyID = role.id
        defer { busyID = nil }
        problem = nil
        do {
            _ = try await api.send(API.deleteRole(role.id))
            roles?.removeAll { $0.id == role.id }
            notice = .deleted(role.name)
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "התקנת תפקידי הדוכן": every template becomes a role the team screen can give.
    public func installBundles() async {
        installing = true
        defer { installing = false }
        problem = nil
        do {
            bundles = try await api.send(API.installRoleBundles())
            roles = try await api.send(API.listRoles())
            notice = .installed
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// "באילו דוכנים" for a stand-limited office member (`PUT /v1/staff/{id}/branches`).
@MainActor
@Observable
public final class StaffStandsModel {
    public let member: StaffOut
    public var picked: Set<UUID>
    public private(set) var branches: [BranchOut]?
    public private(set) var saving = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, member: StaffOut) {
        self.api = api
        self.member = member
        self.picked = Set(member.branchIds ?? [])
    }

    public var canSave: Bool { !saving && RoleRules.canSaveStands(picked, current: member.branchIds ?? []) }

    public func load() async {
        do {
            let all = try await api.send(API.listShopBranches())
            branches = all.filter { $0.active != false || picked.contains($0.id) }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func save() async -> StaffOut? {
        guard canSave else { return nil }
        saving = true
        defer { saving = false }
        problem = nil
        let order = (branches ?? []).map(\.id).filter { picked.contains($0) }
        let rest = picked.filter { !order.contains($0) }.sorted { $0.uuidString < $1.uuidString }
        do {
            return try await api.send(API.setStaffBranches(member.membershipId, StaffBranchesIn(branchIds: order + rest)))
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}

// MARK: the account

/// "החשבון שלכם" (the web's `AccountSettings` + `SigninPhone`): profile, password, the mobile
/// for SMS code sign-in, and the second factor's status. Each card has its own busy/problem.
@MainActor
@Observable
public final class AccountSettingsModel {
    public enum Card: Sendable, Hashable { case profile, password, phone }

    public private(set) var me: MeOut?
    public private(set) var signinPhoneHint: String?
    public var name = ""
    public var locale = "he"
    public var currentPassword = ""
    public var newPassword = ""
    public var phone = ""
    public var code = ""
    /// Where the verification code went, once sent.
    public private(set) var sentHint: String?
    public private(set) var busy: Card?
    public private(set) var done: Card?
    public private(set) var problems: [Card: APIError] = [:]
    public var loadProblem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func problem(_ card: Card) -> APIError? { problems[card] }

    public func load() async {
        do {
            let out = try await api.send(API.getAccountMe())
            apply(out.base, hint: out.extra.signinPhoneHint, resetForm: true)
            loadProblem = nil
        } catch {
            loadProblem = APIError.from(error)
        }
    }

    private func apply(_ me: MeOut, hint: String?, resetForm: Bool) {
        self.me = me
        signinPhoneHint = hint
        if resetForm {
            name = me.user.name
            locale = AccountRules.locale(me.user.locale)
        }
    }

    public var profileChanged: Bool {
        guard let user = me?.user else { return false }
        return name.trimmingCharacters(in: .whitespacesAndNewlines) != user.name || locale != AccountRules.locale(user.locale)
    }

    public var canSaveProfile: Bool { busy == nil && AccountRules.validName(name) && profileChanged }

    public var canChangePassword: Bool {
        busy == nil && !currentPassword.isEmpty && !newPassword.isEmpty
    }

    /// The new password is typed but too short (shown under the field, like the web).
    public var newPasswordTooShort: Bool { !newPassword.isEmpty && !AccountRules.validNewPassword(newPassword) }

    public var canSendCode: Bool { busy == nil && sentHint == nil && AccountRules.looksLikeMobile(phone) }
    public var canConfirm: Bool { busy == nil && sentHint != nil && AccountRules.cleanCode(code).count == 6 }

    private func begin(_ card: Card) {
        busy = card
        done = nil
        problems[card] = nil
    }

    /// Saves the name and language; returns the fresh account (the session refreshes from it).
    @discardableResult
    public func saveProfile() async -> MeOut? {
        guard canSaveProfile else { return nil }
        begin(.profile)
        defer { busy = nil }
        do {
            let out = try await api.send(API.updateProfile(ProfileUpdateIn(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines), locale: locale)))
            apply(out, hint: signinPhoneHint, resetForm: true)
            done = .profile
            return out
        } catch {
            problems[.profile] = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func changePassword() async -> Bool {
        guard canChangePassword else { return false }
        guard AccountRules.validNewPassword(newPassword) else { return false }
        begin(.password)
        defer { busy = nil }
        do {
            _ = try await api.send(API.changePassword(AccountPasswordIn(currentPassword: currentPassword, newPassword: newPassword)))
            currentPassword = ""
            newPassword = ""
            done = .password
            return true
        } catch {
            problems[.password] = APIError.from(error)
            return false
        }
    }

    public func sendCode() async {
        guard canSendCode else { return }
        begin(.phone)
        defer { busy = nil }
        do {
            let out = try await api.send(API.startSigninPhone(SigninPhoneStartIn(phone: phone.trimmingCharacters(in: .whitespaces))))
            sentHint = out.phoneHint
        } catch {
            problems[.phone] = APIError.from(error)
        }
    }

    /// Confirms the code; reads `/me` again for the new hint. Returns the fresh account.
    @discardableResult
    public func confirmPhone() async -> MeOut? {
        guard canConfirm else { return nil }
        begin(.phone)
        defer { busy = nil }
        do {
            let out = try await api.send(API.confirmSigninPhone(SigninPhoneConfirmIn(
                phone: phone.trimmingCharacters(in: .whitespaces), code: AccountRules.cleanCode(code))))
            sentHint = nil
            phone = ""
            code = ""
            let fresh = try? await api.send(API.getAccountMe())
            apply(fresh?.base ?? out, hint: fresh?.extra.signinPhoneHint ?? signinPhoneHint, resetForm: false)
            done = .phone
            return out
        } catch {
            problems[.phone] = APIError.from(error)
            return nil
        }
    }

    /// Back to typing the number (a wrong number, or a code that never came).
    public func editPhone() {
        sentHint = nil
        code = ""
        problems[.phone] = nil
    }

    @discardableResult
    public func removePhone() async -> MeOut? {
        guard busy == nil else { return nil }
        begin(.phone)
        defer { busy = nil }
        do {
            let out = try await api.send(API.removeSigninPhone())
            apply(out, hint: nil, resetForm: false)
            return out
        } catch {
            problems[.phone] = APIError.from(error)
            return nil
        }
    }
}

// MARK: linking another business

/// "התחבר לעסק קיים": the other account's email or phone and password, then its second factor;
/// its businesses join this account as an owner.
@MainActor
@Observable
public final class LinkBusinessModel {
    public var login = ""
    public var password = ""
    public var code = ""
    public private(set) var step: LinkBusinessStartOut?
    public private(set) var busy = false
    public private(set) var linked: [String]?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var canStart: Bool { !busy && LinkBusinessRules.canStart(login, password: password) }
    public var canFinish: Bool { !busy && step != nil && LinkBusinessRules.canFinish(code) }

    public func start() async {
        guard canStart else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            step = try await api.sendKeepingSession(API.startLinkBusiness(LinkBusinessRules.login(login, password: password)))
            password = ""
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Returns the account with the new businesses when linked.
    @discardableResult
    public func finish() async -> MeOut? {
        guard canFinish, let step else { return nil }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            let out = try await api.sendKeepingSession(API.finishLinkBusiness(LinkBusinessFinishIn(
                token: step.token, code: code.trimmingCharacters(in: .whitespacesAndNewlines))))
            linked = out.linked
            return out.me
        } catch {
            problem = APIError.from(error)
            // An expired step starts again from the password.
            if problem?.problem?.key == "link-expired" { back() }
            return nil
        }
    }

    public func back() {
        step = nil
        code = ""
    }
}

// MARK: activity apps

/// "אפליקציות פעילות" (`settings:manage`): which activity apps clients may connect and the default
/// daily steps goal.
@MainActor
@Observable
public final class ActivitySettingsModel {
    public private(set) var settings: ActivitySettingsOut?
    public var goal = ""
    public var off: Set<String> = []
    public private(set) var saving = false
    public private(set) var saved = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var goalValue: Int? { ActivityRules.parseGoal(goal) }
    public var goalInvalid: Bool { !goal.isEmpty && goalValue == nil }

    public var changed: Bool {
        guard let s = settings else { return false }
        return goalValue != s.defaultStepsGoal || off != Set(s.disabledProviders)
    }

    public var canSave: Bool { !saving && goalValue != nil && changed }

    public func load() async {
        do {
            let s = try await api.send(API.getActivitySettings())
            apply(s)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func apply(_ s: ActivitySettingsOut) {
        settings = s
        goal = String(s.defaultStepsGoal)
        off = Set(s.disabledProviders)
    }

    public func offered(_ key: String) -> Bool { !off.contains(key) }

    public func setOffered(_ key: String, _ on: Bool) {
        saved = false
        if on { off.remove(key) } else { off.insert(key) }
    }

    public func connected(_ key: String) -> Int { settings?.connected[key] ?? 0 }

    @discardableResult
    public func save() async -> Bool {
        guard canSave, let value = goalValue, let s = settings else { return false }
        saving = true
        defer { saving = false }
        problem = nil
        saved = false
        do {
            let out = try await api.send(API.updateActivitySettings(ActivitySettingsIn(
                defaultStepsGoal: value, disabledProviders: ActivityRules.disabled(off, providers: s.providers))))
            apply(out)
            saved = true
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
