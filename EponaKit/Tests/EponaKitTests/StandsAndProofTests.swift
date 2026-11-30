import Foundation
import Testing
@testable import EponaKit

struct ProofChecklistTests {
    private func states(_ rows: [ChecklistRow]) -> [ChecklistKey: ChecklistState] {
        Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0.state) })
    }

    @Test func emptyUntilChecked() {
        #expect(ProofChecklist.rows(method: "bit", status: .processing, reasons: [], extraction: nil).isEmpty)
    }

    @Test func cashChecksOnlyTheCaptureTime() {
        let rows = ProofChecklist.rows(method: "cash", status: .flagged, reasons: ["capture_time_far"], extraction: nil)
        #expect(states(rows) == [.amount: .skip, .provider: .skip, .time: .skip, .reference: .skip, .capture: .fail])
    }

    @Test func unreadPhotosWaitForAPerson() {
        let rows = ProofChecklist.rows(method: "bit", status: .needsReview, reasons: ["credits_exhausted"], extraction: nil)
        #expect(states(rows)[.amount] == .review)
        #expect(states(rows)[.provider] == .review)
        #expect(states(rows)[.capture] == .ok)
    }

    @Test func mismatchesFail() {
        let rows = ProofChecklist.rows(
            method: "paybox", status: .flagged,
            reasons: ["amount_mismatch", "provider_mismatch", "time_outside_window", "duplicate_reference"],
            extraction: nil
        )
        #expect(states(rows)[.amount] == .fail)
        #expect(states(rows)[.provider] == .fail)
        #expect(states(rows)[.time] == .fail)
        #expect(states(rows)[.reference] == .fail)
    }

    @Test func aPaymentFarFromThePhotoFailsTheTime() {
        let far = ProofChecklist.rows(
            method: "bit", status: .flagged, reasons: ["paid_far_from_photo", "duplicate_payment"],
            extraction: nil
        )
        #expect(states(far)[.time] == .fail)
        #expect(states(far)[.reference] == .fail)
        let undated = ProofChecklist.rows(
            method: "bit", status: .needsReview, reasons: ["date_missing"], extraction: nil
        )
        #expect(states(undated)[.time] == .review)
    }

    @Test func methodKinds() {
        #expect(PayMethodKind(api: "bit")?.wordmark == "bit")
        #expect(PayMethodKind(api: "paybox")?.wordmark == "PayBox")
        #expect(PayMethodKind(api: "cash")?.wordmark == nil)
        #expect(PayMethodKind(api: "apple_pay") == nil)
    }
}

struct StandDraftTests {
    @Test func editKeepsHoursPositionAndTheMainStandOpen() {
        let main = BranchOut(id: UUID(), name: "ראשי", isDefault: true, city: "תל אביב")
        var draft = StandDraft(main)
        draft.active = false
        draft.phone = "  "
        let body = draft.body(for: main)
        #expect(body.active == true)
        #expect(body.isDefault == true)
        #expect(body.phone == nil)
        #expect(body.city == "תל אביב")
        #expect(body.hours == [:])
    }

    @Test func needsAName() {
        var draft = StandDraft()
        #expect(!draft.isValid)
        draft.name = "דוכן הצפון"
        #expect(draft.isValid)
        #expect(draft.body(for: nil).isDefault == false)
    }
}
