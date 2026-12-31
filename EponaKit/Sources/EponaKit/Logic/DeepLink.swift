import Foundation

// Where a tapped push or a bell row opens in the app. The API puts an office path in every
// push (`url`: the top-level APNs key, `native/push.py`) and every bell row
// (`NotificationOut.url`), the same paths the web office opens (`docs/runbooks/ops-rules.md` →
// "Notification policy"). Pure; unit-tested in `DeepLinkTests`.

public enum DeepLink: Hashable, Sendable, Identifiable {
    /// `/chain`, `/chain/alerts`: the stand control center (the home tab).
    case controlCenter
    /// `/ops/employees`.
    case employees
    /// `/ops/employees/<worker id>`.
    case employee(UUID)
    /// `/ops/closes`: the day's closes (missing stock, cash gaps).
    case closes
    /// `/ops/transfers`: transfers between stands (suggestions, on the way, arrived today).
    case standTransfers
    /// `/ops/transfers?from=<stand id>&to=<stand id>`: a transfer suggestion's push or bell entry
    /// (`stall_ops/transfer_alerts.py::alert_url`): its card on the urgent alert above every tab.
    case transferAlert(from: UUID, to: UUID)
    /// `/ops/transfers/new[?from=<stand id>&to=<stand id>]`: העברת זרים, a manual transfer
    /// between stands (the stands preset when given).
    case manualTransfer(from: UUID?, to: UUID?)
    /// `/ops/transfers/history`: the day's transfers, each undoable while the stock is still there.
    case transferHistory
    /// `/ops`, `/ops/supply`: the operations tab.
    case opsHub
    /// `/ops/handovers`: the shift handovers' timeline.
    case handovers
    /// `/ops/open-day`: פתיחת יום (hand stock to an employee at a stand).
    case openDay
    /// `/ops/competitions`: the staff competitions.
    case competitions
    /// `/ops/rankings`: the employees' rankings.
    case rankings
    /// `/ops/partners`: the business's partners (other owners).
    case partners
    /// `/station/performance`: the employee's own numbers and competitions (competition pushes).
    case performance
    /// `/station/sell`, `/pos`, `/pos/*`: the till (the sale tab, the till tab, or the till over the tabs).
    case sell
    /// `/shop`: the orders board.
    case orders
    /// `/station/restock`: "בקשת מלאי", several products at once.
    case restock
    /// `/shop/workers/<worker id>`: one worker's sales report (the list is `.hub(.shopWorkers)`).
    case shopWorker(UUID)
    /// `/payments/proofs?open=<proof id>`: the payment photos queue, with that photo open.
    case proofs(open: UUID?)
    /// `/ops/day-end`: סגירת יום (the whole business's day and the final close).
    case dayEnd
    /// `/ops/day-end/history`: past closes.
    case dayEndHistory
    /// `/ops/day-end/<closing id>`: one frozen close.
    case dayEndClosing(UUID)
    /// `/forecast`, `/insights`: the forecast (with next week's order).
    case forecast
    /// `/insights/briefing`: the evening summary.
    case briefing
    /// `/station`: an employee's own station.
    case station
    /// `/station/close`: the employee's "סגירת קופה" (the handover starts there too).
    case stationClose
    /// `/appointments`, `/barber`: the calendar tab (a booking made, moved or cancelled).
    case calendar
    /// `/ops/requests?open=<ticket id>`: the managers' requests inbox ("בקשות"), that request open.
    case requests(open: UUID?)
    /// `/station/requests?open=<ticket id>`: the employee's own requests, that request open.
    case stationRequests(open: UUID?)
    /// `/ops/shifts`: the managers' week of shifts ("משמרות"; a taken shift waiting for approval).
    case shifts
    /// `/station/shifts`: the employee's shifts and the market (assigned, offered, decided).
    case stationShifts
    /// `/team`: the team feed ("קהילת הצוות") for owners and managers.
    case team
    /// `/station/team`: the same feed from an employee's station.
    case stationTeam
    /// `/ops/stock-reports`: the employees' waste / returns / short deliveries to approve.
    case stockReports
    /// `/ops/sale-corrections?open=<request id>`: the employees' sale-correction requests.
    case saleCorrections(open: UUID?)
    /// `/station/wallet`: the employee's own sales today ("דווח על טעות").
    case mySales
    /// `/quotes/<id>`: one event quote (`/quotes/new` opens the quotes board).
    case quote(UUID)
    /// Any screen of the Business hub (`/chain/transfers#…`, `/forecast/ordering`, …).
    case hub(HubEntry)
    /// `/learn`: "מרכז למידה" (the guided tours' topics as step cards).
    case learn
    /// `/chain/branches/<stand id>`: one stand's detail (the list is `.hub(.stands)`).
    case stand(UUID)
    /// `/ops/stock`: the stock tab (stand layout), else the stands' stock.
    case stockHub
    /// `/ops/stock/<stand id>`: ניהול מלאי לדוכן (one stand's supply screen).
    case standSupply(UUID)
    /// `/ops/preview[/<worker id>]`: the owner's read-only worker view (that worker's screens).
    case workerPreview(UUID?)
    /// `/reach/card/<stand id>`: the stand's "loved it?" QR card.
    case reachCard(UUID)
    /// `/settings/branding`, `/settings/whatsapp`, `/app-builder`: the business's presence settings.
    case presence(BusinessPresenceScreen)
    /// Anything else: the notification centre.
    case notifications
    /// `/settings/account`: profile, password, sign-in phone, 2FA, the businesses (WP5).
    case account

    public var id: Self { self }

