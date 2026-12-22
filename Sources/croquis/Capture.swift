import AppKit
import OSLog
import ScreenCaptureKit

/// Screenshots, taken by macOS's own `screencapture`. It needs the Screen
/// Recording permission of croquis: without it, only the desktop is taken.
@MainActor
enum Capture {
    private static var choosing = false
    private static let log = Logger(subsystem: "com.github.ikawaha.croquis", category: "capture")

    /// The sound of macOS's own screenshots. It is not in
    /// /System/Library/Sounds, so NSSound(named:) does not find it.
    private static let shutter = NSSound(
        contentsOf: URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"),
        byReference: true)

    static func playShutter() {
        shutter?.stop()
        shutter?.play()
    }

    /// Where the mouse went down and up while `screencapture` ran: the part
    /// chosen, or the point clicked to take a window, to name the picture.
    private static var pressed: NSPoint?
    private static var released: NSPoint?
    private static var wasDown = false
    private static var monitor: Timer?

    /// Lets the user choose a part of the screen (␣ for a window, esc to
    /// cancel) and gives the PNG file, or nil when cancelled, and a name
    /// from the windows in it. The timer is `TimedCapture`, which shows the
    /// countdown.
    static func area(_ done: @escaping @MainActor (URL?, String?) -> Void) {
        // A key pressed again while choosing does not start a second one.
        guard !choosing else { return }
        if !CGPreflightScreenCaptureAccess() {
            // Asks once, and adds croquis to the list in System Settings.
            CGRequestScreenCaptureAccess()
        }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("croquis-capture-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i: choose a part, -o: no shadow around a window.
        process.arguments = ["-i", "-o", file.path]
        startWatchingTheMouse()
        process.terminationHandler = { process in
            let pid = process.processIdentifier
            Task { @MainActor in
                choosing = false
                let caught = pressed != nil
                let rect = stopWatchingTheMouse()
                let taken = FileManager.default.fileExists(atPath: file.path)
                // The windows as they are when the picture was taken, not
                // when the choosing began: the user may have gone to another
                // desktop meanwhile. screencapture's own are left out.
                let windows = taken ? ScreenWindows.current(leaving: pid) : []
                var title: String?
                if let rect, rect.width >= 1 || rect.height >= 1 {
                    title = ScreenWindows.title(of: rect, windows: windows)
                } else if taken {
                    // A click: a window taken whole, found by its size.
                    title = ScreenWindows.windowTitle(picture: file, at: rect?.origin, windows: windows)
                }
                // To tell why a picture got no name: not kept unless asked
                // for (log stream --level debug), and without the titles.
                log.debug(
                    "area \(rect.map { NSStringFromRect($0) } ?? "-", privacy: .public) pressed \(caught, privacy: .public) windows \(windows.count, privacy: .public) named \(title != nil, privacy: .public)")
                done(taken ? file : nil, title)
            }
        }
        do {
            try process.run()
            choosing = true
        } catch {
            NSLog("croquis: screencapture: \(error)")
            _ = stopWatchingTheMouse()
            done(nil, nil)
        }
    }

    /// The mouse is watched by looking at its button and place many times a
    /// second: a global monitor gets no events while screencapture holds
    /// the mouse (seen on macOS 27), and this needs no permission.
    private static func startWatchingTheMouse() {
        pressed = nil
        released = nil
        wasDown = NSEvent.pressedMouseButtons & 1 != 0
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
            let down = NSEvent.pressedMouseButtons & 1 != 0
            let at = NSEvent.mouseLocation
            MainActor.assumeIsolated {
                if down, !wasDown {
                    pressed = at
                    released = nil
                } else if !down, wasDown {
                    released = at
                }
                wasDown = down
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        monitor = timer
    }

    /// The part chosen, in AppKit's coordinates: of no size for a click.
    /// When the press was missed, the place of the pointer at the end, as
    /// for a window taken whole.
    private static func stopWatchingTheMouse() -> NSRect? {
        monitor?.invalidate()
        monitor = nil
        let a = pressed ?? NSEvent.mouseLocation
        let b = released ?? a
        return NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// Takes the whole screen the pointer is on, with the Grab sound, or
    /// gives nil without the permission, and a name from its windows.
    static func fullScreen(_ done: @escaping @MainActor (CGImage?, String?) -> Void) {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            done(nil, nil)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            done(nil, nil)
            return
        }
        let rect = TimedCapture.displayRect(screen.frame)
        let title = ScreenWindows.title(of: screen.frame)
        Task { @MainActor in
            let image = try? await SCScreenshotManager.captureImage(in: rect)
            if image != nil { Capture.playShutter() }
            done(image, title)
        }
    }
}
