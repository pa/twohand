import Foundation
import CoreGraphics

public struct Touch: Equatable, Sendable {
    public let id: Int
    public let x, y: Double // 0...1, origin bottom left
    public init(id: Int, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
}

/// What the cards show.
public enum List: Equatable, Sendable { case apps, windows, items }

public enum Control: Equatable, Sendable { case brightness, volume }

public enum Effect: Equatable, Sendable {
    case ready(continuing: Bool) // a hotkey went down; nothing shows yet. Continuing means another plugin just handed over.
    case begin(Mode) // the first touch: show the plugin
    case preview(Span)
    case clearPreview
    case openList(List)
    case step(Int) // +1 is the next card
    case snap(Span)
    case choose // the keys were released on a card
    case pick // a card was tapped and the keys are still down
    case mark // two-finger tap: keep this card for a side by side pair
    case hover(Int?) // deck square, 0...8 from the top left
    case launch(Int, keysDown: Bool) // plugins need the keys, so they only open while those are down
    case page(Int) // deck: +1 is the next page
    case side(Int) // deck: -1 is apps, +1 is plugins
    case peek(Int) // two-finger tap on the deck: this app's windows
    case adjust(Control, by: Double) // 1 is the whole range
    case mute
    case revert // cancelled: put the controls back
    case tidy
    case undo
    case close // hide, but the keys go on to another plugin
    case hide
}

/// Turns key and touch input into effects. No I/O, so it can be tested directly.
/// Keys choose the plugin, and the whole pad controls it.
public struct GestureMachine {
    static let padWidth = 122.0, padHeight = 74.0 // mm
    static let growDistance = 12.0, growSlack = 2.0 // a short slide adds one cell; the slack stops flicker
    static let openDistance = 6.0, stepDistance = 7.0, stepSlack = 1.0
    static let swipeDistance = 10.0, fullSlide = 60.0, nudge = 2.0
    static let pageDistance = 14.0
    static let middle = 0.06 // the strip each side of the centre that belongs to neither half: 15 mm in all
    static let tapTime = 0.35, tapDistance = 5.0

    private enum State: Equatable {
        case idle
        case waitForLift // a finger was already down when the keys were pressed
        case armed
        case span(Span)
        case waiting(Span) // chosen, finger lifted: placed when the keys are released
        case list(List, anchor: Double?) // no anchor while no finger is down: the cards wait
        case multi
        case swipe(Span?) // two fingers; nil until they move far enough
        case controls(last: Double?) // the finger's height in mm, nil while no finger is down
        case deck(Int?, touch: DeckTouch?) // the chosen square; no touch while no finger is down
    }

    public var grid = 3
    public var hand = Hand.left
    public var hotkeys: [Hotkey: Mode] = [:]
    /// The modifiers that are down now. Key events cannot tell: macOS marks arrows and function keys as if Fn were down.
    public var modifiers: Keys = []
    /// Where to draw the dot, 0...1 from the top left. It moves with the preview, so it runs ahead of the finger.
    public private(set) var dot: CGPoint?
    /// How far the finger is between two cards. Zero is centred; a step happens a little past half.
    public private(set) var lean: Double?
    public private(set) var held = Hotkey([])
    private var mode = Mode.windows
    private var shown = false
    private var slid = false // and moved
    private var used = false // a finger touched the pad since the keys chose this plugin
    private var revealed: List? // the cards that opened before any touch
    /// Counts sessions, so a late `reveal` can tell that its own is over.
    public private(set) var starts = 0
    private var blocked = false // cancelled: nothing opens until every key is up
    private var state = State.idle
    private var fingersDown = false
    private var startTime = 0.0
    private var origins: [Int: Touch] = [:]
    private var firstID = 0
    private var maxFingers = 0
    private var moved = 0.0
    private var right = 0, down = 0
    private var two: [Touch] = [] // where the swiping fingers started

    private struct DeckTouch: Equatable {
        var before: Int? // chosen when the fingers landed
        var first = false // the touch that opened the deck
        var axis: Axis?
        var steps = 0
    }
    private enum Axis { case pages, sides }
    /// Whether the content follows the fingers, as set in System Settings.
    public var naturalScrolling = true

