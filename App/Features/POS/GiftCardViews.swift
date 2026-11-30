import EponaKit
import SwiftUI

/// "יש לי כרטיס מתנה" in the till's more options (the web's `GiftCardField`, `at="pos"`): the
/// code is checked (`POST /v1/pos/gift-cards/check`) and, when the card can be used, applied to
/// the sale being built; the sale then sends it as its instrument (never queued offline) and the
/// server takes the amount. Applied, it shows "•••• 1234 −₪X" with a remove button.
struct PosGiftCardField: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: PosModel
    @State private var check: GiftCardCheckModel?
    @State private var open = false

    var body: some View {
        if let gift = model.giftCard {
            HStack(spacing: Space.s3) {
                Image(systemName: "giftcard.fill")
                    .foregroundStyle(BrandColor.meadow)
                    .accessibilityHidden(true)
                Text("pos.gift.applied") + Text(verbatim: " ") + Text(verbatim: Bidi.ltr("•••• \(gift.last4)")).monospacedDigit()
                Spacer(minLength: Space.s2)
                Text(verbatim: fmt.signedMoney(-model.giftCoveredAgorot))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.gallopInk)
                Button {
                    model.giftCard = nil
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("pos.gift.remove"))
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .contain)
        } else if !open {
            Button {
                open = true
                if check == nil {
                    let pos = model
                    check = GiftCardCheckModel(api: app.api, token: { pos.activeWorkerToken })
                }
            } label: {
                Label("pos.gift.have", systemImage: "giftcard")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.glass)
            .disabled(model.cart.isEmpty)
        } else if let check {
            form(check)
        }
    }

    private func form(_ check: GiftCardCheckModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                TextField("pos.gift.code", text: Binding(
                    get: { check.code }, set: { check.code = GiftCardCode.format($0) }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .monospaced()
                    .textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.go)
                    .onSubmit { apply(check) }
                Button {
                    apply(check)
                } label: {
                    if check.busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("pos.gift.apply")
                    }
                }
                .buttonStyle(.glassProminent)
                .frame(minHeight: 44)
                .disabled(!check.canCheck)
            }
            if check.unusable {
                Label("pos.gift.unusable", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.ink)
            }
            if let problem = check.problem {
                ProblemBanner(error: problem)
            }
        }
    }

    private func apply(_ check: GiftCardCheckModel) {
        guard check.canCheck else { return }
        Task {
            if let gift = await check.check() {
                model.giftCard = gift
                open = false
                check.code = ""
            }
        }
    }
}
