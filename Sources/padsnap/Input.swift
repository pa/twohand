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
    private var swallowedButtons = Set<Int64>(), swallowedKeys = Set<Int>()
    /// While a hotkey is being recorded, every key goes here instead, even ones macOS would act on, such as Command-Space.
    var onRecord: ((NSEvent) -> Void)?
    private var swallowClicksUntil = 0.0
    private var slowest = 0.0 // seconds spent on one event
    private var tap: CFMachPort?
    private var devices: [AnyObject] = []

    private static let escKey: Int64 = 53

    func start() -> Bool {
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .mouseMoved, .scrollWheel,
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

    func setHotkeys(_ all: [Hotkey: Mode], hand: Hand) {
        lock.lock(); defer { lock.unlock() }
        if hand != machine.hand { emit(machine.cancel()) }
        machine.hotkeys = all; machine.hand = hand
    }

    func enter(_ mode: Mode) { lock.lock(); machine.enter(mode); lock.unlock() }

    func setGrid(_ n: Int) { lock.lock(); machine.grid = n; lock.unlock() }

    /// Ends a session whose key-up never arrived, for example after a password field took over the keyboard.
    func endIfKeyReleased() {
        lock.lock(); defer { lock.unlock() }
        let up = !Keys.baseCodes(for: machine.hand).contains { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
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

    /// Call with the lock held.
    private func revealSoon() {
        guard let delay = machine.revealDelay else { return }
        let session = machine.starts
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            lock.lock(); defer { lock.unlock() }
            if machine.starts == session { emit(machine.reveal()) }
        }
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
            swallowedKeys = []
            return false
        case .flagsChanged:
            let keys = Keys(flags: event.flags.rawValue, hand: machine.hand)
            if machine.isActive {
                // Tap-to-click can fire just after the finger lifts.
                if touched && !keys.contains(.fn) { swallowClicksUntil = now + 0.3 }
            } else {
                touched = false
                if !enabled || paused || buttonDown { machine.modifiers = keys; return false }
            }
            if !machine.isActive { machine.naturalScrolling = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true }
            let before = machine.starts
            emit(machine.keys(keys))
            if machine.starts != before { revealSoon() }
            return false
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode), again = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if again && swallowedKeys.contains(Int(code)) { return true }
            if paused {
                swallowedKeys.insert(Int(code))
                if let copy = event.copy() { DispatchQueue.main.async { NSEvent(cgEvent: copy).map { self.onRecord?($0) } } }
                return true
            }
            let wasActive = machine.isActive
            let before = machine.starts
            if enabled, !again, !buttonDown, let effects = machine.keyDown(Int(code)) {
                if !wasActive { touched = false }
                swallowedKeys.insert(Int(code))
                emit(effects)
                if machine.starts != before { revealSoon() }
                return true
            }
            guard machine.isActive else { return false }
            if Int(code) == Hotkey.undoKey(machine.hand), let effects = machine.undo() {
                if !again { emit(effects) }
                swallowedKeys.insert(Int(code))
                return true
            }
            // Any other key ends the session, so Fn+arrow and similar still work. Only Esc is consumed.
            emit(machine.cancel(reverting: code == Self.escKey))
            if code == Self.escKey { swallowedKeys.insert(Int(code)) }
            return code == Self.escKey
        case .keyUp:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            return swallowedKeys.remove(code) != nil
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
