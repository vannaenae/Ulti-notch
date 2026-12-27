import AppKit
import CoreAudio
import NotchCore

/// Core Audio property access. Tells listeners "something changed"; they re-read what they need.
@MainActor
enum CoreAudio {
    static let changes = Broadcast<Void>()
    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Core Audio calls this on its own thread.
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { CoreAudio.changes.send(()) } }
        return noErr
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func watch(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        var a = address(selector, scope)
        AudioObjectAddPropertyListener(object, &a, listener, nil)
    }

    static func unwatch(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        var a = address(selector, scope)
        AudioObjectRemovePropertyListener(object, &a, listener, nil)
    }

    static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, default value: T) -> T {
        var a = address(selector, scope)
        var result = value
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &a, 0, nil, &size, &result) == noErr ? result : value
    }

    static func write<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope, _ value: T) -> Bool {
        var a = address(selector, scope)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(object, &a), AudioObjectIsPropertySettable(object, &a, &settable) == noErr, settable.boolValue else { return false }
        var value = value
        return AudioObjectSetPropertyData(object, &a, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var a = address(selector, kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static var devices: [AudioObjectID] { list(kAudioHardwarePropertyDevices) }

    /// Every app that has used sound, as Core Audio knows them.
    static var processes: [AudioObjectID] { list(kAudioHardwarePropertyProcessObjectList) }

    private static func list(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var a = address(selector, kAudioObjectPropertyScopeGlobal)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr ? ids : []
    }

    static func hasOutput(_ device: AudioObjectID) -> Bool {
        var a = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        var size = UInt32(0)
        return AudioObjectGetPropertyDataSize(device, &a, 0, nil, &size) == noErr && size > 0
    }
}

/// Notices Bluetooth headphones and speakers connecting. Uses the list of sound outputs,
/// so it needs no Bluetooth permission, and costs nothing between connections.
@MainActor
public final class HeadphonesService: ServiceLifecycle {
    public static let key = ServiceKey<HeadphonesService>("headphones")

    public struct Headphones: Equatable, Sendable {
        public var name: String
        /// Lowest of the two buds, 0...1. Nil when macOS doesn't know it.
        public var battery: Double?

        public init(name: String, battery: Double? = nil) {
            self.name = name
            self.battery = battery
        }
    }

    /// Sent on connection, then again once the battery level is known.
    public let connected = Broadcast<Headphones>()
    private var known: Set<String> = []
    private var subscription: Int?

    public init() {}

    public func start() {
        known = Set(current().keys)
        subscription = CoreAudio.changes.subscribe { [weak self] in self?.refresh() }
        CoreAudio.watch(CoreAudio.system, kAudioHardwarePropertyDevices)
    }

    public func stop() {
        CoreAudio.unwatch(CoreAudio.system, kAudioHardwarePropertyDevices)
        if let subscription { CoreAudio.changes.unsubscribe(subscription) }
        subscription = nil
    }

    private func current() -> [String: String] {
        var found: [String: String] = [:]
        for device in CoreAudio.devices where CoreAudio.hasOutput(device) {
            let transport = CoreAudio.read(device, kAudioDevicePropertyTransportType, default: UInt32(0))
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                  let uid = CoreAudio.string(device, kAudioDevicePropertyDeviceUID) else { continue }
            found[uid] = CoreAudio.string(device, kAudioObjectPropertyName) ?? "Headphones"
        }
        return found
    }

    private func refresh() {
        let now = current()
        let new = now.filter { !known.contains($0.key) }
        known = Set(now.keys)
        guard let name = new.values.first else { return }
        connected.send(Headphones(name: name))
        Task { [weak self] in
            // The level arrives a moment after the sound does.
            try? await Task.sleep(for: .seconds(1))
            guard let level = await Self.batteryLevel(of: name), let self, self.known.contains(where: { new[$0] != nil }) else { return }
            self.connected.send(Headphones(name: name, battery: level))
        }
    }

    // ponytail: asks Apple's own system_profiler, once per connection; no public API gives AirPods battery.
    private nonisolated static func batteryLevel(of name: String) async -> Double? {
        // The sandbox keeps system_profiler from seeing Bluetooth.
        guard !Edition.isAppStore else { return nil }
        return await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["-json", "SPBluetoothDataType"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return parseBattery(data, name: name)
        }.value
    }

    nonisolated static func parseBattery(_ data: Data, name: String) -> Double? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for section in sections {
            for device in section["device_connected"] as? [[String: Any]] ?? [] {
                guard let details = device[name] as? [String: Any] else { continue }
                let levels = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain"]
                    .compactMap { (details[$0] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "% ")) }
                    .compactMap(Double.init).filter { $0 > 0 }
                return levels.min().map { $0 / 100 }
            }
        }
        return nil
    }
}

/// Whether a meeting app is using the microphone, and a mute that works in every app because it
/// acts on the microphone itself. Never records, so it needs no Microphone permission.
@MainActor
public final class MicService: ServiceLifecycle {
    public static let key = ServiceKey<MicService>("mic")

    public struct State: Equatable, Sendable {
        /// In a call: a meeting app or a browser is listening.
        public var isLive = false
        public var isMuted = false
        public init(isLive: Bool = false, isMuted: Bool = false) {
            self.isLive = isLive
            self.isMuted = isMuted
        }
    }

