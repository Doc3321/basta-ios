import Foundation

extension API {
    public static func getAppleBilling() -> Endpoint<AppleBillingOut> { .init(.get, "/v1/billing/apple") }
    public static func getBusinessPlans() -> Endpoint<BusinessPlansOut> { .init(.get, "/v1/billing/plans") }
    public static func getBusinessSubscription() -> Endpoint<BusinessSubscriptionOut> { .init(.get, "/v1/billing") }
    /// The App Store's signed transaction; safe to send again.
    public static func syncApplePurchase(_ body: ApplePurchaseIn) -> Endpoint<BusinessSubscriptionOut> {
        .json(.post, "/v1/billing/apple/transactions", body)
    }
}
