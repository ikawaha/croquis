import AppKit
import SwiftUI

/// A message for a few seconds at the bottom of a window, with 元に戻す,
/// shown after a deletion. It floats over the window and does not take
/// the keys from it.
@MainActor
enum UndoToast {
    private static var panel: NSPanel?
    private static var hide: Task<Void, Never>?
    /// How long it stays.
    /// 6 seconds; `defaults write com.github.ikawaha.croquis undoToastSeconds N`
    /// keeps it longer, to try it by hand.
    static var seconds: Double {
        let v = UserDefaults.standard.double(forKey: "undoToastSeconds")
        return v > 0 ? v : 6
    }

    static func show(_ message: String, near window: NSWindow?, undo: @escaping () -> Void) {
        dismiss()
        let view = NSHostingView(
            rootView: ToastView(
                message: message,
                undo: {
                    undo()
                    dismiss()
                },
                close: { dismiss() }))
        let size = view.fittingSize
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        // The view draws its own soft shadow, in the room it leaves round.
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.contentView = view
        // At the bottom middle of the window, over its bar; without one,
        // of the screen.
        let area = window?.frame ?? NSScreen.main?.visibleFrame ?? .zero
        p.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 18))
        p.orderFrontRegardless()
        panel = p
        hide = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    static func dismiss() {
        hide?.cancel()
        hide = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct ToastView: View {
    let message: String
    let undo: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            IconImage(.actionTrash, size: 16)
                .foregroundStyle(Theme.inkIcon)
            Text(message)
                .foregroundStyle(Theme.ink)
            Button(action: undo) {
                Text("元に戻す")
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .help("作業フォルダに戻す（一覧では ⌘Z でも）")
            Button(action: close) {
                IconImage(.actionCancel, size: 11)
                    .foregroundStyle(Theme.inkIcon)
            }
            .buttonStyle(.plain)
            .help("閉じる")
        }
        .font(Theme.Font.body)
        .padding(.horizontal, Theme.Space.s3)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.md).fill(Theme.surfaceRaised))
        .toastShadow()
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 30)
    }
}
