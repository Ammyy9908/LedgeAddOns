import CutoutCore
import SwiftUI

/// The looks kept to use again, the same in every editor.
@MainActor
final class Looks: ObservableObject {
    @Published private(set) var all: [Backdrop] = []
    var changed: ([Backdrop]) -> Void = { _ in }

    func load(_ looks: [Backdrop]) { all = looks }
    func add(_ look: Backdrop) { all.append(look); changed(all) }
    func remove(_ look: Backdrop) { all.removeAll { $0 == look }; changed(all) }
}

/// Beside the picture: what it stands on.
struct BackdropPanel: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var looks: Looks
    @State private var sliding = false

    private static let fills: [Backdrop.Fill] = Gradient.allCases.map { .gradient($0) } + Ink.allCases.map { .color($0) } + [.clear]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button("No background") { model.stand(on: nil) }.disabled(model.drawing.backdrop == nil)
                LazyVGrid(columns: columns, spacing: 8) { ForEach(Self.fills, id: \.self, content: swatch) }
                Text("Wallpapers").font(.headline)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(photos, id: \.self) { swatch(.photo($0, blurred: blurred)) }
                    Button { Photos.choose { model.fill(.photo($0, blurred: blurred)) } } label: {
                        Image(systemName: "plus").frame(maxWidth: .infinity).frame(height: 32).modifier(Chosen(on: false))
                    }
                    .buttonStyle(.plain).help("Choose a picture…").accessibilityLabel("Choose a picture")
                }
                Toggle("Blur the wallpaper", isOn: Binding(get: { blurred }, set: { on in
                    if let photo { model.fill(.photo(photo, blurred: on)) }
                })).disabled(photo == nil)
                if let backdrop = model.drawing.backdrop {
                    slider("Padding", \.padding, 0...200, backdrop)
                    slider("Corners", \.corners, 0...60, backdrop)
                    slider("Shadow", \.shadow, 0...1, backdrop)
                    Picker("Shape", selection: Binding(get: { backdrop.ratio }, set: { ratio in model.restand { $0.ratio = ratio } })) {
                        ForEach(Backdrop.Ratio.allCases, id: \.self) { Text($0.rawValue) }
                    }
                }
                Divider()
                Text("Saved looks").font(.headline)
                if !looks.all.isEmpty { LazyVGrid(columns: columns, spacing: 8) { ForEach(looks.all, id: \.self, content: look) } }
                if let backdrop = model.drawing.backdrop, !looks.all.contains(backdrop) {
                    Button("Save this look") { looks.add(backdrop) }
                } else if looks.all.isEmpty {
                    Text("Pick a background to save it here.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
        .frame(width: 230)
    }

    private var photo: String? { model.drawing.backdrop?.fill.photo }
    private var blurred: Bool { model.drawing.backdrop?.fill.isBlurred == true }
    /// The desktop's, macOS's, and one of the person's own while it's in use.
    private var photos: [String] {
        let known = [""] + Photos.builtIn
        return known + [photo].compactMap { $0 }.filter { !known.contains($0) }
    }

    private func swatch(_ fill: Backdrop.Fill) -> some View {
        let on = model.drawing.backdrop?.fill == fill
        return Button { model.fill(fill) } label: { FillView(fill: fill).frame(height: 32).modifier(Chosen(on: on)) }
            .buttonStyle(.plain).help(fill.title).accessibilityLabel(fill.title).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func look(_ look: Backdrop) -> some View {
        let name = "\(look.fill.title), \(look.ratio == .auto ? "any shape" : look.ratio.rawValue), padding \(Int(look.padding))"
        return Button { model.stand(on: look) } label: {
            FillView(fill: look.fill).frame(height: 32)
                .overlay { Text(look.ratio == .auto ? "" : look.ratio.rawValue).font(.caption2.bold()).foregroundStyle(.white).shadow(radius: 2) }
                .modifier(Chosen(on: model.drawing.backdrop == look))
        }
        .buttonStyle(.plain).help("\(name). Right-click to delete.").accessibilityLabel(name)
        .contextMenu { Button("Delete look", role: .destructive) { looks.remove(look) } }
        .accessibilityAction(named: "Delete look") { looks.remove(look) }
    }

    private func slider(_ title: String, _ value: WritableKeyPath<Backdrop, CGFloat>, _ range: ClosedRange<CGFloat>, _ backdrop: Backdrop) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Slider(value: Binding(get: { backdrop[keyPath: value] }, set: { new in
                // The first step of a slide is the one undo goes back past.
                model.restand(continuing: sliding) { $0[keyPath: value] = range.upperBound > 1 ? new.rounded() : new }
                sliding = true
            }), in: range) { editing in if !editing { sliding = false } }
                .controlSize(.small).accessibilityLabel(title)
        }
    }
}

private struct Chosen: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.clipShape(.rect(cornerRadius: 6)).contentShape(.rect)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(on ? 1 : 0.18), lineWidth: on ? 2 : 1) }
    }
}

private struct FillView: View {
    let fill: Backdrop.Fill

    var body: some View {
        switch fill {
        case .color(let ink): Color(cgColor: ink.color)
        case .gradient(let gradient): LinearGradient(colors: gradient.colors.map { Color(cgColor: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
        case .clear: Image(systemName: "circle.slash").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .wallpaper: Image(systemName: "desktopcomputer").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .blurredWallpaper: Image(systemName: "desktopcomputer").blur(radius: 1).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .picture(let path): Thumbnail(path: path)
        case .blurredPicture(let path): Thumbnail(path: path).blur(radius: 3)
        }
    }
}

private struct Thumbnail: View {
    let path: String
    @State private var picture: CGImage?

    var body: some View {
        Color.white.opacity(0.1)
            .overlay { if let picture { Image(decorative: picture, scale: 2).resizable().scaledToFill() } }
            .clipped()
            .task(id: path) { picture = await Photos.thumbnail(path) }
    }
}

private extension Backdrop.Fill {
    var title: String {
        switch self {
        case .clear: "See-through"
        case .color(let ink): ink.rawValue.capitalized
        case .gradient(let gradient): gradient.rawValue.capitalized
        case .wallpaper: "Your wallpaper"
        case .blurredWallpaper: "Your wallpaper, blurred"
        case .picture(let path): Self.name(path)
        case .blurredPicture(let path): "\(Self.name(path)), blurred"
        }
    }

    private static func name(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
}
