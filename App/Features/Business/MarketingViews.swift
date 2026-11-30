import EponaKit
import SwiftUI

// Marketing: broadcasts (composer + history), the occasion calendar, and "Where are we today".

// MARK: broadcasts

struct BroadcastsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: BroadcastsModel
    @State private var composing = false

    var body: some View {
        let caps = app.session.capabilities
        List {
            if let problem = model.problem, !composing {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let setup = model.setup {
                Section {
                    HStack(spacing: Space.s2) {
                        StatPill(title: "broadcasts.optedIn", value: String(setup.audience.optedIn))
                        StatPill(title: "broadcasts.recent", value: String(setup.audience.recentBuyers))
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    SendCheckRow(check: setup.now, settings: setup.settings)
                    if !setup.enabled {
                        Text("broadcasts.off").font(.footnote).foregroundStyle(BrandColor.warning)
                    }
                }
            }
            Section("broadcasts.history") {
                if model.history.isEmpty {
                    Text("broadcasts.none").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.history) { b in
                    BroadcastRow(broadcast: b)
                        .swipeActions {
                            if b.status == .scheduled && caps.permissions.contains("clients:write") {
                                Button("broadcasts.cancel", systemImage: "xmark", role: .destructive) { Task { await model.cancel(b) } }
                            }
                        }
                }
            }
        }
        .navigationTitle(Text("hub.broadcasts"))
        .toolbar {
            if caps.permissions.contains("clients:write") {
                ToolbarItem(placement: .primaryAction) {
                    Button("broadcasts.new", systemImage: "square.and.pencil") { composing = true }
                        .disabled(model.setup?.enabled == false)
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(isPresented: $composing) {
            NavigationStack {
                BroadcastComposer(model: model, canDraft: caps.permissions.contains("ai:use")) { composing = false }
            }
        }
    }
}

/// "Sending is paused now (quiet hours / Shabbat) until …", or "good time to send".
struct SendCheckRow: View {
    @Environment(\.fmt) private var fmt
    let check: SendCheckOut
    var settings: BroadcastSettingsOut? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Space.s2) {
            Image(systemName: check.allowed ? "checkmark.circle.fill" : (check.block == .shabbat ? "moon.stars.fill" : "moon.zzz.fill"))
                .foregroundStyle(check.allowed ? BrandColor.success : BrandColor.warning)
            VStack(alignment: .leading, spacing: 2) {
                if check.allowed {
                    Text("broadcasts.okNow")
                } else if check.block == .shabbat {
                    Text("broadcasts.shabbat")
                } else {
                    Text("broadcasts.quiet")
                }
                if !check.allowed, let next = check.nextAllowed {
                    Text("broadcasts.nextAllowed \(fmt.dateTime(next))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if !check.allowed && check.overridable {
                    Text("broadcasts.urgentHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

struct BroadcastRow: View {
    @Environment(\.fmt) private var fmt
    let broadcast: BroadcastOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack {
                Text(broadcast.body).font(.subheadline).lineLimit(2).foregroundStyle(BrandColor.ink)
                Spacer()
                ToneBadge(text: Text(BroadcastCopy.status(broadcast.status)), tone: StatusTone.broadcast(broadcast.status))
            }
            HStack(spacing: Space.s3) {
                if let at = broadcast.sentAt ?? broadcast.sendAt {
                    Text(fmt.dateTime(at))
                }
                Label(String(broadcast.stats.recipients ?? 0), systemImage: "person.2")
                if let n = broadcast.stats.whatsapp, n > 0 { Label(String(n), systemImage: "message") }
                if let n = broadcast.stats.sms, n > 0 { Label(String(n), systemImage: "text.bubble") }
                if let n = broadcast.stats.push, n > 0 { Label(String(n), systemImage: "bell") }
                if broadcast.aiDrafted { Image(systemName: "sparkles").accessibilityLabel(Text("broadcasts.aiDrafted")) }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

enum BroadcastCopy {
    static func status(_ s: BroadcastStatus) -> LocalizedStringResource {
        switch s {
        case .draft: "broadcasts.status.draft"
        case .scheduled: "broadcasts.status.scheduled"
        case .sending: "broadcasts.status.sending"
        case .sent: "broadcasts.status.sent"
        case .cancelled: "broadcasts.status.cancelled"
        case .failed: "broadcasts.status.failed"
        case .unknown: "broadcasts.status.draft"
        }
    }

    static func channel(_ c: String) -> LocalizedStringResource {
        switch c {
        case "push": "broadcasts.channel.push"
        case "whatsapp": "broadcasts.channel.whatsapp"
        default: "broadcasts.channel.sms"
        }
    }

    static func field(_ f: String) -> LocalizedStringResource {
        switch f {
        case "item": "broadcasts.field.item"
        case "count": "broadcasts.field.count"
        case "until": "broadcasts.field.until"
        case "deadline": "broadcasts.field.deadline"
        default: "broadcasts.field.occasion"
        }
    }
}

/// The composer: quick templates, an AI draft (credits), audience, channels, now or later, with
/// the API's verdict on the time (quiet hours, Shabbat) shown before sending.
struct BroadcastComposer: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: BroadcastsModel
    let canDraft: Bool
    let done: () -> Void
    @State private var quick: QuickMessage?

    var body: some View {
        Form {
            if let setup = model.setup, !setup.quick.isEmpty {
                Section("broadcasts.quick") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s2) {
                            ForEach(setup.quick) { q in
                                Button {
                                    quick = q
                                    model.use(q)
                                } label: {
                                    Text(BroadcastText.fill(q.text(fmt.locale), values: [:]))
                                        .font(.footnote)
                                        .lineLimit(2)
                                        .frame(width: 170, alignment: .leading)
                                        .padding(Space.s2)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(quick?.kind == q.kind ? .regular.tint(BrandColor.meadow.opacity(0.3)).interactive() : .regular.interactive(), in: .rect(cornerRadius: Radius.md))
                            }
                        }
                        .padding(.vertical, Space.s1)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                    if let quick {
                        ForEach(quick.fields, id: \.self) { field in
                            TextField(String(localized: BroadcastCopy.field(field)), text: Binding(
                                get: { model.values[field] ?? "" },
                                set: { v in
                                    model.values[field] = v
                                    model.use(quick)
                                }))
                            .keyboardType(field == "count" ? .numberPad : .default)
                        }
                    }
                }
            }
            Section {
                TextField("broadcasts.message", text: $model.body, axis: .vertical)
                    .lineLimit(3...8)
                if canDraft {
                    Button {
                        Task { await model.aiDraft() }
                    } label: {
                        HStack {
                            if model.drafting { ProgressView().controlSize(.small) } else { Image(systemName: "sparkles") }
                            Text("broadcasts.aiDraft")
                        }
                    }
                    .disabled(model.drafting)
                }
            } header: {
                Text("broadcasts.messageHeader")
            } footer: {
                if canDraft { Text("broadcasts.aiHint") }
            }
            Section("broadcasts.audience") {
                Picker("broadcasts.audience", selection: $model.audience) {
                    Text("broadcasts.audience.all \(model.setup?.audience.optedIn ?? 0)").tag(BroadcastAudience.all)
                    Text("broadcasts.audience.recent \(model.setup?.audience.recentBuyers ?? 0)").tag(BroadcastAudience.recentBuyers)
                    if let tags = model.setup?.audience.tags, !tags.isEmpty {
                        Text("broadcasts.audience.tag").tag(BroadcastAudience.tag)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if model.audience == .tag, let tags = model.setup?.audience.tags {
                    Picker("broadcasts.tag", selection: $model.tag) {
                        Text("broadcasts.pickTag").tag("")
                        ForEach(tags.keys.sorted(), id: \.self) { t in Text(verbatim: "\(t) (\(tags[t] ?? 0))").tag(t) }
                    }
                }
            }
            Section("broadcasts.channels") {
                ForEach(BroadcastText.allChannels, id: \.self) { c in
                    Toggle(isOn: Binding(
                        get: { model.channels.contains(c) },
                        set: { on in if on { model.channels.insert(c) } else { model.channels.remove(c) } })) {
                        Text(BroadcastCopy.channel(c))
                    }
                }
            }
            Section {
                Toggle("broadcasts.later", isOn: $model.later)
                if model.later {
                    DatePicker("broadcasts.when", selection: $model.sendAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, JerusalemTime.zone)
                }
                if let check = model.check {
                    SendCheckRow(check: check)
                    if BroadcastText.needsUrgent(check) && !model.later {
                        Toggle("broadcasts.urgent", isOn: $model.urgent)
                    }
                }
            } header: {
                Text("broadcasts.timing")
            }
            if let preview = model.preview {
                Section("broadcasts.preview") {
                    Text("broadcasts.reach \(preview.recipients)").font(.subheadline)
                    Text(preview.smsText).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    Text("broadcasts.segments \(preview.segments)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("broadcasts.new"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { done() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { if await model.send() != nil { done() } }
                } label: {
                    if model.busy { ProgressView() } else { Text(model.later ? LocalizedStringKey("broadcasts.schedule") : LocalizedStringKey("broadcasts.send")) }
                }
                .disabled(!sendable || model.busy)
            }
        }
        .task(id: previewKey) {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { await model.refreshPreview() }
        }
    }

    /// Shabbat blocks outright; quiet hours need "urgent" for a send now.
    private var sendable: Bool {
        guard model.canSend else { return false }
        guard let check = model.check else { return true }
        if BroadcastText.blocked(check) { return false }
        if BroadcastText.needsUrgent(check) && !model.later { return model.urgent }
        return true
    }

    private var previewKey: String {
        var parts: [String] = [model.body, model.audience.rawValue, model.tag]
        parts.append(model.later ? String(model.sendAt.timeIntervalSince1970) : "now")
        parts.append(model.urgent ? "urgent" : "")
        parts.append(model.channels.sorted().joined(separator: ","))
        return parts.joined(separator: "|")
    }
}

// MARK: occasion calendar

struct CampaignsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: CampaignsModel
    let broadcasts: BroadcastsModel
    @State private var composing = false

    var body: some View {
        let canSend = app.session.capabilities.permissions.contains("clients:write")
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if model.loaded && model.upcoming.isEmpty {
                Text("campaigns.none").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(model.upcoming) { c in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(c.name(fmt.locale)).font(.headline)
                        Spacer()
                        Text(fmt.day(c.date)).font(.subheadline).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                    HStack(spacing: Space.s2) {
                        ToneBadge(text: Text("campaigns.daysLeft \(c.daysLeft)"), tone: c.reminderWindow ? .warning : .info)
                        if c.reminderWindow { ToneBadge(text: Text("campaigns.timeToAct"), tone: .warning) }
                    }
                    Text(c.idea(fmt.locale)).font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    HStack(spacing: Space.s2) {
                        if canSend && c.actions.contains(where: { $0.kind == .broadcast }) {
                            Button("campaigns.message", systemImage: "megaphone") {
                                broadcasts.reset()
                                broadcasts.start(occasion: c.key, name: c.name(fmt.locale))
                                composing = true
                            }
                            .buttonStyle(.glassProminent)
                        }
                        ForEach(c.actions.filter { $0.kind != .broadcast }, id: \.href) { a in
                            Button {
                                openWeb(a.href)
                            } label: {
                                Text(a.kind == .preorders ? LocalizedStringKey("campaigns.preorders") : LocalizedStringKey("campaigns.landing"))
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, Space.s1)
                .swipeActions {
                    if canSend {
                        Button("campaigns.dismiss", systemImage: "eye.slash") { Task { await model.dismiss(c) } }
                    }
                }
            }
        }
        .navigationTitle(Text("hub.campaigns"))
        .refreshable { await model.load() }
        .task {
            await model.load()
            if broadcasts.setup == nil { await broadcasts.load() }
        }
        .sheet(isPresented: $composing) {
            NavigationStack {
                BroadcastComposer(model: broadcasts, canDraft: app.session.capabilities.permissions.contains("ai:use")) { composing = false }
            }
        }
    }

    @Environment(\.openURL) private var openURL

    /// The calendar's actions are web office paths ("/shop/settings?preorder=…").
    private func openWeb(_ href: String) {
        guard href.hasPrefix("/"), !href.hasPrefix("//"),
              let url = URL(string: href, relativeTo: app.environment.officeWeb)
        else { return }
        openURL(url.absoluteURL)
    }
}

// MARK: where are we today

/// Today's places and hours, "we're here now", and a simple change to today's hours. The weekly
/// editor stays on the web.
struct StallTodayView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StallTodayModel
    @State private var place: UUID?
    @State private var typedPlace = ""
    @State private var until = Date().addingTimeInterval(3 * 3600)
    @State private var useUntil = false
    @State private var editing = false
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(6 * 3600)

    var body: some View {
        Form {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let setup = model.setup {
                Section("stallToday.now") {
                    HStack {
                        Image(systemName: setup.status.open ? "storefront.fill" : "moon.zzz")
                            .foregroundStyle(setup.status.open ? BrandColor.success : BrandColor.inkMuted)
                        if let current = setup.status.current {
                            Text("stallToday.openAt \(current.place.name) \(fmt.clock(current.endsAt))")
                        } else if let next = setup.status.next {
                            Text("stallToday.next \(next.place.name) \(fmt.dateTime(next.startsAt))")
                        } else {
                            Text("stallToday.closed")
                        }
                    }
                    if let closure = setup.status.closure {
                        Group {
                            if closure.holiday {
                                Text("stallToday.holiday \((fmt.locale == .en ? closure.holidayNameEn : closure.holidayNameHe) ?? "")")
                            } else {
                                Text("stallToday.closedToday")
                            }
                        }
                        .foregroundStyle(BrandColor.warning)
                    }
                }
                Section("stallToday.todayHours") {
                    if setup.status.today.isEmpty {
                        Text("stallToday.noHours").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(setup.status.today, id: \.startsAt) { o in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(o.place.name)
                                if let address = o.place.address { Text(address).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                            }
                            Spacer()
                            Text(Bidi.ltr(JerusalemTime.clock(o.startsAt) + "–" + JerusalemTime.clock(o.endsAt))).monospacedDigit()
                        }
                    }
                    if let change = model.todayChange {
                        Button("stallToday.undo", systemImage: "arrow.uturn.backward", role: .destructive) {
                            Task { await model.undoToday() }
                        }
                        .disabled(model.busy)
                        .accessibilityHint(Text(change.kind == "closed" ? LocalizedStringKey("stallToday.closedToday") : LocalizedStringKey("stallToday.specialToday")))
                    }
                    Button("stallToday.editToday", systemImage: "clock.badge") { editing = true }
                }
                Section {
                    if setup.live.on {
                        Label {
                            Text("stallToday.liveAt \(setup.live.place?.name ?? "")")
                        } icon: {
                            LiveDot()
                        }
                        if let u = setup.live.until {
                            Text("stallToday.liveUntil \(fmt.clock(u))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        Button("stallToday.stopLive", systemImage: "stop.circle", role: .destructive) {
                            Task { await model.stopLive() }
                        }
                        .disabled(model.busy)
                    } else {
                        placePicker(setup)
                        Toggle("stallToday.untilToggle", isOn: $useUntil)
                        if useUntil {
                            DatePicker("stallToday.until", selection: $until, displayedComponents: .hourAndMinute)
                                .environment(\.timeZone, JerusalemTime.zone)
                        }
                        Button {
                            Task {
                                await model.goLive(place: place, name: typedPlace, until: useUntil ? StallTodayModel.hhmm(until) : nil)
                            }
                        } label: {
                            Label("stallToday.goLive", systemImage: "dot.radiowaves.left.and.right").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(model.busy || (place == nil && typedPlace.trimmingCharacters(in: .whitespaces).isEmpty))
                    }
                } header: {
                    Text("stallToday.hereNow")
                } footer: {
                    Text("stallToday.noTracking")
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Section {
                WebEditLink(entry: .stallToday, title: "stallToday.weekly")
            }
        }
        .navigationTitle(Text("hub.stallToday"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(isPresented: $editing) {
            NavigationStack { todayEditor }
                .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func placePicker(_ setup: StallSetupOut) -> some View {
        Picker("stallToday.place", selection: $place) {
            Text("stallToday.typePlace").tag(UUID?.none)
            ForEach(setup.places, id: \.self) { p in
                if let id = p.id { Text(p.name).tag(UUID?.some(id)) }
            }
        }
        if place == nil {
            TextField("stallToday.placeName", text: $typedPlace)
        }
    }

    private var todayEditor: some View {
        Form {
            if let setup = model.setup { placePicker(setup) }
            DatePicker("stallToday.from", selection: $start, displayedComponents: .hourAndMinute)
                .environment(\.timeZone, JerusalemTime.zone)
            DatePicker("stallToday.to", selection: $end, displayedComponents: .hourAndMinute)
                .environment(\.timeZone, JerusalemTime.zone)
            Section {
                Button("stallToday.saveHours") {
                    Task {
                        if await model.saveToday(start: StallTodayModel.hhmm(start), end: StallTodayModel.hhmm(end), place: place, placeName: typedPlace) {
                            editing = false
                        }
                    }
                }
                .disabled(model.busy || (place == nil && typedPlace.trimmingCharacters(in: .whitespaces).isEmpty))
                Button("stallToday.closeToday", role: .destructive) {
                    Task { if await model.closeToday(note: nil) { editing = false } }
                }
                .disabled(model.busy)
            } footer: {
                Text("stallToday.todayOnly")
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("stallToday.editToday"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { editing = false } }
        }
    }
}
