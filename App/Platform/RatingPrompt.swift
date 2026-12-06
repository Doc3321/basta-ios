import EponaKit
import SwiftUI

/// "How is Basta AI working for you?" (`docs/runbooks/app-rating.md`). Good moments (a sale, a
/// closed day, an approved transfer) add up in `AppRatingPacer`; when it says so, the server
/// decides whether this person is due (`GET /v1/app-rating/next`). Our stars come first: 4-5
/// open the App Store's own review prompt (`requestReview`, Apple decides whether it shows), 1-3
/// ask what wasn't good and keep it with us (`POST /v1/app-rating`), never in the store.
@MainActor
@Observable
final class RatingPrompt {
    enum Source: String { case auto, settings }

    /// The full sheet (stars, and the comment for 1-3).
    struct Request: Identifiable {
        let id = UUID()
        let source: Source
        let stars: Int?
    }

    /// The floating card at a good moment (stars only).
    private(set) var cardShown = false
    var request: Request?
    /// The App Store's prompt should open once nothing is presented; `RootView` opens it.
    var storeReviewDue = false

    private let api: APIClient
    private var checking = false
    private static let pacerKey = "rating.pacer.v1"

    init(api: APIClient) { self.api = api }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return String("\(short) (\(build))".prefix(20))
    }

    /// Something went well; maybe ask (never twice at once, never while the sheet is open).
    func goodMoment(_ moment: AppRatingMoment) {
        var pacer = Self.loadPacer()
        let due = pacer.record(moment, now: .now)
        Self.save(pacer)
        guard due, !checking, !cardShown, request == nil else { return }
        checking = true
        Task {
            defer { checking = false }
            guard let next = try? await api.send(API.getAppRatingNext()) else { return }
            switch next.ask {
            case "survey":
                // Let the sale's own confirmation land first.
                try? await Task.sleep(for: .seconds(2))
                if request == nil { cardShown = true }
            case "store":
                storeReviewDue = true
                await record("store_asked")
            default:
                break
            }
        }
    }

    /// Settings → "דרגו את האפליקציה".
    func openFromSettings() {
        cardShown = false
        request = Request(source: .settings, stars: nil)
    }

    /// A star on the floating card: 4-5 are sent at once, 1-3 open the sheet to say why.
    func cardPicked(_ stars: Int) {
        cardShown = false
        if AppRatingRules.asksWhatWasWrong(stars) {
            request = Request(source: .auto, stars: stars)
        } else {
            Task { _ = await submit(stars: stars, comment: nil, source: .auto) }
        }
    }

    /// "לא עכשיו" on the card.
    func cardDismissed() {
        cardShown = false
        Task { await record("dismissed") }
    }

    /// Sends the answer; true when it went through. 4-5 on a gated policy queue the store prompt.
    @discardableResult
    func submit(stars: Int, comment: String?, source: Source) async -> Bool {
        let body = AppRatingIn(
            rating: stars,
            comment: comment.flatMap(AppRatingRules.comment),
            source: source.rawValue,
            appVersion: Self.appVersion,
            clientUUID: "rate-\(UUID().uuidString.lowercased())")
        guard let out = try? await api.send(API.rateApp(body)) else { return false }
        if out.storePrompt { storeReviewDue = true }
        return true
    }

    private func record(_ kind: String) async {
        _ = try? await api.send(API.recordAppRatingEvent(AppRatingEventIn(
            kind: kind, appVersion: Self.appVersion, clientUUID: "rate-ev-\(UUID().uuidString.lowercased())")))
    }

    private static func loadPacer() -> AppRatingPacer {
        guard let data = UserDefaults.standard.data(forKey: pacerKey),
              let pacer = try? JSONDecoder().decode(AppRatingPacer.self, from: data)
        else { return AppRatingPacer() }
        return pacer
    }

    private static func save(_ pacer: AppRatingPacer) {
        if let data = try? JSONEncoder().encode(pacer) { UserDefaults.standard.set(data, forKey: pacerKey) }
    }
}
