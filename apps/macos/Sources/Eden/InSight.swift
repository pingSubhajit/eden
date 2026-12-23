import AppKit
import Combine
import SwiftUI

// The column builds only the lines in sight, and some to spare either side.
//
// Every line of the column was built, a row for each tab, pin and group
// heading, scrolled out of sight or not: at 300 tabs a tab switch or a new
// tab took several frames, and drawing the column the first time over a
// second, all of it work on rows nobody could see. ColumnLayout already
// knows where every line goes, worked out from the lines' heights rather
// than measured, so the column places each line it builds at its own y in a
// stack as tall as the whole column (ColumnPlaces), and builds those in a
// band around what the scroll shows, and those around the tab in front. The
// scroll is as long as it ever was, ⌘1–9 scroll to a mark at the tab's
// place whether its row is built or not, and every drop reads the layout,
// never the rows, as before.
//
// A lazy stack would guess the height of the rows it hasn't built, where
// every drop reads exact places; and a row carried out of what it keeps
// would be let go of, and the carry with it. Here what is carried, a name
// being typed and a row settling into place are built wherever they are.
// With VoiceOver on, every line is built, so all of them can be reached;
// with keyboard navigation on, every group's heading, which Tab goes
// through.

/// What of the column is built: the lines meeting any of `bands`, in the
/// rows' space, and those named in `keep` wherever they are. No bands:
/// every line.
struct ColumnSight: Equatable {
    var bands: [ClosedRange<CGFloat>]?
    /// Tabs and groups built wherever they are, by id.
    var keep: Set<UUID> = []
    /// Every group built, its heading and surface if not its rows: with
    /// keyboard navigation on, Tab goes from heading to heading, and one
    /// left unbuilt would be passed over.
    var headings = false

    /// Every line.
    static let all = ColumnSight(bands: nil)

    /// Whether a line drawn at `frame` is built.
    func builds(_ frame: CGRect) -> Bool {
        guard let bands else { return true }
        return bands.contains { frame.maxY >= $0.lowerBound && frame.minY <= $0.upperBound }
    }

    /// Whether a piece of an area or a group is built: a gap always, a row
    /// in sight or kept, a group in sight or kept, or holding a row kept.
    func builds<Member>(_ piece: ColumnLayout<Member>.Piece) -> Bool {
        switch piece {
        case .gap:
            return true
        case .post(_, let frame):
            return builds(frame)
        case .row(let row):
            return keep.contains(row.id) || builds(row.frame)
        case .group(let held):
            return headings || keep.contains(held.group.id) || builds(held.frame)
                || held.members.contains { keep.contains($0.id) }
        }
    }

    /// The band built for what the scroll shows, `seen`, in the rows' space:
    /// half a room more either side, so a row is there before it comes into
    /// sight. Move in sixths of a room. Keep up to one room behind the
    /// scroll so reversing doesn't rebuild the same groups.
    static func band(seen: CGRect, room: CGFloat,
                     retaining previous: ClosedRange<CGFloat>? = nil) -> ClosedRange<CGFloat> {
        let room = max(room, minimumRoom)
        let steps: CGFloat = 6
        let step = room / steps
        // Count in whole steps before converting to points. A fractional
        // step must give the same edge on the way back.
        let first = (seen.minY / step).rounded(.down) - steps / 2
        let last = max(first, (seen.maxY / step).rounded(.up) + steps / 2)
        let top = first * step, bottom = last * step
        // A jump past the next step starts afresh at its destination.
        guard let previous, previous.lowerBound <= (first + 1) * step,
              previous.upperBound >= (last - 1) * step else { return top...bottom }
        if top < previous.lowerBound {
            return top...max(bottom, min(previous.upperBound, (last + steps) * step))
        }
        if bottom > previous.upperBound {
            return max(previous.lowerBound, (first - steps) * step)...bottom
        }
        return previous
    }

    /// The band around a line at `frame`, a room either side: the tab in
    /// front's, so the rows round it are there as the scroll comes to it.
    static func around(_ frame: CGRect, room: CGFloat) -> ClosedRange<CGFloat> {
        let room = max(room, minimumRoom)
        return (frame.minY - room)...(frame.maxY + room)
    }

    /// The band built before the scroll has said what it shows: its top.
    static func top(room: CGFloat) -> ClosedRange<CGFloat> {
        0...(max(room, minimumRoom) * 1.5)
    }

    /// Whether a column `height` tall, in a room as tall as `room`, is
    /// built whole: a few rooms of rows cost less kept than built again
    /// each time a tab far down is gone to, as they were before any were
    /// left out.
    static func whole(height: CGFloat, room: CGFloat) -> Bool {
        height <= max(room, minimumRoom) * 4
    }

    /// Never less room than this is reckoned with: a column just made, or
    /// still as short as its rows, hasn't the window's height yet.
    static let minimumRoom: CGFloat = 400
}

/// What the column's scroll shows, by space, kept apart from the column
/// itself: a scroll moves only what is built (InSight), not the whole column
/// and every space's page drawn with it.
@MainActor
final class RowsInSight: ObservableObject {
    /// A change of space counts even if the scroll shows the same rectangle.
    struct Viewport: Equatable {
        let rect: CGRect
        let space: UUID
    }

