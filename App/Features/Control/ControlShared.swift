import EponaKit
import SwiftUI

// Shared pieces of the stand control center: the stock-status dot and label (the only place
// green / orange / red appear, always next to a word or the numbers), "12 מתוך 34 זרים", the
// worker's face and tag, product photos loaded from the API's signed links, the routes.

extension StockStatus {
    /// Green / orange / red for stock only; grey before anything was handed out.
    var color: Color {
        switch self {
        case .good: BrandColor.success
        case .low: BrandColor.warning
        case .urgent: BrandColor.danger
        case .notHanded, .unknown: BrandColor.lineStrong
        }
    }

    /// Text colour for the status word.
    var textColor: Color {
        switch self {
        case .good: BrandColor.success
        case .low: BrandColor.warning
        case .urgent: BrandColor.danger
        case .notHanded, .unknown: BrandColor.inkMuted
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .good: "control.status.good"
        case .low: "control.status.low"
        case .urgent: "control.status.urgent"
        case .notHanded, .unknown: "control.status.none"
        }
    }
}

/// The status as a small coloured dot; its label is read by VoiceOver.
struct StatusDot: View {
    let status: StockStatus
    var size: CGFloat = 12

    var body: some View {
        Circle()
            .fill(status.color)
            .frame(width: size, height: size)
            .accessibilityLabel(Text(status.label))
    }
}

/// Dot + word ("צריך חיזוק דחוף").
struct StatusLabel: View {
    let status: StockStatus

    var body: some View {
        HStack(spacing: Space.s1) {
            StatusDot(status: status, size: 10).accessibilityHidden(true)
            Text(status.label)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(status.textColor)
    }
}

/// "12 מתוך 34 זרים" with the number left in bold, or "עוד לא חולק" before anything was handed
/// out (never "0 מתוך 0").
struct StockFraction: View {
    let left: Int
    let supplied: Int
    let unit: String

    var body: some View {
        if StockLevel.showsFraction(left: left, supplied: supplied) {
            Text("control.fraction \(left) \(supplied) \(unit)")
                .monospacedDigit()
        } else {
            Text("control.status.none")
        }
    }
}

/// The worker's photo (a signed link) or their initials on a soft colour of their own (the id
/// hashed into a small brand palette, `AccentHash`, so a worker keeps their colour everywhere).
struct WorkerFace: View {
    let name: String
    let photo: String?
    var size: CGFloat = 48
    /// The worker's id, for their colour; meadow without one.
    var id: UUID? = nil

    private var hue: AccentHue { id.map { AccentHash.hue(for: $0) } ?? .meadow }

    var body: some View {
        ZStack {
            Circle().fill(BrandColor.surfaceRaised)
            Circle().fill(hue.soft)
            Text(Self.initials(name))
                .font(.custom("Assistant-Bold", fixedSize: size * 0.38))
                .foregroundStyle(hue.color)
            if let photo {
                SignedThumb(path: photo, size: size, circle: true)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    static func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap { $0.first.map(String.init) }.joined()
    }
}

/// "דנה כהן #129": the number isolated so it never flips in Hebrew.
struct WorkerTag: View {
    let name: String
    let number: Int?

    var body: some View {
        HStack(spacing: Space.s1) {
            Text(name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink).lineLimit(1)
            if let number {
                Text(verbatim: Bidi.ltr("#\(number)"))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
    }
}

/// A product's photo (signed link, loaded asynchronously), or a soft tile with its first letter.
/// `tint` gives the backdrop a soft colour (the sale screen: one per category).
struct ProductThumb: View {
    let name: String
    let path: String?
    var size: CGFloat = 56
    var tint: Color? = nil

    var body: some View {
        ZStack {
            if let tint {
                RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceRaised)
                RoundedRectangle(cornerRadius: Radius.md).fill(AccentHue.background(for: tint))
            } else {
                RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
            }
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)))
                .font(.custom("Assistant-Bold", fixedSize: size * 0.4))
                .foregroundStyle(tint ?? BrandColor.inkMuted)
            if let path {
                SignedThumb(path: path, size: size, circle: false)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: Radius.md))
        .accessibilityHidden(true)
    }
}

/// A signed image filled into a square; nothing (the placeholder behind shows) until it loads
/// or when it fails. Fades in unless Reduce Motion is on.
struct SignedThumb: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.signedPhotoFailed) private var photoFailed
    let path: String
    let size: CGFloat
    let circle: Bool
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .transition(.opacity)
            } else {
                Color.clear.frame(width: size, height: size)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image != nil)
        .task(id: path) {
            image = await app.signedImage(path)
            // An expired or rotated link: the screen may fetch fresh ones (the till).
            if image == nil, !Task.isCancelled { photoFailed?() }
        }
    }
}

/// What a screen does when one of its signed photos fails to load: the till refetches its
/// catalog for fresh links (`PosModel.photoFailed`, the web's `onPhotoError`). Nil elsewhere.
private struct SignedPhotoFailedKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable () -> Void)? = nil
}

