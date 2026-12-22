import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// A mark drawn on an image. Points and rects are in the pixels of the
/// image, with the origin at the top left.
public enum Annotation: Equatable, Sendable, Codable {
    /// A bold arrow: pointed at `from`, widening to a large head at `to`.
    /// Its size comes from the image and its length, not from a weight.
    case arrow(from: CGPoint, to: CGPoint, color: ColorValue)
    case rectangle(CGRect, color: ColorValue, weight: AnnotationWeight = .regular)
    /// The shapes of the group with the rectangle: a rectangle with
    /// round corners, an ellipse in its rect, and a straight line.
    case roundedRectangle(CGRect, color: ColorValue, weight: AnnotationWeight = .regular)
    case ellipse(CGRect, color: ColorValue, weight: AnnotationWeight = .regular)
    case line(from: CGPoint, to: CGPoint, color: ColorValue, weight: AnnotationWeight = .regular)
    /// `scale` is the size of the text, 1 being the usual size for the image.
    case text(String, at: CGPoint, color: ColorValue, scale: CGFloat = 1)
    case mosaic(CGRect)
    /// A line drawn by hand, through the points the pointer passed.
    case stroke([CGPoint], color: ColorValue, weight: AnnotationWeight = .regular)
    /// A line of a highlighter: thick and see-through, under the other marks,
    /// so that what is in the image shows through it.
    case highlight([CGPoint], color: ColorValue, weight: AnnotationWeight = .regular)
    /// A label: a mark, a text of one's own, and a tail like a speech bubble.
    case stamp(Stamp)
}

/// A label stamped on an image: a mark in its color, then any text (or
/// none), in a rounded body with a tail that points somewhere.
public struct Stamp: Equatable, Sendable, Codable {
    public var kind: StampKind
    public var text: String
    /// The top left of the body (the tail goes outside it).
    public var at: CGPoint
    /// As for a text, 1 being the usual size for the image.
    public var scale: CGFloat
    /// Where the tail points, in the pixels of the image; nil, or inside
    /// the body, for none. Its base goes on the side of the body facing it.
    public var tip: CGPoint?

    public init(
        _ kind: StampKind, text: String = "", at: CGPoint, scale: CGFloat = 1, tip: CGPoint? = nil
    ) {
        self.kind = kind
        self.text = text
        self.at = at
        self.scale = scale
        self.tip = tip
    }

    /// What is written in it: the mark, and the text after a space.
    public var label: String { text.isEmpty ? kind.mark : kind.mark + " " + text }
}

/// The side of the body of a stamp its tail comes out of.
enum StampSide {
    case down, up, left, right
}

/// The marks of stamps, each with its own color.
public enum StampKind: String, CaseIterable, Sendable, Codable {
    case ok, ng, question, caution

    public var mark: String {
        switch self {
        case .ok: "✓"
        case .ng: "✕"
        case .question: "?"
        case .caution: "!"
        }
    }

    public var color: ColorValue {
        switch self {
        case .ok: ColorValue(red: 0.16, green: 0.66, blue: 0.33)
        case .ng: ColorValue(red: 0.9, green: 0.22, blue: 0.2)
        case .question: ColorValue(red: 0.12, green: 0.5, blue: 0.95)
        case .caution: ColorValue(red: 0.96, green: 0.56, blue: 0.08)
        }
    }
}

/// How thick the lines are and how large the text is.
public enum AnnotationWeight: Int, CaseIterable, Sendable, Codable {
    case thin, regular, thick

    public var factor: CGFloat {
        switch self {
        case .thin: 0.5
        case .regular: 1
        case .thick: 1.8
        }
    }
}

extension Annotation {
    public var color: ColorValue? {
        switch self {
        case .arrow(_, _, let c), .rectangle(_, let c, _), .text(_, _, let c, _), .stroke(_, let c, _),
            .highlight(_, let c, _), .roundedRectangle(_, let c, _), .ellipse(_, let c, _), .line(_, _, let c, _):
            c
        // A stamp has the color of its kind, not one to choose.
        case .mosaic, .stamp: nil
        }
    }

    public var weight: AnnotationWeight? {
        switch self {
        case .rectangle(_, _, let w), .stroke(_, _, let w), .highlight(_, _, let w),
            .roundedRectangle(_, _, let w), .ellipse(_, _, let w), .line(_, _, _, let w):
            w
        case .arrow, .text, .mosaic, .stamp: nil
        }
    }

    /// The size of a text; nil for the other marks.
    public var textScale: CGFloat? {
        if case .text(_, _, _, let scale) = self { scale } else { nil }
    }

