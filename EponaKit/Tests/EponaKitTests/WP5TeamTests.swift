import Foundation
import Testing
@testable import EponaKit

// Team, roles and account (WP5): the worker's details form, the export, custom roles and the
// stand templates, an office member's stands, the account, linking a business and the activity
// apps, against a canned API; plus the pure rules and the deep links.

private let workerID = "9a000000-0000-4000-8000-0000000000a1"
private let standA = "7c000000-0000-4000-8000-000000000001"
private let standB = "7c000000-0000-4000-8000-000000000002"
private let memberID = "6b000000-0000-4000-8000-0000000000b1"
private let roleID = "8d000000-0000-4000-8000-0000000000e1"

private let branches = """
[{"id":"\(standA)","name":"דוכן הכרמל","is_default":true,"manager_ids":[]},
 {"id":"\(standB)","name":"דוכן הנמל","is_default":false,"manager_ids":[]}]
"""

private func worker(rate: String = "4550", commission: String = "750", active: Bool = true) -> String {
    """
    {"id":"\(workerID)","name":"נועה","phone":"+972541234567","active":\(active),"branch_ids":["\(standA)"],
     "has_pin":true,"on_shift":false,"hourly_rate_agorot":\(rate),"commission_bps":\(commission),"bundle":"stall_employee"}
    """
}

private func staff(bundle: String? = "branch_manager", workerID: String? = nil, branches: [String] = []) -> String {
    let ids = branches.map { "\"\($0)\"" }.joined(separator: ",")
    return """
    {"membership_id":"\(memberID)","user_id":"6b000000-0000-4000-8000-0000000000c1","name":"דנה","email":"dana@example.com",
     "role":"staff","role_id":"\(roleID)","status":"active","bundle":\(bundle.map { "\"\($0)\"" } ?? "null"),
     "branch_ids":[\(ids)],"signin_phone_hint":null,"worker_id":\(workerID.map { "\"\($0)\"" } ?? "null")}
    """
}

@Suite("WP5: team, roles and account")
@MainActor
struct WP5TeamTests {
    // MARK: pure rules

    @Test func ratesParseAndRoundTrip() {
        #expect(WorkerFormRules.rate("") == .none)
        #expect(WorkerFormRules.rate("45.5") == .value(4550))
        #expect(WorkerFormRules.rate("abc") == .invalid)
        #expect(WorkerFormRules.commission("7.5") == .value(750))
        #expect(WorkerFormRules.commission("101") == .invalid)
        #expect(WorkerFormRules.commission("") == .none)
        #expect(WorkerFormRules.rateText(4550) == "45.5")
        #expect(WorkerFormRules.rateText(4505) == "45.05")
        #expect(WorkerFormRules.rateText(4500) == "45")
        #expect(WorkerFormRules.commissionText(750) == "7.5")
        #expect(WorkerFormRules.commissionText(nil) == "")
        #expect(WorkerFormRules.validPin("", isNew: false))
        #expect(!WorkerFormRules.validPin("", isNew: true))
        #expect(!WorkerFormRules.validPin("12", isNew: false))
        #expect(WorkerFormRules.validPin("1234", isNew: true))
    }

    @Test func accountAndActivityRules() {
        #expect(AccountRules.looksLikeMobile("054-123-4567"))
        #expect(AccountRules.looksLikeMobile("+972 54 123 4567"))
        #expect(AccountRules.looksLikeMobile("541234567"))
        #expect(!AccountRules.looksLikeMobile("03-1234567"))
        #expect(AccountRules.cleanCode("12 34 567") == "123456")
        #expect(ActivityRules.parseGoal("8,000") == 8000)
        #expect(ActivityRules.parseGoal("400") == nil)
        #expect(ActivityRules.parseGoal("8k") == nil)
        #expect(LinkBusinessRules.login("a@b.co", password: "x").email == "a@b.co")
        #expect(LinkBusinessRules.login("0541234567", password: "x").phone == "0541234567")
    }

