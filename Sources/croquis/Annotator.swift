import AppKit
import CroquisCore
import Observation
import SwiftUI

enum AnnotationTool: String, CaseIterable {
    case select, pen, highlighter, arrow, rectangle, roundedRectangle, ellipse, line, text, stamp, mosaic, crop

    /// The tools of the group of shapes, under one button.
    static let shapes: [AnnotationTool] = [.rectangle, .roundedRectangle, .ellipse, .line]
    var isShape: Bool { Self.shapes.contains(self) }

    var label: String {
        switch self {
        case .select: "選んで動かす"
        case .pen: "ペン"
        case .highlighter: "蛍光ペン"
        case .arrow: "矢印"
        case .rectangle: "四角"
        case .roundedRectangle: "角丸の四角"
        case .ellipse: "楕円"
        case .line: "線"
        case .text: "文字"
        case .mosaic: "モザイク"
        case .stamp: "ラベル"
        case .crop: "切り抜き"
        }
    }

    /// The picture of the tool (the design system's Icons).
    var icon: Icon {
        switch self {
        case .select: .toolSelect
        case .pen: .toolPen
        case .highlighter: .toolHighlighter
        case .arrow: .toolArrow
        case .rectangle: .toolRectangle
        case .roundedRectangle: .toolRoundedRectangle
        case .ellipse: .toolEllipse
        case .line: .toolLine
        case .text: .toolText
        case .mosaic: .toolMosaic
        case .stamp: .toolStamp
        case .crop: .toolCrop
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .select: "v"
        case .pen: "p"
        case .highlighter: "h"
        case .arrow: "a"
        case .rectangle: "r"
        case .roundedRectangle: "u"
        case .ellipse: "o"
        case .line: "l"
        case .text: "t"
        case .mosaic: "m"
        case .stamp: "s"
        case .crop: "c"
        }
    }
}

/// What takes the place of the tools in the column on the left.
enum ToolPalette {
    case shapes, pens, stamps, colors, weights
}

/// The image being drawn on: the marks, and what is drawn now. A crop cuts
/// the image down, and the drawing goes on on what is left.
@MainActor
@Observable
final class AnnotatorModel {
    /// The whole image, as it was taken: a crop only chooses a part of it,
    /// so that the crop can be changed later.
    let original: CGImage
    /// The part of `original` shown and given out, in its pixels; nil for
    /// the whole of it.
    private(set) var crop: CGRect? {
        didSet { if crop != oldValue { onChange() } }
    }
    /// While the crop tool is on a cropped image: the whole image is shown,
    /// with the crop it had as the range, and this is that crop, to go back
    /// to with esc or another tool.
    private var cropBeingChanged: CGRect?
    /// The image as it is shown: the cropped part of `original`.
    private(set) var image: CGImage
    /// The size the marks are measured against: the image's at the start,
    /// so that a crop does not make them thinner or smaller.
    let basis: CGSize
    private(set) var annotations: [Annotation] = [] {
        didSet { if annotations != oldValue { onChange() } }
    }
    /// What undo goes back to: the marks, the crop and the size of what
    /// goes out, which the crop tool changes together.
    private var undoStack: [(annotations: [Annotation], crop: CGRect?, scale: Double)] = []
    /// The image with the marks.
    private(set) var rendered: NSImage

    var tool: AnnotationTool = .arrow {
        didSet {
            if tool == .pen || tool == .highlighter { penTool = tool }
            if tool.isShape { shapeTool = tool }
            if tool == .crop, oldValue != .crop { toolBeforeCrop = oldValue }
            if tool != .crop, oldValue == .crop { endResizing() }
            if tool != .select {
                selected = nil
                group = []
            }
            if tool != .crop { cropRange = nil }
            if tool == .crop, oldValue != .crop { beginChangingCrop() }
            if tool != .crop, oldValue == .crop { endChangingCrop() }
        }
    }
    /// The tool to go back to when the crop tool is done.
    private var toolBeforeCrop: AnnotationTool = .arrow

    /// What the crop tool does, as its switch chooses: cut the image,
    /// or change the size of what goes out.
    enum CropMode { case crop, resize }
    var cropMode: CropMode = .crop {
        didSet {
            guard cropMode != oldValue else { return }
            if cropMode == .resize {
                zoomBeforeResize = zoom
                zoom = pendingScale
            } else {
                endResizing()
            }
        }
    }
    /// The size of what goes out, while the crop tool changes it: it
    /// becomes `outputScale` when applied.
    var pendingScale: Double = 1 {
        didSet { if cropMode == .resize { zoom = pendingScale } }
    }
    /// The zoom before the resize, which shows the image at the size it
    /// will go out.
    private var zoomBeforeResize: Double??

    private func endResizing() {
        if let z = zoomBeforeResize { zoom = z }
        zoomBeforeResize = nil
    }

    /// The size the resize is measured on: the chosen range, which the
    /// crop applied together with it gives.
    var resizeBase: CGSize { cropRange?.size ?? size }
    var pendingOutputSize: (width: Int, height: Int) { Resizer.size(resizeBase, scale: pendingScale) }

    /// The range chosen with the crop tool, not cut yet: ↩ or 切り抜く cuts
    /// the image to it, esc drops it. In the pixels of the image.
    private(set) var cropRange: CGRect? {
        didSet {
            if let r = cropRange, Self.pixelAligned(r) != r { cropRange = Self.pixelAligned(r) }
        }
    }
    /// A drag on the range: a corner (0–3) or the middle of an edge (4–7:
    /// top, right, bottom, left) resizes it, nil moves it.
    private var cropEdit: (original: CGRect, start: CGPoint, corner: Int?)?
    private var cropDragNew = false
    private(set) var color = AnnotatorModel.colors[0]
    private(set) var weight: AnnotationWeight = .regular
    /// The highlighter has its own colors and weight, yellow at first: a
    /// red pen and a yellow highlighter are used one after the other.
    private(set) var highlightColor = AnnotatorModel.highlightColors[0]
    private(set) var highlightWeight: AnnotationWeight = .regular
    private(set) var textScale: CGFloat = 1
    private(set) var stampKind: StampKind = .ok
    private(set) var stampScale: CGFloat = 1
    /// The stamp whose text is being typed; its text is `pendingString`.
    private(set) var pendingStamp: Stamp?
    /// The mark picked with the select tool, as its index.
    private(set) var selected: Int? {
        didSet { if selected != nil { group = [] } }
    }
    /// The marks picked together with the select tool, two or more, in
    /// their order (a box drawn around them, or ⇧-clicks): moved, deleted
    /// and colored together. Empty when one or none is picked.
    private(set) var group: [Int] = []
    /// The box being drawn with the select tool from an empty place, in the
    /// pixels of the image, and the marks it touches.
    private(set) var band: CGRect?
    private var bandStart: CGPoint?
    private var bandBase: [Int] = []
    /// The picked marks being dragged together: where they were and where
    /// the drag started.
    private var movingGroup: (originals: [Int: Annotation], start: CGPoint)?
    /// Whether this drag began as a ⇧-click on a mark: done at its start.
    private var shiftClicked = false
    /// The mark being dragged: where it was, where the drag started, and
    /// the handle held (nil when the whole mark moves).
    private var moving: (original: Annotation, start: CGPoint, handle: Int?)?
    /// Whether the mark under the click was picked before it: a click on a
    /// picked text edits it.
    private var clickedPicked = false
    /// Where the text being edited was among the marks, to put it back there.
    private var editingIndex: Int?

    /// The drag being made, in the pixels of the image.
    var draft: (start: CGPoint, end: CGPoint)?
    /// The ground of the image as it is now, read the first time a
    /// highlight is drawn on it, to show the highlight while it is drawn.
    @ObservationIgnored private var groundCache: (image: CGImage, map: GroundMap)?

    /// How the highlight being drawn is shown, as `render` would put it on
    /// the ground under it: 1 multiplied, 0 screened. The final one is mixed
    /// pixel by pixel; while drawing, the whole line takes the mean.
    var penMultiply: Float {
        if groundCache?.image !== image {
            groundCache = AnnotationRenderer.groundMap(of: image, size: basis).map { (image, $0) }
        }
        guard let ground = groundCache?.map, !penPoints.isEmpty else { return 1 }
        // A few points along it are enough.
        let step = max(1, penPoints.count / 40)
        let picked = stride(from: 0, to: penPoints.count, by: step).map { penPoints[$0] }
        let sum = picked.reduce(Float(0)) {
            $0 + AnnotationRenderer.highlightMultiply(onGround: ground.brightness(at: $1))
        }
        return sum / Float(picked.count)
    }

    /// The line being drawn with the pen, in the pixels of the image.
    private(set) var penPoints: [CGPoint] = []
    /// Where a text is being typed, in the pixels of the image.
    private(set) var pendingText: CGPoint?
    /// What is being typed, the text being converted by an input method
    /// included: drawn on the image as it will be, while it is typed.
    var pendingString = "" {
        didSet { if pendingText != nil, pendingString != oldValue { render() } }
    }
    /// Where the caret is in the text being typed, in UTF-16 as the input
    /// counts: it is drawn there.
    var pendingCaret = 0

    var onCopy: (Data) -> Void = { _ in }
    var onExport: () -> Void = {}
    /// The size of what goes out, as a ratio to the image (1: its own).
    var outputScale: Double = 1 {
        didSet { if outputScale != oldValue { onChange() } }
    }
    /// The choices that take the place of the tools in the column on the
    /// left: the pens, the stamps, the colors or the weights.
    var palette: ToolPalette? {
        didSet { if palette == nil { palettePinned = false } }
    }
    /// Whether the choices stay when one is chosen (the pin).
    /// Taking the pin out puts the tools back.
    var palettePinned = false
    /// The zoom of the image: nil to fit it in the window (never above
    /// 100%), else the ratio, the image scrolling when it is larger.
    var zoom: Double?
    /// The ratio the image fits the window with, as the canvas measures it.
    var fitScale: Double = 1
    /// The zoom shown: the chosen one, or the fitting one.
    var shownZoom: Double { zoom ?? fitScale }
    static let zoomSteps: [Double] = [0.25, 0.5, 0.75, 1, 1.5, 2, 4]

