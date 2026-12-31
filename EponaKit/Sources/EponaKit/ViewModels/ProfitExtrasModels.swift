import Foundation
import Observation

/// "משכורות והוצאות שהוספת" on the profit calculator (the web's `ManualEntries`): salaries and
/// expenses added by hand for the period shown (`GET /v1/stall-ops/profit/entries`), added,
/// edited and removed right there (`POST`, `PUT`, `DELETE .../entries/{id}`, `shop:manage`,
/// audited). The calculator reads its numbers again after each change.
@MainActor
@Observable
public final class ProfitEntriesModel {
    public enum Notice: Sendable, Hashable { case saved, removed }

    public private(set) var entries: [ProfitEntryOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public var problem: APIError?
    public var notice: Notice?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// The entries of a period (both days inclusive).
    public func load(start: LocalDate, end: LocalDate) async {
        do {
            entries = try await api.send(API.listProfitEntries(start: start, end: end))
            loaded = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Adds one (`editing` nil) or changes it.
    @discardableResult
    public func save(_ body: ProfitEntryIn, editing: UUID?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(editing.map { API.updateProfitEntry($0, body) } ?? API.addProfitEntry(body))
            if let i = entries.firstIndex(where: { $0.id == out.id }) {
                entries[i] = out
            } else {
                entries.insert(out, at: 0)
            }
            problem = nil
            notice = .saved
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func delete(_ entry: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteProfitEntry(entry))
            entries.removeAll { $0.id == entry }
            problem = nil
            notice = .removed
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "עוזר חכם למחשבון" (the web's `ProfitAssistant.tsx`): asks, one question at a time, what the
/// calculator still lacks (product costs, the daily wage, today's expenses) with ready answers
/// computed by the server from the business's own records (`GET /v1/stall-ops/profit/assistant`),
/// or reads it from the owner's own words (`POST .../assistant/read`, `profit_assistant`
/// credits) into proposals the owner ticks. Nothing is saved until the owner confirms, and then
/// only through the calculator's own endpoints (`PUT .../price-list`, `PUT .../wages`,
/// `POST .../entries`). Out of credits (402) is a plain note.
@MainActor
@Observable
public final class ProfitAssistantModel {
    public enum Busy: Sendable, Hashable { case answer, read, save }

    public private(set) var assistant: ProfitAssistantOut?
    /// Questions skipped on this screen ("דלג").
    public var skipped: Set<String> = []
    /// "לכתוב במילים שלי" instead of the questions.
    public var writing = false
    public private(set) var busy: Busy?
    public var problem: APIError?
    /// "נשמר" (1) or "נשמרו N עדכונים".
    public var saved: Int?

    /// The owner's words and what the server read from them.
    public var text = ""
    public private(set) var read: ProfitAssistantReadOut?
    /// Proposals the owner unticked (`ProfitExtrasLogic` keys).
    public var off: Set<String> = []

    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
    }

    /// Shown only to those who can answer (managers of every stand with `shop:manage`).
    public var visible: Bool { assistant?.canAnswer == true }
    /// Every question answered: the calculation is complete.
    public var ready: Bool { assistant?.questions.isEmpty ?? false }
    public var open: [AssistantQuestionOut] {
        assistant.map { ProfitExtrasLogic.open($0, skipped: skipped) } ?? []
    }
    public var current: AssistantQuestionOut? { open.first }
    public var progress: Double { assistant.map(ProfitExtrasLogic.progress) ?? 1 }

    public func load() async {
        if let out = try? await api.send(API.getProfitAssistant()) { assistant = out }
    }

    /// Answers one question with an amount (a ready answer or one typed).
    @discardableResult
    public func answer(_ q: AssistantQuestionOut, agorot: Int, expenseLabel: String) async -> Bool {
        guard let answer = ProfitExtrasLogic.answer(q, agorot: agorot, expenseLabel: expenseLabel,
                                                    today: JerusalemTime.today(now: now()))
        else {
            problem = .invalidInput
            return false
        }
        busy = .answer
        defer { busy = nil }
        do {
            try await send(answer)
            problem = nil
            saved = 1
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "קרא והצע": the server reads the words into proposals (all ticked).
    public func readText() async {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count >= 2 else { return }
        busy = .read
        defer { busy = nil }
        do {
            read = try await api.send(API.readProfitFacts(ProfitAssistantReadIn(text: String(words.prefix(2000)))))
            off = []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func toggle(_ key: String) {
        if off.contains(key) { off.remove(key) } else { off.insert(key) }
    }

    /// "שמירת הכל": the ticked proposals through the calculator's endpoints, one after another;
    /// the count saved, nil when one was refused (the rest stay for another try).
    @discardableResult
    public func saveAll() async -> Int? {
        guard let read else { return nil }
        let answers = ProfitExtrasLogic.answers(read, off: off, today: JerusalemTime.today(now: now()))
        guard !answers.isEmpty else { return 0 }
        busy = .save
        defer { busy = nil }
        do {
            for a in answers { try await send(a) }
            problem = nil
            saved = answers.count
            self.read = nil
            text = ""
            off = []
            await load()
            return answers.count
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    private func send(_ answer: ProfitExtrasLogic.Answer) async throws {
        switch answer {
        case .cost(let body): _ = try await api.send(API.setPriceList(body))
        case .wage(let body): _ = try await api.send(API.setProfitWages(body))
        case .expense(let body): _ = try await api.send(API.addProfitEntry(body))
        }
    }
}
