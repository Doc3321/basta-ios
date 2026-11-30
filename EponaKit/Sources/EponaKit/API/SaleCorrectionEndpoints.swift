import Foundation

extension API {
    // MARK: stock reports ("דיווחי מלאי", `stall_ops/stock_reports.py`, `Models/StockReports.swift`)

    /// The employees' waste / returns / short deliveries at my stands (`supply:manage`), pending
    /// by default, newest first.
    public static func listStockReports(status: StallReviewStatus = .pending) -> Endpoint<[StockReportOut]> {
        .init(.get, "/v1/stall-ops/stock-reports", query: [URLQueryItem(name: "status", value: status.rawValue)])
    }
    /// Approve (the quantity leaves the employee's stock) or reject (it stays theirs). Audited;
    /// 409 `stock-report-decided`.
    public static func decideStockReport(_ report: UUID, _ body: StockReportDecisionIn) -> Endpoint<StockReportOut> {
        .json(.post, "/v1/stall-ops/stock-reports/\(id(report))/decide", body)
    }

    // MARK: correcting recorded sales (`stall_ops/sale_edit.py`, `sale_requests.py`,
    // `Models/SaleCorrections.swift`)

    /// One day's recorded sales of a worker (`ops:read`, my stands); today by default.
    public static func listManagedSales(worker: UUID, day: LocalDate? = nil) -> Endpoint<ManagedSalesOut> {
        .init(.get, "/v1/stall-ops/sales", query: [q("worker_id", id(worker)), q("day", day)].compactMap { $0 })
    }
    /// "ערוך מכירה" (`ops:manage`): lines, prices, method, a lower amount; always with a reason.
    /// 409 `sale-day-locked` on a closed day, `sale-not-editable`, `sale-paid-online`, …
    public static func editManagedSale(_ sale: UUID, _ body: SaleEditIn) -> Endpoint<ManagedSaleOut> {
        .json(.post, "/v1/stall-ops/sales/\(id(sale))/edit", body)
    }
    /// "ביטול מכירה" (`ops:manage`): the till's own void; never a refund. 409
    /// `sale-already-cancelled`, `sale-day-locked`.
    public static func cancelManagedSale(_ sale: UUID, _ body: SaleCancelIn) -> Endpoint<ManagedSaleOut> {
        .json(.post, "/v1/stall-ops/sales/\(id(sale))/cancel", body)
    }
    /// The employees' "דווח על טעות" requests at my stands (`ops:manage`), pending by default.
    public static func listSaleCorrectionRequests(status: StallReviewStatus = .pending) -> Endpoint<[SaleCorrectionRequestOut]> {
        .init(.get, "/v1/stall-ops/sale-corrections", query: [URLQueryItem(name: "status", value: status.rawValue)])
    }
    /// "אשר תיקון" applies it (stock, money, the payment check); "דחה בקשה" changes nothing.
    /// 409 `sale-request-decided`.
    public static func decideSaleCorrectionRequest(_ request: UUID, _ body: SaleRequestDecisionIn) -> Endpoint<SaleCorrectionRequestOut> {
        .json(.post, "/v1/stall-ops/sale-corrections/\(id(request))/decide", body)
    }
    /// The signed-in employee's own sales of a day (`station:self`), today by default. A
    /// mistake is reported as a request (`openTicket` with kind `sale_edit` and `sale`).
    public static func listMySales(day: LocalDate? = nil) -> Endpoint<ManagedSalesOut> {
        .init(.get, "/v1/station/sales", query: [q("day", day)].compactMap { $0 })
    }
}
