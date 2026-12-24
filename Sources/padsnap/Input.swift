import AppKit
import CMultitouch
import PadKit

/// Reads the pad and the modifier keys, and holds the cursor still while a hotkey is down.
/// The event tap has its own thread so a slow app or redraw never delays system input.
final class Input {
    static let shared = Input()
    /// Called on the main queue, in order: what happened, where the dot is, and how far between two cards the finger is.
    var onUpdate: ((_ effects: [Effect], _ dot: CGPoint?, _ lean: Double?) -> Void)?

    private let lock = NSLock()
    private var machine = GestureMachine()
    private var enabled = true, paused = false
    private var touched = false
    private var buttonDown = false
    private var swallowedButtons = Set<Int64>()
    private var swallowClicksUntil = 0.0
    private var slowest = 0.0 // seconds spent on one event
    private var tap: CFMachPort?
    private var devices: [AnyObject] = []

    private static let escKey: Int64 = 53, zKey: Int64 = 6
    /// Left and right key codes.
    private static let codes: [(Keys, [CGKeyCode])] = [(.fn, [63]), (.control, [59, 62]), (.option, [58, 61]), (.shift, [56, 60]), (.command, [55, 54])]

    func start() -> Bool {
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved, .scrollWheel,
                                    .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, _ in
            Input.shared.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return false }
        self.tap = tap
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()

        devices = MTDeviceCreateList().takeRetainedValue() as [AnyObject]
        for d in devices {
            let p = Unmanaged.passUnretained(d).toOpaque()
            MTRegisterContactFrameCallback(p) { _, touches, count, time, _ in
                Input.shared.handleTouches(UnsafeBufferPointer(start: touches, count: Int(count)), at: time)
                return 0
            }
            _ = MTDeviceStart(p, 0)
        }
        return !devices.isEmpty
    }

    func setEnabled(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        enabled = on
        if !on { emit(machine.cancel()) }
    }

    /// While a hotkey is being recorded.
    func setPaused(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        paused = on
        if on { emit(machine.cancel()) }
    }

    func setHotkeys(_ all: [Keys: Mode]) { lock.lock(); machine.hotkeys = all; lock.unlock() }

    func enter(_ mode: Mode) { lock.lock(); machine.enter(mode); lock.unlock() }

    func setGrid(_ n: Int) { lock.lock(); machine.grid = n; lock.unlock() }

    /// Ends a session whose key-up never arrived, for example after a password field took over the keyboard.
    func endIfKeyReleased() {
        lock.lock(); defer { lock.unlock() }
        let up = Self.codes.contains { key, codes in machine.held.contains(key) && !codes.contains { CGEventSource.keyState(.hidSystemState, key: $0) } }
        if machine.isActive && up { emit(machine.cancel()) }
    }

    /// The longest any event was held up since the last call, in milliseconds.
    func takeSlowest() -> Double {
        lock.lock(); defer { slowest = 0; lock.unlock() }
        return slowest * 1000
    }

    func stop() { if let tap { CGEvent.tapEnable(tap: tap, enable: false) } }

    private func emit(_ effects: [Effect]) {
        if !effects.isEmpty { DispatchQueue.main.async { self.onUpdate?(effects, nil, nil) } }
    }

    private func handleTouches(_ raw: UnsafeBufferPointer<MTTouch>, at time: Double) {
        // States 3 and 4 are "making contact" and "touching"; the rest are hovering or leaving.
        let touches = raw.filter { $0.state == 3 || $0.state == 4 }
            .map { Touch(id: Int($0.ident), x: Double($0.x), y: Double($0.y)) }
        lock.lock(); defer { lock.unlock() }
        if machine.isActive && !touches.isEmpty { touched = true }
        let effects = machine.touches(touches, at: time)
        let dot = machine.dot, lean = machine.lean
        if !effects.isEmpty || dot != nil || lean != nil { DispatchQueue.main.async { self.onUpdate?(effects, dot, lean) } }
    }

    /// Returns true to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        defer {
            slowest = max(slowest, ProcessInfo.processInfo.systemUptime - now)
            lock.unlock()
        }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .flagsChanged:
            let keys = Keys(event.flags)
            if machine.isActive {
                // Tap-to-click can fire just after the finger lifts.
                if touched && !keys.isSuperset(of: machine.held) { swallowClicksUntil = now + 0.3 }
            } else {
                touched = false
                if !enabled || paused || buttonDown { return false }
            }
            emit(machine.keys(keys))
            return false
        case .keyDown:
            guard machine.isActive else { return false }
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == Self.zKey, let effects = machine.undo() {
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { emit(effects) }
                return true
            }
            // Any other key ends the session, so Fn+arrow and similar still work. Only Esc is consumed.
            emit(machine.cancel())
            return code == Self.escKey
        case .leftMouseDown, .rightMouseDown:
            if machine.isActive || now < swallowClicksUntil {
                swallowedButtons.insert(event.getIntegerValueField(.mouseEventButtonNumber))
                return true
            }
            buttonDown = true
            return false
        case .leftMouseUp, .rightMouseUp:
            // A swallowed press must have its release swallowed too, and a delivered press must get its release.
            if swallowedButtons.remove(event.getIntegerValueField(.mouseEventButtonNumber)) != nil { return true }
            buttonDown = false
            return false
        default:
            return machine.isActive
        }
    }
}

private extension Keys {
    init(_ f: CGEventFlags) {
        self = []
        for (flag, key) in [(CGEventFlags.maskSecondaryFn, Keys.fn), (.maskControl, .control), (.maskAlternate, .option), (.maskShift, .shift), (.maskCommand, .command)] where f.contains(flag) { insert(key) }
    }
}
