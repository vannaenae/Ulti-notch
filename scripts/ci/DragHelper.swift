// CI only. "window": shows a window whose body drags a file, and prints its frame when it
// moves. "full [file]": the same in full screen. It takes files from other apps too, and prints how many. "drag x1 y1 viaX viaY x2 y2 hold": drags
// the real mouse, by way of the notch. "move x y". "rclick x y". "key n": media key.
// "edge y picture...": see below.
// "press code modifiers": an ordinary key. "type text".
// "tap name": presses something of UltiNotch's by its accessibility identifier, whatever covers it.
// "where name": its frame. "has name": whether it's there. Names work as mouse targets too, as one word
// in place of x y: "click @tray.dragAll", or "@settings.size:0.25" for a quarter of the way along. The
// mouse only presses there if UltiNotch is what's under it, so a check can't click another window by mistake.
// "state": which app is in front, which one has the keyboard, and whether a mouse button is down.
// "focus": the kind of thing in UltiNotch that has the keyboard.
// Mouse coordinates have their origin at the top-left of the main screen.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments

/// Where the button went down, until it's let go.
var heldAt: CGPoint?

func post(_ type: CGEventType, _ p: CGPoint) {
    if type == .leftMouseDown || type == .leftMouseDragged { heldAt = p } else if type == .leftMouseUp { heldAt = nil }
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
    usleep(15_000)
}

// MARK: Things by name

func stopWith(_ reason: String) -> Never {
    print("NOT DONE \(reason)")
    // A button that stays down spoils every check after this one.
    if let heldAt { post(.leftMouseUp, heldAt) }
    exit(4)
}

/// Every running UltiNotch, by the name of its program: both editions, wherever they were built.
func apps() -> [pid_t] {
    NSWorkspace.shared.runningApplications.filter { $0.executableURL?.lastPathComponent == "UltiNotch" }.map(\.processIdentifier)
}

func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// Its own identifier, or "menu:Title" for something in an open menu.
func matches(_ element: AXUIElement, _ name: String) -> Bool {
    if name.hasPrefix("menu:") { return value(element, kAXRoleAttribute) as? String == kAXMenuItemRole && value(element, kAXTitleAttribute) as? String == String(name.dropFirst(5)) }
    return value(element, "AXIdentifier") as? String == name
}

var seen: [String] = []
func find(_ name: String, in element: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if matches(element, name) { return element }
    if let id = value(element, "AXIdentifier") as? String, id.contains(".") { seen.append(id) }
    guard depth < 40 else { return nil }
    var children = value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    // A panel without a title bar isn't always among the app's children.
    if depth == 0 { children += value(element, kAXWindowsAttribute) as? [AXUIElement] ?? [] }
    for child in children { if let found = find(name, in: child, depth: depth + 1) { return found } }
    return nil
}

/// Waits a little: pages open with an animation.
func named(_ name: String, seconds: Double = 5) -> AXUIElement? {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        seen = []
        for pid in apps() { if let found = find(name, in: AXUIElementCreateApplication(pid)) { return found } }
        usleep(150_000)
    } while Date() < end
    return nil
}

func need(_ name: String) -> AXUIElement {
    guard AXIsProcessTrusted() else { stopWith("this program may not use Accessibility, so it can't find \(name)") }
    guard let element = named(name) else { stopWith("UltiNotch shows nothing called \(name). It has: \(Set(seen).sorted().joined(separator: ", "))") }
    return element
}

func frame(_ element: AXUIElement) -> CGRect {
    var frame = CGRect.zero
    if let origin = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute) {
        AXValueGetValue(origin as! AXValue, .cgPoint, &frame.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
    }
    return frame
}

func owner(at p: CGPoint) -> pid_t {
    var under: AXUIElement?, owner: pid_t = 0
    AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &under)
    if let under { AXUIElementGetPid(under, &owner) }
    return owner
}

