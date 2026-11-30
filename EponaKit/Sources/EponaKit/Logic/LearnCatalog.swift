import Foundation

// "מרכז למידה" (the web's `/learn`, `components/tour/tours.ts`): the same topics, ids and
// versions as the web's guided tours, shown in the app as native step cards. Done / skipped is
// remembered per person with `PUT /v1/tours/me/{tour}`, so a topic finished on the phone is
// ticked on the web too (and the web's tour doesn't start by itself again). Copy keys:
// `more.learn.<copyKey>.title|summary` and `more.learn.<copyKey>.<step>.title|body`.

public struct LearnStep: Sendable, Hashable, Identifiable {
    /// The step's key under the topic (`tour.<id>.steps.<key>` on the web).
    public let key: String
    /// The office page the web's tour opens for this step, when it has one.
    public let path: String?

    public var id: String { key }

    public init(_ key: String, path: String? = nil) {
        self.key = key
        self.path = path
    }
}

public struct LearnTopic: Sendable, Hashable, Identifiable {
    /// The web's tour id (`learn-team`, `owner`), the key the API remembers.
    public let id: String
    /// The copy prefix after `more.learn.`.
    public let copyKey: String
    /// Raise it with the web's `TOURS[id].version`.
    public let version: Int
    public let symbol: String
    public let steps: [LearnStep]

    public init(id: String, copyKey: String, version: Int, symbol: String, steps: [LearnStep]) {
        self.id = id
        self.copyKey = copyKey
        self.version = version
        self.symbol = symbol
        self.steps = steps
    }

    /// `more.learn.<copyKey>` (built, so the catalog check doesn't read it as one fixed key).
    private var prefix: String { ["more", "learn", copyKey].joined(separator: ".") }
    public var titleKey: String { prefix + ".title" }
    public var summaryKey: String { prefix + ".summary" }
    public func stepTitleKey(_ step: LearnStep) -> String { prefix + "." + step.key + ".title" }
    public func stepBodyKey(_ step: LearnStep) -> String { prefix + "." + step.key + ".body" }
}

public enum LearnCatalog {
    /// "סיור כללי": the web's first tour (`owner`).
    public static let overview = LearnTopic(
        id: "owner", copyKey: "overview", version: 2, symbol: "safari",
        steps: [
            LearnStep("welcome"), LearnStep("home"), LearnStep("employees"), LearnStep("sell"),
            LearnStep("stock"), LearnStep("shifts"), LearnStep("profit"), LearnStep("bell"), LearnStep("learn"),
        ])

    /// The learning hub's topics, in the web's order (`LEARN`).
    public static let topics: [LearnTopic] = [
        LearnTopic(id: "learn-team", copyKey: "team", version: 1, symbol: "person.2", steps: [
            LearnStep("open", path: "/ops/employees"), LearnStep("add", path: "/ops/employees"), LearnStep("details"),
            LearnStep("link", path: "/ops/employees"), LearnStep("roles"),
        ]),
        LearnTopic(id: "learn-signup", copyKey: "signup", version: 1, symbol: "message", steps: [
            LearnStep("link", path: "/ops/employees"), LearnStep("phone"), LearnStep("approve", path: "/ops/employees"),
            LearnStep("first"),
        ]),
        LearnTopic(id: "learn-stands", copyKey: "stands", version: 1, symbol: "storefront", steps: [
            LearnStep("open", path: "/chain/branches"), LearnStep("add", path: "/chain/branches"), LearnStep("details"),
            LearnStep("workers"),
        ]),
        LearnTopic(id: "learn-money", copyKey: "money", version: 1, symbol: "creditcard", steps: [
            LearnStep("hero", path: "/chain"), LearnStep("actions", path: "/chain"), LearnStep("bit"),
            LearnStep("profit", path: "/ops/profit"),
        ]),
        LearnTopic(id: "learn-stock", copyKey: "stock", version: 1, symbol: "shippingbox", steps: [
            LearnStep("open", path: "/ops/stock"), LearnStep("transfers", path: "/ops/stock"),
            LearnStep("auto", path: "/ops/transfers"), LearnStep("restock"), LearnStep("limit"),
        ]),
        LearnTopic(id: "learn-profit", copyKey: "profit", version: 1, symbol: "function", steps: [
            LearnStep("assistant", path: "/ops/profit"), LearnStep("prices", path: "/ops/profit"),
            LearnStep("net", path: "/ops/profit"), LearnStep("reset"),
        ]),
        LearnTopic(id: "learn-competitions", copyKey: "competitions", version: 1, symbol: "trophy", steps: [
            LearnStep("new", path: "/ops/competitions"), LearnStep("kinds"), LearnStep("prizes"), LearnStep("live"),
        ]),
        LearnTopic(id: "learn-new", copyKey: "whatsNew", version: 1, symbol: "sparkles", steps: [
            LearnStep("shifts", path: "/ops/shifts"), LearnStep("approval", path: "/ops/shifts"),
            LearnStep("team", path: "/team"), LearnStep("restock"), LearnStep("auto", path: "/ops/transfers"),
            LearnStep("bit"), LearnStep("assistant", path: "/ops/profit"),
        ]),
    ]

    /// `done` / `skipped` when this person answered the topic's current version, else nil.
    public static func state(_ topic: LearnTopic, _ tours: ToursOut?) -> String? {
        guard let s = tours?.state(of: topic.id), s.version >= topic.version else { return nil }
        return s.status
    }

    public static func isDone(_ topic: LearnTopic, _ tours: ToursOut?) -> Bool { state(topic, tours) == "done" }

    /// How many of the hub's topics are done (the overview isn't counted, like the web).
    public static func doneCount(_ tours: ToursOut?) -> Int { topics.filter { isDone($0, tours) }.count }

    /// "דלג על כל ההדרכות": the overview and every topic not answered yet.
    public static func toSkip(_ tours: ToursOut?) -> [LearnTopic] {
        ([overview] + topics).filter { state($0, tours) == nil }
    }

    /// The app's own screen for a step's office page (a pushed screen only: tabs, unknown pages
    /// and the notification centre give nil, so the card shows no button for them).
    public static func screen(for step: LearnStep) -> DeepLink? {
        guard let path = step.path else { return nil }
        let route = DeepLink.route(forWebPath: path)
        guard route.presentation == .push else { return nil }
        return route
    }

    public static func topic(id: String) -> LearnTopic? {
        ([overview] + topics).first { $0.id == id }
    }
}
