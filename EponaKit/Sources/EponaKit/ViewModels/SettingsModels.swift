import Foundation
import Observation

// The settings screens (Settings, More → Business): my notification preferences and the owner's
// update, the stand payment settings with the Bit/PayBox numbers, הגדרות דוכנים, and product
// categories. Each loads what the API has, edits a draft, and saves through the same endpoint
// as the web; problems come back as `APIError` for `ProblemBanner`.

/// "ההעדפות שלי" (`/v1/ops/prefs`) and, for owners, "עדכון הבעלים" (`/v1/ops/settings`, saved
/// at once on each change like the web, with a preview of today's update).
@MainActor
@Observable
public final class NotificationPrefsModel {
    public private(set) var saved: NotificationPrefsIO?
    public var draft = NotificationPrefsIO()
    public private(set) var rules: OpsRulesSettingsIO?
    public private(set) var digest: DigestOut?
    public private(set) var busy: Busy?
    public var problem: APIError?
    public var rulesProblem: APIError?
    public var notice = false

    public enum Busy: Sendable, Hashable { case save, rules, preview }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load(withDigest: Bool) async {
        do {
            let out = try await api.send(API.getMyOpsPrefs())
            saved = out
            draft = out
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        if withDigest {
            do {
                rules = try await api.send(API.getOpsRulesSettings())
                rulesProblem = nil
            } catch {
                rulesProblem = APIError.from(error)
            }
        }
    }

    public var dirty: Bool {
        guard let saved else { return false }
        return NotificationPrefsLogic.prepared(draft) != NotificationPrefsLogic.prepared(saved)
    }

    public func channel(_ c: String) -> Bool { (draft.channels ?? []).contains(c) }

    public func setChannel(_ c: String, _ on: Bool) {
        draft.channels = NotificationPrefsLogic.toggled(draft.channels ?? [], c, on: on)
    }

    /// Quiet hours on (22:00–07:00 to start) or off.
    public var quiet: Bool { draft.quietStart != nil && draft.quietEnd != nil }

    public func setQuiet(_ on: Bool) {
        draft.quietStart = on ? (draft.quietStart ?? QuietHours.defaultStart) : nil
        draft.quietEnd = on ? (draft.quietEnd ?? QuietHours.defaultEnd) : nil
    }

