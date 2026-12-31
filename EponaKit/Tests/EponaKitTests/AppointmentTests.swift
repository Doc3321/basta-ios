import Foundation
import Testing
@testable import EponaKit

/// Appointments ("תורים"): the day of each person, booking, moving, the money, and who gets
/// which tabs.
@MainActor
struct AppointmentTests {
    static let danny = "7c000000-0000-4000-8000-0000000000d1"
    static let avi = "7c000000-0000-4000-8000-0000000000a1"
    static let cut = "8a000000-0000-4000-8000-0000000000c1"
    static let colour = "8a000000-0000-4000-8000-0000000000c2"
    static let appt = "9a000000-0000-4000-8000-000000000001"
    static let today = LocalDate(year: 2026, month: 10, day: 4)

    static func item(status: String = "booked", paid: String = "null", method: String = "null") -> String {
        """
        {"kind":"appointment","id":"\(appt)","title":"תספורת: יוסי","starts_at":"2026-10-04T07:00:00",
         "ends_at":"2026-10-04T07:30:00","meta":{"status":"\(status)","client_id":"\(avi)","client":"יוסי","service":"תספורת",
         "confirmed":true,"price_agorot":8000,"paid_agorot":\(paid),"paid_method":\(method)}}
        """
    }

    static func team(_ items: String = item()) -> String {
        """
        [{"user_id":"\(danny)","name":"דני","items":[\(items)]},{"user_id":"\(avi)","name":"אבי","items":[]}]
        """
    }

    static let types = """
    [{"id":"\(cut)","name":"תספורת","duration_min":30,"price_agorot":8000,"staff_ids":[]},
     {"id":"\(colour)","name":"צבע","duration_min":90,"price_agorot":null,"staff_ids":["\(danny)"]}]
    """

    private func transport(_ items: String = item()) -> MockTransport {
        let t = MockTransport()
        t.on("GET", "/v1/calendar/team", .json(200, Self.team(items)))
        t.on("GET", "/v1/appointment-types", .json(200, Self.types))
        t.on("GET", "/v1/calendar/waitlist", .json(200, "[]"))
        return t
    }

    private func block(_ n: Int, _ from: String, _ to: String, kind: String = "appointment") throws -> CalendarItemOut {
        let json = """
        {"kind":"\(kind)","id":"9a000000-0000-4000-8000-0000000000\(n)","title":"x","starts_at":"\(from)","ends_at":"\(to)","meta":{}}
        """
        return try APICoding.decoder().decode(CalendarItemOut.self, from: Data(json.utf8))
    }

    @Test func theDayGrid() throws {
        // October is UTC+3: 10:00–11:30, 11:00–11:20 beside it, 11:15 in the third lane, 12:00 alone again.
        let day = [try block(11, "2026-10-04T07:00:00", "2026-10-04T08:30:00"),
                   try block(12, "2026-10-04T08:00:00", "2026-10-04T08:20:00"),
                   try block(13, "2026-10-04T08:15:00", "2026-10-04T08:45:00"),
                   try block(14, "2026-10-04T09:00:00", "2026-10-04T09:05:00")]
        let team = [StaffCalendarOut(items: day, name: "דני", userId: UUID())]
        #expect(AppointmentLogic.hours(team, on: Self.today) == 8...21)
        let placed = AppointmentLogic.place(day, on: Self.today, hours: 8...21)
        #expect(placed.map(\.top) == [120, 180, 195, 240])
        #expect(placed.map(\.minutes) == [90, 20, 30, 15])  // never thinner than a quarter hour
        #expect(placed.map(\.lane) == [0, 1, 2, 0])
        #expect(placed.map(\.lanes) == [3, 3, 3, 1])
        // Early and late bookings widen the day; a day off does not, and is cut to it.
        let early = try block(15, "2026-10-04T03:30:00", "2026-10-04T04:00:00")
        let late = try block(16, "2026-10-04T18:30:00", "2026-10-04T19:10:00")
        let off = try block(17, "2026-10-03T21:00:00", "2026-10-05T21:00:00", kind: "time_off")
        #expect(AppointmentLogic.hours([StaffCalendarOut(items: [early, late, off], name: "", userId: UUID())], on: Self.today) == 6...23)
        #expect(AppointmentLogic.hours([StaffCalendarOut(items: [off], name: "", userId: UUID())], on: Self.today) == 8...21)
        let whole = try #require(AppointmentLogic.place([off], on: Self.today, hours: 8...21).first)
        #expect(whole.top == 0 && whole.minutes == 13 * 60)
        #expect(AppointmentLogic.place([early], on: Self.today, hours: 8...21).isEmpty)
    }

    @Test func theDayOfEachPerson() async throws {
        let t = transport()
        let model = CalendarModel(api: makeClient(t), own: false, today: Self.today)
        await model.load()
        #expect(model.people.map(\.name) == ["דני", "אבי"])
        #expect(model.current?.name == "דני")
        let item = try #require(model.current?.items.first)
        #expect(item.client == "יוסי" && item.service == "תספורת" && item.status == .booked)
        #expect(item.confirmed && item.priceAgorot == 8000 && item.paidAgorot == nil)
        #expect(JerusalemTime.clock(item.startsAt) == "10:00")  // stored UTC, no zone
        #expect(AppointmentLogic.canPay(item) && AppointmentLogic.canMove(item))
        // Services anyone gives, and those naming the person.
        #expect(model.services(for: UUID(uuidString: Self.danny)).map(\.name) == ["תספורת", "צבע"])
        #expect(model.services(for: UUID(uuidString: Self.avi)).map(\.name) == ["תספורת"])
        await model.step(1)
        #expect(model.day == LocalDate(year: 2026, month: 10, day: 5))
        let last = try #require(t.requests(to: "/v1/calendar/team").last?.url?.query)
        #expect(last.contains("start=2026-10-05"))
    }

