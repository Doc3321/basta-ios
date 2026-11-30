import Foundation
import Testing
@testable import EponaKit

/// The partner sheet's phone check and the sign-in field (mirrors the web's
/// `components/control/partners-logic.test.ts`).
struct PartnersTests {
    @Test func israeliMobilesPass() {
        for phone in ["054-777 8899", "0547778899", "+972547778899", "972 54 777 8899"] {
            #expect(PartnerPhone.isValid(phone))
        }
    }

    @Test func landlinesAndShortNumbersFail() {
        for phone in ["02-6543210", "05477788", "", "+1 415 555 0100"] {
            #expect(!PartnerPhone.isValid(phone))
        }
    }

    @Test func signInSendsAPhoneAsAPhone() throws {
        let phone = LoginIn(identifier: "054-777 8899", password: "x")
        #expect(phone.phone == "054-777 8899" && phone.email == nil)
        let email = LoginIn(identifier: " dana@example.com ", password: "x")
        #expect(email.email == "dana@example.com" && email.phone == nil)
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(phone)) as? [String: Any]
        #expect(body?["email"] == nil && body?["phone"] as? String == "054-777 8899")
    }
}
