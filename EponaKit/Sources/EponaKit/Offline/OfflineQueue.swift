import CryptoKit
import Foundation

/// A query parameter of a queued write (`URLQueryItem` isn't Codable).
public struct QueryPair: Codable, Sendable, Hashable {
    public let name: String
    public let value: String
}

/// A till write waiting for the network: a sale, a clock-in/out, a void or a photo. It carries
/// the exact request the API will get, with its `client_uuid`, so a replay is idempotent on the
/// server (`INSERT ... ON CONFLICT DO NOTHING`), exactly like the web POS's `sendOrQueue`.
public struct QueuedWrite: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case sale, clockIn, clockOut, void, photo
        /// Stall operations: waste/returns, supply requests, the close of day.
        case station, supply, close
    }

    /// The write's idempotency key (`client_uuid` / `close_uuid`).
    public let id: String
    public let kind: Kind
    public let method: HTTPMethod
    public let path: String
    /// Query parameters (the payment proof's `sale_uuid`, `source`, …); nil for older items.
    public var query: [QueryPair]?
    public let body: Data
    public let contentType: String
    public let headers: [String: String]
    public let createdAt: Date
    /// A short line for the pending list ("₪45 · cash"); never personal data.
    public let summary: String
    public var attempts: Int = 0
    /// Set when the API refused it for good (a 4xx problem): kept so the person can see it.
    public var failure: String?

    public init(
        id: String, kind: Kind, method: HTTPMethod, path: String, body: Data,
        contentType: String = "application/json", headers: [String: String] = [:],
        createdAt: Date = Date(), summary: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.method = method
        self.path = path
        self.body = body
        self.contentType = contentType
        self.headers = headers
        self.createdAt = createdAt
        self.summary = summary
    }

    /// Builds the queued form of a JSON endpoint.
    public static func from<R>(_ endpoint: Endpoint<R>, id: String, kind: Kind, summary: String = "") -> QueuedWrite {
        var write = QueuedWrite(
            id: id, kind: kind, method: endpoint.method, path: endpoint.path,
            body: endpoint.body ?? Data(), contentType: endpoint.contentType ?? "application/json",
            headers: endpoint.headers, summary: summary)
        if !endpoint.query.isEmpty {
            write.query = endpoint.query.map { QueryPair(name: $0.name, value: $0.value ?? "") }
        }
        return write
    }

    var endpoint: Endpoint<NoContent> {
        Endpoint(
            method, path, query: (query ?? []).map { URLQueryItem(name: $0.name, value: $0.value) },
            body: body, contentType: contentType, headers: headers)
    }
}

/// AES-GCM with a 256-bit key that lives only in the Keychain. Losing the key (sign-out, app
/// deleted) makes the file unreadable, which is the point.
public struct QueueCipher: Sendable {
    let key: SymmetricKey

    public init(key: SymmetricKey) { self.key = key }

    /// The device's queue key, created on first use.
    public static func load(from store: any SecureStore) -> QueueCipher {
        if let data = store.data(for: SecureKey.queueKey), data.count == 32 {
            return QueueCipher(key: SymmetricKey(data: data))
        }
        let key = SymmetricKey(size: .bits256)
        store.set(key.withUnsafeBytes { Data($0) }, for: SecureKey.queueKey)
        return QueueCipher(key: key)
    }

    public func seal(_ plain: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(plain, using: key).combined else {
            throw CocoaError(.coderInvalidValue)
        }
        return combined
    }

    public func open(_ sealed: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key)
    }
}

/// Where the sealed queue is kept.
public protocol QueueStorage: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func wipe() throws
}

/// A file in Application Support, excluded from backups and readable after the first unlock like its
/// Keychain key: iOS may relaunch the app on a locked phone (stand presence), and a queue it can't
/// read there must never look empty.
public struct FileQueueStorage: QueueStorage {
    public let url: URL

    public init(name: String = "offline-queue.sealed") throws {
        let dir = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        url = dir.appendingPathComponent(name)
    }

    public init(url: URL) { self.url = url }

    public func load() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func save(_ data: Data) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(values)
    }

    public func wipe() throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

public final class MemoryQueueStorage: QueueStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    public init() {}

    public var raw: Data? { lock.withLock { data } }

    public func load() throws -> Data? { lock.withLock { data } }
    public func save(_ data: Data) throws { lock.withLock { self.data = data } }
    public func wipe() throws { lock.withLock { data = nil } }
}

public struct FlushResult: Sendable, Equatable {
    public var sent = 0
    public var refused = 0
    public var remaining = 0
    /// True when the flush stopped on a network/server problem (try again later).
    public var stalled = false
}

