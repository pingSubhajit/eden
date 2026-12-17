import XCTest
@testable import EdenCore

/// Bookmarks brought in as pinned rows, those at the top in a folder named
/// Bookmarks and each folder's in a folder of its name (BookmarkPins): each
/// once, a page pinned already not again, and the same rows and folders on
/// every device that brings them.
final class BookmarkPinsTests: XCTestCase {
    private func site(_ title: String, _ address: String) -> Bookmark {
        Bookmark(title: title, url: address, children: nil)
    }

    func testADuplicateDoesNotComeBackOnAnotherDeviceAfterUnpinning() throws {
        let first = site("Original", "https://docs.example/")
        let duplicate = site("Copy", "https://docs.example/")
        let roots = [first, duplicate]
        let made = BookmarkPins.bring(roots, brought: [], own: [], folders: [], besides: [])
        XCTAssertEqual(made.own.map(\.id), [first.id])
        var items = SyncItems.bookmarks(roots)
        items.merge(SyncItems.pins(bySpace: [Space.firstID: made.own], shared: [], base: [:])) { a, _ in a }
        BookmarkPins.record(made.brought, in: &items)
        XCTAssertEqual(BookmarkPins.recorded(in: items), [duplicate.id])
        var after = SyncItems.bookmarks(roots)
        BookmarkPins.record(made.brought, in: &after)
        let other = BookmarkPins.bring(roots, brought: BookmarkPins.recorded(in: after), own: [], folders: [], besides: [])
        XCTAssertTrue(other.own.isEmpty)
        XCTAssertEqual(other.brought, [first.id, duplicate.id])
    }

    /// The top's into Bookmarks, each folder of the list a folder of its
    /// own name, holding the pages of its own folders, in order.
    func testBookmarksComeAsRowsInTheirFoldersInTheirOrder() {
        let docs = site("Docs", "https://www.docs.example/"), news = site("News", "https://news.example/")
        let deep = site("", "https://deep.example/a")
        let work = Bookmark.folder("Work", [docs, Bookmark.folder("Deep", [deep])])
        let made = BookmarkPins.bring([work, news], brought: [], own: [], folders: [], besides: [])
        XCTAssertEqual(made.own.map(\.id), [docs.id, deep.id, news.id], "folders opened, in order, each its bookmark's id")
        XCTAssertEqual(made.own.map(\.group), [work.id, work.id, BookmarkPins.folderID])
        XCTAssertEqual(made.own.map { $0.listed }, [true, true, true])
        XCTAssertEqual(made.own.first?.letter, "D")
        XCTAssertEqual(made.own.first?.name, "Docs")
        XCTAssertNil(made.own[1].name, "no name of its own: the page's")
        XCTAssertEqual(made.folders, [PinFolder(id: work.id, name: "Work", folded: true),
                                      PinFolder(id: BookmarkPins.folderID, name: "Bookmarks", folded: true)])
        XCTAssertEqual(made.brought, [docs.id, deep.id, news.id])
    }

    func testAFolderWithNothingToBringIsNotMade() {
        let made = BookmarkPins.bring([Bookmark.folder("Empty", [])], brought: [], own: [], folders: [], besides: [])
        XCTAssertTrue(made.folders.isEmpty)
    }

    func testEachIsBroughtOnceAndAPageUnpinnedDoesntComeBack() {
        let docs = site("Docs", "https://docs.example/")
        let first = BookmarkPins.bring([docs], brought: [], own: [], folders: [], besides: [])
        // Unpinned since: brought already, so not again.
        let again = BookmarkPins.bring([docs], brought: first.brought, own: [], folders: first.folders, besides: [])
        XCTAssertTrue(again.own.isEmpty)
    }

    func testAPagePinnedAlreadyIsntPinnedTwiceButIsNotedBrought() {
        let docs = site("Docs", "https://docs.example")
        let square = PinDef(id: UUID(), letter: "D", home: "https://docs.example/", title: "Docs")
        let everywhere = PinDef(id: UUID(), letter: "N", home: "https://news.example/", title: "News")
        let news = site("News", "https://news.example/")
        let made = BookmarkPins.bring([docs, news], brought: [], own: [square], folders: [], besides: [everywhere])
        XCTAssertEqual(made.own, [square])
        XCTAssertTrue(made.folders.isEmpty, "no folder made for nothing")
        XCTAssertEqual(made.brought, [docs.id, news.id])
    }

    func testAnAddressAPinCantHoldIsPassedBy() {
        let script = site("Run", "javascript:alert(1)"), file = site("Notes", "file:///Users/me/notes.html")
        let made = BookmarkPins.bring([script, file], brought: [], own: [], folders: [], besides: [])
        XCTAssertTrue(made.own.isEmpty, "only a web page: a file is no page on an iPhone")
        XCTAssertEqual(made.brought, [script.id, file.id])
    }

    /// A bookmark whose id a pin of the space already has gets one of its
    /// own, never two pins of one id.
    func testAnIdInUseIsNotTakenTwice() {
        let docs = site("Docs", "https://docs.example/")
        let other = PinDef(id: docs.id, letter: "O", home: "https://other.example/", title: "Other")
        let made = BookmarkPins.bring([docs], brought: [], own: [other], folders: [], besides: [])
        XCTAssertEqual(made.own.count, 2)
        XCTAssertNotEqual(made.own.last?.id, docs.id)
    }

    func testTheFolderIsntMadeAgainWhenItIsThere() {
        let mine = PinFolder(id: BookmarkPins.folderID, name: "Kept", folded: false)
        let made = BookmarkPins.bring([site("Docs", "https://docs.example/")], brought: [], own: [], folders: [mine], besides: [])
        XCTAssertEqual(made.folders, [mine])
    }
}
