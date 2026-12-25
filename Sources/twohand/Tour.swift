import PadKit
import SwiftUI

/// One gesture to learn. The tour teaches those whose plugin has a hotkey.
enum Lesson: CaseIterable {
    case place, swipe, undo, apps, windows, deck

    var plugin: String {
        switch self {
        case .place, .swipe, .undo: "windows"
        case .apps, .windows: "switcher"
        case .deck: "launcher"
        }
    }

    var title: String {
        switch self {
        case .place: "Place a window"
        case .swipe: "Fill half the screen"
        case .undo: "Undo it"
        case .apps: "Switch apps"
        case .windows: "Switch windows"
        case .deck: "Open an app from the Deck"
        }
    }

    func text(_ keys: String, undo: String) -> String {
        switch self {
        case .place: "Hold \(keys) and touch the top left corner of the trackpad. Let go of the keys to place the window."
        case .swipe: "Hold \(keys) and swipe two fingers to the left. Let go of the keys."
        case .undo: "Hold \(keys) and press \(undo). The window goes back."
        case .apps: "Hold \(keys) and slide down the left half of the trackpad. Let go of the keys on the app you want."
        case .windows: "Hold \(keys) and slide down the right half. These are the windows of one app."
        case .deck: "Hold \(keys) and tap a square. Its place on the card is its place on the trackpad."
        }
    }
}

final class Tour: ObservableObject {
    @Published private(set) var lessons: [Lesson] = []
    @Published private(set) var index = 0
    @Published private(set) var result: String? // set once the gesture worked, until the next lesson
    /// The practice window.
    @Published private(set) var place = Span(cols: 3...8, rows: 3...8, grid: 12)
    private var before: Span?

    /// Nil when there is nothing left to learn.
    var lesson: Lesson? { lessons.indices.contains(index) ? lessons[index] : nil }

    func start(_ hotkeys: [String: Hotkey], hasApps: Bool) {
        lessons = Lesson.allCases.filter { hotkeys[$0.plugin] != nil && ($0 != .deck || hasApps) }
        index = 0; result = nil; before = nil
        place = Span(cols: 3...8, rows: 3...8, grid: 12)
    }

    func next() {
        index += 1; result = nil
        if lesson == .undo && before == nil { put(Span(cols: 0...0, rows: 0...1, grid: 2)) } // after skipping, there is still something to undo
    }

    func placed(_ span: Span, swiped: Bool) {
        put(span)
        if lesson == .place || lesson == .swipe && swiped { finish("Placed.") }
    }

    func undo() {
        guard let old = before else { return }
        place = old; before = nil
        if lesson == .undo { finish("It is back.") }
    }

    func picked(_ name: String, from list: String) {
        if lesson == .apps && list == "apps" || lesson == .windows && list == "windows" { finish("You picked \(name).") }
    }

    func opened(_ name: String) {
        if lesson == .deck { finish("That would open \(name).") }
    }

    private func put(_ span: Span) { before = place; place = span }

    private func finish(_ text: String) {
        guard result == nil else { return }
        result = text
        let done = index
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if self.index == done && self.result != nil { self.next() } }
    }
}

struct TourView: View {
    @ObservedObject var tour: Tour
    let hotkeys: [String: Hotkey], hand: Hand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let lesson = tour.lesson {
            VStack(spacing: 26) {
                HStack(spacing: 24) {
                    PadDemo(lesson: lesson, undo: undo).id(lesson)
                    if lesson.plugin == "windows" {
                        Image(systemName: "arrow.right").font(.title2).foregroundStyle(.tertiary)
                        screen
                    }
                }
                .frame(height: 150)
                VStack(spacing: 8) {
                    Text("\(tour.index + 1) of \(tour.lessons.count)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    Text(lesson.title).font(.title3.weight(.semibold))
                    Text(lesson.text(hotkeys[lesson.plugin]?.text(hand, name: Keyboard.typed) ?? "", undo: undo))
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 420, height: 100, alignment: .top)
                Group {
                    if let result = tour.result {
                        Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Skip This One") { tour.next() }.buttonStyle(.link)
                    }
                }
                .frame(height: 22)
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: tour.lessons.isEmpty ? "keyboard" : "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(tour.lessons.isEmpty ? Color.secondary : .green)
                Text(tour.lessons.isEmpty ? "Go back and set a hotkey to practice." : "Twohand is in the menu bar. You can change hotkeys and take this tour again in its Settings.")
                    .multilineTextAlignment(.center).frame(width: 340)
            }
        }
    }

