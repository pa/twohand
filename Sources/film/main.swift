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
        // The panel beside the screen is drawn later, from what happened when.
        let lines = log.map { l in [l.time - first!, l.keys, l.touches.map { [$0.x, 1 - $0.y] }, l.title, l.text] as [Any] }
        try JSONSerialization.data(withJSONObject: ["end": end - first!, "log": lines]).write(to: out.appendingPathComponent("log.json"))
        print("filmed \(String(format: "%.1f", end - first!)) s")
        exit(0)
    }
}

// MARK: The panel beside the screen

struct Panel: View {
    static let size = CGSize(width: 1920, height: 1080), screen = CGRect(x: 56, y: 118, width: 1300, height: 845)
    let keys: [String], fingers: [CGPoint], title: String, text: String, fade: Double
    private let blue = Color(red: 0.04, green: 0.52, blue: 1)
    private func key(_ name: String, _ label: String, _ symbol: String) -> some View {
        let on = keys.contains(name)
        return VStack(spacing: 5) { Text(symbol).font(.system(size: 26, weight: .medium)); Text(label).font(.system(size: 14)) }
            .foregroundStyle(on ? .white : .white.opacity(0.45)).frame(width: 116, height: 92)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(on ? AnyShapeStyle(blue) : AnyShapeStyle(.white.opacity(0.08))))
            .scaleEffect(on ? 0.95 : 1)
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { g, s in
                var p = Path(CGRect(origin: .zero, size: s))
                p.addPath(RoundedRectangle(cornerRadius: 28, style: .continuous).path(in: Self.screen))
                g.fill(p, with: .color(Color(white: 0.067)), style: FillStyle(eoFill: true))
                g.stroke(RoundedRectangle(cornerRadius: 28, style: .continuous).path(in: Self.screen), with: .color(.white.opacity(0.16)), lineWidth: 2)
            }
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.system(size: 46, weight: .semibold)).foregroundStyle(.white)
                    Text(text).font(.system(size: 25)).foregroundStyle(.white.opacity(0.65)).lineSpacing(5)
                }
                .opacity(fade).frame(width: 440, height: 340, alignment: .topLeading)
                HStack(spacing: 14) { key("fn", "fn", "\u{1F310}\u{FE0E}"); key("control", "control", "\u{2303}"); key("shift", "shift", "\u{21E7}") }.frame(width: 440, alignment: .leading)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 2)
                    ForEach(fingers.indices, id: \.self) { i in
                        Circle().fill(blue.opacity(0.3)).frame(width: 62, height: 62).overlay(Circle().fill(blue).frame(width: 34, height: 34)).position(x: fingers[i].x * 440, y: fingers[i].y * 267)
                    }
                }
                .frame(width: 440, height: 267).padding(.top, 36)
            }
            .offset(x: 1420, y: 208)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

@MainActor func panel() throws {
    let j = try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("log.json"))) as! [String: Any]
    let log = j["log"] as! [[Any]], end = j["end"] as! Double, begin = log[0][0] as! Double
    let ffmpeg = Process(), pipe = Pipe()
    ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    let r = Panel.screen
    ffmpeg.arguments = ["ffmpeg", "-loglevel", "error", "-y", "-ss", "\(begin)", "-i", out.appendingPathComponent("screen.mov").path,
                        "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "1920x1080", "-r", "60", "-i", "-", "-filter_complex",
                        "[0:v]fps=60,scale=\(Int(r.width)):\(Int(r.height)):flags=lanczos,tpad=stop_mode=clone:stop_duration=5,pad=1920:1080:\(Int(r.minX)):\(Int(r.minY)):color=0x111111[s];[s][1:v]overlay=shortest=1:format=auto,format=yuv420p[v]",
                        "-map", "[v]", "-c:v", "libx264", "-preset", "slow", "-crf", "14", out.appendingPathComponent("master.mp4").path]
    ffmpeg.standardInput = pipe
    try ffmpeg.run()
    var i = 0, last = "", frame = Data(), changed = begin
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    for n in 0..<Int((end - begin) * 60) {
        let t = begin + Double(n) / 60
        while i + 1 < log.count, (log[i + 1][0] as! Double) <= t { i += 1; if (log[i][3] as! String) != (log[i - 1][3] as! String) { changed = log[i][0] as! Double } }
        let l = log[i], fade = n < 5 ? 1 : min(1, (t - changed) / 0.25)
        let state = "\(l[1]) \(l[2]) \(l[3]) \(fade)"
        if state != last {
            last = state
            let v = Panel(keys: l[1] as! [String], fingers: (l[2] as! [[Double]]).map { CGPoint(x: $0[0], y: $0[1]) }, title: l[3] as! String, text: l[4] as! String, fade: fade)
            let image = ImageRenderer(content: v).cgImage!
            var data = Data(count: 1920 * 1080 * 4)
            data.withUnsafeMutableBytes {
                let c = CGContext(data: $0.baseAddress, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 1920 * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                c.draw(image, in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            }
            frame = data
        }
        try pipe.fileHandleForWriting.write(contentsOf: frame)
    }
    try pipe.fileHandleForWriting.close()
    ffmpeg.waitUntilExit()
    print("made master.mp4")
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if CommandLine.arguments.contains("--panel") { try MainActor.assumeIsolated { try panel() }; exit(0) }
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
