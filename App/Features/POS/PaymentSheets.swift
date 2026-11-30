import CoreImage.CIFilterBuiltins
import EponaKit
import SwiftUI

// The till's payment extras: the photo step for the methods the business requires, the proof
// badge, Pay by QR with the live paid state, and the discount sheet with its reason.

/// One location reading for a payment photo (only when the business turned GPS on and the
/// worker switched it on for this photo).
typealias ProofFix = (lat: Double, lng: Double, accuracy: Double)

/// Camera first: choosing Bit / PayBox (or cash above the threshold) opens the camera on the
/// customer's confirmation screen **before** the sale is recorded, like the web's `ProofStep`.
/// Preview, retake, the optional location switch (one fix for this photo), then "send": the
/// sale is recorded and the photo goes up for it (both queue offline, encrypted, and travel
/// together by the sale's `client_uuid`). Closing the sheet records nothing.
struct ProofStepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let method: PayMethod
    let totalAgorot: Int
    let proofs: PaymentProofModel
    /// Records the sale and attaches the photo; nil when the till refused the sale.
    let record: @MainActor (CapturedPhoto, ProofFix?) async -> Receipt?
    let done: @MainActor (Receipt) -> Void
    @State private var photo: CapturedPhoto?
    @State private var camera = false
    @State private var gallery = false
    @State private var withLocation = false
    @State private var sending = false
    @State private var location = LocationOnce()

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.s4) {
                VStack(spacing: Space.s1) {
                    PaymentMark(method: method.rawValue)
                    Text("proof.title \(String(localized: PayCopy.name(method)))")
                        .font(.title3.weight(.semibold))
                    Text(fmt.money(totalAgorot, always: true))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("proof.required")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, Space.s2)

                ZStack {
                    RoundedRectangle(cornerRadius: 28).fill(BrandColor.surfaceSunken)
                    if let photo, let image = UIImage(data: photo.jpeg) {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 28))
                    } else {
                        Button { camera = true } label: {
                            VStack(spacing: Space.s3) {
                                Image(systemName: "camera.fill").font(.system(size: 48))
                                Text("proof.takePhoto").font(.headline)
                                Text(method == .cash ? LocalizedStringKey("proof.cashHint") : LocalizedStringKey("proof.screenHint"))
                                    .font(.footnote)
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                            .padding(Space.s6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .disabled(!CameraCapture.hasCamera)
                    }
                }
                .frame(maxHeight: .infinity)

                if proofs.rules?.gpsEnabled == true {
                    Toggle(isOn: $withLocation) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("proof.location")
                            Text("proof.locationHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }

                GlassEffectContainer(spacing: Space.s3) {
                    HStack(spacing: Space.s3) {
                        if photo != nil {
                            Button { camera = true } label: {
                                Label("proof.retake", systemImage: "arrow.triangle.2.circlepath.camera").frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.glass)
                        } else if proofs.rules?.galleryAllowed == true || !CameraCapture.hasCamera {
                            Button { gallery = true } label: {
                                Label("proof.gallery", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.glass)
                        }
                        Button(action: send) {
                            HStack {
                                if sending { ProgressView() }
                                Label("proof.sendSale", systemImage: "checkmark.circle.fill")
                            }
                            .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(photo == nil || sending)
                    }
                }
            }
            .padding(Space.s4)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                        .disabled(sending)
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    if let captured { photo = captured }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $gallery) {
                CameraCapture(source: .photoLibrary) { captured in
                    gallery = false
                    if let captured { photo = captured }
                }
            }
            .onAppear { if photo == nil && CameraCapture.hasCamera { camera = true } }
        }
        .interactiveDismissDisabled(sending || photo != nil)
    }

    private func send() {
        guard let photo else { return }
        sending = true
        Task {
            var fix: ProofFix?
            if withLocation, let loc = await location.fix() {
                fix = (loc.coordinate.latitude, loc.coordinate.longitude, max(loc.horizontalAccuracy, 0))
            }
            let receipt = await record(photo, fix)
            sending = false
            dismiss()
            if let receipt { done(receipt) }
        }
    }
}

/// The photo's check on the receipt, resolving live: ✅ הסכום תואם ✅ לא זוהתה כפילות
/// ✅ העסקה אושרה (`ProofChecks`, the web's `proofChecks`). Flagged: "העסקה לא נסגרה. נשלחה
/// התראה למנהל." (held until a manager approves it). Offline: everything waits, encrypted.
struct ProofResultView: View {
    let saleUUID: String
    let proofs: PaymentProofModel

    var body: some View {
        let badge = proofs.badges[saleUUID]
        let checks = proofs.checks(saleUUID)
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                if let badge { ProofBadgeView(badge: badge) }
                Spacer()
            }
            ProofCheckRow(state: checks.amount, ok: "proof.check.amount", fail: "proof.check.amountFail")
            ProofCheckRow(state: checks.duplicate, ok: "proof.check.duplicate", fail: "proof.check.duplicateFail")
            ProofCheckRow(state: checks.approved, ok: "proof.check.approved", fail: "proof.check.approvedFail")
            switch badge {
            case .some(.flagged):
                Text("proof.heldBody")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.danger)
            case .review:
                Text("proof.reviewBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            case .some(.queued):
                Text("proof.queuedBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            default:
                EmptyView()
            }
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/// One check: spinning while it runs, ✓ passed, ✕ failed, or waiting for a manager.
struct ProofCheckRow: View {
    let state: CheckState
    let ok: LocalizedStringKey
    let fail: LocalizedStringKey

    var body: some View {
        HStack(spacing: Space.s2) {
            switch state {
            case .pending:
                ProgressView().controlSize(.small).frame(width: 22)
            case .ok:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(BrandColor.success).frame(width: 22)
            case .fail:
                Image(systemName: "xmark.circle.fill").foregroundStyle(BrandColor.danger).frame(width: 22)
            case .review:
                Image(systemName: "clock").foregroundStyle(BrandColor.warning).frame(width: 22)
            }
            Text(state == .fail ? fail : ok)
                .font(.subheadline.weight(state == .ok ? .semibold : .regular))
                .foregroundStyle(BrandColor.ink)
            if state == .pending {
                Text("proof.check.pending").font(.caption).foregroundStyle(BrandColor.inkMuted)
            } else if state == .review {
                Text("proof.check.review").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The proof's state on a receipt or in a list: queued, checking, verified, needs review,
/// flagged, refused.
struct ProofBadgeView: View {
    let badge: ProofBadge

    var body: some View {
        switch badge {
        case .queued: GlassChip(text: Text("proof.queued"), symbol: "icloud.and.arrow.up", tint: BrandColor.warning.opacity(0.25))
        case .checking: GlassChip(text: Text("proof.checking"), symbol: "hourglass")
        case .verified: GlassChip(text: Text("proof.verified"), symbol: "checkmark.seal.fill", tint: BrandColor.success.opacity(0.25))
        case .review: GlassChip(text: Text("proof.review"), symbol: "eye", tint: BrandColor.hay)
        case .flagged: GlassChip(text: Text("proof.flagged"), symbol: "exclamationmark.triangle.fill", tint: BrandColor.danger.opacity(0.25))
        case .refused: GlassChip(text: Text("proof.refused"), symbol: "xmark.octagon", tint: BrandColor.danger.opacity(0.25))
        }
    }
}

/// Pay by QR: the amount is locked on the server; the customer scans and pays on their own
/// phone (Bit, PayBox, Apple Pay, a card); "paid ✓" when the PSP confirms (polled every 2 s).
struct QrPaySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pos: PosModel
    let paid: (Receipt) -> Void
    @State private var model: QrCheckoutModel?

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.s4) {
                if let m = model {
                    content(m)
                } else {
                    ProgressView()
                }
            }
            .padding(Space.s6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Backdrop())
            .navigationTitle(Text("gateway.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") {
                        Task {
                            await model?.cancel()
                            dismiss()
                        }
                    }
                }
            }
        }
        .task {
            let m = QrCheckoutModel(api: app.api)
            model = m
            await m.start(items: pos.cart.qrItems(locale: .current), branch: pos.branchID, shift: pos.shiftUUID)
            await m.watch()
            if let checkout = m.checkout, m.paid {
                let receipt = pos.completeQrSale(checkout)
                try? await Task.sleep(for: .seconds(1.2))
                paid(receipt)
            }
        }
        .sensoryFeedback(.success, trigger: model?.paid == true)
    }

    @ViewBuilder
    private func content(_ m: QrCheckoutModel) -> some View {
        if let problem = m.problem { ProblemBanner(error: problem) }
        if let checkout = m.checkout {
            Text(fmt.money(checkout.amountAgorot, always: true))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
            switch checkout.status {
            case .paid:
                VStack(spacing: Space.s3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 120))
                        .foregroundStyle(BrandColor.success)
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : 1)
                    Text("gateway.paid").font(.title.weight(.bold))
                    if let method = checkout.method.flatMap(PayMethod.init(rawValue:)) {
                        PaymentMark(method: method.rawValue, compact: true)
                    }
                }
                .transition(.scale.combined(with: .opacity))
            case .pending:
                if let image = QRCode.image(checkout.payUrl, scale: 10) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(Space.s4)
                        .background(Color.white, in: .rect(cornerRadius: 24))
                        .frame(maxWidth: 300)
                        .accessibilityLabel(Text("gateway.qrLabel"))
                }
                HStack(spacing: Space.s2) {
                    ProgressView()
                    Text("gateway.waiting")
                }
                .foregroundStyle(BrandColor.inkMuted)
                Text("gateway.expires \(fmt.clock(checkout.expiresAt))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                if checkout.demo { Text("gateway.demo").font(.caption).foregroundStyle(BrandColor.gallopInk) }
            case .expired, .cancelled, .unknown:
                Label(checkout.status == .expired ? LocalizedStringKey("gateway.expired") : LocalizedStringKey("gateway.cancelled"), systemImage: "xmark.circle")
                    .font(.title3)
                    .foregroundStyle(BrandColor.danger)
            }
        } else if m.busy {
            ProgressView()
        }
    }
}

