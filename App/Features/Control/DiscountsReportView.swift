import EponaKit
import SwiftUI

/// "כמה סה״כ הנחות" from More (owners and `ops:read`): its own model, kept for the screen's life.
struct DiscountsReportScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        DiscountsReportHost(api: app.api)
    }
}

private struct DiscountsReportHost: View {
    @State private var model: DiscountsModel

    init(api: APIClient) { _model = State(initialValue: DiscountsModel(api: api)) }

    var body: some View { DiscountsReportView(model: model) }
}

/// כמה סה״כ הנחות (the web's `DiscountsReport.tsx`, `GET /v1/stall-ops/discounts/summary`): a
/// period (היום · אתמול · 7 ימים · החודש · תאריכים), the stand when there is more than one, the
/// total with its share of the sales at full price, then where it went: by reason, employee,
/// stand, product and day. Every number is the API's.
struct DiscountsReportView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: DiscountsModel

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        SitePage(title: Text("hub.discounts")) {
            SiteSections {
                Section {
                    Text("discount.report.subtitle")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                        .sitePlain()
                }
                filters
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if !model.rangeValid {
                    Text("discount.report.rangeInvalid")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.danger)
                        .sitePlain()
                } else if let d = model.summary {
                    Section { hero(d) }
                        .sitePlain()
                    Section {
                        row("discount.report.sales", fmt.number(Double(d.count)))
                        row("discount.report.lines", fmt.number(Double(d.lines)))
                        row("discount.report.avg", "\(fmt.number(d.avgPct))%")
                        row("discount.report.max", "\(fmt.number(d.maxPct))%")
                        row("discount.report.list", fmt.money(d.listRevenueAgorot))
                        row("discount.report.charged", fmt.money(d.revenueAgorot))
                    }
                    if d.totalAgorot == 0 {
                        Section {
                            EmptyState(title: "discount.report.none", message: "discount.report.noneBody", symbol: "percent")
                                .frame(minHeight: 200)
                        }
                        .sitePlain()
                    } else {
                        breakdown("discount.report.byReason", d.byReason.map {
                            BarRow(id: $0.key, name: $0.name(locale: locale), amount: $0.amountAgorot, lines: $0.lines)
                        })
                        breakdown("discount.report.byWorker", d.byWorker.map {
                            BarRow(id: $0.key.isEmpty ? "none" : $0.key,
                                   name: $0.key.isEmpty ? String(localized: "discount.report.noWorker") : $0.name(locale: locale),
                                   amount: $0.amountAgorot, lines: $0.lines)
                        })
                        if d.byStand.count > 1 || model.branch == nil {
                            breakdown("discount.report.byStand", d.byStand.map {
                                BarRow(id: $0.key, name: $0.name(locale: locale), amount: $0.amountAgorot, lines: $0.lines)
                            })
                        }
                        breakdown("discount.report.byProduct", d.byProduct.map {
                            BarRow(id: $0.key.isEmpty ? "none" : $0.key,
                                   name: $0.label.isEmpty ? String(localized: "discount.report.unknown") : $0.name(locale: locale),
                                   amount: $0.amountAgorot, lines: $0.lines)
                        })
                        if d.byDay.count > 1 {
                            breakdown("discount.report.byDay", d.byDay.map {
                                BarRow(id: $0.day.description, name: dayTitle($0.day), amount: $0.amountAgorot, lines: $0.lines)
                            })
                        }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                        .sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task { await model.loadBranches() }
        .task(id: model.queryKey) {
            if model.summary != nil { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await model.load()
        }
    }

    // MARK: filters

    @ViewBuilder
    private var filters: some View {
        Section {
            Picker("discount.report.period", selection: $model.period) {
                ForEach(DiscountPeriod.allCases, id: \.self) { p in
                    Text(Self.periodTitle(p)).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Space.s1, leading: 0, bottom: Space.s1, trailing: 0))
            if model.period == .custom {
                datePicker("discount.report.from", value: $model.customFrom)
                datePicker("discount.report.to", value: $model.customTo)
            }
            if model.stands.count > 1 {
                Picker("discount.report.stand", selection: $model.branch) {
                    Text("discount.report.allStands").tag(UUID?.none)
                    ForEach(model.stands) { b in
                        Text(verbatim: b.name).tag(UUID?.some(b.id))
                    }
                }
            }
        }
    }

    private func datePicker(_ title: LocalizedStringKey, value: Binding<LocalDate>) -> some View {
        DatePicker(title, selection: Binding(
            get: { JerusalemTime.start(of: value.wrappedValue).addingTimeInterval(12 * 3600) },
            set: { value.wrappedValue = JerusalemTime.day(of: $0) }),
            in: ...Date(), displayedComponents: .date)
            .environment(\.timeZone, JerusalemTime.zone)
    }

    static func periodTitle(_ p: DiscountPeriod) -> LocalizedStringResource {
        switch p {
        case .today: "discount.report.period.today"
        case .yesterday: "discount.report.period.yesterday"
        case .week: "discount.report.period.week"
        case .month: "discount.report.period.month"
        case .custom: "discount.report.period.custom"
        }
    }

    private func dayTitle(_ day: LocalDate) -> String {
        let date = JerusalemTime.start(of: day).addingTimeInterval(12 * 3600)
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            .locale(Locale(identifier: locale)))
    }

    // MARK: the total

    private func hero(_ d: DiscountsSummaryOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Label("discount.report.total", icon: "percent")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.gallopInk)
            Text(verbatim: fmt.money(d.totalAgorot))
                .font(.display(32, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
            if let share = d.sharePct {
                Text("discount.report.share \(fmt.number(share))")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
            } else {
                Text("discount.report.noSales")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        // Content on a solid surface (glass is for controls).
        .background(BrandColor.gallopSoft, in: .rect(cornerRadius: Radius.lg))
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent(title) {
            Text(verbatim: value).monospacedDigit().foregroundStyle(BrandColor.ink)
        }
        .font(.subheadline)
    }

    // MARK: breakdowns

    struct BarRow: Identifiable {
        let id: String
        let name: String
        let amount: Int
        let lines: Int
    }

    @ViewBuilder
    private func breakdown(_ title: LocalizedStringKey, _ rows: [BarRow]) -> some View {
        if !rows.isEmpty {
            let largest = rows.map(\.amount).max() ?? 0
            Section {
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        HStack {
                            Text(verbatim: r.name).font(.body.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text(verbatim: fmt.money(r.amount)).font(.body.weight(.bold)).monospacedDigit()
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(BrandColor.surfaceSunken)
                                Capsule().fill(BrandColor.gallop)
                                    .frame(width: geo.size.width * DiscountsLogic.bar(r.amount, largest: largest))
                            }
                        }
                        .frame(height: 8)
                        .accessibilityHidden(true)
                        Text("discount.report.items \(r.lines)")
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(title)
            }
        }
    }
}
