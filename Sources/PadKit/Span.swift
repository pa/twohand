import CoreGraphics

/// A rectangle of grid cells. Row 0 is the top. The window fills these cells, less the padding.
public struct Span: Equatable, Sendable {
    public let cols, rows: ClosedRange<Int>
    public let grid: Int

    public init(cols: ClosedRange<Int>, rows: ClosedRange<Int>, grid: Int) {
        self.cols = cols; self.rows = rows; self.grid = grid
    }

    /// The touched cell, grown by `right` and `down` cells (negative is left and up) and kept inside the grid.
    /// The touch position is 0...1 from the pad's bottom left.
    init(at t: Touch, right: Int, down: Int, grid: Int) {
        func clamp(_ v: Int) -> Int { min(grid - 1, max(0, v)) }
        let c = clamp(Int(t.x * Double(grid))), r = clamp(Int((1 - t.y) * Double(grid)))
        let c2 = clamp(c + right), r2 = clamp(r + down)
        self.init(cols: min(c, c2)...max(c, c2), rows: min(r, r2)...max(r, r2), grid: grid)
    }

    /// `screen` uses a top-left origin. The padding is the same between windows and at the screen edges.
    public func frame(in screen: CGRect, padding: CGFloat = 0) -> CGRect {
        let area = screen.insetBy(dx: padding / 2, dy: padding / 2)
        let w = area.width / CGFloat(grid), h = area.height / CGFloat(grid)
        return CGRect(x: area.minX + CGFloat(cols.lowerBound) * w, y: area.minY + CGFloat(rows.lowerBound) * h,
                      width: CGFloat(cols.count) * w, height: CGFloat(rows.count) * h).insetBy(dx: padding / 2, dy: padding / 2)
    }

    /// Whether a window is part of an arrangement you can see: it sits on grid cells, and so does another window beside it.
    /// A window that takes the whole screen, or sits alone, is not. `others` are the other windows, front first.
    public static func isInLayout(_ f: CGRect, others: [CGRect], in screen: CGRect, padding: CGFloat) -> Bool {
        func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
        guard isTile(f, in: screen, padding: padding) else { return false }
        return others.enumerated().contains { i, o in
            isTile(o, in: screen, padding: padding)
                && area(o.intersection(f)) < 0.1 * min(area(o), area(f))
                && !others[..<i].contains { area($0.intersection(o)) > 0.5 * area(o) } // hidden behind something
        }
    }

    /// Where each window should go so that all of them sit on the grid with exact padding. Nil means it already does.
    /// Every window goes to the closest place, so nothing is reshuffled. A window on its own fills the screen.
    public static func tidy(_ frames: [CGRect], in screen: CGRect, padding: CGFloat, grid: Int) -> [CGRect?] {
        func off(_ a: CGRect, _ b: CGRect) -> CGFloat { max(abs(a.minX - b.minX), abs(a.maxX - b.maxX), abs(a.minY - b.minY), abs(a.maxY - b.maxY)) }
        let full = screen.insetBy(dx: padding, dy: padding)
        if frames.count == 1 { return [off(frames[0], full) <= 1 ? nil : full] }
        let places = Set([2, grid]).sorted().flatMap { all(grid: $0).map { $0.frame(in: screen, padding: padding) } }
        return frames.map { f in
            if off(f, full) <= 1 || isTile(f, in: screen, padding: padding, tolerance: 1) { return nil }
            func distance(_ p: CGRect) -> CGFloat { abs(p.minX - f.minX) + abs(p.maxX - f.maxX) + abs(p.minY - f.minY) + abs(p.maxY - f.maxY) }
            return places.min { distance($0) < distance($1) }
        }
    }

    private static func all(grid: Int) -> [Span] {
        let runs = (0..<grid).flatMap { a in (a..<grid).map { a...$0 } }
        return runs.flatMap { c in runs.map { Span(cols: c, rows: $0, grid: grid) } }
    }

    /// On whole cells of any grid, but not the whole screen. The tolerance allows for other apps' gaps,
    /// and for windows that only resize in steps, such as terminals.
    static func isTile(_ f: CGRect, in screen: CGRect, padding: CGFloat, tolerance: CGFloat = 16) -> Bool {
        for grid in 2...4 {
            for s in all(grid: grid) where s.cols.count < grid || s.rows.count < grid {
                let s = s.frame(in: screen, padding: padding)
                if max(abs(s.minX - f.minX), abs(s.maxX - f.maxX), abs(s.minY - f.minY), abs(s.maxY - f.maxY)) <= tolerance { return true }
            }
        }
        return false
    }
}
