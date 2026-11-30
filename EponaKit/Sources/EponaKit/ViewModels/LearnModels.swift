import Foundation
import Observation

/// "מרכז למידה": what this person finished or skipped (`GET /v1/tours/me`), a topic marked done
/// or skipped (`PUT /v1/tours/me/{tour}`), and "דלג על כל ההדרכות".
@MainActor
@Observable
public final class LearnCenterModel {
    public private(set) var tours: ToursOut?
    public private(set) var busy = false
    public var problem: APIError?
    /// Set after "דלג על כל ההדרכות", for a short banner.
    public var skippedAll = false

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            tours = try await api.send(API.getMyTours())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func state(_ topic: LearnTopic) -> String? { LearnCatalog.state(topic, tours) }
    public var doneCount: Int { LearnCatalog.doneCount(tours) }

    /// `done` at the last card, `skipped` from "דלג".
    @discardableResult
    public func mark(_ topic: LearnTopic, done: Bool) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            tours = try await api.send(API.setMyTour(topic.id, TourIn(status: done ? "done" : "skipped", version: topic.version)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Marks every topic not answered yet (and the overview) as skipped, so none starts by
    /// itself on the web again.
    public func skipAll() async {
        let pending = LearnCatalog.toSkip(tours)
        guard !pending.isEmpty else {
            skippedAll = true
            return
        }
        busy = true
        defer { busy = false }
        do {
            for topic in pending {
                tours = try await api.send(API.setMyTour(topic.id, TourIn(status: "skipped", version: topic.version)))
            }
            problem = nil
            skippedAll = true
        } catch {
            problem = APIError.from(error)
        }
    }
}
