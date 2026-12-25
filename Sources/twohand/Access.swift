import AppKit

/// Permission to move windows and read hotkeys. macOS 27.3 moved it from Accessibility to "System & App Protection
/// Override", where the user adds the app and chooses between all apps and some apps. Twohand needs all of them.
enum Access {
    static var allowed: Bool { check(prompt: false) }

    static let name: String = {
        if isOverride { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }()
    /// macOS 27.3 shows no prompt of its own, so the user needs to know what to do on the page.
    static let steps = isOverride
        ? "In System Settings, click +, choose Twohand, then Override System Protections. Click OK on each item, then Allow."
        : "In System Settings, turn on Twohand."
    private static var isOverride: Bool { if #available(macOS 27.3, *) { true } else { false } }

    /// Puts Twohand in the list, or on macOS 27.3 under + for a few minutes. Often shows nothing.
    static func prompt() { _ = check(prompt: true) }

    static func ask() { prompt(); openPage() }

    /// This address opens the right page on every version, whatever the page is called there.
    static func openPage() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private static func check(prompt: Bool) -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        // Without these, macOS 27.3 also says yes when only some apps are allowed. Older versions and SDKs do not have them.
        if let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier"), let all = constant("kAXTrustedCheckTargetAllApplications") {
            options[target] = all
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private static func constant(_ name: String) -> String? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)?.load(as: CFString.self) as String? // -2 is RTLD_DEFAULT
    }
}
