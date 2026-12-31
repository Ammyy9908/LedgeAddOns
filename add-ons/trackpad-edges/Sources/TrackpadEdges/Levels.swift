import AppKit
import AudioToolbox
import CoreAudio
import TrackpadEdgesCore

/// The levels the edges change, from 0 to 1. Each is nil when this Mac has nothing to change: a display without a volume,
/// a closed lid, a keyboard with no light. Ledge shows the new level itself.
@MainActor
enum Levels {
    static let step: Float = 1 / 16

    /// Moves a level by whole steps. False when it was already at the end, or there is no level.
    static func change(_ action: Action, by steps: Int) -> Bool {
        guard let level = read(action) else { return false }
        let next = min(max(level + Float(steps) * step, 0), 1)
        guard abs(next - level) > 0.001 else { return false }
        return write(action, next)
    }

    private static func read(_ action: Action) -> Float? {
        switch action {
        case .volume: Volume.level
        case .brightness: Brightness.level
        case .keyboard: KeyboardLight.level
        case .nothing: nil
        }
    }

    private static func write(_ action: Action, _ level: Float) -> Bool {
        switch action {
        case .volume: Volume.set(level)
        case .brightness: Brightness.set(level)
        case .keyboard: KeyboardLight.set(level)
        case .nothing: false
        }
    }
}

private enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static var output: AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    static var level: Float? {
        guard let output else { return nil }
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var level: Float = 0, size = UInt32(MemoryLayout<Float>.size)
        return AudioObjectGetPropertyData(output, &address, 0, nil, &size, &level) == noErr ? level : nil
    }

    static func set(_ level: Float) -> Bool {
        guard let output else { return false }
        // Like the volume keys, changing the level ends mute.
        var mute = address(kAudioDevicePropertyMute), off: UInt32 = 0
        AudioObjectSetPropertyData(output, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), level = level
        return AudioObjectSetPropertyData(output, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &level) == noErr
    }
}

/// The built-in display, which has no public brightness control.
private enum Brightness {
    private static let get = privateSymbol("DisplayServicesGetBrightness", in: "DisplayServices",
                                           as: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let put = privateSymbol("DisplayServicesSetBrightness", in: "DisplayServices",
                                           as: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)

    private static var display: CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: Float? {
        var level: Float = 0
        guard let display, let get, get(display, &level) == 0 else { return nil }
        return level
    }

    static func set(_ level: Float) -> Bool {
        guard let display, let put else { return false }
        return put(display, level) == 0
    }
}

@MainActor
private enum KeyboardLight {
    private static let client: NSObject? = {
        Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")?.load()
        return (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
    }()

    private static var keyboard: UInt64? {
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard let client, client.responds(to: list) else { return nil }
        return (client.perform(list)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
    }

    static var level: Float? {
        let get = NSSelectorFromString("brightnessForKeyboard:")
        guard let client, client.responds(to: get), let keyboard else { return nil }
        return unsafeBitCast(client.method(for: get), to: (@convention(c) (AnyObject, Selector, UInt64) -> Float).self)(client, get, keyboard)
    }

    static func set(_ level: Float) -> Bool {
        let put = NSSelectorFromString("setBrightness:forKeyboard:")
        guard let client, client.responds(to: put), let keyboard else { return false }
        return unsafeBitCast(client.method(for: put), to: (@convention(c) (AnyObject, Selector, Float, UInt64) -> Bool).self)(client, put, level, keyboard)
    }
}
