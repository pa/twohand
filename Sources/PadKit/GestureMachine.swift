import Foundation
import CoreGraphics

public struct Touch: Equatable, Sendable {
    public let id: Int
    public let x, y: Double // 0...1, origin bottom left
    public init(id: Int, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
}

/// What the cards show.
public enum List: Equatable, Sendable { case apps, windows, items }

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
    case hover(Int) // launcher square, 0...8 from the top left
    case launch(Int)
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
    static let resizeDistance = 8.0 // per twelfth of the screen
    static let tapTime = 0.35, tapDistance = 5.0

    private enum State: Equatable {
        case idle
        case waitForLift // a finger was already down when the keys were pressed
        case armed
        case span(Span)
        case waiting(Span) // chosen, finger lifted: placed when the keys are released
        case list(List, anchor: Double?) // no anchor while no finger is down: the cards wait
        case multi
        case resize(from: Span) // two fingers, not moved far enough yet
        case resizing(from: Span, Span)
        case launcher(cell: Int?, opening: Bool)
    }

    public var grid = 3
    public var hand = Hand.left
    /// Where the window is now, for resizing. Nil if there is no window.
    public var current: Span?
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
    private var blocked = false // cancelled: nothing opens until every key is up
    private var state = State.idle
    private var fingersDown = false
    private var startTime = 0.0
    private var origins: [Int: Touch] = [:]
    private var firstID = 0
    private var maxFingers = 0
    private var moved = 0.0
    private var right = 0, down = 0
    private var pending: Span? // chosen before this touch
    private var two: [Touch] = [] // where the resizing fingers started

    public init() {}
    public var isActive: Bool { state != .idle }

    // MARK: Keys

    /// Call with every modifier that is down, each time one changes.
    public mutating func keys(_ now: Keys) -> [Effect] {
        modifiers = now
        if now.isEmpty { blocked = false }
        guard isActive else {
            guard !blocked, let next = hotkeys[Hotkey(now)] else { return [] }
            return start(next, Hotkey(now), continuing: false)
        }
        if now == held.modifiers { return [] }
        if now.isSuperset(of: held.modifiers) {
            let longer = Hotkey(now, key: held.key)
            guard let next = hotkeys[longer] else {
                // On the way to a longer hotkey, or typing a shortcut.
                if shown { return cancel() }
                state = .idle
                return [.hide]
            }
            if shown && fingersDown { return [] } // the plugin cannot change under a finger
            return handOver(to: next, longer)
        }
        return release()
    }

    /// A key that is not a modifier. Nil means it is not part of a hotkey.
    public mutating func keyDown(_ key: Int) -> [Effect]? {
        if isActive && held.key == key { return [] }
        let hotkey = Hotkey(modifiers, key: key)
        guard !blocked, let next = hotkeys[hotkey] else { return nil }
        guard isActive else { return start(next, hotkey, continuing: false) }
        return shown && fingersDown ? [] : handOver(to: next, hotkey)
    }

    public mutating func keyUp(_ key: Int) -> [Effect] {
        if modifiers.isEmpty { blocked = false }
        return isActive && held.key == key ? release() : []
    }

    private mutating func handOver(to next: Mode, _ hotkey: Hotkey) -> [Effect] {
        commit() + (shown ? [.close] : []) + start(next, hotkey, continuing: true)
    }

    /// Part of the hotkey was let go. The modifiers still down may be a hotkey too.
    private mutating func release() -> [Effect] {
        if let next = hotkeys[Hotkey(modifiers)] { return handOver(to: next, Hotkey(modifiers)) }
        defer { state = .idle }
        return commit() + [.hide]
    }

    private mutating func start(_ next: Mode, _ hotkey: Hotkey, continuing: Bool) -> [Effect] {
        mode = next; held = hotkey; shown = false
        state = fingersDown ? .waitForLift : .armed
        return [.ready(continuing: continuing)]
    }

    /// Letting go confirms whatever is showing.
    private func commit() -> [Effect] {
        switch state {
        case .span(let s), .waiting(let s), .resizing(_, let s): return [.snap(s)]
        case .list: return [.choose]
        default: return []
        }
    }

    public mutating func cancel() -> [Effect] {
        guard isActive else { return [] }
        state = .idle; blocked = true
        return [.hide]
    }

    /// The Undo key. First drops a placement that has not happened yet. Nil means the key is not for us.
    public mutating func undo() -> [Effect]? {
        guard isActive, mode == .windows || mode == .switcher else { return nil }
        switch state {
        case .span, .waiting, .resizing:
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
        case .launcher: state = .launcher(cell: nil, opening: false)
        }
    }

    // MARK: Fingers

