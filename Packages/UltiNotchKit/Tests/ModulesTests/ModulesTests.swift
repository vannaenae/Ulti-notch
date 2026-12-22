import SwiftUI
import Testing
@testable import Modules

@Suite("First-party modules")
@MainActor
struct ModulesTests {
    @Test func descriptorsFollowProductRules() {
        let all = [MediaModule.descriptor, BatteryModule.descriptor, ShelfModule.descriptor, ClipboardModule.descriptor,
                   CalendarModule.descriptor, TimerModule.descriptor, MirrorModule.descriptor, HUDModule.descriptor,
                   WindowSnapModule.descriptor, LockScreenModule.descriptor, HeadphonesModule.descriptor,
                   DownloadsModule.descriptor, MicModule.descriptor, GranolaModule.descriptor, AgentsModule.descriptor]
        for descriptor in all {
            #expect(descriptor.validationIssues.isEmpty, "\(descriptor.id)")
        }
        #expect(Set(all.map(\.id)).count == all.count)
    }

    @Test func headphones() {
        #expect(HeadphonesModule.symbol(for: "Sam’s AirPods Pro") == "airpodspro")
        #expect(HeadphonesModule.symbol(for: "WH-1000XM5") == "headphones")
        #expect(HeadphonesModule.content(for: .init(name: "Buds", battery: 0.15)).trailing == .text("15%", tint: .critical))
        #expect(HeadphonesModule.content(for: .init(name: "Buds")).trailing == .symbol("checkmark", tint: .positive))
    }

    @Test func hexColours() {
        #expect(Color(hex: "#fff") != nil)
        #expect(Color(hex: "#FF8800") != nil)
        #expect(Color(hex: "#FF880080") != nil)
        #expect(Color(hex: "FF8800") == nil)
        #expect(Color(hex: "#GG0000") == nil)
    }
}
