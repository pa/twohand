// Films the demo for the website: the real gestures and the real overlay, over windows that are only drawings.
// Covers the main screen for about 40 seconds, and records nothing but its own windows. Run ./film.sh.
import AVFoundation
import PadKit
import ScreenCaptureKit
import SwiftUI

let out = URL(fileURLWithPath: CommandLine.arguments[1])

// MARK: The pretend desktop

struct Page: View {
    let kind: String, title: String
    private func bars(_ widths: [CGFloat], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 11) { ForEach(widths.indices, id: \.self) { RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color).frame(maxWidth: widths[$0]).frame(height: 9) } }
    }
    private var dark: Bool { kind == "Terminal" }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) }
                Spacer()
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(dark ? .white.opacity(0.8) : .black.opacity(0.7))
                Spacer()
                Color.clear.frame(width: 52, height: 1)
            }
            .padding(.horizontal, 14).frame(height: 40).background(dark ? Color(white: 0.17) : Color(white: 0.94))
            content.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading).background(dark ? Color(white: 0.11) : .white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.black.opacity(0.18)))
    }

    @ViewBuilder private var content: some View {
        let ink = Color.black.opacity(0.13)
        switch kind {
        case "Safari":
            let sky: [Color] = title == "Lisbon in winter" ? [.orange, .pink] : title == "Train times" ? [.teal, .blue] : [.green, .mint]
            VStack(spacing: 30) {
                LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .bottomTrailing).frame(height: 230)
                VStack(alignment: .leading, spacing: 26) {
                    Text(title).font(.system(size: 38, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                    ForEach(0..<6) { i in bars(i % 2 == 0 ? [610, 660, 590, 640, 420] : [650, 600, 630, 280], ink) }
                }.frame(maxWidth: 660, alignment: .leading).padding(.horizontal, 32)
            }
        case "Notes":
            VStack(alignment: .leading, spacing: 15) {
                Text("Packing list").font(.system(size: 26, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                ForEach(["Passport", "Rain jacket", "Camera", "Two books", "Charger", "Good shoes"], id: \.self) { t in
                    HStack(spacing: 10) {
                        Image(systemName: ["Passport", "Camera"].contains(t) ? "checkmark.circle.fill" : "circle").foregroundStyle(.orange)
                        Text(t).foregroundStyle(.black.opacity(0.75))
                    }.font(.system(size: 17))
                }
            }.padding(30)
        case "Calendar":
            VStack(alignment: .leading, spacing: 16) {
                Text("January").font(.system(size: 28, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                VStack(spacing: 5) {
                    ForEach(0..<5) { r in
                        HStack(spacing: 5) {
                            ForEach(0..<7) { c in
                                let d = r * 7 + c + 1
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.045)).overlay(alignment: .topLeading) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(d <= 31 ? "\(d)" : "").font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
                                        if [3, 9, 14, 15, 16, 22, 28].contains(d) { RoundedRectangle(cornerRadius: 3).fill(d > 13 && d < 17 ? Color.orange : .red.opacity(0.8)).frame(height: 8) }
                                    }.padding(8)
                                }
                            }
                        }
                    }
                }
            }.padding(24)
        default:
            VStack(alignment: .leading, spacing: 9) {
                ForEach(["% git status", "On branch main", "nothing to commit, working tree clean", "% swift test", "Executed 44 tests, with 0 failures", "% "], id: \.self) { l in
                    Text(l).foregroundStyle(l.hasPrefix("%") ? .white : .white.opacity(0.6))
                }
            }.font(.system(size: 15, design: .monospaced)).padding(22)
        }
    }
}

final class Pretend {
    let app, title: String, view: NSView, picture: CGImage?
    var filled = false
    init(_ app: String, _ title: String, _ frame: CGRect) {
        self.app = app; self.title = title
        let page = Page(kind: app, title: title)
        view = NSHostingView(rootView: page)
        view.frame = frame
        view.shadow = { let s = NSShadow(); s.shadowBlurRadius = 24; s.shadowOffset = CGSize(width: 0, height: -10); s.shadowColor = .black.withAlphaComponent(0.45); return s }()
        picture = MainActor.assumeIsolated { let r = ImageRenderer(content: page.frame(width: 900, height: 600)); r.scale = 1; return r.cgImage }
    }
}

final class Desk: NSView { override var isFlipped: Bool { true } }

