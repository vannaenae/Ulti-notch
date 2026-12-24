import AppKit
import SwiftUI
final class M: ObservableObject { @Published var k: CGFloat = 1 }
struct Sample: View {
    @ObservedObject var m: M
    @State var text = "typed text"
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Midnight Drive").font(.system(size: 12.5, weight: .semibold))
                Text("The Night Owls").font(.system(size: 11)).opacity(0.7)
            }
            TextField("x", text: $text).textFieldStyle(.plain).font(.system(size: 12)).frame(width: 70)
            ScrollView { Text("in a scroll view").font(.system(size: 11)) }.frame(width: 90, height: 16)
        }.foregroundStyle(.white).padding(8).fixedSize().scaleEffect(m.k, anchor: .topLeading)
            .frame(width: 480, height: 70, alignment: .topLeading).background(.black).environment(\.colorScheme, .dark)
    }
}
class Win: NSPanel { var f: CGFloat = 1; override var backingScaleFactor: CGFloat { super.backingScaleFactor * f } }
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
var keep: [(Win, NSView, M)] = []
for i in 0..<6 {
    let w = Win(contentRect: NSRect(x: 100, y: 600 - i * 80, width: 480, height: 70), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.level = .screenSaver; w.backgroundColor = .black; w.isReleasedWhenClosed = false
    let m = M(); if i == 0 { m.k = 1.5; w.f = 1.5 }
    let v = NSHostingView(rootView: Sample(m: m)); w.contentView = v; w.orderFrontRegardless(); keep.append((w, v, m))
}
func each(_ v: NSView) { v.viewDidChangeBackingProperties(); v.subviews.forEach(each) }
DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    for i in 1..<6 {
        let (w, v, m) = keep[i]; m.k = 1.5; w.f = 1.5
        switch i {
        case 1: break                                   // nothing told
        case 2: v.viewDidChangeBackingProperties()
        case 3: each(v)
        case 4: NotificationCenter.default.post(name: NSWindow.didChangeBackingPropertiesNotification, object: w, userInfo: [NSWindow.oldScaleFactorUserInfoKey: 1.0])
        default: w.contentView = nil; w.contentView = v // put back in
        }
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    let h = Int(NSScreen.main!.frame.height)
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R", "100,\(h - 670),480,470", "sharp.png"]
    try! p.run(); p.waitUntilExit(); exit(0)
}
app.run()
