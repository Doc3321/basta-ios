import EponaKit
import SwiftUI

// "ההעדפות שלי" (the web's `NotificationCenter.tsx` → PrefsCard / DigestCard): each person's own
// channels, least severity, alert number, quiet hours, the owner's update and new-sale pushes,
// saved with one "שמירה"; owners also set when the short update goes out (saved at once, like
// the web) and preview today's. Reached from Settings and from the notification centre.

struct NotificationPrefsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { NotificationPrefsHost(api: app.api, isOwner: app.session.capabilities.isOwner) }
}

private struct NotificationPrefsHost: View {
    @State private var model: NotificationPrefsModel
    let isOwner: Bool

    init(api: APIClient, isOwner: Bool) {
        _model = State(initialValue: NotificationPrefsModel(api: api))
        self.isOwner = isOwner
    }

    var body: some View { NotificationPrefsView(model: model, isOwner: isOwner) }
}

struct NotificationPrefsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: NotificationPrefsModel
    let isOwner: Bool

    var body: some View {
        Form {
            if model.notice {
                NoticeBanner(text: "notifications.prefs.saved")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task {
                        try? await Task.sleep(for: NoticeTiming.dwell)
                        model.notice = false
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load(withDigest: isOwner) } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if model.saved != nil {
                channels
                number
                quiet
                extras
            }
            if isOwner, let rules = model.rules {
                digest(rules)
            } else if isOwner, let problem = model.rulesProblem {
                Section { ProblemBanner(error: problem) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("notifications.prefs.title"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.saved == nil && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.saved != nil {
                SettingsSaveBar(busy: model.busy == .save, enabled: model.dirty && model.busy == nil) {
                    Task { await model.save() }
                }
            }
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new }
        .task { await model.load(withDigest: isOwner) }
    }

    // MARK: my preferences

    private var channels: some View {
        Section {
            Label("notifications.prefs.bell", systemImage: "bell")
                .foregroundStyle(BrandColor.inkMuted)
            ForEach(NotificationPrefsLogic.channels, id: \.self) { c in
                Toggle(isOn: Binding(get: { model.channel(c) }, set: { model.setChannel(c, $0) })) {
                    Label {
                        Text(Self.channelName(c))
                    } icon: {
                        Image(systemName: Self.channelSymbol(c))
                    }
                }
            }
            Picker("notifications.prefs.minSeverity", selection: Binding(
                get: { model.draft.minSeverity ?? "info" },
                set: { model.draft.minSeverity = $0 })) {
                ForEach(NotificationPrefsLogic.severities, id: \.self) { s in
                    Text(Self.severityName(s)).tag(s)
                }
            }
        } header: {
            Text("notifications.prefs.channels")
        } footer: {
            Text("notifications.prefs.hint")
        }
    }

    private var number: some View {
        Section {
            TextField("notifications.prefs.phone", text: Binding(
                get: { model.draft.whatsappPhone ?? "" },
                set: { model.draft.whatsappPhone = $0 }), prompt: Text(verbatim: "050-000-0000"))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
            if NotificationPrefsLogic.needsNumber(model.draft) {
                Label("notifications.prefs.needsNumber", systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.warning)
            }
        } header: {
            Text("notifications.prefs.phoneTitle")
        } footer: {
            Text("notifications.prefs.phoneHint")
        }
    }

    private var quiet: some View {
        Section {
            Toggle("notifications.prefs.quiet", isOn: Binding(get: { model.quiet }, set: { model.setQuiet($0) }))
            if model.quiet {
                DatePicker("notifications.prefs.quietFrom", selection: minuteBinding(\.quietStart, QuietHours.defaultStart),
                           displayedComponents: .hourAndMinute)
                DatePicker("notifications.prefs.quietTo", selection: minuteBinding(\.quietEnd, QuietHours.defaultEnd),
                           displayedComponents: .hourAndMinute)
            }
        } footer: {
            Text("notifications.prefs.quietHint")
        }
        // Minutes after midnight on a UTC day: no time zone moves them.
        .environment(\.timeZone, QuietHours.utc.timeZone)
    }

    private var extras: some View {
        Section {
            Toggle(isOn: Binding(get: { model.draft.digest ?? true }, set: { model.draft.digest = $0 })) {
                Text("notifications.prefs.digest")
            }
            Toggle(isOn: Binding(get: { model.draft.sales ?? false }, set: { model.draft.sales = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("notifications.prefs.salesPush")
                    Text("notifications.prefs.salesPushHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
    }

    private func minuteBinding(_ path: WritableKeyPath<NotificationPrefsIO, Int?>, _ fallback: Int) -> Binding<Date> {
        Binding(
            get: { QuietHours.date(model.draft[keyPath: path] ?? fallback) },
            set: { model.draft[keyPath: path] = QuietHours.minute(of: $0) })
    }

    // MARK: the owner's update

    private func digest(_ rules: OpsRulesSettingsIO) -> some View {
        Section {
            Toggle("notifications.prefs.digestOn", isOn: Binding(
                get: { rules.digestEnabled ?? false },
                set: { on in Task { await model.updateRules { $0.digestEnabled = on } } }))
                .disabled(model.busy == .rules)
            let hours = Set(rules.digestHours ?? [])
            ScrollView(.horizontal) {
                HStack(spacing: Space.s2) {
                    ForEach(DigestHours.offered, id: \.self) { h in
                        Toggle(isOn: Binding(get: { hours.contains(h) }, set: { _ in Task { await model.toggleHour(h) } })) {
                            Text(verbatim: Bidi.ltr(QuietHours.label(h * 60))).monospacedDigit()
                        }
                        .toggleStyle(.button)
                        .frame(minHeight: 44)
                        .disabled(model.busy == .rules || (!hours.contains(h) && hours.count >= DigestHours.maxCount))
                    }
                }
            }
            .scrollIndicators(.hidden)
            Toggle("notifications.prefs.digestAi", isOn: Binding(
                get: { rules.digestAi ?? true },
                set: { on in Task { await model.updateRules { $0.digestAi = on } } }))
                .disabled(model.busy == .rules)
            Button {
                Task { await model.preview() }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.busy == .preview { ProgressView().controlSize(.small) } else { Image(systemName: "eye") }
                    Text("notifications.prefs.digestPreview")
                }
                .frame(minHeight: 36)
            }
            .buttonStyle(.glass)
            .disabled(model.busy != nil)
            if let problem = model.rulesProblem { ProblemBanner(error: problem) }
            if let d = model.digest {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(verbatim: d.title).font(.headline).foregroundStyle(BrandColor.ink)
                    Text(verbatim: d.text).font(.body).foregroundStyle(BrandColor.ink).textSelection(.enabled)
                    Text(d.source == "ai" ? LocalizedStringKey("notifications.prefs.digestByAI")
                                          : LocalizedStringKey("notifications.prefs.digestByTemplate"))
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                .padding(Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
            }
        } header: {
            Text("notifications.prefs.digestTitle")
        } footer: {
            Text("notifications.prefs.digestHint")
        }
    }

    // MARK: copy

    static func channelName(_ c: String) -> LocalizedStringKey {
        switch c {
        case "push": "notifications.prefs.channel.push"
        case "whatsapp": "notifications.prefs.channel.whatsapp"
        case "sms": "notifications.prefs.channel.sms"
        default: "notifications.prefs.channel.inapp"
        }
    }

    static func channelSymbol(_ c: String) -> String {
        switch c {
        case "push": "iphone.radiowaves.left.and.right"
        case "whatsapp": "message"
        case "sms": "text.bubble"
        default: "bell"
        }
    }

    static func severityName(_ s: String) -> LocalizedStringKey {
        switch s {
        case "warning": "notifications.prefs.severity.warning"
        case "critical": "notifications.prefs.severity.critical"
        default: "notifications.prefs.severity.info"
        }
    }
}

/// The settings screens' save bar: one prominent "שמירה" on glass above the content.
struct SettingsSaveBar: View {
    let busy: Bool
    let enabled: Bool
    var title: LocalizedStringKey = "action.save"
    let save: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            Spacer(minLength: 0)
            Button(action: save) {
                HStack(spacing: Space.s2) {
                    if busy { ProgressView() }
                    Text(title).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.glassProminent)
            .disabled(!enabled || busy)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }
}
