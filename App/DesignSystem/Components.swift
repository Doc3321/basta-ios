import EponaKit
import SwiftUI

// Building blocks. Liquid Glass is for the functional layer (controls, floating bars, chips over
// the map, the till's product buttons); content sits on solid token surfaces, as Apple's
// "Adopting Liquid Glass" asks. Every custom translucent layer checks Reduce Transparency.

/// The screen's ground: the oat surface with a soft accent glow at the top that the glass
/// controls pick up. Solid surface only under Reduce Transparency.
struct Backdrop: View {
    @Environment(Theme.self) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            BrandColor.surface
            if !reduceTransparency {
                LinearGradient(
                    colors: [theme.accent.opacity(0.16), BrandColor.surface.opacity(0)],
                    startPoint: .top, endPoint: .center)
            }
        }
        .ignoresSafeArea()
    }
}

/// A solid content card on the surface.
struct Card<Content: View>: View {
    var padding: CGFloat = Space.s4
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// Tappable content tiles (the till's products and combinations, photo-sale candidates): a solid
/// raised surface with a press feedback. Apple's Liquid Glass guidance keeps glass for the
/// navigation and controls layer (bars, floating buttons, the payment buttons); a dense grid of
/// glass tiles over content reads poorly and costs GPU time.
struct TileButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = Radius.lg
    /// A faint wash over the surface (combinations use the brand's second colour).
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        TileBody(configuration: configuration, cornerRadius: cornerRadius, tint: tint)
    }

    private struct TileBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration
        let cornerRadius: CGFloat
        let tint: Color?

        var body: some View {
            let pressed = configuration.isPressed && isEnabled
            configuration.label
                .background {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(BrandColor.surfaceRaised)
                        .overlay { if let tint { RoundedRectangle(cornerRadius: cornerRadius).fill(tint) } }
                }
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(pressed ? BrandColor.lineStrong : BrandColor.line, lineWidth: 1))
                .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: pressed)
        }
    }
}

/// A big number with its label and an optional change chip ("+12% vs last week").
struct MetricTile: View {
    let title: LocalizedStringKey
    let value: String
    var change: String? = nil
    var positive: Bool = true
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s1) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(BrandColor.inkMuted)
            Text(value)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let change {
                Label(change, systemImage: positive ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(positive ? BrandColor.success : BrandColor.danger)
                    .labelStyle(.titleAndIcon)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// A small floating glass chip (status over the map, live indicator).
struct GlassChip: View {
    let text: Text
    var symbol: String? = nil
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: Space.s1) {
            if let symbol { Image(systemName: symbol) }
            text
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .glassEffect(.regular.tint(tint), in: .capsule)
    }
}

/// A pulsing dot for "live".
struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        Circle()
            .fill(BrandColor.success)
            .frame(width: 8, height: 8)
            .opacity(on ? 0.35 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { on = true }
            }
            .accessibilityHidden(true)
    }
}

/// A problem document as a calm inline banner (copy keyed by problem type).
struct ProblemBanner: View {
    let error: APIError
    var retry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: error == .network ? "wifi.slash" : "exclamationmark.triangle.fill")
                .foregroundStyle(error == .network ? BrandColor.warning : BrandColor.danger)
            Text(ProblemCopy.text(for: error))
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let retry {
                Button("action.retry", action: retry)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }
}

