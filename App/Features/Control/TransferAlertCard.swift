import EponaKit
import SwiftUI

/// The transfer alert card ("המלצת העברה", the web's `control/TransferAlert.tsx`, built from the
/// stand screens' own pieces): where it goes ("להעביר ממחנה 80 ל-BIG"), each product type as its
/// photo with how many and its full name, the server's sentence (from the numbers only), and
/// "המלאי עכשיו": both stands' stock of those products. "בוצע" records that it already moved
/// (`POST /v1/stall-ops/transfers/batch`, `done`, one client uuid per product kept for retries),
/// and the card turns into the result: each stand's new stock with its change. "פתח" opens the
/// full sheet (change quantities, send it for the receiving stand to confirm, or ignore it).
struct TransferAlertCard: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let suggestion: StandTransferSuggestionOut
    let model: ControlCenterModel
    let canAct: Bool
    /// Floating over a screen: a shadow and the alert's VoiceOver role.
    var floating = false
    let onOpen: () -> Void
    /// Just before "בוצע" posts: the caller keeps this card on screen even when the reload that
    /// follows takes the suggestion off the control center.
    var onSend: () -> Void = {}
    var onDone: () -> Void = {}
    var onClose: (() -> Void)? = nil

    @State private var clientUUIDs: [UUID: String] = [:]
    @State private var doneAt: Date?
    @State private var failed: APIError?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        Card {
            if let doneAt {
                result(doneAt)
            } else {
                proposal
            }
        }
        .shadow(color: floating ? .black.opacity(0.18) : .clear, radius: 16, y: 6)
        .animation(Motion.snappy(reduceMotion), value: doneAt)
        .sensoryFeedback(.success, trigger: doneAt)
        .onAppear {
            if clientUUIDs.isEmpty { clientUUIDs = TransferAlert.clientUUIDs(suggestion) }
        }
    }

    // MARK: the suggestion

    @ViewBuilder private var proposal: some View {
        HStack(spacing: Space.s2) {
            AccentChip(symbol: "arrow.left.arrow.right", color: AccentHue.meadow.color, size: 28)
            Text("control.transferAlert.kicker")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.inkMuted)
            Spacer(minLength: Space.s2)
            closeButton
        }
        Text("control.transferAlert.title \(Place.name(.from, suggestion.fromName, locale: locale)) \(Place.name(.to, suggestion.toName, locale: locale))")
            .font(.title2.weight(.bold))
            .foregroundStyle(BrandColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s3, alignment: .top)],
                  alignment: .center, spacing: Space.s3) {
            ForEach(suggestion.items) { tile($0) }
        }
        // The long sentence once, folded behind "למה?"; the title and the tiles already say what to do.
        if !suggestion.sentence(locale: locale).isEmpty {
            DisclosureGroup {
                Text(verbatim: suggestion.sentence(locale: locale))
                    .font(.body)
                    .foregroundStyle(BrandColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                    .padding(.top, Space.s1)
            } label: {
                Text("control.suggestion.why")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
        Text("control.transferAlert.before")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(BrandColor.inkMuted)
        TransferStockTable(from: suggestion.fromName, to: suggestion.toName, rows: TransferAlert.before(suggestion))
        if let failed { ProblemBanner(error: failed) }
        if canAct {
            HStack(spacing: Space.s2) {
                Button {
                    Task { await done() }
                } label: {
                    Group {
                        if model.busy {
                            ProgressView()
                        } else {
                            Label("control.transferAlert.done", systemImage: "checkmark.circle")
                        }
                    }
                    .primaryActionLabel()
                }
                .buttonStyle(.glassProminent)
                .layoutPriority(1)
                Button(action: onOpen) {
                    Text("control.transferAlert.open")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 72, minHeight: 56)
                }
                .buttonStyle(.glass)
            }
            .disabled(model.busy)
            Text("control.transferAlert.doneHint")
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A product type: its photo, how many on a badge, and its full name.
    private func tile(_ line: TransferLineOut) -> some View {
        let name = line.name(locale: locale)
        return VStack(spacing: Space.s1) {
            ProductThumb(name: name, path: line.photoUrl, size: 72)
                .overlay(alignment: .topTrailing) {
                    Text(verbatim: String(line.quantity))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.onMeadow)
                        .padding(.horizontal, Space.s2)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(BrandColor.meadow, in: .capsule)
                        .offset(x: 6, y: -6)
                }
            Text(verbatim: name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Space.s1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(line.quantity) \(name)"))
    }

    // MARK: the result

    @ViewBuilder private func result(_ at: Date) -> some View {
        HStack(spacing: Space.s2) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(BrandColor.success)
                .accessibilityHidden(true)
            Text("control.transferAlert.doneTitle")
                .font(.headline)
                .foregroundStyle(BrandColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            closeButton
        }
        .padding(Space.s3)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .contain)
        Text("control.transferAlert.after")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(BrandColor.inkMuted)
        TransferStockTable(from: suggestion.fromName, to: suggestion.toName, rows: TransferAlert.after(suggestion))
        Label("control.transferAlert.synced", systemImage: "arrow.triangle.2.circlepath")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(BrandColor.ink)
        Text("control.transferAlert.doneAt \(fmt.clock(at))")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
    }

    @ViewBuilder private var closeButton: some View {
        if let onClose {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("control.transferAlert.close"))
        }
    }

    private func done() async {
        // One uuid per product, kept across retries (a refreshed suggestion may add a product).
        clientUUIDs.merge(TransferAlert.clientUUIDs(suggestion)) { kept, _ in kept }
        onSend()
        if await model.markDone(suggestion, clientUUIDs: clientUUIDs) {
            failed = nil
            doneAt = Date()
            model.notice = .transferDone(suggestion.toName)
            onDone()
        } else {
            failed = model.problem
        }
    }
}

/// Both stands' stock of the products moved: a row per type (photo + full name, never cut), a
/// column per stand, the receiving stand's tinted. Zero shows in the danger colour; after "בוצע"
/// each count carries its change (↓ −n at the sender, ↑ +n at the receiver).
struct TransferStockTable: View {
    /// One product row: its name, photo and each stand's count with the change.
    struct Cell: Identifiable, Hashable {
        let id: UUID
        let name: String
        let photoUrl: String?
        let from: Int
        let to: Int
        let fromDelta: Int
        let toDelta: Int
    }

    let from: String
    let to: String
    let cells: [Cell]

    init(from: String, to: String, rows: [TransferAlert.Row]) {
        self.from = from
        self.to = to
        let locale = AppLocale.current.rawValue
        cells = rows.map {
            Cell(
                id: $0.id, name: $0.line.name(locale: locale), photoUrl: $0.line.photoUrl,
                from: $0.from, to: $0.to, fromDelta: $0.fromDelta, toDelta: $0.toDelta)
        }
    }

    /// The urgent alert's transfer card (`UrgentTransferLogic`).
    init(from: String, to: String, urgent rows: [UrgentTransferLogic.Row]) {
        self.from = from
        self.to = to
        cells = rows.map {
            Cell(
                id: $0.id, name: $0.line.name(AppLocale.current), photoUrl: $0.line.photoUrl,
                from: $0.from, to: $0.to, fromDelta: $0.fromDelta, toDelta: $0.toDelta)
        }
    }

    private let column: CGFloat = 84

    var body: some View {
        Grid(alignment: .center, horizontalSpacing: 0, verticalSpacing: 0) {
            // Modifiers go on the cells: a modified GridRow would become one spanning cell.
            GridRow {
                Text("control.transferAlert.product")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(BrandColor.inkMuted)
                    .padding(Space.s2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(BrandColor.surfaceSunken)
                    .gridColumnAlignment(.leading)
                header(from, tinted: false)
                header(to, tinted: true)
            }
            ForEach(cells) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    HStack(spacing: Space.s2) {
                        ProductThumb(name: row.name, path: row.photoUrl, size: 40)
                        Text(verbatim: row.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.s2)
                    count(row.from, delta: row.fromDelta, tinted: false)
                    count(row.to, delta: row.toDelta, tinted: true)
                }
            }
        }
        .background(BrandColor.surface)
        .clipShape(.rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    private func header(_ name: String, tinted: Bool) -> some View {
        Text(verbatim: name)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tinted ? BrandColor.ink : BrandColor.inkMuted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Space.s2)
            .frame(width: column)
            .frame(maxHeight: .infinity)
            .background(tinted ? AccentHue.meadow.soft : .clear)
            .background(BrandColor.surfaceSunken)
    }

    private func count(_ value: Int, delta: Int, tinted: Bool) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: String(value))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(value <= 0 ? BrandColor.danger : BrandColor.ink)
            if delta != 0 {
                HStack(spacing: 2) {
                    Image(systemName: delta > 0 ? "arrow.up" : "arrow.down")
                    Text(verbatim: Bidi.ltr("\(delta > 0 ? "+" : "−")\(abs(delta))"))
                }
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(delta > 0 ? BrandColor.success : BrandColor.danger)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(delta > 0
                    ? Text("control.transferAlert.added \(abs(delta))")
                    : Text("control.transferAlert.removed \(abs(delta))"))
            }
        }
        .padding(Space.s2)
        .frame(width: column)
        .frame(maxHeight: .infinity)
        .background(tinted ? AccentHue.meadow.soft : .clear)
    }
}
