import Foundation
import Observation

// "עוזר AI" on the home screens (the owner's control center, the employee's station): write or
// say what you need; the API answers with the screen to open or the actions it would take on the
// existing endpoints. Nothing changes until the person taps confirm, and only a proposal on the
// allow-list (`CopilotLogic.isAllowed`) is ever sent. Above it, today's likely mistakes.

@MainActor
@Observable
public final class CopilotModel {
    public enum Notice: Sendable, Hashable {
        /// "בוצע ✓".
        case done
        /// "הבקשה נשלחה למנהל" (an employee's fix becomes a request).
        case sent
    }

    public private(set) var checks: CopilotChecksOut?
    /// The helper isn't for this person (403 on the checks): the card hides, like the web.
    public private(set) var hidden = false
    public var draft = ""
    public private(set) var asking = false
    public private(set) var reply: CopilotReplyOut?
    /// The ask's refusal (402 `credits-exhausted` reads as a plain note, `outOfCredits`).
    public var problem: APIError?
    /// The proposal or check fix being sent.
    public private(set) var running: CopilotActionOut?
    /// A refusal per proposal, shown on its card.
    public private(set) var actionProblems: [CopilotActionOut: APIError] = [:]
    public var notice: Notice?
    /// Bumped after every confirmed action, so the screen around reloads its numbers.
    public private(set) var completed = 0

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    /// Whose helper: the checks' side until an answer says otherwise.
    public var mode: CopilotMode { CopilotLogic.mode(reply?.mode ?? checks?.mode) }

    public var outOfCredits: Bool { problem?.problem?.key == "credits-exhausted" }

    public var canAsk: Bool { !asking && CopilotLogic.canAsk(draft) }

    public var foundChecks: [CopilotCheckOut] { checks?.checks ?? [] }

    public func loadChecks() async {
        do {
            checks = try await api.send(API.getCopilotChecks())
            hidden = false
        } catch {
            if APIError.from(error).problem?.status == 403 { hidden = true }
        }
    }

    /// Asks the draft (or an example, which becomes the draft).
    public func ask(_ text: String? = nil) async {
        if let text { draft = text }
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CopilotLogic.canAsk(words), !asking else { return }
        asking = true
        problem = nil
        reply = nil
        actionProblems = [:]
        defer { asking = false }
        do {
            reply = try await api.send(API.askCopilot(CopilotAskIn(text: words)))
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "ביטול": the answer goes away, nothing was sent.
    public func dismiss() {
        reply = nil
        actionProblems = [:]
    }

    /// The confirm tap: sends the proposal's own endpoint and body when it is allowed; anything
    /// else returns false without a request.
    @discardableResult
    public func confirm(_ action: CopilotActionOut) async -> Bool {
        guard let endpoint = API.runCopilotAction(action), running == nil else { return false }
        running = action
        actionProblems[action] = nil
        defer { running = nil }
        do {
            _ = try await api.send(endpoint)
        } catch {
            actionProblems[action] = APIError.from(error)
            return false
        }
        notice = action.requestOnly == true ? .sent : .done
        reply = nil
        draft = ""
        actionProblems = [:]
        completed += 1
        await loadChecks()
        return true
    }

    public func isAllowed(_ action: CopilotActionOut) -> Bool { CopilotLogic.isAllowed(action) }
}
