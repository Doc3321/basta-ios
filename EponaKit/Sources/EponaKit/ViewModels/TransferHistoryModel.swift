import Foundation
import Observation

/// "היסטוריית העברות" (the web's `TransferHistory.tsx`): the day's transfers and "בטל העברה".
@MainActor
@Observable
public final class TransferHistoryModel {
    public private(set) var list: TransferHistoryListOut?
    public private(set) var busy = false
    /// The first load failed (a later one keeps the list on screen).
    public private(set) var problem: APIError?
    /// Why the last undo was refused; it stays while the list is read again under it.
    public private(set) var undoProblem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            list = try await api.send(API.listTransferHistory())
            problem = nil
        } catch {
            if list == nil { problem = APIError.from(error) }
        }
    }

    /// Puts the stock back. Refused (sold meanwhile, the day closed): the row is read again, so it
    /// says why instead of offering the same undo.
    @discardableResult
    public func undo(_ row: TransferHistoryOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        undoProblem = nil
        do {
            _ = try await api.send(API.undoStallTransfer(row.transfer.id))
        } catch {
            undoProblem = APIError.from(error)
            await load()
            return false
        }
        await load()
        return true
    }
}
