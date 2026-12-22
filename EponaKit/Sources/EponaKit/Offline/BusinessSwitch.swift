import Foundation

/// Before the session moves to another business: what waits on this phone (sales, reports, the
/// close, payment photos) goes out first, while the session is still in the business it belongs to
/// (the web's `office/switch-business.ts`).
public enum BusinessSwitch {
    /// Sends the queues and returns how many writes are still waiting. The switch waits while any
    /// does; what the server refused stays in the queue for the seller and never blocks it.
    public static func sendWaiting(_ queues: [OfflineQueue], using api: APIClient) async -> Int {
        var left = 0
        for queue in queues {
            for _ in 0..<20 {
                let result = await queue.flush(using: api)
                if result.remaining == 0 || result.stalled { break }
                // Another flush of the same queue is on its way: let it finish.
                try? await Task.sleep(for: .milliseconds(250))
            }
            left += await queue.pendingCount
        }
        return left
    }
}

/// Whose unsent writes stayed on the phone when the server ended the session (a 401: the password
/// changed, the device was signed out): the same person gets them back after signing in again.
public struct UnsentOwner: Codable, Sendable, Hashable {
    public let user: UUID
    public let business: UUID?

    public init(user: UUID, business: UUID?) {
        self.user = user
        self.business = business
    }
}