    public mutating func touches(_ touches: [Touch], at time: Double) -> [Effect] {
        fingersDown = !touches.isEmpty
        dot = nil; lean = nil
        guard isActive else { return [] }
        if touches.isEmpty { return lifted(at: time) }
        switch state {
        case .waitForLift: return []
        case .list(let list, let anchor): return browse(list, anchor, touches, at: time)
        case .launcher(let cell, let opening): return launcher(cell, opening, touches)
        default: break
        }

        var effects: [Effect] = []
        var starting = state == .armed
        if case .waiting = state { starting = true } // touching again changes the choice
        if starting {
            if case .waiting(let s) = state { pending = s } else { pending = nil }
            startTime = time; origins = [:]; maxFingers = 0; moved = 0; right = 0; down = 0; firstID = touches[0].id
        }
        if !shown {
            shown = true
            effects.append(.begin(mode))
        }
        follow(touches)
        if mode != .windows { return effects + open(touches[0]) }

        switch state {
        case .multi: return effects
        case .resize(let from): return effects + resize(from, nil, touches)
        case .resizing(let from, let now): return effects + resize(from, now, touches)
        default: break
        }
        if touches.count > 1 {
            right = 0; down = 0; two = touches
            if touches.count == 2, let from = pending ?? current { state = .resize(from: from) } else { state = .multi }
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

    /// Two fingers move the free edges of the window. A tap that hardly moves is left for `lifted`.
    private mutating func resize(_ from: Span, _ now: Span?, _ touches: [Touch]) -> [Effect] {
        if touches.count > 2 { state = .multi; return now == nil ? [] : [.clearPreview] }
        let pairs = two.compactMap { a in touches.first { $0.id == a.id }.map { (a, $0) } }
        guard pairs.count == 2 else { return [] } // fingers rarely lift together
        var dx = pairs.map { $1.x - $0.x }.reduce(0, +) / 2 * Self.padWidth, dy = pairs.map { $0.y - $1.y }.reduce(0, +) / 2 * Self.padHeight
        if abs(dy) < 0.4 * abs(dx) { dy = 0 } else if abs(dx) < 0.4 * abs(dy) { dx = 0 } // a slide is never quite straight
        right = Self.cells(dx, now: right, step: Self.resizeDistance)
        down = Self.cells(dy, now: down, step: Self.resizeDistance)
        if now == nil && right == 0 && down == 0 { return [] }
        let span = from.resized(right: right, down: down), n = Double(span.grid)
        dot = CGPoint(x: Double(span.cols.lowerBound + span.cols.upperBound + 1) / 2 / n, y: Double(span.rows.lowerBound + span.rows.upperBound + 1) / 2 / n)
        state = .resizing(from: from, span)
        return span == now ? [] : [.preview(span)]
    }

    private mutating func follow(_ touches: [Touch]) {
        for t in touches {
            if let o = origins[t.id] { moved = max(moved, Self.distance(o, t)) } else { origins[t.id] = t }
        }
        maxFingers = max(maxFingers, touches.count)
    }

    /// The first touch of everything except window management.
    private mutating func open(_ t: Touch) -> [Effect] {
        if mode == .launcher {
            state = .launcher(cell: Self.cell(t), opening: true)
            return [.hover(Self.cell(t))]
        }
        startTime = -.infinity // opening the cards is not a tap on one
        let list = mode == .switcher ? Self.half(t) : .items
        state = .list(list, anchor: t.y * Self.padHeight)
        lean = 0
        return list == .items ? [] : [.openList(list)]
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
        if list != .items, Self.half(origin) != list {
            // The slide that changes the list must not move the old cards first.
            guard abs(t.y - origin.y) * Self.padHeight >= Self.openDistance else { return [] }
            state = .list(Self.half(origin), anchor: y)
            return [.openList(Self.half(origin))]
        }
        var effects: [Effect] = []
        let turn = Self.stepDistance / 2 + Self.stepSlack
        while anchor - y >= turn { anchor -= Self.stepDistance; effects.append(.step(1)) }
        while y - anchor >= turn { anchor += Self.stepDistance; effects.append(.step(-1)) }
        state = .list(list, anchor: anchor)
        lean = (anchor - y) / Self.stepDistance
        return effects
    }

    private mutating func launcher(_ cell: Int?, _ opening: Bool, _ touches: [Touch]) -> [Effect] {
        follow(touches)
        let now = Self.cell(touches[0])
        guard now != cell else { return [] }
        state = .launcher(cell: now, opening: opening)
        return [.hover(now)]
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
        case .launcher(let cell, let opening):
            state = .launcher(cell: nil, opening: false)
            if opening && quick { return [] } // the first tap only shows the squares
            return cell.map { [.launch($0)] } ?? []
        case .span(let s), .resizing(_, let s):
            state = .waiting(s)
            return []
        case .waiting: return []
        case .multi, .resize:
            state = .armed
            return maxFingers == 2 && quick ? [.tidy] : []
        default:
            state = .armed
            return []
        }
    }

    private static func half(_ t: Touch) -> List { t.x < 0.5 ? .apps : .windows }

    private static func cell(_ t: Touch) -> Int {
        min(2, max(0, Int((1 - t.y) * 3))) * 3 + min(2, max(0, Int(t.x * 3)))
    }

    private func dotPosition(from start: Double, moved mm: Double) -> Double {
        let n = Double(grid), cell = min(n - 1, max(0, (start * n).rounded(.down)))
        return min(1 - 0.15 / n, max(0.15 / n, (cell + 0.5 + mm / Self.growDistance) / n))
    }

    /// Cells moved. The dot starts at the middle of a cell, so it reaches the next one after half a step;
    /// the slack past that point stops flicker.
    private static func cells(_ mm: Double, now: Int, step: Double = growDistance) -> Int {
        let steps = mm / step
        return abs(steps - Double(now)) < 0.5 + growSlack / growDistance ? now : Int(steps.rounded())
    }

    private static func distance(_ a: Touch, _ b: Touch) -> Double {
        hypot((a.x - b.x) * padWidth, (a.y - b.y) * padHeight)
    }
}