struct Wallpaper: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.13, green: 0.2, blue: 0.42), Color(red: 0.36, green: 0.3, blue: 0.62), Color(red: 0.88, green: 0.53, blue: 0.5)], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 18) {
                Text("Finder").fontWeight(.bold); Text("File"); Text("Edit"); Text("View"); Text("Go"); Text("Window")
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("Fri 9 Jan  9:41")
            }.font(.system(size: 13)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 37).background(.black.opacity(0.18))
        }
    }
}

// MARK: Running the gestures

final class Film: NSObject, SCStreamOutput {
    let screen = NSScreen.screens[0], overlay = Overlay(), stage: NSWindow, desk = Desk()
    var machine = GestureMachine()
    var open: [Pretend] = [] // front first
    var all: [String: [Pretend]] = [:]
    var cards: [Pretend] = [], selected = 0, list = List.apps, dot = CGPoint.zero
    let deck = ["Finder", "Safari", "Mail", "Notes", "Calendar", "Music", "Photos", "Maps", "Terminal"]
    let padding: CGFloat = 8
    var log: [(time: Double, keys: [String], touches: [Touch], title: String, text: String)] = []
    var keys: [String] = [], touches: [Touch] = [], caption = ("", "")
    var area: CGRect { let v = screen.visibleFrame; return CGRect(x: v.minX, y: screen.frame.maxY - v.maxY, width: v.width, height: v.height) }

    var writer: AVAssetWriter!, input: AVAssetWriterInput!, stream: SCStream!, first: Double?

    override init() {
        stage = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        stage.level = .floating; stage.isReleasedWhenClosed = false
        let back = NSHostingView(rootView: Wallpaper()); back.frame = CGRect(origin: .zero, size: screen.frame.size)
        desk.frame = back.frame; desk.wantsLayer = true
        desk.addSubview(back); stage.contentView = desk
        let w = screen.frame.width, h = screen.frame.height
        all = ["Safari": [Pretend("Safari", "Lisbon in winter", CGRect(x: w * 0.3, y: h * 0.12, width: w * 0.5, height: h * 0.66)),
                          Pretend("Safari", "Train times", CGRect(x: w * 0.4, y: h * 0.2, width: w * 0.45, height: h * 0.6)),
                          Pretend("Safari", "Soup recipes", CGRect(x: w * 0.34, y: h * 0.16, width: w * 0.45, height: h * 0.6))],
               "Notes": [Pretend("Notes", "Packing list", CGRect(x: w * 0.12, y: h * 0.3, width: w * 0.32, height: h * 0.5))],
               "Calendar": [Pretend("Calendar", "Calendar", CGRect(x: w * 0.5, y: h * 0.38, width: w * 0.42, height: h * 0.52))],
               "Terminal": [Pretend("Terminal", "Terminal", CGRect(x: w * 0.3, y: h * 0.36, width: w * 0.36, height: h * 0.4))]]
        for p in [all["Calendar"]![0], all["Safari"]![2], all["Safari"]![1], all["Safari"]![0], all["Notes"]![0]] { front(p) }
        machine.hotkeys = [Hotkey([.fn, .control]): .windows, Hotkey(.fn): .switcher, Hotkey([.fn, .shift]): .launcher]
        stage.orderFrontRegardless()
        overlay.begin(on: screen, grid: 3, padding: padding); overlay.end() // so it can be recorded from the start
    }

    func front(_ p: Pretend) {
        open.removeAll { $0 === p }; open.insert(p, at: 0)
        desk.addSubview(p.view) // moves it to the top
    }
    func icon(_ app: String) -> NSImage? {
        let u = ["/System/Applications/\(app).app", "/Applications/\(app).app", "/System/Applications/Utilities/\(app).app", "/System/Library/CoreServices/\(app).app"].first { FileManager.default.fileExists(atPath: $0) }
        return u.map { NSWorkspace.shared.icon(forFile: $0) }
    }

