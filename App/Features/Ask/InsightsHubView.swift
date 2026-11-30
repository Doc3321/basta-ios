import Charts
import EponaKit
import SwiftUI

/// Insights: "ask your business" first, then the evening briefing, tomorrow's forecast with the
/// supplier order sheet, and reports.
struct InsightsHubView: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope
    /// Pushed inside another stack (More in the stand layout): no stack of its own.
    var embedded = false

    var body: some View {
        if embedded {
            hub
        } else {
            NavigationStack { hub }
        }
    }

    private var hub: some View {
        let caps = app.session.capabilities
        return Group {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        if caps.ask {
                            NavigationLink(value: Route.ask) {
                                HubCard(title: "ask.title", subtitle: "ask.subtitle", symbol: "sparkles", prominent: true)
                            }
                        }
                        if caps.briefing {
                            NavigationLink(value: Route.briefing) {
                                HubCard(title: "briefing.title", subtitle: "briefing.subtitle", symbol: "moon.stars")
                            }
                        }
                        if caps.shop {
                            NavigationLink(value: Route.forecast) {
                                HubCard(title: "forecast.title", subtitle: "forecast.subtitle", symbol: "chart.line.uptrend.xyaxis")
                            }
                            NavigationLink(value: Route.reports) {
                                HubCard(title: "reports.title", subtitle: "reports.subtitle", symbol: "chart.bar.doc.horizontal")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(Space.s4)
                }
            }
            .navigationTitle(Text("tab.insights"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .ask: AskView(model: scope.ask)
                case .briefing: BriefingView(model: scope.briefing)
                case .forecast: ForecastView(model: scope.forecast)
                case .reports: ReportsView(model: scope.reports)
                }
            }
        }
    }

    enum Route: Hashable { case ask, briefing, forecast, reports }
}

struct HubCard: View {
    @Environment(Theme.self) private var theme
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let symbol: String
    var prominent = false

    var body: some View {
        HStack(spacing: Space.s4) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(prominent ? theme.onAccent : theme.accent)
                .frame(width: 48, height: 48)
                .background(prominent ? AnyShapeStyle(theme.accent) : AnyShapeStyle(BrandColor.meadowSoft), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(BrandColor.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(BrandColor.inkMuted).multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.forward").foregroundStyle(BrandColor.lineStrong)
        }
        .padding(Space.s4)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// "Ask your business": type or dictate (on-device speech), get the answer with a chart. The
/// composer is a floating Liquid Glass bar; answers scroll under it with a soft edge effect.
struct AskView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: AskModel
    @State private var voice = VoiceInput()
    @FocusState private var focused: Bool
    @Namespace private var glass

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s4) {
                if model.history.isEmpty && !model.asking {
                    suggestions
                }
                if model.asking {
                    HStack(spacing: Space.s2) {
                        ProgressView()
                        Text("ask.thinking").foregroundStyle(BrandColor.inkMuted)
                    }
                    .padding(Space.s4)
                }
                ForEach(model.history) { answer in
                    AnswerCard(answer: answer)
                }
            }
            .padding(Space.s4)
            .padding(.bottom, 96)
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .navigationTitle(Text("ask.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: voice.transcript) { _, text in
            if !text.isEmpty { model.draft = text }
        }
        .onChange(of: voice.state) { old, new in
            // Dictation ended with something said: ask it.
            if old == .listening, new == .idle, model.canAsk { Task { await model.ask() } }
        }
        .sensoryFeedback(.success, trigger: model.history.first?.id)
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("ask.tryAsking").sectionTitle()
            ForEach(AskModel.suggestions, id: \.self) { key in
                Button {
                    let question = NSLocalizedString(key, comment: "")
                    Task { await model.ask(question) }
                } label: {
                    Text(LocalizedStringKey(key))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.s4)
                        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .foregroundStyle(BrandColor.ink)
            }
        }
    }