    func zoomIn() { zoom = Self.zoomSteps.first { $0 > shownZoom + 0.001 } ?? Self.zoomSteps.last }
    func zoomOut() { zoom = Self.zoomSteps.last { $0 < shownZoom - 0.001 } ?? Self.zoomSteps.first }

    /// The format of the file the tab below gives, and the one the export
    /// starts with.
    var exportFormat: ExportFormat = .png {
        didSet { if exportFormat != oldValue { onFormatChange(exportFormat) } }
    }
    @ObservationIgnored var onFormatChange: (ExportFormat) -> Void = { _ in }
    /// Whether the pointer is on the tab below, to light it.
    var hoveringTab = false

    /// The pen of the column: the pen or the highlighter, whichever was
    /// used last.
    var penTool: AnnotationTool = .pen
    /// The shape of the column: whichever of the group was used last.
    var shapeTool: AnnotationTool = .rectangle

    /// The size of what goes out, in pixels.
    var outputSize: (width: Int, height: Int) { Resizer.size(size, scale: outputScale) }

    /// Called when the image or the marks change, to save the drawing.
    @ObservationIgnored var onChange: () -> Void = {}

    static let colors: [ColorValue] = [
        ColorValue(red: 1, green: 0.23, blue: 0.19),  // red
        ColorValue(red: 1, green: 0.8, blue: 0),  // yellow
        ColorValue(red: 0.04, green: 0.61, blue: 0.96),  // sky
        ColorValue(red: 0.2, green: 0.78, blue: 0.35),  // green
        ColorValue(red: 0.1, green: 0.1, blue: 0.1),  // black
    ]

    /// The colors of the highlighter: bright and light, as the inks of
    /// highlighters, which the colors of the pen are not.
    static let highlightColors: [ColorValue] = [
        ColorValue(red: 1, green: 0.96, blue: 0.1),  // yellow
        ColorValue(red: 0.55, green: 1, blue: 0.3),  // green
        ColorValue(red: 0.35, green: 0.9, blue: 1),  // blue
        ColorValue(red: 1, green: 0.45, blue: 0.85),  // pink
        ColorValue(red: 1, green: 0.66, blue: 0.2),  // orange
    ]

    /// `crop`, `basis` and `annotations` come back from a saved drawing;
    /// the marks are in the pixels of `original`.
    init(original: CGImage, crop: CGRect? = nil, basis: CGSize? = nil, annotations: [Annotation] = []) {
        self.original = original
        let crop = crop.flatMap { Self.valid($0, in: original) }
        self.crop = crop
        let shown = crop.flatMap { original.cropping(to: $0) } ?? original
        image = shown
        self.basis = basis ?? CGSize(width: original.width, height: original.height)
        self.annotations = annotations.map { $0.moved(by: CGSize(width: -(crop?.minX ?? 0), height: -(crop?.minY ?? 0))) }
        rendered = NSImage(cgImage: shown, size: .zero)
        render()
    }

