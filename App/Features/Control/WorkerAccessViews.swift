import EponaKit
import SwiftUI

// "החלף עובד" and the worker's till PIN / own sign-in on the employee screen (the web's
// `EmployeeDetail.tsx` → `ReplaceSheet`, `Workers.tsx` → PIN, `EmployeeLogin.tsx`).

// MARK: "החלף עובד"

/// Who takes this worker's stand. The stand's stock stays exactly as it is and the new employee
/// sees it at once; sales already made stay credited to whoever made them. A worker still on
/// shift needs "close the shift and replace" first.
struct ReplaceWorkerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: ReplaceWorkerModel
    let name: String
    let branchName: String
    let unit: String
    let done: () -> Void

    init(api: APIClient, leaving: UUID, name: String, branch: UUID, branchName: String, unit: String,
         done: @escaping () -> Void) {
        _model = State(initialValue: ReplaceWorkerModel(api: api, leaving: leaving, branch: branch))
        self.name = name
        self.branchName = branchName
        self.unit = unit
        self.done = done
    }

    var body: some View {
        NavigationStack {
            List {
                if let finished = model.done {
                    Section {
                        NoticeBannerText(text: Text("control.replace.done \(finished.name) \(finished.left) \(unit)"))
                            .listRowBackground(Color.clear)
                    }
                } else {
                    if let problem = model.problem {
                        ProblemBanner(error: problem).listRowBackground(Color.clear)
                    }
                    Section {
                        if !model.loaded {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                        } else if model.candidates.isEmpty {
                            Text("control.replace.nobody")
                                .font(.subheadline)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                        ForEach(model.candidates) { c in
                            let on = model.picked == c.id
                            Button { model.picked = c.id } label: {
                                HStack(spacing: Space.s3) {
                                    Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(on ? BrandColor.meadow : BrandColor.inkMuted)
                                        .accessibilityHidden(true)
                                    Text(verbatim: c.name)
                                        .font(.body.weight(on ? .semibold : .regular))
                                        .foregroundStyle(BrandColor.ink)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    } header: {
                        Text("control.replace.who")
                    } footer: {
                        Text("control.replace.hint \(branchName)")
                    }
                    if model.onShift {
                        Section {
                            Toggle(isOn: $model.closeShift) {
                                Text("control.replace.closeShift \(name)")
                            }
                            .tint(BrandColor.meadow)
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text("control.replace.title \(name) \(branchName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.done != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("action.close") {
                            done()
                            dismiss()
                        }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.cancel") { dismiss() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.done == nil {
                    Button {
                        Task { await model.save() }
                    } label: {
                        HStack {
                            if model.busy { ProgressView().controlSize(.small) }
                            Label("control.replace.save", icon: "arrow.left.arrow.right")
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandPrimary)
                    .disabled(!model.canSave)
                    .padding(Space.s4)
                }
            }
            .task { await model.load() }
            .sensoryFeedback(.success, trigger: model.done != nil)
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(model.busy)
    }
}

// MARK: till PIN and own sign-in

/// In "ניהול העובד/ת": the till PIN (`shop:manage`: set or reset, lifts a lockout) and the
/// worker's own sign-in with a role (`staff:manage`: give / update / remove). The PIN is
/// never shown or stored.
struct WorkerAccessSection: View {
    @Environment(AppModel.self) private var app
    @State private var model: WorkerAccessModel
    let name: String
    @State private var confirmRevoke = false

    init(api: APIClient, workerID: UUID, name: String, bundle: String?) {
        _model = State(initialValue: WorkerAccessModel(api: api, workerID: workerID, bundle: bundle))
        self.name = name
    }

    private var caps: Capabilities { app.session.capabilities }
    private var choices: [InviteBundle] { InviteBundle.allCases.filter { $0 != .manager || caps.isOwner } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if let notice = model.notice {
                noticeView(notice)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { model.notice = nil }
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem)
            }
            if caps.manageShop {
                pin
            }
            if caps.manageShop && caps.manageStaff {
                Divider()
            }
            if caps.manageStaff {
                login
            }
        }
        .task { await model.load() }
        .confirmationDialog(Text("control.access.revokeConfirm \(name)"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("control.access.revoke", role: .destructive) { Task { await model.revokeLogin() } }
            Button("action.cancel", role: .cancel) {}
        }
    }

    // MARK: PIN

    private var pin: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Label("control.access.pin", icon: "key.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer()
                if let w = model.worker {
                    ToneBadge(text: Text(w.hasPin ? LocalizedStringKey("control.access.pinSet")
                                                  : LocalizedStringKey("control.access.pinMissing")),
                              tone: w.hasPin ? .success : .warning)
                }
            }
            HStack(spacing: Space.s2) {
                SecureField("control.access.newPin", text: Binding(
                    get: { model.pin }, set: { model.pin = WorkerPin.clean($0) }))
                    .keyboardType(.numberPad)
                    .ltrInput(.leading)
                    .textContentType(.oneTimeCode)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task { await model.savePin() }
                } label: {
                    Text("control.access.pinSave").frame(minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                .disabled(!model.pinReady)
            }
            Text("control.access.pinHint")
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }

    // MARK: own sign-in

    private var login: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Label("control.access.ownLogin", systemImage: "iphone.and.arrow.forward")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
            Text(model.hasLogin ? LocalizedStringKey("control.access.hasLogin") : LocalizedStringKey("control.access.ownLoginHint"))
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Picker("control.access.role", selection: $model.bundle) {
                ForEach(choices, id: \.self) { b in
                    Text(InviteCopy.bundle(b)).tag(b.rawValue)
                }
            }
            .frame(minHeight: 44)
            if model.worker != nil && !model.hasPhone {
                Text("control.access.noPhone")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.warning)
            }
            HStack(spacing: Space.s2) {
                Button {
                    Task { await model.grantLogin() }
                } label: {
                    Text(model.hasLogin ? LocalizedStringKey("control.access.updateLogin") : LocalizedStringKey("control.access.grant"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                .tint(BrandColor.meadow)
                .disabled(model.busy || !model.hasPhone)
                if model.hasLogin {
                    Button(role: .destructive) {
                        confirmRevoke = true
                    } label: {
                        Text("control.access.revoke").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.brandSecondary)
                    .disabled(model.busy)
                }
            }
        }
    }

    @ViewBuilder
    private func noticeView(_ n: WorkerAccessModel.Notice) -> some View {
        switch n {
        case .pinSaved: NoticeBanner(text: "control.access.pinSaved")
        case .loginGranted(let hint): NoticeBannerText(text: Text("control.access.granted \(Bidi.ltr(hint))"))
        case .loginRevoked: NoticeBanner(text: "control.access.revoked")
        }
    }
}
