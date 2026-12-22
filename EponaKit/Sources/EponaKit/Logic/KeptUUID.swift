import Foundation

/// The `client_uuid` of a write that is typed on a form. A retry of the same write after a lost
/// answer reuses it, so the server never records it twice; the same form filled for someone or
/// something else is another write with its own (the server would otherwise answer with the first).
public struct KeptUUID: Sendable {
    private let prefix: String
    private var what: [String]?
    private var value: String

    public init(_ prefix: String) {
        self.prefix = prefix
        value = ClientUUID.make(prefix)
    }

    /// The uuid for a write about `what` (the worker, the stand, the product…).
    public mutating func uuid(for what: [String]) -> String {
        if let last = self.what, last != what { value = ClientUUID.make(prefix) }
        self.what = what
        return value
    }

    /// The server answered: the next write is a new one.
    public mutating func renew() {
        what = nil
        value = ClientUUID.make(prefix)
    }
}
