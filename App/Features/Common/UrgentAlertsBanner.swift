import EponaKit
import SwiftUI

/// The big red alert above every office tab (`GET /v1/ops/notifications/urgent`, the web's
/// `ops/UrgentAlerts.tsx`): an unread top-priority alert in the danger colour with a siren, "1
/// מתוך N", the title in very large type, the reason, the stand and time, the products involved
/// with big photos and what's left, and big buttons: "לטפל עכשיו" (marks it read and opens where
/// it's handled through `DeepLink`), "ראיתי" (marks it read), "להתראה הבאה". The phone gives one
/// error haptic for each new alert. Polling lives on `MainTabView` (every 30 s while active).
/// An alert the API attached a live transfer to shows as `UrgentTransferAlertCard` ("בצע" / "פתח",
/// then the result).
struct UrgentAlertsBanner: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: UrgentAlertsModel
    let inbox: InboxModel

    var body: some View {
        Group {
            if let result = model.result {
                // After "בצע" on a transfer card: the result until it's closed.
                CappedScroll {
                    UrgentTransferResultCard(result: result, model: model)
                }
                .padding(.horizontal, Space.s4)
                .transition(.opacity)
            } else if let alert = model.current {
                Group {
                    if let tx = alert.transfer {
                        CappedScroll {
                            UrgentTransferAlertCard(alert: alert, tx: tx, model: model, inbox: inbox)
                        }
                    } else {
                        card(alert)
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.top, Space.s2)
                .padding(.bottom, Space.s2)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.current?.id)
        .animation(.snappy, value: model.result)
        .sensoryFeedback(.error, trigger: model.deck.arrivals)
        .onChange(of: model.deck.arrivals) { _, _ in
            // The web's role="alert": VoiceOver reads a new alert out.
            if let alert = model.current {
                AccessibilityNotification.Announcement(alert.title(fmt.locale)).post()
            }
        }
    }

    private func card(_ alert: UrgentAlertOut) -> some View {
        let deck = model.deck
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                Image(systemName: "light.beacon.max.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(BrandColor.danger)
                    .frame(width: 52, height: 52)
                    .background(BrandColor.surfaceRaised, in: .circle)
                    .symbolEffect(.bounce, value: deck.arrivals)
                    .accessibilityHidden(true)
                Text("alerts.urgent.kicker")
                    .font(.headline.weight(.heavy))
                Spacer(minLength: 0)
                if deck.hasMore {
                    Text("alerts.urgent.count \(deck.position) \(deck.total)")
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                }
            }
            Text(verbatim: alert.title(fmt.locale))
                .font(.title.weight(.black))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let body = alert.body(fmt.locale), !body.isEmpty {
                Text(verbatim: body)
                    .font(.title3.weight(.semibold))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.s3) {
                if let branch = alert.branch {
                    Label { Text(verbatim: branch) } icon: { Image(systemName: "mappin.and.ellipse") }
                }
                Text(verbatim: fmt.clock(alert.createdAt))
                    .monospacedDigit()
            }
            .font(.body.weight(.semibold))
            if !alert.products.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s3) {
                        ForEach(alert.products) { product in
                            productTile(product)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // "ראיתי" refused (offline, signed out): said here, never a button that does nothing.
            if let problem = model.problem { ProblemBanner(error: problem) }
            actions(alert)
        }
        .foregroundStyle(BrandColor.surfaceRaised)
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.danger, in: .rect(cornerRadius: Radius.lg))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }

    private func productTile(_ product: UrgentProductOut) -> some View {
        let name = product.name(fmt.locale)
        return VStack(spacing: Space.s2) {
            ProductThumb(name: name, path: product.photoUrl, size: 96)
            Text(verbatim: name)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(BrandColor.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Group {
                if let left = product.left {
                    Text("alerts.urgent.left \(left) \(product.supplied ?? left)")
                } else {
                    Text(verbatim: fmt.money(product.priceAgorot))
                }
            }
            .font(.subheadline.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(BrandColor.danger)
        }
        .frame(width: 120)
        .padding(Space.s2)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }

    private func actions(_ alert: UrgentAlertOut) -> some View {
        HStack(spacing: Space.s2) {
            if alert.url != nil {
                Button {
                    Task { await handle(alert) }
                } label: {
                    Group {
                        if model.busy { ProgressView().tint(BrandColor.danger) } else { Text("alerts.urgent.handle") }
                    }
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(BrandColor.danger)
                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                }
                .buttonStyle(.plain)
            }
            Button {
                Task { await seen(alert) }
            } label: {
                Text("alerts.urgent.seen")
                    .font(.headline.weight(.bold))
                    .frame(minHeight: 52)
                    .padding(.horizontal, Space.s4)
                    .frame(maxWidth: alert.url == nil ? .infinity : nil)
                    .overlay(RoundedRectangle(cornerRadius: Radius.md).stroke(BrandColor.surfaceRaised, lineWidth: 2))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if model.deck.hasMore {
                Button {
                    model.next()
                } label: {
                    Text("alerts.urgent.next")
                        .font(.body.weight(.semibold))
                        .underline()
                        .frame(minHeight: 52)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(model.busy)
    }

    /// Marks it read, then opens where it's handled (`DeepLink`, like a tapped push).
    private func handle(_ alert: UrgentAlertOut) async {
        await model.dismiss(alert)
        await inbox.refreshUnread()
        app.open(webPath: alert.url)
    }

    private func seen(_ alert: UrgentAlertOut) async {
        await model.dismiss(alert)
        await inbox.refreshUnread()
    }
}
