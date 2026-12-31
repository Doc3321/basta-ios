import Foundation

/// A `multipart/form-data` body with one file part (`POST /v1/files`,
/// `POST /v1/pos/payment-proofs`): the bytes go up as they are, no base64.
public struct Multipart: Sendable, Hashable {
    public let boundary: String
    public let body: Data

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    public init(file: Data, field: String = "file", filename: String = "photo.jpg", mime: String = "image/jpeg", boundary: String = "epona-\(UUID().uuidString)") {
        self.boundary = boundary
        var out = Data()
        out.append(Data("--\(boundary)\r\n".utf8))
        out.append(Data("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\n".utf8))
        out.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        out.append(file)
        out.append(Data("\r\n--\(boundary)--\r\n".utf8))
        body = out
    }
}

extension API {
    static func id(_ value: UUID) -> String { value.uuidString.lowercased() }

    // MARK: employee sign-in (`stall_ops/router.py`, back-office host only)

    public static func startStationLogin(_ body: StationAuthStartIn) -> Endpoint<StationAuthStartOut> {
        .json(.post, "/v1/station/auth/start", body)
    }
    /// Answers `{"next": "/station"}` and sets the session cookie; the app then asks `/me`.
    public static func verifyStationLogin(_ body: StationAuthVerifyIn) -> Endpoint<JSONValue> {
        .json(.post, "/v1/station/auth/verify", body)
    }

    // MARK: my station (`/v1/station`, `station:self`)

