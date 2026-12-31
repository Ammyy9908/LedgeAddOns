import AppKit
import ScreenCaptureKit
import CutoutCore
import SwiftUI

/// Captures an area over and over while the person scrolls it, and joins the pictures.
@MainActor
final class Scroller {
    private var outline: NSPanel?, panel: NSPanel?
    private var stopped: Bool?
    private let state = ScrollState()

    var isRunning: Bool { panel != nil }
    /// Keeps what there is, or with `keeping` false throws it away.
    func stop(keeping: Bool) { if stopped == nil { stopped = keeping } }

    /// Nil when the person cancels. `area` is in points from the top left of the main display.
    func run(_ area: CGRect, on screen: Paused) async throws -> CGImage? {
        stopped = nil
        (state.height, state.lost) = (Int(area.height), false)
        open(area, on: screen)
        defer { close() }
        // After its own windows are up, so they're among the ones left out.
        let camera = try await Screen.Camera(area, on: screen)
        guard let joined = Stitcher(try await camera.picture()) else { throw Screen.Failure() }
        let scale = CGFloat(screen.picture.width) / screen.frame.width
        while stopped == nil {
            // A display unplugged halfway: keep what there is.
            guard let picture = try? await camera.picture() else { break }
            let step = await Task.detached(priority: .userInitiated) { joined.add(picture) }.value
            (state.height, state.lost) = (Int(CGFloat(joined.height) / scale), step == .lost)
            if step == .full { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        guard stopped != false else { return nil }
        guard let done = await Task.detached(priority: .userInitiated, operation: { joined.finish() }).value else { throw Screen.Failure() }
        return done
    }

    private func open(_ area: CGRect, on screen: Paused) {
        guard let place = NSScreen.with(screen.id) else { return }
        // Just outside the area, and clicks and scrolls go through it.
        let frame = CGRect(x: place.frame.minX + area.minX - screen.frame.minX, y: place.frame.maxY - (area.maxY - screen.frame.minY), width: area.width, height: area.height).insetBy(dx: -3, dy: -3)
        let outline = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        outline.float()
        outline.hasShadow = false
        outline.level = .statusBar
        outline.ignoresMouseEvents = true
        let view = NSView()
        view.wantsLayer = true
        view.layer?.borderWidth = 3
        view.layer?.borderColor = Ink.orange.color
        outline.contentView = view
        outline.orderFrontRegardless()
        self.outline = outline
        let panel = NSPanel(floating: FirstClickView(rootView: ScrollCard(state: state, done: { [weak self] in self?.stop(keeping: true) }, cancel: { [weak self] in self?.stop(keeping: false) })), on: screen.id)
        panel.level = .statusBar
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func close() {
        [outline, panel].forEach { $0?.orderOut(nil) }
        (outline, panel) = (nil, nil)
    }
}

@MainActor
final class ScrollState: ObservableObject {
    /// In points.
    @Published var height = 0
    @Published var lost = false
}

struct ScrollCard: View {
    @ObservedObject var state: ScrollState
    let done: () -> Void, cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.lost ? "Too fast. Scroll back a little" : "Scroll down slowly").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(state.lost ? Color(cgColor: Ink.yellow.color) : .white)
            Text("\(state.height) points tall").font(.system(size: 11)).monospacedDigit().opacity(0.7)
            HStack(spacing: 6) {
                Button(action: done) { Text("Done").padding(.horizontal, 12).frame(height: 26).background(Color(cgColor: Ink.orange.color), in: .capsule).foregroundStyle(.black) }
                Button(action: cancel) { Text("Cancel").padding(.horizontal, 12).frame(height: 26).background(.white.opacity(0.12), in: .capsule) }
            }
            .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(14).frame(width: 220, alignment: .leading)
        .background(.black, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.14)))
    }
}
