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

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        if let r = model.receipt {
            VStack(alignment: .leading, spacing: Space.s3) {
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let notice = model.notice {
                    NoticeBanner(text: noticeText(notice))
                        .task(id: notice) {
                            try? await Task.sleep(for: NoticeTiming.dwell)
                            model.notice = nil
                        }
                }
                if r.total > 0 { receipt(r) }
                ForEach(r.incoming) { t in incoming(t) }
            }
        }
    }

    private func receipt(_ r: StationReceiptOut) -> some View {
        let unit = r.unit(locale: locale)
        // Already confirmed once and more was added since: only the new lines wait.
        let addedLater = r.confirmedAt != nil && r.awaitingConfirmation
        let lines = addedLater ? r.unconfirmed : r.lines
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "shippingbox.fill").foregroundStyle(BrandColor.meadow)
                if addedLater {
                    Text("control.receipt.added \(r.unconfirmedTotal) \(unit)").font(.headline)
                } else {
                    Text("control.receipt.title \(r.total) \(unit)").font(.headline)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s3) {
                    ForEach(lines) { line in
                        VStack(spacing: Space.s1) {
                            ProductThumb(name: line.name(locale: locale), path: line.photoUrl, size: 64)
                                .overlay(alignment: .topTrailing) {
                                    Text(String(line.quantity))
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(BrandColor.meadow, in: .capsule)
                                        .foregroundStyle(BrandColor.onMeadow)
                                        .offset(x: 6, y: -6)
                                }
                            Text(line.name(locale: locale))
                                .font(.caption)
                                .foregroundStyle(BrandColor.ink)
                                .lineLimit(1)
                                .frame(maxWidth: 76)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, Space.s2)
                .padding(.horizontal, Space.s1)
            }
            if r.awaitingConfirmation {
                Button {
                    Task { await model.confirm() }
                } label: {
                    Label(addedLater ? LocalizedStringKey("control.receipt.confirmAdded") : LocalizedStringKey("control.receipt.confirm"),
                          systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.busy)
            } else if let at = r.confirmedAt {
                Label("control.receipt.confirmed \(fmt.clock(at))", systemImage: "checkmark.seal")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.success)
            }
        }
        .padding(Space.s4)
        .background(r.awaitingConfirmation ? BrandColor.meadowSoft : BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    private func incoming(_ t: StandTransferOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("control.receipt.incomingTitle").font(.headline)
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
                    Text("control.receipt.accept").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
                Button(role: .destructive) {
                    Task { await model.decline(t) }
                } label: {
                    Text("control.receipt.decline").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
            }
            .disabled(model.busy)
        }
        .padding(Space.s4)
        .background(BrandColor.hay, in: .rect(cornerRadius: Radius.lg))
    }

    private func noticeText(_ n: StationReceiptModel.Notice) -> LocalizedStringResource {
        switch n {
        case .confirmed: "control.receipt.thanks"
        case .accepted: "control.receipt.accepted"
        case .declined: "control.receipt.declinedToast"
        }
    }
}
