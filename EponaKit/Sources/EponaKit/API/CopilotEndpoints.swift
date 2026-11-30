import Foundation

extension API {
    // MARK: the AI helper ("עוזר AI", `app/modules/copilot`, `Models/Copilot.swift`)

    /// Reads the words into a guide or proposed actions (credits action `copilot`; 402
    /// `credits-exhausted`). Writes nothing.
    public static func askCopilot(_ body: CopilotAskIn) -> Endpoint<CopilotReplyOut> {
        .json(.post, "/v1/copilot/ask", body)
    }

    /// Today's likely mistakes, from records only.
    public static func getCopilotChecks() -> Endpoint<CopilotChecksOut> { .init(.get, "/v1/copilot/checks") }

    /// The confirm tap of a proposal: its own existing endpoint, method and body, and only when
    /// `CopilotLogic.isAllowed` (the same allow-list as the web's `copilot-logic.ts`). Nil for
    /// anything else, so nothing outside the list can leave the app.
    public static func runCopilotAction(_ action: CopilotActionOut) -> Endpoint<JSONValue>? {
        guard CopilotLogic.isAllowed(action), let method = CopilotLogic.method(action.httpMethod) else { return nil }
        return .json(method, action.path, action.body)
    }
}
