import EponaKit
import SwiftUI

// "איפוס שיבוץ אוטומטי" (Employees, `staff:manage`; the web's `StandResetCard`): every day or
// every week at a local hour, stand employees' stand assignments are cleared so the owner places
// them again (managers and anyone on an open shift keep theirs). Changing it, and "איפוס עכשיו",
// need `ops:manage`; others see the setting read-only.

enum StandResetCopy {
    static func weekday(_ d: Int) -> LocalizedStringResource {
        switch d {
        case 1: "control.standReset.day.monday"
        case 2: "control.standReset.day.tuesday"
        case 3: "control.standReset.day.wednesday"
        case 4: "control.standReset.day.thursday"
        case 5: "control.standReset.day.friday"
        case 6: "control.standReset.day.saturday"
        default: "control.standReset.day.sunday"
        }
    }

}

/// The settings sheet: segmented off / every day / every week, the day for weekly, the hour, the
/// last reset, "שמירה" and "איפוס עכשיו" with the result.
struct StandResetSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: StandResetModel
    let canEdit: Bool
    /// Called after "איפוס עכשיו", to refresh the employees list.
    var onRan: () -> Void = {}

    var body: some View {
        NavigationStack {
            Form {
                if let notice = model.notice {
                    NoticeBannerText(text: Self.notice(notice))
                        .listRowBackground(Color.clear)
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(5))
                            model.notice = nil
                        }
                }
                Section {
                    Picker("control.standReset.mode", selection: Binding(
                        get: { model.draft.mode ?? .off },
                        set: { model.draft.mode = $0 })) {
                        Text("control.standReset.off").tag(StandResetMode.off)
                        Text("control.standReset.daily").tag(StandResetMode.daily)
                        Text("control.standReset.weekly").tag(StandResetMode.weekly)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!canEdit)
                    if model.draft.mode == .daily || model.draft.mode == .weekly {
                        if model.draft.mode == .weekly {
                            Picker("control.standReset.weekday", selection: Binding(
                                get: { model.draft.weekday ?? 0 },
                                set: { model.draft.weekday = $0 })) {
                                ForEach(0..<7, id: \.self) { d in
                                    Text(StandResetCopy.weekday(d)).tag(d)
                                }
                            }
                            .disabled(!canEdit)
                        }
                        Picker("control.standReset.hour", selection: Binding(
                            get: { model.draft.hour ?? 5 },
                            set: { model.draft.hour = $0 })) {
                            ForEach(0..<24, id: \.self) { h in
                                Text(verbatim: Bidi.ltr(String(format: "%02d:00", h))).tag(h)
                            }
                        }
                        .disabled(!canEdit)
                    }
                } footer: {
                    Text("control.standReset.hint")
                }
                if let last = model.saved?.lastAt {
                    Section {
                        Text("control.standReset.last \(fmt.dateTime(last))")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if !canEdit {
                    Section {
                        Label("control.standReset.ownerOnly", icon: "info.circle")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if canEdit && model.saved != nil {
                    Section {
                        Button {
                            Task { await model.save() }
                        } label: {
                            HStack {
                                if model.busy == .save { ProgressView() }
                                Text("action.save")
                            }
                            .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.brandPrimary)
                        .disabled(!model.dirty || model.busy != nil)
                        Button {
                            Task { if await model.runNow() { onRan() } }
                        } label: {
                            HStack {
                                if model.busy == .run { ProgressView() }
                                Text("control.standReset.runNow")
                            }
                            .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.brandSecondary)
                        .disabled(model.busy != nil)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .siteGround()
            .navigationTitle(Text("control.standReset.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.close") { dismiss() }
                }
            }
            .overlay {
                if model.saved == nil && model.problem == nil { ProgressView() }
            }
            .task { await model.load() }
        }
        .presentationDetents([.medium, .large])
    }

    static func notice(_ n: StandResetModel.Notice) -> Text {
        switch n {
        case .saved:
            return Text("control.standReset.saved")
        case .ran(let reset, let skipped):
            let ran = String(localized: "control.standReset.ran \(reset)")
            guard skipped > 0 else { return Text(verbatim: ran) }
            return Text(verbatim: "\(ran). \(String(localized: "control.standReset.skipped \(skipped)"))")
        }
    }
}
