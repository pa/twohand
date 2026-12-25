import AppKit

/// A trackpad with a finger on it. macOS colors it to suit the menu bar.
enum MenuIcon {
    static let image: NSImage = {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let pad = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 3.25, width: 14.5, height: 11.5), xRadius: 3, yRadius: 3)
            pad.lineWidth = 1.5
            pad.stroke()
            NSBezierPath(ovalIn: NSRect(x: 4.5, y: 8.5, width: 4, height: 4)).fill()
            return true
        }
        i.isTemplate = true
        i.accessibilityDescription = "Twohand"
        return i
    }()
}