enum ProblemCopy {
    /// Copy per problem type (`urn:epona:problem:<key>`), the same keys as the web's
    /// `messages/*/problems.json`.
    static let byKey: [String: LocalizedStringResource] = [
        "bad-credentials": "problem.bad-credentials",
        "mfa-invalid": "problem.mfa-invalid",
        "otp-invalid": "problem.otp-invalid",
        "otp-expired": "problem.otp-expired",
        "otp-cooldown": "problem.otp-cooldown",
        "rate-limited": "problem.rate-limited",
        "credits-exhausted": "problem.credits-exhausted",
        "ai-unavailable": "problem.ai-unavailable",
        "insights-not-understood": "problem.insights-not-understood",
        "sms-unavailable": "problem.sms-unavailable",
        "phone-no-account": "problem.phone-no-account",
        "phone-sms-only": "problem.phone-sms-only",
        "pin-invalid": "problem.pin-invalid",
        "pin-locked": "problem.pin-locked",
        "pos-worker-invalid": "problem.pos-worker-invalid",
        "branch-forbidden": "problem.branch-forbidden",
        "branch-default": "problem.branch-default",
        "branch-last": "problem.branch-last",
        "branch-not-archived": "problem.branch-not-archived",
        "sold-out": "problem.sold-out",
        "google-no-account": "problem.google-no-account",
        "apple-no-account": "problem.apple-no-account",
        "google-failed": "problem.provider-failed",
        "apple-failed": "problem.provider-failed",
        "apple-token-invalid": "problem.provider-failed",
        "handoff-expired": "problem.provider-failed",
        "handoff-mismatch": "problem.provider-failed",
        "google-unavailable": "problem.provider-unavailable",
        "apple-unavailable": "problem.provider-unavailable",
        "apple-off": "problem.apple-off",
        "apple-other-business": "problem.apple-other-business",
        "apple-sandbox": "problem.apple-sandbox",
        "apple-unverified": "problem.apple-unverified",
        // Business hub screens.
        "feature-off": "problem.feature-off",
        "message-limit": "problem.message-limit",
        "email-unverified": "problem.email-unverified",
        "broadcast-blocked": "problem.broadcast-blocked",
        "broadcast-past": "problem.broadcast-past",
        "broadcast-audience": "problem.broadcast-audience",
        "broadcast-not-scheduled": "problem.conflict",
        "ops-suggestion-stale": "problem.ops-suggestion-stale",
        "ops-already-acted": "problem.ops-already-acted",
        "ops-supply-applied": "problem.ops-supply-applied",
        "ops-supply-day": "problem.ops-supply-day",
        "ops-export-range": "problem.ops-export-range",
        "ops-export-pending": "problem.ops-export-pending",
        "quote-locked": "problem.quote-locked",
        "quote-no-contact": "problem.quote-no-contact",
        "quote-move": "problem.quote-move",
        "quote-empty": "problem.quote-empty",
        "quote-valid-until": "problem.quote-valid-until",
        "invoicing-no-contact": "problem.invoicing-no-contact",
        "invoicing-not-retryable": "problem.conflict",
        "invoicing-not-issued": "problem.conflict",
        "gift-card-not-found": "problem.gift-card-not-found",
        "gift-card-amount": "problem.gift-card-amount",
        "gift-card-void": "problem.gift-card-void",
        "subscription-cancelled": "problem.subscription-cancelled",
        "stall-hours": "problem.stall-hours",
        "stall-place": "problem.stall-place",
        "stall-past": "problem.stall-hours",
        // Menu, handover, competitions.
        "product-code-taken": "problem.product-code-taken",
        "handover-pin-required": "problem.handover-pin-required",
        "handover-pending": "problem.handover-pending",
        "handover-done": "problem.handover-done",
        "handover-not-disputed": "problem.handover-done",
        "station-closed": "problem.station-closed",
        "worker-on-shift": "problem.worker-on-shift",
        "google-email-taken": "problem.google-email-taken",
        "google-email-invalid": "problem.google-email-invalid",
        "branch-inactive": "problem.branch-inactive",
        "competition-over": "problem.competition-over",
        // Appointments.
        "slot-taken": "problem.slot-taken",
        "staff-not-for-type": "problem.staff-not-for-type",
        "appointment-not-booked": "problem.appointment-not-booked",
        "appointment-paid": "problem.appointment-paid",
        "appointment-not-paid": "problem.appointment-not-paid",
        "barber-exists": "problem.barber-exists",
        "barber-has-appointments": "problem.barber-has-appointments",
        "bad-phone": "problem.bad-phone",
        // The stand control center.
        "transfer-short": "problem.transfer-short",
        "transfer-incomplete": "problem.transfer-incomplete",
        "report-over-held": "problem.report-over-held",
        "transfer-decided": "problem.transfer-decided",
        "transfer-no-station": "problem.transfer-no-station",
        "day-end-checklist": "problem.day-end-checklist",
        "transfer-closed": "problem.transfer-closed",
        "worker-photo-invalid": "problem.worker-photo-invalid",
        // The team invite link (row problems and refused creates use the same slugs).
        "phone-invalid": "problem.phone-invalid",
        "phone-duplicate": "problem.phone-duplicate",
        "phone-owner": "problem.phone-owner",
        "login-linked": "problem.login-linked",
        "name-required": "problem.name-required",
        "branch-not-allowed": "problem.branch-not-allowed",
        "plan-limit": "problem.plan-limit",
        "plan-units": "problem.plan-units",
        // Deleting a product (the combinations it is in come in `detail`).
        "product-in-combo": "problem.product-in-combo",
        // Managing a worker: deleting them, making them an owner, roles.
        "worker-is-owner": "problem.worker-is-owner",
        "owner-needs-account": "problem.owner-needs-account",
        "owner-email-required": "problem.owner-email-required",
        "role-self": "problem.role-self",
        "role-forbidden": "problem.role-forbidden",
        "worker-no-login": "problem.worker-no-login",
        "worker-holds-stock": "problem.worker-holds-stock",
        "login-owner": "problem.login-owner",
        "staff-seats-full": "problem.staff-seats-full",
        "reverify-required": "problem.reverify-required",
        // Stand problems the web added (supply limits, closed days, accounts in two businesses).
        "over-supply": "problem.over-supply",
        "stand-day-closed": "problem.stand-day-closed",
        "day-closed": "problem.day-closed",
        "day-in-future": "problem.day-in-future",
        "day-end-warnings": "problem.day-end-warnings",
        "google-email-other-business": "problem.google-email-other-business",
        "phone-in-other-business": "problem.phone-in-other-business",
        "transfer-branch-mismatch": "problem.transfer-branch-mismatch",
        // Owner insights.
        "accountant-email-missing": "problem.accountant-email-missing",
        "forecast-day": "problem.forecast-day",
        // Pre-orders.
        "preorder-closed": "problem.preorder-closed",
        "preorder-sold-out": "problem.preorder-sold-out",
        "preorder-date-taken": "problem.preorder-date-taken",
        "preorder-item-taken": "problem.preorder-item-taken",
        "preorder-cap-below-reserved": "problem.preorder-cap-below-reserved",
        "preorder-owner-only": "problem.preorder-owner-only",
        "preorder-past": "problem.preorder-past",
        "preorder-rest-day": "problem.preorder-rest-day",
        "preorder-cutoff": "problem.preorder-cutoff",
        "preorder-window": "problem.preorder-window",
        "preorder-unpaid": "problem.preorder-unpaid",
        "preorder-not-today": "problem.preorder-not-today",
        // Stand screens: till, shifts, presence, receipts, transfers, profit.
        "preview-read-only": "problem.preview-read-only",
        "nothing-to-confirm": "problem.nothing-to-confirm",
        "stock-report-decided": "problem.stock-report-decided",
        "transfer-same": "problem.transfer-same",
        "transfer-duplicate-product": "problem.transfer-duplicate-product",
        "status-thresholds": "problem.status-thresholds",
        "period-invalid": "problem.period-invalid",
        "wage-type-unknown": "problem.wage-type-unknown",
        "no-open-shift": "problem.no-open-shift",
        "presence-consent-required": "problem.presence-consent-required",
        "presence-consent-version": "problem.presence-consent-version",
        "presence-disabled": "problem.presence-disabled",
        "pos-void-pin": "problem.pos-void-pin",
        "pos-void-manager": "problem.pos-void-manager",
        "pos-shift-closed": "problem.pos-shift-closed",
        "pos-not-your-shift": "problem.pos-not-your-shift",
        "pin-weak": "problem.pin-weak",
        "combo-unavailable": "problem.combo-unavailable",
        "handover-not-yours": "problem.handover-not-yours",
        "handover-same-worker": "problem.handover-same-worker",
        "payment-proof-gallery": "problem.payment-proof-gallery",
        "payment-proof-pending": "problem.payment-proof-pending",
        "payment-proof-reviewed": "problem.payment-proof-reviewed",
        "payment-proof-phone": "problem.payment-proof-phone",
        "qr-amount": "problem.qr-amount",
        "gateway-unavailable": "problem.gateway-unavailable",
        "shift-cancelled": "problem.shift-cancelled",
        "shift-overlap": "problem.shift-overlap",
        "shift-past": "problem.shift-past",
        "shift-wrong-stand": "problem.shift-wrong-stand",
        "swap-closed": "problem.swap-closed",
        "swap-exists": "problem.swap-exists",
        "swap-not-claimed": "problem.swap-not-claimed",
        "swap-taken": "problem.swap-taken",
        "ops-no-suggestion": "problem.ops-no-suggestion",
        "ops-transfer-move": "problem.ops-transfer-move",
        "markdown-below-cost": "problem.markdown-below-cost",
        "markdown-invalid": "problem.markdown-invalid",
        "insights-unknown-name": "problem.insights-unknown-name",
        "insights-whatsapp-phone": "problem.insights-whatsapp-phone",
        "invalid-phone": "problem.invalid-phone",
        "account-deletion-blocked": "problem.account-deletion-blocked",
        "shop-transfer-short": "problem.shop-transfer-short",
        "shop-no-reward": "problem.shop-no-reward",
        // Shop orders and products.
        "shop-already-paid": "problem.shop-already-paid",
        "shop-no-buyer": "problem.shop-no-buyer",
        "shop-not-paid": "problem.shop-not-paid",
        "shop-no-recipient": "problem.shop-no-recipient",
        "shop-order-locked": "problem.shop-order-locked",
        "file-scan-pending": "problem.file-scan-pending",
        "preorder-product-twice": "problem.preorder-product-twice",
        "preorder-stand-twice": "problem.preorder-stand-twice",
        "stall-overlap": "problem.stall-overlap",
        "stall-places-limit": "problem.stall-places-limit",
        "optin-note": "problem.optin-note",
        // Requests ("בקשות").
        "ticket-reason": "problem.ticket-reason",
        "ticket-stock-required": "problem.ticket-stock-required",
        "ticket-quantity": "problem.ticket-quantity",
        "ticket-stock-unchanged": "problem.ticket-stock-unchanged",
        "ticket-message-empty": "problem.ticket-message-empty",
        "ticket-not-closable": "problem.ticket-not-closable",
        "ticket-link-pending": "problem.ticket-link-pending",
        "ticket-decided": "problem.ticket-decided",
        "ticket-decide-forbidden": "problem.ticket-decide-forbidden",
        // "החלף עובד".
        "replace-same-worker": "problem.replace-same-worker",
        "worker-inactive": "problem.worker-inactive",
        "stand-stock-changed": "problem.stand-stock-changed",
        // Correcting recorded sales, employees' reports.
        "sale-day-locked": "problem.sale-day-locked",
        "sale-already-cancelled": "problem.sale-already-cancelled",
        "sale-not-editable": "problem.sale-not-editable",
        "sale-edit-unchanged": "problem.sale-edit-unchanged",
        "sale-edit-total": "problem.sale-edit-total",
        "sale-edit-empty": "problem.sale-edit-empty",
        "sale-edit-invalid": "problem.sale-edit-invalid",
        "sale-edit-product": "problem.sale-edit-product",
        "sale-edit-stock": "problem.sale-edit-stock",
        "sale-edit-combo": "problem.sale-edit-combo",
        "sale-correction-replay": "problem.sale-correction-replay",
        "sale-paid-online": "problem.sale-paid-online",
        "sale-invoiced": "problem.sale-invoiced",
        "sale-request-pending": "problem.sale-request-pending",
        "sale-request-decided": "problem.sale-request-decided",
        "sale-request-photo": "problem.sale-request-photo",
        "ticket-sale-required": "problem.ticket-sale-required",
        "self-sale-forbidden": "problem.self-sale-forbidden",
    ]

