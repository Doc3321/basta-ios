import EponaKit
import SwiftUI

/// "קהילת הצוות" (the web's `/team` and `/station/team`, `components/team/TeamFeed.tsx`): one feed
/// for the business's workers, managers and owners. Posts, shout-outs to a colleague, replies
/// and quick reactions; text is plain and shown as text. Owners and `staff:manage` pin and
/// remove anything, everyone removes their own (the API says which, per post). Pushed from More
/// (managers), the station's toolbar (employees) and `/team` / `/station/team` links.
struct TeamFeedView: View {
    @Environment(AppModel.self) private var app
    @State private var model: TeamFeedModel?
    @State private var composing = false
    @State private var notice: LocalizedStringResource?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Backdrop())
        .navigationTitle(Text("team.title"))
        .task {
            if model == nil { model = TeamFeedModel(api: app.api) }
            // New posts and replies every 30 s while the feed is open (like the web).
            while !Task.isCancelled {
                await model?.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder
    private func content(_ model: TeamFeedModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s4) {
                Text("team.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if let notice {
                    NoticeBanner(text: notice)
                        .task(id: String(describing: notice)) {
                            try? await Task.sleep(for: NoticeTiming.dwell)
                            self.notice = nil
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if model.feed == nil, model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                } else if model.feed != nil, model.posts.isEmpty {
                    EmptyState(title: "team.emptyTitle", message: "team.emptyBody", symbol: "person.3")
                }
                ForEach(model.posts) { post in
                    TeamPostCard(post: post, model: model) { notice = "team.removed" }
                }
                if model.nextCursor != nil {
                    Button {
                        Task { await model.loadMore() }
                    } label: {
                        HStack(spacing: Space.s2) {
                            if model.loadingMore { ProgressView() }
                            Text("team.more")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    .disabled(model.loadingMore)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, 96)
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await model.load() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The one primary action, floating over the feed.
            Button {
                composing = true
            } label: {
                Label("team.composer.label", systemImage: "square.and.pencil")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.glassProminent)
            .disabled(model.feed == nil)
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s2)
        }
        .sheet(isPresented: $composing) {
            TeamComposerSheet(model: model) { notice = "team.composer.posted" }
        }
    }
}

/// How long ago, the way the feed says it ("לפני 5 דק׳"), then the date.
struct TeamAgeText: View {
    @Environment(\.fmt) private var fmt
    let date: Date

    var body: some View {
        switch TeamLogic.age(date) {
        case .now: Text("team.age.now")
        case .minutes(let n): Text("team.age.minutes \(n)")
        case .hours(let n): Text("team.age.hours \(n)")
        case .days(let n): Text("team.age.days \(n)")
        case .date: Text(verbatim: fmt.dateTime(date))
        }
    }
}

/// A person's name as the feed shows it (the system's posts and people who left by role).
enum TeamCopy {
    static func name(_ person: TeamPersonOut) -> String {
        switch person.role {
        case .system: String(localized: "team.system")
        case .gone: String(localized: "team.gone")
        default: person.name.isEmpty ? String(localized: "team.gone") : person.name
        }
    }

    static func role(_ role: TeamRole) -> LocalizedStringKey {
        switch role {
        case .owner: "team.role.owner"
        case .manager: "team.role.manager"
        case .system: "team.role.system"
        case .gone: "team.role.gone"
        case .worker, .unknown: "team.role.worker"
        }
    }

    static func reaction(_ reaction: TeamReaction) -> String {
        switch reaction {
        case .clap: String(localized: "team.reaction.clap")
        case .heart: String(localized: "team.reaction.heart")
        case .fire: String(localized: "team.reaction.fire")
        case .muscle: String(localized: "team.reaction.muscle")
        case .flower, .unknown: String(localized: "team.reaction.flower")
        }
    }
}

/// A round initial (or the system's trophy) for a post or a reply.
private struct TeamAvatar: View {
    let person: TeamPersonOut
    var size: CGFloat = 40

    var body: some View {
        Group {
            if person.role == .system {
                Image(systemName: "trophy.fill")
                    .foregroundStyle(BrandColor.gallopInk)
                    .frame(width: size, height: size)
                    .background(BrandColor.gallopSoft, in: .circle)
            } else {
                Text(verbatim: String(TeamCopy.name(person).prefix(1)))
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(person.role == .owner ? BrandColor.gallopInk : BrandColor.meadow)
                    .frame(width: size, height: size)
                    .background(person.role == .owner ? BrandColor.gallopSoft : BrandColor.meadowSoft, in: .circle)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One post: who and when, the shout-out, the text (as text), reactions, pin / remove where the
/// API allows, and the replies.
private struct TeamPostCard: View {
    let post: TeamPostOut
    let model: TeamFeedModel
    let removed: () -> Void
    @State private var confirmRemove = false

    var body: some View {
        Card {
            header
            if post.kind == .shoutout, let shout = post.shout {
                Label {
                    Text("team.shoutTo \(TeamCopy.name(shout))")
                } icon: {
                    Image(systemName: "hands.clap")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.gallopInk)
                .padding(.horizontal, Space.s3)
                .padding(.vertical, Space.s1)
                .background(BrandColor.gallopSoft, in: .capsule)
            }
            Text(verbatim: post.body)
                .font(.body)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            reactions
            TeamComments(post: post, model: model)
        }
        .confirmationDialog("team.removeConfirm", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("team.remove", role: .destructive) {
                Task { if await model.remove(post) { removed() } }
            }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            TeamAvatar(person: post.author)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(verbatim: TeamCopy.name(post.author))
                        .font(.headline)
                        .foregroundStyle(BrandColor.ink)
                        .lineLimit(1)
                    if TeamLogic.showsRoleBadge(post.author.role) {
                        Text(TeamCopy.role(post.author.role))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, Space.s2)
                            .padding(.vertical, 2)
                            .background(post.author.role == .owner ? BrandColor.gallopSoft : BrandColor.surfaceSunken, in: .capsule)
                            .foregroundStyle(BrandColor.ink)
                    }
                }
                HStack(spacing: Space.s1) {
                    TeamAgeText(date: post.createdAt)
                    Text(verbatim: "·")
                    if let branch = post.branchName {
                        Text(verbatim: branch)
                    } else {
                        Text("team.everyone")
                    }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if post.pinned {
                Label("team.pinned", systemImage: "pin.fill")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(BrandColor.info)
                    .frame(width: 32, height: 32)
                    .accessibilityLabel(Text("team.pinned"))
            }
            if post.canPin || post.canDelete {
                Menu {
                    if post.canPin {
                        Button {
                            Task { await model.pin(post) }
                        } label: {
                            Label(post.pinned ? LocalizedStringKey("team.unpin") : LocalizedStringKey("team.pin"),
                                  systemImage: post.pinned ? "pin.slash" : "pin")
                        }
                    }
                    if post.canDelete {
                        Button(role: .destructive) {
                            confirmRemove = true
                        } label: {
                            Label("team.remove", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .disabled(model.busy.contains(post.id))
                .accessibilityLabel(Text("team.actions"))
            }
        }
    }

    private var reactions: some View {
        let current = model.reactions(for: post)
        return HStack(spacing: Space.s2) {
            ForEach(TeamLogic.reactions, id: \.self) { r in
                let n = current.reactions[r.rawValue] ?? 0
                let on = current.myReactions.contains(r)
                Button {
                    Task { await model.react(post, r) }
                } label: {
                    HStack(spacing: 2) {
                        Text(verbatim: TeamLogic.emoji(r))
                        if n > 0 {
                            Text(verbatim: String(n))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, Space.s2)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(on ? BrandColor.meadowSoft : BrandColor.surfaceSunken, in: .capsule)
                    .overlay(Capsule().strokeBorder(on ? BrandColor.meadow : Color.clear, lineWidth: 1))
                    .foregroundStyle(BrandColor.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: TeamCopy.reaction(r)))
                .accessibilityValue(Text(verbatim: String(n)))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("team.react"))
    }
}

/// The latest replies (all of them on request), each removable where the API allows, and the
/// reply field.
private struct TeamComments: View {
    let post: TeamPostOut
    let model: TeamFeedModel

    var body: some View {
        let rows = model.comments(for: post)
        let hidden = TeamLogic.hiddenComments(post, shown: rows.count)
        VStack(alignment: .leading, spacing: Space.s2) {
            if hidden > 0 && !model.showsAllComments(post) {
                Button {
                    Task { await model.showAllComments(post) }
                } label: {
                    Label("team.comments.showAll \(post.commentsCount)", systemImage: "bubble.left.and.bubble.right")
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(BrandColor.meadow)
            }
            ForEach(rows) { c in
                HStack(alignment: .top, spacing: Space.s2) {
                    TeamAvatar(person: c.author, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Space.s1) {
                            Text(verbatim: TeamCopy.name(c.author)).font(.footnote.weight(.semibold))
                            TeamAgeText(date: c.createdAt)
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                        Text(verbatim: c.body)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(BrandColor.ink)
                    .padding(Space.s2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                    .accessibilityElement(children: .combine)
                    if c.canDelete {
                        Button {
                            Task { await model.removeComment(c, on: post) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.footnote)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(BrandColor.inkMuted)
                        .accessibilityLabel(Text("team.comments.remove"))
                    }
                }
            }
            HStack(spacing: Space.s2) {
                TextField("team.comments.placeholder", text: Binding(
                    get: { model.replies[post.id] ?? "" },
                    set: { model.replies[post.id] = String($0.prefix(TeamLogic.maxComment)) }),
                          axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s2)
                    .frame(minHeight: 44)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                Button {
                    Task { await model.reply(post) }
                } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .disabled(!model.canReply(post))
                .accessibilityLabel(Text("team.comments.send"))
            }
        }
    }
}

/// "פוסט חדש": a post or a shout-out to a colleague, for the whole team or one of my stands.
private struct TeamComposerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: TeamFeedModel
    let posted: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("team.composer.kind", selection: $model.kind) {
                        Text("team.composer.post").tag(TeamPostKind.post)
                        Text("team.composer.shoutout").tag(TeamPostKind.shoutout)
                    }
                    .pickerStyle(.segmented)
                    if model.kind == .shoutout {
                        Picker("team.composer.who", selection: $model.colleague) {
                            Text("team.composer.whoPick").tag(UUID?.none)
                            ForEach((model.people ?? []).filter { $0.userId != nil }, id: \.self) { p in
                                Text(verbatim: p.name).tag(p.userId)
                            }
                        }
                    }
                }
                Section {
                    TextField(model.kind == .shoutout ? LocalizedStringKey("team.composer.shoutoutPlaceholder")
                                                      : LocalizedStringKey("team.composer.placeholder"),
                              text: Binding(get: { model.body }, set: { model.body = String($0.prefix(TeamLogic.maxPost)) }),
                              axis: .vertical)
                        .lineLimit(3...10)
                        .accessibilityLabel(Text("team.composer.label"))
                }
                Section {
                    Picker("team.composer.audience", selection: $model.branch) {
                        Text("team.composer.everyone").tag(UUID?.none)
                        ForEach(model.feed?.branches ?? []) { b in
                            Text(verbatim: b.name).tag(UUID?.some(b.id))
                        }
                    }
                }
                if let problem = model.postProblem {
                    Section { ProblemBanner(error: problem) }
                }
            }
            .navigationTitle(Text("team.composer.label"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("team.composer.send", systemImage: "paperplane") {
                        Task {
                            if await model.post() {
                                posted()
                                dismiss()
                            }
                        }
                    }
                    .disabled(!model.canPost)
                }
            }
            .task(id: model.kind) {
                if model.kind == .shoutout { await model.loadPeople() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