    private var undo: String { let key = Hotkey.undoKey(hand); return Hotkey.name(of: key, typed: Keyboard.typed(key)) }

    private var screen: some View {
        GeometryReader { g in
            let f = tour.place.frame(in: CGRect(origin: .zero, size: g.size), padding: 6)
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.gradient)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.6)).frame(width: 5, height: 5) } }.padding(6)
                }
                .frame(width: f.width, height: f.height).position(x: f.midX, y: f.midY)
                .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1), value: tour.place)
        }
        .frame(width: 224, height: 136).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement().accessibilityLabel("Practice window")
    }
}

/// A small trackpad that keeps showing the gesture.
private struct PadDemo: View {
    let lesson: Lesson, undo: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let size = CGSize(width: 224, height: 136) // the shape of a real trackpad
    private let start = Date()

    /// Where each finger lands and where it goes, from the top left.
    private var fingers: [(from: CGPoint, to: CGPoint)] {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
        switch lesson {
        case .place, .deck: return [(p(0.17, 0.2), p(0.17, 0.2))]
        case .swipe: return [(p(0.62, 0.55), p(0.27, 0.55)), (p(0.74, 0.47), p(0.39, 0.47))]
        case .undo: return []
        case .apps: return [(p(0.25, 0.38), p(0.25, 0.8))]
        case .windows: return [(p(0.75, 0.38), p(0.75, 0.8))]
        }
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { t in
            let time = reduceMotion ? 1.5 : t.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 2.4)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.quaternary.opacity(0.6))
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.quaternary)
                area
                if lesson == .undo {
                    Text(undo).font(.title2.weight(.medium)).frame(width: 52, height: 52)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background).shadow(color: .black.opacity(0.25), radius: 1, y: 1))
                        .scaleEffect(time > 0.8 && time < 1.2 ? 0.9 : 1).animation(reduceMotion ? nil : .snappy(duration: 0.15), value: time > 0.8 && time < 1.2)
                }
                ForEach(fingers.indices, id: \.self) { i in
                    let f = fingers[i], go = ease((time - 0.5) / 0.9)
                    Circle().fill(Color.accentColor).frame(width: 18, height: 18)
                        .scaleEffect(1.5 - 0.5 * ease(time / 0.25)) // lands
                        .opacity(ease(time / 0.25) * (1 - ease((time - 1.8) / 0.3)))
                        .position(x: f.from.x + (f.to.x - f.from.x) * go, y: f.from.y + (f.to.y - f.from.y) * go)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true) // the text says the same
    }

    /// The part of the trackpad to use.
    @ViewBuilder private var area: some View {
        let tint = Color.accentColor.opacity(0.16)
        switch lesson {
        case .apps, .windows:
            HStack(spacing: 8) {
                ForEach([Lesson.apps, .windows], id: \.self) { l in
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(l == lesson ? AnyShapeStyle(tint) : AnyShapeStyle(.clear))
                        .overlay(alignment: .top) { Text(l == .apps ? "Apps" : "Windows").font(.caption).foregroundStyle(l == lesson ? .primary : .tertiary).padding(.top, 8) }
                }
            }.padding(6)
        case .place, .deck:
            VStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { c in
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(r + c == 0 ? AnyShapeStyle(tint) : AnyShapeStyle(.quaternary.opacity(0.5)))
                        }
                    }
                }
            }.padding(6)
        case .swipe, .undo: EmptyView()
        }
    }

    private func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
}

/// Stand-ins for apps and windows, so practice opens nothing.
struct PracticeCards: CardSource {
    let id: String
    func entries(for pid: pid_t) -> [Entry] {
        id == "windows"
            ? ["Shopping list", "Trip plan", "Meeting notes", "Recipes"].map { Entry(Card(title: $0, detail: "Notes", icon: Card.symbol("note.text")), .nothing) }
            : [("Notes", "note.text"), ("Mail", "envelope"), ("Music", "music.note"), ("Photos", "photo"), ("Maps", "map")]
                .map { Entry(Card(title: $0.0, detail: "Practice", icon: Card.symbol($0.1)), .nothing) }
    }
}
