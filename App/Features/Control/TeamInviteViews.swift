import EponaKit
import SwiftUI

// "+ הזמנת צוות" (Employees, `staff:manage`): the owner lists the people (name, phone, stand(s),
// role), pastes a list, sets how many may join and for how long, the server checks every row
// (✓ / ⚠ in plain words), then one link for the WhatsApp group (the share sheet, copy). Each
// person joins on the web join page with their own phone and an SMS code. Or an open link
// ("קישור פתוח"): how many may sign up, the stands they may pick, the role and the validity;
// people sign up on the web join page and wait for approval ("ממתינים לאישור" on Employees).
// "הזמנות צוות" lists the business's team invites: used / max, status, expiry, a fresh link,
// revoke.

enum TeamInviteCopy {
    static func bundle(_ b: TeamInviteBundle) -> LocalizedStringResource {
        switch b {
        case .stallEmployee: "control.role.stallEmployee"
        case .shiftManager: "control.role.shiftManager"
        case .branchManager: "control.role.branchManager"
        case .finance: "control.role.finance"
        case .supply: "control.role.supply"
        }
    }

    static func status(_ s: BatchInviteStatus) -> LocalizedStringResource {
        switch s {
        case .active: "control.team.status.active"
        case .full: "control.team.status.full"
        case .expired: "control.team.status.expired"
        case .revoked: "control.team.status.revoked"
        case .unknown: "control.team.status.other"
        }
    }

    static func openBundle(_ b: TeamInviteBundle) -> LocalizedStringResource {
        b == .branchManager ? "control.team.open.role.manager" : "control.team.open.role.employee"
    }

    static func person(_ s: BatchPersonStatus) -> LocalizedStringResource {
        switch s {
        case .joined: "control.team.person.joined"
        case .pending, .unknown: "control.team.person.pending"
        }
    }
}

