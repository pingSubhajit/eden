import EdenCore
import Foundation

// Tabs that close themselves, as in Arc.
//
// Everything you open is for now, unless you say it is for keeping. A tab you
// haven't looked at for twelve hours (or a day, a week, a month: Settings ›
// Tabs) closes the way ⌘W would close it: ⇧⌘T and History › Recently Closed
// bring it back while it is recent, History › Archived Tabs… for a month
// (Archive.swift), and History has its page for good. What stays is what
// you said to keep: a pinned tab, a tab you named, a tab in a group, or a
// site explicitly kept awake from its card.
//
// The time counts from when you last left the tab, or let go of it (unpinned,
// ungrouped, unnamed: Tab.letGo), and goes on counting while Eden is quit:
// the session file carries both (Session.Entry.touched, .letGo).
// Without that, yesterday's tabs would come back each morning as if just
// looked at, and a browser quit every night would never close a thing.
//
// Nothing is closed from under you. The page on screen stays, and so does one
// busy the way a tab kept awake is (Browser.busy): playing, on a call,
// downloading, asking something, or holding something typed and not sent. A
// private tab stays too: nothing could bring it back. A Split View pair goes
// whole or not at all, since half of one left behind has no reason to be there:
// both halves are asked about anything typed before either closes.
//
// Never, unless chosen.

extension Browser {
    /// How long a tab is left before it closes, nil when tabs never do.
    /// `close.after` in seconds stands in for the chosen time, for the tests.
    var closeAfter: TimeInterval? {
        guard let chosen = prefs.tabLife.interval else { return nil }
        let set = Store.settings.double(forKey: "close.after")
        return set > 0 ? set : chosen
    }

    /// Why a tab stays open however long it is left, nil when nothing keeps
    /// it. The clock is the caller's business, as with `awake(because:)`.
    func stays(because tab: Tab) -> String? {
        if visibleTabIDs.contains(tab.id) { return "on screen" }
        if tab.pin != nil { return "pinned" }
        if tab.name != nil { return "named" }
        if tab.groupID != nil { return "in a group" }
        if tab.shy { return "private" }
        if tab.bench { return "a bench tab" }
        // Holds nothing and costs nothing; closing the last one would close
        // the window.
        if tab.isBlank { return "blank" }
        return busy(tab)
    }

    /// Every tab left alone past its time, in this space's row and the
    /// others'. At launch, and then with each look for tabs to sleep.
    func closeLeftAlone() {
        guard let wait = closeAfter else { return }
        let since = Date().addingTimeInterval(-wait)
        let due = (tabs + parkedTabs).filter { $0.leftSince <= since && stays(because: $0) == nil }
        let going = Set(due.map(\.id))
        let pairs = splits + parked.values.flatMap(\.splits)
        var taken = Set<Tab.ID>()
        for tab in due where !taken.contains(tab.id) {
            // A pair is one: both halves due, or neither goes.
            let pair = pairs.first { $0.contains(tab.id) }
            guard pair?.tabs.allSatisfy(going.contains) ?? true else { continue }
            let together = pair.map { pair in due.filter { pair.contains($0.id) } } ?? [tab]
            taken.formUnion(together.map(\.id))
            retire(together, since: since)
        }
    }

    /// Asks each page, and its peek, whether it holds something typed, as
    /// sleeping does, one after another, and closes them all only when none
    /// does. Then it looks again: you may have gone back to one while they
    /// answered.
    private func retire(_ together: [Tab], since: Date, asked: Int = 0) {
        guard asked == together.count else {
            holdsTyped(together[asked]) { [weak self] typed in
                guard let self, typed == nil else { return }
                self.retire(together, since: since, asked: asked + 1)
            }
            return
        }
        guard closeAfter != nil,
              together.allSatisfy({ $0.leftSince <= since && stays(because: $0) == nil }) else { return }
        for tab in together {
            archive(tab)
            if tabs.contains(where: { $0 === tab }) {
                close(tab)
            } else {
                closeParked(tab)
            }
        }
    }

    /// The tabs showing these pages (by History.identity) closed, in this
    /// space's row and the others': asked from another device's list of
    /// this Mac's tabs (Sync.askToClose). Closed as ⌘W closes them — a pin
    /// put down, ⇧⌘T bringing one back — never a private one, which no
    /// other device was shown.
    func closeAsked(_ pages: Set<String>) {
        let asked = { (tab: Tab) -> Bool in
            guard !tab.shy, !tab.bench, let url = Continuity.page(tab.restAddress) else { return false }
            // A pin at its home isn't in the list the other device had.
            if tab.isHome(url) { return false }
            return pages.contains(History.identity(for: url))
        }
        for tab in tabs.filter(asked) { close(tab) }
        for tab in parkedTabs.filter(asked) { closeParked(tab) }
    }

    /// A page another device sent here (Sync.askToOpen there): opened
    /// behind the page in front, loading once it is gone to, in the space
    /// it was in there when this Mac has it — moved there as Move to Space
    /// moves a tab. Nothing when it is open here already.
    func openSent(_ page: DeviceTabs.Page) {
        guard let url = URL(string: page.url) else { return }
        let identity = History.identity(for: url)
        guard !openHere.contains(identity) else { return }
        let tab = open(url, foreground: false, mayWait: true, loose: true)
        if let space = page.space, space != spaceID, spaces.contains(where: { $0.id == space }) {
            move(tab, toSpace: space)
        }
    }

    /// A tab of a space not on screen: out of its row, and the row written.
    /// It isn't offered to ⇧⌘T, which would reopen it in the space on screen
    /// with that space's sign-ins; History still has it.
    private func closeParked(_ tab: Tab) {
        guard let space = parked.first(where: { $0.value.tabs.contains { $0 === tab } })?.key,
              var row = parked[space] else { return }
        row.tabs.removeAll { $0 === tab }
        row.splits = row.splits.filter { Browser.holds($0, in: row.tabs) }
        // The first loose tab there comes to the front, or nothing does:
        // never a pin you weren't on, and no tab made for it.
        if row.active == tab.id {
            row.active = row.tabs.first { $0.pin == nil }?.id
        }
        tab.close()
        parked[space] = row
        // Now: going to that space reads its file when the row is empty.
        writeSession(now: true, space: space, row: row)
    }
}
