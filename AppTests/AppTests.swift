import EponaKit
import SwiftUI
import Testing
@testable import EponaBusiness

/// App-target pieces that aren't in EponaKit (the kit has the bulk of the tests).
@MainActor
struct AppTests {
    @Test func tenantColoursAcceptOnlyRRGGBB() {
        #expect(Color.tenant("#1E5B47")! == (30, 91, 71))  // no-hex-ok: test input
        #expect(Color.tenant("1E5B47") == nil)
        #expect(Color.tenant("#1E5B4") == nil)
        #expect(Color.tenant("#GGGGGG") == nil)
        #expect(Color.tenant(nil) == nil)
    }

    @Test func problemCopyIsKeyedByType() {
        let locked = APIError.problem(Problem(type: "urn:epona:problem:pin-locked", title: "", status: 429))
        #expect(ProblemCopy.text(for: locked).key == "problem.pin-locked")
        let unknown = APIError.problem(Problem(type: "urn:epona:problem:something-new", title: "", status: 409))
        #expect(ProblemCopy.text(for: unknown).key == "problem.conflict")
        #expect(ProblemCopy.text(for: .network).key == "problem.network")
    }

    @Test func orderStatusCopyCoversEveryStatus() {
        for status in OrderStatus.allCases {
            #expect(StatusCopy.name(status).key.hasPrefix("status."))
        }
    }

    @Test func paymentAndCloseCopyCoverEveryMethod() {
        for method in PayMethod.allCases {
            #expect(PayCopy.name(method).key.hasPrefix("pay."))
        }
        for method in CloseMethod.allCases {
            #expect(CloseCopy.name(method).key.hasPrefix("pay."))
        }
        #expect(OpsCopy.reason("gps_outside").key == "reason.gpsOutside")
        #expect(OpsCopy.reason("something_new").key == "reason.other")
        #expect(OpsCopy.method("paybox").key == "pay.paybox")
    }

    @Test func payByQRDrawsTheCodeOnTheDevice() {
        #expect(QRCode.image("https://flowers.eponaapp.com/pay/gateway/abc") != nil)
    }

    @Test func exifTimeOfAPhoto() {
        let meta: [String: Any] = ["{Exif}": ["DateTimeOriginal": "2026:10:04 09:30:00", "OffsetTimeOriginal": "+03:00"]]
        #expect(PhotoEncoding.exifDate(meta) == APIDateTime.parse("2026-10-04T06:30:00Z"))
        #expect(PhotoEncoding.exifDate(nil) == nil)
    }

    @Test func themeFallsBackToTheBrandAccent() {
        let theme = Theme()
        theme.apply(nil, environment: .production)
        #expect(theme.logoPath == nil)
        #expect(theme.businessName.isEmpty)
    }

    @Test func menuHandoverDecisionAndCompetitionCopy() {
        for color in MenuColor.allCases { #expect(color.title.key.hasPrefix("menu.color.")) }
        for status in HandoverStatus.allCases { #expect(HandoverCopy.status(status).key.hasPrefix("handover.status.")) }
        for end in HandoverSegmentEnd.allCases { #expect(HandoverCopy.ended(end).key.hasPrefix("handover.ended.")) }
        for kind in DecisionKind.allCases { #expect(DecisionCopy.kind(kind).key.hasPrefix("decisions.kinds.")) }
        for metric in CompetitionMetric.allCases { #expect(CompetitionCopy.metric(metric).key.hasPrefix("competitions.metric.")) }
        let pin = APIError.problem(Problem(type: "urn:epona:problem:handover-pin-required", title: "", status: 422))
        #expect(ProblemCopy.text(for: pin).key == "problem.handover-pin-required")
    }

    @Test func businessHubCopyCoversEveryEntryAndStatus() {
        for entry in HubEntry.allCases {
            // The catalog entry reuses the catalog screen's own title rather than a hub copy of it.
            let key = HubCopy.title(entry).key
            #expect(key.hasPrefix("hub.") || (entry == .catalog && key == "catalog.title"))
            #expect(!HubCopy.symbol(entry).isEmpty)
        }
        for section in HubSection.allCases {
            #expect(HubCopy.section(section).key.hasPrefix("hub.section."))
        }
        for status in QuoteStatus.allCases {
            #expect(QuoteCopy.status(status).key.hasPrefix("quotes.status."))
        }
        for status in InvoiceStatus.allCases {
            #expect(InvoiceCopy.status(status).key.hasPrefix("invoices.status."))
        }
        for kind in ExportKind.allCases {
            #expect(ExportCopy.kind(kind).key.hasPrefix("exports.kind."))
        }
        let blocked = APIError.problem(Problem(type: "urn:epona:problem:broadcast-blocked", title: "", status: 409))
        #expect(ProblemCopy.text(for: blocked).key == "problem.broadcast-blocked")
        let stale = APIError.problem(Problem(type: "urn:epona:problem:ops-suggestion-stale", title: "", status: 409))
        #expect(ProblemCopy.text(for: stale).key == "problem.ops-suggestion-stale")
    }
}
