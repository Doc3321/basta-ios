import Foundation
import Observation

/// One row of the team list as the owner types it.
public struct TeamInviteDraft: Identifiable, Sendable, Hashable {
    public let id: UUID
    public var name: String
    public var phone: String
    public var branchIds: Set<UUID>
    public var bundle: TeamInviteBundle

    public init(
        id: UUID = UUID(), name: String = "", phone: String = "", branchIds: Set<UUID> = [],
        bundle: TeamInviteBundle = .stallEmployee
    ) {
        self.id = id
        self.name = name
        self.phone = phone
        self.branchIds = branchIds
        self.bundle = bundle
    }

    public var isBlank: Bool { TeamInviteRules.isBlank(name: name, phone: phone) }
}

/// "+ הזמנת צוות" (`/v1/stall-ops/invites/batch*`, `staff:manage`): rows of name, phone,
/// stand(s) and role, "הדבקה מרשימה", how many may join and for how long; "בדיקה" asks the
/// server about every row, then one link for the WhatsApp group. Or an open link (`mode`):
/// how many may sign up, the stands they may pick, the role and the validity; people sign up on
/// the web join page and wait for approval (`JoinRequestsModel`). Also the business's team
/// invites with used / max, a fresh link and revoke. People join on the web join page.
@MainActor
@Observable
public final class TeamInviteModel {
    public var rows: [TeamInviteDraft] = [TeamInviteDraft()]
    public private(set) var stands: [BranchOut] = []
    /// A list of names, or an open link people sign up to themselves.
    public var mode: TeamInviteMode = .list
    /// Open link: how many may sign up.
    public var openUses = 5
    /// Open link: the stands people may pick (every stand when all are picked).
    public var openStands: Set<UUID> = []
    /// Open link: the role approved people get (stand employee or stand manager).
    public var openBundle: TeamInviteBundle = .stallEmployee
    /// Uses chosen by the owner; nil follows the list's size.
    public var usesOverride: Int?
    public var expiresInDays = TeamInviteRules.defaultExpiryDays
    public private(set) var check: BatchCheckOut?
    /// The created invite (or a fresh link) to share.
    public private(set) var created: BatchInviteOut?
    public private(set) var invites: [BatchInviteOut] = []
    public private(set) var invitesLoaded = false
    public private(set) var busy = false
    public var problem: APIError?
    /// Pasted lines beyond the 50-person limit, left out.
    public private(set) var overflow = 0

    /// The row ids in the order they were sent to the check (the server's `index`).
    private var checkedIDs: [UUID] = []
    private var checkedSignature: [TeamInviteDraft] = []
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    // MARK: the list

    /// The rows that hold something, in order (blank rows are left out of the list sent).
    public var filled: [TeamInviteDraft] { rows.filter { !$0.isBlank } }

    public var uses: Int { TeamInviteRules.clampUses(usesOverride ?? max(filled.count, 1)) }

    public var canAddRow: Bool { rows.count < TeamInviteRules.maxPeople }

    public func addRow() {
        guard canAddRow else { return }
        rows.append(TeamInviteDraft(branchIds: defaultStands, bundle: rows.last?.bundle ?? .stallEmployee))
    }

    public func remove(_ id: UUID) {
        rows.removeAll { $0.id == id }
        if rows.isEmpty { rows = [TeamInviteDraft(branchIds: defaultStands)] }
    }

    public func remove(atOffsets offsets: IndexSet) {
        for index in offsets.sorted(by: >) where rows.indices.contains(index) {
            rows.remove(at: index)
        }
        if rows.isEmpty { rows = [TeamInviteDraft(branchIds: defaultStands)] }
    }