    /// A checked row's problem slug in plain words (unknown slugs: the generic line).
    static func slug(_ slug: String?) -> LocalizedStringResource {
        guard let slug, let copy = byKey[slug] else { return "problem.generic" }
        return copy
    }

    static func text(for error: APIError) -> LocalizedStringResource {
        switch error {
        case .network: return "problem.network"
        case .unavailable: return "problem.unavailable"
        case .decoding: return "problem.generic"
        case .unauthenticated, .problem: break
        }
        if let key = error.problem?.key, let copy = byKey[key] { return copy }
        switch error.problem?.status {
        case 401: return "problem.unauthenticated"
        case 403: return "problem.forbidden"
        case 409: return "problem.conflict"
        case 422: return "problem.validation"
        default: return "problem.generic"
        }
    }
}

/// A screen waiting for an endpoint another team is adding: says so, plainly.
struct ComingSoonCard: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var symbol = "hammer"

    var body: some View {
        Card {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(BrandColor.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
            Text("comingSoon.badge")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, Space.s2)
                .padding(.vertical, Space.s1)
                .background(BrandColor.hay, in: .capsule)
                .foregroundStyle(BrandColor.ink)
        }
    }
}

/// An empty state with a symbol.
struct EmptyState: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        }
        .foregroundStyle(BrandColor.inkMuted)
    }
}

/// Images behind the session cookie (tenant logo, portfolio logos): loaded through the app's
/// API transport, kept in memory only.
struct RemoteImage: View {
    @Environment(AppModel.self) private var app
    let path: String
    var size: CGFloat = 32
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: size * 0.22).fill(BrandColor.meadowSoft)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .task(id: path) { image = await app.image(path) }
        .accessibilityHidden(true)
    }
}

/// A label from a localized resource (`Label` only takes keys or plain strings).
struct IconLabel: View {
    let title: LocalizedStringResource
    let symbol: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
    }
}

extension View {
    /// Section header style used on every screen.
    func sectionTitle() -> some View {
        font(.title3.weight(.semibold)).foregroundStyle(BrandColor.ink)
    }
}
