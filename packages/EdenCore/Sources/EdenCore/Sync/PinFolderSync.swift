import CryptoKit
import Foundation

// When a device may speak for the folders of pinned rows (SyncItems'
// folder items), the same rule on the Mac, iPhone and iPad.
//
// A device that speaks for an item deletes it everywhere when its stores no
// longer hold it. For the folders that is only safe while its stores hold
// what every device last agreed, and there are many ways they can fall
// behind: an Eden from before folders synced carried them without taking
// them in; a projection that build left unfinished; a folders file lost or
// that won't read; an earlier build run in between, moving what was agreed
// on without the folders file following. So a device keeps, each time it
// has taken the folders in, a fingerprint of the folder items agreed then
// (`digest`). While what is agreed matches it, its folders are in step and
// it speaks for them. Otherwise it sends the folder items exactly as agreed
// (`snapshot`), so nothing it holds reads as an edit and nothing it lacks as
// a deletion, and takes them in again, its own kept beside them
// (SyncItems.keepingOwnFolders as it is given anything, takeInFolders at the
// end of a pass), before it keeps a new fingerprint.
//
// Even in step, an item is spoken for only while what it hangs on is agreed
// too, as a fetch can bring it a page before that, and a device can't hold
// it before then: a folder and the folders' order only while their space is,
// and the folder a row is in only while the row's pin, its space, and the
// folder in that same space are.

public struct PinFolderSync: Sendable {
    /// This device's folders are those it last took in.
    public let inStep: Bool
    /// The spaces agreed, by id.
    private let spaces: Set<String>
    /// Each row of a space's own agreed, and its space.
    private let pinSpace: [String: String]
    /// A title may arrive before its pin, or the pin before its space.
    private let titlePins: Set<String>
    private let pinLists: Set<String>
    /// Each folder agreed, and its space.
    private let folderSpace: [String: String]

    /// `agreed`: what the scope was last given. `kept`: the fingerprint
    /// kept when it last took the folders in; nil if it never has, or its
    /// folders were lost since. A pin can also belong to a space made
    /// here since that pass (localSpaces).
    public init(agreed: [String: String], kept: String?, localSpaces: [UUID] = []) {
        inStep = kept == PinFolderSync.digest(agreed)
        var spaces = Set<String>(), pinSpace: [String: String] = [:], folderSpace: [String: String] = [:]
        var shared = Set<String>(), pins: [(id: String, space: String)] = []
        // Only what this build reads and holds counts as agreed: a newer
        // Eden's pin, folder or space it carries is nothing it can hold a
        // row or a folder in. Every pin can have a title, but only a
        // space's own row can have a folder.
        for (key, text) in agreed where key.hasPrefix("space:") || key.hasPrefix("pin:") || key.hasPrefix("folder:") {
            let parts = key.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            switch (parts.first, parts.count) {
            case ("space", 2) where UUID(uuidString: parts[1]) != nil && SyncMerge.value(SyncedSpace.self, text) != nil:
                spaces.insert(parts[1])
            case ("pin", 3):
                if parts[1] == SyncItems.sharedSpace { shared.insert(parts[2]) }
                guard UUID(uuidString: parts[2]) != nil, let pin = SyncMerge.value(SyncedPin.self, text) else { continue }
                pins.append((parts[2], parts[1]))
                if pin.listed == true { pinSpace[parts[2]] = parts[1] }
            case ("folder", 3) where UUID(uuidString: parts[2]) != nil && SyncMerge.value(SyncedPinFolder.self, text) != nil:
                folderSpace[parts[2]] = parts[1]
            default: break
            }
        }
        self.spaces = spaces
        let lists = spaces.union(localSpaces.map(\.uuidString)).union([SyncItems.sharedSpace])
        self.pinLists = lists
        self.titlePins = Set(pins.compactMap { lists.contains($0.space) ? $0.id : nil })
        self.pinSpace = pinSpace.filter { !shared.contains($0.key) }
        self.folderSpace = folderSpace
    }

    /// The fingerprint of the folder items among `items`.
    public static func digest(_ items: [String: String]) -> String {
        var hash = SHA256()
        for (key, text) in items.filter({ SyncItems.isPinFolderItem($0.key) }).sorted(by: { $0.key < $1.key }) {
            hash.update(data: Data((key + "\u{0}" + text + "\u{0}").utf8))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// What the device sends: its items as they are while in step; else its
    /// folder items replaced by those agreed.
    public func snapshot(_ items: [String: String], agreed: [String: String]) -> [String: String] {
        guard !inStep else { return items }
        var out = items.filter { !SyncItems.isPinFolderItem($0.key) }
        for (key, text) in agreed where SyncItems.isPinFolderItem(key) { out[key] = text }
        return out
    }

    /// Pins don't depend on the folders being in step. They do need a
    /// space, unless shared. Count an agreed space even after it was
    /// deleted here, so the deletion still takes its pins with it.
    public func ownsPin(_ key: String, _ text: String) -> Bool {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, SyncItems.understood(key, text) else { return false }
        switch parts[0] {
        case "pin": return pinLists.contains(parts[1]) && UUID(uuidString: parts[2]) != nil
        case "order": return parts[1] == "pins" && pinLists.contains(parts[2])
        case "title": return parts[1] == "pin" && titlePins.contains(parts[2])
        default: return false
        }
    }

    /// Whether the device speaks for a folder item: in step, one this build
    /// reads, and with what it hangs on agreed.
    public func owns(_ key: String, _ text: String) -> Bool {
        guard inStep, SyncItems.understood(key, text) else { return false }
        let parts = key.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch (parts.first, parts.count) {
        case ("folder", 3):
            return spaces.contains(parts[1]) && UUID(uuidString: parts[2]) != nil
        case ("folderorder", 2):
            return spaces.contains(parts[1])
        case ("infolder", 2):
            guard let space = pinSpace[parts[1]], spaces.contains(space),
                  let folder = SyncMerge.value(String.self, text) else { return false }
            return folderSpace[folder] == space
        default:
            return false
        }
    }
}
