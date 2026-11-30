import Foundation
import Observation

/// What the stand sheet edits: name, address, city, phone, open/closed and the opening hours
/// (one window per weekday). The map point and managers go through `StandConfigModel`.
public struct StandDraft: Sendable, Hashable {
    public var name: String
    public var address: String
    public var city: String
    public var phone: String
    public var active: Bool
    /// Sunday…Saturday; a new stand starts on the web's default week.
    public var week: [StandDayHours]

    public init(_ stand: BranchOut? = nil) {
        name = stand?.name ?? ""
        address = stand?.address ?? ""
        city = stand?.city ?? ""
        phone = stand?.phone ?? ""
        active = stand?.active ?? true
        week = stand.map { StandHours.week(from: $0.hours) } ?? StandHours.defaultWeek
    }

    /// A name is required (80 characters at most, like the API).
    public var isValid: Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !n.isEmpty && n.count <= 80 && address.count <= 200 && city.count <= 80 && phone.count <= 30
            && week.count == 7 && week.allSatisfy(\.isValid)
    }

    /// The body for `POST` (new) or `PUT` (edit: the edited hours; keeps position and default).
    public func body(for stand: BranchOut?) -> BranchIn {
        func clean(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        let isDefault = stand?.isDefault ?? false
        return BranchIn(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            address: clean(address),
            city: clean(city),
            phone: clean(phone),
            active: isDefault ? true : active,
            hours: StandHours.hours(from: week),
            position: stand?.position ?? 0,
            isDefault: isDefault
        )
    }
}

/// "דוכנים": the stands of the business (`GET /v1/shop/branches?include_archived=true`), added,
/// edited, deleted (archived when they have history) and restored. Owners and whoever has
/// `shop:manage` over every stand; the API answers 403 to branch managers.
@MainActor
@Observable
public final class StandsManagerModel {
    public private(set) var all: [BranchOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// Open and closed stands, the main one first.
    public var stands: [BranchOut] {
        all.filter { $0.archivedAt == nil }.sorted { a, b in
            if (a.isDefault ?? false) != (b.isDefault ?? false) { return a.isDefault ?? false }
            if (a.position ?? 0) != (b.position ?? 0) { return (a.position ?? 0) < (b.position ?? 0) }
            return a.name < b.name
        }
    }

    /// Deleted while they had history (restorable).
    public var archived: [BranchOut] {
        all.filter { $0.archivedAt != nil }.sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }
    }

    public func load() async {
        do {
            all = try await api.send(API.listShopBranchesWithArchived())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// Adds a stand (`stand == nil`) or saves an edit. Returns the saved stand.
    @discardableResult
    public func save(_ draft: StandDraft, editing stand: BranchOut?) async -> BranchOut? {
        guard draft.isValid else {
            problem = .invalidInput
            return nil
        }
        busy = true
        defer { busy = false }
        do {
            let body = draft.body(for: stand)
            let saved: BranchOut
            if let stand {
                saved = try await api.send(API.updateShopBranch(stand.id, body))
            } else {
                saved = try await api.send(API.createShopBranch(body))
            }
            replace(saved)
            problem = nil
            return saved
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// "מחיקת הדוכן": the outcome says whether it is gone or archived (then "ביטול" restores).
    public func delete(_ stand: BranchOut) async -> BranchDeleteOutcome? {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.deleteShopBranch(stand.id))
            if let kept = out.branch { replace(kept) } else { all.removeAll { $0.id == stand.id } }
            problem = nil
            return out.outcome
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func restore(_ stand: UUID) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            replace(try await api.send(API.restoreShopBranch(stand)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func replace(_ stand: BranchOut) {
        if let i = all.firstIndex(where: { $0.id == stand.id }) { all[i] = stand } else { all.append(stand) }
    }
}
