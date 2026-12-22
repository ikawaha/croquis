import AppKit
import CroquisCore
import SwiftUI
import UniformTypeIdentifiers

/// The window of one drawing: the marks are saved to the working folder as
/// they change, and what goes out (copy, export, drag) is the image with the
/// marks burnt in.
@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    private var document: Drawing
    private let store: DrawingStore
    private let model: AnnotatorModel
    private var window: NSWindow?
    private var saveTask: Task<Void, Never>?
    /// Whether something changed since the last save: opening and closing
    /// a drawing must not make it new, or it would never expire.
    private var dirty = false
    /// Moved to the Trash: nothing is saved any more, or the folder would
    /// come back.
    private var trashed = false
    var onSaved: () -> Void = {}
    var onClose: () -> Void = {}

    init(document: Drawing, image: CGImage, store: DrawingStore) {
        self.document = document
        self.store = store
        model = AnnotatorModel(
            original: image, crop: document.info.crop, basis: document.info.basis,
            annotations: document.info.annotations)
        model.outputScale = document.info.outputScale ?? 1
        model.exportFormat = Settings.exportFormat
        super.init()
        model.onFormatChange = { Settings.exportFormat = $0 }
        model.onChange = { [weak self] in
            self?.dirty = true
            self?.scheduleSave()
        }
        model.onCopy = { [weak self] _ in self?.copy() }
        model.onExport = { [weak self] in self?.export() }
    }

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let image = model.image
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let chrome = NSSize(width: 90, height: 160)
        let fit = min(
            (screen.width * 0.8 - chrome.width) / CGFloat(image.width),
            (screen.height * 0.8 - chrome.height) / CGFloat(image.height), 1)
        let size = NSSize(
            width: max(Self.minimum.width, CGFloat(image.width) * fit + chrome.width),
            height: max(Self.minimum.height, CGFloat(image.height) * fit + chrome.height))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = Self.title(document)
        // No smaller than 800 × 646 with the title bar, so that the column
        // of the tools is never cut.
        window.contentMinSize = Self.minimum
        window.contentView = NSHostingView(
            rootView: EditorView(
                model: model, title: Self.name(document),
                dragItem: { [weak self] in self?.dragItem() ?? NSItemProvider() },
                share: { [weak self] in self?.share() },
                trash: { [weak self] in self?.trash() })
                // The hosting view sets the window's minimum from this, over
                // contentMinSize.
                .frame(minWidth: Self.minimum.width, minHeight: Self.minimum.height))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static let minimum = NSSize(width: 800, height: 614)

    /// The image with the marks as a file in the format of the bar, in a
    /// folder of croquis's in the temporary items, for the drag and the share.
    private func outgoingFile() -> URL? {
        let format = model.exportFormat
        guard let image = model.resultImage(), let data = format.data(image) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("croquis-drag", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(baseName).\(format.fileExtension)")
        return (try? data.write(to: url, options: .atomic)) != nil ? url : nil
    }

    /// The share: a menu under the button at the top right with 保存…
    /// and コピー first and a line under them (as the user asked), macOS's
    /// sharing of the image with the marks (AirDrop, Mail, Notes…), then
    /// the editing of the extensions. macOS's own share menu cannot take a line,
    /// so the menu is croquis's; its heading (the file's picture and name) is
    /// what is lost.
    private func share() {
        model.commitText()
        guard let view = window?.contentView, let url = outgoingFile() else { return }
        shared = url
        let menu = NSMenu()
        menu.addItem(item("保存…", .actionSave, #selector(saveImage(_:))))
        menu.addItem(item("コピー", .actionCopy, #selector(copyImage(_:))))
        menu.addItem(.separator())
        // The list of the sharing services is old (deprecated) but still the
        // only one to put in a menu of one's own.
        for service in NSSharingService.sharingServices(forItems: [url]) {
            let i = NSMenuItem(title: service.menuItemTitle, action: #selector(shareWith(_:)), keyEquivalent: "")
            i.image = service.image
            i.representedObject = service
            i.target = self
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(item("機能拡張を編集…", nil, #selector(editExtensions(_:))))
        let b = view.bounds
        // Under the share button, at the right end of the top bar.
        let at = NSPoint(x: b.maxX - 70, y: view.isFlipped ? 40 : b.maxY - 40)
        menu.popUp(positioning: nil, at: at, in: view)
    }

    /// The file the share menu was opened for.
    private var shared: URL?

    private func item(_ title: String, _ icon: Icon?, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.image = icon?.image(size: 16)
        i.target = self
        return i
    }

    @objc private func shareWith(_ sender: NSMenuItem) {
        guard let service = sender.representedObject as? NSSharingService, let shared else { return }
        service.perform(withItems: [shared])
    }

    @objc private func copyImage(_ sender: Any?) { self.copy() as Void }

    /// macOS's own: System Settings, the extensions of sharing.
    @objc private func editExtensions(_ sender: Any?) {
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.share-services")
        {
            NSWorkspace.shared.open(url)
        }
    }

    /// 保存… (⌘S), from the file menu.
    @objc func saveImage(_ sender: Any?) {
        model.commitText()
        export()
    }

    /// The trash: the drawing goes from the working folder to the
    /// Trash of macOS, and its window closes. It can be put back from the
    /// Trash.
    private func trash() {
        model.commitText()
        saveTask?.cancel()
        // Remembered, to be put back from the list (元に戻す, ⌘Z).
        guard !TrashHistory.shared.moveToTrash([document], in: store, near: window).isEmpty else {
            NSAlert(error: DrawingError.notADrawing(document.url)).runModal()
            return
        }
        trashed = true
        onSaved()
        window?.close()
    }

    /// Closes the window without saving: its drawing went to the Trash
    /// from the list.
    func discard() {
        saveTask?.cancel()
        trashed = true
        window?.close()
    }

    // MARK: Zoom, from the menu 表示

    @objc func zoomIn(_ sender: Any?) { model.zoomIn() }
    @objc func zoomOut(_ sender: Any?) { model.zoomOut() }
    @objc func zoomToFit(_ sender: Any?) { model.zoom = nil }

    /// The name in the bar below.
    /// Its name from the windows taken, or when it was made.
    static func name(_ doc: Drawing) -> String {
        doc.info.title ?? date(doc)
    }

    static func date(_ doc: Drawing) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: doc.info.created)
    }

    static func title(_ doc: Drawing) -> String {
        let when = date(doc)
        let name = doc.info.title.map { "\($0) — \(when)" } ?? when
        return name + (doc.info.pinned ? "（ピン）" : "")
    }

    // MARK: Saving

    /// Saves a moment after the last change, not at each step of a drag.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self.save()
        }
    }

    private func save() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, !trashed else { return }
        dirty = false
        // Removed meanwhile (from the list, or in Finder): not made again.
        guard FileManager.default.fileExists(atPath: document.url.path) else { return }
        let saved = model.saved
        document.info.annotations = saved.annotations
        document.info.crop = saved.crop
        document.info.outputScale = model.outputScale == 1 ? nil : model.outputScale
        do {
            document = try store.save(document, image: model.original)
            onSaved()
        } catch {
            NSLog("croquis: save: \(error)")
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.commitText()
        save()
        window = nil
        onClose()
    }

    // MARK: Out

    /// The name of the files that go out: its name, or else from when it
    /// was made.
    private var baseName: String {
        guard let title = document.info.title else { return "croquis-\(document.id)" }
        // No / or : in a file name; not too long for one.
        let safe = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return String(safe.prefix(100))
    }

    private func copy() {
        guard let image = model.resultImage(), let png = ExportFormat.png.data(image) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = ExportFormat.tiff.data(image) { item.setData(tiff, forType: .tiff) }
        pb.writeObjects([item])
    }

    private func export() {
        guard let window, let image = model.resultImage() else { return }
        let panel = NSSavePanel()
        let format = model.exportFormat
        panel.nameFieldStringValue = "\(baseName).\(format.fileExtension)"
        panel.allowedContentTypes = [UTType(format.uti)!]
        panel.isExtensionHidden = false
        let accessory = ExportAccessory(format: format, quality: Settings.exportQuality) { [weak panel] f in
            panel?.allowedContentTypes = [UTType(f.uti)!]
            if let name = panel?.nameFieldStringValue {
                panel?.nameFieldStringValue = (name as NSString).deletingPathExtension + "." + f.fileExtension
            }
        }
        panel.accessoryView = accessory.view
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            let f = accessory.format
            self.model.exportFormat = f
            if f.isLossy { Settings.exportQuality = accessory.quality }
            guard let data = f.data(image, quality: accessory.quality) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// What the tab below the image gives when dragged: a PNG file of the
    /// image with the marks, which most apps take.
    private func dragItem() -> NSItemProvider {
        model.commitText()
        guard let url = outgoingFile(), let provider = NSItemProvider(contentsOf: url) else { return NSItemProvider() }
        provider.suggestedName = baseName
        return provider
    }
}

/// The choice of the format below the save panel.
@MainActor
private final class ExportAccessory: NSObject {
    private(set) var format: ExportFormat
    let view: NSView
    private let popup: NSPopUpButton
    /// The quality of JPEG and HEIC, as in Preview's export: small files on
    /// the left, the best on the right. Only for JPEG and HEIC.
    private let slider: NSSlider
    private let qualityRow: NSStackView
    private let changed: (ExportFormat) -> Void

    var quality: Double { slider.doubleValue }

    init(format: ExportFormat, quality: Double, changed: @escaping (ExportFormat) -> Void) {
        self.format = format
        self.changed = changed
        popup = NSPopUpButton(frame: .zero, pullsDown: false)
        slider = NSSlider(value: quality, minValue: 0.1, maxValue: 1, target: nil, action: nil)
        slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
        let small = NSTextField(labelWithString: "小さい")
        let best = NSTextField(labelWithString: "高い")
        for l in [small, best] {
            l.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            l.textColor = .secondaryLabelColor
        }
        qualityRow = NSStackView(views: [NSTextField(labelWithString: "品質:"), small, slider, best])
        let formatRow = NSStackView(views: [NSTextField(labelWithString: "形式:"), popup])
        let stack = NSStackView(views: [formatRow, qualityRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        view = stack
        super.init()
        for f in ExportFormat.allCases { popup.addItem(withTitle: Self.name(f)) }
        popup.selectItem(at: ExportFormat.allCases.firstIndex(of: format) ?? 0)
        popup.target = self
        popup.action = #selector(choose)
        showQuality()
    }

    @objc private func choose() {
        format = ExportFormat.allCases[popup.indexOfSelectedItem]
        showQuality()
        changed(format)
    }

    private func showQuality() {
        qualityRow.isHidden = !format.isLossy
    }

    static func name(_ f: ExportFormat) -> String {
        switch f {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        }
    }
}

/// The drawing, and below it the tab to drag the image out of.
struct EditorView: View {
    @Bindable var model: AnnotatorModel
    let capture = CaptureButtonModel()
    let title: String
    let dragItem: () -> NSItemProvider
    let share: () -> Void
    let trash: () -> Void

    /// The height of the bar below.
    private static let barHeight: CGFloat = 34

    var body: some View {
        VStack(spacing: 0) {
            AnnotatorView(
                model: model, center: AnyView(CaptureButton(model: capture)),
                trailing: AnyView(shareAndTrash))
            Divider()
            bottomBar
        }
    }

    /// The two icons at the right end of the top: share, and trash.
    private var shareAndTrash: some View {
        HStack(spacing: 2) {
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 18).padding(.horizontal, 6)
            Button(action: share) {
                IconImage(.actionShare, size: 20)
            }
            .accessibilityLabel("共有")
            .help("描き込んだ画像を共有する（AirDrop・メール・メモなど）")
            Button(action: trash) {
                IconImage(.actionTrash, size: 20)
            }
            .accessibilityLabel("ゴミ箱に入れる")
            .help("この描き込みを作業フォルダからゴミ箱に入れる（出てくる知らせの「元に戻す」か、一覧の ⌘Z で戻せます）")
        }
        .buttonStyle(IconButtonStyle())
    }

    /// The bar below: the zoom and the name on the left, the tab to drag
    /// (with the format) in the middle, hanging from the top of the bar, and
    /// the size on the right.
    private var bottomBar: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 14) {
                zoomMenu
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                sizeButton
            }
            .padding(.horizontal, 12)
            .frame(height: Self.barHeight)
            dragTab
        }
        .frame(height: Self.barHeight, alignment: .top)
        .clipped()
    }

    private var zoomMenu: some View {
        Menu {
            Button("ウインドウに合わせる") { model.zoom = nil }
            Divider()
            ForEach(AnnotatorModel.zoomSteps, id: \.self) { z in
                Button("\(Int(z * 100))%") { model.zoom = z }
            }
        } label: {
            Text("\(Int((model.shownZoom * 100).rounded()))%")
                .font(.system(size: 11))
                .monospacedDigit()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("表示の倍率（⌘+ 拡大、⌘- 縮小、⌘0 ウインドウに合わせる）。渡す画像の大きさは変わりません")
    }

    /// The tab to drag the image out by, without words: a small plate with
    /// the picture of drag and drop, to drag by, and the format, a menu to
    /// choose it. The open hand of macOS on the picture, the edge and the
    /// picture in the accent.
    private var dragTab: some View {
        HStack(spacing: 2) {
            IconImage(.dragDrop, size: 16)
                .foregroundStyle(model.hoveringTab ? Theme.accent : Theme.inkIcon)
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .frame(height: 26)
                .contentShape(Rectangle())
                .onHover { model.hoveringTab = $0 }
                .onDrag { dragItem() } preview: {
                    Image(nsImage: model.rendered)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 160, maxHeight: 120)
                }
                .pointerStyle(.grabIdle)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("描き込んだ画像")
                .help("つかんでほかのアプリにドロップすると、描き込んだ画像を貼れます（.\(model.exportFormat.fileExtension)）")
            formatMenu
                .padding(.trailing, 5)
        }
        .background(RoundedRectangle(cornerRadius: Theme.Radius.md).fill(Theme.surfaceRaised))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md)
                .strokeBorder(model.hoveringTab ? Theme.accent : Theme.hairline, lineWidth: model.hoveringTab ? 1.5 : 1))
        .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
        .padding(.top, 4)
    }

    /// The format of what goes out, on the tab: a menu to choose it.
    private var formatMenu: some View {
        Menu {
            ForEach(ExportFormat.allCases, id: \.self) { f in
                Button(".\(f.fileExtension)") { model.exportFormat = f }
            }
        } label: {
            HStack(spacing: 2) {
                Text(".\(model.exportFormat.fileExtension)")
                    .font(Theme.Font.caption.weight(.semibold))
                IconImage(.chevronDown, size: 8)
            }
            .foregroundStyle(Theme.inkMuted)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("形式")
        .help("ドラッグと共有で渡すファイルの形式。保存も初めはこの形式")
    }

    /// The size of what goes out; a click opens the crop tool to change it.
    private var sizeButton: some View {
        // While the crop tool is on, the size it would give.
        let cropping = model.tool == .crop
        let out = cropping ? model.pendingOutputSize : model.outputSize
        let scale = cropping ? model.pendingScale : model.outputScale
        let scaled = scale != 1
        return Button {
            // The size is changed with the crop tool.
            model.tool = .crop
            model.cropMode = .resize
        } label: {
            HStack(spacing: 4) {
                Text("\(out.width) x \(out.height)")
                    .monospacedDigit()
                if scaled {
                    Text("（\(Int((scale * 100).rounded()))%）")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11))
        }
        .buttonStyle(.borderless)
        .foregroundStyle(scaled ? Layout.accent : Color.secondary)
        .help("渡す画像の大きさ（コピー・ドラッグ・保存）。クリックでサイズ変更")
    }
}

enum Layout {
    /// The accent of the handles and the chosen tools.
    static let accent = Theme.accent
}
