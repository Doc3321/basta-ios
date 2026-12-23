import Foundation

extension API {
    // MARK: appointments ("תורים", `app/modules/scheduling`, `Models/Appointments.swift`)

    /// Everyone who can be booked, side by side; a barber gets themselves only.
    public static func teamCalendar(day: LocalDate) -> Endpoint<[StaffCalendarOut]> {
        .init(.get, "/v1/calendar/team", query: [q("start", day), q("days", "1")].compactMap { $0 })
    }
    public static func listAppointmentTypes() -> Endpoint<[AppointmentTypeOut]> {
        .init(.get, "/v1/appointment-types")
    }
    /// 409 `slot-taken` when something is already there.
    public static func bookAppointment(_ body: StaffAppointmentIn) -> Endpoint<AppointmentOut> {
        .json(.post, "/v1/appointments", body)
    }
    /// Another time and/or person, same length (409 `slot-taken`, `staff-not-for-type`).
    public static func moveAppointment(_ appointment: UUID, _ body: AppointmentMoveIn) -> Endpoint<AppointmentOut> {
        .json(.post, "/v1/appointments/\(id(appointment))/move", body)
    }
    public static func markAppointment(_ appointment: UUID, _ status: AppointmentStatus) -> Endpoint<AppointmentOut> {
        .json(.patch, "/v1/appointments/\(id(appointment))", AppointmentPatchIn(status: status))
    }
    /// Records what the customer paid, once (409 `appointment-paid`), and marks it done.
    public static func payAppointment(_ appointment: UUID, _ body: AppointmentPayIn) -> Endpoint<AppointmentPaidOut> {
        .json(.post, "/v1/appointments/\(id(appointment))/pay", body)
    }
    /// A payment recorded by mistake (`payments:manage`).
    public static func unpayAppointment(_ appointment: UUID) -> Endpoint<AppointmentPaidOut> {
        .init(.post, "/v1/appointments/\(id(appointment))/unpay")
    }
    /// Who waits for a time on a day, longest first (`booking:read`).
    public static func waitlist(day: LocalDate) -> Endpoint<[WaitingOut]> {
        .init(.get, "/v1/calendar/waitlist", query: [q("day", day)].compactMap { $0 })
    }
    /// What each person brought in, both days included (`payments:read`).
    public static func staffRevenue(start: LocalDate, end: LocalDate) -> Endpoint<RevenueOut> {
        .init(.get, "/v1/calendar/revenue", query: [q("start", start), q("end", end)].compactMap { $0 })
    }

    public static func listBarbers() -> Endpoint<[BarberOut]> { .init(.get, "/v1/barbers") }
    /// 201; 409 `barber-exists`, `phone-in-other-business`.
    public static func addBarber(_ body: BarberIn) -> Endpoint<BarberAddedOut> {
        .json(.post, "/v1/barbers", body)
    }
    /// 204; 409 `barber-has-appointments` while customers are still booked with them.
    public static func removeBarber(_ user: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/barbers/\(id(user))")
    }
}
