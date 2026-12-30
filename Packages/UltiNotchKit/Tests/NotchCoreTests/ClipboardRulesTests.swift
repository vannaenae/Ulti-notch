import Foundation
import Testing
@testable import NotchCore

@Suite("What the clipboard history leaves out")
struct ClipboardRulesTests {
    // Made up, all of them.
    @Test(arguments: ["Xk9#mQ2p", "correct1horse!", "Tr0ub4dor3", "hunter2!!", "sk-aaaaaaaaaaaaaaaa", "ghp_aaaaaaaaaaaaaaaaaaaa", "4111 1111 1111 1111", "4111-1111-1111-1111",
                      "-----BEGIN OPENSSH PRIVATE KEY-----\nabc", " Xk9#mQ2p\n"])
    func skips(text: String) { #expect(ClipboardRules.looksSecret(text)) }

    @Test(arguments: ["hello", "Meet at 10, room #4!", "https://example.com/a?b=C1&d=E2", "sam.lee1@example.com", "/Users/sam/My2File!.txt", "getUserV2()", "a67407b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f7",
                      "550e8400-e29b-41d4-a716-446655440000", "#FF8800", "v2.1.3-beta4", "+44 20 7946 0958", "1234567890123", "iPhone15", "2026-12-29", "", "0000000000000000"])
    func keeps(text: String) { #expect(!ClipboardRules.looksSecret(text)) }

    @Test func oldOnesExpire() {
        let now = Date()
        #expect(ClipboardRules.isExpired(now.addingTimeInterval(-3600), hours: 1, now: now) && !ClipboardRules.isExpired(now.addingTimeInterval(-3599), hours: 1, now: now))
        #expect(!ClipboardRules.isExpired(.distantPast, hours: 0, now: now))
    }
}
