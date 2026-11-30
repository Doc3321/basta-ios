import Foundation
import Observation

/// The managers' side of the stands (`/v1/stall-ops`, `/v1/payment-proofs`,
/// `/v1/payments/live-totals`): the live employee board, the supply request queue, the close
/// review, the payment proof queue and today's totals by method. Branch managers see only their
/// stands; the API scopes every call.
@MainActor
@Observable
public final class OpsModel {
    public private(set) var board: BoardOut?
    public private(set) var supply: [SupplyRequestOut] = []
    public private(set) var closes: [CloseOut] = []
    public private(set) var proofs: [ProofOut] = []
    public private(set) var proofSummary: ProofSummaryOut?
    public private(set) var totals: LiveTotalsOut?
    public private(set) var busy = false
    public var problem: APIError?
    /// The last branch close was refused with `stations-open`: some employees haven't closed
    /// yet (the screen offers "close anyway", `force`).
    public private(set) var stationsOpen = false

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    // MARK: live board (polled every 15 s while open)

    public func loadBoard() async {
        do {
            board = try await api.send(API.getOpsBoard())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func watchBoard(every interval: Duration = .seconds(15)) async {
        while !Task.isCancelled {
            await loadBoard()
            try? await Task.sleep(for: interval)
        }
    }

    // MARK: supply requests

    public func loadSupply() async {
        do { supply = try await api.send(API.listSupplyRequests(status: "pending")) } catch { problem = APIError.from(error) }
    }

    /// Approve all (`quantity` = asked), part, or decline (0).
    @discardableResult
    public func decide(_ request: SupplyRequestOut, quantity: Int, note: String? = nil) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.decideSupplyRequest(
                request.id, SupplyDecisionIn(approvedQuantity: max(0, min(quantity, request.quantity)), note: note)))
            supply.removeAll { $0.id == out.id }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    // MARK: closes

    public func loadCloses(day: LocalDate? = nil) async {
        do { closes = try await api.send(API.listCloses(day: day)) } catch { problem = APIError.from(error) }
    }

    /// Station closes waiting for the branch close, per branch.
    public var stationCloses: [CloseOut] { closes.filter { $0.scope == "station" } }
    public var branchCloses: [CloseOut] { closes.filter { $0.scope == "branch" } }

    /// Sums the station closes of a branch. Without `force`, a 409 `stations-open` says some
    /// employees haven't closed (`stationsOpen`).
    @discardableResult
    public func closeBranch(_ branch: UUID, force: Bool = false, clientUUID: String = ClientUUID.make("bclose")) async -> CloseOut? {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.closeBranchDay(BranchCloseIn(branchId: branch, clientUuid: clientUUID, force: force)))
            stationsOpen = false
            closes.insert(out, at: 0)
            return out
        } catch {
            let failure = APIError.from(error)
            stationsOpen = failure.problem?.key == "stations-open"
            problem = failure
            return nil
        }
    }

    @discardableResult
    public func approve(_ close: CloseOut) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.approveClose(close.id))
            if let i = closes.firstIndex(where: { $0.id == out.id }) { closes[i] = out }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Reopens a closed day so the stand can sell again (`ops:manage`, audited, reason needed).
    @discardableResult
    public func reopen(_ close: CloseOut, reason: String) async -> Bool {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.reopenClose(close.id, ReopenIn(reason: trimmed)))
            if let i = closes.firstIndex(where: { $0.id == out.id }) { closes[i] = out }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    // MARK: rankings

    public private(set) var rankings: StallLeaderboardOut?
    public var rankingsPeriod: StallPeriod = .week

    public func loadRankings() async {
        do { rankings = try await api.send(API.getOpsLeaderboard(period: rankingsPeriod)) } catch { problem = APIError.from(error) }
    }

    // MARK: payment proofs

    public func loadProofs() async {
        do {
            async let list = api.send(API.listPaymentProofs())
            async let summary = api.send(API.getPaymentProofSummary())
            proofs = try await list
            proofSummary = try await summary
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The doubtful ones first (flagged, then needs review), newest first within each.
    public var reviewQueue: [ProofOut] {
        proofs.filter { $0.review == nil && ($0.status == .flagged || $0.status == .needsReview) }
            .sorted { ($0.status == .flagged ? 0 : 1, $1.createdAt) < ($1.status == .flagged ? 0 : 1, $0.createdAt) }
    }

    public func detail(_ proof: UUID) async -> ProofDetailOut? {
        do { return try await api.send(API.getPaymentProof(proof)) } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func review(_ proof: UUID, decision: ProofReview, note: String?) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.reviewPaymentProof(proof, ReviewIn(decision: decision, note: note?.isEmpty == true ? nil : note)))
            proofs.removeAll { $0.id == out.id }
            proofSummary = try? await api.send(API.getPaymentProofSummary())
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Applies the current approval rules to the waiting receipts (from what was read, nothing
    /// charged), batch by batch; returns how many were approved, nil on a problem.
    public func recheckProofs() async -> Int? {
        busy = true
        defer { busy = false }
        var after: UUID?
        var approved = 0
        do {
            repeat {
                let out = try await api.send(API.recheckPaymentProofs(RecheckIn(after: after)))
                approved += out.approved
                after = out.next
            } while after != nil
        } catch {
            problem = APIError.from(error)
            return nil
        }
        await loadProofs()
        return approved
    }

    /// Approves every waiting receipt in a status (`needs_review` or `flagged`), batch by batch;
    /// returns how many, nil on a problem.
    public func approveAllProofs(status: String, note: String?) async -> Int? {
        busy = true
        defer { busy = false }
        var total = 0
        do {
            while true {
                let out = try await api.send(API.reviewPaymentProofsBulk(BulkReviewIn(status: status, note: note?.isEmpty == true ? nil : note)))
                total += out.updated
                if out.remaining == 0 || out.updated == 0 { break }
            }
        } catch {
            problem = APIError.from(error)
            return nil
        }
        await loadProofs()
        return total
    }

    // MARK: live totals

    public func loadTotals() async {
        do { totals = try await api.send(API.getPaymentLiveTotals()) } catch { problem = APIError.from(error) }
    }

    /// Recorded + gateway per method, for the totals card (largest first).
    public var totalsByMethod: [(method: String, amountAgorot: Int, gatewayAgorot: Int)] {
        var out: [String: (Int, Int)] = [:]
        for m in totals?.methods ?? [] {
            var v = out[m.method] ?? (0, 0)
            v.0 += m.amountAgorot
            if m.channel == "gateway" { v.1 += m.amountAgorot }
            out[m.method] = v
        }
        return out.map { (method: $0.key, amountAgorot: $0.value.0, gatewayAgorot: $0.value.1) }
            .sorted { ($0.amountAgorot, $1.method) > ($1.amountAgorot, $0.method) }
    }
}

/// Deleting the signed-in owner's or staff member's own account (App Store guideline
/// 5.1.1(v)): what it means first, a fresh check (password + code, or the SMS code for phone
/// sign-in accounts), then `POST /v1/auth/account/delete`. Owners whose business has other
/// members or a renewing plan get the steps instead (409 `account-deletion-blocked`).
@MainActor
@Observable
public final class AccountDeletionModel {
    public enum Phase: Sendable, Equatable { case loading, review, verify, deleting, deleted }

    public private(set) var phase: Phase = .loading
    public private(set) var assessment: StaffAccountDeletionOut?
    public private(set) var smsHint: String?
    public var problem: APIError?

    private let api: APIClient
    public let hasPassword: Bool
    public let hasSms: Bool

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.hasPassword = hasPassword
        self.hasSms = hasSms
    }

    public var allowed: Bool { assessment?.allowed ?? false }

    public func load() async {
        do {
            assessment = try await api.send(API.getStaffAccountDeletion())
            phase = .review
        } catch {
            problem = APIError.from(error)
            phase = .review
        }
    }

    public func continueToVerify() { if allowed { phase = .verify } }

    public func sendCode() async {
        do {
            smsHint = try await api.send(API.sendSmsMfaCode()).phoneHint
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Re-verifies, then deletes. Returns true once the account is gone (the app then wipes
    /// everything local, as on sign-out).
    @discardableResult
    public func confirm(code: String, password: String) async -> Bool {
        phase = .deleting
        problem = nil
        do {
            _ = try await api.send(API.reverify(ReverifyIn(code: code.filter(\.isNumber), password: hasPassword ? password : nil)))
            _ = try await api.send(API.deleteStaffAccount())
            phase = .deleted
            return true
        } catch {
            problem = APIError.from(error)
            phase = .verify
            return false
        }
    }
}
