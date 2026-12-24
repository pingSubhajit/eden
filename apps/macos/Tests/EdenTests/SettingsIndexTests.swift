import EdenCore
import XCTest
@testable import Eden

/// Settings' rows (SettingsIndex): merged controls write the keys the two
/// switches did, new defaults reach only keys never touched, and an
/// explicit off on a switch that left Settings stays off.
@MainActor
final class SettingsIndexTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "settings-index-\(getpid())", 1)
        super.setUp()
    }

    private let touched = ["window.glass", "window.glass.pages", "window.glass.style", "window.glass.grain", "window.glass.clear",
                           "tabs.memory", "tabs.pullRequestStatus", "find.center", "sidebar", "manner", "sidebar.settled",
                           "sidebar.icons", "sidebar.foldIcons", "tabs.compact",
                           "toolbar.left", "sidebar.position", "tabs.sleep", SleepPace.key, "float.leave", "float.away",
                           "pins.home", "pins.peek", "links.peek", "links.peekClick", "pages.120", "pages.120.mode",
                           "swipe.history", "links.show", "float.flicks", "spaces", "pins.list", "pins.folders",
                           "search.shift", "search.shiftCustom", "tabs.undoReopens", "commandbar", "links.little",
                           "tabs.newAfterLast", "passwords.apple", "passwords.messages", "passwords.apple.save"]

    private func fresh(_ body: () -> Void) {
        let saved = touched.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        touched.forEach(Store.settings.removeObject(forKey:))
        body()
    }

    func testMemoryAndFindOptionsStartOffAndPersistIndependently() {
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.showsTabMemory)
            XCTAssertFalse(prefs.findCenters)
            prefs.showsTabMemory = true
            XCTAssertTrue(Preferences().showsTabMemory)
            XCTAssertFalse(Preferences().findCenters)
            prefs.findCenters = true
            prefs.showsTabMemory = false
            XCTAssertTrue(Preferences().findCenters)
            XCTAssertFalse(Preferences().showsTabMemory)
            XCTAssertTrue(SettingsIndex.find("ram").contains { $0.id == "tabs.memory" })
            XCTAssertTrue(SettingsIndex.find("find").contains { $0.id == "find.center" })
        }
    }

    func testPullRequestStatusIsOptInAndFindable() {
        fresh {
            let key = "tabs.pullRequestStatus"
            let prefs = Preferences()
            XCTAssertFalse(prefs.showsPullRequestStatus)
            XCTAssertNil(Store.settings.object(forKey: key))
            XCTAssertTrue(SettingsIndex.find("GitHub PR").contains { $0.id == key })
            XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
            XCTAssertEqual(SettingsIndex.values(prefs)[key] as? Bool, true)
            XCTAssertTrue(Preferences().showsPullRequestStatus)
            Store.settings.removeObject(forKey: key)
            prefs.reread()
            XCTAssertFalse(prefs.showsPullRequestStatus)
        }
    }

    func testMessageCodesDefaultOnAndRememberAnExplicitChoice() {
        fresh {
            let prefs = Preferences()
            XCTAssertTrue(prefs.offersMessageCodes)
            XCTAssertNil(Store.settings.object(forKey: "passwords.messages"))
            for term in ["SMS", "iMessage", "OTP"] {
                XCTAssertTrue(SettingsIndex.find(term).contains { $0.id == "passwords.messages" }, term)
            }
            prefs.offersMessageCodes = true
            XCTAssertTrue(Preferences().offersMessageCodes)
            prefs.offersMessageCodes = false
            XCTAssertFalse(Preferences().offersMessageCodes)
        }
    }

    func testApplePasswordSavingIsAnOptInUnderPasswords() throws {
        let id = "passwords.apple.save"
        let row = try XCTUnwrap(SettingsIndex.item(id))
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.savesToApplePasswords)
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
            prefs.applePasswords = true
            if #available(macOS 15.4, *) { XCTAssertTrue(SettingsIndex.applies(row, prefs)) }
            prefs.savesToApplePasswords = true
            XCTAssertTrue(Preferences().savesToApplePasswords)
            XCTAssertEqual(row.page, .passwords)
            XCTAssertEqual(row.parent, "passwords.apple")
            XCTAssertTrue(SettingsIndex.find("save apple passwords").contains { $0.id == id })
        }
    }

    func testIdsAreUniqueAndEveryGroupIsReal() {
        XCTAssertEqual(Set(SettingsIndex.items.map(\.id)).count, SettingsIndex.items.count)
        for item in SettingsIndex.items {
            XCTAssertNotNil(SettingsIndex.group(item.group), item.id)
            XCTAssertLessThanOrEqual(item.detail.count, 90, item.id)
            if let parent = item.parent { XCTAssertNotNil(SettingsIndex.item(parent), item.id) }
        }
    }

    /// A Mac in use before keeps the synced settings' old defaults, written
    /// once where it never chose, so sync stamps nothing over another
    /// device's choice; a fresh install writes nothing and gets the new ones.
    func testSyncedSettingsKeepTheirOldDefaultsOnAMacInUse() {
        let keys = Array(Preferences.syncedBefore.keys) + [Preferences.syncedBeforeKey, "welcomed"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        let store = Store.settings

        keys.forEach(store.removeObject(forKey:))
        Preferences.keepSyncedBefore(in: store)
        XCTAssertNil(store.object(forKey: "search.suggest"), "a fresh install writes nothing")
        store.set(true, forKey: "welcomed")
        Preferences.keepSyncedBefore(in: store)
        XCTAssertNil(store.object(forKey: "quit.confirm"), "once only: not after the welcome either")

        keys.forEach(store.removeObject(forKey:))
        store.set(true, forKey: "welcomed")
        store.set(true, forKey: "search.suggest")
        Preferences.keepSyncedBefore(in: store)
        XCTAssertEqual(store.string(forKey: "glyph"), "letters")
        XCTAssertEqual(store.object(forKey: "quit.confirm") as? Bool, false)
        XCTAssertEqual(store.object(forKey: "search.suggest") as? Bool, true, "a choice made stays")
    }

    func testDefaultsForUntouchedKeys() {
        fresh {
            let prefs = Preferences()
            XCTAssertEqual(prefs.fastPages, .onPower)
            XCTAssertTrue(prefs.holdsHistory)
            XCTAssertEqual(prefs.sleepChoice, .sooner)
            XCTAssertEqual(prefs.floatOwn, .tabs)
            XCTAssertEqual(prefs.peekChoice, .shift)
            // Nothing written just for reading them.
            for key in ["pages.120.mode", "swipe.history"] {
                XCTAssertNil(Store.settings.object(forKey: key), key)
            }
        }
    }

    func testExplicitChoicesStand() {
        fresh {
            Store.settings.set(false, forKey: "pages.120")
            Store.settings.set(false, forKey: "swipe.history")
            Store.settings.set(false, forKey: "links.show")
            Store.settings.set(false, forKey: "float.flicks")
            let prefs = Preferences()
            XCTAssertEqual(prefs.fastPages, .never)
            XCTAssertFalse(prefs.holdsHistory)
            XCTAssertFalse(prefs.showsLinks)
            XCTAssertFalse(prefs.floatFlicks)
            Store.settings.set(true, forKey: "pages.120")
            XCTAssertEqual(Preferences().fastPages, .always)
        }
    }

    func testMergedControlsWriteTheOldKeys() {
        fresh {
            let prefs = Preferences()
            prefs.sidePosition = .right
            XCTAssertEqual(Store.settings.string(forKey: "sidebar.position"), "right")
            prefs.sleepChoice = .never
            XCTAssertEqual(Store.settings.object(forKey: "tabs.sleep") as? Bool, false)
            prefs.sleepChoice = .sooner
            XCTAssertEqual(Store.settings.object(forKey: "tabs.sleep") as? Bool, true)
            XCTAssertEqual(Store.settings.string(forKey: SleepPace.key), "sooner")
            prefs.floatOwn = .tabsOrApps
            XCTAssertEqual(Store.settings.object(forKey: "float.leave") as? Bool, true)
            XCTAssertEqual(Store.settings.object(forKey: "float.away") as? Bool, true)
            prefs.floatOwn = .never
            XCTAssertEqual(Store.settings.object(forKey: "float.leave") as? Bool, false)
            XCTAssertEqual(Store.settings.object(forKey: "float.away") as? Bool, false)
            prefs.peekChoice = .off
            XCTAssertEqual(Store.settings.object(forKey: "links.peek") as? Bool, false)
            prefs.peekChoice = .optionCommand
            XCTAssertEqual(Store.settings.object(forKey: "links.peek") as? Bool, true)
            XCTAssertEqual(Store.settings.string(forKey: "links.peekClick"), "optionCommand")
            XCTAssertTrue(SettingsIndex.find("middle click").contains { $0.id == "links.peek" })
            XCTAssertTrue(SettingsIndex.apply("links.peek", "middle", to: prefs))
            XCTAssertEqual(Preferences().peekChoice, .middle)
            XCTAssertEqual(prefs.peekChoice.title, "Middle-click")
            prefs.peekChoice = .off
            let reopened = Preferences()
            XCTAssertEqual(reopened.peekChoice, .off)
            XCTAssertEqual(reopened.peekClick, .middle)
        }
    }

    func testSetUpLikeArcAndUndo() {
        fresh {
            let prefs = Preferences()
            prefs.sidePosition = .right
            let before = prefs.arcSnapshot
            XCTAssertFalse(prefs.looksLikeArc)
            XCTAssertEqual(prefs.setUpLikeArc(), ["tabs on the left", "Spaces"])
            XCTAssertTrue(prefs.looksLikeArc)
            prefs.restore(before)
            XCTAssertEqual(prefs.sidePosition, .right)
            XCTAssertFalse(prefs.usesSpaces)
        }
    }

    /// Shift-Return's engine (#848): off until picked, kept when picked,
    /// and Off takes the key away again rather than writing an empty one.
    func testShiftEngineOffUntilPicked() {
        fresh {
            XCTAssertNil(Preferences().shiftEngine)
            XCTAssertNil(Store.settings.object(forKey: "search.shift"), "nothing written just for reading it")
            let prefs = Preferences()
            prefs.shiftEngine = .google
            XCTAssertEqual(Store.settings.string(forKey: "search.shift"), "google")
            XCTAssertEqual(Preferences().shiftEngine, .google)
            prefs.shiftEngine = .custom
            prefs.shiftCustom = "https://example.com/?q=%s"
            let again = Preferences()
            XCTAssertEqual(again.shiftEngine, .custom)
            XCTAssertEqual(again.shiftCustom, "https://example.com/?q=%s")
            prefs.shiftEngine = nil
            XCTAssertNil(Store.settings.object(forKey: "search.shift"))
            XCTAssertNil(Preferences().shiftEngine)
            Store.settings.set("not-an-engine", forKey: "search.shift")
            XCTAssertNil(Preferences().shiftEngine, "an unknown name reads as off")
        }
    }

    func testFindByWords() {
        XCTAssertTrue(SettingsIndex.find("vertical tabs").contains { $0.id == "sidebar.position" })
        XCTAssertTrue(SettingsIndex.find("pip").contains { $0.id == "float.own" })
        XCTAssertTrue(SettingsIndex.find("autoplay").contains { $0.id == "media.click" })
        XCTAssertTrue(SettingsIndex.find("spelling").contains { $0.id == "autocorrect" })
        XCTAssertTrue(SettingsIndex.find("split").contains { $0.id == "note.split" })
        XCTAssertTrue(SettingsIndex.find("shift enter").contains { $0.id == "search.shift" })
        XCTAssertTrue(SettingsIndex.find("").isEmpty)
        XCTAssertTrue(SettingsIndex.find("zzzz nothing").isEmpty)
    }
}