    @discardableResult
    public func save() async -> Bool {
        busy = .save
        defer { busy = nil }
        do {
            let out = try await api.send(API.updateMyOpsPrefs(NotificationPrefsLogic.prepared(draft)))
            saved = out
            draft = out
            problem = nil
            notice = true
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The owner's update: one change, saved at once (the whole object, as the API replaces it).
    public func updateRules(_ change: (inout OpsRulesSettingsIO) -> Void) async {
        guard var next = rules else { return }
        change(&next)
        busy = .rules
        defer { busy = nil }
        do {
            rules = try await api.send(API.updateOpsRulesSettings(next))
            rulesProblem = nil
        } catch {
            rulesProblem = APIError.from(error)
        }
    }

    public func toggleHour(_ hour: Int) async {
        await updateRules { $0.digestHours = DigestHours.toggled($0.digestHours ?? [], hour) }
    }

    /// "תצוגה מקדימה" of today's update (worded with AI when the owner chose it).
    public func preview() async {
        busy = .preview
        defer { busy = nil }
        do {
            digest = try await api.send(API.previewOpsDigest())
            rulesProblem = nil
        } catch {
            rulesProblem = APIError.from(error)
        }
    }
}

/// "הגדרות תשלומים בדוכן" (`payments:manage`): the photo rules form, saved with "שמירה", and the
/// receiving numbers, each added or removed at once.
@MainActor
@Observable
public final class ProofSettingsModel {
    public private(set) var settings: ProofSettingsOut?
    public var draft: ProofSettingsDraft?
    public private(set) var phones: [String] = []
    public var newPhone = ""
    public private(set) var busy: Busy?
    public var problem: APIError?
    public var phonesProblem: APIError?
    public var issue: ProofSettingsLogic.Issue?
    public var notice: Notice?

    public enum Busy: Sendable, Hashable { case save, phones }
    public enum Notice: Sendable, Hashable {
        case saved
        case phonesSaved(approved: Int)
    }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getPaymentProofSettings())
            settings = out
            draft = ProofSettingsDraft(out)
            phones = ProofSettingsLogic.savedPhones(out)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var dirty: Bool {
        guard let settings, let draft else { return false }
        return draft != ProofSettingsDraft(settings)
    }

    @discardableResult
    public func save() async -> Bool {
        guard let draft else { return false }
        switch ProofSettingsLogic.body(draft) {
        case .failure(let why):
            issue = why
            return false
        case .success(let body):
            issue = nil
            busy = .save
            defer { busy = nil }
            do {
                let out = try await api.send(API.updatePaymentProofSettings(body))
                settings = out
                self.draft = ProofSettingsDraft(out)
                problem = nil
                notice = .saved
                return true
            } catch {
                problem = APIError.from(error)
                return false
            }
        }
    }

    public var canAddPhone: Bool { busy == nil && ProofSettingsLogic.adding(phones, newPhone) != nil }

    @discardableResult
    public func addPhone() async -> Bool {
        guard let next = ProofSettingsLogic.adding(phones, newPhone) else { return false }
        if await savePhones(next) {
            newPhone = ""
            return true
        }
        return false
    }

    public func removePhone(_ phone: String) async {
        await savePhones(phones.filter { $0 != phone })
    }

    @discardableResult
    private func savePhones(_ next: [String]) async -> Bool {
        busy = .phones
        defer { busy = nil }
        do {
            let out = try await api.send(API.updatePaymentReceivingPhones(ReceivingPhonesIn(phones: next)))
            phones = out.phones
            phonesProblem = nil
            notice = .phonesSaved(approved: out.approved)
            return true
        } catch {
            phonesProblem = APIError.from(error)
            return false
        }
    }
}

/// "הגדרות דוכנים" (`GET/PUT /v1/stall-ops/settings`): the whole form, saved with one "שמירה".
@MainActor
@Observable
public final class OpsSettingsModel {
    public private(set) var saved: StallOpsSettingsIO?
    public var draft = StallOpsSettingsIO()
    public var targetText = ""
    public var gapText = ""
    public private(set) var busy = false
    public var problem: APIError?
    public var issue: OpsSettingsLogic.Issue?
    public var notice = false

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getOpsSettings())
            adopt(out)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func adopt(_ out: StallOpsSettingsIO) {
        saved = out
        draft = out
        targetText = OpsSettingsLogic.targetText(out)
        gapText = OpsSettingsLogic.gapText(out)
    }

    public var dirty: Bool {
        guard let saved else { return false }
        return draft != saved || targetText != OpsSettingsLogic.targetText(saved) || gapText != OpsSettingsLogic.gapText(saved)
    }

    @discardableResult
    public func save() async -> Bool {
        switch OpsSettingsLogic.prepared(draft, targetText: targetText, gapText: gapText) {
        case .failure(let why):
            issue = why
            return false
        case .success(let body):
            issue = nil
            busy = true
            defer { busy = false }
            do {
                adopt(try await api.send(API.updateOpsSettings(body)))
                problem = nil
                notice = true
                return true
            } catch {
                problem = APIError.from(error)
                return false
            }
        }
    }

    // MARK: discount reasons

    public var reasons: [DiscountReason] { draft.discountReasons ?? [] }

    public func addReason(now: Date = Date()) {
        guard reasons.count < 20 else { return }
        var key = OpsSettingsLogic.newReasonKey(now: now)
        while reasons.contains(where: { $0.key == key }) { key += "x" }
        draft.discountReasons = reasons + [DiscountReason(key: key, he: "", en: "", noteRequired: false)]
    }

    public func removeReason(_ key: String) {
        draft.discountReasons = reasons.filter { $0.key != key }
    }

