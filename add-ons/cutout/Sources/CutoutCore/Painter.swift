import CoreGraphics
import CoreImage
import CoreText
import Foundation

extension Mark {
    private func font(_ unit: CGFloat) -> CTFont { CTFontCreateUIFontForLanguage(.emphasizedSystem, size.text * unit, nil)! }

    private func lines(_ unit: CGFloat, color: CGColor? = nil) -> [CTLine] {
        let attributes = [kCTFontAttributeName: font(unit), kCTForegroundColorAttributeName: color ?? ink.color] as [CFString: Any] as CFDictionary
        return text.components(separatedBy: "\n").map { CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, $0 as CFString, attributes)!) }
    }

    public func lineHeight(_ unit: CGFloat) -> CGFloat { size.text * 1.25 * unit }

    public func textFrame(_ unit: CGFloat) -> CGRect {
        let lines = lines(unit)
        let width = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
        return CGRect(x: start.x, y: start.y, width: width, height: lineHeight(unit) * CGFloat(lines.count))
    }

    func drawText(in context: CGContext, unit: CGFloat) {
        for (i, line) in lines(unit).enumerated() {
            draw(line, at: CGPoint(x: start.x, y: start.y + lineHeight(unit) * CGFloat(i + 1) - CTFontGetDescent(font(unit))), in: context)
        }
    }

    private func draw(_ line: CTLine, at baseline: CGPoint, in context: CGContext) {
        // The context's y goes down; letters are drawn with it going up.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = baseline
        CTLineDraw(line, context)
    }

    func drawStep(_ number: Int, in context: CGContext, unit: CGFloat) {
        let radius = stepRadius(unit)
        if points.count > 1 {
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        }
        context.setFillColor(ink.color)
        context.fillEllipse(in: CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2))
        var label = self
        label.text = "\(number)"
        let line = label.lines(unit, color: ink.opposite)[0], width = CTLineGetTypographicBounds(line, nil, nil, nil)
        draw(line, at: CGPoint(x: start.x - width / 2, y: start.y + CTFontGetCapHeight(font(unit)) / 2), in: context)
    }

    func drawArrow(in context: CGContext, width: CGFloat) {
        let length = hypot(end.x - start.x, end.y - start.y), angle = atan2(end.y - start.y, end.x - start.x)
        let head = min(width * 4.5, length)
        func back(_ distance: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: end.x - cos(angle) * distance - sin(angle) * side, y: end.y - sin(angle) * distance + cos(angle) * side)
        }
        context.move(to: start)
        // The line stops inside the head, so its round end never shows past the tip.
        context.addLine(to: back(head * 0.8, 0))
        context.strokePath()
        context.setFillColor(ink.color)
        context.addLines(between: [end, back(head, head * 0.5), back(head, -head * 0.5)])
        context.closePath()
        context.fillPath()
    }
}

/// Draws a drawing, the same way on screen and in the finished picture.
public final class Painter {
    private struct Patch: Hashable { var tool: Tool, x, y, width, height: CGFloat, size: Size }

    let core = CIContext()
    private var patches: [Patch: CGImage] = [:]
    private var stood: (backdrop: Backdrop, shown: CGRect, wallpaper: CGImage?, picture: CGImage)?

    public init() {}

    /// `context` counts the picture's pixels from its top left, going down.
    public func draw(_ drawing: Drawing, marks: [Mark]? = nil, in context: CGContext) {
        let marks = marks ?? drawing.marks
        Self.draw(drawing.picture, in: drawing.bounds, context)
        var used: [Patch: CGImage] = [:]
        // Covers last: a blur is made from the capture itself, and would bring back what a cover under it hides.
        for mark in marks.filter({ $0.tool.hides && $0.tool != .cover }) + marks.filter({ $0.tool == .cover }) {
            let area = mark.frame.integral.intersection(drawing.bounds)
            guard !area.isEmpty else { continue }
            if mark.tool != .cover {
                let key = Patch(tool: mark.tool, x: area.minX, y: area.minY, width: area.width, height: area.height, size: mark.size)
                if let patch = patches[key] ?? patch(mark, area, drawing) {
                    used[key] = patch
                    Self.draw(patch, in: area, context)
                    continue
                }
            }
            // Also when the blur can't be made: hidden is what was asked for.
            context.setFillColor(mark.tool == .cover ? mark.ink.color : Ink.black.color)
            context.fill(area)
        }
        patches = used
        var step = 0
        for mark in marks where !mark.tool.hides {
            if mark.tool == .step { step += 1 }
            draw(mark, step: step, unit: drawing.unit, in: context)
        }
    }

