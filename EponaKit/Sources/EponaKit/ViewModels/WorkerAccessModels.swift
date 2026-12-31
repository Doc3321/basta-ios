import Foundation
import Observation

/// "החלף עובד" (the web's `EmployeeDetail.tsx` → `ReplaceSheet`): another employee takes this
/// worker's stand; the stand's stock stays exactly as it is and moves to the new employee
/// (`POST /v1/stall-ops/stands/{branch_id}/replace-worker`, `ops:manage`). Sales already made
/// stay credited to whoever made them. One `client_uuid` per sheet, so a retry after a dropped
/// connection returns the same replacement. A leaving worker still on shift (409
/// `worker-on-shift`) offers "close the shift and replace".
@MainActor
@Observable
public final class ReplaceWorkerModel {
    public let leaving: UUID
    public let branch: UUID
    public private(set) var candidates: [ReplaceWorkerLogic.Candidate] = []
    public private(set) var loaded = false
    public var picked: UUID?
    /// Shown once the server said the leaving worker is on shift.
    public private(set) var onShift = false
    public var closeShift = false
    public private(set) var busy = false
    public var problem: APIError?
    /// Done: who took the stand and what the stand holds now.
    public private(set) var done: (name: String, left: Int)?

    private let api: APIClient
    private let key = ClientUUID.make("rpl")

    public init(api: APIClient, leaving: UUID, branch: UUID) {
        self.api = api
        self.leaving = leaving
        self.branch = branch
    }

    public var canSave: Bool { picked != nil && !busy && done == nil && (!onShift || closeShift) }

    public func load() async {
        do {
            candidates = ReplaceWorkerLogic.candidates(try await api.send(API.listStallEmployees()), leaving: leaving)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    @discardableResult
    public func save() async -> Bool {
        guard let to = picked, canSave else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.replaceStallWorker(branch: branch, ReplaceWorkerIn(
                fromWorkerId: leaving, toWorkerId: to, clientUuid: key, closeShift: closeShift)))
            done = (candidates.first { $0.id == to }?.name ?? "", out.standLeftAfter)
            problem = nil
            return true
        } catch {
            let failure = APIError.from(error)
            if failure.problem?.key == "worker-on-shift" { onShift = true }
            problem = failure
            return false
        }
    }
}

/// A worker's till PIN and own sign-in in "ניהול העובד/ת" (the web's `Workers.tsx` →
/// `WorkerSheet` + `EmployeeLogin.tsx`): the PIN is set or reset (`PUT /v1/shop/workers/{id}/pin`,
/// `shop:manage`, lifts a lockout), the sign-in (phone + SMS code) is given with a role or
/// removed (`POST|DELETE /v1/stall-ops/workers/{id}/login`, `staff:manage`). The worker's
/// current state comes from `GET /v1/shop/workers`.
@MainActor
@Observable
public final class WorkerAccessModel {
    public enum Notice: Sendable, Hashable {
        case pinSaved
        /// The phone's last digits.
        case loginGranted(String)
        case loginRevoked
    }

    public let workerID: UUID
    public private(set) var worker: ShopWorkerOut?
    /// The new PIN as typed (never stored; the field cleans it with `WorkerPin.clean`).
    public var pin = ""
    public var bundle = "stall_employee"
    public private(set) var busy = false
    public var problem: APIError?
    public var notice: Notice?

    private let api: APIClient

    public init(api: APIClient, workerID: UUID, bundle: String? = nil) {
        self.api = api
        self.workerID = workerID
        if let bundle, EmployeeLoginBundles.all.contains(bundle) { self.bundle = bundle }
    }

    public var hasLogin: Bool { worker?.hasLogin == true }
    public var hasPhone: Bool { !(worker?.phone ?? "").isEmpty }
    public var pinReady: Bool { WorkerPin.ready(pin) && !busy }

    public func load() async {
        do {
            let list = try await api.send(API.listShopWorkers())
            worker = list.first { $0.id == workerID }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func savePin() async -> Bool {
        guard WorkerPin.ready(pin) else { return false }
        busy = true
        defer { busy = false }
        do {
            worker = try await api.send(API.setShopWorkerPin(workerID, WorkerPinIn(pin: pin)))
            pin = ""
            problem = nil
            notice = .pinSaved
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "מתן כניסה אישית" / "עדכון התפקיד" on the worker's own number.
    @discardableResult
    public func grantLogin() async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.grantEmployeeLogin(workerID, EmployeeLoginIn(bundle: bundle)))
            problem = nil
            notice = .loginGranted(out.phoneHint)
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func revokeLogin() async -> Bool {
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.revokeEmployeeLogin(workerID))
            problem = nil
            notice = .loginRevoked
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "הכי נמכרים": the managers' best sellers by product, type or category
/// (`GET /v1/stall-ops/best-sellers`, `ops:read`) or the employee's own
/// (`GET /v1/station/best-sellers`), for the day, the week or the month.
@MainActor
@Observable
public final class BestSellersModel {
    public enum Scope: Sendable, Hashable { case business, mine }

    public let scope: Scope
    public var period: StallPeriod = .week
    public var groupBy: BestSellersGroup = .product
    /// The business's list for one stand; nil: all of them.
    public var branch: UUID?
    public private(set) var data: BestSellersOut?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, scope: Scope) {
        self.api = api
        self.scope = scope
    }

    public var queryKey: String { "\(period.rawValue)/\(groupBy.rawValue)" }

    public func load() async {
        let asked = (scope, period, groupBy, branch)
        do {
            let out = try await api.send(scope == .business
                ? API.getBestSellers(period: period, groupBy: groupBy, branch: branch)
                : API.getMyBestSellers(period: period, groupBy: groupBy))
            guard asked == (scope, period, groupBy, branch) else { return }
            data = out
            problem = nil
        } catch {
            guard asked == (scope, period, groupBy, branch) else { return }
            problem = APIError.from(error)
        }
    }
}

/// "יש לי כרטיס מתנה" at the till (the web's `GiftCardField`, `at="pos"`): the code is checked
/// (`POST /v1/pos/gift-cards/check`, the PIN-switched worker riding along) and, when it can be
/// used, applied to the sale being built (`PosModel.giftCard`); the server re-checks and takes
/// the amount when the sale is recorded.
@MainActor
@Observable
public final class GiftCardCheckModel {
    /// As typed, grouped by the field with `GiftCardCode.format`.
    public var code = ""
    public private(set) var busy = false
    public private(set) var checked: GiftCheckOut?
    /// Checked, but empty, cancelled or expired.
    public private(set) var unusable = false
    public var problem: APIError?

    private let api: APIClient
    private let token: @MainActor () -> String?

    public init(api: APIClient, token: @escaping @MainActor () -> String? = { nil }) {
        self.api = api
        self.token = token
    }

    public var canCheck: Bool { GiftCardCode.plausible(code) && !busy }

    /// The card to apply, or nil (not found, unusable or refused: the screen says why).
    public func check() async -> AppliedGift? {
        guard GiftCardCode.plausible(code) else { return nil }
        busy = true
        unusable = false
        defer { busy = false }
        do {
            let out = try await api.send(API.checkPosGiftCard(GiftCheckIn(code: code), worker: token()))
            checked = out
            problem = nil
            guard out.usable else {
                unusable = true
                return nil
            }
            return AppliedGift(code: code, last4: out.last4, balanceAgorot: out.balanceAgorot)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}
