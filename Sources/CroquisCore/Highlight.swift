import CoreGraphics
import Foundation

/// How bright the ground of an image is around each point: the brightness
/// of the pixels, averaged over a radius as wide as a highlight, so that
/// the strokes of a letter do not count as ground. Kept on a coarse grid.
public struct GroundMap: Sendable {
    let columns: Int
    let rows: Int
    /// The size of a cell of the grid, in pixels.
    let cell: Int
    let values: [Float]

    /// The brightness, 0 (black) to 1 (white), around `p`, in the pixels of
    /// the image with the origin at the top left.
    public func brightness(at p: CGPoint) -> Float {
        // Between the centers of the four cells around it.
        let gx = Float(p.x) / Float(cell) - 0.5
        let gy = Float(p.y) / Float(cell) - 0.5
        let x0 = Int(gx.rounded(.down)).clamped(0, columns - 1)
        let y0 = Int(gy.rounded(.down)).clamped(0, rows - 1)
        let x1 = min(x0 + 1, columns - 1)
        let y1 = min(y0 + 1, rows - 1)
        let fx = (gx - Float(x0)).clamped(0, 1)
        let fy = (gy - Float(y0)).clamped(0, 1)
        let top = values[y0 * columns + x0] * (1 - fx) + values[y0 * columns + x1] * fx
        let bottom = values[y1 * columns + x0] * (1 - fx) + values[y1 * columns + x1] * fx
        return top * (1 - fy) + bottom * fy
    }

    /// Reads the pixels of an RGBA image (8 bits each, the first row at the top).
    init(pixels: UnsafePointer<UInt8>, width: Int, height: Int, bytesPerRow: Int, radius: CGFloat) {
        let cell = max(1, Int(radius / 3))
        let columns = max(1, (width + cell - 1) / cell)
        let rows = max(1, (height + cell - 1) / cell)
        // The mean brightness of each cell.
        var sums = [Float](repeating: 0, count: columns * rows)
        var counts = [Float](repeating: 0, count: columns * rows)
        for y in 0..<height {
            let row = pixels + y * bytesPerRow
            let gy = y / cell
            for x in 0..<width {
                let p = row + x * 4
                let a = Float(p[3])
                // Premultiplied: a see-through pixel counts as white paper.
                let paper = 255 - a
                let lum = 0.2126 * (Float(p[0]) + paper) + 0.7152 * (Float(p[1]) + paper) + 0.0722 * (Float(p[2]) + paper)
                let i = gy * columns + x / cell
                sums[i] += lum / 255
                counts[i] += 1
            }
        }
        let means = zip(sums, counts).map { $1 > 0 ? $0 / $1 : 1 }
        // Then averaged over the radius, as a box, with a table of sums.
        let reach = max(1, Int((radius / CGFloat(cell)).rounded()))
        var table = [Double](repeating: 0, count: (columns + 1) * (rows + 1))
        for y in 0..<rows {
            var line = 0.0
            for x in 0..<columns {
                line += Double(means[y * columns + x])
                table[(y + 1) * (columns + 1) + x + 1] = table[y * (columns + 1) + x + 1] + line
            }
        }
        var values = [Float](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            let y0 = max(0, y - reach)
            let y1 = min(rows, y + reach + 1)
            for x in 0..<columns {
                let x0 = max(0, x - reach)
                let x1 = min(columns, x + reach + 1)
                let sum =
                    table[y1 * (columns + 1) + x1] - table[y0 * (columns + 1) + x1]
                    - table[y1 * (columns + 1) + x0] + table[y0 * (columns + 1) + x0]
                values[y * columns + x] = Float(sum / Double((x1 - x0) * (y1 - y0)))
            }
        }
        self.columns = columns
        self.rows = rows
        self.cell = cell
        self.values = values
    }
}

