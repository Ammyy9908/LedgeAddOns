import AppKit
import IOKit
import TrackpadEdgesCore

/// Raw touches from every connected trackpad. macOS has no public way to read them outside an app's own window, so this
/// looks up MultitouchSupport by name. Listening needs no permission and never holds a touch back.
@MainActor
final class Trackpad {
    fileprivate typealias Device = UnsafeMutableRawPointer
    fileprivate typealias Frame = @convention(c) (Device, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

    fileprivate static weak var active: Trackpad?

    private let onSteps: (Edge, Int) -> Void
    private let onDevices: (Bool) -> Void
    /// Keys that have to be down while sliding.
    var held: CGEventFlags = []
    private var isOn = false
    /// Kept while listening: the devices belong to this list.
    private var list: CFArray?
    private var slides: [Device: Slides] = [:]
    private var wake: NSObjectProtocol?
    private var port: IONotificationPortRef?
    private var restart: Task<Void, Never>?

    init(onSteps: @escaping (Edge, Int) -> Void, onDevices: @escaping (Bool) -> Void) {
        self.onSteps = onSteps
        self.onDevices = onDevices
    }

    func set(on: Bool) {
        guard on != isOn else { return }
        isOn = on
        if on {
            Self.active = self
            listen()
            watch()
        } else {
            restart?.cancel()
            if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
            if let port { IONotificationPortDestroy(port) }
            (wake, port) = (nil, nil)
            silence()
        }
    }

    private func listen() {
        silence()
        guard let create = Multitouch.create, let size = Multitouch.size, let register = Multitouch.register, let start = Multitouch.start else {
            onDevices(false)
            return
        }
        let list = create().takeRetainedValue()
        self.list = list
        for index in 0..<CFArrayGetCount(list) {
            guard let value = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = Device(mutating: value)
            var width: Int32 = 0, height: Int32 = 0
            // Hundredths of a millimetre. A Magic Mouse is taller than it's wide, and a Touch Bar only a strip.
            guard size(device, &width, &height) == 0, width > height, height > 3000 else { continue }
            register(device, receive)
            guard start(device, 0) == 0 else { Multitouch.unregister?(device, receive); continue }
            slides[device] = Slides(width: Double(width) / 100, height: Double(height) / 100)
        }
        onDevices(!slides.isEmpty)
    }

    private func silence() {
        for device in slides.keys {
            Multitouch.unregister?(device, receive)
            _ = Multitouch.stop?(device)
        }
        slides = [:]
        list = nil
    }

    /// Touches can stop arriving after sleep, and a trackpad that connects later isn't in the list.
    private func watch() {
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Trackpad.active?.listenAgain() }
        }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        var found: io_iterator_t = 0
        let matched: IOServiceMatchingCallback = { _, devices in
            Trackpad.drain(devices)
            MainActor.assumeIsolated { Trackpad.active?.listenAgain() }
        }
        guard IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), matched, nil, &found) == KERN_SUCCESS else { return }
        // Those already connected; reading them also arms the notification.
        Self.drain(found)
    }

    nonisolated private static func drain(_ devices: io_iterator_t) {
        while case let device = IOIteratorNext(devices), device != 0 { IOObjectRelease(device) }
    }

    private func listenAgain() {
        restart?.cancel()
        restart = Task {
            // A trackpad that just appeared or woke needs a moment before it can be started.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, isOn else { return }
            listen()
        }
    }

    fileprivate func moved(_ device: Device, _ touches: [(id: Int, x: Double, y: Double)]) {
        guard let size = slides[device]?.size else { return }
        let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let isAllowed = CGEventSource.flagsState(.combinedSessionState).isSuperset(of: held)
        let touches = touches.map { Touch(id: $0.id, x: $0.x * size.width, y: $0.y * size.height) }
        guard let moved = slides[device]?.moved(to: touches, sinceKey: sinceKey, isAllowed: isAllowed) else { return }
        onSteps(moved.edge, moved.steps)
    }
}

/// Called on MultitouchSupport's own thread. A touch is 96 bytes: its id at 16, its state at 20, and where it is, from
/// 0 to 1, at 32 and 36.
private let receive: Trackpad.Frame = { device, data, count, _, _ in
    var touches: [(id: Int, x: Double, y: Double)] = []
    if let data {
        for index in 0..<Int(count) {
            let touch = data + index * 96
            // 3 to 5 are on the surface; the rest hover, or are lifting.
            guard (3...5).contains(touch.load(fromByteOffset: 20, as: Int32.self)) else { continue }
            touches.append((Int(touch.load(fromByteOffset: 16, as: Int32.self)),
                            Double(touch.load(fromByteOffset: 32, as: Float.self)), Double(touch.load(fromByteOffset: 36, as: Float.self))))
        }
    }
    let address = Int(bitPattern: device)
    DispatchQueue.main.async { [touches] in
        guard let device = UnsafeMutableRawPointer(bitPattern: address) else { return }
        MainActor.assumeIsolated { Trackpad.active?.moved(device, touches) }
    }
    return 0
}

private enum Multitouch {
    static let create = symbol("MTDeviceCreateList", as: (@convention(c) () -> Unmanaged<CFArray>).self)
    static let size = symbol("MTDeviceGetSensorSurfaceDimensions", as: (@convention(c) (Trackpad.Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)
    static let register = symbol("MTRegisterContactFrameCallback", as: (@convention(c) (Trackpad.Device, Trackpad.Frame) -> Void).self)
    static let unregister = symbol("MTUnregisterContactFrameCallback", as: (@convention(c) (Trackpad.Device, Trackpad.Frame) -> Void).self)
    static let start = symbol("MTDeviceStart", as: (@convention(c) (Trackpad.Device, Int32) -> Int32).self)
    static let stop = symbol("MTDeviceStop", as: (@convention(c) (Trackpad.Device) -> Int32).self)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        privateSymbol(name, in: "MultitouchSupport", as: type)
    }
}

/// A function in one of Apple's private frameworks, or nil when this macOS doesn't have it.
func privateSymbol<T>(_ name: String, in framework: String, as type: T.Type) -> T? {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/\(framework).framework/\(framework)", RTLD_LAZY) else { return nil }
    return dlsym(handle, name).map { unsafeBitCast($0, to: type) }
}
