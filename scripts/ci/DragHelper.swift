// CI only. "window": shows a window whose body drags a file, and prints its frame when it
// moves. "full [file]": the same in full screen. It takes files from other apps too, and prints how many. "drag x1 y1 viaX viaY x2 y2 hold": drags
// the real mouse, by way of the notch. "move x y". "rclick x y". "key n": media key.
// "edge y picture...": see below.
// "press code modifiers": an ordinary key. "type text".
// Mouse coordinates have their origin at the top-left of the main screen.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments

func post(_ type: CGEventType, _ p: CGPoint) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
    usleep(15_000)
}

final class DragView: NSView, NSDraggingSource {
    let file = URL(fileURLWithPath: args.count > 2 ? args[2] : "/etc/hosts")
    // Looked up before the window shows. The first lookup of a kind of file can take many seconds,
    // and during a drag that left the mouse button up before the drag had begun.
    private lazy var icon: NSImage = {
        let icon = NSWorkspace.shared.icon(forFile: file.path)
        _ = icon.cgImage(forProposedRect: nil, context: nil, hints: nil)
        return icon
    }()
    func prepare() -> Self {
        _ = icon
        // SwiftUI may offer a file as a promise or as its contents, not only as a file.
        registerForDraggedTypes([.fileURL, .png] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        return self
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { sender.draggingSource == nil ? .copy : [] }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        print("dropped \(sender.draggingPasteboard.pasteboardItems?.count ?? 0)")
        return true
    }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(CGRect(x: 0, y: 0, width: 48, height: 48), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { print("drag ended operation=\(operation.rawValue)") }
}

switch args[1] {
case "window":
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let top = NSScreen.screens[0].frame.maxY
    let window = NSWindow(contentRect: CGRect(x: 120, y: top - 620, width: 420, height: 260), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    window.title = "Drag me"
    window.contentView = DragView().prepare()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    var last = CGRect.zero
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
        guard window.frame != last else { return }
        last = window.frame
        print("frame \(Int(last.minX)) \(Int(top - last.maxY)) \(Int(last.width)) \(Int(last.height))")
    }
    app.run()
case "full": // a window in full screen
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 600, height: 400), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    window.collectionBehavior = .fullScreenPrimary
    window.backgroundColor = .systemOrange
    window.contentView = DragView().prepare()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in window.toggleFullScreen(nil) }
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
        print("frame \(Int(window.frame.minX)) \(Int(window.frame.width)) \(window.styleMask.contains(.fullScreen) ? "full" : "window")")
    }
    app.run()
case "drag":
    let n = args[2...8].map { Double($0)! }
    let a = CGPoint(x: n[0], y: n[1]), via = CGPoint(x: n[2], y: n[3]), b = CGPoint(x: n[4], y: n[5])
    post(.mouseMoved, a)
    usleep(200_000)
    post(.leftMouseDown, a)
    usleep(100_000)
    func travel(_ from: CGPoint, _ to: CGPoint) {
        for i in 1...50 {
            let t = Double(i) / 50
            post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        }
    }
    travel(a, via)
    usleep(500_000)
    travel(via, b)
    // Keep nudging while held: real hands are never perfectly still.
    for i in 0..<Int(n[6] * 20) { post(.leftMouseDragged, CGPoint(x: b.x + Double(i % 2), y: b.y)); usleep(35_000) }
    post(.leftMouseUp, b)
case "move":
    for i in 1...20 { post(.mouseMoved, CGPoint(x: Double(args[2])!, y: Double(args[3])! + Double(20 - i) * 8)) }
case "click":
    let p = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    post(.mouseMoved, p)
    usleep(150_000)
    post(.leftMouseDown, p)
    usleep(60_000)
    post(.leftMouseUp, p)
case "rclick":
    let p = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    post(.mouseMoved, p)
    usleep(150_000)
    for type in [CGEventType.rightMouseDown, .rightMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
case "scroll": // scroll <x> <y> <lines>: turns a mouse wheel, one line at a time. Negative is down.
    let p = CGPoint(x: Double(args[2])!, y: Double(args[3])!), lines = Int32(args[4])!
    post(.mouseMoved, p)
    usleep(200_000)
    for _ in 0..<abs(lines) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines.signum(), wheel2: 0, wheel3: 0)
        event?.location = p
        event?.post(tap: .cghidEventTap)
        usleep(30_000)
    }
case "pixel": // pixel <x> <y>: its colour, 0 to 255. Points, on the main screen.
    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-m", "pixel.png"]
    try! shot.run()
    shot.waitUntilExit()
    let image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "pixel.png")))!
    let scale = Double(image.pixelsWide) / NSScreen.screens[0].frame.width
    let c = image.colorAt(x: Int(Double(args[2])! * scale), y: Int(Double(args[3])! * scale))!.usingColorSpace(.sRGB)!
    print(Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
case "edge": // edge <y> <picture>...: where the island ends on the right at that height, in each picture
    for file in args.dropFirst(3) {
        let image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: file)))!
        let width = NSScreen.screens[0].frame.width, scale = Double(image.pixelsWide) / width
        let edge = stride(from: width / 2 + 200, to: width / 2, by: -1).first { x in
            image.colorAt(x: Int(x * scale), y: Int(Double(args[2])! * scale))!.usingColorSpace(.sRGB)!.brightnessComponent < 0.15
        }
        print(Int(edge ?? 0))
    }
case "key":
    for state in [0x0A, 0x0B] {
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                           subtype: 8, data1: (Int(args[2])! << 16) | (state << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
case "press": // press <keycode> <none|option|control-option>
    // Holds and lets go of the modifier keys like a hand does, or macOS thinks they're still down.
    let held: [(CGKeyCode, CGEventFlags)] = args[3] == "option" ? [(58, .maskAlternate)] : args[3] == "control-option" ? [(59, .maskControl), (58, .maskAlternate)] : []
    var flags: CGEventFlags = []
    func press(_ key: CGKeyCode, _ down: Bool, _ extra: CGEventFlags = []) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
        event?.flags = flags.union(extra)
        event?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
    let key = CGKeyCode(args[2])!
    let arrow: CGEventFlags = (123...126).contains(key) ? [.maskSecondaryFn, .maskNumericPad] : []
    for (code, flag) in held { flags.insert(flag); press(code, true) }
    press(key, true, arrow)
    press(key, false, arrow)
    for (code, flag) in held.reversed() { flags.remove(flag); press(code, false) }
case "type":
    for c in args[2].utf16 {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [c])
            event?.flags = []
            event?.post(tap: .cghidEventTap)
            usleep(20_000)
        }
    }
default: exit(1)
}
