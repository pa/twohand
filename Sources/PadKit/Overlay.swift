import AppKit

/// One card in the switcher.
public struct Card {
    public let title, detail: String
    public let icon: NSImage?
    public var picture: CGImage?
    public init(title: String, detail: String, icon: NSImage?, picture: CGImage? = nil) {
        self.title = title; self.detail = detail; self.icon = icon; self.picture = picture
    }

    /// A white SF Symbol, falling back to a puzzle piece for a name macOS does not know.
    public static func symbol(_ name: String?) -> NSImage? {
        let look = NSImage.SymbolConfiguration(pointSize: 80, weight: .regular).applying(.init(paletteColors: [.white]))
        return [name ?? "", "puzzlepiece.extension"].lazy.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.withSymbolConfiguration(look) }.first
    }
}

enum Ring {
    /// The short way round to a card, and how visible it is: 1 in its place, 0 where it changes ends.
    /// Two cards are too few for a loop, so they stay a plain row.
    static func place(_ distance: CGFloat, of count: Int) -> (d: CGFloat, visible: CGFloat) {
        guard count > 2 else { return (distance, 1) }
        let n = CGFloat(count), left = CGFloat((count - 1) / 2) + 0.5, right = n - left
        var d = (distance + left).truncatingRemainder(dividingBy: n)
        if d < 0 { d += n }
        d -= left
        return (d, min(1, (d < 0 ? left + d : right - d) * 2))
    }
}

/// How one row of cards turns into the next.
public enum CardMove { case fresh, into, back }

/// Click-through panel with three faces: a small pad that previews where the window will go, a row of cards to flip through,
/// and the launcher.
/// Everything moves through Core Animation, so nothing is redrawn while the finger moves.
public final class Overlay: NSPanel {
    private let root = FlippedView()
    private let outline = CALayer(), shape = CALayer(), dot = CALayer()
    private var tiles: [CALayer] = []
    private let miniStage = FlippedView(), flowStage = NSView()
    private let row = CALayer() // holds the cards and gives them depth
    private lazy var mini = Self.glass(around: miniStage, radius: 24)
    private lazy var flow = Self.glass(around: flowStage, radius: 30)
    private let deckStage = FlippedView()
    private lazy var deck = Self.glass(around: deckStage, radius: 30)
    private var squares: [NSView] = []
    private let titleLabel = NSTextField(labelWithString: ""), detailLabel = NSTextField(labelWithString: "")
    private var cards: [Card] = [], cardLayers: [CardLayer] = []
    private var grid = 3
    private var padding: CGFloat = 0
    private var selected = 0
    private var note: String?
    private var previewing = false
    private var showing = false

    private static let miniSize = CGSize(width: 264, height: 168), miniInset: CGFloat = 12, gap: CGFloat = 2.5
    private static let flowSize = CGSize(width: 980, height: 400), floor: CGFloat = 122 // where the cards stand
    private static let deckSize = CGSize(width: 520, height: 344)
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var stage: CGRect { miniStage.bounds.insetBy(dx: Self.miniInset, dy: Self.miniInset) }

    public init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        appearance = NSAppearance(named: .darkAqua)
        contentView = root
        [root, miniStage, flowStage, deckStage].forEach { $0.wantsLayer = true }

        let accent = NSColor.controlAccentColor
        outline.borderColor = accent.cgColor; outline.borderWidth = 3; outline.cornerRadius = 14
        outline.backgroundColor = accent.withAlphaComponent(0.1).cgColor
        shape.backgroundColor = accent.withAlphaComponent(0.9).cgColor; shape.cornerRadius = 7
        [outline, shape].forEach { $0.cornerCurve = .continuous }
        dot.bounds = CGRect(x: 0, y: 0, width: 12, height: 12); dot.cornerRadius = 6
        dot.backgroundColor = .white
        dot.shadowColor = .black; dot.shadowOffset = .zero; dot.shadowOpacity = 0.35; dot.shadowRadius = 2
        root.layer?.addSublayer(outline)

