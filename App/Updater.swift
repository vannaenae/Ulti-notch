import Foundation
#if APP_STORE

/// The App Store updates this edition.
@MainActor
final class Updater {
    let isAvailable = false
    var checksAutomatically = false
    func checkNow() {}
}
#else
import Sparkle

/// Automatic updates. Does nothing in builds without an update key (local and CI builds),
/// so those never try to replace themselves.
@MainActor
final class Updater {
    private let controller: SPUStandardUpdaterController?

    init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        controller = key.isEmpty ? nil : SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    var isAvailable: Bool { controller != nil }

    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkNow() { controller?.checkForUpdates(nil) }
}
#endif
