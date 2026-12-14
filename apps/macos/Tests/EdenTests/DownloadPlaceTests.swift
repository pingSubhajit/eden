import XCTest
@testable import Eden

/// Where a download is written: a folder Eden can't write to is found out
/// before WebKit fails on it, and a file picked over one already there
/// makes way for it rather than the download failing.
final class DownloadPlaceTests: XCTestCase {
    private var root: URL?

    override func setUpWithError() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("download-folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        root = made
    }

    override func tearDownWithError() throws {
        guard let root else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755],
                                               ofItemAtPath: root.appendingPathComponent("locked").path)
        try? FileManager.default.removeItem(at: root)
    }

    func testCanWrite() throws {
        let root = try XCTUnwrap(root)
        let open = root.appendingPathComponent("open")
        XCTAssertTrue(Browser.canWrite(in: open), "a missing folder is made")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: open.path), [], "nothing is left behind")
        let locked = root.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        XCTAssertFalse(Browser.canWrite(in: locked))
        XCTAssertFalse(Browser.canWrite(in: URL(fileURLWithPath: "/System/eden-can-write")))
    }

    /// One file however its name is cased, and however its folder is
    /// reached: two downloads never take it as two.
    func testAPlaceIsOneFileWhateverItsCaseOrLink() throws {
        let root = try XCTUnwrap(root)
        XCTAssertEqual(Fetches.place(root.appendingPathComponent("Report.pdf")),
                       Fetches.place(root.appendingPathComponent("report.pdf")))
        let linked = root.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: root)
        XCTAssertEqual(Fetches.place(linked.appendingPathComponent("a.zip")),
                       Fetches.place(root.appendingPathComponent("a.zip")))
    }

    func testNothingThereIsLeftAsIs() throws {
        let file = try XCTUnwrap(root).appendingPathComponent("Photo 1.jpg")
        var removed: [URL] = []
        XCTAssertEqual(Browser.clearing(file, remove: { removed.append($0) }), file)
        XCTAssertEqual(removed, [])
    }

    func testReplacedFileMakesWay() throws {
        let file = try XCTUnwrap(root).appendingPathComponent("Photo 1.jpg")
        try Data("old".utf8).write(to: file)
        let to = Browser.clearing(file, remove: { try FileManager.default.removeItem(at: $0) })
        XCTAssertEqual(to, file, "the name you chose is kept")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "the old file is out of the way")
    }

    func testFileThatWontGoGetsAFreeName() throws {
        let file = try XCTUnwrap(root).appendingPathComponent("Photo 1.jpg")
        try Data("old".utf8).write(to: file)
        let to = Browser.clearing(file, remove: { _ in throw CocoaError(.fileWriteNoPermission) })
        XCTAssertEqual(to.lastPathComponent, "Photo 1 2.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the old file is left alone")
    }
}
