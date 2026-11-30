import Foundation
import Testing
@testable import EponaKit

// The payments ledger, the stands comparison and the office team (the web's `/payments`,
// `/chain/compare`, `/settings/staff`): view models against a canned API, the pure helpers and
// the hub / deep-link wiring.

private let paidID = "5a000000-0000-4000-8000-0000000000a1"
private let memberID = "6b000000-0000-4000-8000-0000000000b1"
private let meID = UUID(uuidString: "6b000000-0000-4000-8000-0000000000ff")!

private func payment(_ status: String, id: String = paidID) -> String {
    """
    {"id":"\(id)","client_id":null,"product_id":null,"description":"חבילת 10 אימונים","amount_agorot":45000,
     "platform_fee_agorot":675,"status":"\(status)","method":"online","paid_at":"2026-10-04T06:30:00Z","discount_agorot":0}
    """
}

private let summary = #"{"gross_agorot":120000,"platform_fees_agorot":1800,"net_agorot":118200,"payments":4}"#

private func member(role: String = "staff", roleID: String? = nil, status: String = "active", hint: String? = "4567",
                    user: String = "6b000000-0000-4000-8000-0000000000c1") -> String {
    """
    {"membership_id":"\(memberID)","user_id":"\(user)","name":"דנה","email":"dana@example.com","role":"\(role)",
     "role_id":\(roleID.map { "\"\($0)\"" } ?? "null"),"status":"\(status)","bundle":null,"branch_ids":[],
     "signin_phone_hint":\(hint.map { "\"\($0)\"" } ?? "null"),"worker_id":null}
    """
}

private let invites = """
[{"id":"7c000000-0000-4000-8000-0000000000d1","email":"new@example.com","role":"staff","role_id":null,"expires_at":"2026-10-11T06:30:00Z","accepted":false,"link":null},
 {"id":"7c000000-0000-4000-8000-0000000000d2","email":"old@example.com","role":"staff","role_id":null,"expires_at":"2026-10-11T06:30:00Z","accepted":true,"link":null}]
"""
private let roles = #"[{"id":"8d000000-0000-4000-8000-0000000000e1","name":"מנהל משמרת","permissions":["ops:read"],"bundle":"shift_manager"}]"#

@Suite("Office admin: payments, compare, staff")
@MainActor
struct OfficeAdminTests {
    // MARK: payments

