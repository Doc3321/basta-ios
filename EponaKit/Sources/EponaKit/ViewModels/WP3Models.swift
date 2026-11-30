import Foundation
import Observation

// View models for WP3: the stand sheet's place, hours and managers; the stall's weekly
// schedule, places and holiday setting; the chain alerts' settings; the demo chain chip; the
// live board's station drawer.

// MARK: the stand sheet's place and managers

/// What the stand sheet needs beyond `/v1/shop/branches`: each stand's map point, city, code,
/// radius and managers (`GET /v1/chain/branches`), who can be a manager, and the built-in
/// cities. After the stand itself is saved, `saveExtras` sends the managers
/// (`PUT /v1/shop/branches/{id}/managers`) and the place (`PUT /v1/chain/branches/{id}/place`)
/// when they changed, like the web's `BranchSheet.save`.
@MainActor
@Observable
public final class StandConfigModel {
    public private(set) var branches: BranchesOut?
    public private(set) var cities: [CityOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var members: [MemberOptionOut] { (branches?.members ?? []).sorted { $0.name < $1.name } }
    /// Whole-chain managers may set the map point and managers (`can_manage`).
    public var canManage: Bool { branches?.canManage ?? false }

    public func branch(_ id: UUID?) -> ChainBranchOut? {
        guard let id else { return nil }
        return branches?.branches.first { $0.id == id }
    }

    public func city(_ key: String) -> CityOut? { cities.first { $0.key == key } }

    public func load() async {
        do {
            branches = try await api.send(API.listChainBranches())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        // The cities list only feeds the picker; without it the pin still works.
        if cities.isEmpty, let list = try? await api.send(API.listChainCities()) {
            cities = list.sorted { $0.he < $1.he }
        }
        loaded = true
    }

    /// Sends the managers and the place for a saved stand (only what changed; a new stand
    /// sends what was filled in). Returns false and keeps the problem when either fails.
    public func saveExtras(stand: UUID, place: StandPlaceDraft, managers: Set<UUID>, isNew: Bool) async -> Bool {
        guard canManage else { return true }
        let original = branch(stand)
        let originalManagers = Set(original?.managers.map(\.userId) ?? [])
        busy = true
        defer { busy = false }
        do {
            if managers != originalManagers {
                _ = try await api.send(API.setShopBranchManagers(stand, BranchManagersIn(userIds: managers.sorted { $0.uuidString < $1.uuidString })))
            }
            let blankNew = isNew && place == StandPlaceDraft(nil)
            if !blankNew, place.differs(from: original) {
                _ = try await api.send(API.setChainBranchPlace(stand, place.body))
            }
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the stall's week

/// "השבוע הקבוע" of "where are we today": the weekly schedule (saved whole with
/// `PUT /v1/stall/schedule`), the saved places (`/v1/stall/places`) and "closed on holidays"
/// (`PUT /v1/stall/settings`). `settings:manage`.
@MainActor
@Observable
public final class StallWeekModel {
    public private(set) var setup: StallSetupOut?
    public var slots: [StallDraftSlot] = []
    public private(set) var dirty = false
    public private(set) var busy = false
    public private(set) var saved = 0
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// Saved places with an id (the only ones a slot can use).
    public var places: [PlaceOut] { (setup?.places ?? []).filter { $0.id != nil } }
    public var overlap: Bool { StallWeek.hasOverlap(slots) }
    public var canSave: Bool { dirty && !busy && StallWeek.canSave(slots) }

    public func load() async {
        do {
            let out = try await api.send(API.getStallSetup())
            apply(out, resetDraft: !dirty)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func place(_ id: UUID?) -> PlaceOut? {
        guard let id else { return nil }
        return places.first { $0.id == id }
    }

    // Draft edits

    public func add(weekday: Int) {
        guard slots.count < StallWeek.maxSlots else { return }
        slots.append(StallDraftSlot(placeId: places.first?.id, weekday: weekday, start: "08:00", end: "14:00"))
        dirty = true
    }

    public func update(_ slot: StallDraftSlot) {
        guard let i = slots.firstIndex(where: { $0.id == slot.id }) else { return }
        slots[i] = slot
        dirty = true
    }

    public func remove(_ id: UUID) {
        slots.removeAll { $0.id == id }
        dirty = true
    }

    public func discard() {
        slots = (setup?.slots ?? []).map(StallDraftSlot.init)
        dirty = false
    }

    @discardableResult
    public func saveWeek() async -> Bool {
        guard StallWeek.canSave(slots) else {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.saveStallSchedule(StallWeek.body(slots)))
            apply(out, resetDraft: true)
            saved += 1
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    // Places

    /// Adds (`place == nil`) or edits a saved place. Empty address / note are cleared.
    @discardableResult
    public func savePlace(_ place: PlaceOut?, name: String, address: String, note: String) async -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n.count <= 80, a.count <= 200, t.count <= 200 else {
            problem = .invalidInput
            return false
        }
        let body = PlaceIn(name: n, address: a.isEmpty ? nil : a, note: t.isEmpty ? nil : t)
        busy = true
        defer { busy = false }
        do {
            if let id = place?.id {
                _ = try await api.send(API.updateStallPlace(id, body))
            } else {
                _ = try await api.send(API.createStallPlace(body))
            }
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func deletePlace(_ place: PlaceOut) async -> Bool {
        guard let id = place.id else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteStallPlace(id))
            // Draft slots at that place lose it (the save then asks for another place).
            for i in slots.indices where slots[i].placeId == id { slots[i].placeId = nil }
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    // Holidays

    @discardableResult
    public func setClosedOnHolidays(_ closed: Bool) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.saveStallSettings(StallSettingsIn(closedOnHolidays: closed)))
            apply(out, resetDraft: !dirty)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func apply(_ out: StallSetupOut, resetDraft: Bool) {
        setup = out
        if resetDraft {
            slots = (out.slots ?? []).map(StallDraftSlot.init)
            dirty = false
        }
    }
}

// MARK: chain alert settings

/// The chain alerts' switches and thresholds (`GET`/`PUT /v1/chain/alerts/settings`) and
/// "run now" (`POST /v1/chain/alerts/run`, `chain:manage`).
@MainActor
@Observable
public final class ChainAlertSettingsModel {
    public var draft: AlertSettingsIO?
    public private(set) var busy = false
    public private(set) var running = false
    public private(set) var saved = 0
    /// Open alerts after the last run (shown once).
    public private(set) var ranCount: Int?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            draft = try await api.send(API.getChainAlertSettings()).filled
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func save() async -> Bool {
        guard let draft else { return false }
        busy = true
        defer { busy = false }
        do {
            self.draft = try await api.send(API.saveChainAlertSettings(draft.clamped)).filled
            saved += 1
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Runs the rules now; the caller reloads its alert list.
    @discardableResult
    public func runNow() async -> Bool {
        running = true
        defer { running = false }
        do {
            let out = try await api.send(API.runChainAlerts())
            ranCount = out.alerts.filter { !$0.resolved }.count
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the demo chain chip

/// The owner's "נתוני דוגמה" chip: refresh the demo chain for today or remove it.
@MainActor
@Observable
public final class DemoChainModel {
    public enum Action: String, Sendable, Hashable, Identifiable {
        case reset, remove
        public var id: String { rawValue }
    }

    public private(set) var busy: Action?
    public private(set) var done: Action?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    @discardableResult
    public func run(_ action: Action) async -> Bool {
        guard busy == nil else { return false }
        busy = action
        defer { busy = nil }
        do {
            switch action {
            case .reset: _ = try await api.send(API.resetChainDemo())
            case .remove: _ = try await api.send(API.removeChainDemo())
            }
            done = action
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the live board's station drawer

/// One employee's station of the day (`GET /v1/stall-ops/stations/{id}`): supplied / sold /
/// left per product and the stock ledger.
@MainActor
@Observable
public final class StationDetailModel {
    public let stationID: UUID
    public private(set) var detail: StationDetailOut?
    public private(set) var loaded = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, stationID: UUID) {
        self.api = api
        self.stationID = stationID
    }

    public func load() async {
        do {
            detail = try await api.send(API.getStallStation(stationID))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// Newest movement first.
    public var ledger: [LedgerEntryOut] { (detail?.ledger ?? []).sorted { $0.createdAt > $1.createdAt } }
}

// MARK: deep link: the worker view

/// `/ops/preview[/<worker id>]`: the active workers to look at as they see their screens
/// (`ops:manage`; the reads pass `?preview_worker=`, writes are refused by the API).
@MainActor
@Observable
public final class WorkerPreviewPickModel {
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var loaded = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            workers = try await api.send(API.listShopWorkers()).filter(\.active).sorted { $0.name < $1.name }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func worker(_ id: UUID?) -> ShopWorkerOut? {
        guard let id else { return nil }
        return workers.first { $0.id == id }
    }
}
