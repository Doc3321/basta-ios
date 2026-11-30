import SafariServices
import SwiftUI
import UIKit

/// A web page shown inside the app (the system's Safari view), for flows that live on the web:
/// opening a new business, resetting a password. The person stays in the app and closes it with
/// Done.
struct SafariSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// A URL that can drive `.sheet(item:)`.
struct WebPage: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Every web link the app opens (`openURL` with http/https) stays inside the app: the Safari view
/// is presented over whatever is on screen, sheets included. Other schemes (tel:, settings,
/// otpauth:) go to the system as before.
enum InAppBrowser {
    static var action: OpenURLAction {
        OpenURLAction { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
                return .systemAction
            }
            let opened = MainActor.assumeIsolated { open(url) }
            return opened ? .handled : .systemAction
        }
    }

    @MainActor
    static func open(_ url: URL) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController else { return false }
        while let presented = top.presentedViewController { top = presented }
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        top.present(controller, animated: true)
        return true
    }
}