    public static func getMyStation(branch: UUID? = nil) -> Endpoint<StationOut> {
        .init(.get, "/v1/station", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func recordMyWaste(_ body: StockLineIn) -> Endpoint<StationOut> { .json(.post, "/v1/station/waste", body) }
    public static func recordMyReturn(_ body: StockLineIn) -> Endpoint<StationOut> { .json(.post, "/v1/station/returns", body) }
    public static func listMySupplyRequests() -> Endpoint<[SupplyRequestOut]> { .init(.get, "/v1/station/supply-requests") }
    public static func requestSupply(_ body: SupplyRequestIn) -> Endpoint<SupplyRequestOut> {
        .json(.post, "/v1/station/supply-requests", body)
    }
    public static func confirmSupplyReceived(_ request: UUID, _ body: SupplyReceivedIn) -> Endpoint<SupplyRequestOut> {
        .json(.post, "/v1/station/supply-requests/\(id(request))/received", body)
    }
    /// "בקשת מלאי": my stand's products with what nearby stands can spare.
    public static func getRestockOptions(branch: UUID? = nil) -> Endpoint<RestockOut> {
        .init(.get, "/v1/station/restock", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    /// Several products at once; the server sources them (nearby stands first, then outside).
    public static func requestRestock(_ body: RestockIn) -> Endpoint<RestockResultOut> {
        .json(.post, "/v1/station/restock", body)
    }
    public static func cancelSupplyRequest(_ request: UUID) -> Endpoint<SupplyRequestOut> {
        .init(.post, "/v1/station/supply-requests/\(id(request))/cancel")
    }
    public static func closeMyDay(_ body: CloseIn) -> Endpoint<CloseOut> { .json(.post, "/v1/station/close", body) }
    public static func getMyPerformance() -> Endpoint<PerformanceOut> { .init(.get, "/v1/station/performance") }
    public static func getMyWallet(period: StallPeriod = .week) -> Endpoint<WalletOut> {
        .init(.get, "/v1/station/wallet", query: [URLQueryItem(name: "period", value: period.rawValue)])
    }
    public static func getStationLeaderboard(period: StallPeriod = .week) -> Endpoint<StallLeaderboardOut> {
        .init(.get, "/v1/station/leaderboard", query: [URLQueryItem(name: "period", value: period.rawValue)])
    }
    public static func getDiscountReasons() -> Endpoint<DiscountReasonsOut> { .init(.get, "/v1/stall-ops/discount-reasons") }

    // MARK: managers (`stall_ops/ops_router.py`)

    public static func getOpsBoard(branch: UUID? = nil) -> Endpoint<BoardOut> {
        .init(.get, "/v1/stall-ops/board", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func listSupplyRequests(status: String? = "pending") -> Endpoint<[SupplyRequestOut]> {
        .init(.get, "/v1/stall-ops/supply-requests", query: [q("status", status)].compactMap { $0 })
    }
    public static func decideSupplyRequest(_ request: UUID, _ body: SupplyDecisionIn) -> Endpoint<SupplyRequestOut> {
        .json(.post, "/v1/stall-ops/supply-requests/\(id(request))/decide", body)
    }
    public static func listCloses(day: LocalDate? = nil, branch: UUID? = nil) -> Endpoint<[CloseOut]> {
        .init(.get, "/v1/stall-ops/closes", query: [q("day", day), q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func getClose(_ close: UUID) -> Endpoint<CloseOut> { .init(.get, "/v1/stall-ops/closes/\(id(close))") }
    public static func closeBranchDay(_ body: BranchCloseIn) -> Endpoint<CloseOut> { .json(.post, "/v1/stall-ops/closes/branch", body) }
    public static func approveClose(_ close: UUID) -> Endpoint<CloseOut> { .init(.post, "/v1/stall-ops/closes/\(id(close))/approve") }

    // MARK: payment proof and Pay by QR (`payment_proof/router.py`)

    public static func getPosProofRules() -> Endpoint<PosProofRulesOut> { .init(.get, "/v1/pos/payment-proof/rules") }
    public static func getPosPaymentProof(saleUUID: String) -> Endpoint<ProofStatusOut> {
        .init(.get, "/v1/pos/payment-proofs/\(saleUUID)")
    }

    /// The photo's raw bytes for a sale (by the till's `client_uuid`, so a photo that arrives
    /// before its offline sale still lands on it).
    public static func uploadPaymentProof(
        saleUUID: String, jpeg: Data, source: String, capturedAt: Date?,
        location: (lat: Double, lng: Double, accuracy: Double)? = nil, branch: UUID? = nil,
        boundary: String = "epona-\(UUID().uuidString)"
    ) -> Endpoint<ProofStatusOut> {
        let part = Multipart(file: jpeg, boundary: boundary)
        var query = [URLQueryItem(name: "sale_uuid", value: saleUUID), URLQueryItem(name: "source", value: source)]
        if let capturedAt { query.append(URLQueryItem(name: "captured_at", value: APIDateTime.format(capturedAt))) }
        if let location {
            query.append(URLQueryItem(name: "lat", value: String(location.lat)))
            query.append(URLQueryItem(name: "lng", value: String(location.lng)))
            query.append(URLQueryItem(name: "accuracy_m", value: String(location.accuracy)))
        }
        if let branch { query.append(URLQueryItem(name: "branch_id", value: id(branch))) }
        return Endpoint(.post, "/v1/pos/payment-proofs", query: query, body: part.body, contentType: part.contentType)
    }

    public static func createPosQrCheckout(_ body: QrCheckoutIn) -> Endpoint<QrCheckoutOut> { .json(.post, "/v1/pos/qr-checkouts", body) }
    public static func getPosQrCheckout(_ checkout: UUID) -> Endpoint<QrCheckoutOut> { .init(.get, "/v1/pos/qr-checkouts/\(id(checkout))") }
    public static func cancelPosQrCheckout(_ checkout: UUID) -> Endpoint<QrCheckoutOut> {
        .init(.post, "/v1/pos/qr-checkouts/\(id(checkout))/cancel")
    }

    public static func listPaymentProofs(status: String? = nil, branch: UUID? = nil) -> Endpoint<[ProofOut]> {
        .init(.get, "/v1/payment-proofs", query: [q("status", status), q("branch_id", branch.map(id))].compactMap { $0 })
    }
    /// Every receipt photo of a day, for "בדיקת צילומי ביט".
    public static func listProofPhotos(day: LocalDate) -> Endpoint<[ProofOut]> {
        .init(.get, "/v1/payment-proofs", query: [q("status", "all"), q("day", day), q("with_photo", "true"), q("limit", "200")].compactMap { $0 })
    }
    public static func getPaymentProofSummary() -> Endpoint<ProofSummaryOut> { .init(.get, "/v1/payment-proofs/summary") }
    public static func getPaymentProof(_ proof: UUID) -> Endpoint<ProofDetailOut> { .init(.get, "/v1/payment-proofs/\(id(proof))") }
    public static func reviewPaymentProof(_ proof: UUID, _ body: ReviewIn) -> Endpoint<ProofDetailOut> {
        .json(.post, "/v1/payment-proofs/\(id(proof))/review", body)
    }
    public static func recheckPaymentProofs(_ body: RecheckIn) -> Endpoint<RecheckOut> {
        .json(.post, "/v1/payment-proofs/recheck", body)
    }
    public static func reviewPaymentProofsBulk(_ body: BulkReviewIn) -> Endpoint<BulkReviewOut> {
        .json(.post, "/v1/payment-proofs/review-bulk", body)
    }
    public static func getPaymentLiveTotals(day: LocalDate? = nil, branch: UUID? = nil) -> Endpoint<LiveTotalsOut> {
        .init(.get, "/v1/payments/live-totals", query: [q("day", day), q("branch_id", branch.map(id))].compactMap { $0 })
    }

    // MARK: files (`files/router.py`): photos of waste, the till, the Z report, receipts

    public static func uploadFile(_ jpeg: Data, purpose: String = "stall_photo", boundary: String = "epona-\(UUID().uuidString)") -> Endpoint<FileOut> {
        let part = Multipart(file: jpeg, boundary: boundary)
        return Endpoint(.post, "/v1/files", query: [URLQueryItem(name: "purpose", value: purpose)], body: part.body, contentType: part.contentType)
    }

    // MARK: account (`auth/router.py`, `privacy/staff_account.py`)

    public static func reverify(_ body: ReverifyIn) -> Endpoint<NoContent> { .json(.post, "/v1/auth/reverify", body) }
    public static func getStaffAccountDeletion() -> Endpoint<StaffAccountDeletionOut> { .init(.get, "/v1/auth/account/deletion") }
    public static func deleteStaffAccount() -> Endpoint<StaffAccountDeletedOut> {
        .json(.post, "/v1/auth/account/delete", StaffAccountDeleteIn())
    }
}