    /// The kind of a stamp; nil for the other marks.
    public var stampKind: StampKind? {
        if case .stamp(let st) = self { st.kind } else { nil }
    }

    public var stamp: Stamp? {
        if case .stamp(let st) = self { st } else { nil }
    }

    /// The same stamp with a change; the other marks stay as they are.
    public func withStamp(_ change: (inout Stamp) -> Void) -> Annotation {
        guard case .stamp(var st) = self else { return self }
        change(&st)
        return .stamp(st)
    }

    /// The size of a text or a stamp; nil for the other marks.
    public var scale: CGFloat? {
        switch self {
        case .text(_, _, _, let scale): scale
        case .stamp(let st): st.scale
        default: nil
        }
    }

    /// A text or a stamp at another size and place.
    private func scaled(_ scale: CGFloat, at p: CGPoint) -> Annotation {
        switch self {
        case .text(let s, _, let c, _):
            return .text(s, at: p, color: c, scale: scale)
        case .stamp(var st):
            st.at = p
            st.scale = scale
            return .stamp(st)
        default:
            return self
        }
    }

    public func with(textScale: CGFloat) -> Annotation {
        if case .text(let s, let p, let c, _) = self {
            .text(s, at: p, color: c, scale: textScale)
        } else {
            self
        }
    }

    /// The same mark in another color; a mosaic stays as it is.
    public func with(color: ColorValue) -> Annotation {
        switch self {
        case .arrow(let a, let b, _): .arrow(from: a, to: b, color: color)
        case .rectangle(let r, _, let w): .rectangle(r, color: color, weight: w)
        case .roundedRectangle(let r, _, let w): .roundedRectangle(r, color: color, weight: w)
        case .ellipse(let r, _, let w): .ellipse(r, color: color, weight: w)
        case .line(let a, let b, _, let w): .line(from: a, to: b, color: color, weight: w)
        case .text(let s, let p, _, let scale): .text(s, at: p, color: color, scale: scale)
        case .stroke(let points, _, let w): .stroke(points, color: color, weight: w)
        case .highlight(let points, _, let w): .highlight(points, color: color, weight: w)
        case .mosaic, .stamp: self
        }
    }

    /// The same mark in another weight; an arrow, a text or a mosaic stays
    /// as it is.
    public func with(weight: AnnotationWeight) -> Annotation {
        switch self {
        case .rectangle(let r, let c, _): .rectangle(r, color: c, weight: weight)
        case .roundedRectangle(let r, let c, _): .roundedRectangle(r, color: c, weight: weight)
        case .ellipse(let r, let c, _): .ellipse(r, color: c, weight: weight)
        case .line(let a, let b, let c, _): .line(from: a, to: b, color: c, weight: weight)
        case .stroke(let points, let c, _): .stroke(points, color: c, weight: weight)
        case .highlight(let points, let c, _): .highlight(points, color: c, weight: weight)
        case .arrow, .text, .mosaic, .stamp: self
        }
    }

    /// The points that can be dragged to change the shape, on an image of
    /// `size`: the ends of an arrow; the corners (clockwise from the top
    /// left) of a rectangle, a mosaic, or a text, which they make larger or
    /// smaller. A line drawn by hand has none.
    public func handles(in size: CGSize) -> [CGPoint] {
        func corners(_ r: CGRect) -> [CGPoint] {
            let r = r.standardized
            return [
                CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
            ]
        }
        switch self {
        case .arrow(let a, let b, _), .line(let a, let b, _, _):
            return [a, b]
        case .rectangle(let r, _, _), .mosaic(let r), .roundedRectangle(let r, _, _), .ellipse(let r, _, _):
            return corners(r)
        case .text:
            return corners(bounds(in: size))
        case .stamp(let st):
            // The corners of its body, then the point of its tail (or, with
            // none, a point on its lower edge to pull one out from).
            return corners(AnnotationRenderer.stampBody(st, size: size))
                + [AnnotationRenderer.stampTailHandle(st, size: size)]
        case .stroke, .highlight:
            return []
        }
    }

