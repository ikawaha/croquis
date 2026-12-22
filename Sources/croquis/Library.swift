import AppKit
import CroquisCore
import Observation
import SwiftUI

/// The drawings in the working folder, the last changed first.
@MainActor
@Observable
final class LibraryModel {
    private(set) var documents: [Drawing] = []
    private(set) var folder: URL
    /// The ids of the chosen drawings, as in Finder: a click chooses one,
    /// ⌘ adds or takes away, ⇧ chooses up to it.
    var selection: Set<String> = []
    /// Where a ⇧-click counts from.
    @ObservationIgnored private var anchor: String?
    @ObservationIgnored private let store: () -> DrawingStore
    @ObservationIgnored let open: (Drawing) -> Void
    /// Told the ids of the drawings put in the Trash, to close their windows.
    @ObservationIgnored var trashed: ([String]) -> Void = { _ in }
    @ObservationIgnored private var thumbnails: [String: (Date, NSImage)] = [:]

    init(store: @escaping () -> DrawingStore, open: @escaping (Drawing) -> Void) {
        self.store = store
        self.open = open
        folder = store().folder
        reload()
    }

    func reload() {
        let s = store()
        folder = s.folder
        let list = s.list()
        if list != documents { documents = list }
        // Gone from the folder: not chosen any more.
        let ids = Set(list.map(\.id))
        if !selection.isSubset(of: ids) { selection.formIntersection(ids) }
    }

