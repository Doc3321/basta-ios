import EponaKit
import SwiftUI

/// The website's top bar on a phone (`.of-topbar`): the business's logo and name (tap to switch
/// business) on one side, "רענון" and the bell on the other, a line under them. The screens of
/// the stand layout carry it instead of the system's navigation bar.
private struct SiteTopBar: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    let refresh: @MainActor () async -> Void
    @State private var switching = false

    var body: some View {
        HStack(spacing: Space.s3) {
            Button { switching = true } label: {
                HStack(spacing: Space.s2) {
                    if let path = theme.logoPath {
                        RemoteImage(path: path, size: 28)
                    } else {
                        Image("BastaLogo").resizable().scaledToFit().frame(width: 28, height: 28)
                            .clipShape(.rect(cornerRadius: 7))
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: app.session.business?.name ?? "")
                        .font(.sansSemibold(17, relativeTo: .headline))
                        .lineLimit(1)
                    BrandIcon("chevron.down").font(.sans(13)).foregroundStyle(BrandColor.inkMuted)
                }
                .foregroundStyle(BrandColor.ink)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer(minLength: Space.s2)
            HStack(spacing: Space.s1) {
                RefreshPill(action: refresh)
                BellButton(round: true, plain: true)
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .background(BrandColor.surface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { BrandColor.line.frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(isPresented: $switching) { PortfolioSheet() }
    }
}

extension View {
    /// The site's top bar over a tab's first screen; its pushed screens keep the system's bar with
    /// the way back.
    func siteTopBar(refresh: @escaping @MainActor () async -> Void) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { SiteTopBar(refresh: refresh) }
            .toolbarVisibility(.hidden, for: .navigationBar)
    }
}
