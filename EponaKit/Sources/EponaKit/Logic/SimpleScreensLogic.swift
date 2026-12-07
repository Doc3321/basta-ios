import Foundation

// Small rules behind the "simple screens" pass: calm badges, one primary action per screen,
// notices that stay long enough to read, product tiles with a picture instead of a letter, and
// short transfer suggestions. Pure functions, so they're tested here rather than in the app.

/// A tab or bell badge: nothing at zero, the number up to 9, then "9+". A big number is noise;
/// "there is something" is the message.
public enum BadgeCount {
    public static let cap = 9

    public static func label(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > cap ? "\(cap)+" : String(count)
    }
}

/// How long a confirmation banner ("נשמר", "ההעברה בוצעה") stays before it hides by itself.
/// Long enough for a slow reader; anything that needs an answer never hides by itself.
public enum NoticeTiming {
    public static let seconds = 8
    public static let dwell: Duration = .seconds(seconds)
}

/// The one prominent button on the stand's home screen, from the day's state: open the day
/// before any stock went out, close it once it's running, nothing prominent once it's closed.
public enum TodayPrimaryAction: Equatable, Sendable {
    case openDay
    case closeDay
    case none

    public static func pick(dayClosed: Bool, nothingHandedOut: Bool, canOpen: Bool, canClose: Bool) -> TodayPrimaryAction {
        if dayClosed { return .none }
        if nothingHandedOut { return canOpen ? .openDay : .none }
        if canClose { return .closeDay }
        return canOpen ? .openDay : .none
    }
}

/// A picture for a product without a photo: an SF Symbol from words in its name (or its
/// category's name), so a tile never shows a lone letter. The first matching group wins.
public enum ProductSymbol {
    public static let fallback = "tag"

    private static let groups: [(symbol: String, words: [String])] = [
        ("leaf", ["ירק", "עלים", "עלווה", "אקליפטוס", "green", "leaf", "leaves", "eucalyptus", "fern"]),
        ("gift", ["עטיפ", "נייר", "סרט", "wrap", "paper", "ribbon"]),
        ("envelope", ["כרטיס", "ברכה", "card"]),
        ("balloon", ["בלון", "balloon"]),
        ("leaf.fill", ["עציץ", "צמח", "plant", "pot"]),
        ("camera.macro", ["זר", "ורד", "טוליפ", "חמני", "ליל", "גרבר", "פרח", "סחלב", "חרצית", "כלנית",
                          "rose", "tulip", "flower", "bouquet", "lily", "lilies", "gerbera", "orchid", "daisy",
                          "sunflower", "peony"]),
    ]

    public static func symbol(name: String, category: String? = nil) -> String {
        for text in [name, category ?? ""] {
            let t = text.lowercased()
            guard !t.isEmpty else { continue }
            if let hit = groups.first(where: { g in g.words.contains { t.contains($0) } }) { return hit.symbol }
        }
        return fallback
    }
}

/// A transfer suggestion in one short line: how many, of what (one product's name, or how many
/// kinds), from where to where. The server's long sentence goes behind "למה?".
public struct TransferSuggestionSummary: Equatable, Sendable {
    public let units: Int
    public let kinds: Int
    /// The product's name when there's only one kind.
    public let product: String?

    public init(_ s: StandTransferSuggestionOut, locale: String) {
        let items = s.items
        units = items.reduce(0) { $0 + max($1.quantity, 0) }
        kinds = items.count
        product = items.count == 1 ? items[0].name(locale: locale) : nil
    }
}

/// The money tiles on the day's close: a tile with nothing in it (₪0 PayBox) is left out.
public enum DayEndTiles {
    public static func shown<T>(_ tiles: [(T, Int)]) -> [T] {
        tiles.filter { $0.1 != 0 }.map(\.0)
    }
}
