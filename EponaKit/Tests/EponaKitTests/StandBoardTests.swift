import Foundation
import Testing
@testable import EponaKit

@Suite("The stand app's screens: chips, search, sort, stock value, map, invites, tabs")
struct StandBoardTests {
    private var rows: [EmployeeRowOut] {
        get throws { try APICoding.decoder().decode(EmployeesOut.self, from: Data(ControlSample.employees.utf8)).rows }
    }

    @Test func chipCountsLeaveClosedDaysOutOfLowAndRefill() throws {
        let r = try rows
        let counts = EmployeeFilter.counts(r)
        #expect(counts[.all] == 4)
        #expect(counts[.active] == 3)  // רון is closed and off shift
        #expect(counts[.low] == 1)  // מאיה
        #expect(counts[.refill] == 1)  // דנה; רון is red but closed
    }

    @Test func transferLineQuantityStaysWithinWhatTheSenderCanSpare() {
        // Mirrors the web's `control-logic.clampQty`.
        #expect(TransferQuantity.clamp(0, max: 6) == 1)
        #expect(TransferQuantity.clamp(9, max: 6) == 6)
        #expect(TransferQuantity.clamp(3, max: 0) == 1)
        #expect(TransferQuantity.clamp(4, max: 6) == 4)
    }

    @Test func expectedBreakdownAddsUp() throws {
        let json = """
        [{"product_id":"7b000000-0000-4000-8000-0000000000a1","name_he":"ורדים","name_en":"Roses","units":10,"price_agorot":1000,"total_agorot":10000},
         {"product_id":"7b000000-0000-4000-8000-0000000000a2","name_he":"גרברות","name_en":"Gerberas","units":2,"price_agorot":8000,"total_agorot":16000}]
        """
        let lines = try APICoding.decoder().decode([ExpectedLineOut].self, from: Data(json.utf8))
        let sum = ExpectedBreakdown.totals(lines)
        #expect(sum.units == 12)
        #expect(sum.totalAgorot == 26_000)
    }

    @Test func defaultOrderIsRedFirstWithClosedLast() throws {
        let r = try rows
        #expect(EmployeeBoard.rows(r).map(\.name) == ["דנה", "מאיה", "יוסי", "רון"])
        #expect(EmployeeBoard.rows(r, filter: .refill).map(\.name) == ["דנה"])
        #expect(EmployeeBoard.rows(r, sort: .fewest).map(\.name) == ["דנה", "מאיה", "יוסי", "רון"])
        #expect(EmployeeBoard.rows(r, sort: .stand).first?.branchName == "BIG")
    }

    @Test func searchFindsNameStandOrNumber() throws {
        let r = try rows
        #expect(EmployeeBoard.rows(r, query: "#129").map(\.name) == ["דנה"])
        #expect(EmployeeBoard.rows(r, query: "מחנה").count == 2)
        #expect(EmployeeBoard.rows(r, query: "  ").count == 4)
        #expect(EmployeeBoard.rows(r, query: "big").count == 2)
    }

    @Test func stockValueAtCatalogPrices() throws {
        let gerbera = UUID(uuidString: ControlSample.gerbera)!
        let rose = UUID(uuidString: "7b000000-0000-4000-8000-0000000000a2")!
        let products = try APICoding.decoder().decode([EmployeeProductOut].self, from: Data("""
        [{"product_id":"\(gerbera.uuidString)","name_he":"גרברות","name_en":"","kind":null,"photo_url":null,"supplied":10,"left":2,"sold":8,"status":"urgent"},
         {"product_id":"\(rose.uuidString)","name_he":"ורדים","name_en":"","kind":null,"photo_url":null,"supplied":10,"left":5,"sold":5,"status":"low"}]
        """.utf8))
        let prices = [gerbera: 6000, rose: 7000]
        #expect(StockValue.of(products, prices: prices) == 2 * 6000 + 5 * 7000)
        #expect(StockValue.priced(products, prices: prices))
        #expect(!StockValue.priced(products, prices: [gerbera: 6000]))

        let cards = try APICoding.decoder().decode([ProductCardOut].self, from: Data("""
        [{"product_id":"\(rose.uuidString)","name_he":"ורדים","name_en":"","kind":null,"category":null,"price_agorot":7000,"photo_url":null},
         {"product_id":"7b000000-0000-4000-8000-0000000000a9","name_he":"חדש","name_en":"","kind":null,"category":null,"price_agorot":5000,"photo_url":null},
         {"product_id":"\(gerbera.uuidString)","name_he":"גרברות","name_en":"","kind":null,"category":null,"price_agorot":6000,"photo_url":"/p.jpg"}]
        """.utf8))
        let stock = WorkerStock.rows(cards: cards, stock: products)
        // Theirs red first, then the catalog's new product with nothing handed out.
        #expect(stock.map(\.nameHe) == ["גרברות", "ורדים", "חדש"])
        #expect(stock.first?.photoUrl == "/p.jpg")
        #expect(stock.last?.status == .notHanded)
        #expect(stock.last?.priceAgorot == 5000)
    }