    /// `rect` made whole pixels and kept inside the image; nil when it is
    /// empty or the whole image.
    private static func valid(_ rect: CGRect, in image: CGImage) -> CGRect? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let r = pixelAligned(rect.standardized).intersection(bounds)
        guard r.width >= 1, r.height >= 1, r != bounds else { return nil }
        return r
    }

    /// `rect` with its edges on whole pixels, each to the nearest: what is
    /// shown as its size is what is cut.
    static func pixelAligned(_ rect: CGRect) -> CGRect {
        let x0 = rect.minX.rounded(), y0 = rect.minY.rounded()
        return CGRect(x: x0, y: y0, width: rect.maxX.rounded() - x0, height: rect.maxY.rounded() - y0)
    }

    /// What is kept in the working folder: the marks in the pixels of
    /// `original`, and the crop (the one being changed counts as it was).
    var saved: (annotations: [Annotation], crop: CGRect?) {
        let shown = cropBeingChanged == nil ? crop : nil
        let marks = annotations.map {
            $0.moved(by: CGSize(width: shown?.minX ?? 0, height: shown?.minY ?? 0))
        }
        return (marks, cropBeingChanged ?? crop)
    }

    /// Shows `crop` of the whole image; the marks are left as they are.
    private func show(crop c: CGRect?) {
        image = c.flatMap { original.cropping(to: $0) } ?? original
        crop = c
    }

    /// The crop tool on a cropped image: the whole image comes back, with
    /// the crop as the range to change.
    private func beginChangingCrop() {
        cropMode = .crop
        pendingScale = outputScale
        guard let c = crop else {
            // The whole image is the range at first.
            commitText()
            cropRange = CGRect(origin: .zero, size: size)
            return
        }
        commitText()
        cropBeingChanged = c
        annotations = annotations.map { $0.moved(by: CGSize(width: c.minX, height: c.minY)) }
        show(crop: nil)
        cropRange = c
        render()
    }

    /// Leaves the crop as it was before the crop tool.
    private func endChangingCrop() {
        guard let c = cropBeingChanged else { return }
        cropBeingChanged = nil
        cropRange = nil
        annotations = annotations.map { $0.moved(by: CGSize(width: -c.minX, height: -c.minY)) }
        show(crop: c)
        render()
    }

    /// Whether the image is cropped, or was before the crop tool: the
    /// toolbar then offers to show the whole image again.
    var isCropped: Bool { crop != nil || cropBeingChanged != nil }

    /// The size of the image as it is now, in pixels.
    var size: CGSize { CGSize(width: image.width, height: image.height) }

    var canUndo: Bool { !undoStack.isEmpty }

    func add(_ annotation: Annotation) {
        undoStack.append((annotations, crop, outputScale))
        annotations.append(annotation)
        render()
    }

    /// Adds what was just drawn and picks it, to change it at once by its
    /// handles; the tool stays, to draw the next one.
    private func addAndSelect(_ annotation: Annotation) {
        add(annotation)
        selected = annotations.count - 1
    }

    /// Whether a drag with a drawing tool is on a handle of the mark just
    /// drawn: it changes that mark instead of drawing.
    private var handleDrag = false

    /// A drag with a drawing tool: on a handle of the picked mark it changes
    /// it, and gives true; elsewhere nothing is picked any more, and it gives
    /// false, to draw.
    func dragHandle(from start: CGPoint, to end: CGPoint, tolerance: CGFloat) -> Bool {
        if !handleDrag {
            guard draft == nil, penPoints.isEmpty, let i = selected,
                annotations[i].handles(in: basis).contains(where: {
                    hypot($0.x - start.x, $0.y - start.y) <= tolerance * 1.5
                })
            else {
                if draft == nil, penPoints.isEmpty { selected = nil }
                return false
            }
            handleDrag = true
        }
        drag(from: start, to: end, tolerance: tolerance)
        return true
    }

    /// Whether the weight is left out of the toolbar: an arrow has none, its
    /// size comes from the image and its length.
    /// Whether a stamp is picked or the stamp tool is on: the toolbar shows
    /// the kinds of stamps instead of the colors and the weights.
    var editsStamp: Bool {
        if pendingStamp != nil { return true }
        if let i = selected { return annotations[i].stampKind != nil }
        return tool == .stamp
    }

    /// Sets the mark of the stamp put next, and of the picked stamp or the
    /// one being typed.
    func setStampKind(_ kind: StampKind) {
        stampKind = kind
        if pendingStamp != nil {
            pendingStamp?.kind = kind
            render()
        }
        change { $0.withStamp { $0.kind = kind } }
    }


    /// Whether a highlight is picked or the highlighter is on: the toolbar
    /// shows the color and the weight of the highlighter.
    var editsHighlight: Bool {
        if let i = selected, case .highlight = annotations[i] { return true }
        return selected == nil && tool == .highlighter
    }

    /// The color and the weight the toolbar shows.
    var shownColor: ColorValue { editsHighlight ? highlightColor : color }
    var shownWeight: AnnotationWeight { editsHighlight ? highlightWeight : weight }

    var editsArrow: Bool {
        if let i = selected, case .arrow = annotations[i] { return true }
        return selected == nil && tool == .arrow
    }

    /// Whether a text is typed or picked, or the text tool is on: the
    /// toolbar has no weight for it.
    var editsText: Bool {
        if let i = selected { return annotations[i].textScale != nil }
        return tool == .text
    }

    /// Shows only `rect` of the image, in the pixels shown now (the whole
    /// image while the crop tool is on); nil for all of it. The marks keep
    /// their place, and the drawing goes on on the part. The whole image is
    /// kept: the crop can be changed later.
    func cropImage(to rect: CGRect?, scaleBefore: Double? = nil) {
        commitText()
        // The crop tool shows the whole image (`beginChangingCrop`), so the
        // offset is that of a crop still shown, if any.
        let offset = crop.map { CGSize(width: $0.minX, height: $0.minY) } ?? .zero
        let wanted = rect.map { $0.offsetBy(dx: offset.width, dy: offset.height) }
        let r = wanted.flatMap { Self.valid($0, in: original) }
        let before = cropBeingChanged ?? crop
        // Undo goes back to the crop before the crop tool, with its marks.
        let marksBefore = annotations.map {
            $0.moved(by: CGSize(width: offset.width - (before?.minX ?? 0), height: offset.height - (before?.minY ?? 0)))
        }
        undoStack.append((marksBefore, before, scaleBefore ?? outputScale))
        cropBeingChanged = nil
        annotations = annotations.map {
            $0.moved(by: CGSize(width: offset.width - (r?.minX ?? 0), height: offset.height - (r?.minY ?? 0)))
        }
        show(crop: r)
        cropRange = nil
        selected = nil
        group = []
        tool = tool == .crop ? toolBeforeCrop : .select
        render()
        // While the crop tool was on, the whole image was shown already: an
        // uncrop changes nothing shown, but the crop kept changes.
        onChange()
    }

    /// The corners of the chosen range, clockwise from the top left.
    /// The middles of the edges of the range: top, right,
    /// bottom, left. Each moves its edge only.
    var cropEdges: [CGPoint] {
        guard let r = cropRange else { return [] }
        return [
            CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
            CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY),
        ]
    }

    var cropCorners: [CGPoint] {
        guard let r = cropRange else { return [] }
        return [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
        ]
    }

    /// A drag with the crop tool: on a corner of the range it resizes it,
    /// inside it moves it, elsewhere it chooses a new range.
    func cropDrag(from start: CGPoint, to end: CGPoint, tolerance: CGFloat) {
        let image = CGRect(origin: .zero, size: size)
        if cropEdit == nil, !cropDragNew {
            func near(_ p: CGPoint) -> Bool { hypot(p.x - start.x, p.y - start.y) <= tolerance * 1.5 }
            if let r = cropRange, let c = cropCorners.firstIndex(where: near) {
                cropEdit = (r, start, c)
            } else if let r = cropRange, let e = cropEdges.firstIndex(where: near) {
                cropEdit = (r, start, 4 + e)
            } else if let r = cropRange, r.contains(start) {
                cropEdit = (r, start, nil)
            } else {
                cropDragNew = true
            }
        }
        if let edit = cropEdit {
            if let c = edit.corner, c >= 4 {
                // An edge: only it moves, the one across stays.
                let o = edit.original
                let least: CGFloat = 8
                var r = o
                switch c {
                case 4: r = CGRect(x: o.minX, y: min(end.y, o.maxY - least), width: o.width, height: 0)
                    r.size.height = o.maxY - r.minY
                case 5: r.size.width = max(end.x - o.minX, least)
                case 6: r.size.height = max(end.y - o.minY, least)
                default: r = CGRect(x: min(end.x, o.maxX - least), y: o.minY, width: 0, height: o.height)
                    r.size.width = o.maxX - r.minX
                }
                cropRange = r.intersection(image)
            } else if let c = edit.corner {
                let corners = [
                    CGPoint(x: edit.original.minX, y: edit.original.minY),
                    CGPoint(x: edit.original.maxX, y: edit.original.minY),
                    CGPoint(x: edit.original.maxX, y: edit.original.maxY),
                    CGPoint(x: edit.original.minX, y: edit.original.maxY),
                ]
                let fixed = corners[(c + 2) % 4]
                // At least a few pixels each way, so that the range is not lost.
                let least: CGFloat = 8
                let w = max(abs(end.x - fixed.x), least)
                let h = max(abs(end.y - fixed.y), least)
                cropRange = CGRect(
                    x: end.x < fixed.x ? fixed.x - w : fixed.x, y: end.y < fixed.y ? fixed.y - h : fixed.y,
                    width: w, height: h
                ).intersection(image)
            } else {
                // Moved whole, kept inside the image.
                var r = edit.original.offsetBy(dx: end.x - edit.start.x, dy: end.y - edit.start.y)
                r.origin.x = min(max(r.minX, 0), size.width - r.width)
                r.origin.y = min(max(r.minY, 0), size.height - r.height)
                cropRange = r
            }
        } else {
            draft = (start, end)
        }
    }

    /// Ends a drag with the crop tool.
    func endCropDrag(from start: CGPoint, to end: CGPoint) {
        defer {
            cropEdit = nil
            cropDragNew = false
            draft = nil
        }
        guard cropEdit == nil else { return }
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
            height: abs(end.y - start.y))
        // A click outside the range drops it; a drag chooses a new one, if
        // it is a range at all (a few pixels each way).
        // A click keeps the range: there is always one.
        let r = rect.intersection(CGRect(origin: .zero, size: size))
        if r.width >= 8, r.height >= 8 { cropRange = r }
    }

    /// 適用: the size of what goes out, and the range: the whole
    /// image as the range is no crop. Then the tool before comes back.
    func applyCrop() {
        guard tool == .crop else { return }
        let scaleBefore = outputScale
        let whole = CGRect(origin: .zero, size: size)
        let r = cropRange.flatMap { $0.integral == whole.integral ? nil : $0 }
        let was = cropBeingChanged
        let sameCrop = (r == nil && was == nil) || (r != nil && was != nil && r!.integral == was!.integral)
        if sameCrop {
            // Only the size, if anything: undo gives it back.
            if pendingScale != outputScale {
                undoStack.append((annotations(as: was), was, outputScale))
                outputScale = pendingScale
            }
            cropRange = nil
            tool = toolBeforeCrop
            return
        }
        outputScale = pendingScale
        cropRange = nil
        cropImage(to: r, scaleBefore: scaleBefore)
    }

    /// The marks as they are kept with `crop`, while the crop tool shows
    /// the whole image.
    private func annotations(as crop: CGRect?) -> [Annotation] {
        annotations.map { $0.moved(by: CGSize(width: -(crop?.minX ?? 0), height: -(crop?.minY ?? 0))) }
    }

    /// キャンセル (and esc): the crop and the size as they were,
    /// and the tool before.
    func cancelCrop() {
        guard tool == .crop else { return }
        cropRange = nil
        tool = toolBeforeCrop
    }

    /// The range's size typed in: kept where it starts, inside the image.
    func setCropSize(width: Int? = nil, height: Int? = nil) {
        guard var r = cropRange else { return }
        if let width { r.size.width = CGFloat(min(max(width, 8), Int(size.width - r.minX))) }
        if let height { r.size.height = CGFloat(min(max(height, 8), Int(size.height - r.minY))) }
        cropRange = r
    }

    /// The size typed for what goes out, the ratio kept.
    func setPendingSize(width: Int? = nil, height: Int? = nil) {
        let base = resizeBase
        let s: Double
        if let width { s = Double(width) / base.width } else if let height { s = Double(height) / base.height } else { return }
        pendingScale = min(max(s, Resizer.range.lowerBound), Resizer.range.upperBound)
    }

    /// Shows the whole image again; undo crops it back.
    func uncrop() {
        cropImage(to: nil)
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        cropBeingChanged = nil
        cropRange = nil
        annotations = last.annotations
        show(crop: last.crop)
        outputScale = last.scale
        if tool == .crop { tool = .select }
        selected = nil
        group = []
        render()
        onChange()
    }

    /// Sets the color of what is drawn next, and of the picked mark.
    func setColor(_ c: ColorValue) {
        if editsHighlight {
            highlightColor = c
            change { $0.with(color: c) }
            return
        }
        color = c
        change { $0.with(color: c) }
        if pendingText != nil { render() }
    }

    /// Sets the weight of what is drawn next, and of the picked mark.
    func setWeight(_ w: AnnotationWeight) {
        if editsHighlight { highlightWeight = w } else { weight = w }
        change { $0.with(weight: w) }
    }

    private func change(_ transform: (Annotation) -> Annotation) {
        if !group.isEmpty {
            let changed = group.map { transform(annotations[$0]) }
            guard changed != group.map({ annotations[$0] }) else { return }
            undoStack.append((annotations, crop, outputScale))
            for (i, mark) in zip(group, changed) { annotations[i] = mark }
            render()
            return
        }
        guard let i = selected else { return }
        let changed = transform(annotations[i])
        guard changed != annotations[i] else { return }
        undoStack.append((annotations, crop, outputScale))
        annotations[i] = changed
        render()
    }

    /// Picks the mark at `index` with the select tool.
    func select(_ index: Int) {
        guard annotations.indices.contains(index) else { return }
        tool = .select
        selected = index
        adoptLook(of: annotations[index])
    }

    /// Shows the color, the weight and the text size of a
    /// picked mark in the toolbar; they are also what is drawn next.
    private func adoptLook(of mark: Annotation) {
        if let st = mark.stamp {
            stampKind = st.kind
            stampScale = st.scale
        }
        if case .highlight(_, let c, let w) = mark {
            highlightColor = c
            highlightWeight = w
            return
        }
        if let w = mark.weight { weight = w }
        if let c = mark.color { color = c }
        if let t = mark.textScale { textScale = t }
    }

    /// Whether one mark or more is picked.
    var hasSelection: Bool { selected != nil || !group.isEmpty }

    func deleteSelected() {
        if !group.isEmpty {
            undoStack.append((annotations, crop, outputScale))
            for i in group.sorted(by: >) { annotations.remove(at: i) }
            group = []
            render()
            return
        }
        guard let i = selected else { return }
        undoStack.append((annotations, crop, outputScale))
        annotations.remove(at: i)
        selected = nil
        render()
    }

    /// Which of the handles of the picked mark moves the tail of a stamp.
    var selectedTailHandle: Int? {
        guard let i = selected, annotations[i].stamp != nil else { return nil }
        return 4
    }

    /// Where the picked mark is, in the pixels of the image: for a stamp,
    /// its body, which its corners size.
    var selectedBounds: CGRect? {
        if let i = selected, let st = annotations[i].stamp {
            return AnnotationRenderer.stampBody(st, size: basis)
        }
        return selected.map { annotations[$0].bounds(in: basis) }
    }

    /// Where each of the marks picked together is, in the pixels of the
    /// image; while a box is drawn, the marks it touches.
    var groupBounds: [CGRect] {
        group.map { i in
            annotations[i].stamp.map { AnnotationRenderer.stampBody($0, size: basis) }
                ?? annotations[i].bounds(in: basis)
        }
    }

    /// Whether the picked mark gets a frame: a text or a line drawn by hand,
    /// whose extent the handles alone do not show.
    var showsSelectedFrame: Bool {
        guard let i = selected else { return false }
        switch annotations[i] {
        case .text, .stroke, .highlight, .stamp: return true
        default: return false
        }
    }

    /// The handles of the picked mark, in the pixels of the image.
    var selectedHandles: [CGPoint] {
        selected.map { annotations[$0].handles(in: basis) } ?? []
    }

    /// A drag with the select tool: a handle of the picked mark changes its
    /// shape; otherwise the mark under it is picked and moved.
    /// `tolerance` is how far from a line still touches it, in pixels.
    func drag(from start: CGPoint, to end: CGPoint, tolerance: CGFloat) {
        if shiftClicked { return }
        if bandStart != nil {
            drawBand(to: end)
            return
        }
        if let movingGroup {
            let by = CGSize(width: end.x - movingGroup.start.x, height: end.y - movingGroup.start.y)
            for (i, mark) in movingGroup.originals { annotations[i] = mark.moved(by: by) }
            render()
            return
        }
        if moving == nil {
            func near(_ p: CGPoint) -> Bool { hypot(p.x - start.x, p.y - start.y) <= tolerance * 1.5 }
            let hit = AnnotationRenderer.hit(annotations, at: start, size: basis, tolerance: tolerance)
            // ⇧ adds the mark to the picked ones, or takes it away, as in Finder.
            if NSEvent.modifierFlags.contains(.shift) {
                if let i = hit {
                    togglePicked(i)
                    shiftClicked = true
                } else {
                    beginBand(at: start, keeping: true)
                }
                return
            }
            if !group.isEmpty, let i = hit, group.contains(i) {
                undoStack.append((annotations, crop, outputScale))
                movingGroup = (Dictionary(uniqueKeysWithValues: group.map { ($0, annotations[$0]) }), start)
                return
            }
            if let i = selected, let h = annotations[i].handles(in: basis).lastIndex(where: near) {
                undoStack.append((annotations, crop, outputScale))
                moving = (annotations[i], start, h)
            } else if let i = AnnotationRenderer.hit(
                annotations, at: start, size: basis, tolerance: tolerance)
            {
                clickedPicked = selected == i
                selected = i
                undoStack.append((annotations, crop, outputScale))
                moving = (annotations[i], start, nil)
                adoptLook(of: annotations[i])
            } else {
                beginBand(at: start, keeping: false)
                return
            }
        }
        guard let i = selected, let moving else { return }
        if let h = moving.handle {
            annotations[i] = moving.original.moving(handle: h, to: end, in: basis)
        } else {
            annotations[i] = moving.original.moved(
                by: CGSize(width: end.x - moving.start.x, height: end.y - moving.start.y))
        }
        render()
    }

    /// A box from an empty place: it picks the marks it touches. With ⇧,
    /// they are added to those picked before.
    private func beginBand(at start: CGPoint, keeping: Bool) {
        bandBase = keeping ? (group.isEmpty ? (selected.map { [$0] } ?? []) : group) : []
        selected = nil
        group = bandBase.count > 1 ? bandBase : []
        bandStart = start
        band = CGRect(origin: start, size: .zero)
    }

    private func drawBand(to end: CGPoint) {
        guard let start = bandStart else { return }
        let r = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
            height: abs(end.y - start.y))
        band = r
        let touched = annotations.indices.filter { i in
            let b =
                annotations[i].stamp.map { AnnotationRenderer.stampBody($0, size: basis) }
                ?? annotations[i].bounds(in: basis)
            return b.intersects(r)
        }
        // Shown as a group while the box is drawn, one mark included.
        group = Array(Set(bandBase).union(touched)).sorted()
    }

    /// Adds the mark at `index` to the picked ones, or takes it away.
    private func togglePicked(_ index: Int) {
        var picked = group.isEmpty ? (selected.map { [$0] } ?? []) : group
        if let k = picked.firstIndex(of: index) { picked.remove(at: k) } else { picked.append(index) }
        setPicked(picked.sorted())
    }

    /// One mark picked is picked alone, with its handles; more are a group.
    private func setPicked(_ picked: [Int]) {
        if picked.count == 1 {
            selected = picked[0]
            adoptLook(of: annotations[picked[0]])
        } else {
            selected = nil
            group = picked
        }
    }

    /// Picks all the marks (⌘A with the select tool).
    func selectAll() {
        commitText()
        tool = .select
        setPicked(Array(annotations.indices))
    }

    func endDrag() {
        if shiftClicked {
            shiftClicked = false
            return
        }
        if bandStart != nil {
            bandStart = nil
            band = nil
            setPicked(group)
            return
        }
        if let movingGroup {
            self.movingGroup = nil
            if group.allSatisfy({ annotations[$0] == movingGroup.originals[$0] }) { undoStack.removeLast() }
            return
        }
        guard let moving, let i = selected else { return }
        self.moving = nil
        // A click without a move only picks the mark, or edits a picked text.
        // A text or a stamp resized by a corner: its size is the one used next.
        if moving.handle != nil {
            if annotations[i].textScale != nil, let sc = annotations[i].scale { textScale = sc }
            if annotations[i].stampKind != nil, let sc = annotations[i].scale { stampScale = sc }
        }
        if annotations[i] == moving.original {
            undoStack.removeLast()
            if clickedPicked, moving.handle == nil,
                annotations[i].textScale != nil || annotations[i].stamp != nil
            {
                editText(i)
            }
        }
    }

    /// Opens the text at `index`, or the text of the stamp there, to type
    /// in it again, where it is drawn.
    func editText(_ index: Int) {
        guard annotations.indices.contains(index) else { return }
        let string: String
        let point: CGPoint
        switch annotations[index] {
        case .text(let s, let p, let c, let scale):
            (string, point) = (s, p)
            tool = .text
            color = c
            textScale = scale
        case .stamp(let st):
            (string, point) = (st.text, st.at)
            tool = .stamp
            adoptLook(of: .stamp(st))
            pendingStamp = st
        default:
            return
        }
        undoStack.append((annotations, crop, outputScale))
        annotations.remove(at: index)
        editingIndex = index
        pendingText = point
        pendingString = string
        pendingCaret = (string as NSString).length
        render()
    }

    /// Ends a drag of the current tool, in the pixels of the image.
    /// Adds where the pointer is to the line of the pen. Points closer than
    /// `spacing` pixels to the last are left out: they only make it heavy.
    func pen(at p: CGPoint, spacing: CGFloat) {
        if let last = penPoints.last, hypot(p.x - last.x, p.y - last.y) < spacing { return }
        penPoints.append(p)
    }

    func finishDrag(from start: CGPoint, to end: CGPoint) {
        draft = nil
        if handleDrag {
            handleDrag = false
            endDrag()
            return
        }
        if tool == .pen || tool == .highlighter {
            // The pen stays the tool, to draw the next line, as in writing.
            pen(at: end, spacing: 0.5)
            if !penPoints.isEmpty {
                add(
                    tool == .pen
                        ? .stroke(penPoints, color: color, weight: weight)
                        : .highlight(penPoints, color: highlightColor, weight: highlightWeight))
            }
            penPoints = []
            return
        }
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
            height: abs(end.y - start.y))
        let moved = rect.width > 4 || rect.height > 4
        switch tool {
        case .select:
            endDrag()
        case .arrow where moved:
            addAndSelect(.arrow(from: start, to: end, color: color))
        case .rectangle where moved:
            addAndSelect(.rectangle(rect, color: color, weight: weight))
        case .roundedRectangle where moved:
            addAndSelect(.roundedRectangle(rect, color: color, weight: weight))
        case .ellipse where moved:
            addAndSelect(.ellipse(rect, color: color, weight: weight))
        case .line where moved:
            addAndSelect(.line(from: start, to: end, color: color, weight: weight))
        case .mosaic where moved:
            addAndSelect(.mosaic(rect))
        case .crop:
            endCropDrag(from: start, to: end)
        case .stamp:
            // On a stamp, type in it again; elsewhere, put one whose tail
            // points at the click, and type its text at once: none leaves the
            // mark alone. Its tail is moved by its handle afterwards.
            if let i = AnnotationRenderer.hit(annotations, at: end, size: basis, tolerance: 4),
                annotations[i].stamp != nil
            {
                editText(i)
            } else {
                let st = newStamp(from: start, to: end, dragged: moved)
                pendingStamp = st
                pendingText = st.at
                pendingString = ""
                pendingCaret = 0
                render()
            }
        case .text:
            // On a text, edit it; elsewhere, start a new one.
            if let i = AnnotationRenderer.hit(annotations, at: end, size: basis, tolerance: 4),
                annotations[i].textScale != nil
            {
                editText(i)
            } else {
                pendingText = end
                pendingString = ""
                pendingCaret = 0
            }
        default:
            break
        }
    }

    /// A stamp put by the stamp tool. Dragged, its tail points where the
    /// drag began and its body is where it ends; clicked, it sits above the
    /// point, its tail pointing down at it.
    func newStamp(from start: CGPoint, to end: CGPoint, dragged: Bool) -> Stamp {
        var st = Stamp(stampKind, at: .zero, scale: stampScale)
        if dragged {
            let b = AnnotationRenderer.stampBody(st, size: basis)
            st.at = CGPoint(x: end.x - b.width / 2, y: end.y - b.height / 2)
            st.tip = start
        } else {
            let tip = AnnotationRenderer.stampDefaultTip(st, size: basis)
            st.at = CGPoint(x: end.x - tip.x, y: end.y - tip.y)
            st.tip = end
        }
        return st
    }

    /// Ends the text being typed: it becomes a mark, picked. An edited text
    /// goes back where it was among the marks; one left empty is gone.
    func commitText() {
        guard let point = pendingText else { return }
        let string = pendingString
        let index = editingIndex
        let stamp = pendingStamp
        pendingText = nil
        pendingString = ""
        pendingStamp = nil
        editingIndex = nil
        // Trailing new lines would only make the text taller.
        let trimmed = string.replacingOccurrences(
            of: "\\s+$", with: "", options: .regularExpression)
        let mark: Annotation
        if var st = stamp {
            // A stamp stays without a text: it is its mark alone.
            st.text = trimmed.trimmingCharacters(in: .whitespaces)
            mark = .stamp(st)
        } else {
            guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                render()
                return
            }
            mark = .text(trimmed, at: point, color: color, scale: textScale)
        }
        if let index {
            // The undo for the edit was kept when it began.
            let i = min(index, annotations.count)
            annotations.insert(mark, at: i)
            render()
            tool = .select
            selected = i
        } else {
            addAndSelect(mark)
        }
    }

    /// The text being typed as a mark, to draw it as it will be.
    private var pendingMark: Annotation? {
        if var st = pendingStamp {
            st.text = pendingString
            return .stamp(st)
        }
        guard let point = pendingText, !pendingString.isEmpty else { return nil }
        return .text(pendingString, at: point, color: color, scale: textScale)
    }

    private func render() {
        let marks = annotations + (pendingMark.map { [$0] } ?? [])
        if let drawn = AnnotationRenderer.render(image, annotations: marks, basis: basis) {
            rendered = NSImage(cgImage: drawn, size: .zero)
        }
    }

    /// The PNG of the result.
    func result() -> Data? {
        AnnotationRenderer.render(image, annotations: annotations, basis: basis)
            .flatMap(AnnotationRenderer.png)
    }

    func copy() {
        commitText()
        if let data = result() { onCopy(data) }
    }

    func export() {
        commitText()
        onExport()
    }

    /// The image with the marks burnt in, at the output size.
    func resultImage() -> CGImage? {
        AnnotationRenderer.render(image, annotations: annotations, basis: basis)
            .flatMap { Resizer.resize($0, scale: outputScale) }
    }
}

