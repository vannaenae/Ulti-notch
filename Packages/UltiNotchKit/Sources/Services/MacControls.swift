import AppKit

/// Things the Mac can already do, a click away in the notch.
public enum MacControls {
    // MARK: Lock and capture

    /// What the Lock Screen menu item calls. Private, so it's looked up and may be missing.
    #if APP_STORE
    private static let lockFunction: (@convention(c) () -> Int32)? = nil
    #else
    private static let lockFunction: (@convention(c) () -> Int32)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(library, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)
    }()
    #endif

    public static var canLock: Bool { lockFunction != nil }
    public static func lock() { _ = lockFunction?() }

    /// Apple's own bar for pictures and recordings, so UltiNotch never needs to see the screen.
    public static func openCapture() async -> Bool {
        let app = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        return (try? await NSWorkspace.shared.openApplication(at: app, configuration: .init())) != nil
    }

    // MARK: Colour

    /// "#RRGGBB", the way CSS writes it.
    public static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return "#" + parts.map { String(format: "%02X", $0) }.joined()
    }

    // MARK: Dark mode

    public static var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    /// macOS asks once whether UltiNotch may control System Events. False if the answer was no.
    public static func toggleDark() async -> Bool {
        await Script.shared.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
    }

    /// Off the main thread: a script waits while macOS asks for permission.
    private actor Script {
        static let shared = Script()
        func run(_ source: String) -> Bool {
            var error: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
            return error == nil
        }
    }

    // MARK: Apple's Shortcuts

    public static func shortcuts() async -> [String] { names(in: await runShortcuts(["list"]).text) }
    public static func run(shortcut name: String) async -> Bool { await runShortcuts(["run", name]).worked }

    static func names(in list: String) -> [String] {
        var seen: Set<String> = []
        return list.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert($0).inserted }
    }

    private static func runShortcuts(_ arguments: [String]) async -> (worked: Bool, text: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                process.arguments = arguments
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return done.resume(returning: (false, "")) }
                let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                process.waitUntilExit()
                done.resume(returning: (process.terminationStatus == 0, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