    /// "הדבקה מרשימה": fills the blank rows first, then adds rows, up to 50 people. Returns how
    /// many people were added.
    @discardableResult
    public func paste(_ text: String) -> Int {
        let people = TeamPaste.parse(text)
        var added = 0
        overflow = 0
        let standIDs = defaultStands
        let bundle = rows.last(where: { !$0.isBlank })?.bundle ?? .stallEmployee
        for person in people {
            if let blank = rows.firstIndex(where: \.isBlank) {
                rows[blank].name = person.name
                rows[blank].phone = person.phone
                if rows[blank].branchIds.isEmpty { rows[blank].branchIds = standIDs }
                added += 1
            } else if rows.count < TeamInviteRules.maxPeople {
                rows.append(TeamInviteDraft(name: person.name, phone: person.phone, branchIds: standIDs, bundle: bundle))
                added += 1
            } else {
                overflow += 1
            }
        }
        return added
    }

    /// One stand: every new row gets it.
    private var defaultStands: Set<UUID> {
        stands.count == 1 ? Set(stands.map(\.id)) : []
    }

    public func loadStands() async {
        guard stands.isEmpty else { return }
        if let list = try? await api.send(API.listShopBranches()) {
            stands = list.filter { $0.active != false }
            if openStands.isEmpty { openStands = Set(stands.map(\.id)) }
            let only = defaultStands
            if !only.isEmpty {
                for i in rows.indices where rows[i].branchIds.isEmpty { rows[i].branchIds = only }
            }
        }
    }

    public func standNames(_ ids: Set<UUID>) -> [String] {
        stands.filter { ids.contains($0.id) }.map(\.name)
    }

    // MARK: check and create

    /// The request for the rows that hold something.
    public func request(locale: String) -> BatchInviteIn {
        BatchInviteIn(
            people: filled.map { row in
                BatchInvitePersonIn(
                    name: row.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    phone: TeamPaste.digits(row.phone),
                    branchIds: orderedStands(row.branchIds),
                    bundle: row.bundle)
            },
            maxUses: usesOverride.map(TeamInviteRules.clampUses),
            expiresInDays: expiresInDays,
            locale: locale == "en" ? "en" : "he")
    }

    /// The open link's request: every stand picked is sent as none (stands added later count).
    public func openRequest(locale: String) -> BatchInviteIn {
        let all = !stands.isEmpty && Set(stands.map(\.id)).isSubset(of: openStands)
        return BatchInviteIn(
            openFor: TeamInviteRules.clampUses(openUses),
            branchIds: all ? [] : orderedStands(openStands),
            bundle: openBundle == .branchManager ? .branchManager : .stallEmployee,
            expiresInDays: expiresInDays,
            locale: locale == "en" ? "en" : "he")
    }

    /// The open link can be made with at least one stand picked (or a single-stand business).
    public var canCreateOpen: Bool { !busy && (stands.count <= 1 || !openStands.isEmpty) }

    /// The stands in the list's order (stable requests), unknown ids after them.
    private func orderedStands(_ ids: Set<UUID>) -> [UUID] {
        let known = stands.map(\.id).filter { ids.contains($0) }
        let rest = ids.subtracting(known).sorted { $0.uuidString < $1.uuidString }
        return known + rest
    }

    /// The check still describes the rows on screen (any edit asks for a new one).
    public var checkIsCurrent: Bool { check != nil && checkedSignature == filled }

    public var canCheck: Bool { !filled.isEmpty && !busy }

    /// The link can be made once the current list passed the check.
    public var canCreate: Bool { checkIsCurrent && check?.ok == true && !busy }

    /// The server's verdict on a row, while the check is current.
    public func checked(_ id: UUID) -> BatchCheckRowOut? {
        guard checkIsCurrent, let position = checkedIDs.firstIndex(of: id) else { return nil }
        return check?.rows.first { $0.index == position }
    }

    /// Rows that need a fix, from the current check.
    public var warnings: Int {
        guard checkIsCurrent else { return 0 }
        return (check?.rows ?? []).filter { TeamInviteRules.mark($0) == .warning }.count
    }