    public init() {}
    public var isActive: Bool { state != .idle }

    // MARK: Keys

    /// Call with every modifier that is down, each time one changes.
    /// Only Fn has to stay down. The other keys choose the plugin and can be let go.
    public mutating func keys(_ now: Keys) -> [Effect] {
        let added = !now.isSubset(of: modifiers)
        modifiers = now
        if now.isEmpty { blocked = false }
        guard isActive else {
            guard !blocked, let next = hotkeys[Hotkey(now)] else { return [] }
            return start(next, Hotkey(now), continuing: false)
        }
        if !now.contains(.fn) {
            defer { state = .idle }
            return commit() + [.hide]
        }
        if !added || now == held.modifiers { return [] }
        guard let next = hotkeys[Hotkey(now)] else {
            // On the way to a longer hotkey, or typing a shortcut.
            if used { return cancel() }
            state = .idle
            return [.hide]
        }
        if shown && fingersDown { return takeOver(next, Hotkey(now)) }
        return handOver(to: next, Hotkey(now))
    }

    /// A key that is not a modifier. Nil means it is not part of a hotkey.
    public mutating func keyDown(_ key: Int) -> [Effect]? {
        let hotkey = Hotkey(modifiers, key: key)
        if isActive && held == hotkey { return [] }
        guard !blocked, let next = hotkeys[hotkey] else { return nil }
        guard isActive else { return start(next, hotkey, continuing: false) }
        return shown && fingersDown ? takeOver(next, hotkey) : handOver(to: next, hotkey)
    }

    private mutating func handOver(to next: Mode, _ hotkey: Hotkey) -> [Effect] {
        commit() + (shown ? [.close] : []) + start(next, hotkey, continuing: true)
    }

    private mutating func start(_ next: Mode, _ hotkey: Hotkey, continuing: Bool) -> [Effect] {
        mode = next; held = hotkey; shown = false; used = false; slid = false; revealed = nil; starts += 1
        state = fingersDown ? .waitForLift : .armed
        return [.ready(continuing: continuing)]
    }

    /// How long to wait before `reveal`. Modifiers may be the start of a shortcut such as Fn+arrow, so those wait a little.
    /// Nil when these keys also begin another hotkey: only a touch tells which one is meant.
    public var revealDelay: Double? {
        if held.key != nil { return 0 }
        return hotkeys.keys.contains { $0 != held && held.modifiers.isSubset(of: $0.modifiers) } ? nil : 0.2
    }

    /// The user is still adding keys while a finger lands on the cards: nothing was chosen, so the new hotkey takes over with that finger.
    private mutating func takeOver(_ next: Mode, _ hotkey: Hotkey) -> [Effect] {
        guard case .list = state, !slid else { return [] } // the plugin cannot change under a finger that is choosing
        let effects = [.close] + start(next, hotkey, continuing: true)
        state = .armed
        return effects
    }

    /// Shows the plugin although no finger has touched the pad yet. Letting go without a touch still does nothing.
    public mutating func reveal() -> [Effect] {
        guard isActive, !shown else { return [] }
        shown = true
        if mode == .launcher, state == .armed { state = .deck(nil, touch: nil) }
        guard mode == .switcher else { return [.begin(mode)] }
        revealed = .apps
        return [.begin(mode), .openList(.apps)]
    }

    /// Letting go confirms whatever is chosen.
    private func commit() -> [Effect] {
        switch state {
        case .span(let s), .waiting(let s), .swipe(let s?): return [.snap(s)]
        case .list: return [.choose]
        case .deck(let cell?, _): return [.launch(cell, keysDown: false)]
        default: return []
        }
    }

    /// `reverting` also puts back what the controls changed.
    public mutating func cancel(reverting: Bool = false) -> [Effect] {
        guard isActive else { return [] }
        let revert = reverting && shown && mode == .controls
        state = .idle; blocked = true
        return revert ? [.revert, .hide] : [.hide]
    }