    @Test func forecastComparison() throws {
        #expect(ForecastCompare.pct(forecast: 11_200, extras: ControlExtras(forecastBaselineAgorot: 10_000)) == 12)
        #expect(ForecastCompare.pct(forecast: 9_000, extras: ControlExtras(forecastBaselineAgorot: 10_000)) == -10)
        #expect(ForecastCompare.pct(forecast: 9_000, extras: ControlExtras(forecastChangePct: 4.6)) == 5)
        #expect(ForecastCompare.pct(forecast: 9_000, extras: ControlExtras()) == nil)
        #expect(ForecastCompare.pct(forecast: 9_000, extras: ControlExtras(forecastBaselineAgorot: 0)) == nil)
    }

    @Test func extrasAreReadWhenPresentAndNeverFailTheDecode() throws {
        let plain = try APICoding.decoder().decode(Extended<ControlOut, ControlExtras>.self, from: Data(ControlSample.control.utf8))
        #expect(plain.base.bunchesLeft == 86)
        #expect(plain.extra == ControlExtras())
        let more = ControlSample.control.replacingOccurrences(
            of: "\"scoped\":false", with: "\"scoped\":false,\"forecast_same_weekday_agorot\":725000,\"stock_value_agorot\":516000")
        let rich = try APICoding.decoder().decode(Extended<ControlOut, ControlExtras>.self, from: Data(more.utf8))
        #expect(rich.extra.forecastBaselineAgorot == 725_000)
        #expect(rich.extra.stockValueAgorot == 516_000)
        let odd = ControlSample.control.replacingOccurrences(of: "\"scoped\":false", with: "\"scoped\":false,\"stock_value_agorot\":\"x\"")
        #expect(try APICoding.decoder().decode(Extended<ControlOut, ControlExtras>.self, from: Data(odd.utf8)).extra.stockValueAgorot == nil)
    }

    @Test func standsOnTheMapAreRedFirstAndOnlyWithAPoint() throws {
        let control = try APICoding.decoder().decode(ControlOut.self, from: Data(ControlSample.control.utf8))
        let today = try APICoding.decoder().decode([BranchTodayOut].self, from: Data(branchesJSON.utf8))
        let points = StandPoints.join(control.stands, today)
        #expect(points.map(\.stand.name) == ["BIG", "מחנה 80"])
        #expect(points.first?.lat == 32.1)
    }

