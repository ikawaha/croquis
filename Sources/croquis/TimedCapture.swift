import AppKit
import ScreenCaptureKit

/// A capture with a timer: the user chooses a part of the
/// screen, a countdown is shown on it (and lets the clicks through, to open
/// a menu meanwhile), and at zero the part is taken. `screencapture -T`
/// does the same without telling when the choice is done, so the countdown
/// could not be shown.
@MainActor
final class TimedCapture {
    private var selectors: [SelectionWindow] = []
    private var countdown: CountdownWindow?
    private var countTask: Task<Void, Never>?
    private let seconds: Int
    private let done: (CGImage?, String?) -> Void
    /// Kept alive while it runs.
    private static var running: TimedCapture?

    static func start(seconds: Int, _ done: @escaping (CGImage?, String?) -> Void) {
        guard running == nil else { return }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            done(nil, nil)
            return
        }
        let capture = TimedCapture(seconds: seconds, done: done)
        running = capture
        capture.select()
    }

    private init(seconds: Int, done: @escaping (CGImage?, String?) -> Void) {
        self.seconds = seconds
        self.done = done
    }

    // MARK: Choosing the part

    private func select() {
        NSApp.activate()
        selectors = NSScreen.screens.map { screen in
            let w = SelectionWindow(screen: screen)
            w.onChosen = { [weak self] rect in self?.chosen(rect) }
            w.onCancel = { [weak self] in self?.finish(nil) }
            w.orderFrontRegardless()
            return w
        }
        let mouse = NSEvent.mouseLocation
        (selectors.first { $0.frame.contains(mouse) } ?? selectors.first)?.makeKey()
        NSCursor.crosshair.push()
    }

    private func closeSelectors() {
        NSCursor.pop()
        for w in selectors { w.orderOut(nil) }
        selectors = []
    }

    /// `rect` is in the coordinates of AppKit (origin at the bottom left of
    /// the main screen).
    private func chosen(_ rect: NSRect) {
        closeSelectors()
        // Back to the app the user worked in, to open its menus. croquis's
        // windows stay where they are (they are left out of the picture):
        // hiding them made them go and come back.
        NSApp.deactivate()
        let window = CountdownWindow(rect: rect)
        countdown = window
        countTask = Task { @MainActor in
            for left in stride(from: seconds, to: 0, by: -1) {
                window.show(left)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            take(rect)
        }
    }

    // MARK: Taking it

    private func take(_ rect: NSRect) {
        countdown?.orderOut(nil)
        countdown = nil
        Task { @MainActor in
            // Let the countdown leave the screen before the picture.
            try? await Task.sleep(for: .milliseconds(150))
            // croquis's own windows are left out of the picture and its name.
            let own = ProcessInfo.processInfo.processIdentifier
            let title = ScreenWindows.title(of: rect, windows: ScreenWindows.current(leaving: own))
            let image = await Self.image(of: rect, leaving: own)
            Capture.playShutter()
            finish(image, title: title)
        }
    }

    /// The part `rect` (AppKit's coordinates) of the display it is mostly
    /// on, at the pixels of that display, without the windows of `pid`.
    private static func image(of rect: NSRect, leaving pid: pid_t) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }
        let wanted = displayRect(rect)
        let center = CGPoint(x: wanted.midX, y: wanted.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(center) })
            ?? content.displays.max(by: { $0.frame.intersection(wanted).area < $1.frame.intersection(wanted).area })
        else { return nil }
        let part = wanted.intersection(display.frame)
        guard !part.isNull, part.width >= 1, part.height >= 1 else { return nil }
        let own = content.applications.filter { $0.processID == pid }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.sourceRect = part.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        config.width = Int((part.width * scale).rounded())
        config.height = Int((part.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// From AppKit's coordinates to those of the displays (origin at the
    /// top left of the main screen).
    static func displayRect(_ rect: NSRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func finish(_ image: CGImage?, title: String? = nil) {
        countTask?.cancel()
        closeSelectors()
        countdown?.orderOut(nil)
        Self.running = nil
        done(image, title)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// A dim sheet over a screen, to drag the part to take on; esc cancels.
private final class SelectionWindow: NSWindow {
    var onChosen: (NSRect) -> Void = { _ in }
    var onCancel: () -> Void = {}

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onChosen = { [weak self] local in
            guard let self else { return }
            self.onChosen(NSRect(origin: self.convertPoint(toScreen: local.origin), size: local.size))
        }
        contentView = view
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel() } else { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }
}

private final class SelectionView: NSView {
    var onChosen: (NSRect) -> Void = { _ in }
    private var start: NSPoint?
    private var current: NSPoint?

    private var rect: NSRect? {
        guard let start, let current else { return nil }
        return NSRect(
            x: min(start.x, current.x), y: min(start.y, current.y),
            width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        defer {
            start = nil
            current = nil
            needsDisplay = true
        }
        // A click, not a drag: nothing chosen yet.
        guard let r = rect, r.width >= 4, r.height >= 4 else { return }
        onChosen(r)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()
        if let r = rect {
            NSColor.clear.setFill()
            r.fill(using: .copy)
            NSColor.white.setStroke()
            let path = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
            path.lineWidth = 1
            path.stroke()
            let label = "\(Int(r.width)) × \(Int(r.height))" as NSString
            label.draw(
                at: NSPoint(x: r.maxX + 6, y: r.minY - 18),
                withAttributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: NSColor.white,
                ])
        } else {
            let hint = "撮る範囲をドラッグ（esc でやめる）。選択後、カウントダウンして撮ります" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white,
            ]
            let size = hint.size(withAttributes: attrs)
            hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
        }
    }
}

/// The outline of the chosen part and the seconds left, in its middle. It
/// lets the clicks through, so that a menu can be opened under it.
private final class CountdownWindow: NSPanel {
    private let view: CountdownView

    init(rect: NSRect) {
        view = CountdownView(frame: NSRect(origin: .zero, size: rect.size))
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = view
    }

    func show(_ seconds: Int) {
        view.seconds = seconds
        view.needsDisplay = true
        orderFrontRegardless()
    }
}

private final class CountdownView: NSView {
    var seconds = 0

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor(red: 0.04, green: 0.61, blue: 0.96, alpha: 1)
        accent.setStroke()
        let outline = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        outline.lineWidth = 2
        outline.setLineDash([6, 4], count: 2, phase: 0)
        outline.stroke()

        let side = min(96, min(bounds.width, bounds.height) * 0.8)
        let circle = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let text = "\(seconds)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: side * 0.55, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}
