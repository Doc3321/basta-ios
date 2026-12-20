import LocalAuthentication
import SwiftUI

/// Face ID / Touch ID (or the passcode) to come back into the app after it was in the background
/// for more than 30 seconds. On by default where the device has a passcode.
@MainActor
@Observable
final class AppLock {
    private(set) var locked = false
    private var backgroundedAt: Date?
    private static let key = "lock.enabled"
    static let grace: TimeInterval = 30

    private(set) var enabled: Bool = UserDefaults.standard.object(forKey: AppLock.key) as? Bool ?? AppLock.canLock

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.key)
    }

    static var canLock: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// "Face ID", "Touch ID" or "Optic ID" for the settings row.
    static var biometry: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    func didEnterBackground() {
        backgroundedAt = Date()
    }

    /// The App Store review account is never locked (`ReviewAccount`): reviewers can't pass
    /// Face ID on our behalf.
    var exempt = false

    func willEnterForeground() {
        guard enabled, !exempt, let since = backgroundedAt else { return }
        if Date().timeIntervalSince(since) > Self.grace { locked = true }
        backgroundedAt = nil
    }

    func unlock(reason: String) async {
        let context = LAContext()
        context.localizedFallbackTitle = nil
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) {
                locked = false
            }
        } catch {
            // Cancelled or failed: stay locked; the lock screen offers to try again.
        }
    }

    /// Signing out never needs the lock.
    func reset() {
        locked = false
        backgroundedAt = nil
    }
}
