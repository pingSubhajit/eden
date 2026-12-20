import EdenCore
import AppKit
import JavaScriptCore
import SwiftUI
import WebKit
import XCTest
@testable import Eden

@MainActor
final class ShortcutTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "shortcuts-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        Store.settings.removeObject(forKey: "shortcuts")
        Store.settings.removeObject(forKey: "links.peekClick")
    }

    override func tearDown() async throws {
        Store.settings.removeObject(forKey: "shortcuts")
        Store.settings.removeObject(forKey: "links.peekClick")
    }

    func testSpaceKeysCanMoveClearResetAndReload() {
        let store = ShortcutStore()
        let original = KeyCombo("1", command: false, control: true)
        let replacement = KeyCombo("1", option: true)
        XCTAssertEqual(store.customCommand(on: original)?.id, "spaces.1")
        store.assign(replacement, to: "spaces.1")
        XCTAssertNil(store.customCommand(on: original))
        XCTAssertTrue(store.isFreed(original))
        XCTAssertEqual(ShortcutStore().customCommand(on: replacement)?.id, "spaces.1")
        store.clear("spaces.1")
        XCTAssertNil(store.key(for: "spaces.1"))
        XCTAssertNil(ShortcutStore().key(for: "spaces.1"))
        store.reset("spaces.1")
        XCTAssertEqual(store.customCommand(on: original)?.id, "spaces.1")
        XCTAssertFalse(store.anyChanged)
    }

    /// ⌃Tab's switcher on a key of its own, as Arc allows: ⇧ walks back,
    /// its modifiers hold it up, and ⌃Tab can go to another command.
    func testRecentTabsSwitcherCanBeRebound() {
        let store = ShortcutStore()
        let controlTab = KeyCombo("tab", command: false, control: true)
        let back = KeyCombo("tab", command: false, shift: true, control: true)
        XCTAssertEqual(store.key(for: Command.recentTabs), controlTab)
        XCTAssertEqual(KeyCombo.recentSwitch(controlTab, key: controlTab), false)
        XCTAssertEqual(KeyCombo.recentSwitch(back, key: controlTab), true)
        XCTAssertEqual(store.recentHold, .control)

        // Tab with ⌃ or ⌥ is a key to give; alone, with ⇧ or with ⌘ it isn't.
        XCTAssertFalse(KeyCombo.isReserved(controlTab))
        XCTAssertFalse(KeyCombo.isReserved(KeyCombo("tab", command: false, option: true)))
        XCTAssertTrue(KeyCombo.isReserved(KeyCombo("tab", command: false)))
        XCTAssertTrue(KeyCombo.isReserved(KeyCombo("tab", command: false, shift: true)))
        XCTAssertTrue(KeyCombo.isReserved(KeyCombo("tab")))

        let optionE = KeyCombo("e", command: false, option: true)
        store.assign(optionE, to: Command.recentTabs)
        XCTAssertEqual(ShortcutStore().key(for: Command.recentTabs), optionE)
        XCTAssertEqual(KeyCombo.recentSwitch(optionE, key: optionE), false)
        XCTAssertEqual(KeyCombo.recentSwitch(KeyCombo("e", command: false, shift: true, option: true), key: optionE), true)
        XCTAssertNil(KeyCombo.recentSwitch(controlTab, key: optionE))
        XCTAssertEqual(store.recentHold, .option)
        XCTAssertTrue(store.recentHeld([.option, .shift]))
        XCTAssertFalse(store.recentHeld([.control]))
        // ⌃Tab, freed, goes to the page — or to the command it is given.
        XCTAssertTrue(store.isFreed(controlTab))
        store.assign(controlTab, to: "tabs.next")
        XCTAssertEqual(store.customCommand(on: controlTab)?.id, "tabs.next")
        XCTAssertEqual(store.key(for: Command.recentTabs), optionE)
        store.resetAll()
        XCTAssertEqual(store.key(for: Command.recentTabs), controlTab)
    }

    func testConflictsWithSpaceKeysUseExistingReassignmentAndReset() {
        let store = ShortcutStore()
        let original = KeyCombo("2", command: false, control: true)
        XCTAssertFalse(KeyCombo.isReserved(original))
        XCTAssertTrue(KeyCombo.isReserved(KeyCombo("2")))
        XCTAssertTrue(KeyCombo.isReserved(KeyCombo("c")))
        XCTAssertEqual(store.owner(of: original, except: "tabs.next")?.id, "spaces.2")
        store.assign(original, to: "tabs.next")
        XCTAssertNil(store.key(for: "spaces.2"))
        XCTAssertEqual(store.customCommand(on: original)?.id, "tabs.next")
        XCTAssertEqual(ShortcutStore().customCommand(on: original)?.id, "tabs.next")
        store.reset("spaces.2")
        XCTAssertEqual(store.customCommand(on: original)?.id, "spaces.2")
        XCTAssertNil(store.key(for: "tabs.next"))
        XCTAssertEqual(ShortcutStore().customCommand(on: original)?.id, "spaces.2")
        store.resetAll()
        XCTAssertEqual(store.customCommand(on: original)?.id, "spaces.2")
        XCTAssertNil(Store.settings.data(forKey: "shortcuts"))
    }

    func testSpaceKeysReadPhysicalDigitsOnOtherLayouts() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.control], timestamp: 0, windowNumber: 0, context: nil,
            characters: "&", charactersIgnoringModifiers: "&", isARepeat: false, keyCode: 18))
        XCTAssertEqual(KeyCombo(event: event), KeyCombo("1", command: false, control: true))
    }

    func testCommandArrowsMoveTheCaret() {
        XCTAssertTrue(KeyCombo("left").movesCaret)
        XCTAssertTrue(KeyCombo("right", shift: true).movesCaret)
        XCTAssertTrue(KeyCombo("up").movesCaret)
        XCTAssertTrue(KeyCombo("down", shift: true).movesCaret)
        XCTAssertTrue(KeyCombo("left", command: false, option: true).movesCaret)
        XCTAssertTrue(KeyCombo("down", command: false, shift: true, option: true).movesCaret)
        XCTAssertFalse(KeyCombo("left", control: true).movesCaret)
        XCTAssertFalse(KeyCombo("left", option: true).movesCaret)
        XCTAssertFalse(KeyCombo("[").movesCaret)
        XCTAssertFalse(KeyCombo("t").movesCaret)
        XCTAssertFalse(KeyCombo("delete").movesCaret)
    }

    /// Back and Forward set to ⌘← and ⌘→ stay out of a text field. Outside
    /// one they still navigate. The event is handed on, so the field — not
    /// the command — receives it.
    func testReboundArrowsYieldWhileTyping() async throws {
        _ = NSApplication.shared
        ShortcutStore.shared.resetAll()
        let browser = Browser(record: WindowRecord())
        // A window opens with nothing in front: the tab is asked for.
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.show(InternalPage(.history))
        tab.show(InternalPage(.downloads))
        XCTAssertEqual(tab.page?.kind, .downloads)
        XCTAssertTrue(tab.canGoBack)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderBack(nil)
        defer {
            ShortcutStore.shared.resetAll()
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAll()
        }
        var hook: ((NSEvent) -> NSEvent?)?
        for _ in 0..<50 {
            hook = ContentView.keyHooks[ObjectIdentifier(browser)]
            if hook != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(hook)

        ShortcutStore.shared.assign(KeyCombo("left"), to: "tabs.back")
        ShortcutStore.shared.assign(KeyCombo("right"), to: "tabs.forward")

        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 40))
        text.string = "hello"
        window.contentView?.addSubview(text)
        XCTAssertTrue(window.makeFirstResponder(text))

        let inField = try arrow(123, in: window)
        XCTAssertTrue(take(inField) === inField, "⌘← is the field's while it is editing")
        XCTAssertEqual(tab.page?.kind, .downloads)
        let forwardInField = try arrow(124, in: window)
        XCTAssertTrue(take(forwardInField) === forwardInField)
        XCTAssertEqual(tab.page?.kind, .downloads)

        tab.typing = true
        XCTAssertTrue(window.makeFirstResponder(window.contentView))
        let onPage = try arrow(123, in: window)
        XCTAssertTrue(take(onPage) === onPage, "A page's own field keeps ⌘← too")
        XCTAssertEqual(tab.page?.kind, .downloads)

        tab.typing = false
        XCTAssertNil(take(try arrow(123, in: window)))
        XCTAssertEqual(tab.page?.kind, .history)
        tab.typing = true
        let stay = try arrow(124, in: window)
        XCTAssertTrue(take(stay) === stay, "⌘→ stays put while typing")
        XCTAssertEqual(tab.page?.kind, .history)
        tab.typing = false
        XCTAssertNil(take(try arrow(124, in: window)))
        XCTAssertEqual(tab.page?.kind, .downloads)
    }

    /// ⌘V reaches the field that has the keyboard, as a field in Settings
    /// is; ⇧⌘V pastes without formatting there. Not an uneditable one.
    func testPasteShortcutsReachTheFocusedFieldEditor() async throws {
        _ = NSApplication.shared
        ShortcutStore.shared.resetAll()
        let browser = Browser(record: WindowRecord())
        // A window opens with nothing in front: the tab is asked for.
        browser.newTab()
        try XCTUnwrap(browser.active).show(InternalPage(.settings))
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = try XCTUnwrap(window.contentView)
        let hosting = NSHostingView(rootView: ContentView(browser: browser))
        hosting.frame = root.bounds
        root.addSubview(hosting)
        window.orderBack(nil)
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAll()
        }

        let id = ObjectIdentifier(browser)
        for _ in 0..<50 where ContentView.keyHooks[id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(ContentView.keyHooks[id])
        let editor = PasteRecordingEditor(frame: NSRect(x: 0, y: 0, width: 240, height: 40))
        editor.isFieldEditor = true
        root.addSubview(editor)
        XCTAssertTrue(window.makeFirstResponder(editor))

        func key(_ flags: NSEvent.ModifierFlags, _ characters: String) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 9))
        }

        XCTAssertNil(take(try key(.command, "v")))
        XCTAssertEqual(editor.pastes, 1)
        XCTAssertEqual(editor.plainPastes, 0)
        XCTAssertNil(take(try key([.command, .shift], "V")))
        XCTAssertEqual(editor.pastes, 1)
        XCTAssertEqual(editor.plainPastes, 1)

        editor.isEditable = false
        let ignored = try key(.command, "v")
        XCTAssertTrue(take(ignored) === ignored)
        XCTAssertEqual(editor.pastes, 1)
    }

    private final class PasteRecordingEditor: NSTextView {
        var pastes = 0
        var plainPastes = 0

        override func paste(_ sender: Any?) { pastes += 1 }
        override func pasteAsPlainText(_ sender: Any?) { plainPastes += 1 }
    }

    private func arrow(_ code: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
    }

    func testPeekChoicePersistsAndInvalidValueKeepsDefault() {
        XCTAssertEqual(Preferences().peekClick, .shift)
        let prefs = Preferences()
        prefs.peekClick = .optionShift
        XCTAssertEqual(Preferences().peekClick, .optionShift)
        Store.settings.set("not-a-choice", forKey: "links.peekClick")
        XCTAssertEqual(Preferences().peekClick, .shift)
    }

    func testNavigationUsesChosenPeekClickAndKeepsOtherActions() async throws {
        _ = NSApplication.shared
        let server = try LocalDownloadServer()
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        let tab = browser.benchOpen(server.url("page"))
        browser.activeID = tab.id
        let peeks = browser.prefs.peeksLinks, click = browser.prefs.peekClick
        browser.prefs.peeksLinks = true
        defer {
            browser.closePeek()
            browser.closeAll()
            browser.prefs.peeksLinks = peeks
            browser.prefs.peekClick = click
        }
        let target = server.url("destination")

        func policy(_ flags: NSEvent.ModifierFlags, type: WKNavigationType = .linkActivated,
                    download: Bool = false) async -> WKNavigationActionPolicy {
            await withCheckedContinuation { continuation in
                browser.webView(tab.web, decidePolicyFor: LinkAction(target, flags, type, download),
                                preferences: WKWebpagePreferences()) { answer, _ in
                    continuation.resume(returning: answer)
                }
            }
        }

        for choice in PeekClick.allCases where choice.modified {
            browser.prefs.peekClick = choice
            let result = await policy(choice.flags)
            XCTAssertEqual(result, .cancel)
            for _ in 0..<50 where browser.peekTab == nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(browser.peekTab?.address, target)
            browser.closePeek()
        }
        browser.prefs.peekClick = .optionShift
        let ordinary = await policy([])
        XCTAssertEqual(ordinary, Browser.staying(.allow))
        let old = await policy(.shift)
        XCTAssertEqual(old, Browser.staying(.allow))
        let script = await policy([.option, .shift], type: .other)
        XCTAssertEqual(script, Browser.staying(.allow))
        let download = await policy([.option, .shift], download: true)
        XCTAssertEqual(download, .download)
        XCTAssertNil(browser.peekTab)
        let count = browser.tabs.count
        let command = await policy(.command)
        XCTAssertEqual(command, .cancel)
        XCTAssertEqual(browser.tabs.count, count + 1)
        XCTAssertNil(browser.peekTab)
        browser.prefs.peeksLinks = false
        let disabled = await policy([.option, .shift])
        XCTAssertEqual(disabled, Browser.staying(.allow))
        XCTAssertNil(browser.peekTab)

        browser.prefs.peekChoice = .middle
        let plain = await policy([])
        XCTAssertEqual(plain, Browser.staying(.allow), "The middle button has no modifier flags. A plain click must still navigate.")
        XCTAssertNil(browser.peekTab)
    }

    func testMiddleRelayKeepsCommandAndShiftDistinct() throws {
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("""
        var listeners = {}, clicks = [], later = [];
        var location = { protocol: 'https:', href: 'https://example.org/' };
        var window = {
          addEventListener(name, listen) { listeners[name] = listen; },
          webkit: { messageHandlers: { \(MiddleRelay.name): { postMessage(m) { clicks.push(m.click); } } } }
        };
        function setTimeout(f) { later.push(f); }
        function send(button, shift, trusted, cancelled, extra = {}) {
          const link = { tagName: 'A', href: 'https://example.org/page', hasAttribute() { return false; } };
          const event = { button, shiftKey: shift, metaKey: button === 0, isTrusted: trusted, ...extra,
                          composedPath() { return [link]; }, preventDefault() {}, stopImmediatePropagation() {} };
          listeners[button === 1 ? 'auxclick' : 'click'](event);
          event.defaultPrevented = cancelled;
          later.splice(0).forEach(f => f());
        }
        """)
        js.evaluateScript(MiddleRelay.watch)
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript("""
        send(1, false, true, false);
        send(1, true, true, false);
        send(0, false, true, false);
        send(0, true, true, false);
        send(1, false, false, false);
        send(1, false, true, true);
        for (const key of ['metaKey', 'ctrlKey', 'altKey']) send(1, false, true, false, { [key]: true });
        """)
        XCTAssertNil(js.exception?.toString())
        let expected: [Eden.Tab.LinkClick] = [.middle, .shiftMiddle, .command, .shiftCommand,
                                             .modifiedMiddle, .modifiedMiddle, .modifiedMiddle]
        XCTAssertEqual(js.evaluateScript("clicks")?.toArray() as? [String], expected.map(\.rawValue))
    }

    func testOnlyChosenMiddleClickPeeks() throws {
        _ = NSApplication.shared
        let server = try LocalDownloadServer(size: 0)
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        let tab = browser.benchOpen(server.url("page"), shy: true)
        browser.activeID = tab.id
        let peeks = browser.prefs.peeksLinks, click = browser.prefs.peekClick
        defer {
            browser.closeAll()
            browser.prefs.peeksLinks = peeks
            browser.prefs.peekClick = click
        }
        _ = tab.web
        let relay = try XCTUnwrap(tab.onLinkClick)
        let target = server.url("page").appending(queryItems: [.init(name: "link", value: "1")])
        let count = browser.tabs.count
        browser.prefs.peekChoice = .middle
        XCTAssertFalse(browser.middlePeeks(try XCTUnwrap(URL(string: "about:blank")), from: tab))
        tab.popupGesture.record(origin: nil, kind: "middle", mainFrame: true)
        relay(tab, target, .middle)
        let peek = try XCTUnwrap(browser.peekTab)
        XCTAssertTrue(peek.shy)
        XCTAssertEqual(peek.address, target)
        XCTAssertEqual(browser.peekFrom, tab.id)
        XCTAssertEqual(browser.tabs.count, count)
        XCTAssertTrue(tab.popupGesture.spent(), "The page cannot open a second window for this click")
        let next = server.url("page").appending(queryItems: [.init(name: "link", value: "2")])
        peek.onLinkClick?(peek, next, .middle)
        XCTAssertEqual(browser.peekTab?.address, next)
        XCTAssertEqual(browser.peekFrom, tab.id)
        browser.closePeek()

        relay(tab, target, .command)
        XCTAssertNil(browser.peekTab)
        XCTAssertEqual(browser.tabs.count, count + 1)
        XCTAssertTrue(browser.active === tab)
        browser.prefs.peekChoice = .shift
        relay(tab, target, .middle)
        XCTAssertNil(browser.peekTab)
        XCTAssertEqual(browser.tabs.count, count + 2)
        XCTAssertTrue(browser.active === tab)
        browser.prefs.peekChoice = .off
        relay(tab, target, .middle)
        XCTAssertNil(browser.peekTab)
        XCTAssertEqual(browser.tabs.count, count + 3)
        browser.prefs.peekChoice = .middle
        relay(tab, target, .shiftMiddle)
        XCTAssertNil(browser.peekTab)
        XCTAssertEqual(browser.tabs.count, count + 4)
        XCTAssertFalse(browser.active === tab)
        XCTAssertEqual(browser.active?.address, target)
        XCTAssertEqual(browser.active?.shy, true)
    }

    /// An extension's manifest "Ctrl" is ⌘ on a Mac. When Eden has the ⌘
    /// key (Ctrl+Shift+G is ⇧⌘G, Find Previous) the command gets ⌃ in its
    /// place rather than no key.
    func testExtensionKeyFallsBackToControlWhenEdenHasCommand() {
        let store = ShortcutStore()
        let asked = KeyCombo("g", shift: true)
        XCTAssertEqual(store.key(for: "edit.findPrevious"), asked)
        XCTAssertEqual(store.extensionKey(asking: asked), KeyCombo("g", command: false, shift: true, control: true))
        // A key nobody has stays as asked.
        let free = KeyCombo("j", command: false, shift: true, option: true)
        XCTAssertEqual(store.extensionKey(asking: free), free)
        // Both taken: ⌘Space is Eden's, ⌃Space the Mac's.
        XCTAssertNil(store.extensionKey(asking: KeyCombo("space")))
        // A ⌃ key already that the Mac has gets nothing else.
        XCTAssertNil(store.extensionKey(asking: KeyCombo("space", command: false, control: true)))
        // A plain Ctrl+letter (⌘A is the Mac's) never falls back to ⌃A,
        // the text fields' line start.
        XCTAssertNil(store.extensionKey(asking: KeyCombo("a")))
        XCTAssertNil(store.extensionKey(asking: KeyCombo("t")))
        // Moved off Find Previous, ⇧⌘G is the extension's as asked.
        store.assign(KeyCombo("g", shift: true, option: true), to: "edit.findPrevious")
        XCTAssertEqual(store.extensionKey(asking: asked), asked)
        store.reset("edit.findPrevious")
    }
}

private final class LinkAction: WKNavigationAction {
    private let url: URL
    private let flags: NSEvent.ModifierFlags
    private let kind: WKNavigationType
    private let download: Bool

    init(_ url: URL, _ flags: NSEvent.ModifierFlags, _ kind: WKNavigationType, _ download: Bool) {
        self.url = url
        self.flags = flags
        self.kind = kind
        self.download = download
        super.init()
    }

    override var request: URLRequest { URLRequest(url: url) }
    override var navigationType: WKNavigationType { kind }
    override var modifierFlags: NSEvent.ModifierFlags { flags }
    override var buttonNumber: Int { 1 }
    override var targetFrame: WKFrameInfo? { nil }
    override var shouldPerformDownload: Bool { download }
}
