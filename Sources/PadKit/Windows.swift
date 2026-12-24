import AppKit
import ApplicationServices

/// Private, but the only way to match an Accessibility window to its picture.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

public struct WindowInfo {
    public let element: AXUIElement
    public let title: String
}

/// Window control through the public Accessibility API. Calls can block on a slow app, so keep them off the main thread.
public enum Windows {
    static func app(_ pid: pid_t) -> AXUIElement {
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 1)
        return a
    }

    static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    public static func focused(pid: pid_t) -> AXUIElement? {
        guard let v = value(app(pid), kAXFocusedWindowAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// Front window first.
    public static func list(pid: pid_t) -> [WindowInfo] {
        let all = value(app(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
        return all.compactMap { w in
            guard value(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
            let title = value(w, kAXTitleAttribute) as? String ?? ""
            return WindowInfo(element: w, title: title.isEmpty ? "Untitled" : title)
        }
    }

    public static func id(_ w: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(w, &id) == .success && id != 0 ? id : nil
    }

    private static func onScreen() -> [(id: CGWindowID, pid: pid_t, frame: CGRect)] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return info.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let id = w[kCGWindowNumber as String] as? CGWindowID, let box = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: box), frame.width > 100, frame.height > 100 else { return nil }
            return (id, pid, frame)
        }
    }

    /// Frames of every other window on this desktop, front first.
    public static func others(than w: AXUIElement) -> [CGRect] {
        let own = id(w)
        return onScreen().filter { $0.id != own }.map(\.frame)
    }

    /// Normal windows you can see on this screen, front first. Ones mostly covered by a single window are left out.
    public static func visible(on screen: CGRect) -> [(window: AXUIElement, frame: CGRect)] {
        func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
        let all = onScreen()
        var elements: [pid_t: [CGWindowID: AXUIElement]] = [:]
        return all.enumerated().compactMap { i, w in
            guard area(w.frame.intersection(screen)) > 0.5 * area(w.frame),
                  !all[..<i].contains(where: { area($0.frame.intersection(w.frame)) > 0.5 * area(w.frame) }) else { return nil }
            if elements[w.pid] == nil { elements[w.pid] = Dictionary(list(pid: w.pid).compactMap { e in id(e.element).map { ($0, e.element) } }, uniquingKeysWith: { a, _ in a }) }
            guard let e = elements[w.pid]?[w.id], value(e, "AXFullScreen") as? Bool != true else { return nil }
            return (e, w.frame)
        }
    }

    /// Open apps, most recently used first, each with its front window if one is on this desktop.
    public static func apps() -> [(app: NSRunningApplication, window: CGWindowID?)] {
        var order: [pid_t] = [], front: [pid_t: CGWindowID] = [:]
        for w in onScreen() where front[w.pid] == nil { order.append(w.pid); front[w.pid] = w.id }
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return open.enumerated().sorted { (rank[$0.element.processIdentifier] ?? 1000 + $0.offset) < (rank[$1.element.processIdentifier] ?? 1000 + $1.offset) }
            .map { ($0.element, front[$0.element.processIdentifier]) }
    }

    public static func activate(_ a: NSRunningApplication) {
        a.unhide()
        AXUIElementSetAttributeValue(app(a.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        a.activate()
    }

    public static func frame(_ w: AXUIElement) -> CGRect? {
        guard let p = value(w, kAXPositionAttribute), let s = value(w, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    @discardableResult
    public static func setFrame(_ w: AXUIElement, _ f: CGRect) -> Bool {
        var origin = f.origin, size = f.size
        let p = AXValueCreate(.cgPoint, &origin)!, s = AXValueCreate(.cgSize, &size)!
        // Size twice: macOS clamps the first resize to the screen space at the old position.
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, s)
        let moved = AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, p)
        let sized = AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, s)
        return moved == .success && sized == .success
    }

    /// Like `setFrame`, but an app that refuses to go that small is shifted to stay on `screen`.
    public static func place(_ w: AXUIElement, _ f: CGRect, on screen: CGRect) -> CGRect? {
        guard setFrame(w, f), var got = frame(w) else { return nil }
        let x = max(screen.minX, min(got.minX, screen.maxX - got.width))
        let y = max(screen.minY, min(got.minY, screen.maxY - got.height))
        if x != got.minX || y != got.minY {
            got.origin = CGPoint(x: x, y: y)
            var origin = got.origin
            AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        }
        return got
    }

    /// Fills `area`, unless the window is a dialog, in macOS full screen, or cannot grow that much. Returns true if it filled.
    public static func fill(_ w: AXUIElement, _ area: CGRect) -> Bool {
        var canResize = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &canResize)
        guard canResize.boolValue, value(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              value(w, "AXFullScreen") as? Bool != true, let old = frame(w) else { return false }
        guard setFrame(w, area), let got = frame(w), area.width - got.width < 40, area.height - got.height < 40 else {
            setFrame(w, old)
            return false
        }
        return true
    }

    public static func focus(_ w: AXUIElement, pid: pid_t) {
        if value(w, kAXMinimizedAttribute) as? Bool == true {
            AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        if let app = NSRunningApplication(processIdentifier: pid) { activate(app) }
    }
}