    /// How the app shows it: switch to a tab, push a screen, or stay on the notification centre.
    public enum Presentation: Sendable, Hashable { case tab, push, none }

    public var presentation: Presentation {
        switch self {
        case .controlCenter, .station, .stationClose, .calendar, .opsHub, .transferAlert, .sell, .orders, .stockHub: .tab
        case .notifications: .none
        default: .push
        }
    }

    /// The in-app destination for an office path; unknown or foreign links open the
    /// notification centre (never a web page).
    public static func route(forWebPath url: String?) -> DeepLink {
        guard let url, url.hasPrefix("/"), !url.hasPrefix("//") else { return .notifications }
        var path = url
        var query: [String: String] = [:]
        if let hash = path.firstIndex(of: "#") { path = String(path[..<hash]) }
        if let mark = path.firstIndex(of: "?") {
            let raw = path[path.index(after: mark)...]
            path = String(path[..<mark])
            for pair in raw.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
            }
        }
        var parts = path.split(separator: "/").map(String.init)
        if parts.first == "en" { parts.removeFirst() }
        switch parts {
        case ["chain"], ["chain", "alerts"]: return .controlCenter
        case ["ops", "employees"]: return .employees
        case ["ops", "closes"]: return .closes
        case ["ops", "day-end"]: return .dayEnd
        case ["ops", "day-end", "history"]: return .dayEndHistory
        case ["ops", "transfers", "history"]: return .transferHistory
        case ["ops", "transfers", "new"]:
            return .manualTransfer(from: query["from"].flatMap(UUID.init(uuidString:)),
                                   to: query["to"].flatMap(UUID.init(uuidString:)))
        case ["ops", "transfers"]:
            if let from = query["from"].flatMap(UUID.init(uuidString:)),
               let to = query["to"].flatMap(UUID.init(uuidString:)) {
                return .transferAlert(from: from, to: to)
            }
            return .standTransfers
        case ["ops"], ["ops", "supply"]: return .opsHub
        case ["ops", "handovers"]: return .handovers
        case ["ops", "open-day"]: return .openDay
        case ["ops", "competitions"]: return .competitions
        case ["ops", "rankings"]: return .rankings
        case ["ops", "partners"]: return .partners
        case ["station", "performance"]: return .performance
        case ["station", "close"], ["station", "handover"]: return .stationClose
        case ["station", "restock"]: return .restock
        case ["station", "sell"], ["pos"], ["pos", "summary"], ["pos", "handover"]: return .sell
        case ["shop"]: return .orders
        // The products (the web's catalog, with any `?…`) and the shop's setup.
        case ["shop", "catalog"]: return .hub(.catalog)
        case ["shop", "setup"]: return .hub(.shopSetup)
        case ["payments", "proofs"], ["payments", "proofs", "review"]:
            return .proofs(open: query["open"].flatMap(UUID.init(uuidString:)))
        case ["ops", "stock"]: return .stockHub
        case ["ops", "preview"]: return .workerPreview(nil)
        case ["forecast"], ["insights"]: return .forecast
        case ["insights", "briefing"]: return .briefing
        case ["station"]: return .station
        case ["appointments"], ["barber"]: return .calendar
        case ["ops", "requests"]: return .requests(open: query["open"].flatMap(UUID.init(uuidString:)))
        case ["station", "requests"]:
            return .stationRequests(open: query["open"].flatMap(UUID.init(uuidString:)))
        case ["ops", "shifts"]: return .shifts
        case ["station", "shifts"]: return .stationShifts
        case ["team"]: return .team
        case ["station", "team"]: return .stationTeam
        case ["notifications"]: return .notifications
        case ["learn"]: return .learn
        case ["ops", "stock-reports"]: return .stockReports
        case ["ops", "sale-corrections"]:
            return .saleCorrections(open: query["open"].flatMap(UUID.init(uuidString:)))
        case ["station", "wallet"]: return .mySales
        case ["settings", "account"]: return .account
        default: break
        }
        if parts.count == 2, parts[0] == "quotes" {
            return UUID(uuidString: parts[1]).map(DeepLink.quote) ?? .hub(.quotes)
        }
        if parts.count == 3, parts[0] == "shop", parts[1] == "workers" {
            return UUID(uuidString: parts[2]).map(DeepLink.shopWorker) ?? .hub(.shopWorkers)
        }
        if parts.count == 3, parts[0] == "ops", parts[1] == "employees" {
            return UUID(uuidString: parts[2]).map(DeepLink.employee) ?? .employees
        }
        if parts.count == 3, parts[0] == "ops", parts[1] == "day-end" {
            return UUID(uuidString: parts[2]).map(DeepLink.dayEndClosing) ?? .dayEnd
        }
        if parts.count == 3, parts[0] == "chain", parts[1] == "branches" {
            return UUID(uuidString: parts[2]).map(DeepLink.stand) ?? .hub(.stands)
        }
        if parts.count == 3, parts[0] == "ops", parts[1] == "stock" {
            return UUID(uuidString: parts[2]).map(DeepLink.standSupply) ?? .stockHub
        }
        if parts.count == 3, parts[0] == "ops", parts[1] == "preview" {
            return .workerPreview(UUID(uuidString: parts[2]))
        }
        if parts.count == 3, parts[0] == "reach", parts[1] == "card", let stand = UUID(uuidString: parts[2]) {
            return .reachCard(stand)
        }
        if let screen = BusinessPresenceScreen.forWebPath(parts) { return .presence(screen) }
        if let entry = HubEntry.forWebPath(url) { return .hub(entry) }
        return .notifications
    }
}
