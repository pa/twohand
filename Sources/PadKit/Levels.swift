import AudioToolbox
import CoreGraphics
import Foundation

/// Volume of the sound output in use, and brightness of the built-in screen. Levels are 0...1. Nil means it cannot be changed.
public enum Levels {
    public static func get(_ c: Control) -> Double? { c == .volume ? volume : brightness }

    public static func set(_ c: Control, _ level: Double) {
        if c == .volume { volume = level } else { brightness = level }
    }

    // MARK: Sound

    private static var output: AudioDeviceID? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal), id = AudioDeviceID(0), size = UInt32(4)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr && id != 0 ? id : nil
    }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func canSet(_ id: AudioDeviceID, _ a: AudioObjectPropertyAddress) -> Bool {
        var a = a, yes = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &a, &yes) == noErr && yes.boolValue
    }

    private static var volume: Double? {
        get {
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), v = Float32(0), size = UInt32(4)
            guard let id = output, canSet(id, a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
            return Double(v)
        }
        set {
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), v = Float32(newValue ?? 0)
            if let id = output { AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) }
        }
    }

    public static var isMuted: Bool {
        get {
            var a = address(kAudioDevicePropertyMute), v = UInt32(0), size = UInt32(4)
            guard let id = output, AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return false }
            return v != 0
        }
        set {
            var a = address(kAudioDevicePropertyMute), v = UInt32(newValue ? 1 : 0)
            if let id = output, canSet(id, a) { AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) }
        }
    }

    // MARK: Screen

    /// There is no public call for this, so it uses the framework behind the brightness keys. Without it, brightness is nil.
    private static let displays = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getBrightness = dlsym(displays, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self) }
    private static let setBrightness = dlsym(displays, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self) }

    private static var screen: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private static var brightness: Double? {
        get {
            var v: Float = 0
            guard setBrightness != nil, let id = screen, getBrightness?(id, &v) == 0 else { return nil }
            return Double(v)
        }
        set { if let id = screen { _ = setBrightness?(id, Float(newValue ?? 0)) } }
    }
}
