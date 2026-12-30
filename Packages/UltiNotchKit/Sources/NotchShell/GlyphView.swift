import NotchModuleKit
import SwiftUI

extension Tint {
    @MainActor var color: Color {
        switch self {
        case .primary: Color.white
        case .secondary: Color.white.opacity(0.6)
        case .accent: Color.islandAccent
        case .positive: Color.green
        case .warning: Color.orange
        case .critical: Color.red
        }
    }
}

/// Renders a module's declarative compact content.
struct GlyphView: View {
    let glyph: Glyph
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch glyph {
        case .none:
            Color.clear
        case .symbol(let name, let tint):
            Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint.color)
        case .text(let text, let tint):
            Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .minimumScaleFactor(0.7).lineLimit(1).foregroundStyle(tint.color)
        case .progress(let fraction, let tint):
            Ring(fraction: fraction, tint: tint)
        case .ring(let start, let end, let tint):
            TimelineView(CountdownSchedule(start: start, end: end)) { context in
                Ring(fraction: Countdown.left(at: context.date, from: start, to: end), tint: tint)
                    .opacity(!reduceMotion && Countdown.isDimmed(at: context.date, to: end) ? 0.55 : 1)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: Countdown.isDimmed(at: context.date, to: end))
            }
        case .level(let fraction, let tint):
            let value = max(0, min(1, fraction))
            Capsule().fill(Color.white.opacity(0.22))
                .overlay(alignment: .leading) { Capsule().fill(tint.color).frame(width: 48 * value) }
                .clipShape(Capsule())
                .frame(width: 48, height: 5)
                .animation(.spring(duration: 0.2), value: value)
        case .artwork:
            // Modules with artwork draw it themselves through `compactView`.
            Image(systemName: "music.note").foregroundStyle(Color.white)
        case .equalizer(let isPlaying):
            EqualizerView(isPlaying: isPlaying)
        case .elapsed(let date, let tint):
            // macOS counts it up, so nothing here wakes for it.
            Text(timerInterval: date...date.addingTimeInterval(86_400), countsDown: false).multilineTextAlignment(.center)
                .font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(tint.color)
        case .caption(let title, let detail, let tint):
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 9.5, weight: .bold)).foregroundStyle(tint.color)
                Text(detail).font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.7)).truncationMode(.tail)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.trailing, 4)
        case .countdown(let date, let tint):
            // A fixed range stops at 0:00 instead of counting back up.
            Text(timerInterval: Date.now...max(date, .now), countsDown: true).multilineTextAlignment(.center).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(tint.color)
        }
    }
}

private struct Ring: View {
    let fraction: Double
    let tint: Tint

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(tint.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 14, height: 14)
    }
}

private struct CountdownSchedule: TimelineSchedule {
    let start: Date, end: Date

    func entries(from now: Date, mode: TimelineScheduleMode) -> [Date] { Countdown.redraws(after: now, from: start, to: end) }
}