    /// A click on a drawing, with the keys held as in Finder.
    func click(_ doc: Drawing, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(doc.id) { selection.remove(doc.id) } else { selection.insert(doc.id) }
            anchor = doc.id
        } else if modifiers.contains(.shift), let anchor,
            let a = documents.firstIndex(where: { $0.id == anchor }),
            let b = documents.firstIndex(where: { $0.id == doc.id })
        {
            selection = Set(documents[min(a, b)...max(a, b)].map(\.id))
        } else {
            selection = [doc.id]
            anchor = doc.id
        }
    }

    /// The frames of the tiles in the grid, for choosing by a rectangle.
    @ObservationIgnored var tileFrames: [String: CGRect] = [:]
    /// The rectangle being dragged on the ground of the grid, if any.
    var marquee: CGRect?
    /// What was chosen before the rectangle began, kept when ⌘ or ⇧ is held.
    @ObservationIgnored private var marqueeBase: Set<String> = []

    /// A drag on the ground, from `start` to `end` in the grid: chooses the
    /// drawings it touches, as in Finder. With ⌘ or ⇧ held, adds them to
    /// what was chosen.
    func dragMarquee(from start: CGPoint, to end: CGPoint) {
        if marquee == nil {
            let keys = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            marqueeBase = keys.contains(.command) || keys.contains(.shift) ? selection : []
        }
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(end.x - start.x), height: abs(end.y - start.y))
        marquee = rect
        let hit = documents.filter { tileFrames[$0.id]?.intersects(rect) ?? false }.map(\.id)
        let next = marqueeBase.union(hit)
        if next != selection { selection = next }
        if let last = hit.last { anchor = last }
    }

    func endMarquee() {
        marquee = nil
        stopAutoScroll()
    }

    // MARK: Scrolling while choosing by a rectangle

    /// Where the grid is scrolled to, set by the view.
    var scrollPosition = ScrollPosition(edge: .top)
    /// The top of what is seen, and the heights of what is seen and of the
    /// whole grid, told by the view.
    @ObservationIgnored var scrollTop: CGFloat = 0
    @ObservationIgnored var viewHeight: CGFloat = 0
    @ObservationIgnored var contentHeight: CGFloat = 0
    @ObservationIgnored private var dragStart: CGPoint = .zero
    /// The pointer, in the coordinates of what is seen (not of the grid).
    @ObservationIgnored private var pointer: CGPoint = .zero
    @ObservationIgnored private var scrollTimer: Timer?

    /// How near the top or the bottom the pointer starts the scrolling.
    static let scrollEdge: CGFloat = 24

    /// A drag on the ground, in the grid's coordinates: chooses, and scrolls
    /// when the pointer is near the top or the bottom, or past them.
    func dragOnGround(from start: CGPoint, to end: CGPoint) {
        dragStart = start
        pointer = CGPoint(x: end.x, y: end.y - scrollTop)
        dragMarquee(from: start, to: end)
        if scrollSpeed() != 0 { startAutoScroll() } else { stopAutoScroll() }
    }

    /// Points to scroll each tick: faster the farther past the edge.
    private func scrollSpeed() -> CGFloat {
        let e = Self.scrollEdge
        if pointer.y < e { return -min(40, (e - pointer.y) / 2 + 2) }
        if pointer.y > viewHeight - e { return min(40, (pointer.y - viewHeight + e) / 2 + 2) }
        return 0
    }

    private func startAutoScroll() {
        guard scrollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            MainActor.assumeIsolated { self.autoScrollTick() }
        }
        // While the mouse is dragged the run loop is in its event tracking
        // mode, where a timer of the default mode does not fire.
        RunLoop.main.add(timer, forMode: .common)
        scrollTimer = timer
    }

    private func stopAutoScroll() {
        scrollTimer?.invalidate()
        scrollTimer = nil
    }

    private func autoScrollTick() {
        guard marquee != nil else { return stopAutoScroll() }
        let speed = scrollSpeed()
        let top = min(max(0, scrollTop + speed), max(0, contentHeight - viewHeight))
        guard speed != 0, top != scrollTop else { return }
        scrollTop = top
        scrollPosition.scrollTo(y: top)
        // The pointer has not moved, but the grid under it has.
        dragMarquee(from: dragStart, to: CGPoint(x: pointer.x, y: pointer.y + top))
    }

    func selectAll() { selection = Set(documents.map(\.id)) }
    func clearSelection() { selection = [] }

    /// The chosen drawings, in the order of the list.
    var chosen: [Drawing] { documents.filter { selection.contains($0.id) } }

    /// What a menu on `doc` acts on: the chosen ones if it is one of them,
    /// else it alone.
    func targets(_ doc: Drawing) -> [Drawing] {
        selection.contains(doc.id) ? chosen : [doc]
    }

    /// Moves the drawings to the Trash of macOS; they can be put back from
    /// there. Two or more are asked about first.
    func moveToTrash(_ docs: [Drawing]) {
        guard docs.count > 1 else { return reallyMoveToTrash(docs) }
        let alert = NSAlert()
        alert.messageText = "\(docs.count) 個をゴミ箱に入れますか？"
        alert.informativeText = "入れたあとに出る知らせの「元に戻す」か、Finder のゴミ箱から戻せます。"
        alert.addButton(withTitle: "ゴミ箱に入れる")
        alert.addButton(withTitle: "キャンセル")
        if let window {
            alert.beginSheetModal(for: window) { [weak self] answer in
                if answer == .alertFirstButtonReturn { self?.reallyMoveToTrash(docs) }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            reallyMoveToTrash(docs)
        }
    }

    private func reallyMoveToTrash(_ docs: [Drawing]) {
        guard !docs.isEmpty else { return }
        let moved = TrashHistory.shared.moveToTrash(docs, in: store(), near: window)
        selection.subtract(moved.map(\.id))
        trashed(moved.map(\.id))
        reload()
    }

    /// Puts back the last ones put in the Trash (⌘Z).
    func putBack() {
        TrashHistory.shared.putBackLast(in: store())
    }

    /// Drawings came back from the Trash: shown, and chosen.
    func cameBack(_ docs: [Drawing]) {
        reload()
        if !docs.isEmpty { selection = Set(docs.map(\.id)) }
    }

    /// The window of the list, for the toast.
    @ObservationIgnored weak var window: NSWindow?

    /// Pins them all, or, if all are pinned, takes their pins off.
    func togglePin(_ docs: [Drawing]) {
        let pin = !docs.allSatisfy(\.info.pinned)
        let s = store()
        for doc in docs where doc.info.pinned != pin { _ = try? s.setPinned(doc, pin) }
        reload()
    }

    func thumbnail(_ doc: Drawing) -> NSImage? {
        if let (date, image) = thumbnails[doc.id], date == doc.info.updated { return image }
        guard let image = NSImage(contentsOf: doc.previewURL) else { return nil }
        thumbnails[doc.id] = (doc.info.updated, image)
        return image
    }

    func reveal(_ doc: Drawing) {
        NSWorkspace.shared.activateFileViewerSelecting([doc.url])
    }

    /// The days left before a drawing that is not pinned is removed.
    func daysLeft(_ doc: Drawing) -> Int {
        let limit = doc.info.updated.addingTimeInterval(Double(Settings.keepDays) * 24 * 60 * 60)
        return max(0, Int(ceil(limit.timeIntervalSinceNow / (24 * 60 * 60))))
    }
}

@MainActor
final class LibraryWindowController {
    private let model: LibraryModel
    private var window: NSWindow?

