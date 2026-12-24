import AppKit
import CroquisCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var hotKeys: [HotKeyAction: HotKey] = [:]
    private lazy var settings: SettingsWindowController = {
        let c = SettingsWindowController()
        c.model.chooseFolder = { [weak self] in self?.chooseFolder() }
        c.model.revealFolder = { [weak self] in self?.revealFolder() }
        return c
    }()
    /// Started by macOS at login: no window, only the keys.
    private var launchedAtLogin = false
    private var editors: [String: EditorWindowController] = [:]
    private lazy var library = LibraryWindowController(
        store: { Settings.store }, open: { [weak self] doc in self?.open(doc) },
        trashed: { [weak self] ids in
            for id in ids { self?.editors[id]?.discard() }
        })
    private var sweeper: Timer?
    private var statusItem: StatusItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin =
            event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.adoptHanpuSettings()
        NSApp.mainMenu = makeMenu()
        statusItem = StatusItem(target: self)
        registerHotKeys()
        removeExpired()
        // Once an hour is enough for a limit counted in days.
        sweeper = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in self.removeExpired() }
        }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--open"), i + 1 < args.count {
            newDrawing(fromFile: URL(fileURLWithPath: args[i + 1]))
        } else if args.contains("--settings") {
            settings.show()
        } else if !launchedAtLogin {
            library.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { library.show() }
        return true
    }

    /// The folder may have changed while croquis was in the back (removed in
    /// Finder, or synced from another Mac): the list is read again.
    func applicationDidBecomeActive(_ notification: Notification) {
        library.reload()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Images dropped on the icon, or opened with croquis from Finder.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.pathExtension == Drawing.fileExtension, let (doc, _) = try? Settings.store.open(url) {
                open(doc)
            } else {
                newDrawing(fromFile: url)
            }
        }
    }

    private func removeExpired() {
        let removed = Settings.store.removeExpired(keepDays: Settings.keepDays)
        if !removed.isEmpty { library.reload() }
    }

    // MARK: - Making drawings

    @objc func captureArea() {
        Capture.area { [weak self] file, title in self?.captured(file, title: title) }
    }

    @objc func captureWithTimer() {
        TimedCapture.start(seconds: Settings.timerSeconds) { [weak self] image, title in
            guard let image else { return }
            self?.newDrawing(image: image, title: title)
        }
    }

    @objc func captureWindow() {
        WindowCapture.start { [weak self] image, title in
            guard let image else { return }
            self?.newDrawing(image: image, title: title)
        }
    }

    @objc func captureFullScreen() {
        Capture.fullScreen { [weak self] image, title in
            guard let image else { return }
            self?.newDrawing(image: image, title: title)
        }
    }

    private func captured(_ file: URL?, title: String?) {
        guard let file else { return }
        newDrawing(fromFile: file, title: title)
        try? FileManager.default.removeItem(at: file)
    }

    @objc func newFromClipboard() {
        let pb = NSPasteboard.general
        guard let image = NSImage(pasteboard: pb),
            let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            NSSound.beep()
            return
        }
        newDrawing(image: cg)
    }

    @objc func openImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { newDrawing(fromFile: url) }
    }

    private func newDrawing(fromFile url: URL, title: String? = nil) {
        guard let data = try? Data(contentsOf: url), let image = AnnotationRenderer.image(from: data) else {
            NSSound.beep()
            return
        }
        newDrawing(image: image, title: title)
    }

    /// A picture of the screen is named by the windows in it; one from the
    /// clipboard or a file has no name.
    private func newDrawing(image: CGImage, title: String? = nil) {
        do {
            let doc = try Settings.store.create(image: image, title: title)
            library.reload()
            open(doc)
        } catch {
            alert("作業フォルダに置けませんでした", error)
        }
    }

    func open(_ doc: Drawing) {
        if let editor = editors[doc.id] {
            editor.show()
            return
        }
        do {
            let (doc, image) = try Settings.store.open(doc.url)
            let editor = EditorWindowController(document: doc, image: image, store: Settings.store)
            editor.onSaved = { [weak self] in self?.library.reload() }
            editor.onClose = { [weak self] in self?.editors[doc.id] = nil }
            editors[doc.id] = editor
            editor.show()
        } catch {
            // Gone from the folder meanwhile: the list drops it.
            library.reload()
            alert("開けませんでした", error)
        }
    }

    @objc func showLibrary() {
        library.show()
    }

    /// From the menu bar, where croquis may be in the back.
    @objc func showLibraryInFront() {
        library.show()
        NSApp.activate()
    }

    @objc func showAboutInFront() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc func openSettingsInFront() {
        settings.show()
        NSApp.activate()
    }

    @objc func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Settings.folder
        panel.prompt = "このフォルダにする"
        panel.message = "描き込みを置く作業フォルダを選んでください。ピンのないものは \(Settings.keepDays) 日で消えます。フォルダのほかのファイルには触れません。"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Settings.folder = url
        settings.model.folder = url
        library.reload()
    }

    @objc func openSettings() {
        settings.show()
    }

    @objc func revealFolder() {
        try? FileManager.default.createDirectory(at: Settings.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([Settings.folder])
    }

    private func alert(_ message: String, _ error: Error) {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = error.localizedDescription
        a.runModal()
    }

    // MARK: - Keys

    /// Registers the shortcuts chosen in the settings, and again when they
    /// change; none while a key is being recorded there.
    private func registerHotKeys() {
        let (combos, recording) = withObservationTracking {
            (HotKeySettings.shared.combos, HotKeySettings.shared.recording)
        } onChange: { [weak self] in
            Task { @MainActor in self?.registerHotKeys() }
        }
        // Let go of the old ones first: the same key cannot be held twice.
        hotKeys = [:]
        var unavailable: Set<HotKeyAction> = []
        if !recording {
            for (action, combo) in combos {
                let hotKey = HotKey(
                    id: action.hotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers
                ) { [weak self] in self?.run(action) }
                if let hotKey {
                    hotKeys[action] = hotKey
                } else {
                    unavailable.insert(action)
                    NSLog("croquis: cannot register \(combo.display) for \(action.rawValue)")
                }
            }
        }
        if HotKeySettings.shared.unavailable != unavailable {
            HotKeySettings.shared.unavailable = unavailable
        }
    }

    private func run(_ action: HotKeyAction) {
        switch action {
        case .captureArea: captureArea()
        case .captureTimer: captureWithTimer()
        case .captureWindow: captureWindow()
        case .captureFullScreen: captureFullScreen()
        case .fromClipboard: newFromClipboard()
        case .showLibrary:
            library.show()
            NSApp.activate()
        }
    }

    /// The menu shows the seconds of the timer as they are now.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(captureWithTimer) {
            item.title = "タイマーで撮る（\(Settings.timerSeconds) 秒）"
        }
        return true
    }

    // MARK: - Menu

    private func makeMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "croquis について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "croquis を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "croquis を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(appMenu, "croquis"))

        let file = NSMenu(title: "ファイル")
        file.addItem(withTitle: "範囲を撮る", action: #selector(captureArea), keyEquivalent: "n")
        let timer = file.addItem(withTitle: "タイマーで撮る（\(Settings.timerSeconds) 秒）", action: #selector(captureWithTimer), keyEquivalent: "n")
        timer.keyEquivalentModifierMask = [.command, .option]
        file.addItem(withTitle: "ウインドウを撮る", action: #selector(captureWindow), keyEquivalent: "N")
        file.addItem(withTitle: "全画面を撮る", action: #selector(captureFullScreen), keyEquivalent: "")
        let clip = file.addItem(withTitle: "クリップボードの画像から", action: #selector(newFromClipboard), keyEquivalent: "v")
        clip.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: "画像を開く…", action: #selector(openImage), keyEquivalent: "o")
        file.addItem(.separator())
        // To the drawing in front; greyed out when there is none.
        file.addItem(withTitle: "保存…", action: #selector(EditorWindowController.saveImage(_:)), keyEquivalent: "s")
        file.addItem(.separator())
        file.addItem(withTitle: "一覧", action: #selector(showLibrary), keyEquivalent: "l")
        file.addItem(withTitle: "作業フォルダを Finder で開く", action: #selector(revealFolder), keyEquivalent: "")
        file.addItem(.separator())
        file.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // 閉じる and 保存… go to the window in front (保存… to its
        // EditorWindowController, the window's delegate): no target.
        let toFront: Set<Selector> = [#selector(NSWindow.performClose(_:)), #selector(EditorWindowController.saveImage(_:))]
        for item in file.items where !toFront.contains(item.action ?? #selector(NSObject.description)) { item.target = self }
        main.addItem(submenu(file, "ファイル"))

        // Copy, export and undo are the buttons of the window, with their
        // keys: menu items with the same keys would take them first.
        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "")
        main.addItem(submenu(edit, "編集"))

        // The zoom of the drawing in front: the window's delegate, the
        // editor, takes them.
        let view = NSMenu(title: "表示")
        view.addItem(withTitle: "拡大", action: #selector(EditorWindowController.zoomIn(_:)), keyEquivalent: "+")
        view.addItem(withTitle: "縮小", action: #selector(EditorWindowController.zoomOut(_:)), keyEquivalent: "-")
        view.addItem(withTitle: "ウインドウに合わせる", action: #selector(EditorWindowController.zoomToFit(_:)), keyEquivalent: "0")
        main.addItem(submenu(view, "表示"))

        let window = NSMenu(title: "ウインドウ")
        window.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu(window, "ウインドウ"))
        NSApp.windowsMenu = window
        return main
    }

    private func submenu(_ menu: NSMenu, _ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }
}

/// What the user chose, kept in the defaults.
@MainActor
enum Settings {
    private static let defaults = UserDefaults.standard

    /// croquis was called hanpu (com.github.ikawaha.hanpu) until
    /// 2026-12-22. Its settings are taken over once, all but the working
    /// folder: croquis starts in a folder of its own, and hanpu's is left
    /// as it is.
    static func adoptHanpuSettings() {
        let done = "adoptedHanpuSettings"
        guard !defaults.bool(forKey: done) else { return }
        defaults.set(true, forKey: done)
        guard let old = defaults.persistentDomain(forName: "com.github.ikawaha.hanpu") else { return }
        for (key, value) in old where key != "folder" && defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    /// The working folder: `~/Documents/croquis` unless one was chosen.
    static var folder: URL {
        get { defaults.string(forKey: "folder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? DrawingStore.defaultFolder }
        set { defaults.set(newValue.path, forKey: "folder") }
    }

    static var store: DrawingStore { DrawingStore(folder: folder) }

    /// Days a drawing that is not pinned is kept.
    static var keepDays: Int {
        get {
            let v = defaults.integer(forKey: "keepDays")
            return v > 0 ? v : DrawingStore.defaultKeepDays
        }
        set { defaults.set(max(1, newValue), forKey: "keepDays") }
    }

    static let timerRange = 1...15

    static var timerSeconds: Int {
        get {
            let v = defaults.integer(forKey: "timerSeconds")
            return v > 0 ? min(v, timerRange.upperBound) : 5
        }
        set { defaults.set(min(max(newValue, timerRange.lowerBound), timerRange.upperBound), forKey: "timerSeconds") }
    }

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("croquis: launch at login: \(error)")
            }
        }
    }

    static var exportFormat: ExportFormat {
        get { defaults.string(forKey: "exportFormat").flatMap(ExportFormat.init(rawValue:)) ?? .png }
        set { defaults.set(newValue.rawValue, forKey: "exportFormat") }
    }

    /// The quality of JPEG and HEIC last chosen in the save panel.
    static var exportQuality: Double {
        get { defaults.object(forKey: "exportQuality") as? Double ?? ExportFormat.defaultQuality }
        set { defaults.set(newValue, forKey: "exportQuality") }
    }
}
