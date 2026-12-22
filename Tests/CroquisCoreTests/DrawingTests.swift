import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import CroquisCore

private func sampleImage(width: Int = 40, height: Int = 30) -> CGImage {
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

private func tempFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("croquis-test-\(UUID().uuidString)")
}

@Test func annotationsRoundTripAsJSON() throws {
    let red = ColorValue(red: 1, green: 0, blue: 0)
    let marks: [Annotation] = [
        .arrow(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 30, y: 20), color: red),
        .rectangle(CGRect(x: 2, y: 3, width: 10, height: 5), color: red, weight: .thick),
        .text("ここ", at: CGPoint(x: 5, y: 5), color: red, scale: 1.4),
        .mosaic(CGRect(x: 0, y: 0, width: 8, height: 8)),
        .stroke([CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 4)], color: red),
        .highlight([CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 1)], color: red, weight: .thin),
        .stamp(Stamp(.question, text: "なぜ？", at: CGPoint(x: 4, y: 4), tip: CGPoint(x: 20, y: 20))),
    ]
    let data = try JSONEncoder().encode(marks)
    #expect(try JSONDecoder().decode([Annotation].self, from: data) == marks)
}

@Test func createSaveAndOpenKeepsTheMarks() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    var doc = try store.create(image: sampleImage())
    #expect(doc.url.pathExtension == "cqi")
    doc.info.annotations = [.mosaic(CGRect(x: 0, y: 0, width: 10, height: 10))]
    try store.save(doc, image: sampleImage())

    let (opened, image) = try store.open(doc.url)
    #expect(opened.info.annotations == doc.info.annotations)
    #expect(image.width == 40 && image.height == 30)
    #expect(FileManager.default.fileExists(atPath: opened.previewURL.path))
}

@Test func listIgnoresFilesThatAreNotDrawings() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    _ = try store.create(image: sampleImage())
    try Data("memo".utf8).write(to: store.folder.appendingPathComponent("memo.txt"))
    try FileManager.default.createDirectory(
        at: store.folder.appendingPathComponent("other.cqi"), withIntermediateDirectories: true)
    #expect(store.list().count == 1)
}

@Test func onlyOldDrawingsThatAreNotPinnedAreRemoved() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    let now = Date()
    let old = now.addingTimeInterval(-31 * 24 * 60 * 60)
    let oldDoc = try store.create(image: sampleImage(), now: old)
    let pinned = try store.setPinned(try store.create(image: sampleImage(), now: old), true)
    let fresh = try store.create(image: sampleImage(), now: now.addingTimeInterval(-29 * 24 * 60 * 60))
    let memo = store.folder.appendingPathComponent("memo.txt")
    try Data("memo".utf8).write(to: memo)

    let removed = store.removeExpired(keepDays: 30, now: now)
    #expect(removed.map(\.id) == [oldDoc.id])
    #expect(Set(store.list().map(\.id)) == [pinned.id, fresh.id])
    #expect(FileManager.default.fileExists(atPath: memo.path))
    // Pinning does not make it new: unpinned, it goes.
    try store.setPinned(pinned, false)
    #expect(store.removeExpired(keepDays: 30, now: now).map(\.id) == [pinned.id])
}

@Test func exportFormatsWriteTheirKind() throws {
    for format in ExportFormat.allCases {
        let data = try #require(format.data(sampleImage()))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == format.uti)
    }
}