    @Test func permissionGroupsKeepEveryPermissionOnce() {
        let groups = PermissionCatalog.groups(standFirst: true)
        #expect(groups.first?.area == "pos")
        let flat = groups.flatMap(\.permissions)
        #expect(flat.count == PermissionCatalog.all.count)
        #expect(Set(flat) == Set(PermissionCatalog.all))
        #expect(PermissionCatalog.split("clients:read").action == "read")
    }

    @Test func standPickerOnlyForStandLimitedMembersWithoutAWorker() throws {
        let decode = { (s: String) in try APICoding.decoder().decode(StaffOut.self, from: Data(s.utf8)) }
        #expect(RoleRules.picksStands(try decode(staff()), roles: []))
        #expect(!RoleRules.picksStands(try decode(staff(bundle: "finance")), roles: []))
        #expect(!RoleRules.picksStands(try decode(staff(workerID: workerID)), roles: []))
        #expect(RoleRules.canSaveStands([UUID()], current: []))
        #expect(!RoleRules.canSaveStands([], current: []))
    }

    // MARK: the worker's details

    @Test func editSendsEveryFieldThenTheNewPin() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, branches))
        t.on("GET", "/v1/shop/workers", .json(200, "[\(worker())]"))
        t.on("PUT", "/v1/shop/workers/\(workerID)", .json(200, worker(rate: "5000", commission: "null", active: false)))
        t.on("PUT", "/v1/shop/workers/\(workerID)/pin", .json(200, worker()))
        let model = WorkerFormModel(api: makeClient(t), workerID: UUID(uuidString: workerID))
        await model.load()
        #expect(model.phase == .ready)
        #expect(model.rate == "45.5" && model.commission == "7.5")
        #expect(model.showsBranches)
        model.rate = "50"
        model.commission = ""
        model.active = false
        model.branchIDs.insert(try #require(UUID(uuidString: standB)))
        model.pin = "4321"
        #expect(await model.save())
        let body = json(try #require(t.requests(to: "/v1/shop/workers/\(workerID)").last))
        #expect(body["hourly_rate_agorot"] as? Int == 5000)
        #expect(body["commission_bps"] == nil)
        #expect(body["active"] as? Bool == false)
        #expect((body["branch_ids"] as? [String])?.count == 2)
        #expect(body["google_email"] == nil)
        let pin = json(try #require(t.requests(to: "/v1/shop/workers/\(workerID)/pin").first))
        #expect(pin["pin"] as? String == "4321")
        #expect(model.pin.isEmpty)
    }

    @Test func newWorkerNeedsAPinAndShowsTheConflict() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, branches))
        t.on("POST", "/v1/shop/workers", problem(409, "worker-phone-taken"))
        let model = WorkerFormModel(api: makeClient(t), workerID: nil)
        await model.load()
        model.name = "יוסי"
        #expect(!model.canSave)
        model.pin = "1234"
        model.rate = "abc"
        #expect(!model.canSave)
        model.rate = "40"
        #expect(model.canSave)
        #expect(!(await model.save()))
        #expect(model.problem?.problem?.key == "worker-phone-taken")
        let body = json(try #require(t.requests(to: "/v1/shop/workers").last))
        #expect(body["pin"] as? String == "1234")
        #expect(body["hourly_rate_agorot"] as? Int == 4000)
    }

    @Test func aWorkerWhoIsGoneSaysSo() async {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, branches))
        t.on("GET", "/v1/shop/workers", .json(200, "[]"))
        let model = WorkerFormModel(api: makeClient(t), workerID: UUID(uuidString: workerID))
        await model.load()
        #expect(model.phase == .missing)
        #expect(!model.canSave)
    }

    @Test func exportAsksForCsvInTheLocale() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/worker-report/export", .json(200, "name,sales\nנועה,3\n"))
        let model = WorkerExportModel(api: makeClient(t))
        let start = LocalDate(year: 2026, month: 11, day: 23)
        let end = LocalDate(year: 2026, month: 11, day: 29)
        let url = await model.export(start: start, end: end, locale: "en")
        #expect(url?.lastPathComponent == "workers-2026-11-23-2026-11-29.csv")
        let query = try #require(t.requests(to: "/v1/shop/worker-report/export").first?.url?.query)
        #expect(query.contains("format=csv") && query.contains("locale=en") && query.contains("start=2026-11-23"))
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: roles

    @Test func rolesCreateDeleteAndInstallTemplates() async throws {
        let t = MockTransport()
        let installed = #"{"id":"\#(roleID)","name":"מנהל משמרת","permissions":["ops:read"],"bundle":"shift_manager"}"#
        let custom = #"{"id":"8d000000-0000-4000-8000-0000000000e2","name":"קופאים","permissions":["pos:sell"],"bundle":null}"#
        t.on("GET", "/v1/roles", .json(200, "[]"), .json(200, "[\(installed)]"))
        t.on("GET", "/v1/stall-ops/roles", .json(200, #"[{"key":"shift_manager","permissions":["ops:read"],"role_id":null}]"#))
        t.on("POST", "/v1/stall-ops/roles/install", .json(200, #"[{"key":"shift_manager","permissions":["ops:read"],"role_id":"\#(roleID)"}]"#))
        t.on("POST", "/v1/roles", .json(201, custom))
        t.on("DELETE", "/v1/roles/8d000000-0000-4000-8000-0000000000e2", .json(204, ""))
        let model = CustomRolesModel(api: makeClient(t))
        await model.load()
        #expect(model.custom.isEmpty && model.missingBundles.count == 1)
        await model.installBundles()
        #expect(model.missingBundles.isEmpty)
        #expect(model.installed.first?.bundle == "shift_manager")
        #expect(model.notice == .installed)
        #expect(await model.save(nil, name: " קופאים ", permissions: ["pos:sell", "ai:use"]))
        let body = json(try #require(t.requests(to: "/v1/roles").last { $0.httpMethod == "POST" }))
        #expect(body["name"] as? String == "קופאים")
        #expect(body["permissions"] as? [String] == ["ai:use", "pos:sell"])
        #expect(model.custom.count == 1)
        await model.delete(try #require(model.custom.first))
        #expect(model.custom.isEmpty)
    }

    @Test func memberStandsAreSaved() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, branches))
        t.on("PUT", "/v1/staff/\(memberID)/branches", .json(200, staff(branches: [standB])))
        let member = try APICoding.decoder().decode(StaffOut.self, from: Data(staff().utf8))
        let model = StaffStandsModel(api: makeClient(t), member: member)
        await model.load()
        #expect(!model.canSave)
        model.picked.insert(try #require(UUID(uuidString: standB)))
        let out = await model.save()
        #expect(out?.branchIds?.first?.uuidString.lowercased() == standB)
        let body = json(try #require(t.requests(to: "/v1/staff/\(memberID)/branches").first))
        #expect((body["branch_ids"] as? [String])?.map { $0.lowercased() } == [standB])
    }

    // MARK: the account

    @Test func accountProfilePasswordAndPhone() async throws {
        let t = MockTransport()
        let meWithHint = Sample.ownerMe.replacingOccurrences(of: #""name":"דנה"}}"#, with: #""name":"דנה","signin_phone_hint":"4567"}}"#)
        t.on("GET", "/v1/auth/me", .json(200, Sample.ownerMe), .json(200, meWithHint))
        t.on("PATCH", "/v1/auth/profile", .json(200, Sample.ownerMe))
        t.on("POST", "/v1/auth/password", problem(422, "validation"))
        t.on("POST", "/v1/auth/profile/phone", .json(200, #"{"expires_in":600,"phone_hint":"4567"}"#))
        t.on("POST", "/v1/auth/profile/phone/confirm", .json(200, Sample.ownerMe))
        let model = AccountSettingsModel(api: makeClient(t))
        await model.load()
        #expect(model.name == "דנה" && model.locale == "he")
        #expect(!model.canSaveProfile)
        model.locale = "en"
        #expect(model.canSaveProfile)
        _ = await model.saveProfile()
        #expect(json(try #require(t.requests(to: "/v1/auth/profile").first))["locale"] as? String == "en")
        model.currentPassword = "old"
        model.newPassword = "short"
        #expect(model.newPasswordTooShort)
        model.newPassword = "a-long-password"
        #expect(!(await model.changePassword()))
        #expect(model.problem(.password)?.problem?.status == 422)
        model.phone = "054-123-4567"
        await model.sendCode()
        #expect(model.sentHint == "4567")
        model.code = "123456"
        #expect(await model.confirmPhone() != nil)
        #expect(model.signinPhoneHint == "4567")
        #expect(model.done == .phone)
    }

    @Test func aWrongPasswordForTheOtherAccountNeverSignsOut() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/auth/link-business/start", .json(401, #"{"type":"urn:epona:problem:bad-credentials","title":"x","status":401}"#),
             .json(200, #"{"methods":["sms"],"phone_hint":"•••• 4567","token":"tok-0123456789abcdefghij"}"#))
        t.on("POST", "/v1/auth/link-business/finish",
             .json(200, #"{"linked":["מאפיית שבת"],"me":\#(Sample.ownerMe)}"#))
        let flag = SignedOutFlag()
        let api = APIClient(environment: .production, transport: t, onUnauthenticated: { flag.fire() })
        let model = LinkBusinessModel(api: api)
        model.login = "other@example.com"
        model.password = "wrong"
        await model.start()
        #expect(model.problem?.problem?.key == "bad-credentials")
        #expect(!flag.fired)
        model.password = "right"
        await model.start()
        #expect(model.step?.phoneHint == "•••• 4567")
        model.code = "123456"
        #expect(await model.finish() != nil)
        #expect(model.linked == ["מאפיית שבת"])
        let body = json(try #require(t.requests(to: "/v1/auth/link-business/start").last))
        #expect(body["email"] as? String == "other@example.com")
    }

    // MARK: activity apps

    @Test func activitySettingsSaveTheGoalAndTheAppsOff() async throws {
        let t = MockTransport()
        let settings = """
        {"connected":{"garmin":3},"default_steps_goal":8000,"disabled_providers":[],
         "providers":[{"availability":"available","key":"garmin","kind":"oauth","metrics":["steps"],"name":"Garmin","status":"not_connected"},
                      {"availability":"coming_soon","key":"oura","kind":"oauth","metrics":["sleep"],"name":"Oura","status":"not_connected"}]}
        """
        t.on("GET", "/v1/activity/settings", .json(200, settings))
        t.on("PUT", "/v1/activity/settings", .json(200, settings.replacingOccurrences(of: #""disabled_providers":[]"#, with: #""disabled_providers":["oura"]"#)))
        let model = ActivitySettingsModel(api: makeClient(t))
        await model.load()
        #expect(model.connected("garmin") == 3)
        #expect(!model.canSave)
        model.goal = "100"
        #expect(model.goalInvalid && !model.canSave)
        model.goal = "10,000"
        model.setOffered("oura", false)
        #expect(await model.save())
        let body = json(try #require(t.requests(to: "/v1/activity/settings").last { $0.httpMethod == "PUT" }))
        #expect(body["default_steps_goal"] as? Int == 10000)
        #expect(body["disabled_providers"] as? [String] == ["oura"])
        #expect(model.saved)
    }

    // MARK: deep links

    @Test func settingsPathsOpenNatively() {
        #expect(DeepLink.route(forWebPath: "/settings/account") == .account)
        #expect(DeepLink.route(forWebPath: "/en/settings/activity") == .activitySettings)
        #expect(DeepLink.route(forWebPath: "/settings/staff") == .hub(.staff))
    }
}

/// Records whether the client reported the session as gone.
private final class SignedOutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _fired = false
    var fired: Bool { lock.withLock { _fired } }
    func fire() { lock.withLock { _fired = true } }
}