struct AnnotatorView: View {
    @Bindable var model: AnnotatorModel
    /// What sits in the middle of the top bar (croquis's way to take a new
    /// image), and at its right end (share and trash).
    var center: AnyView?
    var trailing: AnyView?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                toolColumn
                Divider()
                VStack(spacing: 0) {
                    if model.tool == .crop {
                        cropBar
                        Divider()
                    }
                    canvas
                        .padding(16)
                        .overlay(alignment: .bottom) {
                            if model.tool == .crop, model.cropMode == .resize { resizeSlider }
                        }
                }
                .background(Theme.surfaceStage)
            }
        }
        .background { hiddenKeys }
    }

    /// The buttons of the crop tool on the left while it is on, and the
    /// buttons for the result on the right.
    private var topBar: some View {
        ZStack {
            HStack(spacing: 12) {
                Spacer(minLength: 12)
                resultButtons
                trailing
            }
            center
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: The bar of the crop tool

    /// The switch between crop and resize on the left, the size in the
    /// middle, キャンセル and 適用 on the right.
    private var cropBar: some View {
        HStack(spacing: 10) {
            cropModeSwitch
            Spacer(minLength: 8)
            sizeFields
            Spacer(minLength: 8)
            barButton("キャンセル", icon: .actionCancel, primary: false) { model.cancelCrop() }
                .help("切り抜きと大きさを元のままにする（esc）")
            barButton("適用", icon: .actionApply, primary: true) { model.applyCrop() }
                .help("この範囲と大きさにする（↩）")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    /// 切り抜き and サイズ変更, as the segmented control of macOS.
    private var cropModeSwitch: some View {
        Picker("", selection: $model.cropMode) {
            Label { Text("切り抜き") } icon: { IconImage(.toolCrop, size: 14) }
                .tag(AnnotatorModel.CropMode.crop)
            Label { Text("サイズ変更") } icon: { IconImage(.toolResize, size: 14) }
                .tag(AnnotatorModel.CropMode.resize)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("切り抜きと、サイズ変更（渡す画像の大きさ）を切り替える")
    }

    /// The range's size, or the size of what goes out, as pixels.
    private var sizeFields: some View {
        let resize = model.cropMode == .resize
        let range = model.cropRange?.size ?? model.size
        let out = model.pendingOutputSize
        let width = Binding<Int>(
            get: { resize ? out.width : Int(range.width.rounded()) },
            set: { resize ? model.setPendingSize(width: $0) : model.setCropSize(width: $0) })
        let height = Binding<Int>(
            get: { resize ? out.height : Int(range.height.rounded()) },
            set: { resize ? model.setPendingSize(height: $0) : model.setCropSize(height: $0) })
        return HStack(spacing: 8) {
            TextField("幅", value: width, format: .number.grouping(.never))
                .frame(width: 66)
            Text("x").font(.system(size: 11)).foregroundStyle(.secondary)
            TextField("高さ", value: height, format: .number.grouping(.never))
                .frame(width: 66)
        }
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.center)
        .font(.system(size: 12).monospacedDigit())
    }

    /// The buttons of the bar: 適用 filled with the accent, キャンセル
    /// with an edge only.
    private func barButton(
        _ title: String, icon: Icon, primary: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                IconImage(icon, size: 13)
                Text(title).font(Theme.Font.label.weight(.semibold))
            }
            .foregroundStyle(primary ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, primary ? 16 : 12)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.sm)
                    .fill(primary ? Theme.accent : Theme.surfaceRaised))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.sm)
                    .strokeBorder(primary ? Color.clear : Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// −, slider and + under the image while resizing.
    private var resizeSlider: some View {
        HStack(spacing: 14) {
            Button {
                model.pendingScale = max(Resizer.range.lowerBound, (model.pendingScale * 10).rounded() / 10 - 0.1)
            } label: {
                IconImage(.actionMinus, size: 14).foregroundStyle(Theme.inkIcon)
            }
            .buttonStyle(.plain)
            .help("小さく")
            Slider(
                value: Binding(get: { model.pendingScale }, set: { model.pendingScale = $0 }),
                in: 0.05...2)
                .frame(width: 170)
            Button {
                model.pendingScale = min(2, (model.pendingScale * 10).rounded() / 10 + 0.1)
            } label: {
                IconImage(.actionPlus, size: 14).foregroundStyle(Theme.inkIcon)
            }
            .buttonStyle(.plain)
            .help("大きく")
            Text("\(Int((model.pendingScale * 100).rounded()))%")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, 8)
    }

    // MARK: The column of the tools

    /// The tools, then the color and the weight, one under another. A
    /// button with a corner opens its choices in place of the tools.
    private var toolColumn: some View {
        GeometryReader { geo in
            // The tools sit in the middle of the height.
            let groupTop = max(0, (geo.size.height - toolsHeight) / 2)
            ZStack(alignment: .top) {
                if let palette = model.palette {
                    paletteColumn(palette, height: geo.size.height, groupTop: groupTop)
                        .transition(.move(edge: .trailing))
                } else {
                    tools
                        .padding(.top, groupTop)
                        .transition(.move(edge: .leading))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .padding(.vertical, 8)
        .frame(width: 48)
        .clipped()
        .background(Theme.surfaceRaised)
        .animation(.easeOut(duration: 0.18), value: model.palette)
    }

    /// The height of a row of the column.
    private static let row: CGFloat = 40

    /// The height of the tools, the color and the weight.
    private var toolsHeight: CGFloat { 10 * Self.row + dividerHeight }

    /// The rows of the tools, from 選んで動かす to 切り抜き.
    private static let toolRows = 8

    /// How far down the column the button of `palette` is: its choices
    /// start there.
    private func top(of palette: ToolPalette) -> CGFloat {
        switch palette {
        case .shapes: 3 * Self.row
        case .pens: 4 * Self.row
        case .stamps: 5 * Self.row
        case .colors: 8 * Self.row + dividerHeight
        case .weights: 9 * Self.row + dividerHeight
        }
    }

    private var tools: some View {
        VStack(spacing: 0) {
            Group {
                toolButton(.select)
                toolButton(.arrow)
                toolButton(.text)
                groupButton(model.shapeTool, palette: .shapes, active: model.tool.isShape)
                    .help("\(model.shapeTool.label)（R 四角、U 角丸、O 楕円、L 線）。ドラッグで描く。もう一度押すか右下を押すと選べます")
                groupButton(model.penTool, palette: .pens, active: model.tool == .pen || model.tool == .highlighter)
                    .help("\(model.penTool.label)（P ペン、H 蛍光ペン）。ドラッグで描く。もう一度押すか右下を押すと選べます")
                groupButton(.stamp, palette: .stamps, active: model.tool == .stamp)
                    .help("ラベル（S）。クリックで置き、続けて文字を書ける。しっぽはつまみで動かす。もう一度押すか右下を押すと印を選べます")
                toolButton(.mosaic)
                toolButton(.crop)
                divider
                colorButton
                weightButton
            }
        }
    }

    /// The look of a button of the column: chosen, its picture is in the
    /// accent on `accentSoft`; else in `inkIcon`.
    private func cell<Content: View>(chosen: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(chosen ? Theme.accent : Theme.inkIcon)
            .frame(width: 40, height: Self.row)
            .background(chosen ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
            .contentShape(Rectangle())
    }

    /// The small mark in the corner of a button that has choices.
    private var corner: some View {
        Image(systemName: "triangle.fill")
            .font(.system(size: 5))
            .rotationEffect(.degrees(135))
            .foregroundStyle(Theme.inkIcon)
            .padding(3)
    }

    /// The picture of a tool.
    private func toolIcon(_ tool: AnnotationTool) -> some View {
        IconImage(tool.icon, size: 22)
    }

    private func toolButton(_ tool: AnnotationTool) -> some View {
        Button {
            model.tool = tool
        } label: {
            cell(chosen: model.tool == tool) {
                toolIcon(tool)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tool.label)
        .help(toolHelp(tool))
    }

    /// What a tool does, shown when the pointer rests on it: there is no
    /// line of hints under the image, so they are here.
    private func toolHelp(_ tool: AnnotationTool) -> String {
        let name = "\(tool.label)（\(String(tool.key.character).uppercased())）"
        switch tool {
        case .select:
            return name + "。クリックで選ぶ、ドラッグで動かす、つまみで形と大きさを変える。選んだ文字はもう一度クリックで書き直す。⌫ で消す"
        case .arrow: return name + "。ドラッグで引く。描いたすぐあとは、つまみで直せる"
        case .rectangle, .roundedRectangle, .ellipse: return name + "。ドラッグで囲む。描いたすぐあとは、つまみで直せる"
        case .line: return name + "。ドラッグで引く。描いたすぐあとは、つまみで直せる"
        case .text: return name + "。クリックして書く。↩ で改行、esc か ⌘↩ で確定（ほかをクリックしても確定）"
        case .mosaic: return name + "。ドラッグした範囲を隠す。描いたすぐあとは、つまみで直せる"
        case .crop:
            return name + "。切り抜きとサイズ変更。四隅で大きさ、中で位置を直し、↩ か「適用」で決める。esc か「キャンセル」で元のまま。切り抜いたあとも直せる"
        case .pen, .highlighter, .stamp: return name
        }
    }

    /// A tool with choices: pressed, it is taken; pressed again, or on its
    /// corner, its choices open.
    private func groupButton(_ tool: AnnotationTool, palette: ToolPalette, active: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                if active { model.palette = palette } else { model.tool = tool }
            } label: {
                cell(chosen: active) {
                    toolIcon(tool)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tool.label)
            Button {
                if !active { model.tool = tool }
                model.palette = palette
            } label: {
                corner
                    .frame(width: 14, height: 14, alignment: .bottomTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("選択肢を開く")
        }
    }

    /// The color of what is drawn next, or of the picked mark. A stamp has
    /// its own colors, so it has none then.
    private var colorButton: some View {
        let c = model.shownColor
        return Button {
            model.palette = .colors
        } label: {
            cell(chosen: false) {
                Circle()
                    .fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(Theme.hairline))
            }
            .overlay(alignment: .bottomTrailing) { corner }
        }
        .buttonStyle(.plain)
        .disabled(model.editsStamp || model.tool == .crop)
        .opacity(model.editsStamp || model.tool == .crop ? 0.3 : 1)
        .accessibilityLabel("色")
        .help("色。押すと選べます")
    }

    /// The weight of lines. A text is sized by its corners, an arrow by the
    /// image, and a stamp by itself: they have none.
    private var weightButton: some View {
        let none = model.editsText || model.editsArrow || model.editsStamp || model.tool == .crop
        return Button {
            model.palette = .weights
        } label: {
            cell(chosen: false) {
                weightLine(model.shownWeight)
            }
            .overlay(alignment: .bottomTrailing) { corner }
        }
        .buttonStyle(.plain)
        .disabled(none)
        .opacity(none ? 0.3 : 1)
        .accessibilityLabel("太さ")
        .help("太さ（1 2 3）。押すと選べます")
    }

    private func weightLine(_ w: AnnotationWeight) -> some View {
        Capsule()
            .fill(Theme.ink)
            .frame(width: 18, height: [1.5, 3, 5.5][w.rawValue])
            .rotationEffect(.degrees(-45))
    }

    private func stampMark(_ kind: StampKind, size: CGFloat) -> some View {
        let c = kind.color
        return Text(kind.mark)
            .font(.system(size: size * 0.62, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue)))
    }

    /// The choices in place of the tools, from where their button was (up
    /// as far as needed to fit), under the pin. One chosen, the tools come
    /// back, unless the pin is in.
    @ViewBuilder
    private func paletteColumn(_ palette: ToolPalette, height: CGFloat, groupTop: CGFloat) -> some View {
        let count: Int =
            switch palette {
            case .shapes: AnnotationTool.shapes.count
            case .pens: 2
            case .stamps: StampKind.allCases.count
            case .colors: (model.editsHighlight ? AnnotatorModel.highlightColors : AnnotatorModel.colors).count
            case .weights: AnnotationWeight.allCases.count
            }
        let choicesTop = choicesTop(palette, count: count, height: height, groupTop: groupTop)
        let pinTop = max(0, min(groupTop, choicesTop - Self.row))
        let gap = choicesTop - pinTop - Self.row
        VStack(spacing: 0) {
            Spacer().frame(height: pinTop)
            pinButton
            Spacer().frame(height: gap)
            choices(palette)
        }
    }

    /// Where the choices start. The rule: the pin on the row of the
    /// first tool; under it, as many rows as there are tools. The choices
    /// start on the row of their button, and go up until their end is in
    /// those rows; if they are more than the rows, they start under the pin
    /// and go past them.
    private func choicesTop(_ palette: ToolPalette, count: Int, height: CGFloat, groupTop: CGFloat) -> CGFloat {
        let fitting = groupTop + CGFloat(Self.toolRows + 1 - count) * Self.row
        let top = max(min(groupTop + top(of: palette), fitting), groupTop + Self.row)
        // A window too short for them: up as far as the top of the column.
        return max(min(top, height - CGFloat(count) * Self.row), Self.row)
    }

    /// The pin: in, the choices stay; out, the tools come back.
    private var pinButton: some View {
        Button {
            if model.palettePinned { model.palette = nil } else { model.palettePinned = true }
        } label: {
            cell(chosen: model.palettePinned) {
                IconImage(model.palettePinned ? .pinFill : .pin, size: 18)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.palettePinned ? "ピンを外す" : "ピンを立てる")
        .help(model.palettePinned ? "ピンを外して道具に戻る" : "ピンを立てると、選んでもこの列のままになります")
    }

    @ViewBuilder
    private func choices(_ palette: ToolPalette) -> some View {
        switch palette {
        case .shapes:
            ForEach(AnnotationTool.shapes, id: \.self) { tool in
                choice(chosen: model.tool == tool, help: "\(tool.label)（\(String(tool.key.character).uppercased())）") {
                    model.tool = tool
                } label: {
                    toolIcon(tool)
                }
                .accessibilityLabel(tool.label)
            }
        case .pens:
            ForEach([AnnotationTool.pen, .highlighter], id: \.self) { tool in
                choice(chosen: model.tool == tool, help: "\(tool.label)（\(String(tool.key.character).uppercased())）") {
                    model.tool = tool
                } label: {
                    toolIcon(tool)
                }
                .accessibilityLabel(tool.label)
            }
        case .stamps:
            ForEach(StampKind.allCases, id: \.self) { kind in
                choice(chosen: model.stampKind == kind, help: "印: \(kind.mark)") {
                    model.setStampKind(kind)
                    // A picked stamp changes its mark; else stamps are put next.
                    if !model.editsStamp { model.tool = .stamp }
                } label: {
                    stampMark(kind, size: 22)
                }
                .accessibilityLabel("印 \(kind.mark)")
            }
        case .colors:
            ForEach(
                Array((model.editsHighlight ? AnnotatorModel.highlightColors : AnnotatorModel.colors).enumerated()),
                id: \.offset
            ) { _, c in
                choice(chosen: model.shownColor == c, help: "この色にする") {
                    model.setColor(c)
                } label: {
                    // The chosen color: a dark ring around its white edge.
                    Circle()
                        .fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                        .padding(2)
                        .overlay(
                            Circle().strokeBorder(
                                Color(white: 0.35).opacity(model.shownColor == c ? 1 : 0), lineWidth: 2))
                }
                .accessibilityLabel("色")
            }
        case .weights:
            ForEach(AnnotationWeight.allCases, id: \.self) { w in
                choice(
                    chosen: model.shownWeight == w,
                    help: "\(["細い", "ふつう", "太い"][w.rawValue])（\(w.rawValue + 1)）"
                ) {
                    model.setWeight(w)
                } label: {
                    weightLine(w)
                }
                .accessibilityLabel(["細い", "ふつう", "太い"][w.rawValue])
            }
        }
    }

    /// The line between the tools and the color.
    private var divider: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(width: 28, height: 1)
            .frame(height: dividerHeight)
    }

    private var dividerHeight: CGFloat { 26 }

    private func choice<Label: View>(
        chosen: Bool, help: String, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button {
            action()
            if !model.palettePinned { model.palette = nil }
        } label: {
            cell(chosen: chosen, label)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    /// The keys of the tools and the weights, kept whether their buttons
    /// are shown or not (the highlighter is under the pen, the weights under
    /// their button).
    private var hiddenKeys: some View {
        ZStack {
            ForEach(AnnotationTool.allCases, id: \.self) { tool in
                Button("") {
                    model.tool = tool
                    if !model.palettePinned { model.palette = nil }
                }
                .keyboardShortcut(letterKey(tool.key))
            }
            ForEach(AnnotationWeight.allCases, id: \.self) { w in
                Button("") { model.setWeight(w) }
                    .keyboardShortcut(letterKey(KeyEquivalent(Character("\(w.rawValue + 1)"))))
            }
            Button("") { model.palette = nil }
                .keyboardShortcut(model.palette != nil ? KeyboardShortcut(.escape, modifiers: []) : nil)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// Undo, copy and export, each with its name.
    private var resultButtons: some View {
        HStack(spacing: 2) {
            Button {
                model.undo()
            } label: {
                Label { Text("取り消し") } icon: { IconImage(.actionUndo, size: 20) }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!model.canUndo)
            .help("取り消し（⌘Z）")
            Button {
                model.copy()
            } label: {
                Label { Text("コピー") } icon: { IconImage(.actionCopy, size: 20) }
            }
            .keyboardShortcut("c", modifiers: .command)
            .help("描き込んだ画像をコピーする（⌘C）")
            Button {
                model.export()
            } label: {
                Label { Text("保存") } icon: { IconImage(.actionSave, size: 20) }
            }
            .keyboardShortcut("s", modifiers: .command)
            .help("描き込んだ画像をファイルに保存する（⌘S）")
        }
        // Icons only, with their names as help: the capture button in the
        // middle needs the room.
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle())
        .lineLimit(1)
        .fixedSize()
        .background {
            // Keys without a button to see: ⌫ for the picked mark.
            Button("") { model.deleteSelected() }
                .keyboardShortcut(letterKey(.delete))
                .disabled(!model.hasSelection)
                .opacity(0)
                .accessibilityHidden(true)
            // ⌘A picks all the marks; while a text is typed, it is the text's.
            Button("") { model.selectAll() }
                .keyboardShortcut(model.pendingText == nil ? KeyboardShortcut("a", modifiers: .command) : nil)
                .disabled(model.annotations.isEmpty)
                .opacity(0)
                .accessibilityHidden(true)
            // ↩ cuts the image while a range is chosen.
            Button("") { model.applyCrop() }
                .keyboardShortcut(model.tool == .crop ? KeyboardShortcut(.return, modifiers: []) : nil)
                .opacity(0)
                .accessibilityHidden(true)
            Button("") { model.cancelCrop() }
                .keyboardShortcut(
                    model.tool == .crop && model.palette == nil ? KeyboardShortcut(.escape, modifiers: []) : nil)
                .opacity(0)
                .accessibilityHidden(true)
            Button("") { model.commitText() }
                .keyboardShortcut(model.pendingText != nil ? KeyboardShortcut(.return, modifiers: .command) : nil)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// A key without modifiers, taken away while a text is typed: the
    /// letters go to the text then.
    private func letterKey(_ key: KeyEquivalent) -> KeyboardShortcut? {
        model.pendingText == nil ? KeyboardShortcut(key, modifiers: []) : nil
    }

    /// The image, fitted to the window, or at the chosen zoom: scrolled
    /// when it is larger than the window.
    private var canvas: some View {
        GeometryReader { geo in
            let size = model.size
            let fit = min(geo.size.width / size.width, geo.size.height / size.height, 1)
            let scale = model.zoom.map { CGFloat($0) } ?? fit
            let area = CGSize(
                width: max(geo.size.width, size.width * scale), height: max(geo.size.height, size.height * scale))
            Group {
                if area == geo.size {
                    canvasContent(area: area, scale: scale)
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        canvasContent(area: area, scale: scale)
                            .frame(width: area.width, height: area.height)
                    }
                }
            }
            .onAppear { model.fitScale = Double(fit) }
            .onChange(of: fit) { model.fitScale = Double(fit) }
        }
    }

    private func canvasContent(area: CGSize, scale: CGFloat) -> some View {
        Group {
            let size = model.size
            let shown = CGSize(width: size.width * scale, height: size.height * scale)
            let origin = CGPoint(
                x: (area.width - shown.width) / 2, y: (area.height - shown.height) / 2)
            let toImage = { (p: CGPoint) -> CGPoint in
                CGPoint(
                    x: min(max((p.x - origin.x) / scale, 0), size.width),
                    y: min(max((p.y - origin.y) / scale, 0), size.height))
            }
            let toView = { (r: CGRect) -> CGRect in
                CGRect(
                    x: origin.x + r.minX * scale, y: origin.y + r.minY * scale,
                    width: r.width * scale, height: r.height * scale)
            }

            ZStack(alignment: .topLeading) {
                Image(nsImage: model.rendered)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: shown.width, height: shown.height)
                    .offset(x: origin.x, y: origin.y)
                    .shadow(radius: 4)

                // The chosen range: the rest dimmed, its frame and corners.
                if let range = model.cropRange {
                    Path { path in
                        path.addRect(CGRect(origin: origin, size: shown))
                        path.addRect(toView(range))
                    }
                    .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                    MarkerFrame(rect: toView(range))
                    ForEach(Array((model.cropCorners + model.cropEdges).enumerated()), id: \.offset) { _, c in
                        MarkerHandle(at: toView(CGRect(origin: c, size: .zero)).origin)
                    }
                    RangeSize(range: range, frame: toView(range))
                }
                // The size while a new range is dragged.
                if model.tool == .crop, let draft = model.draft {
                    let range = CGRect(
                        x: min(draft.start.x, draft.end.x), y: min(draft.start.y, draft.end.y),
                        width: abs(draft.end.x - draft.start.x), height: abs(draft.end.y - draft.start.y))
                    RangeSize(range: range, frame: toView(range))
                }

                if let draft = model.draft, model.tool != .select {
                    draftShape(draft, toView: toView, scale: scale)
                }

                if !model.penPoints.isEmpty {
                    let highlights = model.tool == .highlighter
                    let c = highlights ? model.highlightColor : model.color
                    let lw =
                        highlights
                        ? AnnotationRenderer.highlightWidth(for: model.basis, weight: model.highlightWeight)
                        : AnnotationRenderer.lineWidth(for: model.basis, weight: model.weight)
                    let line = Path(
                        AnnotationRenderer.smoothPath(
                            model.penPoints.map { toView(CGRect(origin: $0, size: .zero)).origin }))
                    let ink = Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
                    let style = StrokeStyle(lineWidth: max(lw * scale, 1.5), lineCap: .round, lineJoin: .round)
                    if highlights {
                        // Multiplied on a light ground, screened on a dark one,
                        // as it will be put on the image.
                        let t = Double(model.penMultiply)
                        line.stroke(ink, style: style)
                            .opacity(t * AnnotationRenderer.highlightAlpha)
                            .blendMode(.multiply)
                            .allowsHitTesting(false)
                        line.stroke(ink, style: style)
                            .opacity((1 - t) * AnnotationRenderer.highlightScreenAlpha)
                            .blendMode(.screen)
                            .allowsHitTesting(false)
                    } else {
                        line.stroke(ink, style: style).allowsHitTesting(false)
                    }
                }

                // The marks picked together: a frame around each.
                ForEach(Array(model.groupBounds.enumerated()), id: \.offset) { _, b in
                    MarkerFrame(rect: toView(b).insetBy(dx: -4, dy: -4))
                }
                // The box being drawn with the select tool.
                if let band = model.band {
                    BandFrame(rect: toView(band))
                }

                // The picked mark: its handles, or a frame for a text.
                if model.showsSelectedFrame, let bounds = model.selectedBounds {
                    MarkerFrame(rect: toView(bounds).insetBy(dx: -5, dy: -5))
                }
                ForEach(Array(model.selectedHandles.enumerated()), id: \.offset) { i, h in
                    MarkerHandle(
                        at: toView(CGRect(origin: h, size: .zero)).origin,
                        tail: i == model.selectedTailHandle)
                }

                // The text being typed is drawn on the image as it will be;
                // this takes the keys, with its own letters hidden on top of
                // the drawn ones, so that only its caret shows.
                if let point = model.pendingText {
                    // A stamp's text begins after its mark, inside its body.
                    let typed = model.pendingStamp.map { st -> Stamp in
                        var st = st
                        st.text = model.pendingString
                        return st
                    }
                    let origin = typed.map { AnnotationRenderer.stampTextOrigin($0, size: model.basis) } ?? point
                    let p = toView(CGRect(origin: origin, size: .zero)).origin
                    let font = AnnotationRenderer.font(
                        for: model.basis, scale: typed?.scale ?? model.textScale)
                    InlineTextInput(
                        model: model,
                        font: CTFontCreateCopyWithAttributes(
                            font, CTFontGetSize(font) * scale, nil, nil) as NSFont,
                        caret: NSColor(
                            srgbRed: model.color.red, green: model.color.green,
                            blue: model.color.blue, alpha: 1)
                    )
                    .frame(width: max(area.width - p.x, 40), height: area.height - p.y, alignment: .topLeading)
                    .offset(x: p.x, y: p.y)
                    // A new input for each text, with that text in it.
                    .id("\(point.x),\(point.y)")

                    // The caret, drawn here at the end of the drawn text: the
                    // input's own does not show over its clear letters.
                    let caret = toView(
                        typed.map {
                            AnnotationRenderer.stampCaret($0, at: model.pendingCaret, size: model.basis)
                        }
                            ?? AnnotationRenderer.caret(
                                in: model.pendingString, at: model.pendingCaret, origin: point,
                                size: model.basis, scale: model.textScale))
                    // On a stamp the caret is white, as its letters are.
                    let caretColor =
                        typed != nil
                        ? Color.white
                        : Color(.sRGB, red: model.color.red, green: model.color.green, blue: model.color.blue)
                    let width = max(caret.width, 5)
                    // In the color of the text, with a white edge and a
                    // shadow to show on any image; it blinks slowly.
                    TimelineView(.periodic(from: .now, by: 0.55)) { timeline in
                        let on = Int(timeline.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
                        RoundedRectangle(cornerRadius: width / 2)
                            .fill(caretColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: width / 2).strokeBorder(
                                    typed != nil ? Color.black.opacity(0.35) : Color.white, lineWidth: 1))
                            .frame(width: width, height: caret.height + 4)
                            .shadow(color: .black.opacity(0.45), radius: 1.5)
                            .opacity(on ? 1 : 0.25)
                    }
                    .offset(x: caret.minX - width / 2, y: caret.minY - 2)
                    .allowsHitTesting(false)
                }
            }
            // The whole canvas takes the pointer: the image is centered in it,
            // and a cropped one leaves room around it.
            .frame(width: area.width, height: area.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .pointerStyle(canvasPointer(scale: scale))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if model.pendingText != nil {
                            // A click away from a stamp being typed ends it and
                            // goes to the select tool, the click with it (to
                            // pick another mark, or none), instead of putting
                            // one more stamp.
                            let onStamp = model.pendingStamp != nil
                            model.commitText()
                            if onStamp { model.tool = .select }
                        }
                        if model.tool == .select {
                            model.drag(
                                from: toImage(value.startLocation), to: toImage(value.location),
                                tolerance: 6 / scale)
                            return
                        }
                        // The handles of the mark just drawn, with its tool.
                        if [.arrow, .mosaic].contains(model.tool) || model.tool.isShape,
                            model.dragHandle(
                                from: toImage(value.startLocation), to: toImage(value.location),
                                tolerance: 6 / scale)
                        {
                            return
                        }
                        if model.tool == .pen || model.tool == .highlighter {
                            model.pen(at: toImage(value.location), spacing: 2 / scale)
                            return
                        }
                        if model.tool == .crop {
                            model.cropDrag(
                                from: toImage(value.startLocation), to: toImage(value.location),
                                tolerance: 6 / scale)
                            return
                        }
                        model.draft = (toImage(value.startLocation), toImage(value.location))
                    }
                    .onEnded { value in
                        model.finishDrag(from: toImage(value.startLocation), to: toImage(value.location))
                    }
            )
        }
    }

    /// The pointer over the canvas tells what the tool will do:
    /// the arrow to choose and move, the I-beam for text, a circle of the
    /// line's size for the pens, and a crosshair to draw a shape, a stamp,
    /// a mosaic or the crop.
    private func canvasPointer(scale: CGFloat) -> PointerStyle {
        if model.pendingText != nil { return .horizontalText }
        switch model.tool {
        case .select: return .default
        case .text: return .horizontalText
        case .pen, .highlighter:
            let highlights = model.tool == .highlighter
            let width =
                highlights
                ? AnnotationRenderer.highlightWidth(for: model.basis, weight: model.highlightWeight)
                : AnnotationRenderer.lineWidth(for: model.basis, weight: model.weight)
            return .image(Image(nsImage: Self.penPointer(diameter: width * scale)), hotSpot: .center)
        default: return .rectSelection
        }
    }

    /// A ring as wide as the line, white with a dark edge to show on any
    /// image; never smaller than can be seen, nor larger than a pointer.
    static func penPointer(diameter: CGFloat) -> NSImage {
        let d = min(max(diameter, 6), 48)
        let side = d + 4
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let ring = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: d, height: d))
            ring.lineWidth = 3
            NSColor.black.withAlphaComponent(0.6).setStroke()
            ring.stroke()
            ring.lineWidth = 1.5
            NSColor.white.setStroke()
            ring.stroke()
            return true
        }
    }

    @ViewBuilder
    private func draftShape(
        _ draft: (start: CGPoint, end: CGPoint), toView: (CGRect) -> CGRect, scale: CGFloat
    ) -> some View {
        let rect = toView(
            CGRect(
                x: min(draft.start.x, draft.end.x), y: min(draft.start.y, draft.end.y),
                width: abs(draft.end.x - draft.start.x), height: abs(draft.end.y - draft.start.y)))
        let c = model.color
        let color = Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
        let lw = AnnotationRenderer.lineWidth(for: model.basis, weight: model.weight) * scale
        switch model.tool {
        case .arrow:
            // The shape in the pixels of the image, put onto the view.
            let origin = toView(.zero).origin
            let shape = Path(
                AnnotationRenderer.arrowPath(from: draft.start, to: draft.end, size: model.basis)
            ).applying(
                CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale))
            ZStack {
                // The white edge, as wide as in the result: the arrow has no weight.
                shape.stroke(
                    Color.white,
                    style: StrokeStyle(
                        lineWidth: max(AnnotationRenderer.lineWidth(for: model.basis) * scale, 3),
                        lineJoin: .round))
                shape.fill(color)
            }
        case .rectangle:
            Rectangle()
                .strokeBorder(color, lineWidth: max(lw, 2))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        case .roundedRectangle:
            RoundedRectangle(
                cornerRadius: AnnotationRenderer.roundedCornerRadius(
                    rect.insetBy(dx: lw / 2, dy: lw / 2), lineWidth: max(lw, 2)))
                .strokeBorder(color, lineWidth: max(lw, 2))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        case .ellipse:
            Ellipse()
                .strokeBorder(color, lineWidth: max(lw, 2))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        case .line:
            let a = toView(CGRect(origin: draft.start, size: .zero)).origin
            let b = toView(CGRect(origin: draft.end, size: .zero)).origin
            Path { p in
                p.move(to: a)
                p.addLine(to: b)
            }
            .stroke(color, style: StrokeStyle(lineWidth: max(lw, 2), lineCap: .round))
        case .mosaic, .crop:
            Rectangle()
                .fill(Color.white.opacity(0.15))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
            MarkerFrame(rect: rect)
        case .stamp:
            // Dragging puts a stamp: its tail from where the drag began, its
            // body where it is now.
            let st = model.newStamp(from: draft.start, to: draft.end, dragged: true)
            let origin = toView(.zero).origin
            let shape = Path(AnnotationRenderer.stampPath(st, size: model.basis)).applying(
                CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale))
            let c = model.stampKind.color
            ZStack {
                shape.stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                shape.fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
            }
            .opacity(0.85)
        case .text, .select, .pen, .highlighter:
            EmptyView()
        }
    }
}

/// Takes the keys for a text being typed on the image. Its letters and its
/// caret are clear: the model draws the text on the image, at the same place
/// and size, and the annotator draws the caret where the input has it; only
/// the input method's own windows show. ↩ makes a new line; esc or ⌘↩ ends the text.
private struct InlineTextInput: NSViewRepresentable {
    let model: AnnotatorModel
    let font: NSFont
    let caret: NSColor

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView()
        view.isRichText = false
        view.drawsBackground = false
        view.allowsUndo = true
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isHorizontallyResizable = true
        view.string = model.pendingString
        view.setSelectedRange(NSRange(location: (model.pendingString as NSString).length, length: 0))
        view.delegate = context.coordinator
        view.textStorage?.delegate = context.coordinator
        style(view)
        // Focused once it is in the window: before, the keys go nowhere.
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        style(view)
    }

    private func style(_ view: NSTextView) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.clear,
        ]
        view.typingAttributes = attributes
        if let storage = view.textStorage, storage.length > 0 {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
        // The text being converted keeps its underline, in the caret's color.
        view.markedTextAttributes = [
            .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: caret,
        ]
        // The caret is drawn by the annotator, at the end of the drawn text.
        view.insertionPointColor = .clear
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        let model: AnnotatorModel
        init(model: AnnotatorModel) { self.model = model }

        // Every change, the text being converted included, is drawn at once.
        nonisolated func textStorage(
            _ storage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
            range: NSRange, changeInLength delta: Int
        ) {
            guard editedMask.contains(.editedCharacters) else { return }
            let string = storage.string
            MainActor.assumeIsolated {
                // After the edit: setting it redraws the view, which must not
                // change the text storage while it is being edited.
                let model = self.model
                Task { @MainActor in model.pendingString = string }
            }
        }

        // The caret is drawn where the input has it: after typing, a move
        // with the arrow keys, or a click into the text.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let range = view.selectedRange()
            let model = self.model
            // After the change, as for the text.
            Task { @MainActor in model.pendingCaret = range.location + range.length }
        }

        nonisolated func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            MainActor.assumeIsolated {
                switch selector {
                case #selector(NSResponder.insertNewline(_:)) where model.pendingStamp != nil:
                    // The text of a stamp is one line: ↩ ends it.
                    model.commitText()
                    return true
                case #selector(NSResponder.cancelOperation(_:)):
                    // esc ends the text, as a click elsewhere does; ↩ is a
                    // new line.
                    model.commitText()
                    return true
                default:
                    return false
                }
            }
        }
    }
}