    /// What the editor shows: the backdrop with the capture on it, and the marks over that. Kept between marks, since
    /// making the backdrop takes longer than drawing one.
    public func show(_ drawing: Drawing, marks: [Mark], in context: CGContext) {
        guard let backdrop = drawing.backdrop else { return draw(drawing, marks: marks, in: context) }
        if stood == nil || stood!.backdrop != backdrop || stood!.shown != drawing.shown || stood!.wallpaper !== drawing.wallpaper {
            stood = drawing.picture.cropping(to: drawing.shown).flatMap { stand($0, drawing, backdrop) }.map { (backdrop, drawing.shown, drawing.wallpaper, $0) }
        }
        if let stood { Self.draw(stood.picture, in: drawing.canvas, context) }
        context.saveGState()
        context.addPath(drawing.outline)
        context.clip()
        draw(drawing, marks: marks, in: context)
        context.restoreGState()
    }

    /// The finished picture, or nil when there's no memory for it.
    public func finish(_ drawing: Drawing) -> CGImage? {
        guard drawing.isEdited else { return drawing.picture }
        guard let context = Self.context(drawing.shown.size, for: drawing) else { return nil }
        context.translateBy(x: -drawing.shown.minX, y: drawing.shown.maxY)
        context.scaleBy(x: 1, y: -1)
        draw(drawing, in: context)
        guard let picture = context.makeImage(), let backdrop = drawing.backdrop else { return context.makeImage() }
        return stand(picture, drawing, backdrop)
    }

    static func context(_ size: CGSize, for drawing: Drawing) -> CGContext? {
        let space = drawing.picture.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private func draw(_ mark: Mark, step: Int, unit: CGFloat, in context: CGContext) {
        let width = mark.size.line * unit
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(mark.ink.color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch mark.tool {
        case .arrow: mark.drawArrow(in: context, width: width)
        case .line, .pen:
            context.addLines(between: mark.points)
            context.strokePath()
        case .highlighter:
            // Not multiplied, as ink on paper would be: that can't be seen on a dark window.
            context.setAlpha(0.4)
            context.setLineCap(.butt)
            context.setLineWidth(width * 5)
            context.addLines(between: mark.points)
            context.strokePath()
        case .box:
            context.addPath(CGPath(roundedRect: mark.frame, cornerWidth: min(width, mark.frame.width / 2), cornerHeight: min(width, mark.frame.height / 2), transform: nil))
            context.strokePath()
        case .oval: context.strokeEllipse(in: mark.frame)
        case .text: mark.drawText(in: context, unit: unit)
        case .step: mark.drawStep(step, in: context, unit: unit)
        case .select, .blur, .pixelate, .cover, .crop: break
        }
    }

    /// The hidden part, made only from what's inside it.
    private func patch(_ mark: Mark, _ area: CGRect, _ drawing: Drawing) -> CGImage? {
        guard let part = drawing.picture.cropping(to: area) else { return nil }
        let image = CIImage(cgImage: part), strength = mark.size.text * 0.6 * drawing.unit
        let blurred = image.clampedToExtent().applyingGaussianBlur(sigma: mark.tool == .blur ? strength : strength / 2)
        // Pixelated from the blur, because the filter picks single pixels and would let sharp ones through.
        let hidden = mark.tool == .blur ? blurred : blurred.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: strength, kCIInputCenterKey: CIVector(x: 0, y: 0)])
        return core.createCGImage(hidden, from: image.extent)
    }

    /// Pictures come out upside down where y goes down, unless they're turned.
    private static func draw(_ picture: CGImage, in area: CGRect, _ context: CGContext) {
        context.saveGState()
        context.translateBy(x: area.minX, y: area.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(picture, in: CGRect(origin: .zero, size: area.size))
        context.restoreGState()
    }
}
