import AppKit
import CroquisCore

/// The windows on the screen now, front to back, those that count for a
/// name: on the screen, not the desktop's, not quite transparent, not the
/// Dock's. croquis's own count
/// like any other (a picture of the list is named "croquis"), except for the
/// timer, which leaves them out of its picture. The titles of other apps'
/// windows need the Screen Recording permission, which taking pictures
/// needs anyway.
@MainActor
enum ScreenWindows {
    /// `leaving` out the windows of another process too, such as those
    /// screencapture puts over the screen.
    static func current(leaving other: pid_t? = nil) -> [ScreenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { info in
            guard let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0,
                let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != other,
                let dict = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dict)
            else { return nil }
            // The Dock; and screencaptureui, which draws the
            // choosing of screencapture and the light over a window taken.
            let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            if bundle == "com.apple.dock" || bundle == "com.apple.screencaptureui" { return nil }
            // Only the windows of apps give names; the menu bar, its items
            // and other panels of the system still hide what is behind.
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let name = layer == 0 ? info[kCGWindowName as String] as? String ?? "" : ""
            return ScreenWindow(name: name, bounds: bounds)
        }
    }

    /// The name of the window taken whole in the picture at `url`, clicked
    /// at `point` (AppKit's coordinates).
    static func windowTitle(picture url: URL, at point: NSPoint?, windows: [ScreenWindow]) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let scales = Array(Set(NSScreen.screens.map(\.backingScaleFactor) + [1]))
        let at = point.map { TimedCapture.displayRect(NSRect(origin: $0, size: .zero)).origin }
        return CaptureTitle.window(
            sized: CGSize(width: w, height: h), scales: scales, at: at, windows: windows)
    }

    /// The name for a part of the screen, in AppKit's coordinates.
    static func title(of rect: NSRect, windows: [ScreenWindow]? = nil) -> String? {
        CaptureTitle.make(windows: windows ?? current(), in: TimedCapture.displayRect(rect))
    }
}
