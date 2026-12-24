import XCTest
@testable import PadKit

final class PadKitTests: XCTestCase {
    func t(_ x: Double, _ y: Double, _ id: Int = 1) -> Touch { Touch(id: id, x: x, y: y) }
    /// fn: windows, fn+control: switcher, fn+option: launcher, fn+shift: a plugin.
    func machine() -> GestureMachine {
        var m = GestureMachine()
        m.hotkeys = [Hotkey(.fn): .windows, Hotkey([.fn, .control]): .switcher, Hotkey([.fn, .option]): .launcher, Hotkey([.fn, .shift]): .cards("agents")]
        return m
    }
    func held(_ keys: Keys) -> GestureMachine {
        var m = machine()
        XCTAssertEqual(m.keys(keys), [.ready(continuing: false)])
        return m
    }
    /// Window management, already showing.
    func armed() -> GestureMachine { var m = held(.fn); m.enter(.windows); return m }
    /// The switcher, already showing one list, no finger down.
    func browsing(_ list: List) -> GestureMachine {
        var m = held([.fn, .control])
        XCTAssertEqual(m.touches([t(list == .apps ? 0.2 : 0.8, 0.9, 99)], at: -9), [.begin(.switcher), .openList(list)])
        XCTAssertEqual(m.touches([], at: -8.9), []) // a quick first tap only opens the cards
        return m
    }

    func c(_ col: Int, _ row: Int) -> Span { Span(cols: col...col, rows: row...row, grid: 3) }

    func testWindowFillsExactlyTheCells() {
        let s = CGRect(x: 0, y: 40, width: 1200, height: 900)
        XCTAssertEqual(c(0, 0).frame(in: s), CGRect(x: 0, y: 40, width: 400, height: 300))
        XCTAssertEqual(c(2, 2).frame(in: s), CGRect(x: 800, y: 640, width: 400, height: 300))
        XCTAssertEqual(Span(cols: 0...1, rows: 0...2, grid: 3).frame(in: s), CGRect(x: 0, y: 40, width: 800, height: 900))
        XCTAssertEqual(Span(at: t(1, 0), right: -5, down: -1, grid: 3), Span(cols: 0...2, rows: 1...2, grid: 3))
    }

    func testPaddingIsEqualEverywhere() {
        let s = CGRect(x: 0, y: 40, width: 1708, height: 1074)
        for grid in 2...4 {
            let cells = (0..<grid).map { Span(cols: $0...$0, rows: $0...$0, grid: grid).frame(in: s, padding: 8) }
            XCTAssertEqual(cells[0].minX, s.minX + 8, accuracy: 1e-9); XCTAssertEqual(cells[0].minY, s.minY + 8, accuracy: 1e-9)
            XCTAssertEqual(cells[grid - 1].maxX, s.maxX - 8, accuracy: 1e-9); XCTAssertEqual(cells[grid - 1].maxY, s.maxY - 8, accuracy: 1e-9)
            for i in 1..<grid {
                XCTAssertEqual(cells[i].minX - cells[i - 1].maxX, 8, accuracy: 1e-9)
                XCTAssertEqual(cells[i].minY - cells[i - 1].maxY, 8, accuracy: 1e-9)
            }
            let all = Span(cols: 0...grid - 1, rows: 0...grid - 1, grid: grid).frame(in: s, padding: 8)
            XCTAssertEqual(all.width, s.width - 16, accuracy: 1e-9)
        }
    }

