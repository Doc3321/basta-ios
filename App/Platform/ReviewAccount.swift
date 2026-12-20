import EponaKit
import Foundation
import ObjectiveC

/// The App Store review account (test@gmail.com, owner of the review demo business). Apple's
/// reviewers read English and can't pass Face ID on our behalf, so while this account is signed
/// in the app runs in English whatever the device's language and never locks itself.
enum ReviewAccount {
    static let emails: Set<String> = ["test@gmail.com"]
    private static let key = "review.englishForced"

    static func matches(_ me: MeOut?) -> Bool {
        guard let email = me?.user.email else { return false }
        return emails.contains(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Whether the app is forced to English (kept across launches until another account signs in).
    static var englishForced: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Follows the signed-in account: the review account forces English now (strings looked up
    /// through the bundle) and on every later launch (`AppleLanguages`, the per-app language);
    /// any other account, or signing out, gives the device's language back.
    static func follow(_ me: MeOut?, signedOut: Bool) {
        let review = matches(me)
        if review {
            UserDefaults.standard.set(true, forKey: key)
            UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        } else if (me != nil || signedOut) && englishForced {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
        EnglishBundle.install(review || (me == nil && !signedOut && englishForced))
    }
}

/// `Bundle.main` answers string lookups from en.lproj while English is forced, so
/// `String(localized:)` and UIKit text follow at once, without a relaunch.
private final class EnglishBundle: Bundle, @unchecked Sendable {
    nonisolated(unsafe) static var english: Bundle?
    nonisolated(unsafe) private static var installed = false

    static func install(_ on: Bool) {
        if on, english == nil,
           let path = Bundle.main.path(forResource: "en", ofType: "lproj") {
            english = Bundle(path: path)
        } else if !on {
            english = nil
        }
        if on, !installed {
            object_setClass(Bundle.main, EnglishBundle.self)
            installed = true
        }
    }

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let english = Self.english {
            return english.localizedString(forKey: key, value: value, table: tableName)
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}
