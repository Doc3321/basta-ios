import Foundation
import Observation

// View models for WP4 (insights and decisions depth). Each owns one action of an existing
// screen, so the screens' own models stay as they were.

// MARK: the evening briefing's settings

/// "הגדרות הסיכום" (owners, `settings:manage`): on/off, the time, push and a WhatsApp copy to the
/// owner's own number, the AI insight of the day.
@MainActor
@Observable
public final class BriefingSettingsModel {
    public private(set) var saved: InsightsSettingsOut?
    public var draft = BriefingSettingsDraft(nil)
    public private(set) var loaded = false
    public private(set) var saving = false
    /// Bumped after each successful save (a haptic and the "Saved" line follow it).
    public private(set) var savedCount = 0
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var dirty: Bool { loaded && draft != BriefingSettingsDraft(saved) }
    public var canSave: Bool { dirty && draft.valid && !saving }

    public func load() async {
        do {
            let setup = try await api.send(API.getInsightsSetup())
            saved = setup.settings
            draft = BriefingSettingsDraft(setup.settings)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    @discardableResult
    public func save() async -> Bool {
        guard canSave else { return false }
        saving = true
        defer { saving = false }
        do {
            let out = try await api.send(API.saveInsightsSettings(draft.body))
            saved = out
            draft = BriefingSettingsDraft(out)
            savedCount += 1
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func revert() { draft = BriefingSettingsDraft(saved) }
}

// MARK: filling the stock from the forecast

/// "למלא את המלאי": the day's recommended quantities become the shop's stock (every branch or
/// one), then the forecast reloads.
@MainActor
@Observable
public final class ForecastApplyModel {
    public private(set) var busy = false
    /// Rows updated by the last fill (the success line).
    public private(set) var updated: Int?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    @discardableResult
    public func apply(day: LocalDate, branch: UUID?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.applyForecast(ApplyForecastIn(day: day, branchId: branch)))
            updated = out.updated
            problem = nil
            return true
        } catch {
            updated = nil
            problem = APIError.from(error)
            return false
        }
    }

    public func clear() {
        updated = nil
        problem = nil
    }
}

// MARK: "worth ~₪X"

/// Estimates for the suggestions on a screen, asked in batches of 50 and kept for a few minutes,
/// quietly absent when the API doesn't answer (like the web's `WorthBadge`).
@MainActor
@Observable
public final class WorthEstimates {
    public private(set) var values: [DecisionEstimateItem: Int] = [:]
    private var asked: [DecisionEstimateItem: Date] = [:]
    private let api: APIClient
    private let ttl: TimeInterval
    private let now: @Sendable () -> Date

    public init(api: APIClient, ttl: TimeInterval = 300, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.ttl = ttl
        self.now = now
    }

    /// The amount to show for this suggestion, or nil.
    public func value(_ item: DecisionEstimateItem?) -> Int? {
        guard let item else { return nil }
        return WorthLogic.shown(values[item])
    }

    public func load(_ items: [DecisionEstimateItem]) async {
        let at = now()
        var todo: [DecisionEstimateItem] = []
        for item in items where !todo.contains(item) {
            if let when = asked[item], at.timeIntervalSince(when) < ttl { continue }
            todo.append(item)
        }
        guard !todo.isEmpty else { return }
        for item in todo { asked[item] = at }
        var start = 0
        while start < todo.count {
            let chunk = Array(todo[start..<min(start + 50, todo.count)])
            start += 50
            do {
                let out = try await api.send(API.estimateDecisions(DecisionEstimatesIn(items: chunk)))
                for (item, estimate) in zip(chunk, out.items) {
                    values[item] = estimate.agorot
                }
            } catch {
                // Ask again next time.
                for item in chunk { asked[item] = nil }
            }
        }
    }
}

// MARK: the full business backup

/// "הורדת כל הנתונים" (owners): a zip of every table, built in the background and listed with
/// the exports. Needs a fresh second factor: on 403 `reverify-required` it asks, then sends again.
@MainActor
@Observable
public final class BackupModel {
    public private(set) var busy = false
    public private(set) var started = false
    public var problem: APIError?
    public let verify: ReverifyStep
    private let api: APIClient

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.verify = ReverifyStep(api: api, hasPassword: hasPassword, hasSms: hasSms)
    }

    public func start(exports: ExportsModel) async {
        guard !busy else { return }
        busy = true
        problem = nil
        do {
            _ = try await api.send(API.createBusinessBackup())
            busy = false
            started = true
            await exports.load()
        } catch {
            busy = false
            let failure = APIError.from(error)
            if MakeOwnerModel.needsReverify(failure) {
                verify.ask { [weak self] in await self?.start(exports: exports) }
            } else {
                problem = failure
            }
        }
    }
}

// MARK: the device test push

/// "שלח התראת בדיקה": one notification through the server to this person's devices. A device
/// the server doesn't know (404) is registered again once, then tried once more.
@MainActor
@Observable
public final class PushTestModel {
    public private(set) var busy = false
    public private(set) var result: PushTestResult?
    private let api: APIClient
    private let retryDelay: Duration

