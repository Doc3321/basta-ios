import Foundation
import Observation

/// "בדיקת צילומי ביט": every Bit/PayBox receipt photo of a day, one at a time, the photo beside
/// the sale; a decision moves on to the next.
@MainActor
@Observable
public final class ProofPhotosModel {
    /// Where the receipt stands, in one word.
    public enum Verdict: Sendable, Hashable { case ok, notOk, auto, fault, waiting }

    public private(set) var day: LocalDate
    public private(set) var all: [ProofOut]?
    public private(set) var detail: ProofDetailOut?
    public private(set) var busy = false
    public private(set) var problem: APIError?
    public var worker: UUID? { didSet { if worker != oldValue { current = nil } } }
    public var onlyOpen = false { didSet { if onlyOpen != oldValue { current = nil } } }
    /// The receipt on the screen, by id: a refreshed list never swaps it under a finger.
    private var current: UUID?

    private let api: APIClient

    public init(api: APIClient, day: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.day = day
    }

    public var workers: [(id: UUID, name: String)] {
        var seen = Set<UUID>()
        return (all ?? []).compactMap { p in
            guard let id = p.workerId, seen.insert(id).inserted else { return nil }
            return (id, p.workerName ?? "—")
        }
    }

    public var shown: [ProofOut] {
        (all ?? []).filter { (worker == nil || $0.workerId == worker) && (!onlyOpen || $0.review == nil) }
    }

    public var index: Int { shown.firstIndex { $0.id == current } ?? 0 }
    public var proof: ProofOut? { shown.isEmpty ? nil : shown[index] }

    public static func verdict(_ p: ProofOut) -> Verdict {
        if p.review == .approved { return .ok }
        if p.review == .rejected { return .notOk }
        switch p.status {
        case .verified: return .auto
        case .flagged, .needsReview: return .fault
        default: return .waiting
        }
    }

    public func load() async {
        let asked = day
        do {
            let rows = try await api.send(API.listProofPhotos(day: asked))
            guard asked == day else { return }
            all = rows.filter { $0.method == "bit" || $0.method == "paybox" }
            problem = nil
        } catch {
            if asked == day { problem = APIError.from(error) }
        }
    }

    public func show(day next: LocalDate) async {
        guard next != day else { return }
        day = next
        all = nil
        worker = nil
        current = nil
        detail = nil
        await load()
    }

    public func move(_ step: Int) {
        let rows = shown
        let to = index + step
        guard rows.indices.contains(to) else { return }
        current = rows[to].id
    }

    /// The photo and what was read, for the receipt on the screen.
    public func loadDetail() async {
        guard let id = proof?.id else {
            detail = nil
            return
        }
        if detail?.id != id { detail = nil }
        do {
            let out = try await api.send(API.getPaymentProof(id))
            if proof?.id == id { detail = out }
        } catch {
            if proof?.id == id { problem = APIError.from(error) }
        }
    }

    /// The answer is about `asked`, the receipt that was on the screen at the tap.
    @discardableResult
    public func decide(_ decision: ProofReview, on asked: ProofOut, note: String) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        let rows = shown
        let next = rows.firstIndex { $0.id == asked.id }.flatMap { rows.indices.contains($0 + 1) ? rows[$0 + 1].id : nil }
        do {
            _ = try await api.send(API.reviewPaymentProof(asked.id, ReviewIn(decision: decision, note: note)))
        } catch {
            problem = APIError.from(error)
            return false
        }
        problem = nil
        await load()
        if let next, shown.contains(where: { $0.id == next }) { current = next }
        return true
    }
}
