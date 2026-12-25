import Sparkle

/// Updates come from the feed named in Info.plist. A build without one, such as a local build, does not look for updates.
enum Updates {
    static let controller: SPUStandardUpdaterController? = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil
        ? nil : SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }
    static func check() { controller?.checkForUpdates(nil) }

    static var automatic: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue; controller?.updater.automaticallyDownloadsUpdates = newValue }
    }
}
