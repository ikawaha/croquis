import AppKit
import Carbon
import Observation
import SwiftUI

/// A key with its modifiers, as a shortcut: the virtual key code, the
/// modifiers (⌃⌥⇧⌘ only), and what is shown for the key ("V", "2", "num 9").
struct KeyCombo: Codable, Sendable {
    var keyCode: UInt16
    var modifiers: UInt
    var key: String

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        modifiers = flags.intersection(Self.modifierMask).rawValue
        self.key = key
    }

    /// The key pressed in `event`, with its modifiers.
    init(event: NSEvent) {
        self.init(keyCode: event.keyCode, flags: event.modifierFlags, key: Self.label(for: event))
    }

    static let modifierMask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// The modifiers as RegisterEventHotKey takes them.
    var carbonModifiers: Int {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        return m
    }

    /// The modifiers in the order of macOS's menus, then the key.
    var symbols: [String] {
        var s: [String] = []
        if flags.contains(.control) { s.append("⌃") }
        if flags.contains(.option) { s.append("⌥") }
        if flags.contains(.shift) { s.append("⇧") }
        if flags.contains(.command) { s.append("⌘") }
        return s + [key]
    }

    var display: String { symbols.joined() }

    /// A shortcut needs one of ⌘, ⌥ or ⌃: with ⇧ alone, it would take a
    /// letter from typing.
    var hasCommandModifier: Bool { !flags.intersection([.command, .option, .control]).isEmpty }

    /// The character of a menu item's key equivalent, for the keys that
    /// have one.
    var menuKey: String? { key.count == 1 ? key.lowercased() : nil }

    func matches(_ event: NSEvent) -> Bool {
        event.keyCode == keyCode
            && event.modifierFlags.intersection(Self.modifierMask) == flags
    }

    /// What is shown for the key of `event`.
    static func label(for event: NSEvent) -> String {
        if let name = names[event.keyCode] { return name }
        // Without ⇧ either: ⇧2 is " on a Japanese keyboard, but the key is 2.
        let chars = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        let base = chars.uppercased()
        return keypad.contains(event.keyCode) ? "num " + base : base
    }

    private static let names: [UInt16: String] = [
        49: "Space", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "esc",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    private static let keypad: Set<UInt16> = [
        65, 67, 69, 71, 75, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92,
    ]
}

extension KeyCombo: Equatable {
    /// The same key and modifiers, whatever is shown for them.
    static func == (a: KeyCombo, b: KeyCombo) -> Bool {
        a.keyCode == b.keyCode && a.modifiers == b.modifiers
    }
}

/// What a shortcut of croquis does. The defaults are keys long used for
/// taking the screen, so that the fingers need not learn new ones (macOS's
/// own ⇧⌘5 has to be turned off in System Settings for ⇧⌘5 to reach
/// croquis).
enum HotKeyAction: String, CaseIterable, Sendable {
    case captureArea, captureTimer, captureWindow, captureFullScreen, fromClipboard, showLibrary

    var title: String {
        switch self {
        case .captureArea: "範囲を撮る"
        case .captureTimer: "タイマーで撮る"
        case .captureWindow: "ウインドウを撮る"
        case .captureFullScreen: "全画面を撮る"
        case .fromClipboard: "クリップボードの画像から"
        case .showLibrary: "一覧を出す"
        }
    }

    var detail: String {
        switch self {
        case .captureArea: "範囲を選んで撮ります。␣ でウインドウごと、esc でやめます。"
        case .captureTimer: "範囲を選択後、カウントダウンして撮ります。メニューを開いた画面も撮れます。"
        case .captureWindow: "ウインドウをクリックして、そのウインドウだけを撮ります。ほかのウインドウに隠れたところも撮れます。"
        case .captureFullScreen: "ポインタのある画面を、全体で撮ります。"
        case .fromClipboard: "クリップボードの画像を描き込みのウインドウで開きます。"
        case .showLibrary: "croquis を前に出して、一覧を開きます。"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .captureArea: KeyCombo(keyCode: UInt16(kVK_ANSI_5), flags: [.command, .shift], key: "5")
        case .captureTimer: KeyCombo(keyCode: UInt16(kVK_ANSI_5), flags: [.control, .command, .shift], key: "5")
        case .captureFullScreen: KeyCombo(keyCode: UInt16(kVK_ANSI_6), flags: [.command, .shift], key: "6")
        case .showLibrary: KeyCombo(keyCode: UInt16(kVK_ANSI_1), flags: [.option, .command, .shift], key: "1")
        case .fromClipboard, .captureWindow: nil
        }
    }