        row.anchorPoint = CGPoint(x: 0.5, y: 0.58) // the vanishing point: the middle of the front card
        row.actions = ["sublayers": NSNull()] // or removing a card leaves a ghost of the whole row
        flowStage.layer?.addSublayer(row)
        flowStage.layer?.cornerRadius = 30
        flowStage.layer?.masksToBounds = true
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold); titleLabel.textColor = .white
        detailLabel.font = .systemFont(ofSize: 13); detailLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        for l in [titleLabel, detailLabel] {
            l.alignment = .center; l.lineBreakMode = .byTruncatingTail
            flowStage.addSubview(l)
        }
        for v in [mini, flow, deck] { v.alphaValue = 0; root.addSubview(v) }
    }

    /// The content sits on top of the glass, not inside it, because glass tints whatever it contains.
    private static func glass(around content: NSView, radius: CGFloat) -> NSView {
        let box = NSView(), back: NSView
        if #available(macOS 26, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = radius
            g.tintColor = NSColor.black.withAlphaComponent(0.45)
            back = g
        } else {
            let v = NSVisualEffectView()
            v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = radius; v.layer?.cornerCurve = .continuous; v.layer?.masksToBounds = true
            back = v
        }
        for v in [back, content] { v.autoresizingMask = [.width, .height]; box.addSubview(v) }
        return box
    }

    /// `pad` shows the small pad for placing windows. Without it, show cards or the launcher next.
    public func begin(on screen: NSScreen, grid: Int, padding: CGFloat, pad: Bool = true) {
        self.grid = grid; self.padding = padding
        previewing = false
        setFrame(screen.visibleFrame, display: true)
        animate(0) { layOut() }
        flow.alphaValue = 0; deck.alphaValue = 0
        mini.alphaValue = pad ? 1 : 0
        if !showing { alphaValue = 0 }
        showing = true
        orderFrontRegardless()
        fade(self, to: 1, 0.14)
    }

    private func layOut() {
        let b = root.bounds
        mini.frame = CGRect(x: (b.width - Self.miniSize.width) / 2, y: b.height - Self.miniSize.height - 48, width: Self.miniSize.width, height: Self.miniSize.height)
        let w = min(b.width - 60, Self.flowSize.width)
        flow.frame = CGRect(x: (b.width - w) / 2, y: (b.height - Self.flowSize.height) / 2, width: w, height: Self.flowSize.height)
        row.bounds = CGRect(origin: .zero, size: flow.frame.size)
        row.position = CGPoint(x: w / 2, y: Self.flowSize.height * row.anchorPoint.y)
        deck.frame = CGRect(x: (b.width - Self.deckSize.width) / 2, y: (b.height - Self.deckSize.height) / 2, width: Self.deckSize.width, height: Self.deckSize.height)
        titleLabel.frame = CGRect(x: 60, y: 48, width: w - 120, height: 22)
        detailLabel.frame = CGRect(x: 60, y: 26, width: w - 120, height: 18)

        let host = miniStage.layer!
        tiles.forEach { $0.removeFromSuperlayer() }
        tiles = (0..<grid * grid).map { i in
            let t = CALayer(), c = i % grid, r = i / grid
            t.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
            t.cornerRadius = 7; t.cornerCurve = .continuous
            place(t, Span(cols: c...c, rows: r...r, grid: grid).frame(in: stage).insetBy(dx: Self.gap, dy: Self.gap))
            host.addSublayer(t)
            return t
        }
        for l in [shape, dot] { l.removeFromSuperlayer(); host.addSublayer(l) }
        [shape, outline, dot].forEach { $0.opacity = 0 }
    }

    // MARK: Placing a window

    /// `dot` is 0...1 from the top left.
    public func highlight(_ span: Span, dot p: CGPoint) {
        let target = span.frame(in: stage).insetBy(dx: Self.gap, dy: Self.gap)
        let full = span.frame(in: root.bounds, padding: padding)
        if !previewing {
            // Grow from slightly smaller at the target instead of flying in from the last position.
            animate(0) {
                place(shape, target.insetBy(dx: target.width * 0.04, dy: target.height * 0.04))
                place(outline, full.insetBy(dx: full.width * 0.04, dy: full.height * 0.04))
                setDot(p)
            }
            CATransaction.flush()
            previewing = true
        }
        animate(0.24) {
            place(shape, target); place(outline, full)
            [shape, outline, dot].forEach { $0.opacity = 1 }
        }
    }

    public func moveDot(to p: CGPoint) {
        guard previewing else { return }
        animate(0.08) { setDot(p) } // a short glide hides the pad's sampling steps
    }

    private func setDot(_ p: CGPoint) {
        dot.position = CGPoint(x: stage.minX + p.x * stage.width, y: stage.minY + p.y * stage.height)
    }

    /// Back to the empty pad.
    public func clearHighlight() {
        previewing = false
        animate(0.2) { [shape, outline, dot].forEach { $0.opacity = 0 } }
        dropCards()
        fade(flow, to: 0, 0.12); fade(deck, to: 0, 0.12)
        fade(mini, to: 1, 0.12)
    }

    // MARK: Cards

    /// `into` opens the front card: it stays where it is and becomes the new front card, while the new row fans out from behind it.
    /// `back` is the reverse.
    public func showCards(_ new: [Card], selected at: Int = 0, move: CardMove = .fresh) {
        let old = cardLayers, oldFront = selected, seamless = move != .fresh && !old.isEmpty && !new.isEmpty
        cards = new; selected = at; note = nil
        cardLayers = new.map { CardLayer($0, scale: backingScaleFactor) }
        previewing = false
        updateLabels()
        animate(0) {
            cardLayers.forEach { $0.stand(in: row) }
            if !seamless { old.forEach { $0.slot.removeFromSuperlayer() } }
            arrange(at: Double(at) + (seamless ? 0 : 0.6)) // a fresh row glides in from slightly off centre
        }
        if seamless {
            swap(old, front: oldFront, into: move == .into, at: at) // in the same frame, or the new cards flash in place first
        } else {
            CATransaction.flush()
            spring(0.4) { arrange(at: Double(at)) }
        }
        animate(0.15) { [shape, outline, dot].forEach { $0.opacity = 0 } }
        fade(mini, to: 0, 0.12); fade(deck, to: 0, 0.12)
        fade(flow, to: 1, 0.14)
    }

    /// Only the slots move here. The cards inside them already follow the finger, so scrolling can start before this ends.
    private func swap(_ old: [CardLayer], front: Int, into: Bool, at: Int) {
        let middle = flow.bounds.width / 2, seconds = 0.42
        for (i, card) in cardLayers.enumerated() where i != at {
            card.slot.slide(from: (card.position.x - middle) * (into ? -0.9 : 0.6), to: 0, fade: (0, 1), seconds, still: reduceMotion)
        }
        for (i, card) in old.enumerated() {
            if i == front {
                // The new front card shows the same picture in the same place, so the old one can go at once.
                if cards[at].picture != nil { card.slot.removeFromSuperlayer(); continue }
                card.slot.zPosition = 1
                card.slot.slide(from: 0, to: 0, fade: (1, 0), 0.16, still: true)
            } else {
                card.slot.slide(from: 0, to: (card.position.x - middle) * (into ? 0.6 : -0.9), fade: (1, 0), seconds, still: reduceMotion)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { old.forEach { $0.slot.removeFromSuperlayer() } }
    }

    /// Puts a label on a card, or clears it, and explains in the caption.
    public func mark(_ index: Int?, label: String, note: String?) {
        for (i, c) in cardLayers.enumerated() { c.mark(i == index ? label : nil) }
        self.note = note
        updateLabels()
    }

    private func dropCards() {
        let old = cardLayers
        cardLayers = []; cards = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { old.forEach { $0.slot.removeFromSuperlayer() } }
    }

    // MARK: Launcher

    /// Up to nine squares, from the top left. Nil leaves a square empty.
    public func showLauncher(_ items: [(name: String, icon: NSImage?)?]) {
        squares.forEach { $0.removeFromSuperview() }
        let inset: CGFloat = 16, w = (Self.deckSize.width - inset * 2) / 3, h = (Self.deckSize.height - inset * 2) / 3
        squares = (0..<9).map { i in
            let v = FlippedView(frame: CGRect(x: inset + CGFloat(i % 3) * w, y: inset + CGFloat(i / 3) * h, width: w, height: h).insetBy(dx: 4, dy: 4))
            v.wantsLayer = true
            v.layer?.cornerRadius = 16; v.layer?.cornerCurve = .continuous
            v.layer?.backgroundColor = Self.squareColor(false, empty: !items.indices.contains(i) || items[i] == nil)
            if items.indices.contains(i), let item = items[i] {
                let icon = NSImageView(frame: CGRect(x: v.bounds.midX - 20, y: 14, width: 40, height: 40))
                icon.image = item.icon; icon.imageScaling = .scaleProportionallyUpOrDown
                let label = NSTextField(labelWithString: item.name)
                label.frame = CGRect(x: 6, y: v.bounds.height - 28, width: v.bounds.width - 12, height: 18)
                label.font = .systemFont(ofSize: 13, weight: .medium); label.textColor = .white
                label.alignment = .center; label.lineBreakMode = .byTruncatingTail
                v.addSubview(icon); v.addSubview(label)
            }
            deckStage.addSubview(v)
            return v
        }
        previewing = false
        dropCards()
        animate(0.15) { [shape, outline, dot].forEach { $0.opacity = 0 } }
        fade(mini, to: 0, 0.12); fade(flow, to: 0, 0.12)
        fade(deck, to: 1, 0.14)
    }

    public func hover(_ index: Int) {
        animate(0.12) {
            for (i, v) in squares.enumerated() { v.layer?.backgroundColor = Self.squareColor(i == index, empty: v.subviews.isEmpty) }
        }
    }

    private static func squareColor(_ on: Bool, empty: Bool) -> CGColor {
        empty ? NSColor.white.withAlphaComponent(0.04).cgColor : on ? NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor : NSColor.white.withAlphaComponent(0.12).cgColor
    }

    public func setPreview(_ image: CGImage, at index: Int) {
        guard cardLayers.indices.contains(index) else { return }
        animate(0.18) { cardLayers[index].show(image) }
    }

    public func select(_ index: Int) {
        selected = index
        updateLabels()
        spring(0.32) { arrange(at: Double(index)) }
    }

    /// Leans the row towards the next card as the finger moves; -0.5...0.5 of a card or so.
    public func lean(_ amount: Double) {
        guard !cardLayers.isEmpty else { return }
        let last = Double(cardLayers.count - 1)
        var at = Double(selected) + amount
        if last < 2 { at = at < 0 ? at * 0.35 : at > last ? last + (at - last) * 0.35 : at } // too few to loop: a soft stop
        animate(0.12) { arrange(at: at) }
    }

    private func updateLabels() {
        guard cards.indices.contains(selected) else { titleLabel.stringValue = ""; detailLabel.stringValue = ""; return }
        titleLabel.stringValue = cards[selected].title
        let detail = note ?? cards[selected].detail
        detailLabel.stringValue = (detail.isEmpty ? "" : detail + " \u{00B7} ") + "\(selected + 1) of \(cards.count)"
    }

    private func arrange(at position: Double) {
        for (i, card) in cardLayers.enumerated() { pose(card, CGFloat(Double(i) - position), of: cardLayers.count) }
    }

    /// `d` is how many cards from the front it stands. `spread` 0 gathers the row behind the front card; above 1 pushes it outwards.
    /// The row is a loop of `count` cards. A card leaving one end fades out there and fades in at the other.
    private func pose(_ card: CardLayer, _ distance: CGFloat, of count: Int, spread: CGFloat = 1) {
        let (d, visible) = Ring.place(distance, of: count), near = max(-1, min(1, d))
        let changedEnds = card.place.map { abs($0 - d) > CGFloat(count) / 2 } ?? false
        card.place = d
        if changedEnds {
            // Jump there unseen instead of flying across the others.
            CATransaction.begin(); CATransaction.setDisableActions(true)
            [card, card.slot].forEach { $0.removeAllAnimations() }
        }
        card.position = CGPoint(x: flow.bounds.width / 2 + (near * 235 + (d - near) * 84) * spread, y: Self.floor)
        card.zPosition = -abs(near) * 150 - abs(d) * 12
        card.slot.zPosition = -abs(d)
        // Turns early, so two cards changing places are both edge-on enough to clear each other.
        let turn = near * (2 - abs(near)) * 58 * min(1, spread)
        card.transform = CATransform3DMakeRotation(-turn * .pi / 180, 0, 1, 0)
        card.opacity = Float(max(0, min(1, 4.6 - abs(d))) * visible)
        card.shade.opacity = Float(min(0.5, abs(d) * 0.3))
        if changedEnds {
            CATransaction.commit()
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0; a.duration = 0.15
            card.add(a, forKey: "opacity")
        }
    }

    // MARK: Shared

    public func end() {
        showing = false
        fade(self, to: 0, 0.18) { [weak self] in
            guard let self, !self.showing else { return }
            self.orderOut(nil)
            self.cardLayers.forEach { $0.removeFromSuperlayer() } // do not keep pictures of windows
            self.row.sublayers = nil
            self.cardLayers = []; self.cards = []
        }
    }

    private func place(_ layer: CALayer, _ f: CGRect) {
        layer.bounds = CGRect(origin: .zero, size: f.size)
        layer.position = CGPoint(x: f.midX, y: f.midY)
    }

    private func animate(_ seconds: Double, _ changes: () -> Void) {
        let seconds = reduceMotion ? 0 : seconds
        CATransaction.begin()
        CATransaction.setDisableActions(seconds == 0)
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        changes()
        CATransaction.commit()
    }

    /// Apple's standard spring, without bounce. A new target takes over from wherever the card is now.
    private func spring(_ seconds: Double, then: (() -> Void)? = nil, _ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(reduceMotion)
        CATransaction.setCompletionBlock(then)
        SpringLayer.spring = seconds
        changes()
        SpringLayer.spring = nil
        CATransaction.commit()
    }

    private func fade(_ target: NSAnimatablePropertyContainer, to alpha: CGFloat, _ seconds: Double, then: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = seconds
            if let w = target as? NSWindow { w.animator().alphaValue = alpha } else if let v = target as? NSView { v.animator().alphaValue = alpha }
        }, completionHandler: then)
    }

    private final class FlippedView: NSView { override var isFlipped: Bool { true } }
}