    /// The mark with its handle `index` put at `p`. A corner of a rectangle
    /// moves while the opposite corner stays; a corner of a text scales it,
    /// keeping its proportions, while the opposite corner stays.
    public func moving(handle index: Int, to p: CGPoint, in size: CGSize) -> Annotation {
        // The opposite corner, for the marks with four.
        var fixed: CGPoint { handles(in: size)[(index + 2) % 4] }
        func rect() -> CGRect {
            CGRect(
                x: min(fixed.x, p.x), y: min(fixed.y, p.y), width: abs(p.x - fixed.x),
                height: abs(p.y - fixed.y))
        }
        switch self {
        case .arrow(let a, let b, let c):
            return index == 0 ? .arrow(from: p, to: b, color: c) : .arrow(from: a, to: p, color: c)
        case .rectangle(_, let c, let w):
            return .rectangle(rect(), color: c, weight: w)
        case .roundedRectangle(_, let c, let w):
            return .roundedRectangle(rect(), color: c, weight: w)
        case .ellipse(_, let c, let w):
            return .ellipse(rect(), color: c, weight: w)
        case .line(let a, let b, let c, let w):
            return index == 0 ? .line(from: p, to: b, color: c, weight: w) : .line(from: a, to: p, color: c, weight: w)
        case .mosaic:
            return .mosaic(rect())
        case .stamp(var st) where index == 4:
            // The tail follows the handle; inside the body, it is gone.
            let body = AnnotationRenderer.stampBody(st, size: size)
            st.tip = body.contains(p) ? nil : p
            return .stamp(st)
        case .text, .stamp:
            guard let scale else { return self }
            // A stamp is sized by its body; its tail keeps pointing where it did.
            let b = stamp.map { AnnotationRenderer.stampBody($0, size: size) } ?? bounds(in: size)
            guard b.width > 0, b.height > 0 else { return self }
            let ratio = max(abs(p.x - fixed.x) / b.width, abs(p.y - fixed.y) / b.height)
            let newScale = (scale * ratio).clamped(to: Self.textScales)
            // It grows away from the corner that stays, by its size as
            // measured: font sizes are rounded, so it is not exactly in scale.
            let resized = scaled(newScale, at: .zero)
            let measured =
                resized.stamp.map { AnnotationRenderer.stampBody($0, size: size) }
                ?? resized.bounds(in: size)
            let w = measured.width
            let h = measured.height
            let x = index == 1 || index == 2 ? fixed.x : fixed.x - w
            let y = index == 2 || index == 3 ? fixed.y : fixed.y - h
            return scaled(newScale, at: CGPoint(x: x - measured.minX, y: y - measured.minY))
        case .stroke, .highlight:
            return self
        }
    }

    /// The sizes a text can take, as scales of the usual size.
    public static let textScales: ClosedRange<CGFloat> = 0.3...8

