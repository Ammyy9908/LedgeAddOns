import CoreAudio
import Foundation

/// What the Mac is playing through, and whether music is on. Neither needs a permission.
public enum Output {
    /// What the Mac plays through, whichever that is.
    public static let system = "system"
    /// The same, but silent unless it's headphones.
    public static let headphonesOnly = "headphones"

    public struct Device: Sendable, Equatable {
        public let id: AudioDeviceID, uid: String, name: String
        public init(id: AudioDeviceID, uid: String, name: String) {
            self.id = id
            self.uid = uid
            self.name = name
        }
    }

    /// Everything that can play sound now, at most as many as fit in a settings picker with the two above.
    public static func devices() -> [Device] {
        Array(list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).compactMap { id -> Device? in
            guard !list(id, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty,
                  (read(id, kAudioDevicePropertyIsHidden) ?? UInt32(0)) == 0 else { return nil }
            let uid = text(id, kAudioDevicePropertyDeviceUID), name = text(id, kAudioObjectPropertyName)
            // macOS makes one of these for Clack itself while it plays.
            guard !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            return uid.isEmpty || name.isEmpty ? nil : Device(id: id, uid: uid, name: name)
        }.prefix(48))
    }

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

    /// Whether Music, Spotify or VLC is making sound now. False before macOS 14.2, which can't say.
    public static func musicPlaying() -> Bool {
        list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).contains { process in
            guard (read(process, kAudioProcessPropertyIsRunningOutput) ?? UInt32(0)) != 0 else { return false }
            return ["com.apple.Music", "com.spotify.client", "org.videolan.vlc"].contains { text(process, kAudioProcessPropertyBundleID).hasPrefix($0) }
        }
    }

    private static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = address(selector, scope: scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var found = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &found) == noErr else { return [] }
        return Array(found.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var address = address(selector), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var name: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &name) == noErr else { return "" }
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