    /// The Undo key. First drops a placement that has not happened yet. Nil means the key is not for us.
    public mutating func undo() -> [Effect]? {
        guard isActive, mode == .windows || mode == .switcher else { return nil }
        switch state {
        case .span, .waiting, .swipe(.some):
            state = fingersDown ? .waitForLift : .armed
            return [.clearPreview]
        default: return [.undo]
        }
    }

    /// The launcher opened a plugin, which now has the pad.
    public mutating func enter(_ next: Mode) {
        guard isActive else { return }
        mode = next; shown = true; lean = 0
        switch next {
        case .windows: state = fingersDown ? .waitForLift : .armed
        case .switcher: state = .list(.apps, anchor: nil)
        case .cards: state = .list(.items, anchor: nil)
        case .launcher: state = .deck(nil, touch: nil)
        case .controls: state = .controls(last: nil)
        }
    }

    // MARK: Fingers

    public mutating func touches(_ touches: [Touch], at time: Double) -> [Effect] {
        fingersDown = !touches.isEmpty
        dot = nil; lean = nil
        guard isActive else { return [] }
        if touches.isEmpty { return lifted(at: time) }
        used = true
        switch state {
        case .waitForLift: return []
        case .list(let list, let anchor): return browse(list, anchor, touches, at: time)
        case .deck(let cell, let touch): return deck(cell, touch, touches, at: time)
        case .controls(let last): return adjust(last, touches, at: time)
        default: break
        }

        if mode == .switcher, state == .armed, Self.half(touches[0]) == nil { state = .waitForLift; return [] }

        var effects: [Effect] = []
        var starting = state == .armed
        if case .waiting = state { starting = true } // touching again changes the choice
        if starting {
            startTime = time; origins = [:]; maxFingers = 0; moved = 0; right = 0; down = 0; two = []; firstID = touches[0].id
        }
        if !shown {
            shown = true
            effects.append(.begin(mode))
        }
        follow(touches)
        if mode == .controls { return effects + adjust(nil, touches, at: time) }
        if mode != .windows { return effects + open(touches[0]) }

        switch state {
        case .multi: return effects
        case .swipe(let now): return effects + swipe(now, touches)
        default: break
        }
        if touches.count > 1 {
            two = touches
            state = touches.count == 2 ? .swipe(nil) : .multi
            return effects + [.clearPreview]
        }
        guard let t = touches.first(where: { $0.id == firstID }), let origin = origins[firstID] else { return effects }

        let dx = (t.x - origin.x) * Self.padWidth, dy = (origin.y - t.y) * Self.padHeight
        right = Self.cells(dx, now: right)
        down = Self.cells(dy, now: down)
        dot = CGPoint(x: dotPosition(from: origin.x, moved: dx), y: dotPosition(from: 1 - origin.y, moved: dy))
        let span = Span(at: origin, right: right, down: down, grid: grid)
        if state != .span(span) { state = .span(span); effects.append(.preview(span)) }
        return effects
    }

    /// Two fingers send the window to a side, a corner, the whole screen or the middle. A tap that hardly moves is left for `lifted`.
    private mutating func swipe(_ now: Span?, _ touches: [Touch]) -> [Effect] {
        if touches.count > 2 { state = .multi; return now == nil ? [] : [.clearPreview] }
        let pairs = two.compactMap { a in touches.first { $0.id == a.id }.map { (a, $0) } }
        guard pairs.count == 2 else { return [] } // fingers rarely lift together
        let dx = pairs.map { $1.x - $0.x }.reduce(0, +) / 2 * Self.padWidth, dy = pairs.map { $0.y - $1.y }.reduce(0, +) / 2 * Self.padHeight
        guard hypot(dx, dy) >= Self.swipeDistance else {
            state = .swipe(nil) // back at the start: no choice
            return now == nil ? [] : [.clearPreview]
        }
        let span = Span(swipe: dx, dy), n = Double(span.grid)
        dot = CGPoint(x: Double(span.cols.lowerBound + span.cols.upperBound + 1) / 2 / n, y: Double(span.rows.lowerBound + span.rows.upperBound + 1) / 2 / n)
        state = .swipe(span)
        return span == now ? [] : [.preview(span)]
    }

