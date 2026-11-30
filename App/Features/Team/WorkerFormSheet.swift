import EponaKit
import SwiftUI

// The worker's details form (the web's `components/shop/Workers.tsx::WorkerSheet`), the
// workers' report export, and the "edit details" entry on a worker's screen.

/// Which form a sheet opens: a worker's details, or a new worker (`workerID` nil).
struct WorkerFormTarget: Identifiable, Hashable {
    let id = UUID()
    let workerID: UUID?
}

/// "עובד/ת חדש/ה" or a worker's details: name, phone, PIN, hourly rate and commission (for the
/// estimates, not payroll), stands, active. `workerID` nil adds a worker.
struct WorkerFormSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let workerID: UUID?
    var onSaved: (ShopWorkerOut) -> Void = { _ in }
    @State private var model: WorkerFormModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    WorkerFormView(model: model) { saved in
                        onSaved(saved)
                        dismiss()
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(model?.saving ?? false)
        .task {
            if model == nil {
                let m = WorkerFormModel(api: app.api, workerID: workerID)
                model = m
                await m.load()
            }
        }
    }
}

private struct WorkerFormView: View {
    @Bindable var model: WorkerFormModel
    let saved: (ShopWorkerOut) -> Void

    var body: some View {
        Form {
            switch model.phase {
            case .loading:
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                } else {
                    Section { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                }
            case .missing:
                Section {
                    EmptyState(title: "team.worker.missingTitle", message: "team.worker.missingBody", symbol: "person.fill.questionmark")
                }
            case .ready:
                fields
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text(model.isNew ? LocalizedStringKey("team.worker.new") : LocalizedStringKey("team.worker.editTitle")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        if await model.save(), let out = model.saved { saved(out) }
                    }
                } label: {
                    if model.saving { ProgressView() } else { Text("team.worker.save") }
                }
                .disabled(!model.canSave)
            }
        }
        .sensoryFeedback(.success, trigger: model.saved?.id)
        .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
    }

    @ViewBuilder
    private var fields: some View {
        Section {
            TextField("team.worker.name", text: $model.name)
                .textContentType(.name)
            TextField("team.worker.phone", text: $model.phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
        }
        Section {
            SecureField(model.isNew ? LocalizedStringKey("team.worker.pin") : LocalizedStringKey("team.worker.newPin"),
                        text: Binding(get: { model.pin }, set: { model.pin = String($0.filter(\.isNumber).prefix(6)) }))
                .keyboardType(.numberPad)
                .textContentType(.newPassword)
                .monospacedDigit()
        } footer: {
            Text("team.worker.pinHint")
        }
        Section {
            amountRow("team.worker.rate", text: $model.rate, unit: "₪", invalid: model.rateValue == .invalid)
            amountRow("team.worker.commission", text: $model.commission, unit: "%", invalid: model.commissionValue == .invalid)
        } header: {
            Text("team.worker.ratesTitle")
        } footer: {
            Text("team.worker.estimateNote")
        }
        if model.showsBranches {
            Section("team.worker.branches") {
                ForEach(model.branches) { b in
                    Toggle(isOn: Binding(
                        get: { model.branchIDs.contains(b.id) },
                        set: { on in
                            if on { model.branchIDs.insert(b.id) } else { model.branchIDs.remove(b.id) }
                        })) {
                        Text(verbatim: b.name).lineLimit(1)
                    }
                }
            }
        }
        if !model.isNew {
            Section {
                Toggle("team.worker.active", isOn: $model.active)
            } footer: {
                Text("team.worker.activeHint")
            }
        }
        if let problem = model.problem {
            Section { ProblemBanner(error: problem) }
                .listRowBackground(Color.clear)
        }
    }

    private func amountRow(_ title: LocalizedStringKey, text: Binding<String>, unit: String, invalid: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack {
                Text(title)
                Spacer()
                TextField("team.worker.none", text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 120)
                Text(verbatim: unit).foregroundStyle(BrandColor.inkMuted)
            }
            if invalid {
                Text("team.worker.invalidAmount").font(.caption).foregroundStyle(BrandColor.danger)
            }
        }
    }
}

/// "ייצוא" of the workers' report for the period (owners): downloads the CSV through the
/// session, previews it, and hands it on with the share sheet (`FilePreviewButton`).
struct WorkerExportButton: View {
    @Environment(AppModel.self) private var app
    let start: LocalDate
    let end: LocalDate
    @State private var model: WorkerExportModel?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            FilePreviewButton(title: "team.export.button", symbol: "tablecells") {
                let m = model ?? WorkerExportModel(api: app.api)
                model = m
                return await m.export(start: start, end: end, format: "csv", locale: AppLocale.current.rawValue)
            }
            // Another period is another file.
            .id("\(start)|\(end)")
            .accessibilityHint(Text("team.export.hint"))
            if let problem = model?.problem {
                ProblemBanner(error: problem)
            }
        }
    }
}

/// "עריכת פרטים" on a worker's screen (`shop:manage`): name, phone, rates, stands, active.
struct WorkerDetailsButton: View {
    let workerID: UUID
    var onSaved: () -> Void = {}
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            Label("team.worker.editDetails", systemImage: "square.and.pencil")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.glass)
        .sheet(isPresented: $open) {
            WorkerFormSheet(workerID: workerID) { _ in onSaved() }
        }
    }
}