    /// One reason with a field changed (`he`, `en`, needs details, allowed above the maximum).
    public func updateReason(_ key: String, he: String? = nil, en: String? = nil, noteRequired: Bool? = nil,
                             noLimit: Bool? = nil) {
        draft.discountReasons = reasons.map { r in
            guard r.key == key else { return r }
            return DiscountReason(key: r.key, he: he ?? r.he, en: en ?? r.en, noteRequired: noteRequired ?? r.noteRequired ?? false,
                                  noLimit: noLimit ?? r.noLimit)
        }
    }

    // MARK: limits

    public func maxPct(_ role: String) -> Int { draft.maxDiscountPct?[role] ?? 0 }

    public func setMaxPct(_ role: String, _ value: Int) {
        var table = draft.maxDiscountPct ?? [:]
        table[role] = min(max(value, 0), 100)
        draft.maxDiscountPct = table
    }

    // MARK: bonuses

    public var bonuses: [BonusRule] { draft.bonusRules ?? [] }

    public func addBonus() {
        guard bonuses.count < 10 else { return }
        draft.bonusRules = bonuses + [OpsSettingsLogic.newBonus()]
    }

    public func removeBonus(at index: Int) {
        guard bonuses.indices.contains(index) else { return }
        var list = bonuses
        list.remove(at: index)
        draft.bonusRules = list
    }

    public func updateBonus(at index: Int, _ change: (inout BonusRule) -> Void) {
        guard bonuses.indices.contains(index) else { return }
        var list = bonuses
        change(&list[index])
        draft.bonusRules = list
    }
}

/// Product categories (`/v1/shop/categories`): add, rename, hide, reorder, delete.
@MainActor
@Observable
public final class ProductCategoriesModel {
    public private(set) var categories: [ShopCategoryOut] = []
    public private(set) var loaded = false
    public var newName = ""
    public private(set) var busy = false
    public var problem: APIError?
    /// Bumped after every change, for screens that list categories elsewhere.
    public private(set) var revision = 0

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            categories = CategoryLogic.sorted(try await api.send(API.listShopCategories()))
            loaded = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var canAdd: Bool { !busy && CategoryLogic.validName(newName) }

    /// "הוסף" (at the end of the list); what was typed stays when it wasn't saved.
    @discardableResult
    public func add() async -> Bool {
        guard canAdd else { return false }
        let position = (categories.map { $0.position ?? 0 }.max() ?? -1) + 1
        let ok = await run {
            _ = try await self.api.send(API.createShopCategory(ShopCategoryIn(
                nameHe: self.newName.trimmingCharacters(in: .whitespacesAndNewlines), position: min(position, 10_000))))
        }
        if ok { newName = "" }
        return ok
    }

    @discardableResult
    public func rename(_ category: ShopCategoryOut, he: String, en: String) async -> Bool {
        guard CategoryLogic.validName(he) else { return false }
        var body = ShopCategoryIn(category)
        body.nameHe = String(he.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        body.nameEn = String(en.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        return await run { _ = try await self.api.send(API.updateShopCategory(category.id, body)) }
    }

    public func setHidden(_ category: ShopCategoryOut, _ hidden: Bool) async {
        var body = ShopCategoryIn(category)
        body.hidden = hidden
        await run { _ = try await self.api.send(API.updateShopCategory(category.id, body)) }
    }

    public func delete(_ category: ShopCategoryOut) async {
        await run { _ = try await self.api.send(API.deleteShopCategory(category.id)) }
    }

    /// A drag in the list: every category whose place changed gets its new position.
    public func move(from source: [Int], to destination: Int) async {
        let changes = CategoryLogic.moved(categories, from: source, to: destination)
        guard !changes.isEmpty else { return }
        await run {
            for (category, position) in changes {
                var body = ShopCategoryIn(category)
                body.position = position
                _ = try await self.api.send(API.updateShopCategory(category.id, body))
            }
        }
    }

    @discardableResult
    private func run(_ call: () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        var ok = true
        do {
            try await call()
            problem = nil
        } catch {
            problem = APIError.from(error)
            ok = false
        }
        // The list as the server has it now (also after a refusal part way through a reorder).
        if let fresh = try? await api.send(API.listShopCategories()) { categories = CategoryLogic.sorted(fresh) }
        revision += 1
        return ok
    }
}