@Test func qualityMakesLossyFormatsSmallerButNotTheOthers() throws {
    // Noise, so that a lower quality has something to lose.
    let width = 120, height = 90
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var seed: UInt32 = 1
    for y in 0..<height {
        for x in 0..<width {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            ctx.setFillColor(CGColor(srgbRed: CGFloat(seed >> 24) / 255, green: CGFloat(x) / CGFloat(width), blue: CGFloat(y) / CGFloat(height), alpha: 1))
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
    }
    let image = ctx.makeImage()!
    for format in ExportFormat.allCases {
        let best = try #require(format.data(image, quality: 1))
        let low = try #require(format.data(image, quality: 0.5))
        if format.isLossy {
            #expect(low.count < best.count, "\(format)")
        } else {
            #expect(low == best, "\(format)")
        }
    }
}

@Test func outputScaleResizesWhatGoesOutButNotTheImage() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    var doc = try store.create(image: sampleImage(width: 400, height: 300))
    doc.info.outputScale = 0.5
    doc = try store.save(doc, image: sampleImage(width: 400, height: 300))

    let (opened, image) = try store.open(doc.url)
    #expect(opened.info.outputScale == 0.5)
    #expect(image.width == 400)
    let out = try #require(opened.info.output(of: image))
    #expect(out.width == 200 && out.height == 150)
    let preview = try #require(CGImageSourceCreateWithURL(opened.previewURL as CFURL, nil))
    let props = try #require(CGImageSourceCopyPropertiesAtIndex(preview, 0, nil) as? [CFString: Any])
    #expect(props[kCGImagePropertyPixelWidth] as? Int == 200)
}

@Test func drawingsWithoutOutputScaleStillOpen() throws {
    let json = """
        {"annotations":[],"basis":[10,10],"created":"2026-12-17T09:13:04Z","format":1,"pinned":false,"updated":"2026-12-17T09:13:04Z"}
        """
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    let info = try d.decode(DrawingInfo.self, from: Data(json.utf8))
    #expect(info.outputScale == nil)
}

@Test func resizerKeepsAtLeastAPixel() {
    #expect(Resizer.size(CGSize(width: 10, height: 3), scale: 0.05) == (1, 1))
    #expect(Resizer.size(CGSize(width: 882, height: 576), scale: 0.5) == (441, 288))
}

@Test func cropKeepsTheWholeImageAndCutsWhatGoesOut() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    var doc = try store.create(image: sampleImage(width: 400, height: 300))
    doc.info.crop = CGRect(x: 100, y: 50, width: 200, height: 100)
    doc.info.outputScale = 0.5
    doc = try store.save(doc, image: sampleImage(width: 400, height: 300))

    let (opened, image) = try store.open(doc.url)
    #expect(opened.info.crop == CGRect(x: 100, y: 50, width: 200, height: 100))
    #expect(image.width == 400 && image.height == 300)
    let out = try #require(opened.info.output(of: image))
    #expect(out.width == 100 && out.height == 50)
}

@Test func aDrawingMovedAwayIsPutBack() throws {
    let store = DrawingStore(folder: tempFolder())
    let trash = tempFolder()
    defer {
        try? FileManager.default.removeItem(at: store.folder)
        try? FileManager.default.removeItem(at: trash)
    }
    let doc = try store.create(image: sampleImage())
    // As the Trash would: the folder moved somewhere else.
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    let trashed = trash.appendingPathComponent(doc.url.lastPathComponent)
    try FileManager.default.moveItem(at: doc.url, to: trashed)
    #expect(store.list().isEmpty)

    let back = try store.putBack(from: trashed, to: doc.url)
    #expect(back.id == doc.id)
    #expect(store.list().map(\.id) == [doc.id])
    // Not twice: it is no longer in the Trash.
    #expect(throws: (any Error).self) { try store.putBack(from: trashed, to: doc.url) }
}

@Test func aTitleIsKeptAndOldDrawingsHaveNone() throws {
    let store = DrawingStore(folder: tempFolder())
    defer { try? FileManager.default.removeItem(at: store.folder) }
    let named = try store.create(image: sampleImage(), title: "Cursor と sudachi")
    #expect(try store.open(named.url).0.info.title == "Cursor と sudachi")
    // A drawing written before titles were kept has no "title" in its JSON.
    let plain = try store.create(image: sampleImage())
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: plain.infoURL)) as! [String: Any]
    json.removeValue(forKey: "title")
    try JSONSerialization.data(withJSONObject: json).write(to: plain.infoURL)
    #expect(try store.open(plain.url).0.info.title == nil)
}