    public private(set) var state = State()
    public let changes = Broadcast<State>()
    private var device = AudioObjectID(0)
    private var watched: Set<AudioObjectID> = []
    private var subscription: Int?
    private var quitObserver: (any NSObjectProtocol)?
    /// Set while our mute is on. `volume` is what to go back to on microphones without a mute switch.
    private var muted: (device: AudioObjectID, volume: Float32?)?
    /// The same volumes by the microphone's own ID, until they're back. One unplugged while muted
    /// returns with a new number, and macOS remembers that its volume was 0.
    private var volumes: [String: Float32] = [:]
    /// Muted during a call, so it ends with the call. Muted outside one, it stays until unmuted.
    private var endsWithCall = false
    /// The microphone has reported our mute, so a later "not muted" is someone else's doing.
    private var sawMuted = false

    public init() {}

    public func start() {
        subscription = CoreAudio.changes.subscribe { [weak self] in self?.refresh() }
        CoreAudio.watch(CoreAudio.system, kAudioHardwarePropertyDefaultInputDevice)
        CoreAudio.watch(CoreAudio.system, kAudioHardwarePropertyProcessObjectList)
        // Never leave the microphone muted behind the user's back.
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unmute() }
        }
        refresh()
    }

    public func stop() {
        unmute()
        CoreAudio.unwatch(CoreAudio.system, kAudioHardwarePropertyDefaultInputDevice)
        CoreAudio.unwatch(CoreAudio.system, kAudioHardwarePropertyProcessObjectList)
        for process in watched { CoreAudio.unwatch(process, kAudioProcessPropertyIsRunningInput) }
        watched = []
        follow(0)
        if let subscription { CoreAudio.changes.unsubscribe(subscription) }
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        subscription = nil
        quitObserver = nil
        state = State()
    }

    public func toggleMute() {
        endsWithCall = state.isLive
        if state.isMuted { unmute() } else { mute() }
        refresh()
    }

    /// Controls was switched off, and with it the only sign of a mute made outside a call.
    public func endLastingMute() {
        guard muted != nil, !endsWithCall else { return }
        unmute()
        refresh()
    }

    private func mute() {
        guard device != 0 else { return }
        sawMuted = false
        let input = kAudioObjectPropertyScopeInput
        if CoreAudio.write(device, kAudioDevicePropertyMute, scope: input, UInt32(1)) {
            muted = (device, nil)
        } else {
            let id = CoreAudio.string(device, kAudioDevicePropertyDeviceUID)
            var volume = CoreAudio.read(device, kAudioDevicePropertyVolumeScalar, scope: input, default: Float32(1))
            if volume == 0, let id, let before = volumes[id] { volume = before }
            if CoreAudio.write(device, kAudioDevicePropertyVolumeScalar, scope: input, Float32(0)) {
                muted = (device, volume)
                if let id { volumes[id] = volume }
            }
        }
    }

    private func unmute() {
        let input = kAudioObjectPropertyScopeInput
        if let muted, let volume = muted.volume {
            // Fails when it's unplugged. Then `refresh` does it once it's back.
            if CoreAudio.write(muted.device, kAudioDevicePropertyVolumeScalar, scope: input, volume),
               let id = CoreAudio.string(muted.device, kAudioDevicePropertyDeviceUID) { volumes[id] = nil }
        } else if let target = muted?.device ?? (state.isMuted ? device : nil) {
            _ = CoreAudio.write(target, kAudioDevicePropertyMute, scope: input, UInt32(0))
        }
        muted = nil
    }

    /// Gives a microphone its volume back that was unplugged while muted.
    private func restoreVolume() {
        guard muted == nil, !volumes.isEmpty, device != 0, let id = CoreAudio.string(device, kAudioDevicePropertyDeviceUID), let volume = volumes[id] else { return }
        let input = kAudioObjectPropertyScopeInput
        // Not 0: the user has set it since.
        if CoreAudio.read(device, kAudioDevicePropertyVolumeScalar, scope: input, default: Float32(0)) != 0
            || CoreAudio.write(device, kAudioDevicePropertyVolumeScalar, scope: input, volume) { volumes[id] = nil }
    }

    private func follow(_ next: AudioObjectID) {
        guard next != device else { return }
        if device != 0 {
            CoreAudio.unwatch(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput)
        }
        device = next
        if device != 0 {
            CoreAudio.watch(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput)
        }
    }

    /// Follows each meeting app, so joining a call shows even while dictation holds the microphone.
    private func isInMeeting() -> Bool {
        let apps = Set(CoreAudio.processes.filter { MeetingApps.contains(CoreAudio.string($0, kAudioProcessPropertyBundleID) ?? "") })
        for gone in watched.subtracting(apps) { CoreAudio.unwatch(gone, kAudioProcessPropertyIsRunningInput) }
        for new in apps.subtracting(watched) { CoreAudio.watch(new, kAudioProcessPropertyIsRunningInput) }
        watched = apps
        return apps.contains { CoreAudio.read($0, kAudioProcessPropertyIsRunningInput, default: UInt32(0)) != 0 }
    }

    private func refresh() {
        let current = CoreAudio.read(CoreAudio.system, kAudioHardwarePropertyDefaultInputDevice, default: AudioObjectID(0))
        // Muted, then switched microphone: give the old one back and stay muted on the new one.
        let carriesMute = muted != nil && current != device
        if carriesMute { unmute() }
        follow(current)
        if carriesMute { mute() }
        restoreVolume()

        let isLive = isInMeeting() && device != 0
        // The call ended: hand the microphone back working.
        if !isLive, endsWithCall, muted != nil { unmute() }
        let switchedOff = device != 0 && CoreAudio.read(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput, default: UInt32(0)) != 0
        if switchedOff { sawMuted = true } else if sawMuted, let ours = muted, ours.device == device, ours.volume == nil { muted = nil }
        let next = State(isLive: isLive, isMuted: switchedOff || muted != nil)
        guard next != state else { return }
        state = next
        changes.send(next)
    }
}