extension EnvironmentValues {
    var signedPhotoFailed: (@MainActor @Sendable () -> Void)? {
        get { self[SignedPhotoFailedKey.self] }
        set { self[SignedPhotoFailedKey.self] = newValue }
    }
}

/// A labelled money cell (the tills).
struct TillCell: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(value).font(.sansBold(20, relativeTo: .title3)).monospacedDigit().foregroundStyle(BrandColor.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s3)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.sm))
        .accessibilityElement(children: .combine)
    }
}

/// The live till of the business or one worker: cash expected (with the float, minus
/// expenses), Bit, PayBox, card when used, and held Bit/PayBox apart.
struct TillGrid: View {
    @Environment(\.fmt) private var fmt
    let till: ControlTillOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s2)], spacing: Space.s2) {
                TillCell(title: "pay.cash", value: fmt.money(ControlMoney.whole(till.cashExpectedAgorot)))
                TillCell(title: "pay.bit", value: fmt.money(ControlMoney.whole(till.bitAgorot)))
                TillCell(title: "pay.paybox", value: fmt.money(ControlMoney.whole(till.payboxAgorot)))
                if till.cardAgorot != 0 {
                    TillCell(title: "pay.card", value: fmt.money(ControlMoney.whole(till.cardAgorot)))
                }
            }
            if till.heldAgorot > 0 {
                Label {
                    Text("control.held \(fmt.money(till.heldAgorot))")
                } icon: {
                    BrandIcon("clock")
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            }
        }
    }
}

/// Where the control center's links go (registered by the Today and Stands stacks).
enum ControlRoute: Hashable {
    case employees
    case employee(UUID)
    /// The employee's screen opened on their sales.
    case employeeSales(UUID)
    case openDay(worker: UUID?, branch: UUID?)
    case transfers
    /// העברת זרים (`ManualTransferView`): from a stand to another now, optionally preset.
    case manualTransfer(from: UUID?, to: UUID?)
    /// היסטוריית העברות (`TransferHistoryView`): the day's transfers with "בטל העברה".
    case transferHistory
    case closes
    case stand(UUID)
    /// ניהול מלאי לדוכן (`StandSupplyView`).
    case standSupply(UUID)
    case map
    /// סגירת יום (`DayEndView`), its history and one frozen close.
    case dayEnd
    case dayEndHistory
    case dayEndClosing(UUID)
    /// The payment photos queue (from the day's unverified receipts).
    case proofs
    /// דיווחי מלאי (`StockReportsView`): employees' waste / returns / short deliveries to approve.
    case stockReports
    /// בקשות לתיקון מכירה (`SaleCorrectionRequestsView`): employees' "דווח על טעות".
    case saleCorrections
}

struct ControlDestination: View {
    @Environment(AppModel.self) private var app
    let route: ControlRoute
    let scope: BusinessScope

    var body: some View {
        switch route {
        case .employees: EmployeesView(model: scope.employees)
        case .employee(let id): EmployeeDetailScreen(model: EmployeeDetailModel(api: app.api, workerID: id))
        case .employeeSales(let id): EmployeeDetailScreen(model: EmployeeDetailModel(api: app.api, workerID: id), start: .sales)
        case .openDay(let worker, let branch): OpenDayScreen(model: StockIssueModel(api: app.api, worker: worker, branch: branch))
        case .transfers: StandTransfersView(model: scope.control)
        case .manualTransfer(let from, let to):
            ManualTransferScreen(model: ManualTransferModel(api: app.api, from: from, to: to))
        case .transferHistory: TransferHistoryView()
        case .closes: ClosesReviewView(model: scope.ops)
        case .stand(let id): StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
        case .standSupply(let id): StandSupplyScreen(branchID: id)
        case .map: StandsMapView(model: scope.chain)
        case .dayEnd: DayEndScreen()
        case .dayEndHistory: DayEndHistoryScreen()
        case .dayEndClosing(let id): DayEndClosingScreen(closingID: id)
        case .proofs: ProofsLinkView(model: scope.ops, openID: nil)
        case .stockReports: StockReportsScreen()
        case .saleCorrections: SaleCorrectionRequestsScreen()
        }
    }
}

/// Keeps a pushed screen's model for the screen's life: the destination is rebuilt whenever the
/// polling home re-renders, and only the first model is kept (typed quantities survive).
struct OpenDayScreen: View {
    @State private var model: StockIssueModel

    init(model: StockIssueModel) { _model = State(initialValue: model) }

    var body: some View { OpenDayView(model: model) }
}

struct EmployeeDetailScreen: View {
    @State private var model: EmployeeDetailModel

    private let start: EmployeeDetailView.Pane

    init(model: EmployeeDetailModel, start: EmployeeDetailView.Pane = .stock) {
        _model = State(initialValue: model)
        self.start = start
    }