/// Where to point for "@name" or "@name:0.25". Something that's pressed has to be UltiNotch's. Where a drag
/// goes isn't checked: what's dragged is under the mouse there.
func point(_ target: String, isPressed: Bool) -> CGPoint {
    let parts = target.dropFirst().split(separator: ":").map(String.init)
    let isMenu = parts[0] == "menu", along = isMenu ? 0.5 : parts.count > 1 ? Double(parts[1])! : 0.5
    let name = isMenu ? parts.joined(separator: ":") : parts[0]
    var area = frame(need(name))
    // It may still be opening. Only a place that has stopped moving is worth pointing at.
    for _ in 0..<20 {
        usleep(200_000)
        let now = frame(need(name))
        if now == area { break }
        area = now
    }
    let p = CGPoint(x: area.minX + area.width * along, y: area.midY)
    guard area.width > 0 else { stopWith("\(name) has no size, so there's nowhere to point") }
    if isPressed {
        // The notch lets clicks through until the mouse is over it, so go there first, like a hand does.
        for step in [3.0, 2, 1, 0] { post(.mouseMoved, CGPoint(x: p.x, y: p.y + step)) }
        var there: pid_t = 0
        for _ in 0..<10 {
            usleep(100_000)
            there = owner(at: p)
            if apps().contains(there) { break }
        }
        guard apps().contains(there) else {
            stopWith("\(name) is at \(Int(p.x)) \(Int(p.y)), but \(NSRunningApplication(processIdentifier: there)?.localizedName ?? "something else") is what's there")
        }
    }
    print("\(name) is at \(Int(area.minX)) \(Int(area.minY)) \(Int(area.width)) \(Int(area.height))")
    return p
}

/// Reads a place from the arguments: two numbers, or one name.
var next = 2
func place(isPressed: Bool = true) -> CGPoint {
    defer { next += args[next].hasPrefix("@") ? 1 : 2 }
    return args[next].hasPrefix("@") ? point(args[next], isPressed: isPressed) : CGPoint(x: Double(args[next])!, y: Double(args[next + 1])!)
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
    let a = place(), via = place(isPressed: false)
    // What's dropped on may not show before the drag has begun. If it does, it's looked up first: an
    // app can be slow to answer while the mouse is down.
    let isThere = !args[next].hasPrefix("@") || named(String(args[next].dropFirst().prefix { $0 != ":" }), seconds: 0) != nil
    var b = isThere ? place(isPressed: false) : .zero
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
    if !isThere { b = place(isPressed: false) }
    let hold = Double(args[next])!
    travel(via, b)
    print("holding")
    // Keep nudging while held: real hands are never perfectly still.
    for i in 0..<Int(hold * 20) { post(.leftMouseDragged, CGPoint(x: b.x + Double(i % 2), y: b.y)); usleep(35_000) }
    post(.leftMouseUp, b)
case "move":
    for i in 1...20 { post(.mouseMoved, CGPoint(x: Double(args[2])!, y: Double(args[3])! + Double(20 - i) * 8)) }
case "tap":
    var element = need(args[2])
    // A switch can come wrapped in its row.
    func canPress(_ e: AXUIElement) -> Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(e, &names) == .success && (names as? [String])?.contains(kAXPressAction) == true
    }
    func pressable(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
        if canPress(e) { return e }
        guard depth < 6 else { return nil }
        return (value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap { pressable($0, depth + 1) }.first
    }
    guard let button = pressable(element) else { stopWith("\(args[2]) can't be pressed") }
    element = button
    // Quitting never answers, so a time-out there is fine.
    let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
    guard result == .success || result == .cannotComplete else { stopWith("\(args[2]) didn't take the press: \(result.rawValue)") }
case "where":
    let area = frame(need(args[2]))
    print(Int(area.minX), Int(area.minY), Int(area.width), Int(area.height))
case "state": // Asks macOS and not UltiNotch, so asking changes nothing in the app.
    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
    var keyboard: pid_t = 0
    if let focused = value(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute) { AXUIElementGetPid(focused as! AXUIElement, &keyboard) }
    print("in front: \(front), keyboard: \(NSRunningApplication(processIdentifier: keyboard)?.localizedName ?? "none"),",
          "button down: \(CGEventSource.buttonState(.combinedSessionState, button: .left)), modifiers: \(CGEventSource.flagsState(.combinedSessionState).rawValue)")
case "focus": // what in UltiNotch would get the typing
    for pid in apps() {
        let focused = value(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        print("the keyboard is in:", focused.flatMap { value($0 as! AXUIElement, kAXRoleAttribute) as? String } ?? "nothing")
    }
case "has":
    print(named(args[2], seconds: 1) == nil ? "no" : "yes")
case "click":
    let p = place()
    post(.mouseMoved, p)
    usleep(150_000)
    post(.leftMouseDown, p)
    usleep(60_000)
    post(.leftMouseUp, p)
case "rclick":
    let p = place()
    post(.mouseMoved, p)
    usleep(150_000)
    for type in [CGEventType.rightMouseDown, .rightMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
case "scroll": // scroll <x> <y> <lines>: turns a mouse wheel, one line at a time. Negative is down.
    let p = place(), lines = Int32(args[next])!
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
