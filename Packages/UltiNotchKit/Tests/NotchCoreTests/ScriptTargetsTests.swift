import Foundation
import Testing

/// The scripts that try the built app once clicked at fixed places, and hit another window that was
/// in front. They go by name now, and this keeps it that way without a Mac to click on.
struct ScriptTargetsTests {
    private static let root: URL = {
        var folder = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
        repeat { folder.deleteLastPathComponent() } while folder.path != "/" && !FileManager.default.fileExists(atPath: folder.appendingPathComponent("scripts/ci").path)
        return folder
    }()

    private func text(in folder: String, _ type: String) throws -> [(name: String, text: String)] {
        let base = Self.root.appendingPathComponent(folder)
        let files = try #require(FileManager.default.enumerator(atPath: base.path)).compactMap { $0 as? String }.filter { $0.hasSuffix(type) }
        try #require(!files.isEmpty)
        return try files.map { ($0, try String(contentsOf: base.appendingPathComponent($0), encoding: .utf8)) }
    }

    /// `@name` where the mouse goes, and `tap name`.
    private func targets(_ script: String) -> [String] {
        script.matches(of: #/(?:[ "]@|tap )([a-zA-Z]+(?:\.[\w$-]+)+)/#).map { String($0.output.1) }
    }

    @Test func everyNameIsInTheApp() throws {
        var names: Set<String> = [], starts: [String] = []
        for file in try text(in: "Packages/UltiNotchKit/Sources", ".swift") + text(in: "App", ".swift") {
            for match in file.text.matches(of: #/accessibilityIdentifier\("([^"]+)"\)/#) {
                let name = String(match.output.1)
                // "clipboard.card.\(place)" fits any place.
                if let open = name.range(of: "\\(") { starts.append(String(name[..<open.lowerBound])) } else { names.insert(name) }
            }
        }
        var found = 0
        for script in try text(in: "scripts/ci", ".sh") {
            for target in targets(script.text) {
                found += 1
                #expect(names.contains(target) || starts.contains { target.hasPrefix($0) && target.count > $0.count }, "\(script.name): \(target)")
            }
        }
        #expect(found > 20)
        #expect(!starts.contains(""))
    }

    /// Only our own helper window, whose place is read first, and the notch itself may be pointed at by numbers.
    @Test func nothingInTheAppIsClickedByPlace() throws {
        for script in try text(in: "scripts/ci", ".sh") {
            for line in script.text.split(separator: "\n") {
                #expect(!line.contains(#/\./drag r?click (\$\(\(C|\$C |\d|\$\(osascript)/#), "\(script.name): \(line)")
                #expect(!line.contains(#/\./drag drag .*\$\(\(C[+-]/#), "\(script.name): \(line)")
            }
        }
    }
}
