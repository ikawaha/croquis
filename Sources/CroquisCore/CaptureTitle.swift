import CoreGraphics
import Foundation

/// A window on the screen when a picture is taken, front to back.
public struct ScreenWindow: Equatable, Sendable {
    /// Its title; empty when it has none, or is not one to name (a menu
    /// bar, a panel of the system).
    public var name: String
    /// In the coordinates of the displays (origin at the top left of the
    /// main screen), as CGWindowListCopyWindowInfo gives them.
    public var bounds: CGRect

    public init(name: String, bounds: CGRect) {
        self.name = name
        self.bounds = bounds
    }
}

/// A name for a picture of the screen from the windows in it:
/// the titles of the windows seen in the part taken, front to back, joined
/// by " と ", up to the window that hides the last of it.
public enum CaptureTitle {
    /// What joins two titles.
    public static let joiner = " と "
    /// The longest name kept.
    public static let maxLength = 255

    /// The name for `rect`, or nil when no window with a title is seen in
    /// it. A rect of no size is a point: a window taken whole is named by
    /// the window under the pointer.
    public static func make(windows: [ScreenWindow], in rect: CGRect) -> String? {
        var rect = rect.standardized
        if rect.width < 1 || rect.height < 1 {
            rect = CGRect(x: rect.midX - 0.5, y: rect.midY - 0.5, width: 1, height: 1)
        }
        // What is not yet hidden by a window in front.
        var seen = [rect]
        var names: [String] = []
        for window in windows {
            guard !seen.isEmpty else { break }
            let bounds = window.bounds.standardized
            // A window wholly behind those in front is not
            // named, and a part it does not touch stays seen.
            guard seen.contains(where: { overlaps($0, bounds) }) else { continue }
            if !window.name.isEmpty { names.append(window.name) }
            seen = seen.flatMap { subtract(bounds, from: $0) }
        }
        return tidy(names.joined(separator: joiner))
    }

    /// The name of a window taken whole (␣ then a click): the front window
    /// with a title whose size, at one of the `scales` of the screens, is
    /// that of the picture, preferring one under `point`. A window taken
    /// whole fills the picture, so its size tells which it was even when
    /// something still covers it when the picture is done.
    public static func window(
        sized pixels: CGSize, scales: [CGFloat], at point: CGPoint?, windows: [ScreenWindow]
    ) -> String? {
        let fits = windows.filter { w in
            !w.name.isEmpty
                && scales.contains { s in
                    abs(w.bounds.width * s - pixels.width) <= 2 && abs(w.bounds.height * s - pixels.height) <= 2
                }
        }
        let under = point.flatMap { p in fits.first { $0.bounds.contains(p) } }
        return (under ?? fits.first).flatMap { tidy($0.name) }
    }

    /// The parts of `r` that `w` does not cover: the
    /// cells of the grid of their edges, inside `r` and outside `w`.
    static func subtract(_ w: CGRect, from r: CGRect) -> [CGRect] {
        guard overlaps(r, w) else { return [r] }
        let xs = [r.minX, r.maxX, w.minX, w.maxX].sorted()
        let ys = [r.minY, r.maxY, w.minY, w.maxY].sorted()
        var cells: [CGRect] = []
        for i in 1..<4 {
            for j in 1..<4 {
                let cell = CGRect(x: xs[i - 1], y: ys[j - 1], width: xs[i] - xs[i - 1], height: ys[j] - ys[j - 1])
                if cell.width > 0, cell.height > 0, overlaps(cell, r), !overlaps(cell, w) {
                    cells.append(cell)
                }
            }
        }
        return cells
    }

    /// Shares some area, not only an edge.
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let i = a.intersection(b)
        return !i.isNull && i.width > 0 && i.height > 0
    }

    /// A name made usable: no line breaks or control characters,
    /// no spaces at the ends, at most 255 characters; nil when nothing is
    /// left.
    public static func tidy(_ s: String) -> String? {
        let drop = CharacterSet.newlines.union(.controlCharacters)
        var t = String(String.UnicodeScalarView(s.unicodeScalars.filter { !drop.contains($0) }))
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > maxLength { t = String(t.prefix(maxLength)) }
        return t.isEmpty ? nil : t
    }
}