    public func moved(by d: CGSize) -> Annotation {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }
        switch self {
        case .arrow(let a, let b, let c): return .arrow(from: m(a), to: m(b), color: c)
        case .rectangle(let r, let c, let w): return .rectangle(r.offsetBy(dx: d.width, dy: d.height), color: c, weight: w)
        case .roundedRectangle(let r, let c, let w):
            return .roundedRectangle(r.offsetBy(dx: d.width, dy: d.height), color: c, weight: w)
        case .ellipse(let r, let c, let w): return .ellipse(r.offsetBy(dx: d.width, dy: d.height), color: c, weight: w)
        case .line(let a, let b, let c, let w): return .line(from: m(a), to: m(b), color: c, weight: w)
        case .text(let s, let p, let c, let scale): return .text(s, at: m(p), color: c, scale: scale)
        case .stamp(var st):
            st.at = m(st.at)
            st.tip = st.tip.map(m)
            return .stamp(st)
        case .mosaic(let r): return .mosaic(r.offsetBy(dx: d.width, dy: d.height))
        case .stroke(let points, let c, let w): return .stroke(points.map(m), color: c, weight: w)
        case .highlight(let points, let c, let w): return .highlight(points.map(m), color: c, weight: w)
        }
    }

    /// The width of the line of a pen or a highlighter; 0 for the other marks.
    func penWidth(in size: CGSize) -> CGFloat {
        switch self {
        case .stroke(_, _, let w): AnnotationRenderer.lineWidth(for: size, weight: w)
        case .highlight(_, _, let w): AnnotationRenderer.highlightWidth(for: size, weight: w)
        default: 0
        }
    }

    /// What the mark covers on an image of `size`, in its pixels.
    public func bounds(in size: CGSize) -> CGRect {
        switch self {
        case .arrow(let a, let b, _):
            let pad = AnnotationRenderer.arrowHalfWidth(from: a, to: b, size: size)
            return CGRect(
                x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)
            ).insetBy(dx: -pad, dy: -pad)
        case .rectangle(let r, _, _), .roundedRectangle(let r, _, _), .ellipse(let r, _, _):
            return r.standardized
        case .line(let a, let b, _, let w):
            let pad = AnnotationRenderer.lineWidth(for: size, weight: w) / 2
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
                .insetBy(dx: -pad, dy: -pad)
        case .text(let s, let p, _, let scale):
            let font = AnnotationRenderer.font(for: size, scale: scale)
            let lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
            let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
            let width = lines.map { line -> CGFloat in
                let text = CFAttributedStringCreate(
                    nil, String(line) as CFString, [kCTFontAttributeName: font] as CFDictionary)!
                return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil))
            }.max() ?? 0
            return CGRect(x: p.x, y: p.y, width: width, height: lineHeight * CGFloat(lines.count))
        case .mosaic(let r):
            return r.standardized
        case .stamp(let st):
            return AnnotationRenderer.stampPath(st, size: size).boundingBoxOfPath
        case .stroke(let points, _, _), .highlight(let points, _, _):
            guard let first = points.first else { return .null }
            let pad = penWidth(in: size) / 2
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }.insetBy(dx: -pad, dy: -pad)
        }
    }

    /// Whether `p` touches the mark: the line of an arrow or of a rectangle,
    /// within `tolerance` pixels, or the inside of a text or a mosaic.
    public func contains(_ p: CGPoint, in size: CGSize, tolerance: CGFloat) -> Bool {
        switch self {
        case .arrow(let a, let b, _):
            // Inside the shape, or within the tolerance of its edge.
            let shape = AnnotationRenderer.arrowPath(from: a, to: b, size: size)
            return shape.contains(p)
                || shape.copy(
                    strokingWithWidth: tolerance * 2, lineCap: .round, lineJoin: .round,
                    miterLimit: 1
                ).contains(p)
        case .rectangle(let r, _, let w), .roundedRectangle(let r, _, let w):
            let reach = tolerance + AnnotationRenderer.lineWidth(for: size, weight: w)
            let rect = r.standardized
            return rect.insetBy(dx: -reach, dy: -reach).contains(p)
                && !rect.insetBy(dx: reach, dy: reach).contains(p)
        case .ellipse(let r, _, let w):
            // Near its line: inside the ellipse grown by the reach, and not
            // inside the one shrunk by it.
            let reach = tolerance + AnnotationRenderer.lineWidth(for: size, weight: w)
            let rect = r.standardized
            func inside(_ e: CGRect) -> Bool {
                guard e.width > 0, e.height > 0 else { return false }
                let x = (p.x - e.midX) / (e.width / 2)
                let y = (p.y - e.midY) / (e.height / 2)
                return x * x + y * y <= 1
            }
            return inside(rect.insetBy(dx: -reach, dy: -reach)) && !inside(rect.insetBy(dx: reach, dy: reach))
        case .line(let a, let b, _, let w):
            let reach = tolerance + AnnotationRenderer.lineWidth(for: size, weight: w) / 2
            return distance(from: p, toSegment: a, b) <= reach
        case .stroke(let points, _, _), .highlight(let points, _, _):
            let reach = tolerance + penWidth(in: size) / 2
            if points.count == 1 { return hypot(points[0].x - p.x, points[0].y - p.y) <= reach }
            return zip(points, points.dropFirst()).contains {
                distance(from: p, toSegment: $0, $1) <= reach
            }
        case .text, .mosaic, .stamp:
            return bounds(in: size).insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }
}

extension CGFloat {
    fileprivate func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

private func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let length2 = dx * dx + dy * dy
    let t = length2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length2))
    let x = a.x + t * dx - p.x
    let y = a.y + t * dy - p.y
    return (x * x + y * y).squareRoot()
}

/// Draws annotations on an image, and crops it.
public enum AnnotationRenderer {
    /// The width of the lines, after the size of the image.
    /// The radius of the corners of a rounded rectangle: a few line widths,
    /// never more than half its shorter side. The draft on the screen uses
    /// it too.
    public static func roundedCornerRadius(_ rect: CGRect, lineWidth: CGFloat) -> CGFloat {
        min(lineWidth * 4, min(rect.width, rect.height) / 2)
    }

    public static func lineWidth(for size: CGSize, weight: AnnotationWeight = .regular) -> CGFloat {
        let base = max(3, (max(size.width, size.height) / 250).rounded())
        return max(2, (base * weight.factor).rounded())
    }

    /// A highlighter is as wide as a line of text in a screenshot, about.
    public static func highlightWidth(for size: CGSize, weight: AnnotationWeight = .regular) -> CGFloat {
        (lineWidth(for: size, weight: weight) * 3).rounded()
    }