    func apply(_ e: Effect) {
        switch e {
        case .begin(let mode):
            overlay.begin(on: screen, grid: 3, padding: padding, pad: mode == .windows)
            if mode == .launcher {
                overlay.showDeck(deck.map { n in Overlay.Square(name: n, icon: icon(n), isOpen: open.contains { $0.app == n }) }, sides: ["Apps", "Plugins"], side: 0, page: 0, of: 1)
            }
        case .preview(let s): overlay.highlight(s, dot: dot)
        case .clearPreview: overlay.clearHighlight()
        case .openList(let l):
            let into = l == .windows && !cards.isEmpty, from = cards.isEmpty ? nil : cards[selected]
            var seen = Set<String>()
            cards = l == .apps ? open.filter { seen.insert($0.app).inserted } : open.filter { $0.app == (from ?? open[0]).app }
            selected = 0; list = l
            overlay.showCards(cards.map { Card(title: l == .apps ? $0.app : $0.title, detail: l == .apps ? "" : $0.app, icon: icon($0.app), picture: $0.picture) }, move: into ? .into : .fresh, sides: ["Apps", "Windows"], side: l == .apps ? 0 : 1)
        case .step(let d): selected = ((selected + d) % cards.count + cards.count) % cards.count; overlay.select(selected)
        case .choose:
            let p = cards[selected]
            // As in the app: the first pick of a window fills the screen.
            if p !== open[0], !p.filled { p.filled = true; p.view.frame = area.insetBy(dx: padding, dy: padding) }
            front(p)
        case .snap(let s): open[0].filled = true; open[0].view.frame = s.frame(in: area, padding: padding)
        case .hover(let i): overlay.hover(i)
        case .launch(let i, _): if let p = all[deck[i]]?.first { front(p) }
        case .hide: overlay.end(); cards = []
        default: break
        }
    }

    func note() { log.append((CACurrentMediaTime(), keys, touches, caption.0, caption.1)) }
    func sync<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
    func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    func hold(_ names: [String]) {
        let k: Keys = names.reduce([]) { $0.union(["fn": .fn, "control": .control, "shift": .shift][$1]!) }
        sync { self.keys = names; self.note(); self.machine.keys(k).forEach(self.apply); if !names.isEmpty && names != ["fn"] { self.machine.reveal().forEach(self.apply) } }
    }
    func touch(_ t: [Touch]) {
        sync {
            self.touches = t; self.note()
            let e = self.machine.touches(t, at: CACurrentMediaTime())
            if let d = self.machine.dot { self.dot = d }
            e.forEach(self.apply)
            if let d = self.machine.dot { self.overlay.moveDot(to: d) }
            if let l = self.machine.lean, !self.cards.isEmpty { self.overlay.lean(l) }
        }
    }
    private var id = 0
    /// Fingers land, rest, move, and stay down. Points are from the top left.
    func glide(_ paths: [(CGPoint, CGPoint)], rest: Double = 0.35, for seconds: Double, until: (() -> Bool)? = nil) {
        id += 10
        func at(_ k: Double) -> [Touch] { paths.enumerated().map { Touch(id: id + $0, x: $1.0.x + ($1.1.x - $1.0.x) * k, y: 1 - ($1.0.y + ($1.1.y - $1.0.y) * k)) } }
        touch(at(0)); wait(rest)
        let begin = CACurrentMediaTime()
        while true {
            let t = min(1, (CACurrentMediaTime() - begin) / seconds)
            touch(at(until == nil ? t * t * (3 - 2 * t) : t))
            if t == 1 || until.map({ sync($0) }) == true { break }
            wait(1 / 120)
        }
    }
    func say(_ title: String, _ text: String) { sync { self.caption = (title, text); self.note() } }

    func play() {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        say("Two hands", "One holds a key. The other uses the trackpad."); wait(2.2)

        say("Touch to place", "The trackpad is your screen. Touch where the window should go."); wait(0.7)
        hold(["fn", "control"]); wait(0.5)
        glide([(p(0.16, 0.2), p(0.16, 0.62))], for: 0.7); wait(0.7); hold([]); touch([]); wait(1.3)

        say("Slide to switch apps", "Left half for apps."); wait(0.6)
        hold(["fn"]); wait(0.3)
        glide([(p(0.25, 0.2), p(0.25, 0.8))], for: 2.2) { self.cards.indices.contains(self.selected) && self.cards[self.selected].app == "Safari" && abs(self.machine.lean ?? 1) < 0.08 }
        wait(0.7); hold([]); touch([]); wait(1.2)

        say("Slide to switch windows", "Right half for windows of the same app."); wait(0.6)
        hold(["fn"]); wait(0.3)
        glide([(p(0.75, 0.2), p(0.75, 0.9))], for: 2.4) { self.selected == 1 && abs(self.machine.lean ?? 1) < 0.08 }
        wait(0.8); hold([]); touch([]); wait(1.2)

        say("Swipe to snap", "Two fingers for halves, corners or the whole screen."); wait(0.6)
        hold(["fn", "control"]); wait(0.4)
        glide([(p(0.36, 0.55), p(0.66, 0.55)), (p(0.48, 0.47), p(0.78, 0.47))], for: 0.6); wait(0.6); hold([]); touch([]); wait(1.3)

        say("Tap to open", "Your apps, always in the same place. Keep holding and tap more."); wait(0.6)
        hold(["fn", "shift"]); wait(0.8)
        for (x, y) in [(0.5, 0.5), (0.83, 0.83)] { glide([(p(x, y), p(x, y))], rest: 0.12, for: 0.05); touch([]); wait(0.9) }
        hold([]); wait(1.4)
        say("Twohand", "Free for Mac."); wait(2)
    }

