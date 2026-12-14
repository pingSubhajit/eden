import XCTest
@testable import Eden

final class DownloadFoldersTests: XCTestCase {
    func testFolders() {
        XCTAssertEqual(Browser.downloadFolders("a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("photos/2026/a.jpg"), ["photos", "2026"])
        XCTAssertEqual(Browser.downloadFolders("/etc/a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("../a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("x/../../a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("x//a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("~/a.jpg"), [])
        XCTAssertEqual(Browser.downloadFolders("./a.jpg"), [])
    }

    func testFoldersAreMadeInsideAndNeverThroughALink() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("download-folders-\(UUID())", isDirectory: true)
        let elsewhere = files.temporaryDirectory.appendingPathComponent("download-elsewhere-\(UUID())", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try files.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        defer {
            try? files.removeItem(at: root)
            try? files.removeItem(at: elsewhere)
        }
        let made = try XCTUnwrap(Browser.folder(["photos", "2026"], inside: root))
        XCTAssertEqual(made.standardizedFileURL.path, root.appendingPathComponent("photos/2026").standardizedFileURL.path)
        var isFolder: ObjCBool = false
        XCTAssertTrue(files.fileExists(atPath: made.path, isDirectory: &isFolder) && isFolder.boolValue)
        // A link inside Downloads to a folder elsewhere is never followed.
        try files.createSymbolicLink(at: root.appendingPathComponent("away"), withDestinationURL: elsewhere)
        XCTAssertNil(Browser.folder(["away"], inside: root))
        XCTAssertNil(Browser.folder(["away", "deeper"], inside: root))
        XCTAssertFalse(files.fileExists(atPath: elsewhere.appendingPathComponent("deeper").path), "nothing made through the link")
        // Nor a file where a folder is asked for.
        try Data().write(to: root.appendingPathComponent("plain"))
        XCTAssertNil(Browser.folder(["plain"], inside: root))
    }
}
