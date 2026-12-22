import AppKit
import CroquisCore
import Observation
import ServiceManagement
import SwiftUI

/// The state of the settings window. SwiftUI's @State is a macro whose plugin
/// the Command Line Tools do not have, so the state is kept here.
@MainActor
@Observable
final class SettingsModel {
    let recorder = HotKeyRecorder()
    var folder = Settings.folder
    var keepDays = Settings.keepDays {
        didSet { Settings.keepDays = keepDays }
    }
    var timerSeconds = Settings.timerSeconds {
        didSet { Settings.timerSeconds = timerSeconds }
    }
    var launchAtLogin = Settings.launchAtLogin

    @ObservationIgnored var chooseFolder: () -> Void = {}
    @ObservationIgnored var revealFolder: () -> Void = {}

    static let keepDaysChoices = [7, 14, 30, 60, 90, 180, 365]

    func setLaunchAtLogin(_ on: Bool) {
        Settings.launchAtLogin = on
        launchAtLogin = Settings.launchAtLogin
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                ForEach(HotKeyAction.allCases, id: \.self) { action in
                    LabeledContent {
                        HotKeyField(action: action, recorder: model.recorder)
                    } label: {
                        Text(action.title)
                        Text(action.detail)
                    }
                }
            } header: {
                Text("キー")
            } footer: {
                Text("croquis が動いていれば、どのアプリからでも使えます。欄を押して、新しいキーを押します。⌘・⌥・⌃ のどれかを含めてください。× でキーを外します。⇧⌘5 と ⇧⌘6 は、macOS のスクリーンショットのキーを「システム設定 › キーボード › キーボードショートカット › スクリーンショット」で切ると、croquis に届きます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("撮影") {
                LabeledContent("タイマーの秒数") {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { Double(model.timerSeconds) },
                                set: { model.timerSeconds = Int($0.rounded()) }),
                            in: Double(Settings.timerRange.lowerBound)...Double(Settings.timerRange.upperBound),
                            step: 1)
                        Text("\(model.timerSeconds) 秒")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle(isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) })) {
                    Text("ログイン時に起動")
                    Text("キーで撮れるように、ログインしたらウインドウを出さずに起動しておきます。")
                }
            }

            Section("作業フォルダ") {
                LabeledContent {
                    HStack {
                        Button("選ぶ…") { model.chooseFolder() }
                        Button("Finder で開く") { model.revealFolder() }
                    }
                } label: {
                    Text(model.folder.path(percentEncoded: false))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text("描き直せる形で置きます。ほかのファイルには触れません。")
                }
                Picker(selection: $model.keepDays) {
                    ForEach(SettingsModel.keepDaysChoices, id: \.self) { n in
                        Text("\(n) 日").tag(n)
                    }
                } label: {
                    Text("ピンのないものを消すまで")
                    Text("最後に描き直した日から数えます。ピンをつけたものは消しません。")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 600, height: 700)
    }
}

/// The settings window, made when first opened.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    let model = SettingsModel()

    func show() {
        model.folder = Settings.folder
        model.launchAtLogin = Settings.launchAtLogin
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = "croquis の設定"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
