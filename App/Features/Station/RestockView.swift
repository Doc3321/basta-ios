import EponaKit
import SwiftUI

/// "בקשת מלאי" (`/v1/station/restock`): the employee picks several products and how many; the
/// server works out the nearest stands that can spare each one and orders the rest from outside
/// (a manager approves that part). The web's `components/stall-ops/Restock.tsx`.
struct RestockView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: RestockModel
    /// Opened inside a stack that already has its close button (`RestockLinkScreen`).
    var embedded = false
    /// After a request went out (or was queued): reload the station.
    var onDone: () -> Void = {}

    var body: some View {
        if embedded {
            page
        } else {
            NavigationStack {
                page.toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.close", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
    }

    private var page: some View {
        Group {
            if let result = model.result {
                sent(result)
            } else if model.queued {
                queuedView
            } else {
                picker
            }
        }
        .background(Backdrop())
        .navigationTitle(Text("station.request"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.options == nil { await model.load() } }
    }

    // MARK: picking

    private var picker: some View {
        SitePage(title: Text("station.request"),
                 subtitle: model.options.map { "restock.subtitle \($0.branchName)" }) {
            if let problem = model.problem {
                ProblemBanner(error: problem, retry: model.options == nil ? { Task { await model.load() } } : nil)
            }
            if let options = model.options {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: Space.s3, alignment: .top)], spacing: Space.s3) {
                    ForEach(RestockModel.ordered(options.products)) { p in
                        RestockTile(product: p, quantity: model.quantity(p.productId)) { model.set(p.productId, $0) }
                    }
                }
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("restock.note").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                        .accessibilityHidden(true)
                    TextField(text: $model.note, axis: .vertical) { Text("restock.note") }
                        .lineLimit(2...4).fieldStyle()
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .safeAreaInset(edge: .bottom) { if model.options != nil { sendBar } }
    }

    /// `.rs-bar`: what was picked and the one button.
    private var sendBar: some View {
        HStack(spacing: Space.s3) {
            Group {
                if model.lines.isEmpty { Text("restock.pick") } else { Text("restock.summary \(model.lines.count) \(model.units)") }
            }
            .font(.sansSemibold(16)).monospacedDigit().foregroundStyle(BrandColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { if await model.send() { onDone() } }
            } label: {
                if model.sending { ProgressView() } else { Label("restock.send", icon: "shippingbox") }
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canSend)
        }
        .padding(.horizontal, Space.s3).padding(.vertical, 10)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        .padding(.horizontal, Space.s4).padding(.bottom, Space.s2)
    }

    // MARK: done

    private func sent(_ result: RestockResultOut) -> some View {
        SitePage(title: Text("restock.sentTitle"), subtitle: "restock.sentBody \(result.fromStands) \(result.fromOutside)") {
            SiteSections {
                Section {
                    ForEach(result.requests) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("restock.line \(r.quantity) \(r.productName)").font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                            ForEach(r.transfers ?? [], id: \.self) { t in
                                Label { Text("restock.planStand \(t.quantity) \(t.branchName)") } icon: { BrandIcon("storefront") }
                            }
                            if let outside = r.externalQuantity, outside > 0 {
                                Label { Text("restock.planOutside \(outside)") } icon: { BrandIcon("truck.box") }
                            }
                        }
                        .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        .monospacedDigit()
                    }
                } footer: {
                    Text("restock.sentHint")
                }
            }
            Button { dismiss() } label: { Text("restock.back").frame(maxWidth: .infinity) }
                .buttonStyle(.brandPrimary)
        }
    }

    private var queuedView: some View {
        ContentUnavailableView {
            Label("restock.queued", icon: "icloud.and.arrow.up")
        } actions: {
            Button("restock.back") { dismiss() }.buttonStyle(.brandPrimary)
        }
    }
}

/// `.rs-card`: a product's photo, what I hold and sold, where more would come from, and − / +
/// (the first + asks for five).
private struct RestockTile: View {
    @Environment(\.fmt) private var fmt
    let product: RestockProductOut
    let quantity: Int
    let set: (Int) -> Void

    var body: some View {
        let p = product
        let name = p.name(locale: fmt.locale.rawValue)
        VStack(alignment: .leading, spacing: 0) {
            BrandColor.meadowSoft
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let photo = p.photoUrl {
                        SignedThumb(path: photo, size: 200, circle: false)
                    } else {
                        BrandIcon("camera.macro").font(.system(size: 32)).foregroundStyle(BrandColor.meadowStrong)
                    }
                }
                .clipped()
                .accessibilityHidden(true)
                .overlay(alignment: .topLeading) {
                    if p.held == 0 && p.soldToday > 0 {
                        ToneBadge(text: Text("restock.none"), tone: .danger)
                            .background(BrandColor.surfaceRaised, in: .capsule)
                            .padding(Space.s2)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                Text("restock.heldSold \(p.held) \(p.soldToday)").foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                source.foregroundStyle(BrandColor.meadowStrong)
            }
            .font(.sans(13, relativeTo: .footnote))
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 6, trailing: 12))
            Spacer(minLength: 0)
            HStack(spacing: Space.s2) {
                SiteStepButton(icon: "minus", label: "restock.less") { set(quantity - 1) }.disabled(quantity == 0)
                Text(verbatim: String(quantity)).font(.sansBold(20, relativeTo: .title3)).monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .frame(maxWidth: .infinity)
                SiteStepButton(icon: "plus", label: "restock.more", filled: true) { set(quantity + (quantity == 0 ? 5 : 1)) }
            }
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("restock.qtyFor \(name)"))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(BrandColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg)
            .strokeBorder(quantity > 0 ? BrandColor.meadow : BrandColor.line, lineWidth: 2))
    }

    @ViewBuilder
    private var source: some View {
        if let stand = product.nearbyBranchName {
            Label {
                if let km = product.nearbyKm { Text("restock.fromStandKm \(stand) \(fmt.number(km))") } else { Text("restock.fromStand \(stand)") }
            } icon: { BrandIcon("storefront") }
        } else {
            Label("restock.fromOutside", icon: "truck.box")
        }
    }
}

/// `.rs-btn`: a round − or +, the + filled.
struct SiteStepButton: View {
    @Environment(\.isEnabled) private var enabled
    let icon: String
    let label: LocalizedStringKey
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? BrandColor.onMeadow : BrandColor.ink)
                .frame(width: 48, height: 48)
                .background(filled ? BrandColor.meadow : BrandColor.surface, in: .circle)
                .overlay(Circle().strokeBorder(filled ? BrandColor.meadow : BrandColor.lineStrong, lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(Text(label))
    }
}

/// `/station/restock` from a push or the assistant: the screen with its own model.
struct RestockLinkScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: RestockModel?

    var body: some View {
        Group {
            if let model { RestockView(model: model, embedded: true) } else { ProgressView() }
        }
        .task { if model == nil { model = RestockModel(api: app.api, queue: app.queue) } }
    }
}
