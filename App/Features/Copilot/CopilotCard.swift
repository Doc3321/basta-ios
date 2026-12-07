import EponaKit
import SwiftUI

/// "עוזר AI" on the home screens (the owner's control center and the employee's station, like the
/// web's `components/copilot/Copilot.tsx`): write or say what you need. The API answers with the
/// screen to open or the actions it would take on the existing endpoints; nothing changes until
/// the person taps confirm, and only a proposal on the allow-list (`CopilotLogic`) can be sent.
/// Above it, today's likely mistakes with their fix ready. An employee's fixes are requests their
/// manager approves. Voice is on-device dictation, started only by a tap.
struct CopilotCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// After a confirmed action: the screen around reloads its numbers.
    var onDone: () -> Void = {}
    @State private var model: CopilotModel?
    @State private var voice = VoiceInput()
    @FocusState private var focused: Bool
    @Namespace private var glass

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let model, !model.hidden {
                content(model)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task {
            if model == nil { model = CopilotModel(api: app.api) }
            await model?.loadChecks()
        }
        .onChange(of: voice.transcript) { _, text in
            if !text.isEmpty { model?.draft = text }
        }
        .onChange(of: voice.state) { old, new in
            // Dictation ended with something said: ask it.
            if old == .listening, new == .idle, let model, model.canAsk {
                Task { await model.ask() }
            }
        }
        .onChange(of: model?.completed) { _, _ in onDone() }
        .sensoryFeedback(.success, trigger: model?.completed ?? 0)
    }

    @ViewBuilder
    private func content(_ model: CopilotModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            header
            if !model.foundChecks.isEmpty {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("copilot.checks.title")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.inkMuted)
                    ForEach(Array(model.foundChecks.enumerated()), id: \.offset) { _, check in
                        if check.kind != .unknown {
                            CopilotCheckRow(check: check, model: model, open: open)
                        }
                    }
                }
            }
            if let notice = model.notice {
                NoticeBanner(text: notice == .sent ? LocalizedStringResource("copilot.action.sent") : LocalizedStringResource("copilot.action.done"))
                    .task(id: notice) {
                        try? await Task.sleep(for: NoticeTiming.dwell)
                        model.notice = nil
                    }
            }
            composer(model)
            if model.reply == nil && !model.asking {
                examples(model)
            }
            if model.asking {
                HStack(spacing: Space.s2) {
                    ProgressView()
                    Text("copilot.thinking").foregroundStyle(BrandColor.inkMuted)
                }
                .font(.subheadline)
            }
            if let problem = model.problem {
                if model.outOfCredits {
                    // A plain note: no purchase link in the app (App Store guideline 3.1.3(f));
                    // the business's AI credits are its account's, handled outside the app.
                    Label("ask.outOfCredits", systemImage: "bolt.badge.clock")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ProblemBanner(error: problem)
                }
            }
            if let reply = model.reply {
                CopilotAnswer(reply: reply, model: model, open: open)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(BrandColor.meadow)
                .frame(width: 40, height: 40)
                .background(BrandColor.meadowSoft, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("copilot.title")
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("copilot.subtitle")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: the composer (the control layer: glass, like the ask screen's)

    private func composer(_ model: CopilotModel) -> some View {
        let draft = Binding(get: { model.draft }, set: { model.draft = String($0.prefix(600)) })
        return VStack(alignment: .leading, spacing: Space.s2) {
            if voice.state == .unavailable || voice.state == .denied {
                (voice.state == .denied ? Text("voice.denied") : Text("voice.unavailable"))
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    TextField(model.mode == .employee ? LocalizedStringKey("copilot.placeholder.employee")
                                                      : LocalizedStringKey("copilot.placeholder.manager"),
                              text: draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { Task { await model.ask() } }
                        .disabled(voice.state == .listening)
                        .padding(.horizontal, Space.s4)
                        .padding(.vertical, Space.s3)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                        .glassEffectID("field", in: glass)
                        .accessibilityLabel(Text("copilot.title"))
                    Button {
                        focused = false
                        Task { await voice.toggle(locale: .current) }
                    } label: {
                        Image(systemName: voice.state == .listening ? "stop.fill" : "mic.fill")
                            .font(.title3)
                            .symbolEffect(.variableColor.iterative, isActive: voice.state == .listening)
                            .frame(width: 48, height: 48)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(voice.state == .listening ? .regular.tint(BrandColor.danger.opacity(0.5)).interactive() : .regular.interactive(), in: .circle)
                    .glassEffectID("mic", in: glass)
                    .accessibilityLabel(voice.state == .listening ? Text("copilot.stop") : Text("copilot.start"))
                    if model.canAsk {
                        Button {
                            focused = false
                            Task { await model.ask() }
                        } label: {
                            Image(systemName: "arrow.up").font(.title3.weight(.bold)).frame(width: 48, height: 48)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(BrandColor.onMeadow)
                        .glassEffect(.regular.tint(BrandColor.meadow).interactive(), in: .circle)
                        .glassEffectID("send", in: glass)
                        .accessibilityLabel(Text("copilot.send"))
                    }
                }
            }
            .animation(.snappy, value: model.canAsk)
        }
    }

    /// Three examples for this side; a tap asks it.
    private func examples(_ model: CopilotModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    ForEach(CopilotLogic.examples(model.mode), id: \.self) { key in
                        Button {
                            focused = false
                            Task { await model.ask(NSLocalizedString(key, comment: "")) }
                        } label: {
                            Text(LocalizedStringKey(key))
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
    }

    /// "פתח את המסך": the app's own screen when it has one (pushes as a deep link), else the
    /// office page in the browser.
    private func open(_ path: String?) {
        switch CopilotLogic.destination(path: path, officeWeb: app.environment.officeWeb) {
        case .app(let link): app.pendingRoute = link
        case .web(let url): openURL(url)
        case nil: break
        }
    }
}

// MARK: the answer

/// A guide (the steps and the screen), proposals to confirm, what's still missing, or not
/// allowed.
private struct CopilotAnswer: View {
    let reply: CopilotReplyOut
    let model: CopilotModel
    let open: @MainActor (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            switch reply.kind {
            case .guide where reply.topic != nil:
                Text("copilot.guide.lead")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(BrandColor.inkMuted)
                Text(LocalizedStringKey(CopilotLogic.guideKey(mode: reply.mode, topic: reply.topic ?? "")))
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if reply.path != nil {
                    Button { open(reply.path) } label: {
                        Text("copilot.guide.open").frame(minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                }
            case .action where !(reply.actions ?? []).isEmpty:
                let actions = reply.actions ?? []
                if actions.count > 1 {
                    Text("copilot.action.pick")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    CopilotActionCard(action: action, model: model)
                }
                Text("copilot.aiNote")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            case .clarify:
                let missing = (reply.missing ?? []).filter { $0 != .unknown }
                if let name = reply.unmatched {
                    Text("copilot.clarify.unmatched \(name)").font(.subheadline)
                }
                if missing.contains(.sale) {
                    Text("copilot.clarify.sale").font(.subheadline)
                } else if !missing.isEmpty {
                    Text("copilot.clarify.lead \(missing.map(CopilotCopy.field).joined(separator: ", "))")
                        .font(.subheadline)
                }
                openLink
            case .notAllowed:
                Text("copilot.notAllowed").font(.subheadline)
                openLink
            default:
                Text("copilot.unknown").font(.subheadline)
            }
        }
        .foregroundStyle(BrandColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s3)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var openLink: some View {
        if reply.path != nil {
            Button { open(reply.path) } label: {
                Text("copilot.guide.open").frame(minHeight: 44)
            }
            .buttonStyle(.glass)
        }
    }
}

/// One proposal: what it does in words, the sale it is about, and confirm / cancel. A proposal
/// off the allow-list is shown but can't be sent.
private struct CopilotActionCard: View {
    @Environment(\.fmt) private var fmt
    let action: CopilotActionOut
    let model: CopilotModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            CopilotCopy.title(action, fmt: fmt)
                .font(.body.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let sale = action.sale {
                CopilotCopy.saleLine(sale, fmt: fmt)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
            }
            if let held = action.held, action.kind == .giveStock || action.kind == .takeBack {
                Text("copilot.action.held \(Bidi.ltr(String(held)))")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if let stand = action.branchName, action.sale == nil {
                Text("copilot.action.stand \(stand)")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if action.requestOnly == true {
                Text("copilot.action.request")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.actionProblems[action] {
                ProblemBanner(error: problem)
            }
            if model.isAllowed(action) {
                HStack(spacing: Space.s2) {
                    Button {
                        Task { await model.confirm(action) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.running == action { ProgressView() }
                            Text(action.requestOnly == true ? LocalizedStringKey("copilot.action.confirmRequest") : LocalizedStringKey("copilot.action.confirm"))
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(model.running != nil)
                    Button("copilot.action.cancel") { model.dismiss() }
                        .frame(minHeight: 44)
                        .buttonStyle(.glass)
                        .disabled(model.running != nil)
                }
            } else {
                Label("copilot.action.notSendable", systemImage: "hand.raised")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

// MARK: today's checks

/// One likely mistake: the sentence, its fix (when the API sent an allowed one) and its screen.
private struct CopilotCheckRow: View {
    @Environment(\.fmt) private var fmt
    let check: CopilotCheckOut
    let model: CopilotModel
    let open: @MainActor (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            CopilotCopy.check(check, fmt: fmt)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let action = check.action, let problem = model.actionProblems[action] {
                ProblemBanner(error: problem)
            }
            HStack(spacing: Space.s2) {
                if let action = check.action, model.isAllowed(action) {
                    Button {
                        Task { await model.confirm(action) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.running == action { ProgressView() }
                            Text(action.requestOnly == true ? LocalizedStringKey("copilot.checks.requestFix") : LocalizedStringKey("copilot.checks.fix"))
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    .disabled(model.running != nil)
                }
                if check.path != nil {
                    Button { open(check.path) } label: {
                        Text("copilot.checks.open").frame(minHeight: 44)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
        .overlay(alignment: .leading) {
            // A thin edge in the warning colour; the sentence carries the meaning.
            RoundedRectangle(cornerRadius: 2).fill(BrandColor.warning).frame(width: 3).padding(.vertical, Space.s2)
        }
    }
}

// MARK: copy

/// The helper's words, from the catalog (`copilot.*`, the web's `copilot.json`).
enum CopilotCopy {
    static func method(_ raw: String) -> String {
        switch raw {
        case "bit": String(localized: "copilot.methods.bit")
        case "paybox": String(localized: "copilot.methods.paybox")
        case "card": String(localized: "copilot.methods.card")
        default: String(localized: "copilot.methods.cash")
        }
    }

    static func field(_ missing: CopilotMissing) -> String {
        switch missing {
        case .product: String(localized: "copilot.clarify.fields.product")
        case .quantity: String(localized: "copilot.clarify.fields.quantity")
        case .worker: String(localized: "copilot.clarify.fields.worker")
        case .sale: String(localized: "copilot.clarify.fields.sale")
        case .amount: String(localized: "copilot.clarify.fields.amount")
        case .method: String(localized: "copilot.clarify.fields.method")
        case .stand, .unknown: String(localized: "copilot.clarify.fields.stand")
        }
    }

    /// A bare count inside a sentence, isolated so it keeps its place in Hebrew.
    static func number(_ value: Int?) -> String {
        Bidi.ltr(value.map { String($0) } ?? "")
    }

    static func who(_ name: String?) -> String {
        name ?? String(localized: "copilot.checks.someone")
    }

    static func title(_ a: CopilotActionOut, fmt: Fmt) -> Text {
        let product = a.productName ?? ""
        let qty = number(a.quantity)
        let worker = a.workerName ?? ""
        let label = a.label ?? ""
        switch a.kind {
        case .saleMethod:
            return Text("copilot.action.sale_method \(method(a.newMethod ?? "cash"))")
        case .saleCancel:
            return Text("copilot.action.sale_cancel")
        case .saleQuantity:
            let old = number(a.oldQuantity)
            return Text("copilot.action.sale_quantity \(product) \(old) \(qty)")
        case .giveStock:
            return Text("copilot.action.give_stock \(worker) \(qty) \(product)")
        case .takeBack:
            return Text("copilot.action.take_back \(worker) \(qty) \(product)")
        case .waste:
            return Text("copilot.action.waste \(qty) \(product)")
        case .restock:
            return Text("copilot.action.restock \(qty) \(product)")
        case .setPrice:
            let old = fmt.money(a.oldPriceAgorot ?? 0)
            let new = fmt.money(a.amountAgorot ?? 0)
            return Text("copilot.action.set_price \(product) \(old) \(new)")
        case .expense:
            let amount = fmt.money(a.amountAgorot ?? 0)
            return Text("copilot.action.expense \(label) \(amount)")
        case .unknown:
            return Text("copilot.action.other")
        }
    }

    /// "מכירה של דנה ב-14:05 · 2 × ורד · ₪45 · מזומן".
    static func saleLine(_ s: CopilotSaleOut, fmt: Fmt) -> Text {
        let name = who(s.workerName)
        let time = fmt.clock(s.soldAt)
        let items = CopilotLogic.saleItems(s)
        let total = fmt.money(s.totalAgorot)
        let paid = method(s.method)
        return Text("copilot.action.sale \(name) \(time) \(items) \(total) \(paid)")
    }

    static func check(_ c: CopilotCheckOut, fmt: Fmt) -> Text {
        let n = c.count ?? 1
        switch c.kind {
        case .duplicateSale:
            if let s = c.sale {
                let name = who(s.workerName)
                let time = fmt.clock(s.soldAt)
                let total = fmt.money(s.totalAgorot)
                return Text("copilot.checks.duplicate_sale \(name) \(time) \(total)")
            }
        case .oddQuantity:
            if let s = c.sale {
                let name = who(s.workerName)
                let time = fmt.clock(s.soldAt)
                let qty = number(c.quantity)
                let usual = number(c.usual)
                let product = c.productName ?? ""
                return Text("copilot.checks.odd_quantity \(name) \(time) \(qty) \(usual) \(product)")
            }
        case .receiptsWaiting:
            return Text("copilot.checks.receipts_waiting \(n)")
        case .saleRequests:
            return Text("copilot.checks.sale_requests \(n)")
        case .stockReports:
            return Text("copilot.checks.stock_reports \(n)")
        case .unknown:
            break
        }
        return Text("copilot.checks.title")
    }
}