    private var composer: some View {
        VStack(spacing: Space.s2) {
            if let problem = model.problem {
                if model.outOfCredits {
                    // No purchase call to action in the app (App Store guideline 3.1.1): the
                    // business's AI credits are its account's, handled outside the app.
                    Label("ask.outOfCredits", systemImage: "bolt.badge.clock")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ProblemBanner(error: problem)
                }
            }
            if voice.state == .unavailable || voice.state == .denied {
                (voice.state == .denied ? Text("voice.denied") : Text("voice.unavailable"))
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    TextField("ask.placeholder", text: $model.draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { Task { await model.ask() } }
                        .padding(.horizontal, Space.s4)
                        .padding(.vertical, Space.s3)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                        .glassEffectID("field", in: glass)
                    Button {
                        Task { await voice.toggle(locale: .current) }
                    } label: {
                        Image(systemName: voice.state == .listening ? "waveform" : "mic.fill")
                            .font(.title3)
                            .symbolEffect(.variableColor.iterative, isActive: voice.state == .listening)
                            .frame(width: 48, height: 48)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(voice.state == .listening ? .regular.tint(BrandColor.danger.opacity(0.5)).interactive() : .regular.interactive(), in: .circle)
                    .glassEffectID("mic", in: glass)
                    .accessibilityLabel(voice.state == .listening ? Text("voice.stop") : Text("voice.start"))
                    if model.canAsk {
                        Button {
                            Task { await model.ask() }
                        } label: {
                            Image(systemName: "arrow.up").font(.title3.weight(.bold)).frame(width: 48, height: 48)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(BrandColor.onMeadow)
                        .glassEffect(.regular.tint(BrandColor.meadow).interactive(), in: .circle)
                        .glassEffectID("send", in: glass)
                        .accessibilityLabel(Text("ask.send"))
                    }
                }
            }
            .animation(.snappy, value: model.canAsk)
        }
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }
}

/// One answer: the question, the text, and the chart the API described (Swift Charts).
struct AnswerCard: View {
    @Environment(\.fmt) private var fmt
    @Environment(Theme.self) private var theme
    let answer: AskOut

    var body: some View {
        Card {
            Text(answer.question)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.inkMuted)
            Text(answer.answer)
                .font(.body)
                .foregroundStyle(BrandColor.ink)
                .textSelection(.enabled)
            if let chart = answer.chart, !chart.series.isEmpty {
                AnswerChart(spec: chart)
            }
            HStack(spacing: Space.s1) {
                Image(systemName: answer.source == .ai ? "sparkles" : "function")
                (answer.source == .ai ? Text("ask.sourceAI") : Text("ask.sourceData"))
                Text(verbatim: "·")
                Text(fmt.clock(answer.createdAt))
            }
            .font(.caption)
            .foregroundStyle(BrandColor.inkMuted)
        }
    }
}

struct AnswerChart: View {
    @Environment(\.fmt) private var fmt
    @Environment(Theme.self) private var theme
    let spec: ChartSpec

    var body: some View {
        Chart {
            ForEach(spec.series, id: \.name) { series in
                ForEach(series.points, id: \.label) { point in
                    switch spec.type {
                    case .line:
                        LineMark(x: .value("label", point.label), y: .value("value", point.value))
                            .foregroundStyle(by: .value("series", series.name))
                            .interpolationMethod(.catmullRom)
                            .symbol(.circle)
                    default:
                        BarMark(x: .value("label", point.label), y: .value("value", point.value))
                            .foregroundStyle(by: .value("series", series.name))
                            .position(by: .value("series", series.name))
                            .cornerRadius(4)
                    }
                }
            }
        }
        .chartForegroundStyleScale(range: [theme.accent, BrandColor.gallop, BrandColor.info, BrandColor.warning])
        .chartLegend(spec.series.count > 1 ? .visible : .hidden)
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel {
                    if let x = v.as(Double.self) { Text(label(x)) }
                }
            }
        }
        .frame(height: 200)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func label(_ value: Double) -> String {
        switch spec.unit {
        case .ils: fmt.compact(Int(value * 100))
        case .pct: NumberText.percent(value / 100, locale: fmt.locale)
        default: fmt.number(value)
        }
    }
}
