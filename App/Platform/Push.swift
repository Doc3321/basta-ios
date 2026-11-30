import EponaKit
import SwiftUI
import UIKit
import UserNotifications

/// APNs through `POST /v1/push/native-tokens` with `target: business_app`
/// (`app/modules/native/router.py`): the token is stored for the signed-in staff member in the
/// session's business, and `push_to` delivers every push the platform sends them (chain alerts,
/// supply requests, close gaps, flagged payment photos) with the platform's APNs key and this
/// app's bundle id as the topic (`BUSINESS_APP_APNS_*`, `native/push.py`). Switching business
/// registers the device there too; signing out removes it from the current one.
@MainActor
@Observable
final class PushRegistrar {
    private let api: APIClient
    private(set) var token: String?
    private(set) var authorized = false
    /// Never asked on this device: the one-time "turn on alerts" card may show (`PushPrimerCard`).
    private(set) var undecided = false
    private(set) var primerDismissed = UserDefaults.standard.bool(forKey: PushRegistrar.primerKey)
    private static let primerKey = "push.primer.dismissed.v1"

    /// The card shows once, to someone who was never asked, until they answer or close it.
    var primerDue: Bool { undecided && !primerDismissed }

    func dismissPrimer() {
        primerDismissed = true
        UserDefaults.standard.set(true, forKey: Self.primerKey)
    }

    init(api: APIClient) { self.api = api }

    /// After sign-in or a business switch: registers again only when the person already allowed
    /// notifications (the permission prompt itself only ever follows a tap).
    func refreshIfAuthorized() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        undecided = settings.authorizationStatus == .notDetermined
        if authorized { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Asks for permission (from a tap: Settings → Notifications, or the till's alert card) and
    /// registers.
    func registerIfAllowed() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        authorized = granted
        undecided = false
        dismissPrimer()
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Called by the app delegate with the device token.
    func didRegister(_ deviceToken: Data) async {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        _ = try? await api.send(API.registerNativePushToken(NativeTokenIn(token: hex)))
    }

    func unregister() async {
        guard let token else { return }
        _ = try? await api.send(API.removeNativePushToken(NativeTokenRemoveIn(token: token)))
        self.token = nil
    }
}

/// Hands a tapped push's link (`url`, the office path the API put in the payload) to the app.
/// A tap that launches the app arrives before the model is ready: it waits here until
/// `attach` is called.
@MainActor
final class PushRouter {
    static let shared = PushRouter()
    private var handler: (@MainActor (String?) -> Void)?
    private var waiting: String??

    func attach(_ handler: @escaping @MainActor (String?) -> Void) {
        self.handler = handler
        if let url = waiting {
            waiting = nil
            handler(url)
        }
    }

    func open(_ url: String?) {
        if let handler { handler(url) } else { waiting = .some(url) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set by the app once the model exists.
    @MainActor var onToken: ((Data) -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        onToken?(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {}

    /// Show pushes while the app is open (an alert at a stand matters now).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tapped push opens its screen: the payload's `url` (top-level APNs key, `native/push.py`)
    /// mapped by `DeepLink.route(forWebPath:)` (the async form of
    /// `userNotificationCenter(_:didReceive:withCompletionHandler:)`).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let url = response.notification.request.content.userInfo["url"] as? String
        await MainActor.run { PushRouter.shared.open(url) }
    }
}