    func testKnowsWhichWindowsAreInTheLayout() {
        let s = CGRect(x: 0, y: 38, width: 1710, height: 1074)
        func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        func inLayout(_ f: CGRect, _ others: [CGRect]) -> Bool { Span.isInLayout(f, others: others, in: s, padding: 8) }
        let left = r(8, 46, 843, 1058), right = r(859, 46, 843, 1058), full = r(8, 46, 1694, 1058)
        let bare = r(0, 38, 1710, 1074), cell = r(8, 757, 559, 347), floating = r(200, 180, 900, 600)
        XCTAssertTrue(inLayout(left, [right]))
        XCTAssertTrue(inLayout(left, [right, full]))              // something full behind the pair
        XCTAssertTrue(inLayout(r(0, 38, 855, 1074), [r(855, 38, 855, 1074)])) // made by an app with no gap
        XCTAssertFalse(inLayout(left, [full, right]))             // the partner is hidden
        XCTAssertFalse(inLayout(cell, []))                        // alone
        XCTAssertFalse(inLayout(cell, [bare, floating]))
        XCTAssertFalse(inLayout(cell, [r(8, 757, 559, 347)]))     // stacked, not side by side
        XCTAssertFalse(inLayout(bare, [right]))                   // full size without padding
        XCTAssertFalse(inLayout(floating, [right]))
    }

    func testShortSlideGrowsAndShrinks() {
        var m = armed()
        func slide(_ mm: Double) -> [Effect] { m.touches([t(0.1 + mm / 122, 0.9)], at: 0) }
        func wide(_ n: Int) -> [Effect] { [.preview(Span(cols: 0...n, rows: 0...0, grid: 3))] }
        XCTAssertEqual(slide(0), wide(0))
        XCTAssertEqual(slide(7), [])
        XCTAssertEqual(slide(9), wide(1))
        XCTAssertEqual(slide(5), []) // within the slack
        XCTAssertEqual(slide(21), wide(2))
        XCTAssertEqual(slide(2), wide(0))
    }

    func testDotStaysInsideTheSpan() {
        for grid in 2...4 { for start in stride(from: 0.02, to: 1, by: 0.07) {
            var m = armed(); m.grid = grid
            var span: Span?
            for mm in stride(from: 0.0, to: 40, by: 1) {
                for case .preview(let s) in m.touches([t(min(1, start + mm / 122), 0.9)], at: 0) { span = s }
                // Only the slack may put the dot past the span's edge.
                let edge = Double(span!.cols.upperBound + 1) / Double(grid) + 2.01 / 12 / Double(grid)
                XCTAssertLessThanOrEqual(m.dot!.x, edge)
                XCTAssertGreaterThanOrEqual(m.dot!.x, Double(span!.cols.lowerBound) / Double(grid))
            }
        } }
        var m = armed()
        _ = m.touches([t(0.5, 0.5)], at: 0); _ = m.touches([], at: 1)
        XCTAssertNil(m.dot)
    }

    func testSlidesLeftAndUp() {
        var m = armed()
        _ = m.touches([t(0.8, 0.1)], at: 0)
        XCTAssertEqual(m.touches([t(0.8 - 13 / 122.0, 0.1 + 13 / 74.0)], at: 0.1), [.preview(Span(cols: 1...2, rows: 1...2, grid: 3))])
    }

    func testGridSizeIsUsed() {
        var m = armed(); m.grid = 2
        XCTAssertEqual(m.touches([t(0.4, 0.9)], at: 0), [.preview(Span(cols: 0...0, rows: 0...0, grid: 2))])
    }

