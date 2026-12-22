import CoreGraphics
import Foundation
import ImageIO

/// What is kept of a drawing besides its image: the marks, so that they can
/// be moved or removed later, and whether it is pinned.
public struct DrawingInfo: Codable, Equatable, Sendable {
    /// The version of this format.
    public var format: Int
    public var created: Date
    public var updated: Date
    /// A pinned drawing is never removed for its age.
    public var pinned: Bool
    /// The size the marks are measured against (line widths, text sizes):
    /// that of the image before a crop, so that a crop does not shrink them.
    public var basis: CGSize
    /// In the pixels of the image, with the origin at the top left.
    public var annotations: [Annotation]
    /// The part of the image shown and given out, in its pixels; nil for
    /// all of it. The image itself is kept whole, so that the crop can be
    /// changed later.
    public var crop: CGRect?
    /// The size of what goes out (copy, export, drag), as a ratio to the
    /// image: nil for its own size. The image itself is never resized, so
    /// that the marks stay sharp and can be changed.
    public var outputScale: Double?
    /// A name, from the windows in a picture of the screen; nil when
    /// none was found (the list then shows when it was made).
    public var title: String?

    public init(
        created: Date, updated: Date? = nil, pinned: Bool = false, basis: CGSize,
        annotations: [Annotation] = [], title: String? = nil
    ) {
        format = 1
        self.title = title
        self.created = created
        self.updated = updated ?? created
        self.pinned = pinned
        self.basis = basis
        self.annotations = annotations
    }
}

extension DrawingInfo {
    /// The image with the marks burnt in, at the output size: what goes out.
    public func output(of image: CGImage) -> CGImage? {
        AnnotationRenderer.render(image, annotations: annotations, crop: crop, basis: basis)
            .flatMap { Resizer.resize($0, scale: outputScale ?? 1) }
    }
}

/// Resizing of images, for the output size.
public enum Resizer {
    /// The smallest and the largest ratio allowed.
    public static let range: ClosedRange<Double> = 0.05...4

    /// The size of `size` at `scale`, at least a pixel each way.
    public static func size(_ size: CGSize, scale: Double) -> (width: Int, height: Int) {
        (max(1, Int((size.width * scale).rounded())), max(1, Int((size.height * scale).rounded())))
    }

