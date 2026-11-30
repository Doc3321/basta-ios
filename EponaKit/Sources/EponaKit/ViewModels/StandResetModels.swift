import Foundation
import Observation

/// "איפוס שיבוץ אוטומטי" (`GET/PUT /v1/stall-ops/stand-reset`, `POST .../run`; the web's
/// `StockCorrect.tsx::StandResetCard`): every day or every week at a local hour, stand employees'
/// stands are cleared so the owner places them again. Read with `ops:read`, changed with
/// `ops:manage`.
@MainActor
@Observable
public final class StandResetModel {
    public private(set) var saved: StandResetOut?
    /// What the screen edits (the saved settings until changed).
    public var draft = StandResetIO(mode: .off, weekday: 0, hour: 5)
    public private(set) var busy: Busy?
    public var problem: APIError?
    public var notice: Notice?

    public enum Busy: Sendable, Hashable { case save, run }
    public enum Notice: Sendable, Hashable {
        case saved
        case ran(reset: Int, skipped: Int)
    }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getStandReset())
            saved = out
            draft = out.settings
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The draft differs from what is saved.
    public var dirty: Bool {
        guard let saved else { return false }
        return draft != saved.settings
    }

    @discardableResult
    public func save() async -> Bool {
        busy = .save
        defer { busy = nil }
        do {
            let out = try await api.send(API.updateStandReset(draft))
            saved = out
            draft = out.settings
            notice = .saved
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "איפוס עכשיו".
    @discardableResult
    public func runNow() async -> Bool {
        busy = .run
        defer { busy = nil }
        do {
            let out = try await api.send(API.runStandReset())
            notice = .ran(reset: out.reset, skipped: out.skippedOnShift)
            problem = nil
            if let fresh = try? await api.send(API.getStandReset()) {
                saved = fresh
                if !dirty { draft = fresh.settings }
            }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