/// A discount on one cart line: by percent or amount, the reason from the business's list
/// (a note when the reason asks for one), and this seller's maximum shown and enforced.
struct DiscountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: PosModel
    let lineID: String
    /// Percent, shekels off, or "sell it for ₪X" (the line's final price).
    enum Mode: Hashable { case percent, amount, final }
    @State private var mode: Mode = .percent
    @State private var input = ""
    @State private var reason: String?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                if let line = model.cart.lines.first(where: { $0.id == lineID }) {
                    let discount = self.amount(line)
                    let pct = DiscountRules.line(listPrice: DiscountRules.listPrice(line.item), unitPrice: line.unitAgorot,
                                                 quantity: line.quantity, extra: discount).pctBps
                    let issue = DiscountRules.issue(amount: discount, pctBps: pct, reason: model.reason(reason), note: note,
                                                    maxPct: model.maxDiscountPct)
                    Section {
                        LabeledContent(line.item.name(locale: AppLocale.current.rawValue)) {
                            Text(fmt.money(line.grossAgorot, always: true)).monospacedDigit()
                        }
                        Picker("discount.by", selection: $mode) {
                            Text("discount.percent").tag(Mode.percent)
                            Text("discount.amount").tag(Mode.amount)
                            Text("discount.final").tag(Mode.final)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _, _ in input = "" }
                        TextField(fieldLabel, text: $input)
                            .keyboardType(.decimalPad)
                            .environment(\.layoutDirection, .leftToRight)
                        LabeledContent("discount.newPrice") {
                            Text(fmt.money(line.grossAgorot - discount, always: true)).bold().monospacedDigit()
                        }
                    } footer: {
                        HStack {
                            Text("discount.max \(model.maxDiscountPct)")
                            Spacer()
                            Text(Bidi.ltr(String(format: "%.1f%%", Double(pct) / 100)))
                                .foregroundStyle(issue == .overLimit(maxPct: model.maxDiscountPct) ? BrandColor.danger : BrandColor.inkMuted)
                        }
                    }
                    Section("discount.reason") {
                        ForEach(model.discountReasons?.reasons ?? []) { r in
                            Button {
                                reason = r.key
                            } label: {
                                HStack {
                                    Text(r.label(locale: AppLocale.current.rawValue)).foregroundStyle(BrandColor.ink)
                                    Spacer()
                                    if reason == r.key { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                        }
                        if model.reason(reason)?.noteRequired == true {
                            TextField("discount.note", text: $note, axis: .vertical)
                        }
                    }
                    if model.worker != nil {
                        Section { Text("discount.pinWorker").font(.footnote).foregroundStyle(BrandColor.inkMuted) }
                    }
                    if let issue, discount > 0 {
                        Section {
                            Label(issueText(issue), systemImage: "exclamationmark.triangle.fill").foregroundStyle(BrandColor.danger)
                        }
                    }
                    Section {
                        Button {
                            model.cart.setDiscount(lineID, agorot: discount, reason: reason, note: note)
                            dismiss()
                        } label: {
                            Text("discount.apply").frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(discount <= 0 || issue != nil)
                        .listRowBackground(Color.clear)
                        if line.discountAgorot > 0 {
                            Button("discount.remove", role: .destructive) {
                                model.cart.setDiscount(lineID, agorot: 0, reason: nil, note: nil)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("pos.discount"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .task {
                if model.discountReasons == nil { await model.loadDiscountReasons() }
                if let line = model.cart.lines.first(where: { $0.id == lineID }), line.discountAgorot > 0 {
                    mode = .amount
                    input = String(format: "%.2f", Double(line.discountAgorot) / 100)
                    reason = line.discountReason
                    note = line.discountNote ?? ""
                }
            }
        }
        .presentationDetents([.large])
    }

    private var fieldLabel: LocalizedStringKey {
        switch mode {
        case .percent: "discount.percentField"
        case .amount: "discount.amountField"
        case .final: "discount.finalField"
        }
    }

    private func amount(_ line: CartLine) -> Int {
        switch mode {
        case .percent:
            let pct = Double(input.replacingOccurrences(of: ",", with: ".")) ?? 0
            return DiscountRules.amount(lineAgorot: line.grossAgorot, percent: pct)
        case .amount:
            return min(Money.parse(input) ?? 0, line.grossAgorot)
        case .final:
            guard let price = Money.parse(input) else { return 0 }
            return DiscountRules.amount(lineAgorot: line.grossAgorot, finalAgorot: price)
        }
    }

    private func issueText(_ issue: DiscountRules.Issue) -> LocalizedStringResource {
        switch issue {
        case .reasonRequired: "discount.needReason"
        case .noteRequired: "discount.needNote"
        case .overLimit(let max): "discount.overLimit \(max)"
        }
    }
}
