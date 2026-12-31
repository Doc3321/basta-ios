import Foundation

extension API {
    public static func getAppleBilling() -> Endpoint<AppleBillingOut> { .init(.get, "/v1/billing/apple") }
    public static func getBusinessPlans() -> Endpoint<BusinessPlansOut> { .init(.get, "/v1/billing/plans") }
    public static func getBusinessSubscription() -> Endpoint<BusinessSubscriptionOut> { .init(.get, "/v1/billing") }
    /// Right before buying a plan by stands or barbers: is the free period still open to it.
    public static func signAppleTrial(_ body: AppleTrialIn) -> Endpoint<AppleTrialOut> {
        .json(.post, "/v1/billing/apple/trial", body)
    }
    /// The App Store's signed transaction; safe to send again.
    public static func syncApplePurchase(_ body: ApplePurchaseIn) -> Endpoint<BusinessSubscriptionOut> {
        .json(.post, "/v1/billing/apple/transactions", body)
    }
}
