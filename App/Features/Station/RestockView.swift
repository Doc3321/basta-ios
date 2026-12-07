import EponaKit
import SwiftUI

/// "בקשת מלאי" (`/v1/station/restock`): the employee picks several products and how many; the
/// server works out the nearest stands that can spare each one and orders the rest from outside
/// (a manager approves that part). The web's `components/stall-ops/Restock.tsx`.
/// Rows are solid content surfaces; glass stays on the controls (the send bar).
struct RestockView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: RestockModel
    /// After a request went out (or was queued): reload the station.
    var onDone: () -> Void = {}

    var body: some View {
        NavigationStack {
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .task { if model.options == nil { await model.load() } }
        }
    }

    // MARK: picking

    private var picker: some View {
        List {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            if let options = model.options {
                Section {
                    ForEach(options.products) { p in row(p) }
                } header: {
                    Text("restock.subtitle \(options.branchName)")
                        .textCase(nil)
                }
                Section {
                    TextField("restock.note", text: $model.note, axis: .vertical)
                        .lineLimit(1...4)
                }
            } else if model.loading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) { sendBar }
    }

    private func row(_ p: RestockProductOut) -> some View {
        let qty = model.quantity(p.productId)
        let name = p.name(locale: fmt.locale.rawValue)
        return HStack(spacing: Space.s3) {
            if let photo = p.photoUrl { RemoteImage(path: photo, size: 48) }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.body.weight(.semibold))
                if p.held == 0 && p.soldToday > 0 {
                    Text("restock.none").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.danger)
                }
                Text("restock.heldSold \(p.held) \(p.soldToday)")
                    .font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                source(p)
            }
            Spacer(minLength: Space.s2)
            Stepper(value: Binding(get: { qty }, set: { model.set(p.productId, $0) }),
                    in: 0...RestockModel.maxQuantity) {
                Text(verbatim: String(qty))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(qty > 0 ? BrandColor.ink : BrandColor.inkMuted)
            }
            .fixedSize()
            .accessibilityLabel(Text("restock.qtyFor \(name)"))
        }
        .padding(.vertical, Space.s1)
        .listRowBackground(qty > 0 ? BrandColor.meadowSoft : BrandColor.surface)
    }

    @ViewBuilder
    private func source(_ p: RestockProductOut) -> some View {
        if let stand = p.nearbyBranchName, (p.nearbySpare ?? 0) > 0 {
            if let km = p.nearbyKm {
                Label { Text("restock.fromStandKm \(stand) \(fmt.number(km))") } icon: { Image(systemName: "storefront") }
                    .font(.caption).foregroundStyle(BrandColor.meadow)
            } else {
                Label { Text("restock.fromStand \(stand)") } icon: { Image(systemName: "storefront") }
                    .font(.caption).foregroundStyle(BrandColor.meadow)
            }
        } else {
            Label("restock.fromOutside", systemImage: "truck.box")
                .font(.caption).foregroundStyle(BrandColor.inkMuted)
        }
    }

    private var sendBar: some View {
        GlassEffectContainer {
            HStack(spacing: Space.s3) {
                if model.lines.isEmpty {
                    Text("restock.pick").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                } else {
                    Text("restock.summary \(model.lines.count) \(model.units)")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                Button {
                    Task {
                        if await model.send() { onDone() }
                    }
                } label: {
                    if model.sending {
                        ProgressView()
                    } else {
                        Label("restock.send", systemImage: "paperplane")
                            .font(.headline)
                            .frame(minHeight: 56)
                            .padding(.horizontal, Space.s2)
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(!model.canSend)
            }
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s2)
        }
    }

    // MARK: done

    private func sent(_ result: RestockResultOut) -> some View {
        List {
            Section {
                Text("restock.sentBody \(result.fromStands) \(result.fromOutside)")
                    .monospacedDigit()
            } header: {
                Label("restock.sentTitle", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(BrandColor.success).textCase(nil)
            }
            Section {
                ForEach(result.requests) { r in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text("restock.line \(r.quantity) \(r.productName)").font(.body.weight(.semibold))
                        ForEach(r.transfers ?? [], id: \.self) { t in
                            Label { Text("restock.planStand \(t.quantity) \(t.branchName)") } icon: { Image(systemName: "storefront") }
                                .font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        if let outside = r.externalQuantity, outside > 0 {
                            Label { Text("restock.planOutside \(outside)") } icon: { Image(systemName: "truck.box") }
                                .font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    .monospacedDigit()
                }
            } footer: {
                Text("restock.sentHint")
            }
            Section {
                Button("restock.back") { dismiss() }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.glassProminent)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var queuedView: some View {
        ContentUnavailableView {
            Label("restock.queued", systemImage: "icloud.and.arrow.up")
        } actions: {
            Button("restock.back") { dismiss() }.buttonStyle(.glassProminent)
        }
    }
}

/// `/station/restock` from a push or the assistant: the screen with its own model.
struct RestockLinkScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: RestockModel?

    var body: some View {
        Group {
            if let model { RestockView(model: model) } else { ProgressView() }
        }
        .task { if model == nil { model = RestockModel(api: app.api, queue: app.queue) } }
    }
}
