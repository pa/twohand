import ScreenCaptureKit

/// Pictures of windows for the cards. Needs Screen Recording access. Pictures stay in memory and are never saved.
public enum Previews {
    public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Calls `found` on the main queue as each picture arrives.
    public static func load(_ ids: [CGWindowID], found: @escaping (CGWindowID, CGImage) -> Void) {
        guard allowed, !ids.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
            let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            await withTaskGroup(of: Void.self) { group in
                for w in ids.compactMap({ windows[$0] }) where w.frame.width > 1 && w.frame.height > 1 {
                    group.addTask {
                        let c = SCStreamConfiguration(), scale = min(2, 900 / max(w.frame.width, w.frame.height))
                        c.width = Int(w.frame.width * scale); c.height = Int(w.frame.height * scale)
                        c.showsCursor = false; c.ignoreShadowsSingleWindow = true
                        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c) else { return }
                        await MainActor.run { found(w.windowID, image) }
                    }
                }
            }
        }
    }
}