/// The encrypted offline queue for till writes. FIFO: a clock-out never overtakes its clock-in.
public actor OfflineQueue {
    private let storage: any QueueStorage
    private let cipher: QueueCipher
    private var items: [QueuedWrite]
    /// The stored queue was read. Until then nothing is written, so it's never overwritten.
    private var loaded: Bool
    private var flushing = false
    /// Writes being sent by their own screen right now: on disk already (the app may be closed
    /// before the answer), left alone by a flush. Only this run knows them: after a relaunch they
    /// are ordinary waiting writes, and their key keeps a second sending harmless.
    private var held: Set<String> = []

    public init(storage: any QueueStorage, cipher: QueueCipher) {
        self.storage = storage
        self.cipher = cipher
        let kept = Self.read(storage, cipher)
        items = kept ?? []
        loaded = kept != nil
    }

    /// What is stored; nil when the file is there but can't be read now (a locked phone). A file
    /// sealed with another key is another session's: unreadable for good, so nothing.
    private static func read(_ storage: any QueueStorage, _ cipher: QueueCipher) -> [QueuedWrite]? {
        let sealed: Data?
        do { sealed = try storage.load() } catch { return nil }
        guard let sealed, let plain = try? cipher.open(sealed) else { return [] }
        return (try? APICoding.decoder().decode([QueuedWrite].self, from: plain)) ?? []
    }

    /// Reads the stored queue if it couldn't be read at launch.
    private func ready() -> Bool {
        if loaded { return true }
        guard let kept = Self.read(storage, cipher) else { return false }
        items = kept
        loaded = true
        return true
    }

    public var all: [QueuedWrite] {
        _ = ready()
        return items
    }
    public var pendingCount: Int { all.filter { $0.failure == nil && !held.contains($0.id) }.count }
    public var refused: [QueuedWrite] { all.filter { $0.failure != nil } }

    /// Adds a write (a second enqueue with the same key is ignored, like the server would; one the
    /// server refused is replaced, so a new photo for the same sale goes out).
    public func enqueue(_ write: QueuedWrite) throws {
        guard ready() else { throw CocoaError(.fileReadNoPermission) }
        if let i = items.firstIndex(where: { $0.id == write.id }) {
            guard items[i].failure != nil else { return }
            items[i] = write
        } else {
            items.append(write)
        }
        try persist()
    }

    /// Keeps a write on the phone while its own screen sends it; `settle` follows with the outcome.
    public func hold(_ write: QueuedWrite) throws {
        held.insert(write.id)
        do { try enqueue(write) } catch {
            held.remove(write.id)
            throw error
        }
    }

    /// The held write was answered (`waits: false`: it goes) or wasn't (it waits for a flush).
    public func settle(_ id: String, waits: Bool) {
        held.remove(id)
        guard !waits, ready() else { return }
        items.removeAll { $0.id == id }
        try? persist()
    }

    /// Sends what's waiting, in order. Stops at the first network/server problem; a refusal
    /// (4xx) is kept with its reason and the rest continue.
    public func flush(using client: APIClient) async -> FlushResult {
        var result = FlushResult()
        guard !flushing else {
            result.remaining = pendingCount
            return result
        }
        guard ready() else {
            result.stalled = true
            return result
        }
        flushing = true
        defer { flushing = false }
        var index = 0
        while index < items.count {
            if items[index].failure != nil || held.contains(items[index].id) {
                index += 1
                continue
            }
            let write = items[index]
            let request = client.request(for: write.endpoint)
            do {
                _ = try await client.raw(request)
                items.removeAll { $0.id == write.id }
                result.sent += 1
            } catch {
                let failure = APIError.from(error)
                if let i = items.firstIndex(where: { $0.id == write.id }) {
                    items[i].attempts += 1
                    switch failure {
                    case .network, .unauthenticated:
                        result.stalled = true
                    case .problem(let p):
                        if failure.isTransient {
                            result.stalled = true
                        } else {
                            items[i].failure = p.key
                            result.refused += 1
                        }
                    case .decoding, .unavailable:
                        items[i].failure = "invalid"
                        result.refused += 1
                    }
                }
                if result.stalled { break }
                index += 1
            }
            try? persist()
        }
        try? persist()
        result.remaining = pendingCount
        return result
    }

    /// Drops one refused write after the person saw it.
    public func dismiss(_ id: String) throws {
        guard ready() else { return }
        items.removeAll { $0.id == id }
        try persist()
    }

    /// Sign-out: nothing stays behind.
    public func clear() throws {
        items.removeAll()
        held.removeAll()
        loaded = true
        try storage.wipe()
    }

    private func persist() throws {
        if items.isEmpty {
            try storage.wipe()
            return
        }
        let plain = try APICoding.encoder().encode(items)
        try storage.save(try cipher.seal(plain))
    }
}
