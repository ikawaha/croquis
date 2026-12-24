import AppKit

/// croquis's icon in the menu bar, with a menu to take a picture, show the
/// list or the settings, and quit. The keys of the menu are the shortcuts
/// chosen in the settings, read again each time the menu opens.
@MainActor
final class StatusItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private weak var target: AppDelegate?

    init(target: AppDelegate) {
        self.target = target
        super.init()
        item.button?.image = Icon.captureArea.image(size: 18)
        item.button?.toolTip = "croquis"
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(HotKeyAction.captureArea, #selector(AppDelegate.captureArea), .captureArea)
        add(HotKeyAction.captureWindow, #selector(AppDelegate.captureWindow), .captureWindow)
        add(HotKeyAction.captureFullScreen, #selector(AppDelegate.captureFullScreen), .captureFullScreen)
        let timer = add(HotKeyAction.captureTimer, #selector(AppDelegate.captureWithTimer), .captureTimer)
        timer.title = "タイマーで撮る（\(Settings.timerSeconds) 秒）"
        add(HotKeyAction.fromClipboard, #selector(AppDelegate.newFromClipboard), .captureClipboard)
        menu.addItem(.separator())
        add(HotKeyAction.showLibrary, #selector(AppDelegate.showLibraryInFront), nil, title: "一覧")
        let settings = menu.addItem(withTitle: "設定…", action: #selector(AppDelegate.openSettingsInFront), keyEquivalent: "")
        settings.target = target
        menu.addItem(.separator())
        let about = menu.addItem(withTitle: "croquis について", action: #selector(AppDelegate.showAboutInFront), keyEquivalent: "")
        about.target = target
        menu.addItem(withTitle: "croquis を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @discardableResult
    private func add(_ action: HotKeyAction, _ selector: Selector, _ icon: Icon?, title: String? = nil) -> NSMenuItem {
        let item = menu.addItem(withTitle: title ?? action.title, action: selector, keyEquivalent: "")
        item.target = target
        item.image = icon?.image(size: 16)
        // Shown as macOS shows keys in a menu; a key without a character of
        // its own (a function key, the space bar) is left out.
        if let combo = HotKeySettings.shared.combo(action), combo.key.count == 1 {
            item.keyEquivalent = combo.key.lowercased()
            item.keyEquivalentModifierMask = combo.flags
        }
        return item
    }
}
