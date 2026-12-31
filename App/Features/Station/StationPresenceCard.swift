import EponaKit
import SwiftUI
import UIKit

/// Stand presence on the employee's home: the consent card first (what is shared, what never
/// is, the radius and the break allowance, pause any time), then the status line ("בדוכן ✓" /
/// "מחוץ לדוכן" / "מיקום כבוי") with the permission step that is still missing and the pause /
/// resume button. Nothing shows when the business doesn't use presence.
struct StationPresenceCard: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: StationPresenceModel
    let shiftOpen: Bool

    private var tracker: PresenceTracker { app.presenceTracker }

    var body: some View {
        if model.showsConsent, let p = model.presence {
            consent(p)
        } else if model.available, let p = model.presence, p.enabled, !p.consentNeeded {
            status(p)
        }
    }

    // MARK: consent

    private func consent(_ p: StationPresenceOut) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.s3) {
                Label("presence.consent.title", systemImage: "location.circle")
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                bullet(Text("presence.consent.only"), symbol: "storefront")
                bullet(Text("presence.consent.never"), symbol: "eye.slash")
                bullet(Text("presence.consent.radius \(p.radiusM) \(p.graceMin)"), symbol: "circle.dashed")
                bullet(Text("presence.consent.pause"), symbol: "pause.circle")
                if let problem = model.problem { ProblemBanner(error: problem) }
                HStack(spacing: Space.s2) {
                    Button {
                        Task { await grant() }
                    } label: {
                        Text("presence.consent.agree").frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandPrimary)
                    Button {
                        model.consentDismissed = true
                    } label: {
                        Text("presence.consent.notNow").frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandSecondary)
                }
                .disabled(model.busy)
            }
        }
    }

    private func bullet(_ text: Text, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Image(systemName: symbol)
                .foregroundStyle(BrandColor.meadow)
                .frame(width: 22)
                .accessibilityHidden(true)
            text
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: after consent

    private func status(_ p: StationPresenceOut) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    PresenceStatusLine(line: model.line ?? .off)
                    Spacer(minLength: Space.s2)
                    if p.state == .paused {
                        Button("presence.resume") { Task { await grant() } }
                            .buttonStyle(.brandPrimary)
                            .controlSize(.small)
                            .disabled(model.busy)
                    } else {
                        Button("presence.pause") { Task { await pause() } }
                            .buttonStyle(.brandSecondary)
                            .controlSize(.small)
                            .disabled(model.busy)
                    }
                }
                if p.state != .paused {
                    permissionStep
                    if !shiftOpen {
                        Text("presence.noShift").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                } else {
                    Text("presence.pausedBody").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if let problem = model.problem { ProblemBanner(error: problem) }
            }
        }
    }

    /// The permission step still missing: allow → "Always" (screen off) → done.
    @ViewBuilder
    private var permissionStep: some View {
        switch model.permission {
        case .notDetermined:
            Text("presence.allowBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            Button("presence.allow") { tracker.requestWhenInUse() }
                .buttonStyle(.brandPrimary)
                .controlSize(.small)
        case .whenInUse:
            Text("presence.always.body").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("presence.always.button") { tracker.requestAlways() }
                .buttonStyle(.brandSecondary)
                .controlSize(.small)
        case .denied:
            Text("presence.denied").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            Button("presence.openSettings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.brandSecondary)
            .controlSize(.small)
        case .always:
            Text("presence.always.on").font(.footnote).foregroundStyle(BrandColor.inkMuted)
        }
    }

    // MARK: actions

    private func grant() async {
        guard await model.setConsent(true) else { return }
        // The permission prompt follows this tap.
        if tracker.permission == .notDetermined { tracker.requestWhenInUse() }
        tracker.sync(shiftOpen: shiftOpen)
    }

    private func pause() async {
        guard await model.setConsent(false) else { return }
        tracker.stop()
    }
}

/// "בדוכן ✓" / "מחוץ לדוכן" / "מיקום כבוי" / "בודק מיקום…".
struct PresenceStatusLine: View {
    let line: PresenceLine

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }

    private var title: LocalizedStringResource {
        switch line {
        case .atStand: "presence.line.atStand"
        case .outside: "presence.line.outside"
        case .checking: "presence.line.checking"
        case .off: "presence.line.off"
        }
    }

    private var symbol: String {
        switch line {
        case .atStand: "mappin.circle.fill"
        case .outside: "figure.walk"
        case .checking: "location"
        case .off: "location.slash"
        }
    }

    private var color: Color {
        switch line {
        case .atStand: BrandColor.meadow
        case .outside: BrandColor.gallopInk
        case .checking, .off: BrandColor.inkMuted
        }
    }
}
