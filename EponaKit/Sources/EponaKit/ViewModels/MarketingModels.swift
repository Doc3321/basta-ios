import Foundation
import Observation

/// The broadcast composer and history (`/v1/broadcasts`): quick templates, an AI draft (charged
/// as `broadcast_draft` credits), audience, channels, now or later. Quiet hours and Shabbat are
/// the API's: the preview says whether the chosen time is allowed, a send now in quiet hours
/// needs "urgent", Shabbat is never overridden (409 `broadcast-blocked`).
@MainActor
@Observable
public final class BroadcastsModel {
    public private(set) var setup: BroadcastSetupOut?
    public private(set) var history: [BroadcastOut] = []
    public private(set) var preview: BroadcastPreviewOut?
    public private(set) var busy = false
    public private(set) var drafting = false
    public var problem: APIError?

    // The composer.
    public var kind: BroadcastKind = .custom
    public var body = ""
    public var values: [String: String] = [:]
    public var audience: BroadcastAudience = .all
    public var tag = ""
    public var channels: Set<String> = Set(BroadcastText.allChannels)
    public var later = false
    public var sendAt = Date().addingTimeInterval(3600)
    public var urgent = false
    public var occasionKey: String?
    public private(set) var aiDrafted = false

    private let api: APIClient
    private let locale: @MainActor () -> AppLocale

    public init(api: APIClient, locale: @escaping @MainActor () -> AppLocale) {
        self.api = api
        self.locale = locale
    }

    public func load() async {
        do {
            async let s = api.send(API.getBroadcastSetup())
            async let h = api.send(API.listBroadcasts())
            setup = try await s
            history = (try? await h) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Starts from a quick message: its text with the fields typed so far.
    public func use(_ quick: QuickMessage) {
        kind = quick.kind
        body = BroadcastText.fill(quick.text(locale()), values: values)
        aiDrafted = false
    }

    /// For the occasion calendar's "send a message" action.
    public func start(occasion key: String, name: String) {
        occasionKey = key
        values["occasion"] = name
        if let quick = setup?.quick.first(where: { $0.kind == .occasion }) { use(quick) } else { kind = .occasion }
    }

    public var request: BroadcastIn {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let picked = BroadcastText.allChannels.filter { channels.contains($0) }
        let tagValue: String? = audience == .tag ? tag.trimmingCharacters(in: .whitespaces) : nil
        let when: Date? = later ? sendAt : nil
        return BroadcastIn(
            body: text, kind: kind, audience: audience, tag: tagValue, channels: picked,
            sendAt: when, urgent: !later && urgent, occasionKey: occasionKey, aiDrafted: aiDrafted)
    }

    public var canSend: Bool {
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !channels.isEmpty
            && (audience != .tag || !tag.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// The time check for the composer: the preview's when there is one, else "now" from setup.
    public var check: SendCheckOut? { preview?.check ?? (later ? nil : setup?.now) }

    public func refreshPreview() async {
        guard canSend else {
            preview = nil
            return
        }
        preview = try? await api.send(API.previewBroadcast(request))
    }

    /// An AI suggestion from the fields typed (nothing is sent). 402 `credits-exhausted` when
    /// the business has no credits left.
    public func aiDraft() async {
        drafting = true
        defer { drafting = false }
        let count = values["count"].flatMap { Int($0.filter(\.isNumber)) }
        let note = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let req = BroadcastDraftIn(
            kind: kind, locale: locale(), item: values["item"], count: count, until: values["until"],
            deadline: values["deadline"], note: note.isEmpty ? nil : note, occasionKey: occasionKey)
        do {
            let out = try await api.send(API.draftBroadcast(req))
            body = out.body
            aiDrafted = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func send() async -> BroadcastOut? {
        guard canSend else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.createBroadcast(request))
            history.insert(out, at: 0)
            reset()
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    public func cancel(_ broadcast: BroadcastOut) async {
        do {
            let out = try await api.send(API.cancelBroadcast(broadcast.id))
            if let i = history.firstIndex(where: { $0.id == out.id }) { history[i] = out }
        } catch {
            problem = APIError.from(error)
        }
    }

    public func reset() {
        kind = .custom
        body = ""
        values = [:]
        urgent = false
        later = false
        occasionKey = nil
        aiDrafted = false
        preview = nil
    }
}

/// Upcoming holidays and occasions that sell for this business (`/v1/campaigns`) with what to do
/// about each; dismissing hides one for this year.
@MainActor
@Observable
public final class CampaignsModel {
    public private(set) var items: [CampaignOut] = []
    public private(set) var loaded = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// Not dismissed, soonest first; the weekly Fridays only for the next one.
    public var upcoming: [CampaignOut] {
        var seenFriday = false
        return items.filter { !$0.dismissed }.sorted { $0.date < $1.date }.filter { c in
            guard c.key == "friday" else { return true }
            defer { seenFriday = true }
            return !seenFriday
        }
    }

    public func load() async {
        do {
            items = try await api.send(API.listCampaigns()).upcoming
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func dismiss(_ item: CampaignOut) async {
        let before = items
        items.removeAll { $0.id == item.id }
        do { _ = try await api.send(API.dismissCampaign(item.key, DismissIn(date: item.date))) } catch {
            items = before
            problem = APIError.from(error)
        }
    }
}

/// "Where are we today" (`/v1/stall`): today's places and hours, "we're here now", and a simple
/// change to today's hours. The weekly schedule stays on the web.
@MainActor
@Observable
public final class StallTodayModel {
    public private(set) var setup: StallSetupOut?
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient
    private let today: @MainActor () -> LocalDate

    public init(api: APIClient, today: @escaping @MainActor () -> LocalDate = { JerusalemTime.today() }) {
        self.api = api
        self.today = today
    }

    public var todayChange: ChangeOut? { setup?.changes.first { $0.date == today() } }

    public func load() async {
        do {
            setup = try await api.send(API.getStallSetup())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "We're here now" at a saved place or a typed one, until a time (HH:MM) or today's close.
    @discardableResult
    public func goLive(place: UUID?, name: String?, until: String?) async -> Bool {
        await run { try await self.api.send(API.startStallLive(LiveIn(placeId: place, placeName: place == nil ? name : nil, until: until))) }
    }

    @discardableResult
    public func stopLive() async -> Bool {
        await run { try await self.api.send(API.stopStallLive()) }
    }

    /// Today only: special hours at a place (`HH:MM`), or closed.
    @discardableResult
    public func saveToday(start: String, end: String, place: UUID?, placeName: String?) async -> Bool {
        let body = ChangeIn(date: today(), kind: "special", start: start, end: end, placeId: place, placeName: place == nil ? placeName : nil)
        return await change(body)
    }

    @discardableResult
    public func closeToday(note: String?) async -> Bool {
        await change(ChangeIn(date: today(), kind: "closed", note: note))
    }

    @discardableResult
    public func undoToday() async -> Bool {
        guard let change = todayChange else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteStallChange(change.id))
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func change(_ body: ChangeIn) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.saveStallChange(body))
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    private func run(_ call: @MainActor () async throws -> StallSetupOut) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            setup = try await call()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "HH:MM" from hour and minute.
    public static func hhmm(_ date: Date) -> String { JerusalemTime.clock(date) }
}
