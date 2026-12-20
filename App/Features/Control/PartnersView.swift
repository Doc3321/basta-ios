import EponaKit
import SwiftUI

/// "שותפים" (More → team, owners only; the web's `/ops/partners`): the business's owners ("את/ה"
/// for you, the joined date), the partner invites still open (resend, cancel), "הוספת שותף/ה"
/// (name + mobile → a link by SMS, also shown to copy or share) and taking owner rights away
/// (down to a manager, or out of the business). Owner changes ask for a fresh second factor first.
struct PartnersView: View {
    @Environment(AppModel.self) private var app
    @State private var model: PartnersModel?
    @State private var adding: Adding?
    @State private var removing: PartnerOut?

    /// The add sheet's model, identified for `.sheet(item:)`.
    struct Adding: Identifiable {
        let id = UUID()
        let model: AddPartnerModel
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(Text("partners.title"))
        .task {
            if model == nil {
                model = PartnersModel(api: app.api, hasPassword: app.session.me?.user.hasPassword ?? true,
                                      hasSms: app.session.hasSms)
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: PartnersModel) -> some View {
        @Bindable var model = model
        List {
            if let notice = model.notice {
                NoticeBannerText(text: noticeText(notice))
                    .listRowBackground(Color.clear)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        model.notice = nil
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            Section {
                Text("partners.lead")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    adding = Adding(model: AddPartnerModel(
                        api: app.api, locale: AppLocale.current.rawValue,
                        hasPassword: app.session.me?.user.hasPassword ?? true,
                        hasSms: app.session.hasSms))
                } label: {
                    Label("partners.add", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .tint(BrandColor.meadow)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section("partners.owners") {
                if let owners = model.data?.owners {
                    ForEach(owners) { owner in ownerRow(owner, model: model) }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            Section {
                if let invites = model.data?.invites {
                    if invites.isEmpty {
                        Text("partners.empty")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(invites) { invite in inviteRow(invite, model: model) }
                }
            } header: {
                Text("partners.pending")
            } footer: {
                Text("partners.pendingHint")
            }
        }
        .refreshable { await model.load() }
        .sheet(item: $adding, onDismiss: { Task { await model.load() } }) { add in
            AddPartnerSheet(model: add.model)
        }
        .sheet(item: $model.sent) { sent in
            NavigationStack {
                Form { PartnerLinkSection(sent: sent) }
                    .navigationTitle(Text("partners.sentTitle"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("action.close") { model.sent = nil }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(get: { model.verify.asking }, set: { if !$0 { model.verify.dismiss() } })) {
            ReverifySheet(step: model.verify)
        }
        .confirmationDialog(
            Text("partners.removeTitle \(removing?.name ?? "")"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { owner in
            Button("partners.toManager") { Task { await model.remove(owner, to: .manager) } }
            Button("partners.toRemove", role: .destructive) { Task { await model.remove(owner, to: .remove) } }
            Button("action.cancel", role: .cancel) {}
        } message: { owner in
            Text("partners.removeBody \(owner.name)")
        }
    }

    private func ownerRow(_ owner: PartnerOut, model: PartnersModel) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: "person.2.fill")
                .foregroundStyle(BrandColor.meadow)
                .frame(width: 40, height: 40)
                .background(BrandColor.meadow.opacity(0.12), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(owner.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    if owner.you {
                        Text("partners.you")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(BrandColor.meadow.opacity(0.15), in: .capsule)
                    }
                }
                Group {
                    if let email = owner.email {
                        Text(verbatim: Bidi.ltr(email))
                    } else if let phone = owner.phone {
                        Text(verbatim: Bidi.ltr(PhoneText.format(phone)))
                    } else {
                        Text("partners.noEmail")
                    }
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                Text("partners.joined \(JerusalemTime.shortDate(JerusalemTime.day(of: owner.joinedAt)))")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
        }
        .frame(minHeight: 56)
        .swipeActions(edge: .trailing) {
            if !owner.you {
                Button("partners.removeOpen", systemImage: "person.badge.minus") { removing = owner }
                    .tint(BrandColor.danger)
            }
        }
        .contextMenu {
            if !owner.you {
                Button("partners.removeOpen", systemImage: "person.badge.minus", role: .destructive) { removing = owner }
            }
        }
    }

    private func inviteRow(_ invite: PartnerInviteOut, model: PartnersModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(invite.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                if invite.expired {
                    Text("partners.expired")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            Text(verbatim: Bidi.ltr(PhoneText.format(invite.phone)))
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            Text("partners.sentAt \(JerusalemTime.shortDate(JerusalemTime.day(of: invite.sentAt)))")
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            HStack(spacing: Space.s2) {
                Button {
                    Task { await model.resend(invite) }
                } label: {
                    HStack(spacing: Space.s1) {
                        if model.busyID == invite.id { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        Text("partners.resend")
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(.glass)
                .tint(BrandColor.meadow)
                Button("partners.cancelInvite", systemImage: "xmark", role: .destructive) {
                    Task { await model.cancel(invite) }
                }
                .buttonStyle(.glass)
            }
            .disabled(model.busyID != nil)
        }
        .padding(.vertical, Space.s1)
    }

    private func noticeText(_ notice: PartnersModel.Notice) -> Text {
        switch notice {
        case .cancelled: Text("partners.cancelled")
        case .resent(let name): Text("partners.resent \(name)")
        case .manager(let name): Text("partners.removedManager \(name)")
        case .removed(let name): Text("partners.removedOut \(name)")
        }
    }
}

/// "הוספת שותף/ה": name + mobile, what a partner gets, then the link that went out.
struct AddPartnerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AddPartnerModel

    var body: some View {
        NavigationStack {
            Form {
                switch model.phase {
                case .form: form
                case .sent:
                    if let sent = model.result { PartnerLinkSection(sent: sent) }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
            }
            .navigationTitle(Text(model.phase == .sent
                ? LocalizedStringKey("partners.sentTitle") : LocalizedStringKey("partners.addTitle")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.phase == .sent {
                    ToolbarItem(placement: .confirmationAction) { Button("action.close") { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                }
            }
            .sheet(isPresented: Binding(get: { model.verify.asking }, set: { if !$0 { model.verify.dismiss() } })) {
                ReverifySheet(step: model.verify)
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var form: some View {
        Section {
            TextField("partners.name", text: $model.name)
                .textContentType(.name)
            TextField("partners.phonePlaceholder", text: $model.phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
        } footer: {
            Text("partners.phoneHint")
        }
        Section {
            Label {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("partners.what").font(.subheadline.weight(.semibold))
                    Text("partners.whatBody").font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.shield.fill").foregroundStyle(BrandColor.warning)
            }
            .foregroundStyle(BrandColor.ink)
            Text("partners.how")
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section {
            Button {
                Task { await model.submit() }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.busy { ProgressView() }
                    Text("partners.send")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(BrandColor.meadow)
            .disabled(!model.canSend)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }
}

/// The link that went out: whether the text was sent, then copy and share (never a dead end).
struct PartnerLinkSection: View {
    let sent: PartnerInviteSentOut
    @State private var copied = false

    var body: some View {
        Section {
            Label {
                Group {
                    if sent.smsSent {
                        Text("partners.sentBody \(sent.invite.name) \(Bidi.ltr(String(sent.invite.phone.suffix(2))))")
                    } else {
                        Text("partners.notSentBody \(sent.invite.name)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: sent.smsSent ? "message.badge.filled.fill" : "link")
                    .foregroundStyle(BrandColor.success)
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.ink)
        }
        Section {
            Text(verbatim: sent.url)
                .font(.footnote.monospaced())
                .foregroundStyle(BrandColor.ink)
                .lineLimit(2)
                .truncationMode(.middle)
                .environment(\.layoutDirection, .leftToRight)
                .textSelection(.enabled)
            if let url = URL(string: sent.url) {
                ShareLink(item: url) {
                    Label("partners.share", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                UIPasteboard.general.string = sent.url
                copied = true
            } label: {
                Label(copied ? LocalizedStringKey("partners.copied") : LocalizedStringKey("partners.copy"),
                      systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        } header: {
            Text("partners.link")
        }
        .sensoryFeedback(.success, trigger: copied)
    }
}

/// A fresh second factor before an owner change: password (when the account has one) + a code.
struct ReverifySheet: View {
    @Bindable var step: ReverifyStep

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if step.hasPassword {
                        SecureField("field.password", text: $step.password)
                            .textContentType(.password)
                    }
                    TextField("deleteAccount.code", text: $step.code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .environment(\.layoutDirection, .leftToRight)
                    if step.hasSms {
                        Button("deleteAccount.sendCode", systemImage: "message") { Task { await step.sendCode() } }
                            .autoSendCode(for: step.smsHint == nil ? "reverify" : nil) { await step.sendCode() }
                        if let hint = step.smsHint {
                            Text("mfa.smsSent \(hint)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                } header: {
                    Text("deleteAccount.verifyHeader")
                } footer: {
                    Text("partners.verifyHint")
                }
                if let problem = step.problem {
                    Section { ProblemBanner(error: problem) }
                }
                Section {
                    Button {
                        Task { await step.confirm() }
                    } label: {
                        HStack(spacing: Space.s2) {
                            if step.busy { ProgressView() }
                            Text("partners.verifyConfirm")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(BrandColor.meadow)
                    .disabled(!step.canVerify)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle(Text("deleteAccount.verifyHeader"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { step.dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
