import CoreAudio
import Foundation

/// What the Mac is playing through, and whether music is on. Neither needs a permission.
public enum Output {
    /// Headphones, as well as the Mac can tell: the built-in jack, Bluetooth or USB. Not the Mac's own speakers, a
    /// display or AirPlay.
    public static func isHeadphones(transport: UInt32, source: UInt32?) -> Bool {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: source == fourCC("hdpn")
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB: true
        default: false
        }
    }

    public static func headphones() -> Bool {
        guard let device: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              let transport: UInt32 = read(device, kAudioDevicePropertyTransportType) else { return false }
        return isHeadphones(transport: transport, source: read(device, kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput))
    }

    /// Whether Music or Spotify is making sound now. False before macOS 14.2, which can't say.
    public static func musicPlaying() -> Bool {
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        return processes.contains { process in
            guard (read(process, kAudioProcessPropertyIsRunningOutput) ?? UInt32(0)) != 0 else { return false }
            return ["com.apple.Music", "com.spotify.client"].contains { bundleID(process).hasPrefix($0) }
        }
    }

    private static func bundleID(_ process: AudioObjectID) -> String {
        var address = address(kAudioProcessPropertyBundleID), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var name: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr else { return "" }
        return name?.takeRetainedValue() as String? ?? ""
    }

    private static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope: scope), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func fourCC(_ text: String) -> UInt32 { text.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
}
