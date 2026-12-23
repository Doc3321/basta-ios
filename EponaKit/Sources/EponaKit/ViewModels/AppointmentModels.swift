import Foundation
import Observation

/// The day's calendar ("תורים", the web's `/appointments` and a barber's `/barber`): one person at
/// a time on a phone, with the day of each; every change goes to the API and the day is read again.
@MainActor
@Observable
public final class CalendarModel {
    public private(set) var day: LocalDate
    public private(set) var people: [StaffCalendarOut] = []
    public private(set) var types: [AppointmentTypeOut] = []
    public private(set) var waiting: [WaitingOut] = []
    public private(set) var loaded = false
    /// Whose day is on screen.
    public var person: UUID?
    public var problem: APIError?
    /// One change at a time.
    public private(set) var busy = false

    /// A barber: no waiting list, no undoing payments, only themselves.
    public let own: Bool
    private let api: APIClient

    public init(api: APIClient, own: Bool, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.own = own
        self.day = today
    }

    /// The person on screen: the chosen one while they are still there, else the first.
    public var current: StaffCalendarOut? { people.first { $0.userId == person } ?? people.first }

    public func load() async {
        let asked = day
        do {
            let out = try await api.send(API.teamCalendar(day: asked))
            // A late answer for a day the person already left is dropped.
            guard asked == day else { return }
            people = out
            problem = nil
        } catch {
            guard asked == day else { return }
            problem = APIError.from(error)
        }
        loaded = true
        if types.isEmpty, let list = try? await api.send(API.listAppointmentTypes()) { types = list }
        guard !own else { return }
        let line = (try? await api.send(API.waitlist(day: asked))) ?? []
        if asked == day { waiting = line }
    }

    public func go(to next: LocalDate) async {
        guard next != day else { return }
        day = next
        people = []
        waiting = []
        loaded = false
        await load()
    }

    public func step(_ days: Int) async { await go(to: JerusalemTime.adding(days: days, to: day)) }

    /// The services this person gives (none listed on a service = anyone).
    public func services(for user: UUID?) -> [AppointmentTypeOut] {
        AppointmentLogic.services(types, for: user)
    }

    public func book(name: String, phone: String, type: UUID, staff: UUID?, at: Date) async -> Bool {
        let who = WalkInIn(name: name.trimmingCharacters(in: .whitespaces),
                           phone: AppointmentLogic.blankAsNil(phone))
        return await change {
            _ = try await self.api.send(API.bookAppointment(
                StaffAppointmentIn(customer: who, notes: nil, staffId: staff, startsAt: at, typeId: type)))
        }
    }

    public func move(_ item: CalendarItemOut, to at: Date, staff: UUID?) async -> Bool {
        await change {
            _ = try await self.api.send(API.moveAppointment(item.id, AppointmentMoveIn(staffId: staff, startsAt: at)))
        }
    }

    public func mark(_ item: CalendarItemOut, _ status: AppointmentStatus) async -> Bool {
        await change { _ = try await self.api.send(API.markAppointment(item.id, status)) }
    }

    public func pay(_ item: CalendarItemOut, agorot: Int, method: AppointmentPayMethod) async -> Bool {
        await change {
            _ = try await self.api.send(API.payAppointment(item.id, AppointmentPayIn(amountAgorot: agorot, method: method)))
        }
    }

    public func unpay(_ item: CalendarItemOut) async -> Bool {
        await change { _ = try await self.api.send(API.unpayAppointment(item.id)) }
    }

    /// Runs one change, then reads the day again either way (someone else may have changed it);
    /// what went wrong stays on screen.
    private func change(_ work: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        var failed: APIError?
        do { try await work() } catch { failed = APIError.from(error) }
        await load()
        if let failed { problem = failed }
        return failed == nil
    }
}

/// The barbers (`staff:manage`): each signs in with their phone and sees only their own calendar.
@MainActor
@Observable
public final class BarbersModel {
    public private(set) var list: [BarberOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public private(set) var added: BarberAddedOut?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            list = try await api.send(API.listBarbers())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func add(name: String, phone: String, locale: AppLocale) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            added = try await api.send(API.addBarber(BarberIn(
                name: name.trimmingCharacters(in: .whitespaces),
                phone: phone.trimmingCharacters(in: .whitespaces), sendSms: true, locale: locale)))
        } catch {
            problem = APIError.from(error)
            return false
        }
        await load()
        return true
    }

    public func remove(_ barber: BarberOut) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.removeBarber(barber.userId))
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// What each barber brought in (`payments:read`).
@MainActor
@Observable
public final class StaffRevenueModel {
    public private(set) var report: RevenueOut?
    public private(set) var period: RevenuePeriod = .today
    public var problem: APIError?
    private let api: APIClient
    private let today: LocalDate

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.today = today
    }

    public func load(_ next: RevenuePeriod? = nil) async {
        if let next, next != period {
            period = next
            report = nil
        }
        let asked = period
        do {
            let out = try await api.send(API.staffRevenue(start: asked.start(today), end: today))
            guard asked == period else { return }
            report = out
            problem = nil
        } catch {
            guard asked == period else { return }
            problem = APIError.from(error)
        }
    }
}