    /// `image` at `scale`, smoothly; the image itself when the scale is 1.
    public static func resize(_ image: CGImage, scale: Double) -> CGImage? {
        let s = min(max(scale, range.lowerBound), range.upperBound)
        guard abs(s - 1) > 0.0001 else { return image }
        let (w, h) = size(CGSize(width: image.width, height: image.height), scale: s)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

/// A drawing in the working folder: a directory `<id>.cqi` that holds the
/// whole image as taken, without the marks or the crop (`image.png`), the marks (`document.json`) and
/// the image with them (`preview.png`, for the list and to hand out fast).
///
/// The image without the marks stays in the working folder: what goes out
/// (export, copy, drag) is the image with the marks burnt in, so that what a
/// mosaic hides cannot be taken back out of it.
public struct Drawing: Equatable, Sendable, Identifiable {
    public let id: String
    public let url: URL
    public var info: DrawingInfo

    public static let fileExtension = "cqi"
    static let imageName = "image.png"
    static let infoName = "document.json"
    static let previewName = "preview.png"

    public var imageURL: URL { url.appendingPathComponent(Self.imageName) }
    public var previewURL: URL { url.appendingPathComponent(Self.previewName) }
    var infoURL: URL { url.appendingPathComponent(Self.infoName) }
}

public enum DrawingError: Error, Equatable {
    case unreadableImage
    case notADrawing(URL)
}

/// The working folder: the drawings in it, made, saved, listed, pinned and,
/// when old and not pinned, removed. Files in the folder that are not
/// drawings are never touched: the folder is one the user chooses.
public struct DrawingStore: Sendable {
    public let folder: URL

    /// `~/Documents/croquis`.
    public static var defaultFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("croquis", isDirectory: true)
    }

    /// How long a drawing that is not pinned is kept, from its last change.
    public static let defaultKeepDays = 30

    public init(folder: URL) {
        self.folder = folder
    }

    /// Makes a drawing of `image`, with no marks yet.
    public func create(image: CGImage, title: String? = nil, now: Date = Date()) throws -> Drawing {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = Self.newID(now)
        let url = folder.appendingPathComponent("\(id).\(Drawing.fileExtension)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let info = DrawingInfo(
            created: now, basis: CGSize(width: image.width, height: image.height), title: title)
        let doc = Drawing(id: id, url: url, info: info)
        do {
            try save(doc, image: image, now: now)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return doc
    }

    /// Writes the drawing: its image (which a crop changes), its marks, and
    /// the image with them. `updated` becomes `now`.
    @discardableResult
    public func save(_ doc: Drawing, image: CGImage, now: Date = Date()) throws -> Drawing {
        var doc = doc
        doc.info.updated = now
        guard let png = AnnotationRenderer.png(image),
            let rendered = doc.info.output(of: image),
            let preview = AnnotationRenderer.png(rendered)
        else { throw DrawingError.unreadableImage }
        try png.write(to: doc.imageURL, options: .atomic)
        try preview.write(to: doc.previewURL, options: .atomic)
        try Self.encoder.encode(doc.info).write(to: doc.infoURL, options: .atomic)
        return doc
    }

    /// Reads the drawing at `url`, a `<id>.cqi` directory.
    public func open(_ url: URL) throws -> (Drawing, CGImage) {
        let doc = try read(url)
        guard let data = try? Data(contentsOf: doc.imageURL), let image = AnnotationRenderer.image(from: data)
        else { throw DrawingError.unreadableImage }
        return (doc, image)
    }

    /// The drawings in the folder, the last changed first.
    public func list() -> [Drawing] {
        let urls =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls.filter { $0.pathExtension == Drawing.fileExtension }
            .compactMap { try? read($0) }
            .sorted { $0.info.updated > $1.info.updated }
    }

    /// Pins or unpins the drawing, without changing when it was changed.
    @discardableResult
    public func setPinned(_ doc: Drawing, _ pinned: Bool) throws -> Drawing {
        var doc = try read(doc.url)
        doc.info.pinned = pinned
        try Self.encoder.encode(doc.info).write(to: doc.infoURL, options: .atomic)
        return doc
    }

    /// Removes the drawing.
    public func remove(_ doc: Drawing) throws {
        _ = try read(doc.url)
        try FileManager.default.removeItem(at: doc.url)
    }

    /// Moves a drawing to the Trash of macOS: it
    /// can be put back from there. Gives where it went.
    @discardableResult
    public func moveToTrash(_ doc: Drawing) throws -> URL? {
        _ = try read(doc.url)
        var trashed: NSURL?
        try FileManager.default.trashItem(at: doc.url, resultingItemURL: &trashed)
        return trashed as URL?
    }

    /// Puts back a drawing moved to the Trash: from `trashed` (where
    /// `moveToTrash` said it went) to `original`, if it is still there and
    /// nothing took its place. Gives the drawing.
    @discardableResult
    public func putBack(from trashed: URL, to original: URL) throws -> Drawing {
        let fm = FileManager.default
        guard fm.fileExists(atPath: trashed.path) else { throw DrawingError.notADrawing(trashed) }
        guard !fm.fileExists(atPath: original.path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: trashed, to: original)
        return try read(original)
    }

    /// Removes the drawings not pinned and not changed for `days` days, and
    /// gives them back.
    @discardableResult
    public func removeExpired(keepDays days: Int = defaultKeepDays, now: Date = Date()) -> [Drawing] {
        let limit = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        return list().filter { !$0.info.pinned && $0.info.updated < limit }
            .filter { (try? FileManager.default.removeItem(at: $0.url)) != nil }
    }

    private func read(_ url: URL) throws -> Drawing {
        guard url.pathExtension == Drawing.fileExtension,
            let data = try? Data(contentsOf: url.appendingPathComponent(Drawing.infoName)),
            let info = try? Self.decoder.decode(DrawingInfo.self, from: data)
        else { throw DrawingError.notADrawing(url) }
        return Drawing(id: url.deletingPathExtension().lastPathComponent, url: url, info: info)
    }

    /// The time it was made, to read in Finder, and a few random letters so
    /// that two made in the same second do not collide.
    static func newID(_ now: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let letters = "abcdefghijklmnopqrstuvwxyz0123456789"
        let suffix = String((0..<4).map { _ in letters.randomElement()! })
        return "\(f.string(from: now))-\(suffix)"
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

/// The formats a drawing can be exported in.
public enum ExportFormat: String, CaseIterable, Sendable {
    case png, jpeg, heic, tiff

    public var uti: String {
        switch self {
        case .png: "public.png"
        case .jpeg: "public.jpeg"
        case .heic: "public.heic"
        case .tiff: "public.tiff"
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .tiff: "tiff"
        }
    }

    /// The quality of JPEG and HEIC where none is chosen: the drag, the
    /// share, and the save at first.
    public static let defaultQuality = 0.85

    /// Whether the format loses detail to be small: the quality is for these.
    public var isLossy: Bool { self == .jpeg || self == .heic }

    /// The image in this format; `quality` (0–1) is for JPEG and HEIC.
    public func data(_ image: CGImage, quality: Double = ExportFormat.defaultQuality) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, uti as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if isLossy { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}