    var body: some View { EmployeeDetailView(model: model, start: start) }
}

enum ControlCopy {
    static func method(_ key: String) -> String {
        String(localized: OpsCopy.method(key))
    }

    static func transferStatus(_ s: StandTransferStatus) -> LocalizedStringResource {
        switch s {
        case .pending: "control.transfer.pending"
        case .accepted: "control.transfer.accepted"
        case .declined: "control.transfer.declined"
        case .cancelled: "control.transfer.cancelled"
        case .expired: "control.transfer.expired"
        case .undone: "control.transfer.undone"
        case .ignored, .unknown: "control.transfer.ignored"
        }
    }

    static func transferTone(_ s: StandTransferStatus) -> Tone {
        switch s {
        case .pending: .info
        case .accepted: .success
        case .declined: .danger
        case .cancelled, .expired, .ignored, .undone, .unknown: .neutral
        }
    }

    /// The ledger kinds in the stock history ("קיבל בפתיחה", "תוספת", "העברה", …).
    static func historyKind(_ kind: String) -> LocalizedStringResource {
        switch kind {
        case "issued": "control.history.issued"
        case "received": "control.history.received"
        case "transfer_in": "control.history.transferIn"
        case "transfer_out": "control.history.transferOut"
        case "returned": "control.history.returned"
        case "waste": "control.history.waste"
        case "handover_in": "control.history.handoverIn"
        case "handover_out": "control.history.handoverOut"
        case "handover_gap": "control.history.handoverGap"
        case "sold": "control.history.sold"
        default: "control.history.other"
        }
    }

    static func notice(_ n: ControlCenterModel.Notice) -> LocalizedStringResource {
        switch n {
        case .transferSent: "control.notice.transferSent"
        case .transferIgnored: "control.notice.transferIgnored"
        case .transferCancelled: "control.notice.transferCancelled"
        case .discountReviewed: "control.notice.discountReviewed"
        case .stockAdded: "control.notice.stockAdded"
        case .standChanged: "control.notice.standChanged"
        case .gmailSaved: "control.notice.gmailSaved"
        case .gmailRemoved: "control.notice.gmailRemoved"
        case .roleChanged: "control.notice.roleChanged"
        case .ownerPromoted: "control.notice.ownerPromoted"
        case .transferArrived(let to): "control.notice.transferArrived \(to)"
        case .transferDone(let to): "control.notice.transferDone \(to)"
        case .stockRemoved(let name): "control.notice.stockRemoved \(name)"
        case .manualUndone(let from): "control.manual.undone \(from)"
        }
    }
}

/// A short confirmation at the top of a screen after a tap, gone after a few seconds.
/// "היום נסגר ב-21:40 · מתחילים מחדש": today was closed with End of Day, so the control
/// center shows a fresh day; the link opens the day's summary.
struct DayClosedBanner: View {
    @Environment(\.fmt) private var fmt
    let closed: DayClosedOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.dayClosed \(fmt.clock(closed.closedAt))")
                        .font(.subheadline.weight(.bold))
                    if !closed.closedByName.isEmpty {
                        Text("control.dayClosedBy \(closed.closedByName)")
                            .font(.footnote)
                    }
                }
            } icon: {
                BrandIcon("checkmark.seal")
            }
            NavigationLink(value: ControlRoute.dayEnd) {
                Text("control.dayClosedReport")
                    .font(.subheadline.weight(.semibold))
                    .underline()
                    .frame(minHeight: 44)
            }
        }
        .foregroundStyle(BrandColor.tintSkyInk)
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.tintSky, in: .rect(cornerRadius: Radius.lg))
    }
}

struct NoticeBanner: View {
    let text: LocalizedStringResource

    var body: some View {
        Label {
            Text(text)
        } icon: {
            BrandIcon("checkmark.circle.fill")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(BrandColor.ink)
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }
}

extension Fmt {
    /// "יום שני, 5 באוקטובר 2026" / "Monday, October 5, 2026" for a business day.
    func longDay(_ day: LocalDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale == .en ? "en_US" : "he_IL")
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMMy")
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }

    /// "יום שני, 5 באוקטובר": today's screens, no year.
    func weekdayAndDay(_ day: LocalDate) -> String { dayText(day, "EEEEdMMMM") }
    /// "27 בדצמ׳" in a range of days.
    func shortDay(_ day: LocalDate) -> String { dayText(day, "dMMM") }
    /// "ב׳" under a chart's bar.
    func weekdayLetter(_ day: LocalDate) -> String { dayText(day, "EEEEE") }

    private func dayText(_ day: LocalDate, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale == .en ? "en_US" : "he_IL")
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }

    /// The weekday's name ("יום שני" / "Monday") for "vs last Monday".
    func weekdayName(_ day: LocalDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale == .en ? "en_US" : "he_IL")
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate("EEEE")
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }
}
