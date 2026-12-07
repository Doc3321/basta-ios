import EponaKit
import SwiftUI

// The business's presence in Settings (the web's `/settings/branding`, `/settings/whatsapp` and
// `/app-builder`): who sees what follows the API's permissions (`settings:manage` for branding
// and WhatsApp; the app builder for every office member, changes by the owner only).

/// The section in Settings; empty for people who can't open any of it.
struct PresenceSettingsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let access = PresenceAccess(app.session.capabilities)
        if access.any {
            Section {
                if access.branding {
                    NavigationLink {
                        BrandingScreen()
                    } label: {
                        Label("settings.branding.title", systemImage: "paintpalette")
                    }
                }
                if access.whatsapp {
                    NavigationLink {
                        WhatsAppSettingsScreen()
                    } label: {
                        Label("settings.whatsapp.title", systemImage: "message.badge")
                    }
                }
                if access.appBuilder {
                    NavigationLink {
                        AppBuilderScreen()
                    } label: {
                        Label("settings.appBuilder.title", systemImage: "square.grid.2x2")
                    }
                }
            } header: {
                Text("settings.presence.header")
            } footer: {
                Text("settings.presence.footer")
            }
        }
    }
}

/// Who opens which presence screen (the API checks every call too).
struct PresenceAccess {
    let branding: Bool
    let whatsapp: Bool
    let appBuilder: Bool

    init(_ caps: Capabilities) {
        let manage = !caps.employee && (caps.isOwner || caps.permissions.contains("settings:manage"))
        branding = manage
        whatsapp = manage
        appBuilder = !caps.employee
    }

    var any: Bool { branding || whatsapp || appBuilder }

    func allows(_ screen: BusinessPresenceScreen) -> Bool {
        switch screen {
        case .branding: branding
        case .whatsapp: whatsapp
        case .appBuilder: appBuilder
        }
    }
}

/// A push or bell link to a presence screen (`DeepLink.presence`).
struct PresenceDestination: View {
    @Environment(AppModel.self) private var app
    let screen: BusinessPresenceScreen

    var body: some View {
        if PresenceAccess(app.session.capabilities).allows(screen) {
            switch screen {
            case .branding: BrandingScreen()
            case .whatsapp: WhatsAppSettingsScreen()
            case .appBuilder: AppBuilderScreen()
            }
        } else {
            EmptyState(title: "settings.presence.noAccessTitle", message: "settings.presence.noAccessBody", symbol: "lock")
        }
    }
}

/// A short-lived success line at the top of a settings form.
struct PresenceNotice: View {
    let text: Text
    let clear: () -> Void

    var body: some View {
        NoticeBannerText(text: text)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .task {
                try? await Task.sleep(for: NoticeTiming.dwell)
                clear()
            }
    }
}
