/// Apps people hold calls in, by the start of their bundle ID so helper processes count too.
/// Dictation and note-taking apps also use the microphone, and are left out on purpose.
// ponytail: a browser counts whenever it uses the microphone; macOS doesn't say for which site.
public enum MeetingApps {
    private static let prefixes = [
        "us.zoom.", "com.microsoft.teams", "com.apple.FaceTime", "com.apple.avconferenced", "com.tinyspeck.slackmacgap",
        "com.hnc.Discord", "com.cisco.", "Cisco-Systems.", "net.whatsapp.", "com.skype.", "ru.keepcoder.Telegram",
        "org.telegram.", "org.whispersystems.signal", "com.ringcentral.", "com.logmein.", "app.tuple.",
        "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit", "company.thebrowser.", "com.microsoft.edgemac",
        "com.brave.Browser", "org.mozilla.", "com.operasoftware.", "com.vivaldi.",
    ].map { $0.lowercased() }

    public static func contains(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return prefixes.contains { id.hasPrefix($0) }
    }
}
