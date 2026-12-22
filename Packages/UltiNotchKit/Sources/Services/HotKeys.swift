import Carbon.HIToolbox
import NotchCore

/// Key combinations that work in every app. Carbon's call is old but still the only one that
/// needs no permission.
@MainActor
public final class HotKeys {
    private var actions: [UInt32: @MainActor () -> Void] = [:]
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    public init() {}

    /// Returns the ones macOS refused.
    @discardableResult
    public func set(_ shortcuts: [(Shortcut, @MainActor () -> Void)]) -> [Shortcut] {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        actions = [:]
        if handler == nil, !shortcuts.isEmpty { install() }
        var refused: [Shortcut] = []
        for (index, (shortcut, action)) in shortcuts.enumerated() {
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers.rawValue, EventHotKeyID(signature: 0x554C_5449, id: id), GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered.append(ref)
                actions[id] = action
            } else {
                refused.append(shortcut)
            }
        }
        return refused
    }

    private func install() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Lives as long as the app, so the unretained pointer stays good.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                                 MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue(), number = id.id
            MainActor.assumeIsolated { keys.actions[number]?() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
