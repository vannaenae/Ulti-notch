import AppKit
import ImageIO
import NotchCore
import SwiftUI

/// Recent clipboard history, held in memory only (nothing written to disk, nothing sent anywhere).
/// Copies that password managers mark as concealed or transient are never stored.
@MainActor
public final class ClipboardService: ServiceLifecycle {
    public static let key = ServiceKey<ClipboardService>("clipboard")

    public enum Kind: String, Sendable { case text, link, color, image }

    public struct Item: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public var kind: Kind
        public var text: String?
        public var imageData: Data?
        public var imageType: String?
        public var date: Date
        public var isPinned = false

        public init(kind: Kind, text: String? = nil, imageData: Data? = nil, imageType: String? = nil, date: Date = Date()) {
            self.kind = kind
            self.text = text
            self.imageData = imageData
            self.imageType = imageType
            self.date = date
        }
    }

    public private(set) var items: [Item] = []
    public let changes = Broadcast<[Item]>()
    private var timer: Timer?
    private var screens: ScreenSleep?
    private var lastChangeCount = 0
    /// How many unpinned copies to keep. A lower number applies at the next copy.
    public static let limit = NumberSetting("clipboard.limit", 50)

    /// Nothing is kept until the user has read what this does and said yes.
    public static let agreed = NumberSetting("clipboard.agreed", 0)
    /// Unpinned copies go after this many hours. 0 keeps them until UltiNotch quits.
    public static let hours = NumberSetting("clipboard.hours", 24)
    /// Leaves out text that looks like a password but isn't marked as one.
    public static let skipsSecrets = NumberSetting("clipboard.skipsSecrets", 1)

    private var settings: SettingsObserver?
    private var isAsleep = false
    private var expiry: Task<Void, Never>?

    public init() {}

    public func start() {
        // Nobody copies with the screens off, and the Mac can stay awake like that all night.
        screens = ScreenSleep { [weak self] isAsleep in
            self?.isAsleep = isAsleep
            self?.update()
        }
        settings = SettingsObserver { [weak self] in self?.update() }
        update()
    }

    /// Off means off: no looking, and nothing left of what was kept.
    private func update() {
        let isOn = Self.agreed.value != 0
        if !isOn { deleteEverything() }
        if isOn, timer == nil, !isAsleep {
            // What was copied before the user agreed isn't kept.
            if !wasOn { lastChangeCount = NSPasteboard.general.changeCount }
            setPolling(true)
        } else if !isOn || isAsleep, timer != nil {
            setPolling(false)
        }
        wasOn = isOn
        trim()
    }

    private var wasOn = false

    private func setPolling(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        // Something may have been copied just before the screens went off.
        poll()
        // ponytail: macOS has no clipboard-change notification; checking a counter twice a
        // second is the standard approach and costs effectively nothing.
        let next = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        next.tolerance = 0.25
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    public func stop() {
        screens?.stop()
        screens = nil
        settings = nil
        isAsleep = false
        wasOn = false
        setPolling(false)
        deleteEverything()
    }

    private func deleteEverything() {
        expiry?.cancel()
        guard !items.isEmpty else { return }
        items = []
        changes.send(items)
    }

    public func copy(_ item: Item) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let text = item.text {
            pasteboard.setString(text, forType: .string)
        } else if let data = item.imageData, let type = item.imageType {
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        lastChangeCount = pasteboard.changeCount
        moveToTop(item.id)
    }

    /// Rewrites the text on the clipboard, dropping its fonts and colours. False if there's
    /// no text, or `change` can't make sense of it.
    public func rewrite(_ change: (String) -> String?) -> Bool {
        let pasteboard = NSPasteboard.general
        guard let text = pasteboard.string(forType: .string), let new = change(text) else { return false }
        // Leave lastChangeCount alone: the result belongs in the history too, unless it's a secret.
        let secrets = (pasteboard.types ?? []).filter { ClipboardRules.secretTypes.contains($0.rawValue) }
        pasteboard.clearContents()
        pasteboard.setString(new, forType: .string)
        for type in secrets { pasteboard.setString("", forType: type) }
        return true
    }

    /// False when there are too many pins, or too many pinned pictures: pins never go by themselves.
    @discardableResult
    public func togglePin(_ item: Item) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return false }
        if !items[i].isPinned {
            let pins = items.filter(\.isPinned)
            let bytes = pins.reduce(items[i].imageData?.count ?? 0) { $0 + ($1.imageData?.count ?? 0) }
            guard pins.count < ClipboardRules.mostPins, items[i].imageData == nil || bytes <= ClipboardRules.allPictures else { return false }
        }
        items[i].isPinned.toggle()
        trim()
        changes.send(items)
        return true
    }

    /// Deletes for good. Copies only ever live in `items`, so once they're out of it no copy is left.
    public func clear(keepsPinned: Bool = true) {
        items = keepsPinned ? items.filter(\.isPinned) : []
        changes.send(items)
    }

    public enum Access: Sendable { case allowed, asksEveryTime, blocked }

    /// Newer versions of macOS can ask before each read, or refuse without saying so.
    public static var access: Access {
        guard #available(macOS 15.4, *) else { return .allowed }
        switch NSPasteboard.general.accessBehavior {
        case .alwaysDeny: return .blocked
        case .ask: return .asksEveryTime
        default: return .allowed
        }
    }

    public static func openAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") { NSWorkspace.shared.open(url) }
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        // The counter moves when an app empties the clipboard, a moment before it fills it. Look again.
        guard !types.isEmpty else { return }
        lastChangeCount = pasteboard.changeCount
        guard let item = Self.read(pasteboard) else { return }
        insert(item)
    }

    func insert(_ item: Item) {
        if let text = item.text, let i = items.firstIndex(where: { $0.text == text }) {
            var existing = items.remove(at: i)
            existing.date = item.date
            items.insert(existing, at: 0)
        } else {
            items.insert(item, at: 0)
        }
        trim()
        changes.send(items)
    }

    /// Keeps every pinned item, plus the newest others up to the limits. Comes back when the next one is too old.
    private func trim(now: Date = Date()) {
        let limit = Self.limit.value, hours = Self.hours.value
        var kept = 0, imageBytes = 0
        let new = items.filter { item in
            if item.isPinned { return true }
            if ClipboardRules.isExpired(item.date, hours: hours, now: now) { return false }
            imageBytes += item.imageData?.count ?? 0
            // Pictures are big, so the oldest go once they pass 100 MB together. Text stays.
            guard kept < limit, item.imageData == nil || imageBytes <= ClipboardRules.allPictures else { return false }
            kept += 1
            return true
        }
        if new.count != items.count {
            items = new
            changes.send(items)
        }
        expiry?.cancel()
        guard hours > 0, let oldest = items.filter({ !$0.isPinned }).map(\.date).min() else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, oldest.addingTimeInterval(Double(hours) * 3600).timeIntervalSinceNow)), tolerance: .seconds(30))
            if !Task.isCancelled { self?.trim() }
        }
    }

    private func moveToTop(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: i)
        item.date = Date()
        items.insert(item, at: 0)
        changes.send(items)
    }

    /// For dragging out. The data itself goes along, so no file is left behind anywhere.
    public nonisolated static func dragged(_ item: Item) -> NSItemProvider {
        if let data = item.imageData, let type = item.imageType {
            let provider = NSItemProvider()
            provider.suggestedName = "Copied picture"
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { done in
                done(data, nil)
                return nil
            }
            return provider
        }
        let text = item.text ?? ""
        guard item.kind == .link, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return NSItemProvider(object: text as NSString) }
        let provider = NSItemProvider(object: url as NSURL)
        provider.registerObject(text as NSString, visibility: .all)
        return provider
    }

    /// Small enough for a card, without ever unpacking the whole picture.
    public nonisolated static func thumbnail(_ data: Data) async -> Image? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 320,
              ] as CFDictionary) else { return nil }
        return Image(decorative: small, scale: 2)
    }

    /// Whether it's watching for copies at all.
    var isLooking: Bool { timer != nil }

    /// Nil when it's marked as secret, looks like a password, is too big or is nothing we can show.
    static func read(_ pasteboard: NSPasteboard) -> Item? {
        guard ClipboardRules.secretTypes.isDisjoint(with: (pasteboard.types ?? []).map(\.rawValue)) else { return nil }
        if let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard text.utf8.count <= ClipboardRules.longestText, skipsSecrets.value == 0 || !ClipboardRules.looksSecret(text) else { return nil }
            return Item(kind: classify(text), text: text)
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), data.count <= ClipboardRules.largestPicture {
                return Item(kind: .image, imageData: data, imageType: type.rawValue)
            }
        }
        return nil
    }

    nonisolated static func classify(_ text: String) -> Kind {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.range(of: #"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#, options: .regularExpression) != nil {
            return .color
        }
        if !t.contains(where: \.isWhitespace), let url = URL(string: t),
           let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil {
            return .link
        }
        return .text
    }
}
