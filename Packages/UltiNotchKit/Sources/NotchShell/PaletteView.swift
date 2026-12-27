import NotchModuleKit
import SwiftUI

/// Something the command palette can do.
public struct PaletteItem: Identifiable {
    public let id: String
    public let title: String
    public let detail: String
    public let keywords: [String]
    public let symbol: String
    public let run: @MainActor () -> Void

    public init(id: String, title: String, detail: String = "", keywords: [String] = [], symbol: String, run: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.detail = detail
        self.keywords = keywords
        self.symbol = symbol
        self.run = run
    }
}

/// Type a few letters, press Return.
struct PaletteView: View {
    let items: [PaletteItem]
    let onRun: (PaletteItem) -> Void
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var isFocused: Bool

    private var matches: [PaletteItem] {
        guard !query.isEmpty else { return items }
        return items.enumerated()
            .compactMap { i, item in paletteRank(query, title: item.title, keywords: item.keywords + [item.detail]).map { (item, $0, i) } }
            .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
            .map(\.0)
    }

    var body: some View {
        let matches = matches
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                TextField("What do you want to do?", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 14))
                    .focused($isFocused)
                    .onSubmit { if matches.indices.contains(selected) { onRun(matches[selected]) } }
                    .onKeyPress(.downArrow) { move(1, matches.count) }
                    .onKeyPress(.upArrow) { move(-1, matches.count) }
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            if matches.isEmpty {
                Text("Nothing matches").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 1) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { i, item in
                                row(item, isSelected: i == selected).onTapGesture { onRun(item) }
                            }
                        }
                    }
                    .onChange(of: selected) { if matches.indices.contains(selected) { proxy.scrollTo(matches[selected].id) } }
                }
            }
        }
        .onChange(of: query) { selected = 0 }
        .onAppear { isFocused = true }
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        selected = min(max(selected + step, 0), max(count - 1, 0))
        return .handled
    }

    private func row(_ item: PaletteItem, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol).font(.system(size: 11)).frame(width: 18)
            Text(item.title).font(.system(size: 12, weight: .medium))
            Spacer(minLength: 6)
            Text(item.detail).font(.system(size: 10.5)).foregroundStyle(.white.opacity(isSelected ? 0.85 : 0.45))
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? Color.islandAccent : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
