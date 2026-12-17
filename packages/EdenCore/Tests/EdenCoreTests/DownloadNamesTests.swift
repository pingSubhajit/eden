import XCTest
@testable import EdenCore

/// What a downloaded file is called where it lands (DownloadNames).
final class DownloadNamesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadNames-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testAPagesNameIsKeptToItsLastPart() {
        XCTAssertEqual(DownloadNames.file("report.pdf"), "report.pdf")
        XCTAssertEqual(DownloadNames.file("../../etc/passwd"), "passwd")
        XCTAssertEqual(DownloadNames.file(" notes.txt "), "notes.txt")
    }

    func testANameThatNamesNothingIsDownload() {
        for nothing in ["", ".", "..", "/", "   "] {
            XCTAssertEqual(DownloadNames.file(nothing), "download", "'\(nothing)'")
        }
    }

    func testAFreeNameIsTheNameItself() {
        XCTAssertEqual(DownloadNames.free("a.pdf", in: folder).lastPathComponent, "a.pdf")
    }

    func testAFileAlreadyThereIsNeverWrittenOver() throws {
        try Data().write(to: folder.appendingPathComponent("a.pdf"))
        try Data().write(to: folder.appendingPathComponent("a 2.pdf"))
        try Data().write(to: folder.appendingPathComponent("notes"))
        XCTAssertEqual(DownloadNames.free("a.pdf", in: folder).lastPathComponent, "a 3.pdf")
        XCTAssertEqual(DownloadNames.free("notes", in: folder).lastPathComponent, "notes 2")
    }

    func testANameAnotherDownloadHasTakenIsPassedOver() {
        let taken: Set = ["a.pdf", "a 2.pdf"]
        XCTAssertEqual(DownloadNames.free("a.pdf", in: folder, taken: taken).lastPathComponent, "a 3.pdf")
    }
}
