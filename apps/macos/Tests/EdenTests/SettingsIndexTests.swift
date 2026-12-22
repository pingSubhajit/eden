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

    func testGlassIsOptInAndFollowsSettingsChanges() {
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.glass)
            XCTAssertFalse(prefs.glassPages)
            XCTAssertEqual(prefs.glassStyle, .frosted)
            XCTAssertEqual(prefs.glassClear, 0.5)
            XCTAssertEqual(prefs.glassGrain, 0.2)
            prefs.glassPages = true
            prefs.glassStyle = .liquid
            prefs.glassGrain = 0.4
            prefs.glassClear = 0.8
            let saved = Preferences()
            XCTAssertFalse(saved.glass)
            XCTAssertTrue(saved.glassPages)
            XCTAssertEqual(saved.glassStyle, .liquid)
            XCTAssertEqual(saved.glassGrain, 0.4)
            XCTAssertEqual(saved.glassClear, 0.8)
            Store.settings.set(true, forKey: "window.glass")
            Store.settings.set(false, forKey: "window.glass.pages")
            Store.settings.set(-1.0, forKey: "window.glass.grain")
            Store.settings.set(2.0, forKey: "window.glass.clear")
            Store.settings.set("future", forKey: "window.glass.style")
            prefs.reread()
            XCTAssertTrue(prefs.glass)
            XCTAssertFalse(prefs.glassPages)
            XCTAssertEqual(prefs.glassGrain, 0)
            XCTAssertEqual(prefs.glassClear, 1)
            XCTAssertEqual(prefs.glassStyle, .liquid)
            XCTAssertEqual(Preferences().glassStyle, .frosted)
            Store.settings.removeObject(forKey: "window.glass.style")
            prefs.reread()
            XCTAssertEqual(prefs.glassStyle, .frosted)
        }
    }

    func testGlassLinesDimmedSayWhatTheyNeed() throws {
        let pages = try XCTUnwrap(SettingsIndex.item("window.glass.pages"))
        let style = try XCTUnwrap(SettingsIndex.item("window.glass.style"))
        let amounts = try ["window.glass.clear", "window.glass.grain"].map { try XCTUnwrap(SettingsIndex.item($0)) }
        XCTAssertTrue(SettingsIndex.find("transparent page").contains { $0.id == pages.id })
        XCTAssertTrue(SettingsIndex.find("grain").contains { $0.id == "window.glass.grain" })
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(SettingsIndex.applies(pages, prefs))
            XCTAssertFalse(SettingsIndex.applies(style, prefs))
            for row in amounts {
                prefs.usesSpaces = true
                prefs.glass = false
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with Glass on, in Appearance › Window")
                prefs.glass = true
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                XCTAssertTrue(SettingsIndex.needs(row, prefs).contains("Colour"))
                prefs.usesSpaces = false
                XCTAssertTrue(SettingsIndex.applies(row, prefs))
            }
            XCTAssertTrue(SettingsIndex.applies(pages, prefs))
            XCTAssertEqual(SettingsIndex.applies(style, prefs), GlassStyle.liquidAvailable)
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

    func testOldSectionNames() {
        XCTAssertEqual(SettingsPanel.Page.named("shortcuts"), .keyboard)
        XCTAssertEqual(SettingsPanel.Page.named("downloads"), .general)
        XCTAssertEqual(SettingsPanel.Page.named("privacy"), .privacy)
    }

    /// Eden comes with the owner's own settings (23 Nov 2026): every one of
    /// these is what a fresh install starts with, nothing written to read it.
    func testEdenComesWithTheOwnersSettings() {
        let keys = ["sidebar.player", "handoff", "float.minimize", "float.style", "reader.follows",
                    "inspector.chrome", Motion.lightKey, Preferences.confirmQuitKey, "search.suggest",
                    "sidebar.roomy", "glyph", "tabs.give", "tabs.popupWindows", "tabs.closeGoesBack",
                    "tabs.frontBeside", "tabs.reading", SleepPace.key]
        let saved = (keys + [Preferences.syncedBeforeKey]).map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        // As a fresh install has it once its first launch is past.
        Store.settings.set(true, forKey: Preferences.syncedBeforeKey)
        let prefs = Preferences()
        XCTAssertTrue(prefs.showsPlayer)
        XCTAssertTrue(prefs.handsOff)
        XCTAssertTrue(prefs.floatMinimizes)
        XCTAssertEqual(prefs.floatStyle, .system)
        XCTAssertTrue(prefs.readerFollowsLook)
        XCTAssertTrue(prefs.inspectorChrome)
        XCTAssertTrue(prefs.lightMotion)
        XCTAssertTrue(prefs.confirmsQuit)
        XCTAssertTrue(prefs.engineSuggests)
        XCTAssertTrue(prefs.roomyTabs)
        XCTAssertEqual(prefs.glyph, .icons)
        XCTAssertTrue(prefs.tabsGive)
        XCTAssertTrue(prefs.popupWindows)
        XCTAssertTrue(prefs.closeGoesBack)
        XCTAssertTrue(prefs.frontLinksBeside)
        XCTAssertTrue(prefs.showsReading)
        XCTAssertEqual(prefs.sleepPace, .sooner)
        XCTAssertEqual(Reader.look, .system, "reading mode follows the window")
        XCTAssertTrue(NativePiP.chosen)
        for key in keys { XCTAssertNil(Store.settings.object(forKey: key), "nothing written for \(key)") }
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

    /// Pinned rows, their folders and pins keeping their site are always
    /// on (#6): their switches leave Settings, and what they kept goes.
    func testPinSwitchesAreGone() {
        fresh {
            for key in ["pins.list", "pins.folders", "pins.home", "pins.peek"] { Store.settings.set(false, forKey: key) }
            _ = Preferences()
            for key in ["pins.list", "pins.folders", "pins.home", "pins.peek"] {
                XCTAssertNil(Store.settings.object(forKey: key), key)
            }
            for id in ["pins.list", "pins.folders", "pins.keep"] { XCTAssertNil(SettingsIndex.item(id), id) }
        }
    }

    /// The tabs are only ever down a side, with their titles (#27): what
    /// the tabs across the top, the column as icons only and their switches
    /// kept goes at launch, their rows leave Settings, and the side is the
    /// one choice left, on the left until asked otherwise.
    func testOnlyTheSidebarIsLeft() {
        fresh {
            let gone = ["sidebar", "manner", "sidebar.settled", "sidebar.icons", "sidebar.foldIcons",
                        "tabs.compact", "toolbar.left"]
            Store.settings.set(false, forKey: "sidebar")
            Store.settings.set("top", forKey: "manner")
            for key in gone.dropFirst(2) { Store.settings.set(true, forKey: key) }
            let prefs = Preferences()
            for key in gone { XCTAssertNil(Store.settings.object(forKey: key), key) }
            XCTAssertEqual(prefs.sidePosition, .left)
            for id in ["tabs.layout", "sidebar.foldIcons", "toolbar.left", "tabs.compact"] {
                XCTAssertNil(SettingsIndex.item(id), id)
            }
            XCTAssertNotNil(SettingsIndex.item("sidebar.position"))
            XCTAssertTrue(SettingsIndex.apply("sidebar.position", "right", to: prefs))
            XCTAssertEqual(prefs.sidePosition, .right)
            XCTAssertFalse(SettingsIndex.apply("sidebar.position", "top", to: prefs))
        }
    }

    /// One behaviour for everyone (#41): ⌘Z no longer reopens a tab, the
    /// address field always knows Eden's commands, and links from other
    /// apps always open in a small window. Their rows leave Settings, and
    /// what they kept goes at launch, whichever way it was set.
    func testRetiredSwitchesAreGone() {
        fresh {
            let gone = ["tabs.undoReopens", "commandbar", "links.little"]
            for key in gone { Store.settings.set(true, forKey: key) }
            _ = Preferences()
            for key in gone { XCTAssertNil(Store.settings.object(forKey: key), key) }
            for key in gone { Store.settings.set(false, forKey: key) }
            _ = Preferences()
            for key in gone { XCTAssertNil(Store.settings.object(forKey: key), key) }
            for id in gone { XCTAssertNil(SettingsIndex.item(id), id) }
            XCTAssertNil(SettingsIndex.item("links.little.tabs")?.parent, "its own row now, no switch above it")
            XCTAssertTrue(SettingsIndex.find("small window").contains { $0.id == "links.little.tabs" })
        }
    }

    /// A close never makes a new tab: the switch that left one after the
    /// last tab closed means nothing now. Its row leaves Settings, and what
    /// it kept goes at launch, whichever way it was set.
    func testNewTabAfterLastIsGone() {
        fresh {
            for on in [true, false] {
                Store.settings.set(on, forKey: "tabs.newAfterLast")
                _ = Preferences()
                XCTAssertNil(Store.settings.object(forKey: "tabs.newAfterLast"))
            }
            XCTAssertNil(SettingsIndex.item("tabs.newAfterLast"))
            XCTAssertFalse(SettingsIndex.find("last tab").contains { $0.id == "tabs.newAfterLast" })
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
