import AppKit
import CroquisCore
import ScreenCaptureKit

/// Takes one window (ウインドウを撮る): the screens are
/// dimmed, the window under the pointer is outlined, and a click takes it
/// alone, even where other windows cover it (ScreenCaptureKit), without its
/// shadow. Its name is the window's title, or its app's when it has none.
@MainActor
final class WindowCapture {
    /// A window that can be taken: in the coordinates of the displays
    /// (origin at the top left of the main screen), front to back.
    struct Candidate {
        let id: CGWindowID
        let name: String
        let bounds: CGRect
    }

    private var pickers: [PickerWindow] = []
    /// esc for any window of croquis while choosing: when it is started from
    /// a menu, the window that had the keys takes them back.
    private var escape: Any?
    private let candidates: [Candidate]
    private let done: (CGImage?, String?) -> Void
    /// The window under the pointer, outlined on every screen.
    private(set) var hovered: Candidate? {
        didSet {
            guard hovered?.id != oldValue?.id else { return }
            for p in pickers { p.contentView?.needsDisplay = true }
        }
    }
    /// Kept alive while it runs.
    private static var running: WindowCapture?

    static func start(_ done: @escaping (CGImage?, String?) -> Void) {
        guard running == nil else { return }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            done(nil, nil)
            return
        }
        let capture = WindowCapture(candidates: Self.windows(), done: done)
        running = capture
        capture.pick()
    }

    private init(candidates: [Candidate], done: @escaping (CGImage?, String?) -> Void) {
        self.candidates = candidates
        self.done = done
    }

    /// The windows of apps on the screen now, as for a name
    /// (`ScreenWindows`), with their ids. Read before the dimming is shown,
    /// so that it is not among them; croquis's own windows can be taken.
    private static func windows() -> [Candidate] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0,
                let id = info[kCGWindowNumber as String] as? CGWindowID,
                let dict = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dict),
                bounds.width >= 20, bounds.height >= 20
            else { return nil }
            let pid = info[kCGWindowOwnerPID as String] as? pid_t ?? 0
            let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            if bundle == "com.apple.dock" || bundle == "com.apple.screencaptureui" { return nil }
            let title = info[kCGWindowName as String] as? String ?? ""
            let app = info[kCGWindowOwnerName as String] as? String ?? ""
            return Candidate(id: id, name: title.isEmpty ? app : title, bounds: bounds)
        }
    }

    // MARK: Choosing

    private func pick() {
        pickers = NSScreen.screens.map { screen in
            let w = PickerWindow(screen: screen, capture: self)
            w.orderFrontRegardless()
            return w
        }
        // Not activated: macOS may refuse to bring croquis to the front over
        // the app in use, and would go to a desktop with a window of croquis.
        // A panel that does not activate takes the keys (esc) all the same.
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { WindowCapture.running?.cancel() }
            return nil
        }
        let mouse = NSEvent.mouseLocation
        (pickers.first { $0.frame.contains(mouse) } ?? pickers.first)?.makeKey()
        hover(at: mouse)
    }

    /// `point` in AppKit's coordinates.
    func hover(at point: NSPoint) {
        let p = TimedCapture.displayRect(NSRect(origin: point, size: .zero)).origin
        hovered = candidates.first { $0.bounds.contains(p) }
    }

    /// A click on a window takes it; one where there is none (the desktop)
    /// lets go, as esc does.
    func click() {
        guard let chosen = hovered else { return cancel() }
        close()
        Task { @MainActor in
            let image = await Self.take(chosen.id)
            if image != nil { Capture.playShutter() }
            finish(image, title: image == nil ? nil : CaptureTitle.tidy(chosen.name))
        }
    }

    func cancel() {
        close()
        finish(nil, title: nil)
    }

    private func close() {
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        for p in pickers { p.orderOut(nil) }
        pickers = []
    }

    private func finish(_ image: CGImage?, title: String?) {
        Self.running = nil
        done(image, title)
    }

    // MARK: Taking

    /// The window alone, at the pixels of its screen, without its shadow.
    private static func take(_ id: CGWindowID) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
            let window = content.windows.first(where: { $0.windowID == id })
        else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.captureResolution = .best
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    // MARK: Drawing

    /// The window under the pointer, in the coordinates of a picker on
    /// `screen` (AppKit's, from the screen's corner).
    func hoveredRect(on screen: NSRect) -> (NSRect, String)? {
        guard let h = hovered else { return nil }
        let main = NSScreen.screens.first?.frame.height ?? 0
        let r = NSRect(
            x: h.bounds.minX - screen.minX, y: main - h.bounds.maxY - screen.minY,
            width: h.bounds.width, height: h.bounds.height)
        return (r, h.name)
    }
}

/// A dim sheet over a screen: the window under the pointer shows through,
/// outlined; a click takes it, esc cancels.
private final class PickerWindow: NSPanel {
    weak var capture: WindowCapture?

    init(screen: NSScreen, capture: WindowCapture) {
        self.capture = capture
        super.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        becomesKeyOnlyIfNeeded = false
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentView = PickerView(frame: NSRect(origin: .zero, size: screen.frame.size), capture: capture)
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { capture?.cancel() } else { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { capture?.cancel() }
}

private final class PickerView: NSView {
    weak var capture: WindowCapture?

    init(frame: NSRect, capture: WindowCapture) {
        self.capture = capture
        super.init(frame: frame)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseMoved(with event: NSEvent) {
        if window?.isKeyWindow == false { window?.makeKey() }
        capture?.hover(at: NSEvent.mouseLocation)
    }

    override func mouseDown(with event: NSEvent) {
        capture?.hover(at: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        capture?.click()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()
        guard let screen = window?.frame, let (r, name) = capture?.hoveredRect(on: screen) else {
            drawHint()
            return
        }
        NSColor.clear.setFill()
        r.fill(using: .copy)
        Theme.Palette.accentSoft.setFill()
        r.fill()
        Theme.Palette.accent.setStroke()
        let path = NSBezierPath(rect: r.insetBy(dx: 1.5, dy: 1.5))
        path.lineWidth = 3
        path.stroke()
        // The name it will get, over its top edge.
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let label = name as NSString
        let size = label.size(withAttributes: attrs)
        let at = NSPoint(x: r.midX - size.width / 2, y: min(r.maxY - size.height - 10, bounds.maxY - size.height - 30))
        let pill = NSRect(x: at.x - 10, y: at.y - 4, width: size.width + 20, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        label.draw(at: at, withAttributes: attrs)
    }

    private func drawHint() {
        let hint = "撮るウインドウをクリック（esc か、ウインドウのないところのクリックでやめる）" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = hint.size(withAttributes: attrs)
        hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}
