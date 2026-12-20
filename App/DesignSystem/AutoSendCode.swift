import EponaKit
import SwiftUI

/// Texts a one-time code by itself, so nobody has to tap "send code" first: as the screen opens
/// when the number is already known (second factor, invite links), or the moment a full mobile
/// is typed. `key` is nil while it isn't ready (or the code already went); each key sends once,
/// so going back to the same number never texts it again on its own ("send again" is still a
/// tap away). The send runs in its own task: a key change never cancels a text in flight.
private struct AutoSendCode: ViewModifier {
    let key: String?
    let send: @MainActor () async -> Void
    @State private var sentFor: String?

    func body(content: Content) -> some View {
        content.onChange(of: key, initial: true) { _, new in
            guard let new, new != sentFor else { return }
            sentFor = new
            Task { await send() }
        }
    }
}

extension View {
    func autoSendCode(for key: String?, send: @escaping @MainActor () async -> Void) -> some View {
        modifier(AutoSendCode(key: key, send: send))
    }
}

enum AutoSend {
    /// The key for "text the code to this number": a full Israeli mobile while `ready`, else nil.
    static func mobile(_ raw: String, when ready: Bool = true) -> String? {
        ready && AuthInput.looksLikeMobile(raw) ? AuthInput.phone(raw) : nil
    }
}
