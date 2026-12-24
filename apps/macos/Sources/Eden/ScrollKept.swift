import AppKit
import SwiftUI

/// Where a scroll view was read to, said as it moves and given back when
/// the view is drawn again. A Settings tab is drawn only while it is the
/// tab on screen: gone to another tab and back, it was a new scroll view,
/// at its top, however far down the section had been read. Put in the
/// scroll view's content, as its background: the scroll view SwiftUI draws
/// on the Mac is an NSScrollView, found from here.
///
/// It also keeps the row being read at the top as the content is laid out
/// again. Rows wrap and stack in a narrower page, some more than others, so
/// the same distance down would be another row.
struct ScrollKept: NSViewRepresentable {
    /// How far down it was, to go back to as it appears.
    let offset: CGFloat?
    /// Each move, with how far down it is now.
    let moved: (CGFloat) -> Void
    let rows: KeptRows

    func makeNSView(context: Context) -> ScrollKeeper {
        let keeper = ScrollKeeper()
        keeper.rows = rows
        rows.keeper = keeper
        keeper.pending = offset
        keeper.moved = moved
        return keeper
    }

    func updateNSView(_ keeper: ScrollKeeper, context: Context) {
        keeper.moved = moved
    }

    static func dismantleNSView(_ keeper: ScrollKeeper, coordinator: ()) {
        keeper.stop()
    }
}

/// Where the rows of a kept scroll view's content are, from its top. Not
/// observed: it is only read as the view scrolls or is laid out.
@MainActor
final class KeptRows {
    fileprivate nonisolated static let space = "kept rows"
    fileprivate var frames: [UUID: CGRect] = [:]
    fileprivate weak var keeper: ScrollKeeper?

    fileprivate func place(_ row: UUID, at frame: CGRect) {
        frames[row] = frame
        keeper?.placed(row)
    }

    /// The last row that starts no further down than this.
    fileprivate func row(at down: CGFloat) -> (id: UUID, frame: CGRect)? {
        frames.filter { $0.value.minY <= down }.max { $0.value.minY < $1.value.minY }.map { ($0.key, $0.value) }
    }
}