    public func runCheck(locale: String) async {
        let sent = filled
        guard !sent.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.checkBatchInvite(request(locale: locale)))
            check = out
            checkedIDs = sent.map(\.id)
            checkedSignature = sent
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Creates the link (the server checks the list again).
    @discardableResult
    public func create(locale: String) async -> BatchInviteOut? {
        let open = mode == .open
        guard open || !filled.isEmpty else { return nil }
        busy = true
        defer { busy = false }
        do {
            let body = open ? openRequest(locale: locale) : request(locale: locale)
            let out = try await api.send(API.createBatchInvite(body))
            created = out
            problem = nil
            invites.removeAll { $0.id == out.id }
            invites.insert(out, at: 0)
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// A clean form for another list (after sharing a link).
    public func reset() {
        rows = [TeamInviteDraft(branchIds: defaultStands)]
        mode = .list
        openUses = 5
        openStands = Set(stands.map(\.id))
        openBundle = .stallEmployee
        usesOverride = nil
        expiresInDays = TeamInviteRules.defaultExpiryDays
        check = nil
        created = nil
        checkedIDs = []
        checkedSignature = []
        overflow = 0
        problem = nil
    }

    // MARK: the business's team invites

    public var orderedInvites: [BatchInviteOut] { TeamInviteRules.ordered(invites) }

    public func loadInvites() async {
        do {
            invites = try await api.send(API.listBatchInvites())
            invitesLoaded = true
            problem = nil
        } catch {
            invitesLoaded = true
            let failure = APIError.from(error)
            // Before the API has the endpoint (or without `staff:manage`) the list stays empty.
            if case .problem(let p) = failure, p.status == 403 || p.status == 404 { return }
            problem = failure
        }
    }

    /// "קישור חדש": the fresh link replaces the old one, shown to share.
    @discardableResult
    public func renewLink(_ invite: UUID) async -> BatchInviteOut? {
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.renewBatchInviteLink(invite))
            created = out
            if let i = invites.firstIndex(where: { $0.id == invite }) { invites[i] = out }
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func revoke(_ invite: UUID) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.revokeBatchInvite(invite))
            problem = nil
            if created?.id == invite { created = nil }
            await loadInvites()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The link sheet was closed: the link isn't kept (the server keeps only its hash).
    public func dismissLink() { created = nil }
}

/// "ממתינים לאישור" (`/v1/stall-ops/invites/batch/requests`, `staff:manage`): people who asked
/// to join through an open team link. Approve (optionally on other stands) creates the worker
/// and the sign-in; reject creates nothing. A branch manager sees their stands' only.
@MainActor
@Observable
public final class JoinRequestsModel {
    public enum Notice: Hashable, Sendable {
        case approved(String)
        case rejected(String)
    }

    public private(set) var requests: [JoinRequestOut] = []
    /// The business's active stands, for "שינוי דוכן" before approving.
    public private(set) var stands: [BranchOut] = []
    public private(set) var loaded = false
    /// The request being approved or rejected.
    public private(set) var busyID: UUID?
    public var notice: Notice?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            requests = try await api.send(API.listJoinRequests())
            loaded = true
            problem = nil
            if stands.isEmpty, !requests.isEmpty, let list = try? await api.send(API.listShopBranches()) {
                stands = list.filter { $0.active != false }
            }
        } catch {
            loaded = true
            let failure = APIError.from(error)
            // Without `staff:manage` (or before the API has it) there's simply nothing to show.
            if case .problem(let p) = failure, p.status == 403 || p.status == 404 { return }
            problem = failure
        }
    }

    /// Approves, on other stands when `stands` differs from what the person chose.
    @discardableResult
    public func approve(_ request: JoinRequestOut, stands: [UUID]? = nil) async -> Bool {
        busyID = request.id
        defer { busyID = nil }
        let changed = stands.map { Set($0) != Set(request.branchIds) } ?? false
        do {
            _ = try await api.send(API.approveJoinRequest(
                request.id, JoinApproveIn(branchIds: changed ? stands : nil)))
            requests.removeAll { $0.id == request.id }
            notice = .approved(request.name)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func reject(_ request: JoinRequestOut) async -> Bool {
        busyID = request.id
        defer { busyID = nil }
        do {
            _ = try await api.send(API.rejectJoinRequest(request.id))
            requests.removeAll { $0.id == request.id }
            notice = .rejected(request.name)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