    @Test func bookingMovingAndTheMoney() async throws {
        let t = transport()
        let out = #"{"id":"\#(Self.appt)","type_id":"\#(Self.cut)","client_id":"\#(Self.avi)","staff_id":"\#(Self.danny)","starts_at":"2026-10-04T07:00:00","ends_at":"2026-10-04T07:30:00","status":"booked","notes":null}"#
        t.on("POST", "/v1/appointments", .json(201, out))
        t.on("POST", "/v1/appointments/\(Self.appt)/move", problem(409, "slot-taken"), .json(200, out))
        t.on("POST", "/v1/appointments/\(Self.appt)/pay",
             .json(201, #"{"id":"\#(Self.appt)","status":"done","paid_agorot":8000,"paid_method":"bit"}"#))
        let model = CalendarModel(api: makeClient(t), own: false, today: Self.today)
        await model.load()
        let item = try #require(model.current?.items.first)

        let at = try #require(APIDateTime.parse("2026-10-04T08:00:00Z"))
        #expect(await model.book(name: " דנה ", phone: " ", type: UUID(uuidString: Self.cut)!, staff: nil, at: at))
        let sent = json(try #require(t.requests(to: "/v1/appointments").last))
        let who = try #require(sent["customer"] as? [String: Any])
        #expect(who["name"] as? String == "דנה" && who["phone"] == nil)
        #expect((sent["starts_at"] as? String)?.hasSuffix("Z") == true)

        // Refused: it stays, with the reason on screen; then it works.
        #expect(await model.move(item, to: at, staff: nil) == false)
        #expect(model.problem?.problem?.key == "slot-taken")
        #expect(await model.move(item, to: at, staff: nil))
        #expect(model.problem == nil)

        #expect(await model.pay(item, agorot: 8000, method: .bit))
        let pay = json(try #require(t.requests(to: "/v1/appointments/\(Self.appt)/pay").last))
        #expect(pay["amount_agorot"] as? Int == 8000 && pay["method"] as? String == "bit")
    }

    @Test func paidAndPastAppointments() throws {
        func decode(_ text: String) throws -> CalendarItemOut {
            try APICoding.decoder().decode(CalendarItemOut.self, from: Data(text.utf8))
        }
        let paid = try decode(Self.item(status: "done", paid: "9000", method: #""card_terminal""#))
        #expect(paid.paidAgorot == 9000 && paid.paidMethod == .cardTerminal)
        #expect(!AppointmentLogic.canPay(paid) && !AppointmentLogic.canMove(paid))
        #expect(AppointmentLogic.canPay(try decode(Self.item(status: "done"))))
        #expect(!AppointmentLogic.canPay(try decode(Self.item(status: "no_show"))))
        #expect(try decode(Self.item(status: "later")).status == .unknown)
        let sums = AppointmentLogic.methods(["bit": 100, "cash": 200, "crypto": 5, "paybox": 0])
        #expect(sums.map(\.method) == [.cash, .bit, .unknown])
    }

    @Test func aBarberAsksForNobodyElsesThings() async {
        let t = transport()
        let model = CalendarModel(api: makeClient(t), own: true, today: Self.today)
        await model.load()
        #expect(t.requests(to: "/v1/calendar/waitlist").isEmpty)
    }

    @Test func tabsForABarberAndABarbershop() {
        let barber = Capabilities(permissions: ["booking:self"], role: "staff")
        #expect(barber.calendarOnly && barber.tabs == [.calendar, .more] && barber.home == .calendar)
        #expect(!barber.salonLayout(type: "hair"))
        let owner = Capabilities(permissions: ["booking:read", "booking:self", "chain:read", "pos:sell"], role: "owner")
        #expect(!owner.calendarOnly && owner.salonLayout(type: "hair"))
        // Every other business keeps the stands' layout, whatever it has switched on.
        for type in ["flower_shop", "market_stall", "coach", "clinic", "nails", "other", nil] as [String?] {
            #expect(!owner.salonLayout(type: type))
        }
    }

    @Test func theTypeComesFromTheServer() async {
        let t = MockTransport()
        t.on("GET", "/v1/onboarding", .json(200, #"{"business_type":{"key":"coach"}}"#), problem(500, "x"))
        let hub = BusinessHubModel(api: makeClient(t))
        #expect(await hub.loadType())
        #expect(hub.type == "coach")
        // A failure says so, so the layout on screen stays.
        #expect(await hub.loadType() == false)
        #expect(hub.type == "coach")
    }

    @Test func periodsAndTimes() {
        let wednesday = LocalDate(year: 2026, month: 10, day: 7)
        #expect(RevenuePeriod.today.start(wednesday) == wednesday)
        #expect(RevenuePeriod.week.start(wednesday) == LocalDate(year: 2026, month: 10, day: 4))
        #expect(RevenuePeriod.month.start(wednesday) == LocalDate(year: 2026, month: 10, day: 1))
        // 09:30 exactly stays; another day opens at 10:00.
        #expect(JerusalemTime.clock(AppointmentLogic.firstTime(on: Self.today, now: fixedNow)) == "09:30")
        #expect(JerusalemTime.clock(AppointmentLogic.firstTime(on: Self.today, now: fixedNow.addingTimeInterval(60))) == "09:45")
        #expect(JerusalemTime.clock(AppointmentLogic.firstTime(on: wednesday, now: fixedNow)) == "10:00")
    }
}
