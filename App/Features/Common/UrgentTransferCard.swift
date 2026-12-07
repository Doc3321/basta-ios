import EponaKit
import SwiftUI

/// The urgent alert with a transfer that answers it (`UrgentAlertOut.transfer`, computed by the
/// API when served; the web's `ops/UrgentTransfer.tsx`): the instruction in large type ("קח 3 זרים
/// מצומת כרכור והעבר למחנה 80"), each product's photo with its quantity, the reason from the
/// numbers, and both stands side by side with each product's count now. "בצע" sends the server's
/// batch body as is (idempotent); "פתח" opens the transfers screen; "ראיתי" / "להתראה הבאה" as on
/// the red alert. A critical alert keeps the danger head; a bell suggestion the meadow one.
struct UrgentTransferAlertCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let alert: UrgentAlertOut
    let tx: UrgentTransferOut
    let model: UrgentAlertsModel
    let inbox: InboxModel

    var body: some View {
        let deck = model.deck
        let head = alert.isCritical ? BrandColor.danger : BrandColor.meadow
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                Image(systemName: alert.isCritical ? "exclamationmark.triangle.fill" : "arrow.left.arrow.right")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(head)
                    .frame(width: 40, height: 40)
                    .background(BrandColor.surfaceRaised, in: .circle)
                    .accessibilityHidden(true)
                Text(alert.isCritical
                    ? LocalizedStringKey("alerts.urgent.kicker")
                    : LocalizedStringKey("alerts.urgent.transfer.kicker"))
                    .font(.headline.weight(.heavy))
                Spacer(minLength: 0)
                if deck.hasMore {
                    Text("alerts.urgent.count \(deck.position) \(deck.total)")
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(BrandColor.surfaceRaised)
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(head)

            VStack(alignment: .leading, spacing: Space.s3) {
                if alert.isCritical {
                    Text(verbatim: alert.title(fmt.locale))
                        .font(.body.weight(.bold))
                        .foregroundStyle(BrandColor.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                order
                // The reason once, folded: the instruction above is what to do.
                if !tx.reasonText(fmt.locale).isEmpty {
                    DisclosureGroup {
                        Text(verbatim: tx.reasonText(fmt.locale))
                            .font(.body)
                            .foregroundStyle(BrandColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(Space.s3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                            .padding(.top, Space.s1)
                    } label: {
                        Text("control.suggestion.why")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
                if let shekels = tx.extraShekels, shekels > 0 {
                    Label {
                        Text("alerts.urgent.transfer.earn \(fmt.money(shekels * 100))")
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(BrandColor.success)
                }
                Text("alerts.urgent.transfer.before")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.inkMuted)
                TransferStockTable(from: tx.fromName, to: tx.toName, urgent: UrgentTransferLogic.before(tx))
                if let problem = model.problem { ProblemBanner(error: problem) }
                actions
                if tx.canApprove == true {
                    Text("alerts.urgent.transfer.goHint")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(head, lineWidth: 2))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }

    /// The instruction and each product's photo with its quantity.
    private var order: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(verbatim: tx.headline(fmt.locale))
                .font(.title2.weight(.black))
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: Space.s3, alignment: .top)],
                      alignment: .center, spacing: Space.s3) {
                ForEach(tx.lines) { tile($0) }
            }
            Text(verbatim: UrgentTransferLogic.itemsLine(tx, locale: fmt.locale))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .frame(maxWidth: .infinity)
        }
        .padding(Space.s3)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
    }

    private func tile(_ line: UrgentTransferLineOut) -> some View {
        let name = line.name(fmt.locale)
        return VStack(spacing: Space.s1) {
            ProductThumb(name: name, path: line.photoUrl, size: 72)
                .overlay(alignment: .topTrailing) {
                    Text(verbatim: String(line.quantity))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.onMeadow)
                        .padding(.horizontal, Space.s2)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(BrandColor.meadow, in: .capsule)
                        .offset(x: 6, y: -6)
                }
            Text(verbatim: name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Space.s1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(line.quantity) \(name)"))
    }

    private var actions: some View {
        let busy = model.busy || model.sending
        return VStack(spacing: Space.s2) {
            if tx.canApprove == true {
                Button {
                    Task {
                        if await model.send(alert) {
                            await inbox.refreshUnread()
                            await refreshStands()
                        }
                    }
                } label: {
                    Group {
                        if model.sending {
                            ProgressView()
                        } else {
                            Label("alerts.urgent.transfer.go", systemImage: "checkmark.circle")
                        }
                    }
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
            }
            HStack(spacing: Space.s2) {
                Button {
                    app.open(webPath: "/ops/transfers")
                } label: {
                    Text("alerts.urgent.transfer.open")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glass)
                Button {
                    Task {
                        await model.dismiss(alert)
                        await inbox.refreshUnread()
                    }
                } label: {
                    Text("alerts.urgent.seen")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glass)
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
        }
        .disabled(busy)
    }

    private func refreshStands() async { await refreshStandScreens(app) }
}

/// After "בצע": "ההעברה בוצעה", each stand's count once it arrives with ↑/↓, the time and who
/// approved. Honest about the state: the transfer waits for the receiving employee to accept in
/// the station ("נשלחה לדוכן — ממתינה לאישור קבלה"); a manager may confirm it arrived ("אשר
/// הגעה", `POST /transfers/{id}/complete`).
struct UrgentTransferResultCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let result: UrgentTransferResult
    let model: UrgentAlertsModel

    var body: some View {
        let tx = result.tx
        let state = result.state
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(BrandColor.success)
                    .accessibilityHidden(true)
                Text("alerts.urgent.transfer.doneTitle")
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.closeResult()
                } label: {
                    Image(systemName: "xmark").frame(width: 48, height: 48)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("alerts.urgent.transfer.close"))
            }
            .padding(Space.s3)
            .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
            Label {
                switch state {
                case .arrived: Text("alerts.urgent.transfer.arrived")
                case .closed: Text("alerts.urgent.transfer.closedState")
                case .pending: Text("alerts.urgent.transfer.pending \(tx.toName)")
                }
            } icon: {
                Image(systemName: state == .arrived ? "shippingbox.fill" : "hourglass")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(state == .arrived ? BrandColor.success : BrandColor.ink)
            Text(state == .arrived
                ? LocalizedStringKey("alerts.urgent.transfer.afterArrived")
                : LocalizedStringKey("alerts.urgent.transfer.after"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.inkMuted)
            TransferStockTable(from: tx.fromName, to: tx.toName, urgent: UrgentTransferLogic.after(tx))
            Group {
                if let name = app.session.me?.user.name, !name.isEmpty {
                    Text("alerts.urgent.transfer.doneBy \(name) \(fmt.clock(result.at))")
                } else {
                    Text("alerts.urgent.transfer.doneAt \(fmt.clock(result.at))")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            if let problem = model.problem { ProblemBanner(error: problem) }
            if state == .pending, tx.canApprove == true {
                Button {
                    Task {
                        await model.confirmArrival()
                        await refreshStands()
                    }
                } label: {
                    Group {
                        if model.sending {
                            ProgressView()
                        } else {
                            Label("alerts.urgent.transfer.confirm", systemImage: "shippingbox")
                        }
                    }
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.sending)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .sensoryFeedback(.success, trigger: result.at)
        .accessibilityElement(children: .contain)
    }

    private func refreshStands() async { await refreshStandScreens(app) }
}

/// After "בצע" or "אשר הגעה" on the urgent card: the home (suggestions, pending transfers) and
/// the employees' stock follow at once, not on their next poll (the web's
/// `refreshAfterTransfer`).
@MainActor
private func refreshStandScreens(_ app: AppModel) async {
    guard let scope = app.scope else { return }
    await scope.control.load()
    await scope.employees.load()
}

/// The transfer card above the tabs never takes the whole screen: as tall as its content up to
/// `cap`, scrolling inside beyond that, so the screen under it stays usable.
struct CappedScroll<Content: View>: View {
    var cap: CGFloat = 460
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .padding(.vertical, Space.s2)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: min(max(height, 1), cap))
    }
}
