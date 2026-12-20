import AppKit
import EdenCore
import class SwiftUI.NSHostingView
import WebKit
import XCTest
@testable import Eden

@MainActor
final class PaneToolbarTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "pane-toolbars-\(getpid())", 1)
        super.setUp()
    }

    func testOffByDefaultSearchableAndReadAgain() throws {
        let key = "address.paneToolbars"
        let old = Store.settings.object(forKey: key)
        defer { Store.settings.set(old, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.paneToolbars)
        XCTAssertNil(Store.settings.object(forKey: key))
        let row = try XCTUnwrap(SettingsIndex.find("split pane toolbar").first { $0.id == key })
        XCTAssertEqual(row.page, .appearance)
        XCTAssertFalse(row.findOnly)
        XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
        XCTAssertTrue(Preferences().paneToolbars)
        Store.settings.set(false, forKey: key)
        prefs.reread()
        XCTAssertFalse(prefs.paneToolbars)
    }

    private func withSplit(_ body: (Browser, Tab, Tab) async throws -> Void) async rethrows {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.splitView, prefs.paneToolbars)
        defer {
            browser.closeAll()
            (prefs.splitView, prefs.paneToolbars) = saved
        }
        prefs.splitView = true
        prefs.paneToolbars = true
        let left = browser.freshBlankTab()
        left.show(InternalPage(.settings))
        XCTAssertFalse(browser.paneToolbarsShown)
        let right = browser.freshBlankTab()
        right.show(InternalPage(.history))
        browser.pair(right, with: left, onLeft: false)
        XCTAssertTrue(browser.paneToolbarsShown)
        try await body(browser, left, right)
    }

    func testClickAndCommandLEditOnlyTheFocusedPane() async throws {
        try await withSplit { browser, left, right in
            browser.paneAction(.edit, on: left)
            XCTAssertTrue(browser.active === left)
            XCTAssertEqual(browser.typed, "eden://settings")
            XCTAssertTrue(browser.editingPaneAddress(left))
            XCTAssertFalse(browser.editingPaneAddress(right))
            browser.typed = "about:blank#left"
            browser.submit()
            XCTAssertEqual(left.address?.absoluteString, "about:blank#left")
            XCTAssertEqual(right.page, InternalPage(.history))
            XCTAssertFalse(browser.editing)

            browser.focusPane(onLeft: false)
            try XCTUnwrap(Command.named("file.openAddress")).run(browser)
            XCTAssertTrue(browser.editingPaneAddress(right))
            XCTAssertEqual(browser.typed, "eden://history")
            browser.dismiss()
            browser.raiseLaunchField()
            XCTAssertFalse(browser.editingPaneAddress(right), "⌘T keeps the floating field")
            browser.dismiss()
            browser.editFromBar(at: CGRect(x: 8, y: 40, width: 200, height: 36))
            XCTAssertNotNil(browser.barField)
            XCTAssertFalse(browser.editingPaneAddress(right))
        }
    }

    func testOnlyOneEditorTakesKeysAcrossPaneAndSettingChanges() async throws {
        try await withSplit { browser, left, right in
            left.go(to: try XCTUnwrap(URL(string: "about:blank#left")))
            right.go(to: try XCTUnwrap(URL(string: "about:blank#right")))
            let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 840, height: 640),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let content = NSHostingView(rootView: SplitStage(browser: browser))
            content.sizingOptions = []
            window.contentView = content
            window.orderFrontRegardless()
            defer { window.contentView = nil; window.close() }

            @MainActor func fields(_ view: NSView) -> [AddressField.Field] {
                if let field = view as? AddressField.Field { return [field] }
                return view.subviews.flatMap { fields($0) }
            }
            @MainActor func check(_ tab: Tab, toolbar: Bool) async throws {
                for _ in 0..<100 {
                    try await Task.sleep(for: .milliseconds(20))
                    let all = fields(content)
                    guard all.count == 1, let field = all.first,
                          let editor = field.currentEditor() as? NSTextView,
                          editor === window.firstResponder,
                          (field.delegate as? AddressField.Coordinator)?.tab == tab.id else { continue }
                    let rect = field.convert(field.bounds, to: nil)
                    let inRow = rect.midY > content.bounds.height - PaneToolbar.height
                    guard inRow == toolbar else { continue }
                    XCTAssertEqual(rect.midX < content.bounds.midX, tab === left)
                    XCTAssertEqual(editor.string, browser.typed)
                    XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: editor.string.utf16.count))
                    return
                }
                XCTFail("Expected one focused address editor for the requested pane")
            }
            try XCTUnwrap(Command.named("file.openAddress")).run(browser)
            try await check(right, toolbar: true)
            let outgoing = try XCTUnwrap(fields(content).first)
            let delegate = try XCTUnwrap(outgoing.delegate as? AddressField.Coordinator)
            browser.paneAction(.edit, on: left)
            XCTAssertFalse(delegate.owns(outgoing), "the old editor can still get a key before the next draw")
            try await check(left, toolbar: true)
            let draft = "about:blank#" + String(repeating: "a", count: 200)
            browser.typed = draft
            browser.prefs.paneToolbars = false
            try await check(left, toolbar: false)
            XCTAssertEqual(browser.typed, draft)
            browser.prefs.paneToolbars = true
            try await check(left, toolbar: true)
            XCTAssertEqual(browser.typed, draft)
        }
    }

    func testHistoryAndCloseStayOnTheirPage() async throws {
        try await withSplit { browser, left, right in
            XCTAssertNil(left.built)
            browser.focusPane(left)
            browser.lead(to: InternalPage(.downloads))
            XCTAssertTrue(left.canGoBack)
            browser.focusPane(right)
            browser.paneAction(.back, on: left)
            XCTAssertTrue(browser.active === left)
            XCTAssertEqual(left.shownAddress, "eden://settings")
            XCTAssertTrue(left.canGoForward)
            browser.paneAction(.forward, on: left)
            XCTAssertEqual(left.shownAddress, "eden://downloads")
            XCTAssertEqual(right.shownAddress, "eden://history")
            browser.addPaneToSplit()
            let third = try XCTUnwrap(browser.active)
            XCTAssertTrue(third.isBlank)
            XCTAssertTrue(browser.editingPaneAddress(third))
            browser.paneAction(.close, on: right)
            XCTAssertEqual(browser.activeSplit?.tabs, [left.id, third.id])
            XCTAssertTrue(browser.active === third)
            XCTAssertFalse(browser.tabs.contains { $0 === right })
            browser.paneAction(.close, on: third)
            XCTAssertTrue(browser.active === left)
            XCTAssertFalse(browser.paneToolbarsShown)
        }
    }

    func testReloadAndStopIgnoreTheSidebarSelection() async throws {
        try await withSplit { browser, left, right in
            left.go(to: try XCTUnwrap(URL(string: "about:blank#left")))
            right.go(to: try XCTUnwrap(URL(string: "about:blank#right")))
            browser.extendTabSelection(to: left, modifiers: .command)
            XCTAssertEqual(Set(browser.reloadTargets().map(\.id)), [left.id, right.id])
            let before = (left.loadGeneration, right.loadGeneration)
            browser.paneAction(.reload, on: right)
            XCTAssertGreaterThan(right.loadGeneration, before.1)
            XCTAssertEqual(left.loadGeneration, before.0)
            let reloaded = right.loadGeneration
            left.web.loadHTMLString("<p>Loading</p>", baseURL: nil)
            XCTAssertTrue(left.loading)
            let loading = left.loadGeneration
            browser.paneAction(.stop, on: left)
            XCTAssertTrue(browser.active === left)
            XCTAssertGreaterThan(left.loadGeneration, loading)
            XCTAssertEqual(right.loadGeneration, reloaded)
        }
    }

    func testStaleActionsCannotReachAnotherSplitOrPrivateDraft() async throws {
        try await withSplit { browser, left, right in
            let impostor = Tab(id: left.id)
            browser.paneAction(.close, on: impostor)
            XCTAssertTrue(browser.tabs.contains { $0 === left })
            browser.newShyTab()
            let first = try XCTUnwrap(browser.active)
            first.restore(url: try XCTUnwrap(URL(string: "https://user:secret@example.test/path")), title: "Private")
            browser.startSplit()
            let blank = try XCTUnwrap(browser.active)
            XCTAssertTrue(blank.shy)
            XCTAssertTrue(blank.store === first.store)
            browser.paneAction(.edit, on: first)
            XCTAssertEqual(first.shownAddress, "https://example.test/path")
            XCTAssertEqual(browser.typed, first.shownAddress)
            XCTAssertNil(browser.engineQuestion(for: "coffee"))
            browser.typed = "private draft"
            browser.paneAction(.edit, on: left)
            browser.paneAction(.close, on: right)
            XCTAssertTrue(browser.active === first)
            XCTAssertEqual(browser.typed, "private draft")
            XCTAssertTrue(browser.tabs.contains { $0 === right })
        }
    }

    func testHoverButtonsAreOptionalAndSeparateFromToolbars() throws {
        let key = "split.controls"
        let old = Store.settings.object(forKey: key)
        defer { Store.settings.set(old, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        let bars = prefs.paneToolbars
        XCTAssertFalse(prefs.splitControls)
        let row = try XCTUnwrap(SettingsIndex.find("hover").first { $0.id == key })
        XCTAssertEqual(row.page, .appearance)
        XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
        XCTAssertTrue(Preferences().splitControls)
        XCTAssertEqual(prefs.paneToolbars, bars)
        Store.settings.set(false, forKey: key)
        prefs.reread()
        XCTAssertFalse(prefs.splitControls)
    }

    func testStackedPagesEachLeaveRoomForTheirToolbarAndResizeOnlyInTheirColumn() throws {
        _ = NSApplication.shared
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1007, height: 607))
        let container = NSView(frame: stage.frame)
        container.addSubview(stage)
        let tabs = (0..<3).map { _ in Tab(bench: true) }
        let split = TabSplit(tabs: tabs.map(\.id), lanes: [1, 2])
        stage.paneHead = PaneToolbar.height
        stage.show(tabs, split: split, focused: tabs[2].id)
        stage.layoutSubtreeIfNeeded()
        let head = Double(PaneToolbar.height)
        XCTAssertEqual(stage.pageFrames, [[0, head, 500, 607 - head],
                                          [507, head, 500, 300 - head],
                                          [507, 307 + head, 500, 300 - head]])
        let address = stage.convert(CGPoint(x: 750, y: 307 + PaneToolbar.height / 2), to: container)
        XCTAssertNil(stage.hitTest(address))
        var saved: [Double]?
        stage.onCommit = { id, sizes, across in
            XCTAssertEqual(id, split.id)
            XCTAssertEqual(sizes, [0.5, 0.5])
            saved = across
        }
        stage.dragDivider(1, to: CGPoint(x: 750, y: 403.5))
        let shares = try XCTUnwrap(saved)
        XCTAssertEqual(shares.count, 3)
        XCTAssertEqual(shares[0], 1)
        XCTAssertEqual(shares[1], 2.0 / 3, accuracy: 0.001)
        XCTAssertEqual(shares[2], 1.0 / 3, accuracy: 0.001)
    }

    func testFourPagesLeaveRoomForFindAndCollapseWithoutGaps() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1200, height: 500))
        let container = NSView(frame: stage.frame)
        container.addSubview(stage)
        let tabs = (0..<4).map { _ in Tab(bench: true) }
        let split = TabSplit(tabs: tabs.map(\.id), focused: tabs[2].id)
        stage.corner = Metrics.cardRadius
        stage.paneHead = PaneToolbar.height
        stage.show(tabs, split: split, focused: tabs[2].id)
        stage.showFind(browser)
        stage.layoutSubtreeIfNeeded()
        let slots = stage.subviews.compactMap { $0 as? StageView }.sorted { $0.frame.minX < $1.frame.minX }
        let find = try XCTUnwrap(stage.subviews.first { $0 is NSHostingView<FindBar> })
        XCTAssertEqual(slots.count, 4)
        XCTAssertEqual(stage.dividerFrames.count, 3)
        let row = stage.convert(CGPoint(x: 150, y: PaneToolbar.height / 2), to: container)
        XCTAssertNil(stage.hitTest(row), "the native stage must leave the address to SwiftUI")
        let divider = try XCTUnwrap(stage.subviews.first { $0 is PaneDivider && !$0.isHidden })
        let gap = stage.convert(CGPoint(x: divider.frame.midX, y: PaneToolbar.height / 2), to: container)
        XCTAssertTrue(stage.hitTest(gap) === divider)
        for slot in slots {
            XCTAssertEqual(slot.frame.minY, PaneToolbar.height)
            XCTAssertEqual(slot.frame.maxY, stage.bounds.height)
        }
        XCTAssertEqual(find.frame.minY, PaneToolbar.height)
        let focused = try XCTUnwrap(slots.dropFirst(2).first)
        XCTAssertEqual(find.frame.maxX, focused.frame.maxX)
        stage.frame.size.width = 750
        stage.layoutSubtreeIfNeeded()
        XCTAssertEqual(slots.filter { !$0.isHidden }.map(\.frame), [stage.bounds])
        stage.frame.size.width = 1200
        stage.immersedID = tabs[1].id
        stage.layoutSubtreeIfNeeded()
        XCTAssertEqual(slots.filter { !$0.isHidden }.map(\.frame), [stage.bounds])
        stage.immersedID = nil
        stage.paneHead = 0
        stage.layoutSubtreeIfNeeded()
        XCTAssertTrue(slots.allSatisfy { !$0.isHidden && $0.frame.minY == 0 })
        XCTAssertEqual(find.frame.minY, 0)
    }
}
