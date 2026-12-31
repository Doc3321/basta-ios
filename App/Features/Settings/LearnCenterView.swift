import EponaKit
import SwiftUI

// "מרכז למידה" (the web's `/learn`): the same topics as the web's guided tours. The web's tours
// point at its own screens, so here each topic is a few native step cards (the web's copy), with
// a button to the app's own screen where the step has one; finishing marks the topic done and
// "דלג" skipped through `PUT /v1/tours/me/{tour}`, so the web knows too. Reached from More → עזרה
// and the office path `/learn`.

struct LearnCenterScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { LearnCenterHost(api: app.api) }
}

private struct LearnCenterHost: View {
    @State private var model: LearnCenterModel

    init(api: APIClient) { _model = State(initialValue: LearnCenterModel(api: api)) }

    var body: some View { LearnCenterView(model: model) }
}

struct LearnCenterView: View {
    @Bindable var model: LearnCenterModel
    @State private var open: LearnTopic?
    @State private var confirmSkip = false

    var body: some View {
        SitePage(title: Text("more.learn.title")) {
            SiteSections {
                Section {
                    HStack(alignment: .top, spacing: Space.s3) {
                        AccentChip(symbol: "graduationcap", color: AccentHue.sun.color, size: 44)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text("more.learn.subtitle").font(.subheadline).foregroundStyle(BrandColor.ink)
                            Text("more.learn.progress \(model.doneCount) \(LearnCatalog.topics.count)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(BrandColor.inkMuted)
                            ProgressView(value: Double(model.doneCount), total: Double(max(LearnCatalog.topics.count, 1)))
                                .tint(BrandColor.meadow)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, Space.s1)
                    .accessibilityElement(children: .combine)
                    Button {
                        open = LearnCatalog.overview
                    } label: {
                        Label("more.learn.overviewButton", systemImage: "safari")
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.brandSecondary)
                }
                if model.skippedAll {
                    NoticeBanner(text: "more.learn.skipped")
                        .sitePlain()
                        .task {
                            try? await Task.sleep(for: .seconds(4))
                            model.skippedAll = false
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                Section {
                    ForEach(LearnCatalog.topics) { topic in
                        Button { open = topic } label: { LearnTopicRow(topic: topic, state: model.state(topic)) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("more.learn.topics")
                }
                Section {
                    Button("more.learn.skipAll", systemImage: "forward.end") { confirmSkip = true }
                        .disabled(model.busy)
                } footer: {
                    Text("more.learn.skipAllHint")
                }
            }
        }
        .background(Backdrop())
        .confirmationDialog(Text("more.learn.skipAll"), isPresented: $confirmSkip, titleVisibility: .visible) {
            Button("more.learn.skipAllConfirm") { Task { await model.skipAll() } }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("more.learn.skipAllHint")
        }
        .sheet(item: $open) { topic in
            LearnTopicSheet(topic: topic, model: model)
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

/// A topic: its icon, title, summary, how many steps, and "הושלם" when done.
private struct LearnTopicRow: View {
    let topic: LearnTopic
    let state: String?

    var body: some View {
        HStack(spacing: Space.s3) {
            AccentChip(symbol: topic.symbol, color: (state == "done" ? AccentHue.meadow : AccentHue.sky).color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(topic.titleKey)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                Text(LocalizedStringKey(topic.summaryKey)).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                Text("more.learn.steps \(topic.steps.count)").font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            if state == "done" {
                Label("more.learn.done", icon: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(BrandColor.success)
            } else {
                Image(systemName: "play.circle")
                    .font(.title3)
                    .foregroundStyle(BrandColor.meadow)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == "done" ? Text("more.learn.done") : Text(verbatim: ""))
    }
}

/// One topic's steps as cards, swiped or stepped through with "הבא" / "הקודם"; the last one
/// says "סיימנו" (done), and "דלג" skips the topic. A step with an app screen opens it.
private struct LearnTopicSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let topic: LearnTopic
    let model: LearnCenterModel
    @State private var step = 0

    private var last: Bool { step >= topic.steps.count - 1 }

    var body: some View {
        NavigationStack {
            TabView(selection: $step) {
                ForEach(Array(topic.steps.enumerated()), id: \.offset) { index, s in
                    ScrollView {
                        LearnStepCard(topic: topic, step: s, index: index, link: screen(for: s))
                            .padding(Space.s4)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .background(Backdrop())
            .navigationTitle(Text(LocalizedStringKey(topic.titleKey)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("more.learn.skip") {
                        Task {
                            if await model.mark(topic, done: false) { dismiss() }
                        }
                    }
                    .disabled(model.busy)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            // Links inside an opened screen (an employee, a stand's supply).
            .navigationDestination(for: ControlRoute.self) { next in
                if let scope = app.scope { ControlDestination(route: next, scope: scope) }
            }
        }
        .presentationDetents([.large])
    }

    private var bar: some View {
        GlassEffectContainer(spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                if step > 0 {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { step -= 1 }
                    } label: {
                        Text("more.learn.back").frame(minHeight: 44).padding(.horizontal, Space.s2)
                    }
                    .buttonStyle(.brandSecondary)
                }
                Text("more.learn.count \(step + 1) \(topic.steps.count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
                    .frame(maxWidth: .infinity)
                Button {
                    if last {
                        Task {
                            if await model.mark(topic, done: true) { dismiss() }
                        }
                    } else {
                        withAnimation(reduceMotion ? nil : .snappy) { step += 1 }
                    }
                } label: {
                    HStack(spacing: Space.s2) {
                        if model.busy { ProgressView() }
                        Text(last ? LocalizedStringKey("more.learn.finish") : LocalizedStringKey("more.learn.next"))
                    }
                    .frame(minHeight: 44)
                    .padding(.horizontal, Space.s2)
                }
                .buttonStyle(.brandPrimary)
                .disabled(model.busy)
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .brandSurface(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    /// The app's own screen for the step, when this person can open it.
    private func screen(for step: LearnStep) -> DeepLink? {
        guard let route = LearnCatalog.screen(for: step), let scope = app.scope else { return nil }
        let caps = app.session.capabilities
        switch route {
        case .hub(let entry):
            return Set(scope.hub.sections(caps).flatMap { $0.entries }).contains(entry) ? route : nil
        case .employees, .standTransfers:
            return caps.ops ? route : nil
        default:
            return nil
        }
    }
}

/// One step: a numbered card with the title and the text, and "פתח את המסך" when the app has it.
private struct LearnStepCard: View {
    @Environment(AppModel.self) private var app
    let topic: LearnTopic
    let step: LearnStep
    let index: Int
    let link: DeepLink?

    var body: some View {
        Card {
            HStack(spacing: Space.s2) {
                Text(verbatim: String(index + 1))
                    .font(.headline)
                    .monospacedDigit()
                    .frame(width: 32, height: 32)
                    .background(BrandColor.meadowSoft, in: .circle)
                    .foregroundStyle(BrandColor.meadowStrong)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(topic.stepTitleKey(step)))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(LocalizedStringKey(topic.stepBodyKey(step)))
                .font(.body)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let link, let scope = app.scope {
                NavigationLink {
                    DeepLinkDestination(route: link, scope: scope)
                } label: {
                    Label("more.learn.openScreen", systemImage: "arrow.up.forward.app")
                        .frame(minHeight: 36)
                }
                .buttonStyle(.brandSecondary)
            }
        }
    }
}