/// A card standing on the floor with its reflection below. It shows the app icon until a window picture arrives.
/// Follows the card spring while one is set.
private class SpringLayer: CALayer {
    static var spring: Double?

    func slide(from: CGFloat, to: CGFloat, fade: (Float, Float), _ seconds: Double, still: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        opacity = fade.1
        CATransaction.commit()
        let alpha = CABasicAnimation(keyPath: "opacity")
        alpha.fromValue = fade.0; alpha.duration = min(seconds, 0.25)
        alpha.timingFunction = CAMediaTimingFunction(name: .easeOut)
        add(alpha, forKey: "fade")
        guard !still else { return }
        let move = CASpringAnimation(perceptualDuration: seconds, bounce: 0)
        move.keyPath = "transform.translation.x"
        move.fromValue = from; move.toValue = to
        move.duration = move.settlingDuration
        move.fillMode = .forwards; move.isRemovedOnCompletion = to == 0
        add(move, forKey: "slide")
    }

    override func action(forKey event: String) -> CAAction? {
        guard let seconds = SpringLayer.spring, ["position", "zPosition", "transform", "opacity"].contains(event) else { return super.action(forKey: event) }
        let a = CASpringAnimation(perceptualDuration: seconds, bounce: 0)
        a.keyPath = event
        a.fromValue = presentation()?.value(forKey: event) ?? value(forKey: event)
        a.duration = a.settlingDuration
        return a
    }
}