final class ScrollKeeper: NSView {
    /// The place to go back to, until it has been gone to.
    var pending: CGFloat?
    var moved: ((CGFloat) -> Void)?
    var rows: KeptRows?
    private weak var clip: NSClipView?
    private var watching: [NSObjectProtocol] = []
    /// Set while the place is given back, so the scroll view's own moves
    /// on the way (laid out at its top first) aren't kept over it.
    private var restoring = false
    /// The row at the top when the reader last scrolled, where it was then,
    /// and how far past its start they were. None above the first row.
    private var reading: (row: UUID, frame: CGRect, past: CGFloat)?
    /// Where that row last put the view, so as not to take it for the reader.
    private var held: CGFloat?
    /// The sizes of the content and of the view on it, when last looked at.
    private var laid: [NSSize] = []

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return stop() }
        guard let scroll = enclosingScrollView else { return }
        attach(to: scroll.contentView)
        // A turn later, once SwiftUI has laid the content out: before that
        // the document has no height to go down into.
        DispatchQueue.main.async { [weak self] in self?.restore() }
        // A place the content no longer reaches (a section grown shorter)
        // is given up soon, as far as it went, so the reader's scrolling
        // counts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.settle() }
    }

    override func layout() {
        super.layout()
        // The content may come taller a layout or two later (a section's
        // rows read as it appears): the place is tried again until reached.
        if pending != nil { restore() }
    }

    private func attach(to clip: NSClipView) {
        guard self.clip !== clip else { return }
        stop()
        self.clip = clip
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        clip.documentView?.postsFrameChangedNotifications = true
        laid = sizes(clip)
        let changes: [(NSNotification.Name, NSView?)] = [
            (NSView.boundsDidChangeNotification, clip),
            (NSView.frameDidChangeNotification, clip),
            (NSView.frameDidChangeNotification, clip.documentView)
        ]
        watching = changes.compactMap { name, view in
            view.map {
                NotificationCenter.default.addObserver(forName: name, object: $0, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.clipMoved() }
                }
            }
        }
    }

    private func sizes(_ clip: NSClipView) -> [NSSize] {
        [clip.bounds.size, clip.documentView?.frame.size ?? .zero]
    }

    private func clipMoved() {
        guard let clip else { return }
        let before = laid
        laid = sizes(clip)
        guard !restoring, pending == nil else { return }
        // Moved with a new size, it was the layout and not the reader.
        guard laid == before else { return hold() }
        let down = max(0, clip.bounds.origin.y)
        if let held, abs(held - down) < 1 { return }
        read(at: down)
        moved?(down)
    }

    private func read(at down: CGFloat) {
        held = nil
        reading = rows?.row(at: down).map { ($0.id, $0.frame, down - $0.frame.minY) }
    }

    fileprivate func placed(_ row: UUID) {
        if row == reading?.row { hold() }
    }

    /// Back to the row being read, wherever it is now. It stays the one read
    /// where the content ends too soon to bring it to the top, so an old
    /// size brings back the old place.
    private func hold() {
        guard pending == nil, let clip, let document = clip.documentView else { return }
        guard let reading, let frame = rows?.frames[reading.row] else {
            moved?(max(0, clip.bounds.origin.y))
            return
        }
        // Within the row, as far as it now goes. Past its end, as far past.
        let past = reading.past <= reading.frame.height
            ? min(reading.past, frame.height)
            : frame.height + reading.past - reading.frame.height
        let down = min(frame.minY + past, max(0, document.frame.height - clip.bounds.height))
        held = down
        scroll(clip, to: down)
        moved?(down)
    }

    private func scroll(_ clip: NSClipView, to down: CGFloat) {
        restoring = true
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: down))
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
        restoring = false
    }

    /// Back to the place kept, as far as the content now reaches.
    func restore() {
        guard let wanted = pending, let clip, let scroll = enclosingScrollView,
              let document = scroll.documentView else { return }
        guard wanted > 0 else { pending = nil; return }
        let reach = max(0, document.frame.height - clip.bounds.height)
        guard reach > 0 else { return }
        self.scroll(clip, to: min(wanted, reach))
        read(at: min(wanted, reach))
        if reach >= wanted { pending = nil }
    }

    /// Reached as far as it can: what the content holds now is where it
    /// stays, so a later move is the reader's own.
    func settle() { pending = nil }

    func stop() {
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        clip = nil
    }
}

private struct ScrollKeeping: ViewModifier {
    let offset: CGFloat?
    let moved: (CGFloat) -> Void
    @State private var rows = KeptRows()

    func body(content: Content) -> some View {
        content
            .environment(\.keptRows, rows)
            .coordinateSpace(.named(KeptRows.space))
            .background(ScrollKept(offset: offset, moved: moved, rows: rows))
    }
}

private struct KeptRow: ViewModifier {
    @Environment(\.keptRows) private var rows
    @State private var id = UUID()

    func body(content: Content) -> some View {
        if let rows {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(KeptRows.space)) } action: {
                    rows.place(id, at: $0)
                }
                .onDisappear { rows.frames[id] = nil }
        } else {
            content
        }
    }
}

private struct KeptRowsKey: EnvironmentKey {
    static let defaultValue: KeptRows? = nil
}

private extension EnvironmentValues {
    var keptRows: KeptRows? {
        get { self[KeptRowsKey.self] }
        set { self[KeptRowsKey.self] = newValue }
    }
}

extension View {
    /// Keeps how far down this scroll view's content was read, for the
    /// same view drawn again to open there (see ScrollKept).
    func scrollKept(_ offset: CGFloat?, moved: @escaping (CGFloat) -> Void) -> some View {
        modifier(ScrollKeeping(offset: offset, moved: moved))
    }

    /// A row that scrollKept can hold at the top. Nothing outside of one.
    func keptRow() -> some View { modifier(KeptRow()) }
}
