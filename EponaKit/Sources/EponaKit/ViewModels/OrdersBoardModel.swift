import Foundation
import Observation

/// Shop orders for a day by status; a swipe advances one step (`OrderFlow.next`), optimistic with
/// rollback when the API refuses (409 when someone else moved it first).
@MainActor
@Observable
public final class OrdersBoardModel {
    public var day: LocalDate
    public private(set) var orders: [ShopOrderOut] = []
    public private(set) var loading = false
    public var problem: APIError?
    public var showClosed = false
    private let api: APIClient

    public init(api: APIClient, now: Date = Date()) {
        self.api = api
        day = JerusalemTime.today(now: now)
    }

    public func load() async {
        loading = orders.isEmpty
        defer { loading = false }
        do {
            orders = try await api.send(API.listShopOrders(day: day))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Orders in one column, earliest window first.
    public func orders(in status: OrderStatus) -> [ShopOrderOut] {
        orders.filter { $0.status == status }.sorted {
            ($0.windowStart ?? Int.max, $0.number) < ($1.windowStart ?? Int.max, $1.number)
        }
    }

    /// The columns to show: open statuses always; finished ones when asked.
    public var columns: [OrderStatus] {
        OrderFlow.columns.filter { showClosed || OrderFlow.isOpen($0) }
    }

    public var openCount: Int { orders.filter { OrderFlow.isOpen($0.status) }.count }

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
}
