import AppKit
import SwiftUI
struct Sample: View {
    var k: CGFloat = 1
    var body: some View {
        HStack(spacing: 8 * k) {
            VStack(alignment: .leading, spacing: 2 * k) {
                Text("Midnight Drive").font(.system(size: 12.5 * k, weight: .semibold))
                Text("The Night Owls  -2:10").font(.system(size: 11 * k)).opacity(0.7)
            }
            Image(systemName: "gearshape.fill").font(.system(size: 14 * k))
            Image(systemName: "forward.fill").font(.system(size: 14 * k))
        }.foregroundStyle(.white).padding(8 * k)
    }
}
struct Scaled: View {
    var display: CGFloat?
    var body: some View {
        let v = Sample().fixedSize().scaleEffect(1.5, anchor: .topLeading).frame(width: 340, height: 70, alignment: .topLeading)
        if let display { v.environment(\.displayScale, display) } else { v }
    }
}
class Win: NSPanel { var f: CGFloat = 1; override var backingScaleFactor: CGFloat { super.backingScaleFactor * f } }
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
var keep: [NSWindow] = []
func put(_ i: Int, _ v: some View, f: CGFloat = 1) {
    let w = Win(contentRect: NSRect(x: 100, y: 600 - i * 80, width: 340, height: 70), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.f = f; w.level = .screenSaver; w.backgroundColor = .black; w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: v.frame(width: 340, height: 70, alignment: .topLeading)); w.orderFrontRegardless(); keep.append(w)
}
put(0, Sample(k: 1.5)); put(1, Scaled()); put(2, Scaled(), f: 1.5); put(3, Scaled(display: 1.5)); put(4, Scaled(), f: 2)
print("scale", NSScreen.main!.backingScaleFactor, NSScreen.main!.frame)
DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
    let h = Int(NSScreen.main!.frame.height)
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R", "100,\(h - 670),340,390", "sharp.png"]
    try! p.run(); p.waitUntilExit(); exit(0)
}
app.run()