    // MARK: Recording

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let mine = content.windows.filter { $0.owningApplication?.processID == getpid() && [stage.windowNumber, overlay.windowNumber].contains(Int($0.windowID)) }
        guard mine.count == 2, let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { fatalError("windows to record: \(mine.count) of 2") }
        let c = SCStreamConfiguration()
        c.width = Int(screen.frame.width * 2); c.height = Int(screen.frame.height * 2)
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.showsCursor = false; c.queueDepth = 8
        writer = try AVAssetWriter(outputURL: out.appendingPathComponent("screen.mov"), fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: c.width, AVVideoHeightKey: c.height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 60_000_000]])
        input.expectsMediaDataInRealTime = true
        writer.add(input); writer.startWriting()
        stream = SCStream(filter: SCContentFilter(display: display, including: mine), configuration: c, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film"))
        try await stream.startCapture()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, a[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        if first == nil { first = b.presentationTimeStamp.seconds; writer.startSession(atSourceTime: b.presentationTimeStamp) }
        if input.isReadyForMoreMediaData { input.append(b) }
    }

    func finish() async throws {
        let end = CACurrentMediaTime()
        try await stream.stopCapture()
        input.markAsFinished(); await writer.finishWriting()
        // The edit draws the keys and fingers later, from what happened when.
        let lines = log.map { l in [l.time - first!, l.keys, l.touches.map { [$0.x, 1 - $0.y] }, l.title, l.text] as [Any] }
        try JSONSerialization.data(withJSONObject: ["end": end - first!, "log": lines]).write(to: out.appendingPathComponent("log.json"))
        print("filmed \(String(format: "%.1f", end - first!)) s")
        exit(0)
    }
}

// MARK: The edit

func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * x * (x * (6 * x - 15) + 10) }
func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
let blue = Color(red: 0.04, green: 0.52, blue: 1)

/// Words arrive one after another, blue at first.
struct Words: View {
    let text: String, time: Double // since the first word
    var gap = 0.13
    var body: some View {
        let words = text.split(separator: " ")
        words.indices.reduce(Text("")) { all, i in
            let k = ease((time - Double(i) * gap) / 0.3), white = ease((time - Double(i) * gap - 0.2) / 0.4)
            return all + Text(words[i] + " ").foregroundColor(Color(red: mix(0.04, 1, white), green: mix(0.52, 1, white), blue: 1).opacity(k))
        }
    }
}

struct Finger { var at: CGPoint, trail: [CGPoint], landed: Double, alpha: Double }

