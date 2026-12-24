import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// No icon in the Dock: croquis lives in the menu bar (StatusItem). Its
// windows still come to the front, and the keys of its menus still work.
app.setActivationPolicy(.accessory)
app.run()
