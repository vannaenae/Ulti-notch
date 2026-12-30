import AppKit
import NotchModuleKit
import Observation
import SwiftUI

/// A script that scrolls right under the camera, so reading it looks like looking at people.
@MainActor
@Observable
public final class PrompterModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.prompter",
        name: "Prompter",
        summary: "Your script scrolls under the camera while you record or present. It stays on this Mac, in a plain text file.",
        symbolName: "text.alignleft",
        commands: [
            CommandDescriptor(id: "open", title: "Open the prompter", keywords: ["script", "teleprompter", "present", "record"], symbolName: "text.alignleft"),
            CommandDescriptor(id: "play", title: "Start or pause the prompter", keywords: ["script", "teleprompter"], symbolName: "playpause.fill"),
        ]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { PrompterModule() }
    }

    static let speed = NumberSetting("prompter.speed", 130)
    static let size = NumberSetting("prompter.size", 22)
    static let mirrored = NumberSetting("prompter.mirrored", 0)
    static let sizes = 14...36

    /// Saved the way the quick note is.
    let script: NoteModule
    private(set) var place = Prompter()
    /// The script fills the page instead of the editor.
    private(set) var isReading = false
    /// From the first start until the page goes, the editor included: news let go while the notch is open would pass unseen.
    @ObservationIgnored private var keepsNewsBack = false { didSet { if keepsNewsBack != oldValue { onReading?(keepsNewsBack) } } }
    /// Set by the app: the notch keeps other news back meanwhile.
    @ObservationIgnored public var onReading: (@MainActor (Bool) -> Void)?
    /// Opens the page. Set by the app.
    @ObservationIgnored public var openPage: (@MainActor () -> Void)?
    @ObservationIgnored private var ending: Task<Void, Never>?
    /// Nobody touches the Mac while they read aloud, and the screen shouldn't go dark for it.
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    @ObservationIgnored private var startsWhenLaidOut = false

    public init(file: URL = .applicationSupportDirectory.appending(path: "Ulti Notch/script.txt")) { script = NoteModule(file: file) }

    public func activate(context: ModuleContext) async throws { try await script.activate(context: context) }

    public func deactivate() async {
        leave()
        await script.deactivate()
        onReading = nil
        openPage = nil
    }

    public var isRunning: Bool { place.isRunning }

    public func perform(command id: String) async {
        switch id {
        case "open": openPage?()
        case "play":
            if isReading { return toggle() }
            openPage?()
            start()
        default: break
        }
    }

    /// Shows the script. It moves as soon as it's broken into lines, which needs the page's width.
    func start() {
        guard !script.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        startsWhenLaidOut = true
        place = Prompter(speed: Double(Self.speed.value))
        isReading = true
        keepsNewsBack = true
        // No page came up to read it on. Don't keep news back for nothing.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.startsWhenLaidOut == true { self?.leave() }
        }
    }

    func layOut(width: Double) {
        let font = NSFont.systemFont(ofSize: CGFloat(Self.size.value), weight: .semibold)
        place.setLines(Prompter.wrap(script.text, width: width) { Double(($0 as NSString).size(withAttributes: [.font: font]).width) }, at: Date())
        if startsWhenLaidOut { play() } else { waitForTheEnd() }
        startsWhenLaidOut = false
    }

    func toggle() { place.isRunning ? pause() : play() }

    private func play() {
        place.play(at: Date())
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Prompter") }
        waitForTheEnd()
    }

    func pause() {
        place.pause(at: Date())
        ending?.cancel()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    func restart() {
        place.restart(at: Date())
        waitForTheEnd()
    }

    func setSpeed(_ speed: Int) {
        place.setSpeed(Double(speed), at: Date())
        UserDefaults.standard.set(Int(place.speed), forKey: Self.speed.key)
        waitForTheEnd()
    }

    /// Each display has a notch that can show this page. One closing mustn't stop what's read on another.
    @ObservationIgnored private var pages = 0

    func pageShown() { pages += 1 }

    func pageGone() {
        pages = max(0, pages - 1)
        if pages == 0 { leave() }
    }

    /// Nobody can read it any more.
    func leave() {
        close()
        keepsNewsBack = false
    }

    /// Back to the editor.
    func close() {
        pause()
        startsWhenLaidOut = false
        isReading = false
    }

    private func waitForTheEnd() {
        ending?.cancel()
        guard place.isRunning else { return }
        ending = Task { [weak self] in
            guard let left = self?.place.secondsLeft(at: Date()) else { return }
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { self?.pause() }
        }
    }

    public func expandedView() -> AnyView? { AnyView(PrompterView(module: self)) }
}