/// Everything beside the filmed screen, in the coordinates of the wide shot.
struct Column: View {
    static let origin = CGPoint(x: 1420, y: 208), pad = CGSize(width: 440, height: 267), padTop: CGFloat = 468
    let keys: [Double], fingers: [Finger], title: String, text: String, time: Double // since the caption changed
    private func key(_ on: Double, _ label: String, _ symbol: String) -> some View {
        VStack(spacing: 5) { Text(symbol).font(.system(size: 26, weight: .medium)); Text(label).font(.system(size: 14)) }
            .foregroundStyle(.white.opacity(mix(0.45, 1, on))).frame(width: 116, height: 92)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.08)))
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(blue.opacity(on)))
            .scaleEffect(1 - 0.05 * on)
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 14) {
                Words(text: title, time: time).font(.system(size: 46, weight: .semibold))
                Text(text).font(.system(size: 25)).foregroundStyle(.white.opacity(0.65 * ease((time - 0.35) / 0.4))).lineSpacing(5)
            }.frame(width: 440, alignment: .topLeading)
            HStack(spacing: 14) { key(keys[0], "fn", "\u{1F310}\u{FE0E}"); key(keys[1], "control", "\u{2303}"); key(keys[2], "shift", "\u{21E7}") }.offset(y: 340)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.white.opacity(0.08))
                RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 2)
                ForEach(fingers.indices, id: \.self) { i in
                    let f = fingers[i], r = f.landed / 0.5
                    ForEach(f.trail.indices, id: \.self) { n in
                        let k = Double(n + 1) / Double(f.trail.count)
                        Circle().fill(blue.opacity(0.10 * k)).frame(width: 34 * k, height: 34 * k).position(x: f.trail[n].x * 440, y: f.trail[n].y * 267)
                    }
                    if r < 1 { Circle().strokeBorder(blue.opacity(0.7 * (1 - r)), lineWidth: 3).frame(width: 34 + 80 * ease(r), height: 34 + 80 * ease(r)).position(x: f.at.x * 440, y: f.at.y * 267) }
                    Circle().fill(RadialGradient(colors: [blue.opacity(0.55), blue.opacity(0)], center: .center, startRadius: 8, endRadius: 56)).frame(width: 112, height: 112)
                        .overlay(Circle().fill(blue).frame(width: 34, height: 34)).opacity(f.alpha).position(x: f.at.x * 440, y: f.at.y * 267)
                }
            }
            .frame(width: Self.pad.width, height: Self.pad.height).offset(y: Self.padTop)
        }
        .frame(width: 440, height: 740, alignment: .topLeading)
    }
}

struct Shot { var x, y, zoom: Double } // what the camera looks at, in the wide shot

@MainActor final class Edit {
    let size = CGSize(width: 1920, height: 1080), screen = CGRect(x: 56, y: 118, width: 1300, height: 845)
    let log: [(time: Double, keys: [String], fingers: [CGPoint], title: String, text: String)]
    let intro = 4.6, outro = 3.4, from: Double, to: Double
    var moves: [(at: Double, takes: Double, shot: Shot)]
    let icon = NSImage(contentsOfFile: "Artwork/AppIcon.icns")!
    var length: Double { intro + (to - from) + outro }

