import EdenCore
import Foundation

/// Previous and Next Visited Tab walk the tabs in the order you visited
/// them. Each tab has one place, where you last saw it, so a second press
/// goes further back instead of switching between the same two tabs.
struct TabJumps {
    /// The split survives a pane being closed or moved. If the split
    /// itself goes away, the last page we focused can still be visited.
    private struct Visit {
        let tab: UUID
        let split: UUID?
    }

    private var visits: [Visit] = []
    var trail: [UUID] { visits.map(\.tab) }
    private(set) var index = -1
    static let limit = 100

    /// Landing on the tab found by step keeps the way forward. Going
    /// anywhere else after walking back drops the steps ahead.
    mutating func visit(_ id: UUID, splits: [TabSplit] = []) {
        let split = splits.first { $0.contains(id) }
        let next = Visit(tab: id, split: split?.id)
        func samePlace(_ visit: Visit) -> Bool {
            // A pane can leave a split that still has its own row.
            if let prior = visit.split, splits.contains(where: { $0.id == prior }) {
                return prior == split?.id
            }
            return visit.tab == id || split?.contains(visit.tab) == true
        }
        if visits.indices.contains(index), samePlace(visits[index]) {
            visits[index] = next
            return
        }
        visits.removeSubrange((index + 1)...)
        visits.removeAll(where: samePlace)
        visits.append(next)
        if visits.count > Self.limit { visits.removeFirst() }
        index = visits.count - 1
    }

    /// Two previous stops can now be the same split, even if the join
    /// didn't change focus. Keep the current stop and the last visit to
    /// every other row. Do this on a jump, not on each divider movement.
    private mutating func align(with splits: [TabSplit]) {
        guard visits.indices.contains(index) else { return }
        let live = Set(splits.map(\.id))
        var owner: [UUID: UUID] = [:]
        for split in splits {
            for tab in split.tabs { owner[tab] = split.id }
        }
        var last: [UUID: Int] = [:]
        for i in visits.indices {
            let visit = visits[i]
            let split = visit.split.flatMap { live.contains($0) ? $0 : nil } ?? owner[visit.tab]
            visits[i] = Visit(tab: visit.tab, split: split)
            last[split ?? visit.tab] = i
        }
        let current = visits[index]
        last[current.split ?? current.tab] = index
        let kept = visits.indices.filter { last[visits[$0].split ?? visits[$0].tab] == $0 }
        index = kept.prefix { $0 < index }.count
        visits = kept.map { visits[$0] }
    }

    /// Pass over tabs missing from the row without losing our place if
    /// there's nothing further to go to.
    mutating func step(back: Bool, splits: [TabSplit] = [], usable: (UUID) -> Bool) -> UUID? {
        align(with: splits)
        let direction = back ? -1 : 1
        var at = index + direction
        while visits.indices.contains(at) {
            let visit = visits[at]
            let split = visit.split.flatMap { id in splits.first { $0.id == id } }
            let target = split?.left ?? visit.tab
            if usable(target) {
                index = at
                return target
            }
            at += direction
        }
        return nil
    }
}
