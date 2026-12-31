import EponaKit
import SwiftUI

/// The employee's receipt on "My station": "היום קיבלת 34 זרים" with each kind's photo and
/// quantity, and "קיבלתי את המלאי" while a manager's stock waits for confirmation (only the
/// newly added lines when the day was already confirmed). Below it, stock on its way from
/// another stand: "הגיע – קיבלתי" moves it, "לא הגיע" tells the manager.
struct StationReceiptCard: View {
    @Environment(\.fmt) private var fmt
    let model: StationReceiptModel
    /// After a transfer is accepted the station's own numbers change.
    let changed: () -> Void
    /// "לא הגיע" asks once: the goods may only be late.
    @State private var declining: StandTransferOut?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        if let r = model.receipt {
            VStack(alignment: .leading, spacing: Space.s3) {
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let notice = model.notice {
                    NoticeBanner(text: noticeText(notice))
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            model.notice = nil
                        }
                }
                ForEach(r.incoming) { t in incoming(t) }
                if r.total > 0 { receipt(r) }
            }
            .alert(Text("ws.receipt.declineTitle"), isPresented: Binding(get: { declining != nil }, set: { if !$0 { declining = nil } }),
                   presenting: declining) { t in
                Button("control.receipt.decline", role: .destructive) { Task { await model.decline(t) } }
                Button("ws.receipt.wait", role: .cancel) {}
            } message: { t in
                Text("ws.receipt.declineBody \(String(t.quantity)) \(t.product(locale: locale)) \(Place.name(.from, t.fromName, locale: locale))")
            }
        }
    }

    @ViewBuilder private func receipt(_ r: StationReceiptOut) -> some View {
        if r.awaitingConfirmation {
            let unit = r.unit(locale: locale)
            // Already confirmed once and more was added since: only the new lines wait.
            let addedLater = r.confirmedAt != nil
            VStack(alignment: .leading, spacing: Space.s4) {
                Group {
                    if addedLater { Text("control.receipt.added \(r.unconfirmedTotal) \(unit)") }
                    else { Text("control.receipt.title \(r.total) \(unit)") }
                }
                .font(.display(24, relativeTo: .title2)).foregroundStyle(BrandColor.ink)
                .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Space.s3, alignment: .top)], spacing: Space.s3) {
                    ForEach(addedLater ? r.unconfirmed : r.lines) { line in
                        VStack(spacing: Space.s1) {
                            ProductThumb(name: line.name(locale: locale), path: line.photoUrl, size: 64)
                            Text(verbatim: String(line.quantity)).font(.display(26, relativeTo: .title2)).monospacedDigit()
                                .foregroundStyle(BrandColor.ink)
                            Text(verbatim: line.name(locale: locale)).font(.sans(13, relativeTo: .footnote))
                                .foregroundStyle(BrandColor.ink)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                Button {
                    Task { await model.confirm() }
                } label: {
                    Label(addedLater ? LocalizedStringKey("control.receipt.confirmAdded") : LocalizedStringKey("control.receipt.confirm"),
                          icon: "checkmark.circle")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandPrimary)
                .disabled(model.busy)
            }
            .padding(Space.s4)
            .background(BrandColor.meadowSoft.opacity(0.4), in: .rect(cornerRadius: Radius.lg))
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.meadow.opacity(0.3), lineWidth: 1))
        } else if let at = r.confirmedAt {
            Label("control.receipt.confirmed \(fmt.clock(at))", icon: "checkmark.circle")
                .font(.sansSemibold(13, relativeTo: .footnote))
                .foregroundStyle(BrandColor.meadowStrong)
        }
    }

    private func incoming(_ t: StandTransferOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Label("control.receipt.incomingTitle", icon: "truck.box").font(.sansBold(16)).foregroundStyle(BrandColor.meadowStrong)
            HStack(spacing: Space.s3) {
                ProductThumb(name: t.product(locale: locale), path: t.photoUrl, size: 56)
                Text("control.receipt.incomingLine \(t.quantity) \(t.product(locale: locale)) \(Place.name(.from, t.fromName, locale: locale))")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.s2) {
                Button {
                    Task {
                        if await model.accept(t) { changed() }
                    }
                } label: {
                    Text("control.receipt.accept").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandPrimary)
                Button(role: .destructive) {
                    declining = t
                } label: {
                    Text("control.receipt.decline").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandSecondary)
            }
            .disabled(model.busy)
        }
        .padding(Space.s4)
        .background(BrandColor.meadowSoft.opacity(0.4), in: .rect(cornerRadius: Radius.lg))
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.meadow.opacity(0.3), lineWidth: 1))
    }

    private func noticeText(_ n: StationReceiptModel.Notice) -> LocalizedStringResource {
        switch n {
        case .confirmed: "control.receipt.thanks"
        case .accepted: "control.receipt.accepted"
        case .declined: "control.receipt.declinedToast"
        }
    }
}