    init() throws {
        let j = try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("log.json"))) as! [String: Any]
        let log = (j["log"] as! [[Any]]).map { l in (time: l[0] as! Double, keys: l[1] as! [String], fingers: (l[2] as! [[Double]]).map { CGPoint(x: $0[0], y: $0[1]) }, title: l[3] as! String, text: l[4] as! String) }
        self.log = log
        func said(_ t: String) -> Double { log.first { $0.title == t }!.time }
        let from = said("Touch to place") - 0.1, intro = intro
        self.from = from; to = said("Twohand") - 0.15
        let wide = Shot(x: 960, y: 540, zoom: 1)
        moves = [(0, 0, Shot(x: 1330, y: 594, zoom: 3)), (1.75, 0.85, Shot(x: 1440, y: 809, zoom: 2.1)), (3.75, 1.1, wide)]
        // Frame the action and the trackpad together, then step back for the result.
        for (title, shot) in [("Slide to switch apps", Shot(x: 1080, y: 600, zoom: 1.2)), ("Slide to switch windows", Shot(x: 1080, y: 600, zoom: 1.2)),
                              ("Swipe to snap", Shot(x: 1080, y: 610, zoom: 1.2)), ("Tap to open", Shot(x: 1080, y: 600, zoom: 1.2))] {
            let hold = log.first { $0.title == title && !$0.keys.isEmpty }!.time, release = log.first { $0.title == title && $0.time > hold && $0.keys.isEmpty }!.time
            moves += [(hold - from + intro - 0.45, 0.9, shot), (release - from + intro - 0.1, 0.9, wide)]
        }
        moves.append((intro + to - from, 1.1, Shot(x: 1640, y: 809, zoom: 3.4)))
    }

    func camera(_ t: Double) -> Shot {
        var s = moves[0].shot
        for m in moves.dropFirst() where t > m.at {
            let k = ease((t - m.at) / m.takes)
            s = Shot(x: mix(s.x, m.shot.x, k), y: mix(s.y, m.shot.y, k), zoom: exp(mix(log2e(s.zoom), log2e(m.shot.zoom), k)))
        }
        return s
    }
    private func log2e(_ x: Double) -> Double { Foundation.log(x) }

    /// The time in the recording that belongs to a time in the film.
    func filmed(_ t: Double) -> Double { min(to, max(from, from + t - intro)) }

    func column(_ t: Double) -> Column {
        if t < intro { // not filmed: the key, then the finger
            var fingers: [Finger] = []
            if t > 2.6 {
                func at(_ t: Double) -> CGPoint { let k = ease((t - 2.85) / 0.75); return CGPoint(x: mix(0.3, 0.7, k), y: mix(0.68, 0.34, k)) }
                fingers = [Finger(at: at(t), trail: (0..<16).map { at(max(2.6, t - 0.32 + Double($0) * 0.02)) }, landed: t - 2.6, alpha: ease((t - 2.6) / 0.15) * (1 - ease((t - 3.75) / 0.25)))]
            }
            return Column(keys: [ease((t - 0.75) / 0.15) * (1 - ease((t - 3.75) / 0.2)), 0, 0], fingers: fingers, title: "", text: "", time: 0)
        }
        let r = filmed(t), i = log.lastIndex { $0.time <= r } ?? 0, l = log[i]
        func level(_ k: String) -> Double {
            let on = l.keys.contains(k), change = log[...i].last { $0.keys.contains(k) != on }?.time
            let since = change.map { c in r - (log.first { $0.time > c && $0.keys.contains(k) == on }?.time ?? r) } ?? 1
            return on ? ease(since / 0.14) : 1 - ease(since / 0.14)
        }
        var fingers: [Finger] = []
        if let n = log[...i].lastIndex(where: { !$0.fingers.isEmpty }) { // also for a moment after the finger lifts
            let gone = n == i ? 0 : r - log[n + 1].time
            if gone < 0.16 {
                let begin = (log[..<n].lastIndex { $0.fingers.count != log[n].fingers.count }.map { $0 + 1 }) ?? 0
                fingers = log[n].fingers.indices.map { f in
                    let trail = (0..<16).compactMap { k in log[begin...n].last { $0.time <= r - 0.32 + Double(k) * 0.02 }?.fingers[f] }
                    return Finger(at: log[n].fingers[f], trail: gone > 0 ? [] : trail, landed: r - log[begin].time, alpha: 1 - gone / 0.16)
                }
            }
        }
        let said = log[...i].last { $0.title != l.title }.map { b in log.first { $0.time > b.time && $0.title == l.title }!.time } ?? 0
        return Column(keys: [level("fn"), level("control"), level("shift")], fingers: fingers, title: l.title, text: l.text, time: max(r - said, 0))
    }

    private func draw(_ v: some View, in c: CGContext) { ImageRenderer(content: v).render { _, d in d(c) } }

    /// Draws one moment. The context has its origin at the top left.
    func frame(_ t: Double, _ picture: CGImage, in c: CGContext) {
        let cam = camera(t), end = t - intro - (to - from)
        c.setFillColor(CGColor(srgbRed: 0.067, green: 0.067, blue: 0.067, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
        c.saveGState()
        c.translateBy(x: size.width / 2, y: size.height / 2); c.scaleBy(x: cam.zoom, y: cam.zoom); c.translateBy(x: -cam.x, y: -cam.y)
        c.setAlpha(1 - ease((end - 0.45) / 0.5))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        let shown = ease((t - 3.7) / 0.8)
        if shown > 0 {
            c.saveGState(); c.setAlpha(shown)
            c.addPath(RoundedRectangle(cornerRadius: 28, style: .continuous).path(in: screen).cgPath); c.clip()
            c.translateBy(x: 0, y: screen.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high
            c.draw(picture, in: CGRect(x: screen.minX, y: 0, width: screen.width, height: screen.height))
            c.restoreGState()
        }
        c.saveGState(); c.translateBy(x: Column.origin.x, y: Column.origin.y + 740); c.scaleBy(x: 1, y: -1)
        draw(column(t), in: c)
        c.restoreGState()
        c.endTransparencyLayer()
        c.restoreGState()

        c.saveGState(); c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)
        for (text, a, b) in [("One hand holds a key.", 0.25, 1.75), ("The other uses the trackpad.", 2.15, 3.6)] where t > a && t < b + 0.4 {
            draw(Words(text: text, time: t - a, gap: 0.17).font(.system(size: 94, weight: .semibold)).tracking(-2).frame(width: 700, alignment: .leading)
                .opacity(1 - ease((t - b) / 0.35)).frame(width: 1920, height: 1080, alignment: .leading).padding(.leading, 150).frame(width: 1920, alignment: .leading), in: c)
        }
        if end > 0.6 {
            let k = ease((end - 0.6) / 0.7), out = 1 - ease((end - outro + 0.4) / 0.4) // ends dark, as it begins
            draw(VStack(spacing: 26) {
                Image(nsImage: icon).resizable().frame(width: 300, height: 300).scaleEffect(1.5 - 0.5 * k)
                Words(text: "Twohand", time: end - 1).font(.system(size: 104, weight: .semibold)).tracking(-2)
                Text("Free for Mac").font(.system(size: 34)).foregroundStyle(.white.opacity(0.65 * ease((end - 1.3) / 0.4)))
            }.opacity(k * out).frame(width: 1920, height: 1080), in: c)
        }
        c.restoreGState()
    }

    /// Renders part `part` of `parts`, so that several processes can share the work.
    func render(_ part: Int, _ parts: Int) throws {
        let frames = Int(length * 60), first = frames * part / parts, last = frames * (part + 1) / parts
        let asset = AVURLAsset(url: out.appendingPathComponent("even.mov"))
        let reader = try AVAssetReader(asset: asset)
        let track = asset.tracks(withMediaType: .video)[0]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.timeRange = CMTimeRange(start: CMTime(seconds: filmed(Double(first) / 60), preferredTimescale: 600), duration: .positiveInfinity)
        reader.add(output); reader.startReading()
        let ci = CIContext(), space = CGColorSpace(name: CGColorSpace.sRGB)!
        var picture: CGImage!, next = output.copyNextSampleBuffer()
        func context() -> CGContext {
            let c = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 1920 * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.translateBy(x: 0, y: 1080); c.scaleBy(x: 1, y: -1)
            return c
        }
        let one = context(), sum = context(); sum.concatenate(sum.ctm.inverted())
        let ffmpeg = Process(), pipe = Pipe()
        ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        ffmpeg.arguments = ["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "1920x1080", "-r", "60", "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-c:v", "libx264", "-preset", "fast", "-crf", "12", out.appendingPathComponent("part\(part).mp4").path]
        ffmpeg.standardInput = pipe
        try ffmpeg.run()
        for n in first..<last {
            try autoreleasepool {
                let t = Double(n) / 60, r = filmed(t)
                while let b = next, picture == nil || b.presentationTimeStamp.seconds <= r + 0.001 {
                    let image = CIImage(cvPixelBuffer: CMSampleBufferGetImageBuffer(b)!)
                    picture = ci.createCGImage(image, from: image.extent); next = output.copyNextSampleBuffer()
                }
                // Blur what the camera sweeps past, like a real one with its shutter open for half a frame.
                let a = camera(t), b = camera(t + 1 / 120), sweep = max(abs(a.x - b.x) * a.zoom, abs(a.y - b.y) * a.zoom, abs(b.zoom / a.zoom - 1) * 960)
                let samples = min(20, max(1, Int(sweep) + 1))
                for i in 0..<samples {
                    frame(t + Double(i) / Double(samples) / 120, picture, in: one)
                    sum.setAlpha(1 / Double(i + 1)); sum.draw(one.makeImage()!, in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
                }
                try pipe.fileHandleForWriting.write(contentsOf: Data(bytes: sum.data!, count: 1920 * 1080 * 4))
            }
        }
        try pipe.fileHandleForWriting.close(); ffmpeg.waitUntilExit()
        print("part \(part) done")
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let i = CommandLine.arguments.firstIndex(of: "--edit") {
    try MainActor.assumeIsolated { try Edit().render(Int(CommandLine.arguments[i + 1])!, Int(CommandLine.arguments[i + 2])!) }
    exit(0)
}
let film = Film()
func attempt(_ work: () async throws -> Void) async { do { try await work() } catch { print("failed: \(error)"); exit(1) } }
Task {
    await attempt {
        try await Task.sleep(for: .seconds(1))
        try await film.start()
        try await Task.sleep(for: .seconds(0.8))
    }
    Thread.detachNewThread { film.play(); Task { await attempt(film.finish) } }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 75) { print("took too long"); exit(1) } // never leave the screen covered
app.run()
