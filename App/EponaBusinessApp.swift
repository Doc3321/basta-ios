import EponaKit
import SwiftUI

@main
struct EponaBusinessApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() { BrandType.install() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(app.theme)
                .environment(\.fmt, app.fmt)
                .environment(\.font, .body)
                .environment(\.openURL, InAppBrowser.action)
                .tint(app.theme.accent)
                .modifier(AppearanceModifier())
                // Universal links on the office host (Associated Domains): invites, password
                // reset, email verification, and office paths for the signed-in app.
                .onOpenURL { url in app.handle(universalLink: url) }
                .task {
                    let push = app.push
                    delegate.onToken = { token in Task { await push.didRegister(token) } }
                    let model = app
                    PushRouter.shared.attach { url in model.open(webPath: url) }
                    await app.start()
                    // App Store screenshots (`scripts/app-store-screenshots.sh`): `-EponaScreen <office
                    // path>` opens that screen at launch, like tapping a push with that path.
                    if let path = UserDefaults.standard.string(forKey: "EponaScreen") {
                        app.open(webPath: path)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                app.lock.didEnterBackground()
                app.presenceTracker.enteredBackground()
            case .active:
                app.lock.willEnterForeground()
                if let pos = app.scope?.pos { Task { await pos.flush() } }
                // Stand presence: a heartbeat on coming to the front (armed employees only).
                app.presenceTracker.becameActive()
            default: break
            }
        }
    }
}
