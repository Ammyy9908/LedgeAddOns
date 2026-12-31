import AppKit
import CutoutCore

/// Finds what's under the pointer, among the windows that were on screen when the capture began.
/// Used from one background queue: a busy app can take a while to answer Accessibility.
final class Elements: @unchecked Sendable {
    struct Found: Equatable {
        var frame: CGRect
        var window: CGWindowID
    }

    private struct Window {
        let id: CGWindowID, pid: pid_t, layer: Int, frame: CGRect
    }

    /// Front to back.
    private let windows: [Window]

    init(without ledge: pid_t?) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        windows = list.compactMap { info in
            guard let id = info[kCGWindowNumber] as? CGWindowID, let pid = info[kCGWindowOwnerPID] as? pid_t, pid != getpid(), pid != ledge,
                  (info[kCGWindowAlpha] as? Double ?? 1) > 0, let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Window(id: id, pid: pid, layer: info[kCGWindowLayer] as? Int ?? 0, frame: frame)
        }
    }

    func window(at point: CGPoint) -> Found? {
        windows.first { $0.layer == 0 && $0.frame.contains(point) }.map { Found(frame: $0.frame, window: $0.id) }
    }

    func element(at point: CGPoint) -> Found? {
        for window in windows where window.frame.contains(point) {
            let frames = frames(at: point, pid: window.pid)
            // The Dock and menu bar cover the screen with see-through windows, which count only where something is in them.
            if window.layer != 0, frames.isEmpty { continue }
            return Found(frame: Picking.element(frames, in: window.frame), window: window.id)
        }
        return nil
    }

    /// The element at a point and what it's in, innermost first, up to its window.
    private func frames(at point: CGPoint, pid: pid_t) -> [CGRect] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success else { return [] }
        var frames: [CGRect] = []
        // Elements nest a few dozen deep at most; the count stops an app whose parents go in a circle.
        for _ in 0..<60 {
            guard let element = hit, let role = value(element, kAXRoleAttribute) as? String,
                  ![kAXWindowRole, kAXApplicationRole, kAXSheetRole].contains(role) else { break }
            if let frame = frame(element), frame.contains(point) { frames.append(frame) }
            hit = value(element, kAXParentAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }
        return frames
    }

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func frame(_ element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let at = value(element, kAXPositionAttribute), CFGetTypeID(at) == AXValueGetTypeID(), AXValueGetValue(at as! AXValue, .cgPoint, &origin),
              let of = value(element, kAXSizeAttribute), CFGetTypeID(of) == AXValueGetTypeID(), AXValueGetValue(of as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
