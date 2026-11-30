import Foundation

/// A good moment in the app, worth points toward asking how the app is doing.
public enum AppRatingMoment: String, Sendable, CaseIterable {
    /// A sale recorded at the till.
    case sale
    /// The owner closed the day (סגירת יום) or an employee closed their till.
    case dayClosed
    /// A transfer between stands approved.
    case transferApproved

    public var points: Int {
        switch self {
        case .sale: 1
        case .dayClosed: 6
        case .transferApproved: 3
        }
    }
}

/// When the app checks with the server whether to ask (`GET /v1/app-rating/next`): after enough
/// good moments, at most once a day. The server keeps the real cooldowns per person; this only
/// keeps the app from asking in the middle of a rush or calling on every sale. Kept in
/// UserDefaults (no personal data).
public struct AppRatingPacer: Codable, Sendable, Hashable {
    public static let threshold = 6
    public static let checkEvery: TimeInterval = 24 * 3600

    public var points: Int
    public var lastCheck: Date?

    public init(points: Int = 0, lastCheck: Date? = nil) {
        self.points = points
        self.lastCheck = lastCheck
    }

    /// Adds the moment; true when it's time to ask the server (and starts counting again).
    public mutating func record(_ moment: AppRatingMoment, now: Date) -> Bool {
        points = min(points + moment.points, 1000)
        guard points >= Self.threshold else { return false }
        if let lastCheck, now.timeIntervalSince(lastCheck) < Self.checkEvery { return false }
        lastCheck = now
        points = 0
        return true
    }
}

/// The rating sheet's rules (mirrored from `app_rating/logic.py`).
public enum AppRatingRules {
    /// 4 and 5 stars go on to the App Store (gated); 1-3 ask what wasn't good.
    public static let storeMin = 4
    public static let commentMax = 2000

    public static func asksWhatWasWrong(_ stars: Int) -> Bool { (1..<storeMin).contains(stars) }

    /// The comment as sent: trimmed, capped, nil when empty.
    public static func comment(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(commentMax))
    }
}
