import EponaKit
import SwiftUI
import UIKit

// The employee's station: pre-orders to hand over today (the web's `StationPreorders.tsx`) and
// the till counted from a photo at the close (`CashCountPhoto.tsx`).

/// "הזמנות מראש לאיסוף היום": paid pre-orders at my stands, waiting first by pickup time, with
/// "נאסף" (once only, never a POS sale; the units leave my station as sold).
struct StationPreordersCard: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StationModel

    var body: some View {
        if !model.preorders.isEmpty {
            Card {
                HStack(spacing: Space.s2) {
                    AccentChip(symbol: "bag.fill", color: AccentHue.plum.color, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("preorders.station.title").font(.headline).foregroundStyle(BrandColor.ink)
                        Text("preorders.station.waiting \(model.preordersWaiting)")
                            .font(.footnote)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if model.collectedNotice {
                    NoticeBanner(text: "preorders.station.collectedToast")
                        .task {
                            try? await Task.sleep(for: NoticeTiming.dwell)
                            model.collectedNotice = false
                        }
                }
                ForEach(model.preordersToHand) { order in
                    row(order)
                    if order.id != model.preordersToHand.last?.id { Divider() }
                }
            }
        }
    }

    private func row(_ order: StationPreorderOut) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(verbatim: "#\(order.number)").font(.subheadline.weight(.bold)).monospacedDigit()
                    Text(verbatim: order.customerName).font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(BrandColor.ink)
                let window = ReachLogic.window(order.windowStart, order.windowEnd)
                if !window.isEmpty {
                    Label { Text(verbatim: window) } icon: { Image(systemName: "clock") }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                if let digits = order.phoneLast4, !digits.isEmpty {
                    Text("preorders.station.phoneEnds \(Bidi.ltr(digits))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(order.lines.indices, id: \.self) { i in
                    let line = order.lines[i]
                    Text(verbatim: "\(line.name): \(line.quantity)")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.ink)
                }
            }
            Spacer(minLength: Space.s2)
            if order.collected {
                Label("preorders.station.collected", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.success)
            } else {
                Button {
                    Task { await model.collect(order) }
                } label: {
                    HStack(spacing: Space.s1) {
                        if model.collecting == order.orderId { ProgressView().controlSize(.small) }
                        Text("preorders.station.collect")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 72, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.collecting != nil)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// "צלם את הקופה" in the close (optional): the notes and coins counted per denomination by the
/// server against the cash expected now; "השתמש בסכום" fills the cash field, still editable.
struct CashCountSection: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: CloseDayModel
    /// Puts the counted amount into the form's cash field.
    let use: (Int) -> Void
    @State private var camera = false
    @State private var used = false

    var body: some View {
        Section {
            if let data = model.cashPhoto, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: 180)
                    .clipShape(.rect(cornerRadius: Radius.md))
            }
            if model.countingCash {
                HStack(spacing: Space.s2) {
                    ProgressView().controlSize(.small)
                    Text("cashCount.working")
                }
                .foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.cashProblem {
                ProblemBanner(error: problem)
            }
            if let count = model.cashCount, !model.countingCash {
                if count.denominations.isEmpty {
                    Text("cashCount.none").foregroundStyle(BrandColor.inkMuted)
                } else {
                    result(count)
                }
            }
            Button {
                used = false
                camera = true
            } label: {
                Label(model.cashCount == nil ? LocalizedStringKey("cashCount.take") : LocalizedStringKey("cashCount.retake"),
                      systemImage: "camera")
            }
            .disabled(model.countingCash || !CameraCapture.hasCamera)
        } header: {
            Text("cashCount.title")
        } footer: {
            Text("cashCount.hint")
        }
        .fullScreenCover(isPresented: $camera) {
            CameraCapture { photo in
                camera = false
                guard let photo else { return }
                Task { await model.countCash(jpeg: photo.jpeg) }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func result(_ count: CashCountOut) -> some View {
        ForEach(count.denominations) { d in
            LabeledContent {
                Text(verbatim: Bidi.ltr("× \(d.count)")).monospacedDigit()
            } label: {
                Text(fmt.money(d.valueAgorot)).monospacedDigit()
            }
        }
        LabeledContent("cashCount.counted") {
            Text(fmt.money(count.totalAgorot, always: true)).font(.headline).monospacedDigit()
        }
        LabeledContent("cashCount.expected") {
            Text(fmt.money(count.expectedCashAgorot, always: true)).monospacedDigit()
        }
        HStack {
            switch CashCountRules.kind(count.differenceAgorot) {
            case .even:
                Label("cashCount.even", systemImage: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
            case .short:
                Label {
                    Text("cashCount.short \(fmt.money(-count.differenceAgorot, always: true))")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(BrandColor.danger)
            case .over:
                Label {
                    Text("cashCount.over \(fmt.money(count.differenceAgorot, always: true))")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(BrandColor.gallopInk)
            }
        }
        .font(.subheadline.weight(.semibold))
        if count.partial {
            Text("cashCount.partial").font(.footnote).foregroundStyle(BrandColor.warning)
        }
        if used {
            Text("cashCount.used").font(.footnote).foregroundStyle(BrandColor.inkMuted)
        } else {
            Button("cashCount.use", systemImage: "arrow.down.doc") {
                if let total = model.useCashCount() {
                    use(total)
                    used = true
                }
            }
        }
    }
}
