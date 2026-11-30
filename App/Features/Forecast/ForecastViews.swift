import Charts
import EponaKit
import SwiftUI

/// Tomorrow's forecast per product (with the range and the occasion behind it) and the supplier
/// order sheet built from it, ready for the share sheet / WhatsApp.
struct ForecastView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    @Bindable var model: ForecastModel

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
            }
            Section {
                DatePicker(
                    "forecast.day",
                    selection: Binding(
                        get: { JerusalemTime.start(of: model.day) },
                        set: { model.day = JerusalemTime.day(of: $0) }),
                    in: Date()...,
                    displayedComponents: .date)
                if let f = model.forecast {
                    if f.closed {
                        Label("forecast.closed", systemImage: "moon.zzz").foregroundStyle(BrandColor.inkMuted)
                    }
                    if let occasion = f.occasion {
                        Label {
                            Text(verbatim: occasion.name(locale: AppLocale.current.rawValue))
                        } icon: {
                            Image(systemName: "party.popper")
                        }
                        .foregroundStyle(BrandColor.gallopInk)
                    }
                    LabeledContent("forecast.totalUnits") { Text(String(f.total)).monospacedDigit().bold() }
                    if let mape = f.mape {
                        LabeledContent("forecast.accuracy") {
                            Text(NumberText.percent(max(0, 1 - mape), locale: fmt.locale))
                        }
                    }
                }
            }
            ForecastApplySection(forecast: model)
            if let f = model.forecast, !f.products.isEmpty {
                Section("forecast.products") {
                    Chart(f.products) { p in
                        BarMark(x: .value("units", p.recommended), y: .value("product", p.product))
                            .foregroundStyle(BrandColor.meadow)
                            .annotation(position: .trailing) {
                                Text(String(p.recommended)).font(.caption2).monospacedDigit()
                            }
                        RuleMark(xStart: .value("low", p.low), xEnd: .value("high", p.high), y: .value("product", p.product))
                            .foregroundStyle(BrandColor.gallop.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(max(160, f.products.count * 36)))
                    .environment(\.layoutDirection, .leftToRight)
                    ForEach(f.products) { p in
                        HStack {
                            Text(p.product)
                            Spacer()
                            Text(NumberText.number(Double(p.recommended), locale: fmt.locale)).bold().monospacedDigit()
                            Text(Bidi.ltr("\(p.low)–\(p.high)")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let order = model.order, !model.orderLines.isEmpty {
                Section {
                    ForEach(model.orderLines) { line in
                        OrderLineRow(line: line)
                    }
                    if !order.suppliers.isEmpty {
                        ShareLink(item: Bidi.strip(order.shareText)) {
                            Label("forecast.nextOrderShare", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("forecast.nextOrder")
                } footer: {
                    if order.leftoverApplies {
                        Text("forecast.nextOrderLeftover")
                    } else {
                        Text("forecast.nextOrderNoLeftover")
                    }
                }
            }
            if let plan = model.plan, !plan.suppliers.isEmpty {
                Section {
                    ForEach(plan.suppliers, id: \.shareText) { supplier in
                        VStack(alignment: .leading, spacing: Space.s2) {
                            HStack {
                                Text(supplier.name ?? String(localized: "forecast.noSupplier")).font(.headline)
                                Spacer()
                                if let wa = supplier.whatsappUrl, let url = URL(string: wa) {
                                    Button { openURL(url) } label: { Image(systemName: "message.fill") }
                                        .buttonStyle(.glass)
                                        .accessibilityLabel(Text("forecast.whatsapp"))
                                }
                                ShareLink(item: Bidi.strip(supplier.shareText)) { Image(systemName: "square.and.arrow.up") }
                                    .buttonStyle(.glass)
                                    .accessibilityLabel(Text("forecast.share"))
                            }
                            ForEach(supplier.lines, id: \.name) { line in
                                HStack {
                                    Text(line.name)
                                    Spacer()
                                    Text(Bidi.ltr("\(line.order) \(line.unit)")).monospacedDigit()
                                }
                                .font(.subheadline)
                            }
                        }
                        .padding(.vertical, Space.s1)
                    }
                } header: {
                    Text("forecast.orderSheet")
                } footer: {
                    Text("forecast.orderSheetHint")
                }
            }
        }
        .navigationTitle(Text("forecast.title"))
        .toolbar {
            if !model.shareText.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: Bidi.strip(model.shareText)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(Text("forecast.shareAll"))
                }
            }
        }
        .refreshable { await model.load() }
        .task(id: model.day) { await model.load() }
    }
}

/// One product of next week's order: how many, the change against last week (signed, isolated)
/// and the API's one-line reason.
struct OrderLineRow: View {
    @Environment(\.fmt) private var fmt
    let line: OrderProductOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(line.product).font(.body.weight(.semibold))
                Spacer()
                Text(NumberText.number(Double(line.recommended), locale: fmt.locale))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
            }
            HStack(spacing: Space.s2) {
                if let delta = line.delta {
                    Label {
                        Text("forecast.vsLastWeek \(NumberText.signed(Double(delta), locale: fmt.locale, maxFraction: 0))")
                    } icon: {
                        Image(systemName: delta > 0 ? "arrow.up.right" : delta < 0 ? "arrow.down.right" : "minus")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(delta > 0 ? BrandColor.meadow : delta < 0 ? BrandColor.gallopInk : BrandColor.inkMuted)
                } else {
                    Text("forecast.noLastWeek").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if line.lowConfidence {
                    Text("forecast.lowConfidence")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, Space.s2)
                        .padding(.vertical, 2)
                        .background(BrandColor.gallopSoft, in: .capsule)
                        .foregroundStyle(BrandColor.gallopInk)
                }
            }
            Text(line.explain(locale: AppLocale.current.rawValue))
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }
}

/// The evening briefing: what happened today and what to do tomorrow, as the API wrote it.
struct BriefingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: BriefingModel
    @State private var settingsOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let latest = model.latest {
                    Card {
                        HStack {
                            Image(systemName: "moon.stars.fill").foregroundStyle(BrandColor.gallop)
                            Text(JerusalemTime.shortDate(latest.day)).font(.subheadline.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                        }
                        Text(latest.text(locale: AppLocale.current.rawValue))
                            .font(.body)
                            .foregroundStyle(BrandColor.ink)
                            .textSelection(.enabled)
                        if let insight = latest.insight {
                            Label { Text(insight) } icon: { Image(systemName: "lightbulb") }
                                .font(.subheadline)
                                .padding(Space.s3)
                                .background(BrandColor.hay, in: .rect(cornerRadius: Radius.md))
                        }
                    }
                    ForEach(model.briefings.filter { $0.id != latest.id }.prefix(6)) { b in
                        DisclosureGroup {
                            Text(b.text(locale: AppLocale.current.rawValue)).font(.subheadline)
                        } label: {
                            Text(JerusalemTime.shortDate(b.day)).font(.subheadline.weight(.semibold))
                        }
                        .padding(Space.s3)
                        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                    }
                } else {
                    EmptyState(title: "briefing.emptyTitle", message: "briefing.emptyBody", symbol: "moon.stars")
                }
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .navigationTitle(Text("briefing.title"))
        .toolbar {
            if app.session.capabilities.briefing {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("briefing.settings.title", systemImage: "gearshape") { settingsOpen = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.sendNow() }
                } label: {
                    if model.sending { ProgressView() } else { Label("briefing.now", systemImage: "paperplane") }
                }
                .disabled(model.sending)
            }
        }
        .sheet(isPresented: $settingsOpen) { BriefingSettingsSheet() }
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

/// Reports for a week / four weeks / a quarter: revenue by day, by channel, by method, the top
/// products, by stand.
struct ReportsView: View {
    @Environment(\.fmt) private var fmt
    @Environment(Theme.self) private var theme
    @Bindable var model: ReportsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                Picker("reports.period", selection: $model.period) {
                    Text("reports.week").tag(ReportsModel.Period.week)
                    Text("reports.month").tag(ReportsModel.Period.month)
                    Text("reports.quarter").tag(ReportsModel.Period.quarter)
                }
                .pickerStyle(.segmented)
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let r = model.report {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
                        MetricTile(title: "reports.revenue", value: fmt.money(r.revenueAgorot))
                        MetricTile(title: "reports.sales", value: String(r.sales))
                        MetricTile(title: "reports.average", value: fmt.money(r.averageAgorot))
                        MetricTile(title: "reports.noShows", value: r.noShowRate.map { NumberText.percent($0, locale: fmt.locale) } ?? "—")
                    }
                    Card {
                        Text("reports.byDay").sectionTitle()
                        Chart(r.byDay, id: \.key) { d in
                            AreaMark(x: .value("day", LocalDate(d.key).map(JerusalemTime.start(of:)) ?? Date()), y: .value("ils", Double(d.revenueAgorot) / 100))
                                .foregroundStyle(LinearGradient(colors: [theme.accent.opacity(0.35), theme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("day", LocalDate(d.key).map(JerusalemTime.start(of:)) ?? Date()), y: .value("ils", Double(d.revenueAgorot) / 100))
                                .foregroundStyle(theme.accent)
                                .interpolationMethod(.monotone)
                        }
                        .chartYAxis {
                            AxisMarks { v in
                                AxisGridLine()
                                AxisValueLabel { if let x = v.as(Double.self) { Text(fmt.compact(Int(x * 100))) } }
                            }
                        }
                        .frame(height: 200)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    if !r.byChannel.isEmpty {
                        Card {
                            Text("reports.byChannel").sectionTitle()
                            Chart(r.byChannel, id: \.key) { c in
                                SectorMark(angle: .value("ils", c.revenueAgorot), innerRadius: .ratio(0.62), angularInset: 2)
                                    .foregroundStyle(by: .value("channel", ChannelCopy.name(c.key)))
                                    .cornerRadius(6)
                            }
                            .chartForegroundStyleScale(range: [theme.accent, BrandColor.gallop, BrandColor.info])
                            .frame(height: 180)
                        }
                    }
                    if !r.topProducts.isEmpty {
                        Card {
                            Text("reports.topProducts").sectionTitle()
                            Chart(r.topProducts.prefix(8), id: \.name) { p in
                                BarMark(x: .value("ils", Double(p.revenueAgorot) / 100), y: .value("product", p.name))
                                    .foregroundStyle(theme.accent)
                                    .cornerRadius(4)
                            }
                            .chartXAxis(.hidden)
                            .frame(height: CGFloat(min(8, r.topProducts.count) * 34 + 20))
                            .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    if r.byBranch.count > 1 {
                        Card {
                            Text("reports.byBranch").sectionTitle()
                            ForEach(r.byBranch, id: \.key) { b in
                                HStack {
                                    Text(b.key)
                                    Spacer()
                                    Text(fmt.money(b.revenueAgorot)).monospacedDigit()
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .navigationTitle(Text("reports.title"))
        .refreshable { await model.load() }
        .task(id: model.period) { await model.load() }
    }
}

enum ChannelCopy {
    static func name(_ key: String) -> String {
        switch key {
        case "pos", "stall": String(localized: "channel.stall")
        case "online", "shop": String(localized: "channel.online")
        default: key
        }
    }
}
