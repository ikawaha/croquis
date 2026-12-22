import CoreGraphics
import Foundation
import Testing

@testable import CroquisCore

private let red = ColorValue(red: 1, green: 0, blue: 0)

private func white(width: Int, height: Int) -> CGImage {
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// The red of the pixel at `p` (origin at the top left), 0...255.
private func redness(_ image: CGImage, at p: (Int, Int)) -> (r: Int, g: Int) {
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(
        data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let i = (p.1 * w + p.0) * 4
    return (Int(data[i]), Int(data[i + 1]))
}

@Test func newShapesRoundTripAsJSON() throws {
    let marks: [Annotation] = [
        .roundedRectangle(CGRect(x: 2, y: 3, width: 10, height: 5), color: red, weight: .thick),
        .ellipse(CGRect(x: 1, y: 1, width: 20, height: 10), color: red),
        .line(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 30, y: 9), color: red, weight: .thin),
    ]
    let data = try JSONEncoder().encode(marks)
    #expect(try JSONDecoder().decode([Annotation].self, from: data) == marks)
}

@Test func ellipseIsDrawnOnItsLineAndNotInItsMiddle() throws {
    let image = white(width: 200, height: 100)
    let ellipse = Annotation.ellipse(CGRect(x: 20, y: 10, width: 160, height: 80), color: red)
    let out = try #require(AnnotationRenderer.render(image, annotations: [ellipse]))
    // The leftmost point of the line is red; the middle stays white.
    let edge = redness(out, at: (22, 50))
    #expect(edge.r > 200 && edge.g < 80)
    let middle = redness(out, at: (100, 50))
    #expect(middle.g > 200)
    // A corner of its rect is outside the ellipse: white too.
    #expect(redness(out, at: (24, 14)).g > 200)
}

@Test func lineIsDrawnBetweenItsEnds() throws {
    let image = white(width: 100, height: 100)
    let line = Annotation.line(from: CGPoint(x: 10, y: 50), to: CGPoint(x: 90, y: 50), color: red)
    let out = try #require(AnnotationRenderer.render(image, annotations: [line]))
    #expect(redness(out, at: (50, 50)).g < 80)
    #expect(redness(out, at: (50, 20)).g > 200)
}

@Test func shapesAreHitOnTheirLines() {
    let size = CGSize(width: 200, height: 100)
    let ellipse = Annotation.ellipse(CGRect(x: 20, y: 10, width: 160, height: 80), color: red)
    #expect(ellipse.contains(CGPoint(x: 20, y: 50), in: size, tolerance: 4))
    #expect(!ellipse.contains(CGPoint(x: 100, y: 50), in: size, tolerance: 4))
    #expect(!ellipse.contains(CGPoint(x: 22, y: 12), in: size, tolerance: 4))

    let line = Annotation.line(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 90, y: 90), color: red)
    #expect(line.contains(CGPoint(x: 52, y: 50), in: size, tolerance: 4))
    #expect(!line.contains(CGPoint(x: 80, y: 20), in: size, tolerance: 4))
    #expect(line.handles(in: size) == [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 90)])
    let moved = line.moving(handle: 1, to: CGPoint(x: 50, y: 90), in: size)
    #expect(moved == .line(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 50, y: 90), color: red))

    let rounded = Annotation.roundedRectangle(CGRect(x: 10, y: 10, width: 50, height: 30), color: red)
    #expect(rounded.handles(in: size).count == 4)
    #expect(rounded.with(weight: .thick).weight == .thick)
}