    @Test func inviteState() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let live = EmployeeInviteOut(url: "https://x/i/1", expiresAt: now.addingTimeInterval(3600), smsSent: false)
        let old = EmployeeInviteOut(url: "https://x/i/1", expiresAt: now.addingTimeInterval(-1), smsSent: true)
        #expect(WorkerInvites.state(hasLogin: true, serverPending: nil, local: live, now: now) == .connected)
        #expect(WorkerInvites.state(hasLogin: false, serverPending: true, local: nil, now: now) == .pending)
        #expect(WorkerInvites.state(hasLogin: nil, serverPending: nil, local: live, now: now) == .pending)
        #expect(WorkerInvites.state(hasLogin: false, serverPending: nil, local: old, now: now) == .none)
        #expect(WorkerInvites.phone(" 054-123 4567 ") == "0541234567")
        #expect(WorkerInvites.phone("+972 54 1234567") == "+972541234567")
        #expect(WorkerInvites.phone("12") == nil)
        let pin = PinCode.random()
        #expect(PinCode.isValid(pin) && pin.count == 4)
        #expect(!PinCode.isValid("12a4"))
        #expect(!PinCode.isValid("123"))
    }

    @Test func inviteBodyIsSnakeCase() throws {
        let data = try APICoding.encoder().encode(EmployeeInviteIn(bundle: InviteBundle.stallEmployee.rawValue, phone: nil, sendSms: true))
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"send_sms\":true"))
        #expect(json.contains("\"bundle\":\"stall_employee\""))
    }

    @Test func standTabsFollowPermissions() {
        let owner = Capabilities(
            permissions: ["chain:read", "ops:read", "ops:manage", "supply:manage", "shop:read", "shop:manage", "pos:sell"],
            role: "owner")
        #expect(owner.standLayoutEligible)
        #expect(owner.standTabs == [.today, .employees, .sale, .stock, .more])
        let viewer = Capabilities(permissions: ["chain:read", "ops:read"], role: "manager")
        #expect(viewer.standTabs == [.today, .employees, .stock, .more])
        let employee = Capabilities(permissions: ["station:self", "pos:sell"], role: "employee")
        #expect(!employee.standLayoutEligible)
        let branchManager = Capabilities(permissions: ["ops:read"], role: "manager")
        #expect(!branchManager.standLayoutEligible)
    }

    @Test func wholeSaleDiscountByPercent() throws {
        let items = try APICoding.decoder().decode([PosCatalogItem].self, from: Data(catalogJSON.utf8))
        var cart = Cart()
        cart.add(items[0])
        cart.add(items[0])
        cart.add(items[1])
        #expect(cart.quantity(of: items[0].productId) == 2)
        let off = cart.withPercentDiscount(10, reason: "regular", note: nil)
        #expect(off.discountAgorot == 1400 + 600)
        #expect(off.lines.allSatisfy { $0.discountReason == "regular" })
        #expect(cart.withPercentDiscount(0, reason: nil, note: nil) == cart)
        cart.removeOne(of: items[0].productId)
        #expect(cart.quantity(of: items[0].productId) == 1)
        cart.removeOne(of: items[1].productId)
        #expect(cart.count == 1)
    }

    private let branchesJSON = """
    [{"id":"\(ControlSample.big)","name":"BIG","city":null,"lat":32.1,"lng":34.8,"open_now":true,"sales_agorot":0,"last_week_agorot":0,"transactions":0,"alerts":0,"on_shift":[],"active":true,"cash_difference_agorot":null,"low_stock":[],"online_agorot":0,"open_shifts":0,"orders_waiting":0,"sold_out":[]},
     {"id":"\(ControlSample.camp)","name":"מחנה 80","city":null,"lat":32.5,"lng":34.9,"open_now":true,"sales_agorot":0,"last_week_agorot":0,"transactions":0,"alerts":0,"on_shift":[],"active":true,"cash_difference_agorot":null,"low_stock":[],"online_agorot":0,"open_shifts":0,"orders_waiting":0,"sold_out":[]},
     {"id":"7c000000-0000-4000-8000-0000000000b3","name":"גן שמואל","city":null,"lat":null,"lng":null,"open_now":false,"sales_agorot":0,"last_week_agorot":0,"transactions":0,"alerts":0,"on_shift":[],"active":true,"cash_difference_agorot":null,"low_stock":[],"online_agorot":0,"open_shifts":0,"orders_waiting":0,"sold_out":[]}]
    """

    private let catalogJSON = """
    [{"product_id":"7b000000-0000-4000-8000-0000000000a1","name_he":"ורדים","name_en":"Roses","price_agorot":7000,"options":[],"category_id":null,"photo_url":null,"remaining":null},
     {"product_id":"7b000000-0000-4000-8000-0000000000a2","name_he":"גרברות","name_en":"Gerberas","price_agorot":6000,"options":[],"category_id":null,"photo_url":null,"remaining":null}]
    """
}