    /// The id of its RegisterEventHotKey: each needs its own.
    var hotKeyID: UInt32 {
        UInt32(Self.allCases.firstIndex(of: self)! + 1)
    }
}

/// The shortcuts chosen in the settings, kept in the user defaults. A
/// shortcut never set has its default; one cleared stays without a key.
@MainActor
@Observable
final class HotKeySettings {
    static let shared = HotKeySettings()

    private(set) var combos: [HotKeyAction: KeyCombo] = [:]
    /// While a key is recorded in the settings, the shortcuts are let go, so
    /// that pressing one records it instead of running it.
    var recording = false
    /// The shortcuts macOS would not register (taken by another app or the
    /// system).
    var unavailable: Set<HotKeyAction> = []

    private let defaults = UserDefaults.standard
    private static let storeKey = "hotKeys"

    private init() {
        var stored: [String: KeyCombo?] = [:]
        if let data = defaults.data(forKey: Self.storeKey),
            let decoded = try? JSONDecoder().decode([String: KeyCombo?].self, from: data)
        {
            stored = decoded
        }
        for action in HotKeyAction.allCases {
            if let entry = stored[action.rawValue] {
                if let combo = entry { combos[action] = combo }
            } else if let combo = action.defaultCombo {
                combos[action] = combo
            }
        }
        if stored.isEmpty == false { save() }
    }

    func combo(_ action: HotKeyAction) -> KeyCombo? { combos[action] }

    /// Sets the key of `action`; nil leaves it without one.
    func set(_ combo: KeyCombo?, for action: HotKeyAction) {
        combos[action] = combo
        save()
    }

    func resetToDefault(_ action: HotKeyAction) {
        set(action.defaultCombo, for: action)
    }

    /// The other action that has this key, if any.
    func owner(of combo: KeyCombo, besides action: HotKeyAction) -> HotKeyAction? {
        combos.first { $0.key != action && $0.value == combo }?.key
    }

    private func save() {
        var stored: [String: KeyCombo?] = [:]
        for action in HotKeyAction.allCases { stored[action.rawValue] = .some(combos[action]) }
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.storeKey)
        }
    }
}

/// Records a key for a shortcut, in the popover of its field.
@MainActor
@Observable
final class HotKeyRecorder {
    enum Problem: Equatable {
        case needsModifier
        case taken(by: HotKeyAction)
    }

    /// The action whose key is being recorded.
    private(set) var action: HotKeyAction?
    /// The modifiers held now, and the key pressed, to light them.
    private(set) var held: NSEvent.ModifierFlags = []

    /// The modifiers to light: those held, or, once they are let go, those
    /// of the key pressed.
    var lit: NSEvent.ModifierFlags {
        held.isEmpty ? (pressed?.flags ?? []) : held
    }
    private(set) var pressed: KeyCombo?
    private(set) var problem: Problem?
    private var monitor: Any?

    func start(_ action: HotKeyAction) {
        stop()
        self.action = action
        held = []
        pressed = nil
        problem = nil
        HotKeySettings.shared.recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) {
            [weak self] event in
            // Local monitors run on the main thread.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        action = nil
        HotKeySettings.shared.recording = false
    }

    /// Gives the key to `action`, taking it from the one that had it.
    func reassign() {
        guard let action, let combo = pressed, case .taken(let other) = problem else { return }
        HotKeySettings.shared.set(nil, for: other)
        HotKeySettings.shared.set(combo, for: action)
        stop()
    }

    func resetToDefault() {
        guard let action else { return }
        let settings = HotKeySettings.shared
        if let combo = action.defaultCombo, let other = settings.owner(of: combo, besides: action) {
            pressed = combo
            problem = .taken(by: other)
            return
        }
        settings.resetToDefault(action)
        stop()
    }

