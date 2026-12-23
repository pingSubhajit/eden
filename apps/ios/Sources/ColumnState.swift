import EdenCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// What a row of the column is carried as inside Eden, beside the link
    /// any other app is given. Known only to this process, so it needs no
    /// place in Info.plist.
    static let columnCargo = UTType(filenameExtension: "eden-column-cargo", conformingTo: .data) ?? .data
}

/// What the iPad's window remembers of its column besides what the browser
/// does: what is carried over it, which devices are opened in it, the
/// questions its menus ask.
@Observable
final class ColumnState {
    /// Something over a space's column, and where it would land.
    struct Carry: Equatable {
        let cargo: ColumnCargo
        let space: UUID
        /// A link from a page or another app, which has no row yet.
        var isLink = false
        /// Nil while it is over none of the column: its own place kept.
        var place: ColumnPlace?
    }

    var devices = ColumnDevices()
    var showingSpaces = false
    /// Counts the times something in the column sent the reader to the page,
    /// the one already in front among them: a column over the page then goes
    /// (PadBrowser).
    private(set) var picks = 0
    func pick() { picks += 1 }
    private(set) var carry: Carry?
    /// How far the spaces' pages are swiped, counted in pages. Only the
    /// window's ground watches it.
    var swiped: CGFloat?
    var renaming: Tab?
    var asking: PinAsk?
    var askingGroup: GroupAsk?

    /// What a finger has lifted, which may only open its menu: carried once
    /// it comes over the column.
    @ObservationIgnored private var lifted: (cargo: ColumnCargo, space: UUID)?
    /// Folded blocks opened by holding something over them, to be folded
    /// again if it goes somewhere else.
    @ObservationIgnored private var sprung: Set<UUID> = []
    @ObservationIgnored private var spring: (block: UUID, task: Task<Void, Never>)?
    /// How long over a folded block before it opens.
    private static let springs: Duration = .milliseconds(500)

    // MARK: - carrying

    /// What a row gives a drag: its page's address for anywhere, and that it
    /// is a row of this column for the column itself.
    func lift(_ cargo: ColumnCargo, from space: UUID, page: URL?) -> NSItemProvider {
        lifted = (cargo, space)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .columnCargo, visibility: .ownProcess) { done in
            done(Data(), nil)
            return nil
        }
        if let page { provider.registerObject(page as NSURL, visibility: .all) }
        return provider
    }

    /// Something has come over the column of `space`: a row of its own, or a
    /// link. A row of another space's isn't taken: it would need another
    /// sign-in (Move to Space).
    func enter(_ space: UUID, isLink: Bool) -> Bool {
        if isLink {
            if carry?.isLink != true { carry = Carry(cargo: .tab(UUID()), space: space, isLink: true) }
            return true
        }
        guard let lifted, lifted.space == space else { return false }
        if carry?.cargo != lifted.cargo { carry = Carry(cargo: lifted.cargo, space: space) }
        return true
    }

    func aim(at place: ColumnPlace?, in browser: Browser) {
        guard carry != nil, carry?.place != place else { return }
        if place != nil { Feel.cross.play() }
        carry?.place = place
        waitOver(place?.block, in: browser)
    }

    /// It has left the column, still carried. A link has no place here to
    /// go back to, nor a row to say when its drag ends: the blocks it opened
    /// are folded now.
    func leave(in browser: Browser) {
        waitOver(nil, in: browser)
        guard carry?.isLink == true else {
            carry?.place = nil
            return
        }
        foldSprung(keeping: nil, in: browser)
        carry = nil
    }

    /// Put down, or given up.
    func end(in browser: Browser, keeping block: UUID? = nil) {
        spring?.task.cancel()
        spring = nil
        foldSprung(keeping: block, in: browser)
        lifted = nil
        carry = nil
    }

    private func foldSprung(keeping block: UUID?, in browser: Browser) {
        for id in sprung where id != block { browser.foldBlock(id, true) }
        sprung = []
    }

    /// Held over a folded block, it opens to show where the row would go.
    private func waitOver(_ block: UUID?, in browser: Browser) {
        guard spring?.block != block else { return }
        spring?.task.cancel()
        spring = nil
        guard let block, browser.isFolded(block) else { return }
        spring = (block, Task { [weak self] in
            try? await Task.sleep(for: Self.springs)
            guard !Task.isCancelled, let self, carry?.place?.block == block else { return }
            sprung.insert(block)
            browser.foldBlock(block, false)
        })
    }
}

extension Browser {
    func isFolded(_ block: UUID) -> Bool {
        foldedGroups.contains(block) || pins.folders.values.contains { $0.contains { $0.id == block && $0.folded } }
    }
}
