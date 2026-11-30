import EponaKit
import SwiftUI

/// "להפעיל התראות?": shown once, a moment after the tabs open, to someone this device never
/// asked. The system's permission prompt only follows the tap on "הפעלה" (Settings keeps the
/// same button for later).
struct PushPrimerCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top, spacing: Space.s3) {
                Image(systemName: "bell.badge.fill")
                    .font(.title2)
                    .foregroundStyle(app.theme.accent)
                    .symbolEffect(.wiggle, options: .nonRepeating)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("notifications.primer.title")
                        .font(.headline)
                        .foregroundStyle(BrandColor.ink)
                    Text("notifications.primer.body")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    Button {
                        app.push.dismissPrimer()
                    } label: {
                        Text("notifications.primer.later").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("pushPrimer.later")
                    Button {
                        Task { await app.push.registerIfAllowed() }
                    } label: {
                        Text("notifications.primer.enable").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("pushPrimer.enable")
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: 440)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, sizeClass == .compact ? 76 : Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
    }
}