    func testTouchSlideLiftSnaps() {
        var m = armed()
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0), [.preview(c(0, 0))])
        XCTAssertEqual(m.touches([t(0.12, 0.9)], at: 0.1), [])
        XCTAssertEqual(m.touches([t(0.22, 0.9)], at: 0.2), [.preview(Span(cols: 0...1, rows: 0...0, grid: 3))])
        XCTAssertEqual(m.touches([], at: 0.3), [])
        XCTAssertEqual(m.keys([]), [.snap(Span(cols: 0...1, rows: 0...0, grid: 3)), .hide])
    }

    func testKeyUpWhileTouchingCommitsOnce() {
        var m = armed()
        _ = m.touches([t(0.1, 0.1)], at: 0)
        XCTAssertEqual(m.keys([]), [.snap(c(0, 2)), .hide])
        XCTAssertEqual(m.touches([], at: 0.2), [])
    }

    func testCancelDoesNotSnap() {
        var m = armed()
        _ = m.touches([t(0.1, 0.9)], at: 0)
        XCTAssertEqual(m.cancel(), [.hide])
        XCTAssertEqual(m.touches([], at: 0.2), [])
        XCTAssertEqual(m.keys([]), [])
    }

    func testCardsFormALoop() {
        func rest(_ n: Int) -> [CGFloat] { (0..<n).map { Ring.place(CGFloat($0), of: n).d }.sorted() }
        XCTAssertEqual(rest(1), [0]); XCTAssertEqual(rest(2), [0, 1]); XCTAssertEqual(rest(3), [-1, 0, 1]); XCTAssertEqual(rest(6), [-2, -1, 0, 1, 2, 3])
        XCTAssertEqual(Ring.place(-1, of: 2).d, -1) // two cards do not loop
        for n in 3...12 {
            for i in -n...n { XCTAssertEqual(Ring.place(CGFloat(i), of: n).visible, 1) }
            var last = Ring.place(-20, of: n)
            for s in 1...4000 {
                let p = Ring.place(-20 + CGFloat(s) / 100, of: n)
                if abs(p.d - last.d) > 0.02 { XCTAssertLessThan(max(p.visible, last.visible), 0.05) } // changes ends unseen
                last = p
            }
        }
    }

    func testOnlyTheLastChoiceIsPlaced() {
        var m = armed()
        _ = m.touches([t(0.1, 0.9)], at: 0); _ = m.touches([], at: 0.1)
        XCTAssertEqual(m.touches([t(0.9, 0.1, 2)], at: 3), [.preview(c(2, 2))])
        XCTAssertEqual(m.touches([], at: 3.1), [])
        XCTAssertEqual(m.keys([]), [.snap(c(2, 2)), .hide])
        XCTAssertEqual(m.keys([]), [])
    }

    func testVerticalSlideAwayFromEdgePaints() {
        var m = armed()
        _ = m.touches([t(0.8, 0.9)], at: 0)
        XCTAssertEqual(m.touches([t(0.8, 0.7)], at: 0.1), [.preview(Span(cols: 2...2, rows: 0...1, grid: 3))])
    }

    func testSlowOrMovingTwoFingersDoNothing() {
        var m = armed()
        _ = m.touches([t(0.4, 0.5), t(0.6, 0.5, 2)], at: 0)
        XCTAssertEqual(m.touches([], at: 0.6), [])
        _ = m.touches([t(0.4, 0.5), t(0.6, 0.5, 2)], at: 1)
        _ = m.touches([t(0.4, 0.2), t(0.6, 0.2, 2)], at: 1.1)
        XCTAssertEqual(m.touches([], at: 1.2), [])
    }

    // MARK: Hotkeys

    func testNothingShowsUntilThePadIsTouched() {
        var m = held(.fn)
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0), [.begin(.windows), .preview(c(0, 0))])
        m = held(.fn)
        XCTAssertEqual(m.keys([]), [.hide])
    }

    func testKeysWithoutAPluginDoNothing() {
        var m = machine()
        for k: Keys in [.shift, .command, [.command, .shift], [.fn, .command]] {
            XCTAssertEqual(m.keys(k), []); XCTAssertFalse(m.isActive)
            XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0), []); XCTAssertEqual(m.touches([], at: 1), [])
            XCTAssertEqual(m.keys([]), [])
        }
    }

    func testWhichHotkeysAreAllowed() {
        let w = 13, o = 31, l = Hand.left, r = Hand.right
        for ok in [Hotkey(.fn), Hotkey([.fn, .control]), Hotkey(.fn, key: w), Hotkey([.fn, .shift], key: w), Hotkey(.fn, key: 49), Hotkey(.fn, key: 96)] { XCTAssertNil(ok.problem(l)) }
        for bad in [Hotkey(.option), Hotkey([.control, .option], key: w), Hotkey([], key: 96), Hotkey(.fn, key: o), Hotkey(.fn, key: 6)] { XCTAssertNotNil(bad.problem(l)) }
        XCTAssertNil(Hotkey(.fn, key: o).problem(r)); XCTAssertNotNil(Hotkey(.fn, key: w).problem(r)); XCTAssertNotNil(Hotkey(.fn, key: 44).problem(r))
        XCTAssertEqual(Hotkey([.fn, .control], key: w).text(l) { _ in "w" }, "fn \u{2303} W")
        XCTAssertEqual(Hotkey(.fn, key: 49).text(r) { _ in " " }, "right \u{2325} Space")
        XCTAssertNotNil(Hotkey(.fn, key: 14).macOSUse(l)); XCTAssertNil(Hotkey(.fn, key: w).macOSUse(l))
    }

    func testMirroring() {
        XCTAssertEqual(Hotkey(.fn).mirrored(to: .right), Hotkey(.fn))
        XCTAssertEqual(Hotkey([.fn, .control], key: 13).mirrored(to: .right), Hotkey([.fn, .command], key: 31))
        for key in Hotkey.reach(.left) {
            let h = Hotkey(.fn, key: key), m = h.mirrored(to: .right)
            XCTAssertEqual(m.mirrored(to: .left), h)
            XCTAssertEqual(m.problem(.right) == nil, h.problem(.left) == nil)
        }
    }

    func testReadingModifiers() {
        XCTAssertEqual(Keys(flags: 0x800000 | 0x40000, hand: .left), [.fn, .control])
        XCTAssertEqual(Keys(flags: 0x80000 | 0x40, hand: .left), .option)
        XCTAssertEqual(Keys(flags: 0x80000 | 0x40, hand: .right), .fn)
        XCTAssertEqual(Keys(flags: 0x80000 | 0x20 | 0x800000, hand: .right), .option) // left Option and Fn are not the right hand's
    }

    func testHotkeyWithAnotherKey() {
        let w = 13
        var m = machine(); m.hotkeys[Hotkey(.option, key: w)] = .switcher; m.hotkeys[Hotkey([], key: 96)] = .windows // the machine takes any keys
        XCTAssertNil(m.keyDown(w)) // without Option it types
        XCTAssertEqual(m.keys(.option), [])
        XCTAssertNil(m.keyDown(1))
        XCTAssertEqual(m.keyDown(w), [.ready(continuing: false)])
        XCTAssertEqual(m.keyDown(w), []) // held down
        XCTAssertEqual(m.touches([t(0.2, 0.5)], at: 0), [.begin(.switcher), .openList(.apps)]); _ = m.touches([], at: 1)
        XCTAssertEqual(m.keyUp(1), [])
        XCTAssertEqual(m.keyUp(w), [.choose, .hide]) // either key lets go
        XCTAssertEqual(m.keyDown(w), [.ready(continuing: false)])
        _ = m.touches([t(0.2, 0.5)], at: 2); _ = m.touches([], at: 3)
        XCTAssertEqual(m.keys([]), [.choose, .hide])
        XCTAssertEqual(m.keyUp(w), [])
        // A single key, cancelled and then used again.
        XCTAssertEqual(m.keyDown(96), [.ready(continuing: false)])
        XCTAssertEqual(m.cancel(), [.hide])
        XCTAssertNil(m.keyDown(96))
        XCTAssertEqual(m.keyUp(96), [])
        XCTAssertEqual(m.keyDown(96), [.ready(continuing: false)])
        XCTAssertEqual(m.keyUp(96), [.hide])
        // From modifiers alone to modifiers with a key, and back.
        m.hotkeys[Hotkey(.fn, key: w)] = .launcher
        XCTAssertEqual(m.keys(.fn), [.ready(continuing: false)])
        XCTAssertEqual(m.keyDown(w), [.ready(continuing: true)])
        XCTAssertEqual(m.keyUp(w), [.ready(continuing: true)])
        XCTAssertEqual(m.keys([]), [.hide])
    }

    func testPressingKeysOneByOneOpensOnlyTheLast() {
        var m = held(.fn)
        XCTAssertEqual(m.keys([.fn, .control]), [.ready(continuing: true)])
        XCTAssertEqual(m.touches([t(0.2, 0.5)], at: 0), [.begin(.switcher), .openList(.apps)])
        // Through a combination that opens nothing.
        m = machine(); m.hotkeys = [Hotkey(.fn): .windows, Hotkey([.fn, .control, .option]): .switcher]
        _ = m.keys(.fn)
        XCTAssertEqual(m.keys([.fn, .control]), [.hide])
        XCTAssertEqual(m.keys([.fn, .control, .option]), [.ready(continuing: false)])
        XCTAssertEqual(m.touches([t(0.8, 0.5)], at: 0), [.begin(.switcher), .openList(.windows)])
    }

    func testAddingAKeyConfirmsAndHandsOver() {
        var m = held([.fn, .control]); m.hotkeys[Hotkey([.fn, .control, .option])] = .windows
        _ = m.touches([t(0.2, 0.5)], at: 0)
        XCTAssertEqual(m.keys([.fn, .control, .option]), []) // not under a finger
        XCTAssertEqual(m.keys([.fn, .control]), [])
        _ = m.touches([], at: 1)
        XCTAssertEqual(m.keys([.fn, .control, .option]), [.choose, .close, .ready(continuing: true)])
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 2), [.begin(.windows), .preview(c(0, 0))])
        // Letting go one key at a time places the window once.
        XCTAssertEqual(m.keys([.fn, .control]), [.snap(c(0, 0)), .close, .ready(continuing: true)])
        XCTAssertEqual(m.keys(.fn), [.ready(continuing: true)])
        XCTAssertEqual(m.keys([]), [.hide])
    }

    func testAfterCancelNothingOpensUntilAllKeysAreUp() {
        var m = held([.fn, .control])
        XCTAssertEqual(m.cancel(), [.hide])
        XCTAssertEqual(m.keys(.fn), [])
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0), []); _ = m.touches([], at: 1)
        XCTAssertEqual(m.keys([]), [])
        XCTAssertEqual(m.keys(.fn), [.ready(continuing: false)])
    }

    func testRestingFingerIsIgnoredUntilLifted() {
        var m = machine()
        _ = m.touches([t(0.5, 0.5)], at: 0)
        _ = m.keys(.fn)
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0.1), [])
        XCTAssertEqual(m.touches([], at: 0.2), [])
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0.3), [.begin(.windows), .preview(c(0, 0))])
    }

    // MARK: Window management

    func testTheWholePadPlacesWindows() {
        for (x, y, cell) in [(0.97, 0.9, c(2, 0)), (0.03, 0.9, c(0, 0)), (0.5, 0.98, c(1, 0)), (0.5, 0.02, c(1, 2))] {
            var m = armed()
            XCTAssertEqual(m.touches([t(x, y)], at: 0), [.preview(cell)])
        }
        var m = armed() // sideways along the top, and down along the side: both used to open something else
        _ = m.touches([t(0.2, 0.98)], at: 0)
        XCTAssertEqual(m.touches([t(0.32, 0.98)], at: 0.1), [.preview(Span(cols: 0...1, rows: 0...0, grid: 3))])
        m = armed()
        _ = m.touches([t(0.98, 0.9)], at: 0)
        XCTAssertEqual(m.touches([t(0.98, 0.7)], at: 0.1), [.preview(Span(cols: 2...2, rows: 0...1, grid: 3))])
    }

    func testTwoFingerTapTidies() {
        var m = armed()
        _ = m.touches([t(0.4, 0.5)], at: 0)
        XCTAssertEqual(m.touches([t(0.4, 0.5), t(0.6, 0.5, 2)], at: 0.05), [.clearPreview])
        XCTAssertEqual(m.touches([t(0.6, 0.5, 2)], at: 0.1), [])
        XCTAssertEqual(m.touches([], at: 0.15), [.tidy])
        XCTAssertEqual(m.keys([]), [.hide])
    }

    func testAChoiceCanBeDropped() {
        for drop in 0..<3 {
            var m = armed()
            _ = m.touches([t(0.4, 0.5)], at: 0); _ = m.touches([], at: 0.1)
            switch drop {
            case 0: XCTAssertEqual(m.cancel(), [.hide]); XCTAssertEqual(m.keys([]), [])
            case 1: // two fingers
                XCTAssertEqual(m.touches([t(0.4, 0.5, 2), t(0.6, 0.5, 3)], at: 1), [.clearPreview])
                _ = m.touches([], at: 2)
                XCTAssertEqual(m.keys([]), [.hide])
            default: // Z drops the choice first, then undoes the last change
                XCTAssertEqual(m.undo(), [.clearPreview])
                XCTAssertEqual(m.undo(), [.undo])
                XCTAssertEqual(m.keys([]), [.hide])
            }
        }
    }

    func testZIsOnlyTakenWhenItMeansUndo() {
        var m = machine()
        XCTAssertNil(m.undo())
        m = held([.fn, .option]); XCTAssertNil(m.undo())
    }

    func testTwoFingerSlideResizes() {
        func two(_ x: Double, _ y: Double) -> [Touch] { [t(x, y), t(x + 0.2, y, 2)] }
        func f(_ c: ClosedRange<Int>, _ r: ClosedRange<Int>) -> Span { Span(cols: c, rows: r, grid: 12) }
        let mm = 1 / 122.0
        var m = armed(); m.current = f(0...5, 0...11) // left half
        XCTAssertEqual(m.touches(two(0.3, 0.5), at: 0), [.clearPreview])
        XCTAssertEqual(m.touches(two(0.3 + 3 * mm, 0.5), at: 0.1), [])
        XCTAssertEqual(m.touches(two(0.3 + 9 * mm, 0.51), at: 0.2), [.preview(f(0...6, 0...11))])
        XCTAssertEqual(m.touches(two(0.3 - 16 * mm, 0.5), at: 0.3), [.preview(f(0...3, 0...11))])
        XCTAssertEqual(m.touches([t(0.1, 0.5, 2)], at: 0.4), []) // lifting one finger first changes nothing
        XCTAssertEqual(m.touches([], at: 0.45), [])
        // Sliding again goes on from there.
        _ = m.touches(two(0.3, 0.5), at: 1)
        XCTAssertEqual(m.touches(two(0.3 + 8 * mm, 0.5), at: 1.1), [.preview(f(0...4, 0...11))])
        _ = m.touches([], at: 1.2)
        XCTAssertEqual(m.keys([]), [.snap(f(0...4, 0...11)), .hide])

        m = armed(); m.current = f(0...5, 0...11) // resizing a place just chosen, not the window as it was
        _ = m.touches([t(0.9, 0.9)], at: 0); _ = m.touches([], at: 0.1)
        _ = m.touches(two(0.5, 0.5), at: 1)
        XCTAssertEqual(m.touches(two(0.5 - 8 * mm, 0.5), at: 1.1), [.preview(f(7...11, 0...3))])
        XCTAssertEqual(m.undo(), [.clearPreview])

        m = armed() // no window
        _ = m.touches(two(0.3, 0.5), at: 0)
        XCTAssertEqual(m.touches(two(0.6, 0.5), at: 0.5), [])
    }

    func testResizingKeepsScreenEdges() {
        func r(_ c: ClosedRange<Int>, _ by: Int) -> ClosedRange<Int> { Span(cols: c, rows: 0...11, grid: 12).resized(right: by, down: 0).cols }
        XCTAssertEqual(r(6...11, -2), 4...11); XCTAssertEqual(r(6...11, 2), 8...11)
        XCTAssertEqual(r(0...11, -3), 0...8); XCTAssertEqual(r(0...11, 3), 3...11)
        XCTAssertEqual(r(4...7, 2), 4...9)
        XCTAssertEqual(r(0...5, -20), 0...2); XCTAssertEqual(r(6...11, 20), 9...11); XCTAssertEqual(r(0...5, 20), 0...11)
        XCTAssertEqual(r(0...1, -3), 0...1) // already small: never grows by shrinking
        XCTAssertEqual(Span(cols: 1...1, rows: 0...2, grid: 3).resized(right: 0, down: 0), Span(cols: 4...7, rows: 0...11, grid: 12))
        let s = CGRect(x: 0, y: 38, width: 1710, height: 1074)
        for span in [Span(cols: 0...6, rows: 0...11, grid: 12), Span(cols: 5...11, rows: 3...8, grid: 12)] {
            let f = span.frame(in: s, padding: 8)
            XCTAssertEqual(Span(closestTo: f, in: s, padding: 8), span)
            XCTAssertEqual(Span.tidy([f, f], in: s, padding: 8, grid: 3), [nil, nil]) // Tidy leaves a resized window alone
        }
    }

    func testTidy() {
        let s = CGRect(x: 0, y: 38, width: 1710, height: 1074)
        func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        func tidy(_ f: [CGRect]) -> [CGRect?] { Span.tidy(f, in: s, padding: 8, grid: 3) }
        let left = r(8, 46, 843, 1058), right = r(859, 46, 843, 1058), full = r(8, 46, 1694, 1058)
        XCTAssertEqual(tidy([r(300, 200, 700, 500)]), [full]) // alone
        XCTAssertEqual(tidy([full]), [nil])
        XCTAssertEqual(tidy([r(0, 38, 860, 1074), r(850, 60, 860, 1000)]), [left, right])
        XCTAssertEqual(tidy([left, r(850, 60, 860, 1000)]), [nil, right]) // the tidy one stays
        XCTAssertEqual(tidy([right, r(0, 38, 1710, 1074)]), [nil, full])
        for f in tidy([r(120, 90, 500, 420), r(700, 300, 640, 600)]) { XCTAssertTrue(Span.isTile(f!, in: s, padding: 8, tolerance: 1)) }
        XCTAssertEqual(tidy([]), [])
    }

    // MARK: Switcher, plugins and launcher

    func testEachHalfOpensItsListAndScrolls() {
        var m = held([.fn, .control])
        XCTAssertEqual(m.touches([t(0.7, 0.8)], at: 0), [.begin(.switcher), .openList(.windows)])
        XCTAssertEqual(m.touches([t(0.7, 0.7)], at: 0.2), [.step(1)])
        XCTAssertEqual(m.touches([t(0.7, 0.5)], at: 0.3), [.step(1), .step(1)])
        XCTAssertEqual(m.touches([t(0.7, 0.62)], at: 0.4), [.step(-1)])
        XCTAssertEqual(m.touches([], at: 0.5), [])
        XCTAssertEqual(m.keys([]), [.choose, .hide])
    }

    func testCardsWaitAndASecondSlideContinues() {
        var m = browsing(.apps)
        XCTAssertEqual(m.touches([t(0.3, 0.9, 2)], at: 5), [])
        XCTAssertEqual(m.touches([t(0.3, 0.8, 2)], at: 5.1), [.step(1)])
        XCTAssertEqual(m.touches([t(0.3, 0.8, 2), t(0.7, 0.8, 3)], at: 5.2), []) // a stray finger changes nothing
        XCTAssertEqual(m.touches([], at: 5.5), [])
        XCTAssertEqual(m.lean, 0)
        XCTAssertEqual(m.keys([]), [.choose, .hide])
    }

    func testTapPicksACardWithoutReleasingTheKeys() {
        for x in [0.2, 0.8] { // on either half
            var m = browsing(.apps)
            _ = m.touches([t(x, 0.5)], at: 1)
            XCTAssertEqual(m.touches([], at: 1.1), [.pick])
            XCTAssertEqual(m.touches([t(0.8, 0.9)], at: 2), [.begin(.switcher), .openList(.windows)])
        }
    }

    func testOtherHalfChangesTheListWithoutMovingTheCards() {
        var m = browsing(.apps)
        XCTAssertEqual(m.touches([t(0.8, 0.9)], at: 1), [])
        XCTAssertEqual(m.touches([t(0.8, 0.85)], at: 1.1), [])
        XCTAssertEqual(m.touches([t(0.8, 0.8)], at: 1.2), [.openList(.windows)])
        XCTAssertEqual(m.touches([t(0.8, 0.7)], at: 1.3), [.step(1)])
    }

    /// Card number plus lean must follow the finger exactly, or the row would jump when a step happens.
    func testCardsFollowTheFingerWithoutJumping() {
        var m = held([.fn, .control]), card = 0
        let start = 0.85
        _ = m.touches([t(0.8, start)], at: 0)
        for y in Array(stride(from: start, to: 0.05, by: -0.005)) + Array(stride(from: 0.05, to: start, by: 0.005)) {
            for case .step(let d) in m.touches([t(0.8, y)], at: 0) { card += d }
            XCTAssertEqual(Double(card) + m.lean!, (start - y) * 74 / 7, accuracy: 1e-9)
            XCTAssertLessThan(abs(m.lean!), 0.65)
        }
        _ = m.touches([], at: 1)
        XCTAssertEqual(m.lean, 0)
    }

    func testTwoFingerTapMarksACard() {
        var m = browsing(.apps)
        // Fingers rarely land or lift together.
        _ = m.touches([t(0.4, 0.5, 2)], at: 1)
        _ = m.touches([t(0.4, 0.5, 2), t(0.6, 0.5, 3)], at: 1.02)
        _ = m.touches([t(0.6, 0.5, 3)], at: 1.1)
        XCTAssertEqual(m.touches([], at: 1.12), [.mark])
        XCTAssertEqual(m.keys([]), [.choose, .hide])
    }

    func testAPluginGetsTheWholePad() {
        var m = held([.fn, .shift])
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0), [.begin(.cards("agents"))])
        XCTAssertEqual(m.touches([t(0.1, 0.8)], at: 0.1), [.step(1)])
        _ = m.touches([], at: 0.2)
        _ = m.touches([t(0.9, 0.9)], at: 1)
        XCTAssertEqual(m.touches([t(0.9, 0.8)], at: 1.1), [.step(1)])
        XCTAssertEqual(m.keys([]), [.choose, .hide])
    }

    func testLauncher() {
        var m = held([.fn, .option])
        XCTAssertEqual(m.touches([t(0.5, 0.5)], at: 0), [.begin(.launcher), .hover(4)])
        XCTAssertEqual(m.touches([], at: 0.1), []) // the first tap only shows the squares
        XCTAssertEqual(m.touches([t(0.5, 0.5, 2)], at: 1), [.hover(4)])
        XCTAssertEqual(m.touches([t(0.9, 0.1, 2)], at: 1.1), [.hover(8)])
        XCTAssertEqual(m.touches([], at: 1.2), [.launch(8)])
        m.enter(.cards("more"))
        _ = m.touches([t(0.5, 0.9, 3)], at: 2)
        XCTAssertEqual(m.touches([t(0.5, 0.8, 3)], at: 2.1), [.step(1)])
        XCTAssertEqual(m.keys([]), [.choose, .hide])

        m = held([.fn, .option]) // touch, slide to a square, lift
        _ = m.touches([t(0.5, 0.5)], at: 0)
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 0.2), [.hover(0)])
        XCTAssertEqual(m.touches([], at: 0.3), [.launch(0)])
        m.enter(.windows)
        XCTAssertEqual(m.touches([t(0.1, 0.9)], at: 1), [.preview(c(0, 0))])

        m = held([.fn, .option]) // letting go of the keys opens nothing
        _ = m.touches([t(0.5, 0.5)], at: 0)
        XCTAssertEqual(m.keys([]), [.hide])
        m.enter(.windows)
        XCTAssertFalse(m.isActive)
    }
}
