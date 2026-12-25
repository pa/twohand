import PadKit
import SwiftUI

/// What the setup window has so far. Hotkeys are saved when the user leaves the hotkey step.
final class Setup: ObservableObject {
    enum Step: Int, CaseIterable { case access, hand, hotkeys, practice }
    @Published var step = Step.access
    @Published var hand: Hand { didSet { if hand != oldValue { mirror(from: oldValue) } } }
    @Published var hotkeys: [String: Hotkey]
    @Published var allowed = Access.allowed
    @Published var previews = Previews.allowed
    let tour = Tour()
    private var suggested: [String: Hotkey] = [:]
    private let settings = Settings.shared

    init() { hand = settings.hand; hotkeys = settings.hotkeys }

    func suggestion(_ id: String) -> Hotkey? {
        suggested[id] ?? Feature.all.first { $0.id == id }?.suggestion(for: hand)
    }

    /// The old hotkeys come back as suggestions in the same place for the other hand.
    private func mirror(from old: Hand) {
        if hand == settings.hand { hotkeys = settings.hotkeys; suggested = [:]; return }
        suggested = hotkeys.mapValues { $0.mirrored(to: hand) }.filter { $0.value.problem(hand) == nil }
        hotkeys = [:]
    }

    func useSuggestions() { for f in Feature.all { hotkeys[f.id] = suggestion(f.id) } }

    func save() { settings.use(hand, hotkeys) }

    /// The tour has nothing to teach without hotkeys, so they come first.
    func startTour() {
        if hotkeys.isEmpty { step = .hotkeys; return }
        step = .practice
        tour.start(hotkeys, hasApps: (0..<Deck.size).contains { settings.deckApps[$0] != nil })
    }
}

struct SetupView: View {
    @ObservedObject var setup: Setup
    @ObservedObject var tour: Tour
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
                case .practice: TourView(tour: tour, hotkeys: setup.hotkeys, hand: setup.hand)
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
                if setup.step == .practice && tour.lesson != nil {
                    Button("Skip Tour", action: done)
                } else if setup.step == .hotkeys && setup.hotkeys.isEmpty {
                    Button("Use Suggested", action: setup.useSuggestions).keyboardShortcut(.defaultAction)
                } else {
                    Button(setup.step == .practice ? "Done" : "Continue") { setup.step == .practice ? done() : go(1) }
                        .keyboardShortcut(.defaultAction).disabled(setup.step == .access && !setup.allowed)
                }
            }
            .padding(20)
        }
        .frame(width: 620, height: 600)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if setup.allowed != Access.allowed { setup.allowed.toggle() }
            if setup.previews != Previews.allowed { setup.previews.toggle() }
        }
    }

    private func go(_ d: Int) {
        if setup.step == .hotkeys && d > 0 { setup.save() }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            let new = Setup.Step(rawValue: setup.step.rawValue + d)!
            if new == .practice { setup.startTour() } else { setup.step = new }
        }
    }

    private var title: String {
        switch setup.step {
        case .access: "Welcome to Twohand"
        case .hand: "Which hand is on the trackpad?"
        case .hotkeys: "Choose your hotkeys"
        case .practice: tour.lesson != nil ? "Try it" : tour.lessons.isEmpty ? "No hotkeys yet" : "You're ready"
        }
    }

    private var subtitle: String {
        switch setup.step {
        case .access: "Hold a hotkey and use the trackpad to place windows and switch between them."
        case .hand: "Your other hand holds the keys. The keys it can reach are lit."
        case .hotkeys: "Hold \(Keys.fn.text(setup.hand)), alone or with other lit keys. You can change these at any time."
        case .practice: tour.lesson == nil ? "" : "This is only practice. Your own windows stay where they are."
        }
    }

    // MARK: Steps

    private var access: some View {
        VStack(spacing: 12) {
            permission("accessibility", Access.name, "Needed to move windows and read your hotkeys." + (setup.allowed ? "" : " " + Access.steps), setup.allowed, Access.ask)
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
        .padding(16).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    ForEach(Feature.all) { f in
                        HStack {
                            Image(nsImage: f.icon ?? NSImage()).renderingMode(.template).resizable().scaledToFit().frame(width: 22, height: 22).accessibilityHidden(true)
                            Text(f.name)
                            Spacer()
                            HotkeyField(feature: f, hand: setup.hand, hotkeys: $setup.hotkeys, suggestion: setup.suggestion(f.id), scope: "setup:")
                        }
                        .padding(.vertical, 7)
                        if f.id != Feature.all.last?.id { Divider() }
                    }
                }
            }
            .frame(width: 500)
        }
    }
}