    /// Takes the keys while recording: esc cancels, ↩ takes the key from
    /// another action, any other key with a modifier is recorded.
    private func handle(_ event: NSEvent) -> Bool {
        guard let action else { return false }
        let flags = event.modifierFlags.intersection(KeyCombo.modifierMask)
        if event.type == .flagsChanged {
            held = flags
            return true
        }
        if event.keyCode == 53, flags.isEmpty {
            stop()
            return true
        }
        if case .taken = problem, event.keyCode == 36, flags.isEmpty {
            reassign()
            return true
        }
        let combo = KeyCombo(event: event)
        pressed = combo
        held = flags
        guard combo.hasCommandModifier else {
            problem = .needsModifier
            return true
        }
        if let other = HotKeySettings.shared.owner(of: combo, besides: action) {
            problem = .taken(by: other)
            return true
        }
        HotKeySettings.shared.set(combo, for: action)
        stop()
        return true
    }
}

/// The key of a shortcut in the settings: pressed, it records a new one;
/// × leaves it without a key.
struct HotKeyField: View {
    let action: HotKeyAction
    @Bindable var recorder: HotKeyRecorder
    @Bindable var settings = HotKeySettings.shared

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recorder.start(action)
            } label: {
                Group {
                    if let combo = settings.combo(action) {
                        Text(combo.display)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                    } else {
                        Text("キーを登録").foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 96)
            }
            .help(
                settings.unavailable.contains(action)
                    ? "このキーはほかのアプリか macOS が使っていて、登録できませんでした" : "押して、新しいキーを押してください")
            .popover(
                isPresented: Binding(
                    get: { recorder.action == action },
                    set: { if !$0 { recorder.stop() } }),
                arrowEdge: .bottom
            ) {
                HotKeyRecorderView(recorder: recorder)
            }
            if settings.combo(action) != nil {
                Button {
                    settings.set(nil, for: action)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("キーを外す")
            }
        }
        .overlay(alignment: .bottom) {
            if settings.unavailable.contains(action) {
                Text("使えません")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .offset(y: 14)
            }
        }
    }
}

/// The popover that records a key: the modifiers light as they are held,
/// then the key; a problem is told in red.
struct HotKeyRecorderView: View {
    @Bindable var recorder: HotKeyRecorder

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(
                    [("⌃", NSEvent.ModifierFlags.control), ("⌥", .option), ("⇧", .shift), ("⌘", .command)],
                    id: \.0
                ) { symbol, flag in
                    cap(symbol, on: recorder.lit.contains(flag))
                }
                cap(recorder.pressed?.key ?? "", on: recorder.pressed != nil, wide: true)
            }
            Text(message)
                .font(.callout)
                .foregroundStyle(recorder.problem == nil ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
                .frame(minHeight: 20)
            Divider()
            HStack {
                Button("キャンセル（esc）") { recorder.stop() }
                Spacer()
                if case .taken = recorder.problem {
                    Button("付け替える（↩）") { recorder.reassign() }
                        .help("相手の機能からキーを外して、こちらに付けます")
                } else if recorder.action?.defaultCombo != nil {
                    Button("デフォルトに戻す") { recorder.resetToDefault() }
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 320)
    }

    private var message: String {
        switch recorder.problem {
        case .needsModifier: "⌘・⌥・⌃ のどれかを含めてください"
        case .taken(let other): "「\(other.title)」で使っています"
        case nil: "キーを押してください（例 ⇧⌘2）"
        }
    }

    private func cap(_ text: String, on: Bool, wide: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .frame(minWidth: wide ? 44 : 30, minHeight: 30)
            .padding(.horizontal, wide ? 6 : 0)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(on ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                    .shadow(color: .black.opacity(on ? 0.2 : 0), radius: 1, y: 1))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(
                        recorder.problem != nil && on ? Color.red.opacity(0.7) : Color.secondary.opacity(on ? 0.2 : 0.35),
                        style: StrokeStyle(lineWidth: 1, dash: wide && !on ? [3, 3] : [])))
            .foregroundStyle(on ? Color.primary : Color.secondary.opacity(0.6))
    }
}
