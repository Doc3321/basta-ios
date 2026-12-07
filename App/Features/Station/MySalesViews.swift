import EponaKit
import SwiftUI

/// המכירות שלי היום (the web's `/station/wallet` → `stall-ops/MySales.tsx`): the signed-in
/// employee's sales today, each with "דווח על טעות". An employee never changes a sale: the
/// report waits for a manager (a request of kind `sale_edit`), and only an approval changes the
/// money and the stock. A sale without its payment photo ("חובתך לדווח") can be photographed here.
struct MySalesView: View {
    @Environment(AppModel.self) private var app
    @State private var model: MySalesModel?
    @State private var reporting: SaleReportModel?
    @State private var shooting: ManagedSaleOut?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let model { content(model) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s12)
        }
        .background(Backdrop())
        .navigationTitle(Text("sale.mine.title"))
        .refreshable { await model?.load() }
        .task {
            if model == nil { model = MySalesModel(api: app.api) }
            while !Task.isCancelled {
                await model?.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .sheet(item: Binding(get: { reporting.map { ReportItem(model: $0) } }, set: { reporting = $0?.model }),
               onDismiss: { Task { await model?.load() } }) { item in
            SaleReportSheet(model: item.model) { model?.notice = .sent }
        }
        .fullScreenCover(item: $shooting) { sale in
            CameraCapture { captured in
                shooting = nil
                guard let captured else { return }
                Task { await sendProof(sale, photo: captured) }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func content(_ model: MySalesModel) -> some View {
        if let notice = model.notice {
            NoticeBanner(text: notice == .sent ? LocalizedStringResource("sale.mine.sent") : LocalizedStringResource("sale.mine.photoSent"))
                .task(id: notice) {
                    try? await Task.sleep(for: NoticeTiming.dwell)
                    model.notice = nil
                }
        }
        if model.owed > 0 {
            Label {
                Text("sale.mine.mustReportBanner \(model.owed)")
            } icon: {
                Image(systemName: "flag.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(BrandColor.danger)
            .padding(Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.danger.opacity(0.1), in: .rect(cornerRadius: Radius.md))
            .accessibilityElement(children: .combine)
        }
        if let problem = model.problem {
            ProblemBanner(error: problem) { Task { await model.load() } }
        }
        if let data = model.data {
            if data.sales.isEmpty {
                Text("sale.edit.empty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(data.sales) { s in
                SaleRowCard(sale: s, employee: true) {
                    if SaleRowLogic.canReport(s) { actions(s, products: data.products) }
                }
            }
        } else if model.problem == nil {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    @ViewBuilder
    private func actions(_ s: ManagedSaleOut, products: [SaleProductOut]) -> some View {
        let noPhoto = SaleRowLogic.missingPhoto(s)
        let mustReport = s.mustReport == true
        HStack(spacing: Space.s2) {
            if mustReport, noPhoto, CameraCapture.hasCamera {
                Button {
                    shooting = s
                } label: {
                    Label("sale.mine.takePhoto", systemImage: "camera").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
            }
            if mustReport, !noPhoto {
                Button {
                    reporting = SaleReportModel(api: app.api, sale: s, products: products)
                } label: {
                    Label("sale.mine.report", systemImage: "flag").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
            } else {
                Button {
                    reporting = SaleReportModel(api: app.api, sale: s, products: products)
                } label: {
                    Label("sale.mine.report", systemImage: "flag").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
            }
        }
    }

    /// The payment photo for a sale that has none: sent (or queued) with the sale's key, like the
    /// till's; the check reads it in the background.
    private func sendProof(_ sale: ManagedSaleOut, photo: CapturedPhoto) async {
        guard let proofs = app.scope?.proofs else { return }
        await proofs.attach(saleUUID: sale.clientUuid, jpeg: photo.jpeg, source: "camera",
                            capturedAt: photo.takenAt ?? Date(), branch: sale.branchId)
        model?.notice = .photoSent
        try? await Task.sleep(for: NoticeTiming.dwell)
        await model?.load()
    }

    struct ReportItem: Identifiable {
        let model: SaleReportModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }
}

/// "דווח על טעות" on one sale: what was wrong (the sale's details through the manager's fields,
/// or "recorded twice" = cancel), why (required), an optional photo; "שליחה לאישור מנהל".
struct SaleReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: SaleReportModel
    let sent: () -> Void
    @State private var camera = false
    @State private var library = false
    @State private var photoMenu = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("sale.mine.reportHint").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                Section("sale.mine.what") {
                    choice(cancel: false, title: "sale.mine.whatEdit", hint: "sale.mine.whatEditHint")
                    choice(cancel: true, title: "sale.mine.whatCancel", hint: "sale.mine.whatCancelHint")
                }
                if model.cancel {
                    Section {
                        TextField("sale.mine.why", text: Binding(
                            get: { model.reason },
                            set: { model.reason = String($0.prefix(SaleEditLogic.maxReason)) }), axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text("sale.mine.why")
                    } footer: {
                        Text("sale.mine.whyHint")
                    }
                } else {
                    SaleDraftSections(editor: model.editor, reasonLabel: "sale.mine.why", reasonHint: "sale.mine.whyHint")
                }
                Section {
                    if model.uploading {
                        Label("photo.uploading", systemImage: "arrow.up.circle").frame(minHeight: 44)
                    } else if model.photoID != nil {
                        Label("photo.done", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(BrandColor.success)
                            .frame(minHeight: 44)
                        Button("photo.remove", systemImage: "trash", role: .destructive) { model.removePhoto() }
                            .frame(minHeight: 44)
                    } else {
                        Button {
                            photoMenu = true
                        } label: {
                            Label("sale.mine.photo", systemImage: "camera").frame(minHeight: 44)
                        }
                    }
                } footer: {
                    Text("sale.mine.approvalNote")
                }
            }
            .navigationTitle(Text("sale.mine.reportTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("sale.edit.close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            if await model.send() {
                                sent()
                                dismiss()
                            }
                        }
                    } label: {
                        if model.busy { ProgressView() } else { Text("sale.mine.send") }
                    }
                    .disabled(!model.ready)
                }
            }
            .confirmationDialog("sale.mine.photo", isPresented: $photoMenu, titleVisibility: .visible) {
                if CameraCapture.hasCamera {
                    Button("photo.take") { camera = true }
                }
                Button("control.employee.photoLibrary") { library = true }
                Button("action.cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    if let captured { Task { await model.attach(captured.jpeg) } }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $library) {
                CameraCapture(source: .photoLibrary) { captured in
                    library = false
                    if let captured { Task { await model.attach(captured.jpeg) } }
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }

    private func choice(cancel: Bool, title: LocalizedStringKey, hint: LocalizedStringKey) -> some View {
        Button {
            model.cancel = cancel
        } label: {
            HStack(spacing: Space.s3) {
                Image(systemName: model.cancel == cancel ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(model.cancel == cancel ? BrandColor.meadow : BrandColor.inkMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    Text(hint).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.cancel == cancel ? .isSelected : [])
    }
}

/// "המכירות שלי היום" as a row on My station and Me, with the number of sales to report.
struct MySalesLink: View {
    @Environment(AppModel.self) private var app
    @State private var model: MySalesModel?

    var body: some View {
        NavigationLink {
            MySalesView()
        } label: {
            HStack(spacing: Space.s3) {
                AccentChip(symbol: "list.bullet.rectangle", color: AccentHue.teal.color, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("sale.mine.title").font(.headline).foregroundStyle(BrandColor.ink)
                    Text("sale.mine.linkDetail").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: Space.s2)
                if let owed = model?.owed, owed > 0 {
                    Text("sale.mine.owed \(owed)")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, Space.s2)
                        .padding(.vertical, 2)
                        .background(BrandColor.danger, in: .capsule)
                        .foregroundStyle(.white)
                }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, Space.s3)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task {
            if model == nil { model = MySalesModel(api: app.api) }
            await model?.load()
        }
    }
}