extension AnnotationRenderer {
    /// How much of the color of a highlighter goes on the image: nearly all,
    /// as an ink; multiplied, the dark letters under it stay dark anyway.
    public static let highlightAlpha: CGFloat = 0.85
    /// The same on a dark ground, where the color is screened instead.
    public static let highlightScreenAlpha: CGFloat = 0.7

    /// How a highlight is put on a ground of `brightness`: 1 multiplied,
    /// as on paper, where dark letters stay dark; 0 screened, as on a dark
    /// window, where light letters stay light; between, a mix of the two,
    /// so that a line across both changes smoothly.
    public static func highlightMultiply(onGround brightness: Float) -> Float {
        let u = ((brightness - 0.3) / 0.3).clamped(0, 1)
        return u * u * (3 - 2 * u)
    }

    /// The radius the ground of a highlight is measured over, in pixels.
    static func groundRadius(for size: CGSize) -> CGFloat {
        highlightWidth(for: size, weight: .regular)
    }

    /// The ground of `image`, as `render` measures it for highlights on an
    /// image of `size`: to show a highlight while it is drawn.
    public static func groundMap(of image: CGImage, size: CGSize? = nil) -> GroundMap? {
        let w = image.width
        let h = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = ctx.data
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return GroundMap(
            pixels: data.assumingMemoryBound(to: UInt8.self), width: w, height: h,
            bytesPerRow: ctx.bytesPerRow,
            radius: groundRadius(for: size ?? CGSize(width: w, height: h)))
    }

    /// Puts a highlight along `path` (in the flipped space of `ctx`) on what
    /// `ctx` holds, by the brightness of the ground under each pixel.
    static func blendHighlight(
        _ path: CGPath, color: ColorValue, width: CGFloat, ground: GroundMap, into ctx: CGContext
    ) {
        let w = ctx.width
        let h = ctx.height
        guard let data = ctx.data,
            let mask = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
            let maskData = mask.data
        else { return }
        // One path, so that where it crosses itself is not darker.
        mask.setStrokeColor(CGColor(gray: 1, alpha: 1))
        mask.setLineWidth(width)
        mask.setLineCap(.round)
        mask.setLineJoin(.round)
        mask.addPath(path)
        mask.strokePath()

        // Only the rows and columns the line covers; the first row is the top.
        let box = path.boundingBoxOfPath.insetBy(dx: -width / 2 - 2, dy: -width / 2 - 2)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !box.isNull, box.width > 0, box.height > 0 else { return }
        let xs = Int(box.minX.rounded(.down))..<Int(box.maxX.rounded(.up))
        let ys = (h - Int(box.maxY.rounded(.up)))..<(h - Int(box.minY.rounded(.down)))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let coverage = maskData.assumingMemoryBound(to: UInt8.self)
        let ink = [Float(color.red), Float(color.green), Float(color.blue)]
        let am = Float(highlightAlpha)
        let asc = Float(highlightScreenAlpha)
        for y in ys where y >= 0 && y < h {
            for x in xs where x >= 0 && x < w {
                let c = coverage[y * mask.bytesPerRow + x]
                guard c > 0 else { continue }
                let cov = Float(c) / 255
                let t = highlightMultiply(
                    onGround: ground.brightness(at: CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)))
                let p = pixels + y * ctx.bytesPerRow + x * 4
                let a = Float(p[3]) / 255
                guard a > 0 else { continue }
                for ch in 0..<3 {
                    let b = (Float(p[ch]) / 255 / a).clamped(0, 1)
                    let multiplied = b * (1 - am * (1 - ink[ch]))
                    let screened = b + asc * ((1 - (1 - b) * (1 - ink[ch])) - b)
                    let v = t * multiplied + (1 - t) * screened
                    let o = b + cov * (v - b)
                    p[ch] = UInt8((o * a * 255).rounded().clamped(0, 255))
                }
            }
        }
    }
}

extension Comparable {
    fileprivate func clamped(_ low: Self, _ high: Self) -> Self {
        Swift.min(Swift.max(self, low), high)
    }
}
