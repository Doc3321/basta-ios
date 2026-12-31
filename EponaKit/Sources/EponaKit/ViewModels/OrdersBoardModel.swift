import Foundation
import Observation

/// Shop orders for a day by status; a swipe advances one step (`OrderFlow.next`), optimistic with
/// rollback when the API refuses (409 when someone else moved it first). Filters by fulfilment
/// (pickup / delivery) and stand like the web's board, and moves several orders at once
/// (`POST /v1/shop/orders/bulk-status`).
@MainActor
@Observable
public final class OrdersBoardModel {
    public var day: LocalDate
    public private(set) var orders: [ShopOrderOut] = []
    public private(set) var loading = false
    public var problem: APIError?
    public var showClosed = false
    /// "סוג": all, pickup or delivery (client-side, so switching is instant).
    public var fulfilment: OrderFulfilmentFilter = .all
    /// One stand, or nil for all (sent to the API).
    public var branch: UUID?
    /// The stands for the filter (shown when there is more than one).
    public private(set) var branches: [BranchOut] = []
    public private(set) var bulkBusy = false
    /// The last bulk move's answer, for the toast.
    public private(set) var bulkResult: ShopBulkStatusOut?
    public private(set) var bulkTarget: OrderStatus?
    private let api: APIClient

    public init(api: APIClient, now: Date = Date()) {
        self.api = api
        day = JerusalemTime.today(now: now)
    }

    /// What changes the list the API returns (day and stand).
    public var queryKey: String { "\(day)/\(branch?.uuidString ?? "all")" }

    public func load() async {
        loading = orders.isEmpty
        defer { loading = false }
        let asked = (day, branch)
        do {
            let out = try await api.send(API.listShopOrdersFiltered(day: day, branch: branch, fulfilment: nil))
            guard asked == (day, branch) else { return }
            orders = out
            problem = nil
        } catch {
            guard asked == (day, branch) else { return }
            problem = APIError.from(error)
        }
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) {
            branches = list.filter { $0.archivedAt == nil }
        }
    }

    /// Orders in one column, earliest window first (within the fulfilment filter).
    public func orders(in status: OrderStatus) -> [ShopOrderOut] {
        orders.filter { $0.status == status && fulfilment.matches($0) }.sorted {
            ($0.windowStart ?? Int.max, $0.number) < ($1.windowStart ?? Int.max, $1.number)
        }
    }

    /// The columns to show: open statuses always; finished ones when asked; pickup orders never
    /// go out for delivery.
    public var columns: [OrderStatus] {
        fulfilment.columns(OrderFlow.columns.filter { showClosed || OrderFlow.isOpen($0) })
    }

    public var openCount: Int { orders.filter { OrderFlow.isOpen($0.status) }.count }

    /// Finished today (delivered, cancelled, not collected), for the footer.
    public var finishedCount: Int {
        orders.filter { OrderActions.terminal.contains($0.status) && fulfilment.matches($0) }.count
    }

    /// An order the sheet changed (note, paid, refund, move).
    public func replace(_ order: ShopOrderOut) {
        if let i = orders.firstIndex(where: { $0.id == order.id }) { orders[i] = order }
    }

    @discardableResult
    public func advance(_ order: ShopOrderOut) async -> Bool {
        guard let next = OrderFlow.next(order.status, fulfilment: order.fulfilment) else { return false }
        return await move(order, to: next)
    }

    @discardableResult
    public func move(_ order: ShopOrderOut, to status: OrderStatus) async -> Bool {
        guard OrderFlow.moves(order.status, fulfilment: order.fulfilment).contains(status),
              let i = orders.firstIndex(where: { $0.id == order.id })
        else { return false }
        let before = orders[i]
        orders[i].status = status
        do {
            let saved = try await api.send(API.setShopOrderStatus(order.id, ShopStatusIn(status: status)))
            if let j = orders.firstIndex(where: { $0.id == order.id }) { orders[j] = saved }
            return true
        } catch {
            if let j = orders.firstIndex(where: { $0.id == order.id }) { orders[j] = before }
            problem = APIError.from(error)
            return false
        }
    }

    /// Several orders to one status; each buyer gets their notice. Orders that can't move are
    /// skipped by the API (`skipped`). The list reloads after.
    @discardableResult
    public func bulk(_ ids: Set<UUID>, to status: OrderStatus) async -> ShopBulkStatusOut? {
        guard !ids.isEmpty, !bulkBusy else { return nil }
        bulkBusy = true
        defer { bulkBusy = false }
        let list = orders.map(\.id).filter { ids.contains($0) }
        do {
            let out = try await api.send(API.bulkShopOrderStatus(ShopBulkStatusIn(orderIds: Array(list.prefix(200)), status: status)))
            bulkResult = out
            bulkTarget = status
            problem = nil
            await load()
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}
