import PadKit
import SwiftUI

/// What the setup window has so far. Hotkeys are saved when the user leaves the hotkey step.
final class Setup: ObservableObject {
    enum Step: Int, CaseIterable { case access, hand, hotkeys, practice }
    @Published var step = Step.access
    @Published var hand: Hand { didSet { if hand != oldValue { mirror(from: oldValue) } } }
    @Published var hotkeys: [String: Hotkey]
    @Published var allowed = AXIsProcessTrusted()
    @Published var previews = Previews.allowed
    /// The practice window.
    @Published var place = Span(cols: 3...8, rows: 3...8, grid: 12)
    @Published var placed = false
    @Published var opened: String?
    private var suggested: [String: Hotkey] = [:]
    private let settings = Settings.shared

    init() { hand = settings.hand; hotkeys = settings.hotkeys }

    func suggestion(_ id: String) -> Hotkey? {
        if let s = suggested[id] { return s }
        return switch id {
        case "switcher": Hotkey(.fn)
        case "windows": Hotkey(hand == .left ? [.fn, .control] : [.fn, .command])
        case "launcher": Hotkey(.fn, key: 49)
        default: nil
        }
    }

    /// The old hotkeys come back as suggestions in the same place for the other hand.
    private func mirror(from old: Hand) {
        if hand == settings.hand { hotkeys = settings.hotkeys; suggested = [:]; return }
        suggested = hotkeys.mapValues { $0.mirrored(to: hand) }.filter { $0.value.problem(hand) == nil }
        hotkeys = [:]
    }

    func save() { settings.use(hand, hotkeys) }
}

struct SetupView: View {
    @ObservedObject var setup: Setup
    let allowPreviews: () -> Void
    let done: () -> Void
    @ObservedObject private var settings = Settings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text(title).font(.title.weight(.semibold))
                Text(subtitle).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 460).padding(.top, 34)
            Group {
                switch setup.step {
                case .access: access
                case .hand: hand
                case .hotkeys: hotkeys
                case .practice: practice
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Back") { go(-1) }.opacity(setup.step == .access ? 0 : 1).disabled(setup.step == .access)
                Spacer()
                HStack(spacing: 7) {
                    ForEach(Setup.Step.allCases, id: \.self) { Circle().fill($0 == setup.step ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 6, height: 6) }
                }
                .accessibilityElement().accessibilityLabel("Step \(setup.step.rawValue + 1) of 4")
                Spacer()
                Button(setup.step == .practice ? "Done" : "Continue") { setup.step == .practice ? done() : go(1) }
                    .keyboardShortcut(.defaultAction).disabled(setup.step == .access && !setup.allowed)
            }
            .padding(20)
        }
        .frame(width: 620, height: 600)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if setup.allowed != AXIsProcessTrusted() { setup.allowed.toggle() }
            if setup.previews != Previews.allowed { setup.previews.toggle() }
        }
    }

    private func go(_ d: Int) {
        if setup.step == .hotkeys && d > 0 { setup.save() }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { setup.step = Setup.Step(rawValue: setup.step.rawValue + d)! }
    }

    private var title: String {
        switch setup.step {
        case .access: "Welcome to Padsnap"
        case .hand: "Which hand is on the trackpad?"
        case .hotkeys: "Choose your hotkeys"
        case .practice: "Try it"
        }
    }

    private var subtitle: String {
        switch setup.step {
        case .access: "Hold a hotkey and use the trackpad to place windows and switch between them."
        case .hand: "Your other hand holds the keys. The keys it can reach are lit."
        case .hotkeys: "Hold \(Keys.fn.text(setup.hand)), alone or with other lit keys. You can change these at any time."
        case .practice: "This only moves the practice window. Your own windows stay where they are."
        }
    }

    // MARK: Steps

    private var access: some View {
        VStack(spacing: 12) {
            permission("accessibility", "Accessibility", "Needed to move windows and read your hotkeys.", setup.allowed) {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            }
            permission("rectangle.on.rectangle", "Screen Recording", "Optional. Shows a picture of each window when you switch. Pictures never leave your Mac.", setup.previews, allowPreviews)
        }
        .frame(width: 500)
    }

    private func permission(_ symbol: String, _ name: String, _ why: String, _ on: Bool, _ allow: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(why).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if on { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button("Allow\u{2026}", action: allow) }
        }
        .padding(16).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private var hand: some View {
        VStack(spacing: 24) {
            Picker("Trackpad hand", selection: Binding(get: { setup.hand.other }, set: { setup.hand = $0.other })) {
                Text("Left").tag(Hand.left); Text("Right").tag(Hand.right)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            Keyboard(hand: setup.hand)
        }
    }

    private var hotkeys: some View {
        VStack(spacing: 14) {
            Keyboard(hand: setup.hand).scaleEffect(0.82).frame(height: 190).padding(.top, 18)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(settings.features) { f in
                        HStack {
                            Image(nsImage: f.icon ?? NSImage()).renderingMode(.template).resizable().scaledToFit().frame(width: 22, height: 22).accessibilityHidden(true)
                            Text(f.name)
                            Spacer()
                            HotkeyField(feature: f, hand: setup.hand, hotkeys: $setup.hotkeys, suggestion: setup.suggestion(f.id), scope: "setup:")
                        }
                        .padding(.vertical, 7)
                        if f.id != settings.features.last?.id { Divider() }
                    }
                }
            }
            .frame(width: 500)
        }
    }

    private var practice: some View {
        VStack(spacing: 18) {
            GeometryReader { g in
                let f = setup.place.frame(in: CGRect(origin: .zero, size: g.size), padding: 6)
                RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.gradient)
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 4) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.6)).frame(width: 6, height: 6) } }.padding(7)
                    }
                    .frame(width: f.width, height: f.height).position(x: f.midX, y: f.midY)
                    .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1), value: setup.place)
            }
            .frame(width: 340, height: 213).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement().accessibilityLabel("Practice window")
            VStack(alignment: .leading, spacing: 12) {
                if let h = setup.hotkeys["windows"] {
                    task(setup.placed, "Hold \(text(h)), touch a corner of the trackpad, then let go of the keys.", setup.placed ? "Placed. Slide two fingers to resize it." : nil)
                }
                if let h = setup.hotkeys["switcher"] {
                    task(setup.opened != nil, "Hold \(text(h)), slide down the trackpad to a card, then let go.", setup.opened.map { "You opened \($0)." })
                }
                if setup.hotkeys["windows"] == nil && setup.hotkeys["switcher"] == nil {
                    Text("Go back and set a hotkey for Window Management or the Switcher to practice.").foregroundStyle(.secondary)
                }
            }
            .frame(width: 440, alignment: .leading)
        }
    }

    private func text(_ h: Hotkey) -> String { h.text(setup.hand, name: Keyboard.typed) }

    private func task(_ done: Bool, _ what: String, _ note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : .secondary).accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(what)
                Text(note ?? " ").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// Stand-ins for apps and windows, so practice opens nothing.
struct PracticeCards: CardSource {
    let id: String
    func entries(for pid: pid_t) -> [Entry] {
        [("Notes", "note.text"), ("Mail", "envelope"), ("Music", "music.note"), ("Photos", "photo"), ("Maps", "map")]
            .map { Entry(Card(title: $0.0, detail: "Practice", icon: Card.symbol($0.1)), .nothing) }
    }
}