/// The frame of a range: the picked mark, the crop, the range being
/// dragged. A dark dashed line on a wide white one, so that it shows on
/// light and dark images alike, in view coordinates.
private struct MarkerFrame: View {
    let rect: CGRect

    var body: some View {
        let path = Path(rect)
        ZStack {
            path.stroke(Color.white, lineWidth: 3.5)
            path.stroke(
                Color.black.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        .shadow(color: .black.opacity(0.25), radius: 1)
        .allowsHitTesting(false)
    }
}

/// The box drawn with the select tool: a fill of the accent and a line of
/// the accent on white, to be seen on any image.
private struct BandFrame: View {
    let rect: CGRect

    var body: some View {
        let path = Path(rect)
        ZStack {
            path.fill(Theme.accent.opacity(0.22))
            path.stroke(Color.white, lineWidth: 3.5)
            path.stroke(Theme.accent, lineWidth: 1.5)
        }
        .shadow(color: .black.opacity(0.25), radius: 1)
        .allowsHitTesting(false)
    }
}

/// The size of a range in the pixels of the image, as 600 × 400, at the
/// upper right of its frame (in view coordinates): above it, or inside when
/// there is no room above.
private struct RangeSize: View {
    let range: CGRect
    let frame: CGRect

    var body: some View {
        let text = "\(Int(range.width.rounded())) × \(Int(range.height.rounded()))"
        let height: CGFloat = 20
        let above = frame.minY >= height + 12
        Text(text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(height: height)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .fixedSize()
            // Its right end at the right of the frame, clear of the corner's
            // handle. Placed in a span from the left edge, so that it moves
            // nothing else on the canvas.
            .frame(width: max(frame.maxX - 12, 0), alignment: .trailing)
            .offset(y: above ? frame.minY - height - 12 : frame.minY + 12)
            .allowsHitTesting(false)
    }
}

/// A handle of the picked mark: white with a dark ring, large enough to
/// see and to hold, at a point in view coordinates.
private struct MarkerHandle: View {
    let at: CGPoint
    /// The handle of the tail of a stamp: filled, to tell it from the corners.
    var tail = false

    var body: some View {
        Circle()
            .fill(tail ? Layout.accent : Color.white)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.8), lineWidth: 2))
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.35), radius: 1.5)
            .position(at)
            .allowsHitTesting(false)
    }
}