    /// Slides on the left half change the brightness, on the right half the volume.
    private mutating func adjust(_ last: Double?, _ touches: [Touch], at time: Double) -> [Effect] {
        if last == nil { startTime = time; origins = [:]; moved = 0; maxFingers = 0; firstID = touches[0].id }
        follow(touches)
        guard maxFingers == 1, let t = touches.first(where: { $0.id == firstID }), let origin = origins[firstID] else {
            state = .controls(last: 0) // two fingers only mute
            return []
        }
        let y = t.y * Self.padHeight
        guard let last else { state = .controls(last: y); return [] }
        guard abs(y - last) > 0, moved >= Self.nudge else { return [] } // a finger that lands is not yet a slide
        state = .controls(last: y)
        return [.adjust(origin.x < 0.5 ? .brightness : .volume, by: (y - last) / Self.fullSlide)]
    }

    private mutating func follow(_ touches: [Touch]) {
        for t in touches {
            if let o = origins[t.id] { moved = max(moved, Self.distance(o, t)) } else { origins[t.id] = t }
        }
        maxFingers = max(maxFingers, touches.count)
        if moved >= Self.nudge { slid = true }
    }

    /// The first touch of everything except window management.
    private mutating func open(_ t: Touch) -> [Effect] {
        if mode == .launcher {
            state = .deck(Self.cell(t), touch: DeckTouch(first: true))
            dot = CGPoint(x: t.x, y: 1 - t.y)
            return [.hover(Self.cell(t))]
        }
        startTime = -.infinity // opening the cards is not a tap on one
        let list = mode == .switcher ? Self.half(t) ?? .apps : .items
        state = .list(list, anchor: t.y * Self.padHeight)
        lean = 0
        defer { revealed = nil }
        return list == .items || list == revealed ? [] : [.openList(list)]
    }

    /// Cards stay open until the keys are released, so a long list can take several slides.
    /// In the switcher, a slide on the other half changes the list. A tap picks the front card while the keys stay down.
    private mutating func browse(_ list: List, _ anchor: Double?, _ touches: [Touch], at time: Double) -> [Effect] {
        lean = 0
        if anchor == nil { startTime = time; origins = [:]; moved = 0; maxFingers = 0 }
        follow(touches)
        guard var anchor, let t = touches.first(where: { $0.id == firstID }), let origin = origins[firstID] else {
            firstID = touches[0].id
            state = .list(list, anchor: touches[0].y * Self.padHeight)
            return []
        }
        let y = t.y * Self.padHeight
        let half = Self.half(origin)
        if list != .items, half == nil { return [] } // a slide in the middle belongs to neither list
        if list != .items, let half, half != list {
            // The slide that changes the list must not move the old cards first.
            guard abs(t.y - origin.y) * Self.padHeight >= Self.openDistance else { return [] }
            state = .list(half, anchor: y)
            return [.openList(half)]
        }
        var effects: [Effect] = []
        let turn = Self.stepDistance / 2 + Self.stepSlack
        while anchor - y >= turn { anchor -= Self.stepDistance; effects.append(.step(1)) }
        while y - anchor >= turn { anchor += Self.stepDistance; effects.append(.step(-1)) }
        state = .list(list, anchor: anchor)
        lean = (anchor - y) / Self.stepDistance
        return effects
    }