/// The new team invite: the list, the settings, "בדיקה", then the link.
struct TeamInviteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: TeamInviteModel
    /// Called after a link was made (the Employees list reloads its workers).
    var onCreated: () -> Void = {}
    @State private var pasting = false
    @State private var triedCheck = false
    @State private var checking = false
    @State private var creating = false

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        NavigationStack {
            Group {
                if let created = model.created {
                    TeamInviteLinkView(invite: created, another: {
                        model.reset()
                        triedCheck = false
                    }, done: {
                        dismiss()
                    })
                } else {
                    form
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
        .task { await model.loadStands() }
        .sheet(isPresented: $pasting) {
            TeamPasteSheet { text in model.paste(text) }
        }
    }

    private var form: some View {
        Form {
            Section {
                Picker("control.team.mode", selection: $model.mode) {
                    Text("control.team.mode.list").tag(TeamInviteMode.list)
                    Text("control.team.mode.open").tag(TeamInviteMode.open)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("control.team.mode")
            } footer: {
                Text(model.mode == .open ? LocalizedStringKey("control.team.mode.openHint") : LocalizedStringKey("control.team.mode.listHint"))
            }
            if model.mode == .open {
                openSections
            } else {
                listSections
            }
        }
        .navigationTitle(Text("control.team.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
        }
        .onAppear { model.problem = nil }
    }

    /// The open link: how many, which stands, the role, how long; then the link.
    @ViewBuilder
    private var openSections: some View {
        Section {
            Stepper(value: Binding(get: { model.openUses }, set: { model.openUses = TeamInviteRules.clampUses($0) }),
                    in: 1...TeamInviteRules.maxPeople) {
                Text("control.team.open.uses \(model.openUses)")
                    .monospacedDigit()
            }
            Picker("control.worker.role", selection: $model.openBundle) {
                Text(TeamInviteCopy.openBundle(.stallEmployee)).tag(TeamInviteBundle.stallEmployee)
                Text(TeamInviteCopy.openBundle(.branchManager)).tag(TeamInviteBundle.branchManager)
            }
            Picker("control.team.expiry", selection: $model.expiresInDays) {
                ForEach(TeamInviteRules.expiryDays, id: \.self) { days in
                    Text("control.team.days \(days)").tag(days)
                }
            }
        } footer: {
            Text("control.team.open.usesHint")
        }
        // Open links name no stands: joiners don't pick one, the manager chooses on approval.
        if let problem = model.problem {
            Section { ProblemBanner(error: problem) }
        }
        Section {
            Button {
                creating = true
                Task {
                    if await model.create(locale: locale) != nil { onCreated() }
                    creating = false
                }
            } label: {
                HStack {
                    if creating { ProgressView() }
                    Text("control.team.create")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canCreateOpen)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("control.team.open.note")
        }
    }

    /// The list of names: rows, paste, uses and expiry, the check, then the link.
    @ViewBuilder
    private var listSections: some View {
        Section {
            Label {
                Text("control.team.lead")
            } icon: {
                AccentChip(symbol: "person.3", color: AccentHue.sky.color, size: 28)
            }
            .foregroundStyle(BrandColor.ink)
            Button { pasting = true } label: {
                Label("control.team.paste", systemImage: "list.bullet.clipboard")
            }
        }
        Section {
            ForEach($model.rows) { $row in
                TeamDraftRow(
                    row: $row, stands: model.stands, canRemove: model.rows.count > 1,
                    checked: model.checked(row.id),
                    localProblem: triedCheck && !model.checkIsCurrent && !row.isBlank
                        ? TeamInviteRules.localProblem(name: row.name, phone: row.phone) : nil
                ) {
                    withAnimation { model.remove(row.id) }
                }
            }
            .onDelete { offsets in model.remove(atOffsets: offsets) }
            if model.canAddRow {
                Button { withAnimation { model.addRow() } } label: {
                    Label("control.team.addRow", systemImage: "plus")
                }
            }
        } header: {
            Text("control.team.people \(model.filled.count)")
        } footer: {
            if model.overflow > 0 {
                Text("control.team.overflow \(model.overflow)")
            } else {
                Text("control.team.peopleHint")
            }
        }
        Section {
            Stepper(value: Binding(get: { model.uses }, set: { model.usesOverride = TeamInviteRules.clampUses($0) }),
                    in: 1...TeamInviteRules.maxPeople) {
                Text("control.team.uses \(model.uses)")
                    .monospacedDigit()
            }
            Picker("control.team.expiry", selection: $model.expiresInDays) {
                ForEach(TeamInviteRules.expiryDays, id: \.self) { days in
                    Text("control.team.days \(days)").tag(days)
                }
            }
        } footer: {
            Text("control.team.usesHint")
        }
        if let problem = model.problem {
            Section { ProblemBanner(error: problem) }
        }
        if model.checkIsCurrent, let check = model.check {
            Section {
                if check.ok {
                    Label("control.team.checkOk", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(BrandColor.success)
                } else {
                    Label("control.team.checkFix \(model.warnings)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(BrandColor.warning)
                }
            }
            .font(.subheadline.weight(.semibold))
        }
        Section {
            Button {
                triedCheck = true
                checking = true
                Task {
                    await model.runCheck(locale: locale)
                    checking = false
                }
            } label: {
                HStack {
                    if checking { ProgressView() }
                    Text("control.team.check")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glass)
            .disabled(!model.canCheck)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            Button {
                creating = true
                Task {
                    if await model.create(locale: locale) != nil { onCreated() }
                    creating = false
                }
            } label: {
                HStack {
                    if creating { ProgressView() }
                    Text("control.team.create")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canCreate)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Space.s2, leading: 0, bottom: 0, trailing: 0))
        } footer: {
            if !model.canCreate {
                Text("control.team.createHint")
            }
        }
    }
}

/// One person: name, phone (left to right), stand(s), role, and the check's ✓ / ⚠.
struct TeamDraftRow: View {
    @Binding var row: TeamInviteDraft
    let stands: [BranchOut]
    let canRemove: Bool
    let checked: BatchCheckRowOut?
    let localProblem: TeamInviteProblem?
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                TextField("control.team.name", text: $row.name)
                    .textContentType(.name)
                    .font(.body.weight(.semibold))
                if canRemove {
                    Button(action: remove) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(BrandColor.lineStrong)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("control.team.removeRow"))
                }
            }
            TextField("control.team.phone", text: $row.phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                .monospacedDigit()
            HStack(spacing: Space.s2) {
                if !stands.isEmpty {
                    Menu {
                        ForEach(stands) { b in
                            Toggle(isOn: Binding(
                                get: { row.branchIds.contains(b.id) },
                                set: { on in
                                    if on { row.branchIds.insert(b.id) } else { row.branchIds.remove(b.id) }
                                })) {
                                Text(b.name)
                            }
                        }
                    } label: {
                        Label {
                            Text(standsTitle).lineLimit(1)
                        } icon: {
                            Image(systemName: "mappin.and.ellipse")
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .menuActionDismissBehavior(.disabled)
                }
                Spacer(minLength: Space.s2)
                Picker(selection: $row.bundle) {
                    ForEach(TeamInviteBundle.allCases, id: \.self) { b in
                        Text(TeamInviteCopy.bundle(b)).tag(b)
                    }
                } label: {
                    Text("control.worker.role")
                }
                .pickerStyle(.menu)
                .font(.footnote)
            }
            mark
        }
        .padding(.vertical, Space.s1)
    }

    private var standsTitle: String {
        let names = stands.filter { row.branchIds.contains($0.id) }.map(\.name)
        if names.isEmpty { return String(localized: "control.team.pickStands") }
        if names.count == 1, let only = names.first { return only }
        return String(localized: "control.team.standsCount \(names.count)")
    }

    @ViewBuilder
    private var mark: some View {
        if let checked {
            switch TeamInviteRules.mark(checked) {
            case .ok:
                Label {
                    Text(checked.status == .existing ? LocalizedStringKey("control.team.rowExisting") : LocalizedStringKey("control.team.rowOk"))
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandColor.success)
            case .warning:
                Label {
                    Text(ProblemCopy.slug(checked.problem))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandColor.warning)
            }
        } else if let localProblem {
            Label {
                Text(ProblemCopy.slug(localProblem.rawValue))
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.caption)
            .foregroundStyle(BrandColor.warning)
        }
    }
}

/// "הדבקה מרשימה": lines like "ראובן כהן 0521234567", or CSV; from the clipboard or typed.
struct TeamPasteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let add: (String) -> Int
    @State private var text = ""

    private var count: Int { TeamPaste.parse(text).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 180)
                        .font(.body.monospacedDigit())
                    if UIPasteboard.general.hasStrings {
                        Button("control.team.fromClipboard", systemImage: "doc.on.clipboard") {
                            text = UIPasteboard.general.string ?? text
                        }
                    }
                } header: {
                    Text("control.team.pasteTitle")
                } footer: {
                    Text("control.team.pasteHint")
                }
            }
            .navigationTitle(Text("control.team.paste"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.team.pasteAdd \(count)") {
                        _ = add(text)
                        dismiss()
                    }
                    .disabled(count == 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The link to share: the text for the WhatsApp group through the share sheet, copy, the
/// expiry and who is on the list. The link shows only now (the server keeps only its hash).
struct TeamInviteLinkView: View {
    @Environment(\.fmt) private var fmt
    let invite: BatchInviteOut
    /// "רשימה נוספת" (the create flow only).
    var another: (() -> Void)? = nil
    let done: () -> Void
    @State private var copied = false

    private var shareText: String { invite.shareText ?? invite.url ?? "" }

    var body: some View {
        Form {
            Section {
                if let url = invite.url {
                    Text(verbatim: url)
                        .font(.footnote.monospaced())
                        .foregroundStyle(BrandColor.ink)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .environment(\.layoutDirection, .leftToRight)
                        .textSelection(.enabled)
                }
                if !shareText.isEmpty {
                    ShareLink(item: shareText) {
                        Label {
                            Text("control.team.share")
                        } icon: {
                            AccentChip(symbol: "square.and.arrow.up", color: BrandColor.meadow, size: 28)
                        }
                    }
                    Button {
                        UIPasteboard.general.string = shareText
                        copied = true
                    } label: {
                        Label {
                            Text(copied ? LocalizedStringKey("control.team.copied") : LocalizedStringKey("control.team.copy"))
                        } icon: {
                            AccentChip(symbol: copied ? "checkmark" : "doc.on.doc", color: AccentHue.sky.color, size: 28)
                        }
                    }
                } else {
                    Text("control.team.noLink").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
            } header: {
                Text("control.team.ready")
            } footer: {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("control.team.used \(invite.used) \(invite.maxUses)")
                    Text("control.team.expiresAt \(fmt.dateTime(invite.expiresAt))")
                }
            }
            if let text = invite.shareText, !text.isEmpty {
                Section {
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.ink)
                        .textSelection(.enabled)
                } header: {
                    Text("control.team.message")
                }
            }
            if !invite.people.isEmpty {
                Section {
                    ForEach(invite.people) { p in TeamPersonRow(person: p) }
                } header: {
                    Text("control.team.people \(invite.people.count)")
                }
            }
            if let another {
                Section {
                    Button("control.team.another", systemImage: "plus", action: another)
                }
            }
        }
        .navigationTitle(Text("control.team.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("action.done", action: done)
            }
        }
        .sensoryFeedback(.success, trigger: copied)
    }
}

/// A person on a team invite: their avatar, name and number, the phone hint, joined or waiting.
struct TeamPersonRow: View {
    @Environment(\.fmt) private var fmt
    let person: BatchInvitePersonOut

    var body: some View {
        HStack(spacing: Space.s3) {
            WorkerFace(name: person.name, photo: nil, size: 36, id: person.workerId)
            VStack(alignment: .leading, spacing: 2) {
                WorkerTag(name: person.name, number: person.number)
                if let hint = person.phoneHint, !hint.isEmpty {
                    Text(verbatim: Bidi.ltr(hint)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            ToneBadge(text: Text(TeamInviteCopy.person(person.status)), tone: TeamInviteRules.tone(person.status))
        }
        .accessibilityElement(children: .combine)
    }
}

/// "הזמנות צוות": every team invite with used / max, status and expiry; a fresh link (shown to
/// share at once) and revoke.
struct TeamInvitesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: TeamInviteModel
    var newInvite: (() -> Void)? = nil
    @State private var revoking: BatchInviteOut?

    var body: some View {
        NavigationStack {
            List {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.loadInvites() } }
                        .listRowBackground(Color.clear)
                }
                if !model.invitesLoaded {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                } else if model.invites.isEmpty {
                    EmptyState(title: "control.team.listEmpty", message: "control.team.listEmptyBody", symbol: "person.3")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(model.orderedInvites) { invite in
                        TeamInviteListRow(invite: invite)
                            .swipeActions(edge: .trailing) {
                                if TeamInviteRules.canRevoke(invite) {
                                    Button("control.team.revoke", role: .destructive) { revoking = invite }
                                }
                            }
                            .swipeActions(edge: .leading) {
                                if TeamInviteRules.canRenewLink(invite) {
                                    Button("control.team.newLink") { Task { await model.renewLink(invite.id) } }
                                        .tint(BrandColor.info)
                                }
                            }
                            .contextMenu {
                                if TeamInviteRules.canRenewLink(invite) {
                                    Button("control.team.newLink", systemImage: "link") {
                                        Task { await model.renewLink(invite.id) }
                                    }
                                }
                                if TeamInviteRules.canRevoke(invite) {
                                    Button("control.team.revoke", systemImage: "xmark.circle", role: .destructive) {
                                        revoking = invite
                                    }
                                }
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle(Text("control.team.listTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
                if let newInvite {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: newInvite) { Image(systemName: "plus") }
                            .accessibilityLabel(Text("control.team.title"))
                    }
                }
            }
            .refreshable { await model.loadInvites() }
            .task { await model.loadInvites() }
            .confirmationDialog(
                Text("control.team.revokeConfirm"),
                isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                titleVisibility: .visible
            ) {
                Button("control.team.revoke", role: .destructive) {
                    if let id = revoking?.id { Task { await model.revoke(id) } }
                    revoking = nil
                }
                Button("action.cancel", role: .cancel) { revoking = nil }
            } message: {
                Text("control.team.revokeBody")
            }
            .sheet(item: Binding(get: { model.created }, set: { if $0 == nil { model.dismissLink() } })) { invite in
                NavigationStack {
                    TeamInviteLinkView(invite: invite, done: { model.dismissLink() })
                }
            }
        }
    }
}

/// One team invite: "הצטרפו 3 מתוך 8", the status, until when, and who is still waiting.
struct TeamInviteListRow: View {
    @Environment(\.fmt) private var fmt
    let invite: BatchInviteOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            AccentChip(symbol: "link", color: invite.status == .active ? AccentHue.sky.color : BrandColor.inkMuted, size: 36)
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    Text("control.team.used \(invite.used) \(invite.maxUses)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                        .monospacedDigit()
                    ToneBadge(text: Text(TeamInviteCopy.status(invite.status)), tone: TeamInviteRules.tone(invite.status))
                }
                if invite.isOpen {
                    Text("control.team.open.badge \(invite.awaiting ?? 0)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                }
                Text("control.team.expiresAt \(fmt.dateTime(invite.expiresAt))")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                let names = invite.people.map(\.name)
                if !names.isEmpty {
                    Text(verbatim: names.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }
}
