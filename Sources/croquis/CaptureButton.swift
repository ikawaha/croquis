import AppKit
import SwiftUI

/// The ways to start a drawing, as in the menu ファイル: the actions are
/// the AppDelegate's, reached through the responder chain.
enum CaptureWay: CaseIterable {
    case fullScreen, area, window, timer, clipboard, open

    var title: String {
        switch self {
        case .fullScreen: "全画面"
        case .area: "範囲を撮る…"
        case .window: "ウインドウを撮る…"
        case .timer: "タイマーで撮る…"
        case .clipboard: "クリップボードの画像から"
        case .open: "画像を開く…"
        }
    }

    /// The picture of the way (the design system's Icons).
    var icon: Icon {
        switch self {
        case .fullScreen: .captureFullScreen
        case .area: .captureArea
        case .window: .captureWindow
        case .timer: .captureTimer
        case .clipboard: .captureClipboard
        case .open: .captureOpen
        }
    }

    @MainActor
    func run() {
        let action: Selector =
            switch self {
            case .fullScreen: #selector(AppDelegate.captureFullScreen)
            case .area: #selector(AppDelegate.captureArea)
            case .window: #selector(AppDelegate.captureWindow)
            case .timer: #selector(AppDelegate.captureWithTimer)
            case .clipboard: #selector(AppDelegate.newFromClipboard)
            case .open: #selector(AppDelegate.openImage)
            }
        NSApp.sendAction(action, to: NSApp.delegate, from: nil)
    }
}

/// The button in the middle of the top: the left part takes the part of
/// the screen at once, ▾ chooses another way, in a popover.
@MainActor
@Observable
final class CaptureButtonModel {
    /// A view behind ▾: the popover goes under it.
    @ObservationIgnored weak var anchor: NSView?
    @ObservationIgnored private var popover: NSPopover?
    @ObservationIgnored private let popoverClosed = PopoverClosed()

    /// Opens the ways under ▾, or closes them. An NSPopover of AppKit:
    /// SwiftUI's popover showed an empty frame when opened again.
    func toggleMenu() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        // A click on ▾ while it is open closes it first (it is transient):
        // the same click must not open it again.
        if let closed = popoverClosed.closedAt, Date().timeIntervalSince(closed) < 0.3 { return }
        guard let anchor else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.delegate = popoverClosed
        let host = NSHostingController(rootView: CaptureMenu { [weak self] way in self?.choose(way) })
        // Its size before it is shown: measured afterwards, the popover
        // moved down by the difference.
        p.contentSize = host.view.fittingSize
        p.contentViewController = host
        // Its lower edge: maxY in a flipped view, minY otherwise.
        p.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        popover = p
    }

    private func choose(_ way: CaptureWay) {
        popover?.performClose(nil)
        // After the popover is gone, or it would be taken too.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            way.run()
        }
    }
}

/// Remembers when the popover closed.
@MainActor
private final class PopoverClosed: NSObject, NSPopoverDelegate {
    var closedAt: Date?

    func popoverDidClose(_ notification: Notification) {
        closedAt = Date()
    }
}

/// A plain NSView that tells the model where it is.
private struct AnchorView: NSViewRepresentable {
    let model: CaptureButtonModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        model.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        model.anchor = view
    }
}

struct CaptureButton: View {
    @Bindable var model: CaptureButtonModel

    /// Two parts in one edge: 範囲を撮る, and ▾ for the other ways.
    var body: some View {
        HStack(spacing: 0) {
            Button {
                CaptureWay.area.run()
            } label: {
                HStack(spacing: 6) {
                    IconImage(.captureArea, size: 15)
                        .foregroundStyle(Theme.inkIcon)
                    Text("範囲を撮る")
                        .font(Theme.Font.label)
                        .foregroundStyle(Theme.ink)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(CapturePartStyle())
            .help("範囲を選んで撮る（␣ でウインドウごと、esc でやめる）")
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 26)
            Button {
                model.toggleMenu()
            } label: {
                IconImage(.chevronDown, size: 11)
                    .foregroundStyle(Theme.inkIcon)
                    .frame(width: 24, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CapturePartStyle())
            .help("撮り方を選ぶ")
            .background(AnchorView(model: model))
        }
        .background(RoundedRectangle(cornerRadius: Theme.Radius.sm).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.sm).strokeBorder(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm))
        .fixedSize()
    }
}

/// A part of the capture button: `accentSoft` while pressed.
private struct CapturePartStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.accentSoft : .clear)
    }
}

/// The ways, in the quiet colours of the design (light or dark as macOS).
private struct CaptureMenu: View {
    let choose: (CaptureWay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(CaptureWay.allCases, id: \.self) { way in
                Button {
                    choose(way)
                } label: {
                    HStack(spacing: 10) {
                        IconImage(way.icon, size: 18)
                            .foregroundStyle(Theme.inkIcon)
                            .frame(width: 18, height: 18)
                        Text(way.title).font(Theme.Font.body)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .frame(width: 230, height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CaptureMenuRowStyle())
            }
        }
        .padding(Theme.Space.s2)
        // Solid: the material of the popover lets the picture under it show
        // through.
        .background(Theme.surfaceRaised.ignoresSafeArea())
    }
}

/// A row of the menu, lit while pressed or under the pointer.
private struct CaptureMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.sm)
                        .fill(configuration.isPressed ? Theme.accentSoft : .clear))
        }
    }
}