    /// One finger chooses a square. Two fingers move between pages and between apps and plugins.
    private mutating func deck(_ cell: Int?, _ touch: DeckTouch?, _ touches: [Touch], at time: Double) -> [Effect] {
        if touch == nil { startTime = time; origins = [:]; moved = 0; maxFingers = 0; two = []; firstID = touches[0].id }
        var touch = touch ?? DeckTouch(before: cell)
        follow(touches)
        if maxFingers == 1 {
            let now = Self.cell(touches[0])
            dot = CGPoint(x: touches[0].x, y: 1 - touches[0].y)
            state = .deck(now, touch: touch)
            return now == cell ? [] : [.hover(now)]
        }
        if two.isEmpty { // the second finger: this is not a choice after all
            two = touches
            let back = touch.before ?? cell
            state = .deck(back, touch: touch)
            return back == cell ? [] : [.hover(back)]
        }
        let pairs = two.compactMap { a in touches.first { $0.id == a.id }.map { (a, $0) } }
        guard maxFingers == 2, pairs.count == 2 else { return [] }
        let sign = naturalScrolling ? 1.0 : -1.0
        let left = sign * pairs.map { $0.x - $1.x }.reduce(0, +) / 2 * Self.padWidth, up = sign * pairs.map { $1.y - $0.y }.reduce(0, +) / 2 * Self.padHeight
        if touch.axis == nil, max(abs(left), abs(up)) >= Self.openDistance { touch.axis = abs(left) > abs(up) ? .sides : .pages }
        var effects: [Effect] = []
        switch touch.axis {
        case .sides where touch.steps == 0 && abs(left) >= Self.swipeDistance: // once per swipe
            touch.steps = 1
            effects = [.side(left > 0 ? 1 : -1)]
        case .pages:
            // The first page turns early, so a short swipe is enough.
            let distance = abs(up) + Self.pageDistance - Self.swipeDistance, steps = Int(distance / Self.pageDistance) * (up < 0 ? -1 : 1)
            if steps != touch.steps, abs(distance / Self.pageDistance - Double(abs(touch.steps))) > 0.2 { effects = [.page(steps - touch.steps)]; touch.steps = steps }
        default: break
        }
        // A page has new squares, so nothing is chosen on it yet.
        state = .deck(touch.steps == 0 && effects.isEmpty ? cell : nil, touch: touch)
        return effects
    }

    private mutating func lifted(at time: Double) -> [Effect] {
        let quick = time - startTime <= Self.tapTime && moved <= Self.tapDistance
        switch state {
        case .list(let list, let anchor):
            lean = 0 // settle on the front card
            state = .list(list, anchor: nil)
            guard anchor != nil, quick else { return [] }
            if maxFingers == 2 { return [.mark] }
            guard maxFingers == 1 else { return [] }
            state = .armed; shown = false
            return [.pick]
        case .deck(let cell, let touch):
            state = .deck(cell, touch: nil)
            guard quick, let cell, let touch else { return [] }
            if maxFingers == 2 { return touch.axis == nil ? [.peek(cell)] : [] }
            guard maxFingers == 1, !touch.first else { return [] } // the first tap only shows the squares
            state = .deck(nil, touch: nil) // opened, so letting go must not open it again. The deck stays for the next tap.
            return [.launch(cell, keysDown: true)]
        case .span(let s), .swipe(let s?):
            state = .waiting(s)
            return []
        case .waiting: return []
        case .controls:
            state = .controls(last: nil)
            return maxFingers == 2 && quick ? [.mute] : []
        case .multi, .swipe:
            state = .armed
            return maxFingers == 2 && quick ? [.tidy] : []
        default:
            state = .armed
            return []
        }
    }

    private static func half(_ t: Touch) -> List? { abs(t.x - 0.5) < middle ? nil : t.x < 0.5 ? .apps : .windows }

    private static func cell(_ t: Touch) -> Int {
        min(2, max(0, Int((1 - t.y) * 3))) * 3 + min(2, max(0, Int(t.x * 3)))
    }

    private func dotPosition(from start: Double, moved mm: Double) -> Double {
        let n = Double(grid), cell = min(n - 1, max(0, (start * n).rounded(.down)))
        return min(1 - 0.15 / n, max(0.15 / n, (cell + 0.5 + mm / Self.growDistance) / n))
    }

    /// Cells moved. The dot starts at the middle of a cell, so it reaches the next one after half a step;
    /// the slack past that point stops flicker.
    private static func cells(_ mm: Double, now: Int) -> Int {
        let steps = mm / growDistance
        return abs(steps - Double(now)) < 0.5 + growSlack / growDistance ? now : Int(steps.rounded())
    }

    private static func distance(_ a: Touch, _ b: Touch) -> Double {
        hypot((a.x - b.x) * padWidth, (a.y - b.y) * padHeight)
    }
}
