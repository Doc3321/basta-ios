import EponaKit
import SwiftUI

/// "הפיכה לבעלים" (`POST /v1/stall-ops/workers/{id}/owner`, the owner only): the warning
/// (owners see and do everything), how it works (a full account is promoted at once, an SMS-only
/// employee gets a partner link by SMS), an optional mobile for the link. When the
/// owner's second factor is older than 10 minutes the sheet asks for it, then sends again. On an
/// invite it shows where it went and the link to send by hand.
struct MakeOwnerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: MakeOwnerModel
    /// Called once they're an owner (`promoted`).
    var onPromoted: () -> Void
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                switch model.phase {
                case .form: form
                case .verify: verify
                case .invited: invited
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
            }
            .navigationTitle(Text("control.workerAdmin.ownerTitle \(model.name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.phase == .invited {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("action.close") { dismiss() }
                    }
                }
                if model.phase != .invited {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.cancel") { dismiss() }
                    }
                }
            }
            .sensoryFeedback(.success, trigger: copied)
        }
        .presentationDetents([.large])
    }

    // MARK: the warning, how it works, the email

    @ViewBuilder
    private var form: some View {
        Section {
            Label {
                Text("control.workerAdmin.ownerWarning")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(BrandColor.warning)
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.ink)
            Text("control.workerAdmin.ownerHow")
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section {
            TextField("control.workerAdmin.phonePlaceholder", text: $model.phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
        } header: {
            Text("control.workerAdmin.phoneLabel")
        } footer: {
            Text("control.workerAdmin.phoneHint")
        }
        Section {
            Button {
                Task {
                    if let out = await model.submit(), out.mode != .invited {
                        onPromoted()
                        dismiss()
                    }
                }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.busy { ProgressView() }
                    Text("control.workerAdmin.ownerConfirm")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(BrandColor.meadow)
            .disabled(model.busy)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    // MARK: a fresh second factor (`POST /v1/auth/reverify`)

    @ViewBuilder
    private var verify: some View {
        Section {
            if model.hasPassword {
                SecureField("field.password", text: $model.password)
                    .textContentType(.password)
            }
            TextField("deleteAccount.code", text: $model.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .environment(\.layoutDirection, .leftToRight)
            if model.hasSms {
                Button("deleteAccount.sendCode", systemImage: "message") { Task { await model.sendCode() } }
                    .autoSendCode(for: model.smsHint == nil ? "reverify" : nil) { await model.sendCode() }
                if let hint = model.smsHint {
                    Text("mfa.smsSent \(hint)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        } header: {
            Text("deleteAccount.verifyHeader")
        } footer: {
            Text(model.hasSms ? LocalizedStringKey("control.workerAdmin.verifySms") : LocalizedStringKey("control.workerAdmin.verifyApp"))
        }
        Section {
            Button {
                Task {
                    if let out = await model.verifyAndSubmit(), out.mode != .invited {
                        onPromoted()
                        dismiss()
                    }
                }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.busy { ProgressView() }
                    Text("control.workerAdmin.ownerConfirm")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(BrandColor.meadow)
            .disabled(!model.canVerify)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    // MARK: the invite went out

    @ViewBuilder
    private var invited: some View {
        Section {
            Label {
                Group {
                    if model.result?.smsSent == true {
                        Text("control.workerAdmin.invitedSms \(model.name) \(Bidi.ltr(model.result?.phoneHint ?? ""))")
                    } else {
                        Text("control.workerAdmin.invitedNoSms \(model.name)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: model.result?.smsSent == true ? "message.badge.filled.fill" : "link")
                    .foregroundStyle(BrandColor.success)
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.ink)
        }
        if let link = model.result?.link {
            Section {
                Text(verbatim: link)
                    .font(.footnote.monospaced())
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .environment(\.layoutDirection, .leftToRight)
                    .textSelection(.enabled)
                if let url = URL(string: link) {
                    ShareLink(item: url) {
                        Label("control.invite.share", systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    UIPasteboard.general.string = link
                    copied = true
                } label: {
                    Label(copied ? LocalizedStringKey("control.invite.copied") : LocalizedStringKey("control.invite.copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            } header: {
                Text("control.workerAdmin.inviteLink")
            }
        }
    }
}

/// "עובדים שנמחקו": workers deleted after they had worked, each with "שחזור" (back on the list
/// without a till PIN).
struct ArchivedWorkersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ArchivedWorkersModel
    /// Called after a restore, to refresh the employees list.
    var onRestored: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if let name = model.restored {
                    NoticeBannerText(text: Text("control.workerAdmin.restored \(name)"))
                        .listRowBackground(Color.clear)
                        .task(id: name) {
                            try? await Task.sleep(for: .seconds(4))
                            model.restored = nil
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .listRowBackground(Color.clear)
                }
                Section {
                    if let workers = model.workers {
                        if workers.isEmpty {
                            Text("control.workerAdmin.archiveEmpty")
                                .font(.subheadline)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                        ForEach(workers) { w in
                            HStack(spacing: Space.s3) {
                                WorkerFace(name: w.name, photo: nil, size: 40, id: w.id)
                                WorkerTag(name: w.name, number: w.number)
                                Spacer(minLength: Space.s2)
                                Button {
                                    Task { if await model.restore(w) { onRestored() } }
                                } label: {
                                    HStack(spacing: Space.s1) {
                                        if model.busyID == w.id {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "arrow.uturn.backward")
                                        }
                                        Text("control.workerAdmin.restore")
                                    }
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .tint(BrandColor.meadow)
                                .disabled(model.busyID != nil)
                            }
                            .frame(minHeight: 48)
                        }
                    } else if model.problem == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("control.workerAdmin.archiveHint")
                }
            }
            .navigationTitle(Text("control.workerAdmin.archiveTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.close") { dismiss() }
                }
            }
            .refreshable { await model.load() }
            .task { await model.load() }
        }
        .presentationDetents([.medium, .large])
    }
}

/// `NoticeBanner` for a line with a name in it.
struct NoticeBannerText: View {
    let text: Text

    var body: some View {
        Label {
            text
        } icon: {
            Image(systemName: "checkmark.circle.fill")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(BrandColor.ink)
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }
}
