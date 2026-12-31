import EponaKit
import SwiftUI

/// The owner's quiet "נתוני דוגמה" chip while the demo flower chain is loaded (the web's
/// `DemoChip.tsx`): a sheet to refresh it for today (before a meeting), open the read-only worker
/// view, or remove it. The server reports the flag (`demo_loaded`); only owners get the chip.
struct DemoChip: View {
    @Environment(AppModel.self) private var app
    /// Reload the screens that show the demo chain after a refresh or removal.
    let onChanged: @MainActor () async -> Void
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label("chain.demo.chip", icon: "flask")
                .font(.sansSemibold(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.inkMuted)
                .padding(.horizontal, Space.s3)
                .frame(minHeight: 32)
                .background(BrandColor.surfaceSunken, in: .capsule)
                .overlay(Capsule().strokeBorder(BrandColor.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("chain.demo.sheetBody"))
        .sheet(isPresented: $open) {
            DemoChipSheet(model: DemoChainModel(api: app.api), onChanged: onChanged)
        }
    }
}

private struct DemoChipSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var model: DemoChainModel
    let onChanged: @MainActor () async -> Void
    @State private var confirm: DemoChainModel.Action?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("chain.demo.sheetBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    Button { confirm = .reset } label: {
                        row(title: model.busy == .reset ? "chain.demo.resetting" : "chain.demo.reset",
                            hint: "chain.demo.resetHint", symbol: "arrow.clockwise", busy: model.busy == .reset)
                    }
                    NavigationLink {
                        WorkerPreviewLinkScreen(workerID: nil)
                    } label: {
                        row(title: "chain.demo.workerView", hint: "chain.demo.workerViewHint", symbol: "eye", busy: false)
                    }
                    Button(role: .destructive) { confirm = .remove } label: {
                        row(title: "chain.demo.remove", hint: "chain.demo.removeHint", symbol: "trash", busy: model.busy == .remove)
                    }
                }
                .disabled(model.busy != nil)
            }
            .siteGround()
            .navigationTitle(Text("chain.demo.sheetTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                        .disabled(model.busy != nil)
                }
            }
            .confirmationDialog(Text(confirm == .remove ? LocalizedStringKey("chain.demo.removeConfirmTitle") : LocalizedStringKey("chain.demo.resetConfirmTitle")),
                                isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                                titleVisibility: .visible,
                                presenting: confirm) { action in
                Button(action == .remove ? LocalizedStringKey("chain.demo.removeConfirm") : LocalizedStringKey("chain.demo.resetConfirm"),
                       role: action == .remove ? .destructive : nil) {
                    Task { await run(action) }
                }
                Button("action.cancel", role: .cancel) {}
            } message: { action in
                Text(action == .remove ? LocalizedStringKey("chain.demo.removeConfirmBody") : LocalizedStringKey("chain.demo.resetConfirmBody"))
            }
            .sensoryFeedback(.success, trigger: model.done)
        }
        .interactiveDismissDisabled(model.busy != nil)
    }

    private func run(_ action: DemoChainModel.Action) async {
        if await model.run(action) {
            await onChanged()
            dismiss()
        }
    }

    private func row(title: LocalizedStringKey, hint: LocalizedStringKey, symbol: String, busy: Bool) -> some View {
        HStack(spacing: Space.s3) {
            if busy {
                ProgressView().frame(width: 28)
            } else {
                Image(systemName: symbol).frame(width: 28).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(hint).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .frame(minHeight: 52)
    }
}