    public static func fontSize(for size: CGSize, scale: CGFloat = 1) -> CGFloat {
        let base = max(14, (max(size.width, size.height) / 40).rounded())
        return max(8, (base * scale).rounded())
    }

    public static func font(for size: CGSize, scale: CGFloat = 1) -> CTFont {
        let points = fontSize(for: size, scale: scale)
        return CTFontCreateUIFontForLanguage(.emphasizedSystem, points, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, points, nil)
    }

    /// The topmost mark at `point`, as its index.
    public static func hit(
        _ annotations: [Annotation], at point: CGPoint, size: CGSize, tolerance: CGFloat
    ) -> Int? {
        annotations.indices.last { annotations[$0].contains(point, in: size, tolerance: tolerance) }
    }

    /// The side of the blocks of a mosaic.
    public static func mosaicBlock(for size: CGSize) -> Int {
        max(6, Int(max(size.width, size.height) / 80))
    }

    /// `basis` is the size the marks are measured against (line widths, text
    /// sizes): the image's own, or that of the image it was cropped from, so
    /// that the marks keep their size.
    public static func render(
        _ image: CGImage, annotations: [Annotation], crop: CGRect? = nil, basis: CGSize? = nil
    ) -> CGImage? {
        let w = image.width
        let h = image.height
        let size = basis ?? CGSize(width: w, height: h)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(image, in: bounds)

        // The context has its origin at the bottom left.
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: CGFloat(h) - p.y) }
        func flip(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height)
        }

        // Mosaics first, on the image alone: they hide what is in the image,
        // never the marks drawn on it, whatever the order they were made in.
        func isMosaic(_ a: Annotation) -> Bool {
            if case .mosaic = a { true } else { false }
        }
        // Then the highlights, under the other marks, as a highlighter goes
        // on the paper and not on the ink.
        func isHighlight(_ a: Annotation) -> Bool {
            if case .highlight = a { true } else { false }
        }
        let ordered =
            annotations.filter(isMosaic) + annotations.filter(isHighlight)
            + annotations.filter { !isMosaic($0) && !isHighlight($0) }
        // The ground the highlights go on: the image with its mosaics, read
        // once, when the first highlight comes.
        var ground: GroundMap?
        for annotation in ordered {
            switch annotation {
            case .mosaic(let rect):
                let r = rect.standardized.integral.intersection(bounds)
                guard r.width >= 1, r.height >= 1, let current = ctx.makeImage(),
                    let region = current.cropping(to: r)
                else { continue }
                let block = mosaicBlock(for: size)
                let sw = max(1, Int((r.width / CGFloat(block)).rounded(.up)))
                let sh = max(1, Int((r.height / CGFloat(block)).rounded(.up)))
                guard
                    let small = CGContext(
                        data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { continue }
                small.interpolationQuality = .medium
                small.draw(region, in: CGRect(x: 0, y: 0, width: sw, height: sh))
                guard let tiny = small.makeImage() else { continue }
                ctx.saveGState()
                ctx.interpolationQuality = .none
                ctx.clip(to: flip(r))
                ctx.draw(
                    tiny,
                    in: CGRect(
                        x: r.minX, y: CGFloat(h) - r.minY - CGFloat(sh * block),
                        width: CGFloat(sw * block), height: CGFloat(sh * block)))
                ctx.restoreGState()

            case .rectangle(let rect, let color, let weight):
                let lw = lineWidth(for: size, weight: weight)
                ctx.setStrokeColor(cgColor(color))
                ctx.setLineWidth(lw)
                ctx.setLineJoin(.round)
                ctx.stroke(flip(rect.standardized).insetBy(dx: lw / 2, dy: lw / 2))

            case .roundedRectangle(let rect, let color, let weight):
                let lw = lineWidth(for: size, weight: weight)
                let r = flip(rect.standardized).insetBy(dx: lw / 2, dy: lw / 2)
                guard r.width > 0, r.height > 0 else { continue }
                let radius = roundedCornerRadius(r, lineWidth: lw)
                ctx.setStrokeColor(cgColor(color))
                ctx.setLineWidth(lw)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.strokePath()

            case .ellipse(let rect, let color, let weight):
                let lw = lineWidth(for: size, weight: weight)
                let r = flip(rect.standardized).insetBy(dx: lw / 2, dy: lw / 2)
                guard r.width > 0, r.height > 0 else { continue }
                ctx.setStrokeColor(cgColor(color))
                ctx.setLineWidth(lw)
                ctx.strokeEllipse(in: r)

            case .line(let from, let to, let color, let weight):
                ctx.setStrokeColor(cgColor(color))
                ctx.setLineWidth(lineWidth(for: size, weight: weight))
                ctx.setLineCap(.round)
                ctx.move(to: flip(from))
                ctx.addLine(to: flip(to))
                ctx.strokePath()

            case .arrow(let from, let to, let color):
                // Flipped, the shape is the same: it is symmetric about its axis.
                let path = arrowPath(from: flip(from), to: flip(to), size: size)
                let edge = max(2, lineWidth(for: size) * 0.5)
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -edge / 2), blur: edge * 1.5,
                    color: CGColor(gray: 0, alpha: 0.35))
                ctx.addPath(path)
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
                ctx.setLineWidth(edge * 2)
                ctx.setLineJoin(.round)
                ctx.strokePath()
                ctx.restoreGState()
                ctx.addPath(path)
                ctx.setFillColor(cgColor(color))
                ctx.fillPath()

            case .stroke(let points, let color, let weight):
                guard !points.isEmpty else { continue }
                ctx.setStrokeColor(cgColor(color))
                ctx.setLineWidth(lineWidth(for: size, weight: weight))
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.addPath(smoothPath(points.map(flip)))
                ctx.strokePath()

            case .highlight(let points, let color, let weight):
                guard !points.isEmpty else { continue }
                // Multiplied on a light ground, screened on a dark one: the
                // letters under it stay readable, and it shows on both.
                if ground == nil, let data = ctx.data {
                    ground = GroundMap(
                        pixels: data.assumingMemoryBound(to: UInt8.self), width: w, height: h,
                        bytesPerRow: ctx.bytesPerRow, radius: groundRadius(for: size))
                }
                guard let ground else { continue }
                blendHighlight(
                    smoothPath(points.map(flip)), color: color,
                    width: highlightWidth(for: size, weight: weight), ground: ground, into: ctx)

            case .stamp(let st):
                // Drawn in the flipped space: the outline, then the label.
                let path = stampPath(st, size: size, flip: CGFloat(h))
                let body = flip(stampBody(st, size: size))
                let edge = max(2, body.height * 0.07)
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -edge / 2), blur: edge * 2,
                    color: CGColor(gray: 0, alpha: 0.35))
                ctx.addPath(path)
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
                ctx.setLineWidth(edge * 2)
                ctx.setLineJoin(.round)
                ctx.strokePath()
                ctx.restoreGState()
                ctx.addPath(path)
                ctx.setFillColor(cgColor(st.kind.color))
                ctx.fillPath()
                let font = font(for: size, scale: st.scale)
                let line = CTLineCreateWithAttributedString(
                    CFAttributedStringCreate(
                        nil, st.label as CFString,
                        [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1)]
                            as CFDictionary)!)
                let ascent = CTFontGetAscent(font)
                let descent = CTFontGetDescent(font)
                ctx.textPosition = CGPoint(
                    x: stampLabelStart(st, size: size), y: body.midY - (ascent - descent) / 2)
                CTLineDraw(line, ctx)

            case .text(let string, let point, let color, let scale):
                let font = font(for: size, scale: scale)
                let ascent = CTFontGetAscent(font)
                let lineHeight = ascent + CTFontGetDescent(font) + CTFontGetLeading(font)
                // A light color gets a dark edge, and a dark one a light edge.
                let light = 0.299 * color.red + 0.587 * color.green + 0.114 * color.blue > 0.6
                let edge = light ? CGColor(gray: 0, alpha: 0.85) : CGColor(gray: 1, alpha: 0.95)
                for (i, line) in string.split(separator: "\n", omittingEmptySubsequences: false)
                    .enumerated()
                {
                    let origin = flip(
                        CGPoint(x: point.x, y: point.y + ascent + CGFloat(i) * lineHeight))
                    for pass in 0..<2 {
                        let attributes: [CFString: Any] =
                            pass == 0
                            ? [
                                kCTFontAttributeName: font, kCTStrokeColorAttributeName: edge,
                                kCTStrokeWidthAttributeName: 18,
                            ]
                            : [
                                kCTFontAttributeName: font,
                                kCTForegroundColorAttributeName: cgColor(color),
                            ]
                        let text = CFAttributedStringCreate(
                            nil, String(line) as CFString, attributes as CFDictionary)!
                        let ctLine = CTLineCreateWithAttributedString(text)
                        ctx.textPosition = origin
                        CTLineDraw(ctLine, ctx)
                    }
                }
            }
        }

        guard let result = ctx.makeImage() else { return nil }
        if let crop {
            let r = crop.standardized.integral.intersection(bounds)
            if r.width >= 1, r.height >= 1 { return result.cropping(to: r) }
        }
        return result
    }

    /// Where the caret is drawn in a text at `point`, before the character
    /// at `index` (in UTF-16, as text views count): as tall as a line, in
    /// the pixels of the image.
    public static func caret(
        in string: String, at index: Int, origin point: CGPoint, size: CGSize, scale: CGFloat
    ) -> CGRect {
        let font = font(for: size, scale: scale)
        let lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let ns = string as NSString
        let before = ns.substring(to: max(0, min(index, ns.length)))
        let lines = before.split(separator: "\n", omittingEmptySubsequences: false)
        let column = lines.last.map(String.init) ?? ""
        let text = CFAttributedStringCreate(
            nil, column as CFString, [kCTFontAttributeName: font] as CFDictionary)!
        let width = CGFloat(
            CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil))
        return CGRect(
            x: point.x + width, y: point.y + lineHeight * CGFloat(max(lines.count - 1, 0)),
            width: max(3, lineHeight / 9), height: lineHeight)
    }

    private static func width(of string: String, font: CTFont) -> CGFloat {
        let text = CFAttributedStringCreate(
            nil, string as CFString, [kCTFontAttributeName: font] as CFDictionary)!
        return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil))
    }

    /// The room between the end of the body of a stamp and its label.
    static func stampPadding(_ st: Stamp, size: CGSize) -> CGFloat {
        let font = font(for: size, scale: st.scale)
        return (CTFontGetAscent(font) + CTFontGetDescent(font)) * 0.6
    }

    /// The body of a stamp, without its tail, in the pixels of the image.
    /// With a mark alone it is round.
    public static func stampBody(_ st: Stamp, size: CGSize) -> CGRect {
        let font = font(for: size, scale: st.scale)
        let line = CTFontGetAscent(font) + CTFontGetDescent(font)
        if st.text.isEmpty {
            let d = max(line * 1.5, width(of: st.kind.mark, font: font) + line * 0.6)
            return CGRect(x: st.at.x, y: st.at.y, width: d, height: d)
        }
        let height = line * 1.5
        let w = width(of: st.label, font: font) + stampPadding(st, size: size) * 2
        return CGRect(x: st.at.x, y: st.at.y, width: max(w, height), height: height)
    }

    /// Where the label of a stamp begins: it is centered in the body.
    private static func stampLabelStart(_ st: Stamp, size: CGSize) -> CGFloat {
        let font = font(for: size, scale: st.scale)
        return stampBody(st, size: size).midX - width(of: st.label, font: font) / 2
    }

    /// Where the tail of a stamp points when it is put by a click: below
    /// it, a little to the left, relative to its top left.
    public static func stampDefaultTip(_ st: Stamp, size: CGSize) -> CGPoint {
        let b = stampBody(Stamp(st.kind, text: st.text, at: .zero, scale: st.scale), size: size)
        return CGPoint(x: min(b.width * 0.3, b.height * 0.9), y: b.maxY + b.height * 0.55)
    }

    /// The side the tail comes out of, facing its point; nil without a tail.
    static func stampSide(_ st: Stamp, size: CGSize) -> StampSide? {
        let b = stampBody(st, size: size)
        guard let tip = st.tip, !b.contains(tip) else { return nil }
        // In the proportions of the body, so that a wide label points down
        // unless the point is well to its side.
        let dx = (tip.x - b.midX) / (b.width / 2)
        let dy = (tip.y - b.midY) / (b.height / 2)
        if abs(dx) > abs(dy) * 2.5 || (tip.y > b.minY && tip.y < b.maxY) {
            return dx < 0 ? .left : .right
        }
        return dy < 0 ? .up : .down
    }

    /// The handle for the tail: its point, or a point on the lower edge of
    /// the body to pull one out from.
    public static func stampTailHandle(_ st: Stamp, size: CGSize) -> CGPoint {
        if let tip = st.tip, stampSide(st, size: size) != nil { return tip }
        let b = stampBody(st, size: size)
        return CGPoint(x: b.midX, y: b.maxY)
    }

    /// The outline of a stamp: its rounded body and its tail, in the pixels
    /// of the image, or flipped for an image `flip` high (drawing).
    public static func stampPath(_ st: Stamp, size: CGSize, flip height: CGFloat? = nil) -> CGPath {
        let b = stampBody(st, size: size)
        let radius = b.height / 2
        let body = CGPath(roundedRect: b, cornerWidth: radius, cornerHeight: radius, transform: nil)
        var path: CGPath = body
        if let tip = st.tip, let side = stampSide(st, size: size) {
            let half = b.height * 0.22
            // The base sits on the side facing the point, as near to it as
            // the rounded ends allow, and goes into the body so they join.
            let base: [CGPoint]
            switch side {
            case .down, .up:
                let x = min(max(tip.x, b.minX + radius), b.maxX - radius)
                let y = side == .down ? b.maxY - radius * 0.5 : b.minY + radius * 0.5
                base = [CGPoint(x: x - half, y: y), CGPoint(x: x + half, y: y)]
            case .left, .right:
                let x = side == .left ? b.minX + radius * 0.5 : b.maxX - radius * 0.5
                base = [CGPoint(x: x, y: b.midY - half), CGPoint(x: x, y: b.midY + half)]
            }
            let tail = CGMutablePath()
            tail.addLines(between: [base[0], tip, base[1]])
            tail.closeSubpath()
            path = body.union(tail)
        }
        guard let height else { return path }
        var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
        return path.copy(using: &t) ?? path
    }

    /// Where the caret is drawn in the text of a stamp, before the character
    /// at `index` of its text, in the pixels of the image.
    public static func stampCaret(_ st: Stamp, at index: Int, size: CGSize) -> CGRect {
        let font = font(for: size, scale: st.scale)
        let line = CTFontGetAscent(font) + CTFontGetDescent(font)
        let b = stampBody(st, size: size)
        let ns = st.text as NSString
        let before = ns.substring(to: max(0, min(index, ns.length)))
        let x = stampLabelStart(st, size: size) + width(of: st.kind.mark + " " + before, font: font)
        return CGRect(x: x, y: b.midY - line / 2, width: max(3, line / 9), height: line)
    }

    /// Where the text of a stamp begins: its top left, as for a text.
    public static func stampTextOrigin(_ st: Stamp, size: CGSize) -> CGPoint {
        let font = font(for: size, scale: st.scale)
        let line = CTFontGetAscent(font) + CTFontGetDescent(font)
        let b = stampBody(st, size: size)
        return CGPoint(
            x: stampLabelStart(st, size: size) + width(of: st.kind.mark + " ", font: font),
            y: b.midY - line / 2)
    }

    /// Half the width of the head of an arrow, in pixels.
    public static func arrowHalfWidth(from a: CGPoint, to b: CGPoint, size: CGSize) -> CGFloat {
        arrowHead(from: a, to: b, size: size) * 0.62
    }

    /// The length of the head of an arrow: after the image, but at most a
    /// third of the arrow.
    private static func arrowHead(from a: CGPoint, to b: CGPoint, size: CGSize) -> CGFloat {
        min(hypot(b.x - a.x, b.y - a.y) * 0.35, lineWidth(for: size) * 9)
    }

    /// The outline of an arrow from `a` to `b`: pointed at `a`, widening to
    /// the base of a large head, then the head with its point at `b`.
    public static func arrowPath(from a: CGPoint, to b: CGPoint, size: CGSize) -> CGPath {
        let length = hypot(b.x - a.x, b.y - a.y)
        let path = CGMutablePath()
        guard length >= 1 else { return path }
        let head = arrowHead(from: a, to: b, size: size)
        let wing = head * 0.62
        let shaft = wing * 0.42
        // Along the axis from a, then turned and moved onto it.
        let outline = [
            CGPoint(x: 0, y: 0), CGPoint(x: length - head, y: shaft),
            CGPoint(x: length - head * 1.08, y: wing), CGPoint(x: length, y: 0),
            CGPoint(x: length - head * 1.08, y: -wing), CGPoint(x: length - head, y: -shaft),
        ]
        let transform = CGAffineTransform(translationX: a.x, y: a.y)
            .rotated(by: atan2(b.y - a.y, b.x - a.x))
        path.addLines(between: outline, transform: transform)
        path.closeSubpath()
        return path
    }

    /// A smooth line through the points: curves between the middles of the
    /// segments, with the points as their controls.
    public static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else {
            path.addLine(to: first)
            return path
        }
        for i in 1..<points.count - 1 {
            let mid = CGPoint(
                x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    public static func png(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    public static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 100_000,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func cgColor(_ c: ColorValue) -> CGColor {
        CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
    }
}
