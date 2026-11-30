import Foundation

public enum HTTPMethod: String, Sendable, Codable {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"

    /// Unsafe methods carrying the session cookie must send `x-epona-csrf` (`app/core/auth.py`).
    public var needsCSRF: Bool { self != .get }
}

/// One API call: where, how, and what it answers.
public struct Endpoint<Response: Decodable & Sendable>: Sendable {
    public var method: HTTPMethod
    public var path: String
    public var query: [URLQueryItem]
    public var body: Data?
    public var contentType: String?
    public var headers: [String: String]

    public init(
        _ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
        contentType: String? = nil, headers: [String: String] = [:]
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.contentType = contentType
        self.headers = headers
    }

    /// A JSON body encoded the way the API expects (ISO date-times, snake_case keys from the
    /// models' CodingKeys).
    public static func json(
        _ method: HTTPMethod, _ path: String, _ value: some Encodable, query: [URLQueryItem] = [],
        headers: [String: String] = [:]
    ) -> Endpoint {
        let data = try? APICoding.encoder().encode(value)
        return Endpoint(
            method, path, query: query, body: data, contentType: "application/json", headers: headers)
    }

    public func with(header name: String, _ value: String?) -> Endpoint {
        var copy = self
        if let value { copy.headers[name] = value }
        return copy
    }
}

/// An empty 204 answer.
public struct NoContent: Decodable, Sendable, Equatable {
    public init() {}
}

/// The wire. `URLSessionTransport` in the app, a canned one in tests.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionTransport: HTTPTransport {
    public let session: URLSession
    public let cookies: SessionCookieVault

    /// An ephemeral configuration: cookies in memory (mirrored to the Keychain by the vault), no
    /// URL cache on disk, nothing personal written outside the Keychain and the encrypted queue.
    public init(environment: AppEnvironment, store: any SecureStore) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["accept": "application/json"]
        let storage = config.httpCookieStorage ?? HTTPCookieStorage.shared
        cookies = SessionCookieVault(storage: storage, store: store, environment: environment)
        cookies.restore()
        session = URLSession(configuration: config)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        cookies.persist()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The async API client every screen goes through. Problems become `APIError.problem`, no
/// answer becomes `.network` (the caller decides whether the write is queued).
public final class APIClient: Sendable {
    public let environment: AppEnvironment
    public let transport: any HTTPTransport
    private let onUnauthenticated: @Sendable () -> Void
    private let localeProvider: @Sendable () -> String

    public init(
        environment: AppEnvironment,
        transport: any HTTPTransport,
        locale: @escaping @Sendable () -> String = { "he" },
        onUnauthenticated: @escaping @Sendable () -> Void = {}
    ) {
        self.environment = environment
        self.transport = transport
        self.localeProvider = locale
        self.onUnauthenticated = onUnauthenticated
    }

    public func request<R>(for endpoint: Endpoint<R>) -> URLRequest {
        // No force unwraps: a URL built from the base always parses; if a path ever didn't, the
        // request goes to the bare path (the API answers 404) instead of crashing the app.
        let base = environment.apiBase.appendingPathComponent(String(endpoint.path.dropFirst()))
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false) ?? URLComponents()
        if !endpoint.query.isEmpty { components.queryItems = endpoint.query }
        var request = URLRequest(url: components.url ?? base)
        request.httpMethod = endpoint.method.rawValue
        request.httpBody = endpoint.body
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue(localeProvider(), forHTTPHeaderField: "accept-language")
        if let type = endpoint.contentType { request.setValue(type, forHTTPHeaderField: "content-type") }
        if endpoint.method.needsCSRF { request.setValue("1", forHTTPHeaderField: "x-epona-csrf") }
        for (name, value) in endpoint.headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    public func send<R>(_ endpoint: Endpoint<R>) async throws(APIError) -> R {
        let (data, response) = try await raw(request(for: endpoint))
        return try decode(R.self, data: data, status: response.statusCode)
    }

    /// Sends a prepared request (the offline queue replays these) and maps the outcome.
    public func raw(_ request: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw .network
        }
        if (200..<300).contains(response.statusCode) { return (data, response) }
        let problem = (try? JSONDecoder().decode(Problem.self, from: data))
            ?? Problem(type: "about:blank", title: "HTTP \(response.statusCode)", status: response.statusCode)
        if response.statusCode == 401 {
            onUnauthenticated()
            throw .unauthenticated(problem)
        }
        throw .problem(problem)
    }

    func decode<R: Decodable>(_ type: R.Type, data: Data, status: Int) throws(APIError) -> R {
        if R.self == NoContent.self, let empty = NoContent() as? R { return empty }
        do {
            return try APICoding.decoder().decode(R.self, from: data.isEmpty ? Data("null".utf8) : data)
        } catch {
            throw .decoding(String(describing: error))
        }
    }
}
