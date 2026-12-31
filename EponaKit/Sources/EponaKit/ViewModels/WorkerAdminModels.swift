import Foundation
import Observation

// "ניהול העובד/ת" at the bottom of a worker's screen (`stall_ops/worker_admin.py`, the web's
// `components/control/WorkerAdmin.tsx`): make them an owner (the owner only, with a fresh second
// factor), delete them (archived when they have history), and "עובדים שנמחקו" with "שחזור".

/// "הפיכה לבעלים": a full account is promoted at once; an SMS-only employee gets a partner link
/// by SMS (they confirm the phone and pick a password). Needs the owner's second factor from the last 10 minutes: on 403
/// `reverify-required` the sheet asks for it (`POST /v1/auth/reverify`), then sends again.
@MainActor
@Observable
public final class MakeOwnerModel {
    public enum Phase: Sendable, Equatable { case form, verify, invited }

    public let workerID: UUID
    public let name: String
    /// The mobile for the partner link (empty: the number they sign in with, else the worker's).
    public var phone = ""
    public var password = ""
    public var code = ""
    public private(set) var phase: Phase = .form
    public private(set) var busy = false
    public private(set) var result: MakeOwnerOut?
    public private(set) var smsHint: String?
    public var problem: APIError?

    public let hasPassword: Bool
    public let hasSms: Bool
    private let api: APIClient

    /// `email` is no longer used (owner invites go by SMS); kept for callers.
    public init(api: APIClient, workerID: UUID, name: String, email: String? = nil, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.workerID = workerID
        self.name = name
        self.hasPassword = hasPassword
        self.hasSms = hasSms
    }

    /// The problem that asks for a fresh second factor.
    public static func needsReverify(_ error: APIError) -> Bool {
        error.problem?.key == "reverify-required"
    }

    public var canVerify: Bool {
        code.filter(\.isNumber).count >= 6 && (!hasPassword || !password.isEmpty) && !busy
    }

    /// Sends the request. Returns the outcome once there is one (`promoted`: the sheet closes;
    /// `invited`: it shows where the invite went).
    @discardableResult
    public func submit() async -> MakeOwnerOut? {
        busy = true
        defer { busy = false }
        problem = nil
        let clean = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let locale = Locale.current.language.languageCode?.identifier == "en" ? "en" : "he"
        do {
            let out = try await api.send(API.makeStallWorkerOwner(
                workerID, MakeOwnerIn(phone: clean.isEmpty ? nil : clean, locale: locale)))
            result = out
            if out.mode == .invited { phase = .invited }
            return out
        } catch {
            let failure = APIError.from(error)
            if Self.needsReverify(failure) {
                phase = .verify
            } else {
                problem = failure
            }
            return nil
        }
    }

    public func sendCode() async {
        do {
            smsHint = try await api.send(API.sendSmsMfaCode()).phoneHint
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Confirms the second factor, then sends the request again.
    @discardableResult
    public func verifyAndSubmit() async -> MakeOwnerOut? {
        guard !busy else { return nil }
        busy = true
        problem = nil
        do {
            _ = try await api.send(API.reverify(ReverifyIn(code: code.filter(\.isNumber), password: hasPassword ? password : nil)))
        } catch {
            busy = false
            problem = APIError.from(error)
            return nil
        }
        busy = false
        code = ""
        password = ""
        phase = .form
        return await submit()
    }
}

/// "עובדים שנמחקו" (`GET /v1/shop/workers?archived=true`), each with "שחזור".
@MainActor
@Observable
public final class ArchivedWorkersModel {
    public private(set) var workers: [ShopWorkerOut]?
    public private(set) var busyID: UUID?
    /// The name of the worker just restored, for the banner.
    public var restored: String?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            workers = try await api.send(API.listArchivedShopWorkers())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func restore(_ worker: ShopWorkerOut) async -> Bool {
        busyID = worker.id
        defer { busyID = nil }
        do {
            _ = try await api.send(API.restoreStallWorker(worker.id))
            restored = worker.name
            problem = nil
            workers?.removeAll { $0.id == worker.id }
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