private final class CardLayer: SpringLayer {
    /// Cards sharing one 3D space cut through each other where they overlap. Each card gets its own flat slot,
    /// so the nearer one simply covers the other.
    let slot = SpringLayer()
    var place: CGFloat? // cards from the front, when last arranged
    static let box = CGSize(width: 380, height: 236)
    let shade = CALayer()
    private var tag: CALayer?
    private let face = CALayer(), icon = CALayer(), mirror = CALayer(), mirrorIcon = CALayer(), fadeOut = CAGradientLayer()

    init(_ card: Card, scale: CGFloat) {
        super.init()
        anchorPoint = CGPoint(x: 0.5, y: 0)
        var rect = CGRect(x: 0, y: 0, width: 256, height: 256)
        let picture = card.icon?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        for l in [face, mirror] {
            l.backgroundColor = NSColor(white: 0.17, alpha: 1).cgColor
            l.cornerRadius = 12; l.cornerCurve = .continuous; l.masksToBounds = true
            l.contentsGravity = .resizeAspectFill
            l.minificationFilter = .trilinear
            addSublayer(l)
        }
        face.borderWidth = 1; face.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        for (l, host) in [(icon, face), (mirrorIcon, mirror)] {
            l.contents = picture; l.contentsGravity = .resizeAspect; l.contentsScale = scale
            host.addSublayer(l)
        }
        shade.backgroundColor = .black; shade.opacity = 0
        face.addSublayer(shade)
        mirror.opacity = 0.28
        mirror.transform = CATransform3DMakeScale(1, -1, 1)
        fadeOut.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
        fadeOut.startPoint = CGPoint(x: 0.5, y: 0); fadeOut.endPoint = CGPoint(x: 0.5, y: 0.4)
        mirror.mask = fadeOut
        size(to: CGSize(width: 340, height: 212))
        if let picture = card.picture { show(picture) }
    }

