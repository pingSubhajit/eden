import EdenCore
import Foundation
import Testing
@testable import Eden

/// What this device syncs with the Mac (Syncing): bookmarks as the Mac's
/// tree, kept as the backup they are, and the settings as the Mac's own items, the same keys and JSON.
@MainActor
struct SyncingTests {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("bookmarks-\(UUID().uuidString).json")

    private func freshDefaults() -> UserDefaults {
        let name = "eden-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func theMacsFoldersArriveWholeAndGoBackTheSame() throws {
        let docs = Bookmark.site("Docs", try #require(URL(string: "https://docs.example/")))
        let news = Bookmark.site("News", try #require(URL(string: "https://news.example/")))
        let tree = [Bookmark.folder("Work", [docs]), news]
        let store = BookmarkStore(file: file)
        store.adopt(SyncItems.applyBookmarks(SyncItems.bookmarks(tree)))
        #expect(store.roots == tree, "the folder kept as the Mac has it")
        #expect(SyncItems.applyBookmarks(SyncItems.bookmarks(store.roots)) == store.roots)
    }

    @Test func theSettingsAreTheMacsItems() {
        let settings = Settings(store: freshDefaults())
        settings.engine = .kagi
        settings.blocks = false
        settings.suggestions = false
        let items = settings.syncItems
        #expect(items["set:search.suggest"] == "false")
        #expect(items["set:search.engine"] == "\"kagi\"")
        #expect(items["set:shield"] == "false")
        #expect(Set(items.keys) == Settings.synced)
        #expect(Settings.synced.isSubset(of: Set(SyncItems.knownSettings.map { "set:" + $0 })),
                "keys the Mac knows, so neither deletes the other's")
    }

    @Test func suggestionsKeepLocalChoicesUntilAnAgreementArrives() {
        let defaults = freshDefaults()
        defaults.set(Data(#"{"suggestions":false,"lockPrivate":true}"#.utf8), forKey: "phone.options")
        let settings = Settings(store: defaults)
        settings.phone.showReload = false
        #expect(!Settings(store: defaults).suggestions)
        #expect(settings.syncItems["set:search.suggest"] == nil)
        var changes = 0
        settings.changed = { changes += 1 }
        settings.applySynced(["set:search.suggest": "true"])
        #expect(settings.suggestions && Settings(store: defaults).suggestions)
        settings.applySynced(["set:search.suggest": "true"])
        settings.applySynced(["set:search.suggest": "invalid"])
        #expect(settings.suggestions && changes == 1)
        settings.suggestions = false
        #expect(changes == 2)
        #expect(defaults.object(forKey: "search.suggest") as? Bool == false)
        #expect(settings.phone.lockPrivate)
    }

    @Test func settingsFromTheMacAreTakenAndTold() {
        let settings = Settings(store: freshDefaults())
        var told = 0
        settings.changed = { told += 1 }
        settings.applySynced(["set:search.engine": "\"custom\"", "set:search.custom": "\"https://find.example/?q=%s\"",
                              "set:shield": "false", "set:look": "\"dark\""])
        #expect(settings.engine == .custom)
        #expect(settings.searchTemplate == "https://find.example/?q=%s")
        #expect(settings.blocks == false)
        #expect(told == 3)
        settings.applySynced(settings.syncItems)
        #expect(told == 3, "the same again changes nothing")
    }

    @Test func aCustomEngineWithoutItsAddressSearchesTheStandardOne() {
        let settings = Settings(store: freshDefaults())
        settings.engine = .custom
        #expect(settings.searchTemplate == Engine.standard.template(custom: ""))
    }

    @Test func readingModeAsksForMarkdownCopiesOnlyOnceTurnedOn() {
        let store = freshDefaults()
        let settings = Settings(store: store)
        #expect(!settings.readsTwins)
        settings.readsTwins = true
        #expect(Settings(store: store).readsTwins, "kept under the Mac's own key")
        #expect(store.bool(forKey: "reader.twins"))
    }

    @Test func syncIsOnUnlessTurnedOffButNeverInATestRun() {
        #expect(Settings(store: freshDefaults()).syncs)
        #expect(!Syncing.possible)
    }
}