    /// The band built for what the scroll last showed (ColumnSight.band),
    /// and the space it showed it in: another space's band is not this
    /// one's.
    @Published private(set) var band: (space: UUID, rows: ClosedRange<CGFloat>)?
    /// How tall the scroll's room is, under the pins, as last measured.
    private(set) var room: CGFloat = 900
    /// What the scroll last showed, and of which space's rows.
    private var seen: Viewport?

    func saw(_ view: Viewport) {
        seen = view
        draw(view, retaining: band?.space == view.space ? band?.rows : nil)
    }

    /// Limit the first drawing to the room under the pins. Until the
    /// column knows it won't fit, the scroll can be as tall as every row.
    private func draw(_ view: Viewport, retaining previous: ClosedRange<CGFloat>?) {
        var shown = view.rect
        shown.size.height = min(shown.height, room)
        let rows = ColumnSight.band(seen: shown, room: room, retaining: previous)
        guard band?.space != view.space || band?.rows != rows else { return }
        // Rows that come with a scroll come at once: they are out of sight,
        // and nothing about them is to be animated.
        Self.still { band = (view.space, rows) }
    }

    /// The room under the pins, measured: it sets the margins and whether
    /// the column is short enough to build whole, so what is built is
    /// worked out again.
    func measured(room: CGFloat) {
        guard room.isFinite, room > 0, room != self.room else { return }
        Self.still {
            objectWillChange.send()
            self.room = room
        }
        if let seen { draw(seen, retaining: nil) }
    }

    /// A change to what is built, with nothing animated.
    private static func still(_ change: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, change)
    }

    /// The tab in front, whose row's neighbours are built (ColumnSight.around):
    /// told apart from the tab in front itself, which changes on the glide
    /// a tab switch is drawn with, so the rows round a tab far down are
    /// built at once, rather than fading in as the column goes there.
    @Published private(set) var front: UUID?

    /// The tab in front is now `id`.
    func follow(_ id: UUID?) {
        guard id != front else { return }
        Self.still { front = id }
    }

    /// What the scroll shows in `space`, for the lines built.
    func seen(in space: UUID, all: Bool, headings: Bool) -> Seen {
        Seen(band: band?.space == space ? band?.rows : nil, room: room, front: front, all: all, headings: headings)
    }

    /// What the scroll shows: the band, nil until it has said; how tall its
    /// room is; the tab in front, whose row's neighbours are built; whether
    /// every line is to be built (VoiceOver), and whether every group's
    /// heading is (keyboard navigation).
    struct Seen {
        let band: ClosedRange<CGFloat>?
        let room: CGFloat
        let front: UUID?
        let all: Bool
        let headings: Bool
    }
}

/// What reaches the column other than the pointer, kept as it changes:
/// VoiceOver, which reads every line, and keyboard navigation, with which
/// Tab goes from one group's heading to the next.
@MainActor
final class ColumnReach: ObservableObject {
    static let shared = ColumnReach()
    @Published private(set) var voiceOver = NSWorkspace.shared.isVoiceOverEnabled
    @Published private(set) var keyboard = NSApplication.shared.isFullKeyboardAccessEnabled
    private var watch: NSKeyValueObservation?
    private var bag = Set<AnyCancellable>()

    private init() {
        watch = NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: [.new]) { [weak self] workspace, _ in
            let now = workspace.isVoiceOverEnabled
            DispatchQueue.main.async {
                guard let self, self.voiceOver != now else { return }
                self.voiceOver = now
            }
        }
        // Keyboard navigation is switched in System Settings, or with ⌃F7,
        // and nothing observes the setting itself: read again as Eden comes
        // back to the front, and when macOS says the keyboard's mode changed.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .merge(with: DistributedNotificationCenter.default()
                .publisher(for: Notification.Name("com.apple.KeyboardUIModeDidChange")))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.readKeyboard() }
            .store(in: &bag)
    }

    private func readKeyboard() {
        let now = NSApplication.shared.isFullKeyboardAccessEnabled
        if keyboard != now { keyboard = now }
    }
}

/// The column's lines built from what its scroll shows: only this is drawn
/// again as the scroll moves.
struct InSight<Content: View>: View {
    @ObservedObject var rows: RowsInSight
    @ObservedObject private var reach = ColumnReach.shared
    let space: UUID
    /// The lines, given what the scroll shows.
    @ViewBuilder let content: (RowsInSight.Seen) -> Content

    var body: some View {
        content(rows.seen(in: space, all: reach.voiceOver, headings: reach.keyboard))
    }
}

/// Where a line of the column starts, in the stack's own space (ColumnPlaces).
struct LineTop: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// Lines each at the top the layout gives it (LineTop), the stack as tall
/// as `height` whatever of it is built: the column, or a group's rows.
struct ColumnPlaces: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let wide = ProposedViewSize(width: bounds.width, height: nil)
        for line in subviews {
            line.place(at: CGPoint(x: bounds.minX, y: bounds.minY + line[LineTop.self]), anchor: .topLeading, proposal: wide)
        }
    }
}

extension View {
    /// Placed at `top` in its ColumnPlaces.
    func lineTop(_ top: CGFloat) -> some View {
        layoutValue(key: LineTop.self, value: top)
    }
}
