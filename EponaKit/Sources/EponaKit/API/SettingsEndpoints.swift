import Foundation

extension API {
    // MARK: notification preferences (`app/modules/ops_rules/router.py`)

    /// The signed-in person's own preferences (any member).
    public static func getMyOpsPrefs() -> Endpoint<NotificationPrefsIO> { .init(.get, "/v1/ops/prefs") }
    /// Replaces them (422 `invalid-phone` for a number that isn't an Israeli mobile).
    public static func updateMyOpsPrefs(_ body: NotificationPrefsIO) -> Endpoint<NotificationPrefsIO> {
        .json(.put, "/v1/ops/prefs", body)
    }
    /// The alert rules switch and the owner's update (`chain:read`).
    public static func getOpsRulesSettings() -> Endpoint<OpsRulesSettingsIO> { .init(.get, "/v1/ops/settings") }
    /// `chain:manage` over the whole chain; replaces every field.
    public static func updateOpsRulesSettings(_ body: OpsRulesSettingsIO) -> Endpoint<OpsRulesSettingsIO> {
        .json(.put, "/v1/ops/settings", body)
    }
    /// Today's owner update as it would be sent now (`ops_smart_digest` credits when worded with
    /// AI; rate limited).
    public static func previewOpsDigest() -> Endpoint<DigestOut> { .init(.post, "/v1/ops/digest/preview") }

    // MARK: stand payment settings (`app/modules/payment_proof/router.py`, `payments:manage`)

    public static func getPaymentProofSettings() -> Endpoint<ProofSettingsOut> {
        .init(.get, "/v1/payments/proof-settings")
    }
    /// 422 `payment-proof-phone` for an alert number that isn't an Israeli mobile.
    public static func updatePaymentProofSettings(_ body: ProofSettingsIn) -> Endpoint<ProofSettingsOut> {
        .json(.put, "/v1/payments/proof-settings", body)
    }
    /// Only the Bit/PayBox receiving numbers, any time; waiting receipts sent to a newly added
    /// number are approved at once (`approved`).
    public static func updatePaymentReceivingPhones(_ body: ReceivingPhonesIn) -> Endpoint<ReceivingPhonesOut> {
        .json(.put, "/v1/payments/proof-settings/phones", body)
    }

    // MARK: stand settings (`app/modules/stall_ops/ops_router.py`)

    /// `ops:read`.
    public static func getOpsSettings() -> Endpoint<StallOpsSettingsIO> { .init(.get, "/v1/stall-ops/settings") }
    /// `ops:manage`, managers of every stand (403 otherwise); 422 `status-thresholds` when the
    /// red line isn't below the green one.
    public static func updateOpsSettings(_ body: StallOpsSettingsIO) -> Endpoint<StallOpsSettingsIO> {
        .json(.put, "/v1/stall-ops/settings", body)
    }

    // MARK: product categories (`app/modules/shop/router.py`)

    /// In order (`position`, then the Hebrew name), hidden ones included.
    public static func listShopCategories() -> Endpoint<[ShopCategoryOut]> { .init(.get, "/v1/shop/categories") }
    /// 201.
    public static func createShopCategory(_ body: ShopCategoryIn) -> Endpoint<ShopCategoryOut> {
        .json(.post, "/v1/shop/categories", body)
    }
    public static func updateShopCategory(_ category: UUID, _ body: ShopCategoryIn) -> Endpoint<ShopCategoryOut> {
        .json(.put, "/v1/shop/categories/\(id(category))", body)
    }
    /// 204; its products stay, without a category.
    public static func deleteShopCategory(_ category: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/shop/categories/\(id(category))")
    }

    // MARK: guided tours (`app/modules/tours/router.py`)

    public static func getMyTours() -> Endpoint<ToursOut> { .init(.get, "/v1/tours/me") }
    /// `tour` is the web's tour id (`learn-team`, `owner`, …).
    public static func setMyTour(_ tour: String, _ body: TourIn) -> Endpoint<ToursOut> {
        .json(.put, "/v1/tours/me/\(tour)", body)
    }

    // MARK: the app's rating ask (`app/modules/app_rating/router.py`, any member)

    public static func getAppRatingNext() -> Endpoint<AppRatingNextOut> {
        .init(.get, "/v1/app-rating/next", query: [URLQueryItem(name: "platform", value: "ios")])
    }
    /// 429 after ten answers in an hour.
    public static func rateApp(_ body: AppRatingIn) -> Endpoint<AppRatingOut> {
        .json(.post, "/v1/app-rating", body)
    }
    public static func recordAppRatingEvent(_ body: AppRatingEventIn) -> Endpoint<AppRatingNextOut> {
        .json(.post, "/v1/app-rating/events", body)
    }
}
