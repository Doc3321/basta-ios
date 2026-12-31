import EponaKit
import SwiftUI
import UIKit

// The till's helpers (the web's `VoiceSale.tsx` and `PhotoSale.tsx`): neither records a sale.
// Voice and photo only put lines in the cart; the seller still confirms the sale on the till.

/// "מכירה בקול": dictation on the phone (from the mic tap only; typing always works) →
/// `POST /v1/pos/voice-sale` → "מה הבנתי" → "הוסף לסל".
struct VoiceSaleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let pos: PosModel
    /// Products with options the seller still has to pick (opened by the till one by one).
    let added: ([PosCatalogItem]) -> Void
    @State private var model: VoiceSaleModel
    @State private var voice = VoiceInput()

    init(pos: PosModel, api: APIClient, added: @escaping ([PosCatalogItem]) -> Void) {
        self.pos = pos
        self.added = added
        _model = State(initialValue: VoiceSaleModel(api: api, branch: pos.branchID, worker: pos.activeWorkerToken))
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("voiceSale.body").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    mic
                    if voice.state == .unavailable || voice.state == .denied {
                        (voice.state == .denied ? Text("voiceSale.denied") : Text("voiceSale.typeOnly"))
                            .font(.footnote)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                }
                Section {
                    TextField("voiceSale.typeLabel", text: $model.text, axis: .vertical)
                        .lineLimit(2...5)
                        .disabled(voice.state == .listening)
                        .onChange(of: model.text) { _, _ in if voice.state != .listening { model.edited() } }
                } header: {
                    Text("voiceSale.textLabel")
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                if let result = model.result {
                    resultSection(result)
                }
            }
            .siteGround()
            .navigationTitle(Text("voiceSale.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") {
                        voice.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let result = model.result, !result.lines.isEmpty {
                        Button("voiceSale.add", systemImage: "cart.badge.plus") {
                            let pending = pos.addProposed(result.lines, method: result.payMethod)
                            added(pending)
                            dismiss()
                        }
                    } else {
                        Button("voiceSale.understand") { Task { await model.understand() } }
                            .disabled(!model.canUnderstand || voice.state == .listening)
                    }
                }
            }
            .onChange(of: voice.transcript) { _, text in
                if !text.isEmpty { model.text = String(text.prefix(400)) }
            }
            .onChange(of: voice.state) { old, new in
                // The sentence is read as soon as the seller stops talking.
                if old == .listening, new == .idle, model.canUnderstand {
                    Task { await model.understand() }
                }
            }
            .onDisappear { voice.stop() }
        }
        .presentationDetents([.large])
    }

    private var mic: some View {
        HStack {
            Spacer()
            VStack(spacing: Space.s2) {
                Button {
                    Task { await voice.toggle(locale: .current) }
                } label: {
                    Image(systemName: voice.state == .listening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .frame(width: 76, height: 76)
                        .symbolEffect(.variableColor.iterative, isActive: voice.state == .listening)
                }
                .buttonStyle(.plain)
                .brandSurface(voice.state == .listening ? .regular.tint(BrandColor.danger.opacity(0.5)).interactive() : .regular.interactive(),
                             in: .circle)
                .disabled(model.busy)
                .accessibilityLabel(voice.state == .listening ? Text("voiceSale.stop") : Text("voiceSale.start"))
                (voice.state == .listening ? Text("voiceSale.listening") : Text("voiceSale.tap"))
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                if model.busy { ProgressView().controlSize(.small) }
            }
            Spacer()
        }
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func resultSection(_ result: VoiceSaleOut) -> some View {
        Section {
            if result.lines.isEmpty {
                (result.aiUnavailable == true ? Text("voiceSale.aiUnavailable") : Text("voiceSale.nothing"))
                    .foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(result.lines) { line in
                HStack(spacing: Space.s2) {
                    Text(verbatim: Bidi.ltr("\(line.quantity) ×"))
                        .font(.headline)
                        .monospacedDigit()
                    Text(verbatim: line.name(locale: locale))
                    Spacer()
                    if line.capped == true, let left = line.left {
                        Text("voiceSale.capped \(left)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BrandColor.warning)
                    }
                    Text(fmt.money(line.priceAgorot * line.quantity)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
            if let method = result.payMethod {
                HStack {
                    Text("voiceSale.method").foregroundStyle(BrandColor.inkMuted)
                    Spacer()
                    PaymentMark(method: method.rawValue, style: .chip)
                }
            }
            if !result.notHeld.isEmpty {
                Text("voiceSale.notHeld \(result.notHeld.joined(separator: ", "))")
                    .font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            if !result.unmatched.isEmpty {
                Text("voiceSale.unmatched \(result.unmatched.joined(separator: ", "))")
                    .font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            if result.source == "ai", !result.lines.isEmpty {
                Label("voiceSale.aiNote", icon: "sparkles")
                    .font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("voiceSale.proposed")
        }
    }
}

/// "זיהוי בתמונה": the camera first, then up to three products as tiles; only a tap adds one.
struct PhotoSaleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let pos: PosModel
    /// The tapped product (the till adds it, or opens its options).
    let picked: (PosCatalogItem) -> Void
    @State private var model: PhotoSaleModel
    @State private var camera = false

    init(pos: PosModel, api: APIClient, picked: @escaping (PosCatalogItem) -> Void) {
        self.pos = pos
        self.picked = picked
        _model = State(initialValue: PhotoSaleModel(api: api, branch: pos.branchID, worker: pos.activeWorkerToken))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if let data = model.photo, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: 220)
                            .clipShape(.rect(cornerRadius: Radius.lg))
                    }
                    switch model.phase {
                    case .idle:
                        ContentUnavailableView {
                            Label("photoSale.title", systemImage: "camera.viewfinder")
                        } description: {
                            Text("photoSale.body")
                        }
                    case .uploading, .working:
                        HStack(spacing: Space.s2) {
                            ProgressView().controlSize(.small)
                            (model.phase == .uploading ? Text("photoSale.uploading") : Text("photoSale.working"))
                        }
                        .foregroundStyle(BrandColor.inkMuted)
                        candidatesGrid(placeholders: true)
                    case .done:
                        if let problem = model.problem {
                            ProblemBanner(error: problem)
                        } else if model.candidates.isEmpty {
                            Text("photoSale.none").foregroundStyle(BrandColor.inkMuted)
                        } else {
                            Text("photoSale.body").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                            candidatesGrid(placeholders: false)
                        }
                    }
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .navigationTitle(Text("photoSale.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.photo == nil ? LocalizedStringKey("photoSale.take") : LocalizedStringKey("photoSale.retake"), systemImage: "camera") { camera = true }
                        .disabled(model.working)
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { photo in
                    camera = false
                    guard let photo else { return }
                    Task { await model.identify(jpeg: photo.jpeg) }
                }
                .ignoresSafeArea()
            }
            .onAppear { if model.photo == nil, CameraCapture.hasCamera { camera = true } }
        }
    }

    private func candidatesGrid(placeholders: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: Space.s3)], spacing: Space.s3) {
            if placeholders {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 150)
                }
            } else {
                ForEach(model.candidates) { c in
                    Button {
                        if let item = pos.item(for: c.productId) {
                            picked(item)
                            dismiss()
                        }
                    } label: {
                        VStack(spacing: Space.s2) {
                            ProductThumb(name: c.name(locale: AppLocale.current.rawValue), path: c.photoUrl, size: 72)
                            Text(verbatim: c.name(locale: AppLocale.current.rawValue))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Text(fmt.money(c.priceAgorot)).font(.footnote).monospacedDigit()
                            Text(confidenceKey(c.confidence)).font(.caption2.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                            if let left = c.left { Text("photoSale.left \(left)").font(.caption2).foregroundStyle(BrandColor.inkMuted) }
                        }
                        .foregroundStyle(BrandColor.ink)
                        .padding(Space.s3)
                        .frame(maxWidth: .infinity, minHeight: 150)
                    }
                    .buttonStyle(TileButtonStyle())
                    .disabled(pos.item(for: c.productId) == nil)
                }
            }
        }
    }

    private func confidenceKey(_ value: Double) -> LocalizedStringKey {
        switch PhotoConfidence(value) {
        case .high: "photoSale.confidence.high"
        case .medium: "photoSale.confidence.medium"
        case .low: "photoSale.confidence.low"
        }
    }
}

/// "מכירה בקול" · "זיהוי בתמונה" above the till's tiles (labelled, at least 48 pt high).
struct SaleHelperButtons: View {
    let voice: () -> Void
    let photo: () -> Void

    var body: some View {
        HStack(spacing: Space.s2) {
            Button(action: voice) {
                Label("voiceSale.button", icon: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandSecondary)
            Button(action: photo) {
                Label("photoSale.button", systemImage: "camera.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandSecondary)
            .disabled(!CameraCapture.hasCamera)
        }
    }
}