    init(
        store: @escaping () -> DrawingStore, open: @escaping (Drawing) -> Void,
        trashed: @escaping ([String]) -> Void
    ) {
        model = LibraryModel(store: store, open: open)
        model.trashed = trashed
        TrashHistory.shared.onPutBack = { [weak model] docs in model?.cameBack(docs) }
    }

    func reload() { model.reload() }

    /// Two columns of tiles and one whole row, with both bars.
    static let minimum = NSSize(width: 460, height: 360)

    func show() {
        model.reload()
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "croquis"
            w.contentMinSize = Self.minimum
            // NSHostingView sets the window's minimum from the view, over
            // contentMinSize: the view has to say it too.
            w.contentView = NSHostingView(
                rootView: LibraryView(model: model)
                    .frame(minWidth: Self.minimum.width, minHeight: Self.minimum.height))
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("library")
            if !w.setFrameUsingName("library") { w.center() }
            window = w
            model.window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

struct LibraryView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if model.documents.isEmpty {
                VStack(spacing: 8) {
                    IconImage(.captureArea, size: 40)
                        .foregroundStyle(Theme.inkIcon)
                    Text("まだ何もありません")
                        .font(.headline)
                    Text("⌘N で範囲を撮る、⌘⇧V でクリップボードの画像から始める、⌘O で画像を開く")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { view in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Tile.column, maximum: Tile.column), spacing: 16)], spacing: 20) {
                            ForEach(model.documents) { doc in
                                Tile(model: model, doc: doc, chosen: model.selection.contains(doc.id))
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("grid")) } action: {
                                        model.tileFrames[doc.id] = $0
                                    }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: view.size.height, alignment: .top)
                        // The ground: a click lets go of the chosen ones, a
                        // drag chooses by a rectangle.
                        .background(ground)
                        .overlay(alignment: .topLeading) { marquee }
                        .coordinateSpace(.named("grid"))
                    }
                    .scrollPosition($model.scrollPosition)
                    .onScrollGeometryChange(for: [CGFloat].self) {
                        [$0.contentOffset.y, $0.containerSize.height, $0.contentSize.height]
                    } action: { _, g in
                        model.scrollTop = g[0]
                        model.viewHeight = g[1]
                        model.contentHeight = g[2]
                    }
                    // The stage, a step below the ground, as for the picture
                    // in the drawing window.
                    .background(Theme.surfaceStage)
                }
            }
            Divider()
            bar
        }
        .background { keys }
        .background(Theme.surface)
    }

    private var ground: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { model.clearSelection() }
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named("grid"))
                    .onChanged { model.dragOnGround(from: $0.startLocation, to: $0.location) }
                    .onEnded { _ in model.endMarquee() })
    }

    @ViewBuilder private var marquee: some View {
        if let rect = model.marquee {
            Rectangle()
                .fill(Theme.accentSoft)
                .overlay(Rectangle().strokeBorder(Theme.accent, lineWidth: 1))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .allowsHitTesting(false)
        }
    }

    /// The chosen ones and what to do with them on the left; the folder and
    /// the rule of the pins on the right.
    private var bar: some View {
        HStack(spacing: 10) {
            if model.selection.isEmpty {
                Text(model.folder.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(model.selection.count) 個を選択中")
            }
            Spacer()
            Label {
                Text("ピンのないものは \(Settings.keepDays) 日で消えます")
            } icon: {
                IconImage(.pin, size: 12)
            }
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .frame(height: 30)
    }

    /// The pin and the trash at the top right, for the
    /// chosen drawings.
    private var topBar: some View {
        let chosen = model.chosen
        let allPinned = !chosen.isEmpty && chosen.allSatisfy(\.info.pinned)
        return HStack(spacing: 14) {
            Spacer()
            Button {
                model.togglePin(chosen)
            } label: {
                IconImage(allPinned ? .pinFill : .pin, size: 20)
                    .foregroundStyle(allPinned ? Theme.accent : Theme.inkIcon)
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel(allPinned ? "ピンを外す" : "ピンで残す")
            .help(
                chosen.isEmpty
                    ? "選んだものにピンをつけて残す（先に選んでください）"
                    : allPinned ? "選んだもののピンを外す" : "選んだものにピンをつけて残す（期限で消えない）")
            Button {
                model.moveToTrash(chosen)
            } label: {
                IconImage(.actionTrash, size: 20)
                    .foregroundStyle(Theme.inkIcon)
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel("ゴミ箱に入れる")
            .help(chosen.isEmpty ? "選んだものをゴミ箱に入れる（先に選んでください）" : "選んだものをゴミ箱に入れる（⌫）。ゴミ箱から戻せます")
        }
        .buttonStyle(.plain)
        .disabled(chosen.isEmpty)
        .opacity(chosen.isEmpty ? 0.35 : 1)
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    /// ⌫ and ⌘⌫ to the Trash, ⌘A to choose all, esc to let go.
    private var keys: some View {
        ZStack {
            Button("") { model.moveToTrash(model.chosen) }
                .keyboardShortcut(.delete, modifiers: [])
            Button("") { model.moveToTrash(model.chosen) }
                .keyboardShortcut(.delete, modifiers: .command)
            Button("") { model.selectAll() }
                .keyboardShortcut("a", modifiers: .command)
            Button("") { model.putBack() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(TrashHistory.shared.last == nil)
            Button("") { model.clearSelection() }
                .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

private struct Tile: View {
    /// The picture and its white edge.
    static let side: CGFloat = 128
    static let edge: CGFloat = 9
    /// The width of a column of the grid.
    static let column: CGFloat = 168

    let model: LibraryModel
    let doc: Drawing
    let chosen: Bool

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            // A square that the image fills, in a white edge
            // with a shadow, so that tiles side by side are told apart.
            Color.clear
                .frame(width: Self.side, height: Self.side)
                .overlay {
                    if let image = model.thumbnail(doc) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.secondary.opacity(0.1)
                    }
                }
                .clipped()
                .padding(Self.edge)
                .background(Color.white)
                // A hairline edge. A pin shows by its mark in the corner and
                // its label: an edge of the accent would read as chosen.
                .overlay { Rectangle().strokeBorder(Theme.hairline, lineWidth: Theme.Stroke.hairline) }
                .overlay(alignment: .topLeading) {
                    if doc.info.pinned {
                        IconImage(.pinFill, size: 12)
                            .foregroundStyle(Theme.onAccent)
                            .padding(5)
                            .background(Circle().fill(Theme.accent))
                            .padding(10)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.sm)
                        .fill(chosen ? Theme.accentSoft : .clear))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.sm)
                        .strokeBorder(chosen ? Theme.accent : .clear, lineWidth: 2))
            // The name from the windows taken, over the
            // time; the time alone when there is none.
            if let title = doc.info.title {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: Tile.column - 8)
                    .help(title)
            }
            Text(doc.info.updated, format: .dateTime.year().month().day().hour().minute())
                .font(.system(size: doc.info.title == nil ? 11 : 10))
                .foregroundStyle(doc.info.title == nil ? .primary : .secondary)
            HStack(spacing: 6) {
                pinButton
                if !doc.info.pinned {
                    Text("あと \(model.daysLeft(doc)) 日")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .help("あと \(model.daysLeft(doc)) 日で消える（ピンで残せます）")
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.open(doc) }
        .simultaneousGesture(
            TapGesture().onEnded { model.click(doc, modifiers: NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags) })
        .contextMenu {
            let targets = model.targets(doc)
            Button(targets.count > 1 ? "\(targets.count) 個を開く" : "開く") {
                for d in targets { model.open(d) }
            }
            Button(targets.allSatisfy(\.info.pinned) ? "ピンを外す" : "ピンで残す") { model.togglePin(targets) }
            Button("Finder で表示") {
                NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
            }
            Divider()
            Button(targets.count > 1 ? "\(targets.count) 個をゴミ箱に入れる" : "ゴミ箱に入れる") {
                model.moveToTrash(targets)
            }
        }
    }

    /// The pin as words: what it does is said on it.
    private var pinButton: some View {
        Button {
            model.togglePin([doc])
        } label: {
            Label {
                Text(doc.info.pinned ? "ピン（消えません）" : "ピンで残す")
            } icon: {
                IconImage(doc.info.pinned ? .pinFill : .pin, size: 11)
            }
                .font(.system(size: 10, weight: doc.info.pinned ? .semibold : .regular))
                .foregroundStyle(doc.info.pinned ? Theme.onAccent : Theme.inkMuted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(doc.info.pinned ? Theme.accent : Theme.hairline.opacity(0.6)))
        }
        .buttonStyle(.plain)
        .help(
            doc.info.pinned
                ? "ピンを外す（外すと \(Settings.keepDays) 日で消える）"
                : "ピンをつけて残す（つけないと \(Settings.keepDays) 日で消える）")
    }
}