    @Test func ledgerLoadsTheMonthAndFilters() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/payments", .json(200, "[\(payment("succeeded"))]"), .json(200, "[]"))
        t.on("GET", "/v1/payments/summary", .json(200, summary))
        let model = PaymentsLedgerModel(api: makeClient(t))
        await model.load(today: LocalDate(year: 2026, month: 10, day: 14))
        #expect(model.payments?.count == 1)
        #expect(model.summary?.netAgorot == 118_200 && model.summary?.payments == 4)
        let sum = try #require(t.requests(to: "/v1/payments/summary").first)
        #expect(sum.url?.query == "start=2026-10-01")
        await model.filter(.refunded)
        let filtered = try #require(t.requests(to: "/v1/payments").last)
        #expect(filtered.url?.query?.contains("status=refunded") == true)
        #expect(model.payments == [])
    }

    @Test func refundOnceAndShowTheConflict() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/payments", .json(200, "[\(payment("succeeded"))]"), .json(200, "[\(payment("refunded"))]"),
             .json(200, "[\(payment("refunded"))]"))
        t.on("GET", "/v1/payments/summary", .json(200, summary))
        t.on("POST", "/v1/payments/\(paidID)/refund", .json(200, payment("refunded")), problem(409, "conflict"))
        let model = PaymentsLedgerModel(api: makeClient(t))
        await model.load()
        let p = try #require(model.payments?.first)
        #expect(model.canRefund(p))
        #expect(await model.refund(p))
        #expect(model.payments?.first?.state == .refunded)
        #expect(!model.canRefund(try #require(model.payments?.first)))
        // A second tap from a stale screen: the API's 409 is shown and the list is re-read.
        #expect(!(await model.refund(p)))
        #expect(model.problem?.problem?.key == "conflict")
        #expect(model.payments?.first?.state == .refunded)
    }

    // MARK: compare

    @Test func comparePresetsMatchTheWeb() {
        let today = LocalDate(year: 2026, month: 3, day: 10)
        #expect(ComparePreset.days7.range(today: today).start == LocalDate(year: 2026, month: 3, day: 4))
        #expect(ComparePreset.days28.range(today: today).start == LocalDate(year: 2026, month: 2, day: 11))
        #expect(ComparePreset.month.range(today: today).start == LocalDate(year: 2026, month: 3, day: 1))
        let last = ComparePreset.lastMonth.range(today: today)
        #expect(last.start == LocalDate(year: 2026, month: 2, day: 1) && last.end == LocalDate(year: 2026, month: 2, day: 28))
        #expect(CompareMath.change(120, 100) == 0.2)
        #expect(CompareMath.change(5, 0) == nil)
        #expect(CompareMath.share(25, 100) == 0.25 && CompareMath.share(1, 0) == 0)
        #expect(CompareMath.averageBasket(10_050, transactions: 3) == 3_400)
        #expect(CompareMath.averageBasket(100, transactions: 0) == 0)
    }

    @Test func compareLoadsTheRangeAndClampsCustomDates() async throws {
        let t = MockTransport()
        let body = """
        {"start":"2026-09-17","end":"2026-10-14","previous_start":"2026-08-20","previous_end":"2026-09-16",
         "rows":[{"id":"7c000000-0000-4000-8000-000000000001","name":"נתניה","city":"נתניה","active":true,"sales_agorot":90000,
                  "previous_agorot":80000,"transactions":30,"avg_basket_agorot":3000,"online_agorot":0,"stall_agorot":90000,
                  "open_hours":40.5,"per_open_hour_agorot":2222,"top_products":[{"name":"ורד","quantity":40,"agorot":60000}]}],
         "daily":[{"day":"2026-10-14","stall_agorot":5000,"online_agorot":0}],"hourly":[{"hour":9,"agorot":1200}],
         "sales_agorot":90000,"previous_agorot":80000,"transactions":30,"online_agorot":0,"channels":{"online":false}}
        """
        t.on("GET", "/v1/chain/comparison", .json(200, body))
        let today = LocalDate(year: 2026, month: 10, day: 14)
        let model = ChainCompareModel(api: makeClient(t), today: today)
        await model.load()
        let first = try #require(t.requests(to: "/v1/chain/comparison").first)
        #expect(first.url?.query == "start=2026-09-17&end=2026-10-14")
        #expect(model.data?.rows.first?.name == "נתניה")
        #expect(model.data?.showsOnline == false)
        await model.setRange(start: LocalDate(year: 2026, month: 10, day: 20), end: LocalDate(year: 2026, month: 10, day: 30))
        #expect(model.end == today && model.start == today && model.preset == nil)
        await model.choose(.days7)
        #expect(model.preset == .days7 && model.start == LocalDate(year: 2026, month: 10, day: 8))
    }

    // MARK: staff

    @Test func staffLoadsInvitesStillOpen() async {
        let t = MockTransport()
        t.on("GET", "/v1/staff", .json(200, "[\(member())]"))
        t.on("GET", "/v1/staff/invites", .json(200, invites))
        t.on("GET", "/v1/roles", .json(200, roles))
        let model = OfficeStaffModel(api: makeClient(t), hasPassword: true, hasSms: true)
        await model.load()
        #expect(model.staff?.first?.name == "דנה")
        #expect(model.invites.map(\.email) == ["new@example.com"])
        #expect(model.roles.first?.bundle == "shift_manager")
    }

    @Test func roleChangesSendRoleAndRoleID() async throws {
        let t = MockTransport()
        let roleID = "8d000000-0000-4000-8000-0000000000e1"
        t.on("GET", "/v1/staff", .json(200, "[\(member(roleID: roleID))]"))
        t.on("GET", "/v1/staff/invites", .json(200, "[]"))
        t.on("GET", "/v1/roles", .json(200, roles))
        t.on("PATCH", "/v1/staff/\(memberID)", .json(200, member()), .json(200, member(status: "disabled")))
        let model = OfficeStaffModel(api: makeClient(t), hasPassword: true, hasSms: true)
        await model.load()
        let dana = try #require(model.staff?.first)
        #expect(StaffRoleChoice(member: dana) == .role(UUID(uuidString: roleID)!))
        await model.setRole(dana, .staff)
        let body = json(try #require(t.requests(to: "/v1/staff/\(memberID)").first))
        #expect(body["role"] as? String == "staff")
        #expect(body.keys.contains("role_id") && body["role_id"] is NSNull)
        #expect(body["status"] == nil)
        #expect(model.notice == .saved)
        await model.setActive(try #require(model.staff?.first), false)
        let off = json(try #require(t.requests(to: "/v1/staff/\(memberID)").last))
        #expect(off["status"] as? String == "disabled" && off["role"] == nil)
        #expect(model.staff?.first?.isActive == false)
    }

    @Test func ownerInviteAsksForTheSecondFactorThenSendsAgain() async throws {
        let t = MockTransport()
        let sent = #"{"id":"7c000000-0000-4000-8000-0000000000d9","email":"p@example.com","role":"owner","role_id":null,"expires_at":"2026-10-11","accepted":false,"link":"https://app.eponaapp.com/join/x"}"#
        t.on("POST", "/v1/staff/invites", problem(403, "reverify-required"), .json(201, sent))
        t.on("POST", "/v1/auth/reverify", .json(200, #"{"ok":true}"#))
        let model = OfficeStaffModel(api: makeClient(t), hasPassword: false, hasSms: true)
        model.email = " p@example.com "
        model.inviteRole = .owner
        #expect(model.canInvite)
        await model.invite()
        #expect(model.verify.asking)
        #expect(model.problem == nil)
        model.verify.code = "123456"
        await model.verify.confirm()
        let posts = t.requests(to: "/v1/staff/invites").filter { $0.httpMethod == "POST" }
        #expect(posts.count == 2)
        #expect(json(posts[1])["email"] as? String == "p@example.com")
        #expect(json(posts[1])["role"] as? String == "owner")
        #expect(model.sent?.link != nil && model.email.isEmpty)
    }

    @Test func loginCodeAndRemove() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/staff", .json(200, "[\(member())]"))
        t.on("GET", "/v1/staff/invites", .json(200, "[]"))
        t.on("GET", "/v1/roles", .json(200, "[]"))
        t.on("POST", "/v1/staff/\(memberID)/login-code", .json(200, #"{"phone_hint":"4567","expires_in":600}"#))
        t.on("DELETE", "/v1/staff/\(memberID)", .json(204, ""))
        let model = OfficeStaffModel(api: makeClient(t), hasPassword: true, hasSms: true)
        await model.load()
        let dana = try #require(model.staff?.first)
        await model.sendLoginCode(dana)
        #expect(model.notice == .codeSent(name: "דנה", hint: "4567"))
        await model.remove(dana)
        #expect(model.staff == [])
        #expect(model.notice == .removed("דנה"))
    }

    @Test func staffRules() throws {
        let data = Data("[\(member()),\(member(role: "owner", user: meID.uuidString.lowercased())),\(member(hint: nil))]".utf8)
        let rows = try APICoding.decoder().decode([StaffOut].self, from: data)
        let staff = rows[0], me = rows[1], noPhone = rows[2]
        #expect(StaffRules.canEdit(staff, viewerIsOwner: false, viewerUserID: meID))
        #expect(!StaffRules.canEdit(me, viewerIsOwner: true, viewerUserID: meID))  // never yourself
        #expect(StaffRules.canSendCode(staff, viewerIsOwner: true, viewerUserID: meID))
        #expect(!StaffRules.canSendCode(staff, viewerIsOwner: false, viewerUserID: meID))
        #expect(!StaffRules.canSendCode(noPhone, viewerIsOwner: true, viewerUserID: meID))
        #expect(StaffRules.plausibleEmail("a@b.co") && !StaffRules.plausibleEmail("a@b") && !StaffRules.plausibleEmail("@b.co"))
        let options = StaffRoleChoice.options(roles: [], canGrantOwner: false)
        #expect(options == [.staff])
        #expect(StaffRoleChoice.options(roles: [], canGrantOwner: false, current: .owner).first == .owner)
    }

    // MARK: hub and links

    @Test func hubEntriesAndLinks() {
        #expect(DeepLink.route(forWebPath: "/payments") == .hub(.payments))
        #expect(DeepLink.route(forWebPath: "/en/chain/compare") == .hub(.compare))
        #expect(DeepLink.route(forWebPath: "/settings/staff") == .hub(.staff))
        #expect(DeepLink.route(forWebPath: "/payments/proofs") == .proofs(open: nil))
        let owner = Capabilities(permissions: ["payments:read", "chain:read", "staff:manage"], role: "owner")
        // The team has no feature switch; payments and the comparison follow theirs.
        let some = BusinessHub.entries(owner, features: ["pos"])
        #expect(some.contains(.staff) && !some.contains(.payments) && !some.contains(.compare))
        let all = BusinessHub.entries(owner, features: ["payments", "chain"])
        #expect(all.contains(.payments) && all.contains(.compare))
        let reader = Capabilities(permissions: ["chain:read"], role: "manager")
        let mine = BusinessHub.entries(reader, features: nil)
        #expect(mine.contains(.compare) && !mine.contains(.payments) && !mine.contains(.staff))
        let employee = Capabilities(permissions: ["station:self", "pos:sell"], role: "staff")
        #expect(BusinessHub.entries(employee, features: nil).isEmpty)
        #expect(HubEntry.staff.section == .team)
    }
}
