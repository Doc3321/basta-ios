import Foundation
import Testing
@testable import EponaKit

// Universal links on the office host, the SMS flows' input rules, the presence settings' pure
// rules (WP6).

@Suite("Auth links and presence rules")
struct AuthLinkWP6Tests {
    private let host = "app.eponaapp.com"
    private let token = "AbCdEfGhIjKlMnOpQrStUvWx_-12"

    private func target(_ raw: String) -> AuthLink.Target {
        AuthLink.target(for: URL(string: raw)!, officeHost: host)
    }

    @Test func invitesAndJoinLinks() {
        #expect(target("https://app.eponaapp.com/invite?token=\(token)") == .auth(.staffInvite(token: token)))
        #expect(target("https://app.eponaapp.com/en/join/employee/\(token)") == .auth(.employeeInvite(token: token)))
        #expect(target("https://app.eponaapp.com/join/partner/\(token)") == .auth(.partnerInvite(token: token)))
        #expect(target("https://APP.eponaapp.com/join/team/\(token)") == .auth(.teamInvite(token: token)))
        #expect(target("https://app.eponaapp.com/join/other/\(token)") == .ignore)
        #expect(target("https://app.eponaapp.com/invite?token=short") == .ignore)
    }

    @Test func resetAndVerify() {
        #expect(target("https://app.eponaapp.com/reset-password?token=\(token)") == .auth(.resetPassword(token: token)))
        #expect(target("https://app.eponaapp.com/reset-password") == .auth(.forgotPassword))
        #expect(target("https://app.eponaapp.com/forgot-password") == .auth(.forgotPassword))
        #expect(target("https://app.eponaapp.com/verify-email?token=\(token)") == .auth(.verifyEmail(token: token)))
    }

    @Test func officePathsAndForeignHosts() {
        #expect(target("https://app.eponaapp.com/ops/transfers?from=a&to=b") == .office("/ops/transfers?from=a&to=b"))
        #expect(target("https://app.eponaapp.com/en/settings/branding") == .office("/settings/branding"))
        #expect(target("https://app.eponaapp.com/signup") == .ignore)
        #expect(target("https://evil.example.com/invite?token=\(token)") == .ignore)
        #expect(target("epona-business://auth/google?code=x") == .ignore)
    }

    @Test func tokensStaySafeForAPath() {
        #expect(AuthLink.cleanToken("abc/../def", min: 1) == nil)
        #expect(AuthLink.cleanToken("abc%2F", min: 1) == nil)
        #expect(AuthLink.cleanToken(token, min: 20) == token)
        #expect(AuthLink.cleanToken(String(repeating: "a", count: 201)) == nil)
    }

    @Test func phoneAndCodeInput() {
        #expect(AuthInput.looksLikeMobile("054-123-4567"))
        #expect(AuthInput.looksLikeMobile("+972 54 123 4567"))
        #expect(AuthInput.looksLikeMobile("972541234567"))
        #expect(!AuthInput.looksLikeMobile("03-1234567"))
        #expect(AuthInput.code("123 456 7") == "123456")
        #expect(AuthInput.phone(" +972-54-1234567 ") == "+972541234567")
        #expect(AuthInput.localPhone("+972541234567") == "0541234567")
        #expect(AuthInput.joinDetailsReady(name: "  רון  ", phone: "0541234567"))
        #expect(!AuthInput.joinDetailsReady(name: "ר", phone: "0541234567"))
    }

    @Test func resetIdentity() {
        #expect(ResetIdentity(typed: " dana@example.com ") == .email("dana@example.com"))
        #expect(ResetIdentity(typed: "054-1234567") == .phone("054-1234567"))
        #expect(ResetIdentity(typed: "dana@example.com").plausible)
        #expect(!ResetIdentity(typed: "dana@").plausible)
        #expect(ResetIdentity(typed: "0541234567").forgotBody.phone == "0541234567")
    }

    @Test func presencePaths() {
        #expect(DeepLink.route(forWebPath: "/settings/branding") == .presence(.branding))
        #expect(DeepLink.route(forWebPath: "/settings/whatsapp") == .presence(.whatsapp))
        #expect(DeepLink.route(forWebPath: "/en/app-builder") == .presence(.appBuilder))
    }

    @Test func hexColours() {
        #expect(BrandHex.normalize(" 1e5b47 ") == "#1E5B47")
        #expect(BrandHex.normalize("#12345") == nil)
        #expect(BrandHex.normalize("#GG0000") == nil)
        #expect(BrandHex.string(red: 1, green: 0, blue: 0.5) == "#FF0080")
    }

    @Test func appBuilderRules() {
        #expect(AppBuilderRules.canShowInClient("workouts"))
        #expect(AppBuilderRules.canShowInClient("custom:dogs"))
        #expect(!AppBuilderRules.canShowInClient("chain"))
        #expect(AppBuilderRules.pathSafe("custom:dogs/../x") == "custom:dogsx")
    }
}