    /// `retryDelay`: the wait for the device token to reach the server after registering again.
    public init(api: APIClient, retryDelay: Duration = .seconds(2)) {
        self.api = api
        self.retryDelay = retryDelay
    }

    public func send(reregister: @MainActor () async -> Void) async {
        guard !busy else { return }
        busy = true
        result = nil
        defer { busy = false }
        var outcome = await attempt()
        if outcome == .notRegistered {
            await reregister()
            try? await Task.sleep(for: retryDelay)
            outcome = await attempt()
        }
        result = outcome
    }

    private func attempt() async -> PushTestResult {
        do {
            let out = try await api.send(API.sendTestPush())
            return out.devices > 0 ? .sent(out.devices) : .undelivered
        } catch {
            return APIError.from(error).problem?.status == 404 ? .notRegistered : .failed
        }
    }
}

// MARK: broadcasts: opt-ins and sending rules

/// "מי הסכים לקבל עדכונים": the customers and their consent; recording a consent needs how it
/// was given, taking it back doesn't (`clients:write`).
@MainActor
@Observable
public final class BroadcastOptInsModel {
    public enum Filter: String, CaseIterable, Sendable, Hashable {
        case all
        case optedIn = "opted_in"
        case none
        case optedOut = "opted_out"
    }

    public private(set) var rows: [BroadcastOptInRow] = []
    public private(set) var loaded = false
    public private(set) var busyID: UUID?
    public var filter: Filter = .all
    public var query = ""
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        let asked = (query, filter)
        do {
            let out = try await api.send(API.listBroadcastOptIns(query: query, status: filter.rawValue))
            guard asked == (query, filter) else { return }
            rows = OptInLogic.sorted(out)
            problem = nil
        } catch {
            guard asked == (query, filter) else { return }
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// Records that the customer agreed (`note` = how).
    @discardableResult
    public func record(_ row: BroadcastOptInRow, note: String) async -> Bool {
        guard let note = OptInLogic.note(note) else { return false }
        return await set(row, BroadcastOptInIn(status: .optedIn, note: note))
    }

    /// Takes the consent back.
    @discardableResult
    public func remove(_ row: BroadcastOptInRow) async -> Bool {
        await set(row, BroadcastOptInIn(status: .optedOut, note: nil))
    }

    private func set(_ row: BroadcastOptInRow, _ body: BroadcastOptInIn) async -> Bool {
        guard busyID == nil else { return false }
        busyID = row.clientId
        defer { busyID = nil }
        do {
            let out = try await api.send(API.setBroadcastOptIn(row.clientId, body))
            if let i = rows.firstIndex(where: { $0.clientId == out.clientId }) { rows[i] = out }
            if filter != .all && out.status.rawValue != filter.rawValue {
                rows.removeAll { $0.clientId == out.clientId }
            }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// The sending rules (`settings:manage`): Shabbat by sunset / fixed times / off, holidays, the
/// SMS fallback. Saved on each change like the web; a failed save goes back to the saved rules.
@MainActor
@Observable
public final class BroadcastSettingsModel {
    public private(set) var saved: BroadcastSettingsOut?
    public var draft: BroadcastSettingsDraft
    public private(set) var saving = false
    public private(set) var savedCount = 0
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, settings: BroadcastSettingsOut?) {
        self.api = api
        self.saved = settings
        self.draft = BroadcastSettingsDraft(settings)
    }

    public var dirty: Bool { draft != BroadcastSettingsDraft(saved) }

    /// Takes newer saved rules from the screen's reload, unless there are edits waiting.
    public func sync(_ settings: BroadcastSettingsOut?) {
        guard !dirty, !saving else { return }
        saved = settings
        draft = BroadcastSettingsDraft(settings)
    }

    @discardableResult
    public func save() async -> Bool {
        guard dirty, !saving else { return false }
        saving = true
        defer { saving = false }
        let sent = draft
        do {
            let out = try await api.send(API.saveBroadcastSettings(sent.body))
            saved = out
            // Edits made while saving stay; otherwise show what the server kept.
            if draft == sent { draft = BroadcastSettingsDraft(out) }
            savedCount += 1
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            draft = BroadcastSettingsDraft(saved)
            return false
        }
    }
}
