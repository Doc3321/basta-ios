import Foundation
import Observation

/// מחשבון רווח (the web's `ProfitCalculator.tsx`): a period (today, 7 days, 30 days, this month,
/// in Jerusalem's calendar), one stand or all, the period's other costs (counted, never saved),
/// and what stays in the pocket after VAT, goods, waste, workers and expenses
/// (`GET /v1/stall-ops/profit`, `finance:read`). Products' costs are set right on the screen
/// (`PUT /v1/stall-ops/profit/costs`, `shop:manage`).
@MainActor
@Observable
public final class ProfitModel {
    /// "חישוב נוכחי" first, like the web.
    public var period: ProfitPeriod = .current
    /// nil: every stand.
    public var branch: UUID?
    /// "הוצאות נוספות לתקופה (₪)" as typed.
    public var extraText = ""
    public private(set) var profit: ProfitOut?
    /// The stands for the picker (shown with more than one).
    public private(set) var branches: [BranchOut] = []
    public private(set) var loading = false
    /// The product whose cost is being saved.
    public private(set) var savingCost: UUID?
    public var problem: APIError?
    /// "העלות של {name} נשמרה".
    public var savedCost: String?
    /// Earlier calculations, each closed by "אפס מחשבון" (newest first).
    public private(set) var history: [ProfitResetOut] = []
    /// "אפס מחשבון" is on its way.
    public private(set) var resetting = false
    /// The calculator was just reset (the screen says so once).
    public var resetDone = false

    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
    }

    /// The extra costs in agorot (0 when empty or not an amount).
    public var extraAgorot: Int { Money.parse(extraText) ?? 0 }
    public var extraInvalid: Bool {
        !extraText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Money.parse(extraText) == nil
    }

    public var range: (start: LocalDate, end: LocalDate) { ProfitLogic.range(period, now: now()) }

    /// Changes whenever the screen should ask again (the view debounces typing on it).
    public var queryKey: String {
        let r = range
        let span = period == .current ? "current" : "\(r.start)/\(r.end)"
        return "\(span)/\(branch?.uuidString ?? "")/\(extraAgorot)"
    }

    /// The running calculation (since the last reset).
    public var isCurrent: Bool { period == .current }

    /// Active stands, not archived; the picker shows only when there is more than one.
    public var stands: [BranchOut] {
        branches.filter { ($0.active ?? true) && $0.archivedAt == nil }
    }

    public func load() async {
        loading = profit == nil
        defer { loading = false }
        let r = range
        let asked = (isCurrent, range.start, range.end, branch, extraAgorot)
        do {
            let out = try await api.send(isCurrent
                ? API.getCurrentProfit(branch: branch, extra: extraAgorot)
                : API.getStallProfit(start: r.start, end: r.end, branch: branch, extra: extraAgorot))
            guard asked == (isCurrent, range.start, range.end, branch, extraAgorot) else { return }
            profit = out
            problem = nil
        } catch {
            guard asked == (isCurrent, range.start, range.end, branch, extraAgorot) else { return }
            problem = APIError.from(error)
        }
    }

    /// Earlier calculations (quietly empty when they can't be read).
    public func loadHistory() async {
        if let list = try? await api.send(API.getProfitHistory()) { history = list }
    }

    /// "אפס מחשבון" (`shop:manage`, managers of every stand): the running calculation goes to the
    /// history with its totals and a new one starts now; the screen moves to "חישוב נוכחי".
    @discardableResult
    public func reset() async -> Bool {
        resetting = true
        defer { resetting = false }
        do {
            history = try await api.send(API.resetProfit())
            problem = nil
            resetDone = true
            period = .current
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func loadBranches() async {
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) { branches = list }
    }

    /// Saves one product's cost per unit (nil clears it), then reads the numbers again.
    @discardableResult
    public func saveCost(_ product: ProfitProductOut, agorot: Int?, locale: String) async -> Bool {
        savingCost = product.productId
        defer { savingCost = nil }
        do {
            _ = try await api.send(API.setProductCosts(ProductCostsIn(costs: [
                ProductCostIn(productId: product.productId, costAgorot: agorot),
            ])))
            savedCost = product.name(locale: locale)
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "מחירון" and "שכר יומי" from the profit calculator (`GET /v1/stall-ops/profit/setup`): each
/// product's sale price and cost, edited together and saved at once (`PUT .../price-list`), and
/// the business's daily wage with per-worker overrides (`PUT .../wages`; competition bonuses come
/// on top by themselves). Prices and wages are business-wide: `canSetPrices` is false for managers
/// of some stands, who still see the list.
@MainActor
@Observable
public final class ProfitSetupModel {
    public private(set) var setup: ProfitSetupOut?
    /// The price and cost fields as typed, by product.
    public var prices: [UUID: String] = [:]
    public var costs: [UUID: String] = [:]
    /// "שכר יומי לעובד" and each worker's own (blank = the business's).
    public var dailyWage = ""
    public var workerWages: [UUID: String] = [:]
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            fill(try await api.send(API.getProfitSetup()))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func fill(_ s: ProfitSetupOut) {
        setup = s
        prices = Dictionary(uniqueKeysWithValues: s.products.map { ($0.productId, ProfitLogic.costText($0.priceAgorot)) })
        costs = Dictionary(uniqueKeysWithValues: s.products.map { ($0.productId, ProfitLogic.costText($0.costAgorot)) })
        dailyWage = ProfitLogic.dailyWageText(s.dailyWageAgorot)
        workerWages = Dictionary(uniqueKeysWithValues: s.workers.map { ($0.workerId, ProfitLogic.costText($0.dailyWageAgorot)) })
    }

    /// Products whose fields aren't amounts (shown under the row).
    public var invalidProducts: Set<UUID> {
        guard let s = setup else { return [] }
        return ProfitLogic.priceListItems(s.products, prices: prices, costs: costs, canSetPrices: s.canSetPrices).invalid
    }

    /// The changed rows (nothing to save when empty).
    public var priceChanges: [PriceListItemIn] {
        guard let s = setup else { return [] }
        return ProfitLogic.priceListItems(s.products, prices: prices, costs: costs, canSetPrices: s.canSetPrices).items
    }

    public var wagesBody: WagesIn? {
        guard let s = setup else { return nil }
        return ProfitLogic.wages(business: dailyWage, workers: s.workers, typed: workerWages)
    }

    @discardableResult
    public func savePrices() async -> Bool {
        let items = priceChanges
        guard invalidProducts.isEmpty else {
            problem = .invalidInput
            return false
        }
        guard !items.isEmpty else { return true }
        busy = true
        defer { busy = false }
        do {
            fill(try await api.send(API.setPriceList(PriceListIn(items: items))))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "איפוס שכר": clears the base wage, the wages by type and every worker's own; the
    /// calculator counts hours × rate again (`shop:manage`).
    @discardableResult
    public func resetWages() async -> Bool {
        busy = true
        defer { busy = false }
        do {
            fill(try await api.send(API.resetProfitWages()))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func saveWages() async -> Bool {
        guard let body = wagesBody else {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            fill(try await api.send(API.setProfitWages(body)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
