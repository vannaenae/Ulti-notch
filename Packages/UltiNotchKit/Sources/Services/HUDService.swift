import AppKit
import CoreAudio
import NotchCore

/// Takes over the volume, mute and brightness keys and reports the new level.
///
/// The key press is swallowed before macOS sees it, so the system pop-up never appears and
/// no system process is touched. A key we can't act on (an output with no volume control,
/// an external display's brightness) is passed through untouched.
@MainActor
public final class HUDService: ServiceLifecycle {
    public static let key = ServiceKey<HUDService>("hud")

    public enum Change: Equatable, Sendable {
        case volume(Double, muted: Bool)
        case brightness(Double)
    }

    public let changes = Broadcast<Change>()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    public init() {}

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads to the Accessibility list.
    public static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// After an update macOS can keep showing UltiNotch as allowed while it isn't: the old entry
    /// belongs to the old build. Removes that entry and asks afresh.
    public static func askForTrustAgain() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", id]
        process.terminationHandler = { _ in Task { @MainActor in requestTrust() } }
        do { try process.run() } catch { requestTrust() }
    }

    public var isRunning: Bool { tap != nil }

    public func start() {
        guard tap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let service = Unmanaged<HUDService>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated { service.reenable() }
                return Unmanaged.passUnretained(event)
            }
            guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8,
                  let (key, isDown) = HUDKey.decode(data1: ns.data1) else { return Unmanaged.passUnretained(event) }
            let flags = ns.modifierFlags
            // Option alone opens the matching System Settings pane; leave that to macOS.
            if flags.contains(.option) && !flags.contains(.shift) { return Unmanaged.passUnretained(event) }
            let fine = flags.contains(.option) && flags.contains(.shift)
            let handled = MainActor.assumeIsolated { service.handle(key, isDown: isDown, fine: fine) }
            return handled ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << 14), // NX_SYSDEFINED
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    public func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        source = nil
        tap = nil
    }

    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func handle(_ key: HUDKey, isDown: Bool, fine: Bool) -> Bool {
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard let level = AudioOutput.volume else { return false }
            guard isDown else { return true }
            if key == .mute {
                let muted = !AudioOutput.isMuted
                guard AudioOutput.setMuted(muted) else { return false }
                changes.send(.volume(level, muted: muted))
            } else {
                let next = steppedLevel(level, up: key == .volumeUp, fine: fine)
                guard AudioOutput.setVolume(next) else { return false }
                if AudioOutput.isMuted { _ = AudioOutput.setMuted(false) }
                changes.send(.volume(next, muted: false))
            }
            return true
        case .brightnessUp, .brightnessDown:
            guard let level = BuiltInDisplay.brightness else { return false }
            guard isDown else { return true }
            let next = steppedLevel(level, up: key == .brightnessUp, fine: fine)
            guard BuiltInDisplay.setBrightness(next) else { return false }
            changes.send(.brightness(next))
            return true
        }
    }
}

/// Default output device volume, through public CoreAudio.
@MainActor
enum AudioOutput {
    private static var device: AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    /// 'vmvc': the virtual main volume, which also covers devices with only per-channel controls.
    private static let volumeSelector = AudioObjectPropertySelector(0x766D_7663)

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var a = address(selector)
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &a) && AudioObjectIsPropertySettable(device, &a, &settable) == noErr && settable.boolValue
    }

    /// Nil when the output has no adjustable volume (many HDMI and USB devices).
    static var volume: Double? {
        guard let device, isSettable(device, volumeSelector) else { return nil }
        var a = address(volumeSelector)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? Double(value) : nil
    }

    static func setVolume(_ level: Double) -> Bool {
        guard let device else { return false }
        var a = address(volumeSelector)
        var value = Float32(level)
        return AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    static var isMuted: Bool {
        guard let device else { return false }
        var a = address(kAudioDevicePropertyMute)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr && value != 0
    }

    static func setMuted(_ muted: Bool) -> Bool {
        guard let device, isSettable(device, kAudioDevicePropertyMute) else { return false }
        var a = address(kAudioDevicePropertyMute)
        var value = UInt32(muted ? 1 : 0)
        return AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}

/// Built-in display brightness. Apple has no public API on Apple silicon, so this looks up
/// the private DisplayServices calls at run time and reports nil if they're gone.
@MainActor
enum BuiltInDisplay {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    #if APP_STORE
    private static let get: Get? = nil
    private static let set: Set? = nil
    #else
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get: Get? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let set: Set? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }
    #endif

    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var brightness: Double? {
        guard let display, let get, set != nil else { return nil }
        var value: Float = 0
        return get(display, &value) == 0 ? Double(value) : nil
    }

    static func setBrightness(_ level: Double) -> Bool {
        guard let display, let set else { return false }
        return set(display, Float(level)) == 0
    }
}