    func stand(in row: CALayer) {
        slot.anchorPoint = row.anchorPoint; slot.bounds = row.bounds
        slot.position = CGPoint(x: row.bounds.width * row.anchorPoint.x, y: row.bounds.height * row.anchorPoint.y)
        slot.sublayerTransform.m34 = -1 / 900 // perspective
        slot.addSublayer(self)
        row.addSublayer(slot)
    }

    func mark(_ label: String?) {
        tag?.removeFromSuperlayer(); tag = nil
        guard let label else { return }
        let t = CALayer(), text = CATextLayer()
        text.string = label; text.font = NSFont.systemFont(ofSize: 13, weight: .semibold); text.fontSize = 13
        text.foregroundColor = .white; text.alignmentMode = .center; text.contentsScale = 2
        t.backgroundColor = NSColor.controlAccentColor.cgColor; t.cornerRadius = 12
        t.frame = CGRect(x: 10, y: bounds.height - 34, width: 58, height: 24)
        text.frame = CGRect(x: 0, y: 3, width: 58, height: 18)
        t.addSublayer(text); addSublayer(t); tag = t
    }

    override init(layer: Any) { super.init(layer: layer) } // Core Animation copies layers while animating
    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) {
        let w = CGFloat(image.width), h = CGFloat(image.height), fit = min(Self.box.width / w, Self.box.height / h)
        [face, mirror].forEach { $0.contents = image }
        size(to: CGSize(width: w * fit, height: h * fit))
        tag?.position.y = bounds.height - 22
        let s: CGFloat = 40 // the icon becomes a badge
        [icon, mirrorIcon].forEach { $0.frame = CGRect(x: bounds.width - s - 8, y: 8, width: s, height: s) }
    }

    private func size(to s: CGSize) {
        bounds = CGRect(origin: .zero, size: s)
        face.frame = bounds; shade.frame = bounds
        mirror.bounds = bounds; mirror.position = CGPoint(x: s.width / 2, y: -s.height / 2 - 3)
        fadeOut.frame = bounds
        [icon, mirrorIcon].forEach { $0.frame = CGRect(x: s.width / 2 - 52, y: s.height / 2 - 52, width: 104, height: 104) }
    }
}
