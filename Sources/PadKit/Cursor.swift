import CoreGraphics
import Foundation

@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty") private func CGSSetConnectionProperty(_ a: Int32, _ b: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

/// Hides the cursor during a gesture and puts it back where it was. Call from the main thread.
/// If the app dies meanwhile, macOS shows the cursor again by itself.
public enum Cursor {
    private static var start: CGPoint?
    // Private: without this property macOS ignores a hide request from an app that is not in front.
    private static let mayHide: Void = { _ = CGSSetConnectionProperty(_CGSDefaultConnection(), _CGSDefaultConnection(), "SetsCursorInBackground" as CFString, kCFBooleanTrue) }()

    public static func hide() {
        guard start == nil else { return }
        _ = mayHide
        start = CGEvent(source: nil)?.location ?? .zero
        CGDisplayHideCursor(CGMainDisplayID())
    }

    /// Returns how far the cursor had drifted, in points.
    @discardableResult
    public static func show() -> Double {
        guard let from = start else { return 0 }
        start = nil
        let now = CGEvent(source: nil)?.location ?? from, drift = hypot(now.x - from.x, now.y - from.y)
        if drift > 0.5 {
            CGWarpMouseCursorPosition(from)
            CGAssociateMouseAndMouseCursorPosition(1) // skips the short freeze that follows a warp
        }
        CGDisplayShowCursor(CGMainDisplayID())
        return drift
    }
}