struct PrompterView: View {
    let module: PrompterModule
    @AppStorage(PrompterModule.speed.key) private var speed = PrompterModule.speed.standard
    @AppStorage(PrompterModule.size.key) private var size = PrompterModule.size.standard
    @AppStorage(PrompterModule.mirrored.key) private var isMirrored = false
    @State private var isHovering = false

    var body: some View {
        // Not a Group: that would hand onDisappear to each half, and starting would close it again.
        ZStack {
            if module.isReading {
                Script(module: module, size: CGFloat(size), isMirrored: isMirrored)
                    .overlay(alignment: .bottom) { reading.opacity(isHovering || !module.isRunning ? 1 : 0).animation(.easeOut(duration: 0.15), value: isHovering) }
                    .contentShape(Rectangle())
                    .onHover { isHovering = $0 }
            } else {
                VStack(spacing: 5) {
                    NoteView(module: module.script, prompt: "Paste or type what you want to say", name: "Script")
                    HStack(spacing: 10) {
                        Button("Start") { module.start() }.buttonStyle(PillStyle(tint: .islandAccent)).disabled(module.script.text.isEmpty)
                        Spacer(minLength: 0)
                        speedControl
                        change("Text size", "\(size) pt", by: 2) { size = min(max(size + $0, PrompterModule.sizes.lowerBound), PrompterModule.sizes.upperBound) }
                        mirror
                    }
                }
            }
        }
        .onAppear { module.pageShown() }
        // Closed, or another page.
        .onDisappear { module.pageGone() }
    }

    private var reading: some View {
        HStack(spacing: 4) {
            IslandButton(module.isRunning ? "pause.fill" : "play.fill", label: module.isRunning ? "Pause" : "Go on", size: 12) { module.toggle() }
            IslandButton("backward.end.fill", label: "From the start", size: 12) { module.restart() }
            speedControl
            mirror
            IslandButton("pencil", label: "Edit the script", size: 12) { module.close() }
        }
        .padding(.horizontal, 6)
        .background(Capsule().fill(.black.opacity(0.85)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
    }

    private var speedControl: some View {
        change("Words a minute", "\(speed) wpm", by: 10) { module.setSpeed(speed + $0) }
    }

    private var mirror: some View {
        IslandButton("arrow.left.and.right.righttriangle.left.righttriangle.right", label: isMirrored ? "Stop mirroring" : "Mirror, for glass in front of a camera", size: 11) { isMirrored.toggle() }
            .foregroundStyle(isMirrored ? Color.islandAccent : .white)
    }

    private func change(_ name: String, _ value: String, by step: Int, _ action: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            IslandButton("minus", label: "\(name): less", size: 9) { action(-step) }
            Text(value).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.7)).frame(minWidth: 44)
            IslandButton("plus", label: "\(name): more", size: 9) { action(step) }
        }
        .buttonRepeatBehavior(.enabled)
    }
}

/// Only the few lines in view exist, however long the script is.
private struct Script: View {
    let module: PrompterModule
    let size: CGFloat
    let isMirrored: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Layout: Equatable { var width: CGFloat, size: CGFloat }

    var body: some View {
        GeometryReader { geo in
            let height = size * 1.3
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !module.isRunning)) { context in
                let exact = module.place.line(at: module.isRunning ? context.date : Date())
                // Whole lines at a time for people who don't want things to move.
                let line = reduceMotion ? exact.rounded(.down) : exact
                let first = max(0, Int(line) - 1), last = min(module.place.lines.count, Int(line) + Int(geo.size.height / height) + 2)
                ZStack(alignment: .top) {
                    ForEach(first..<max(first, last), id: \.self) { i in
                        Text(module.place.lines[i]).font(.system(size: size, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.9)
                            .foregroundStyle(.white.opacity(Double(i) + 1 < line + 0.5 ? 0.4 : 1))
                            .frame(maxWidth: .infinity).frame(height: height)
                            .offset(y: (CGFloat(i) - line) * height)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
            }
            .clipped()
            .task(id: Layout(width: geo.size.width, size: size)) { module.layOut(width: geo.size.width) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Prompter")
        .accessibilityValue(module.isRunning ? "Running" : "Paused")
    }
}
