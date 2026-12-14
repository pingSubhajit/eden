import XCTest
@testable import Eden

/// Where the shim's tag goes in an extension's page: first in its head, and
/// for a page with no `<head>` after its doctype and `<html>`, so the page
/// keeps standards mode.
@available(macOS 15.4, *)
final class ExtensionPageShimTests: XCTestCase {
    private let tag = "<script src=\"/\(ExtensionShims.file)\"></script>"

    func testGoesFirstInTheHeadNeverAHeader() {
        XCTAssertEqual(ExtensionShims.withShim("<!doctype html><html><head><title>A</title></head></html>"),
                       "<!doctype html><html><head>\(tag)<title>A</title></head></html>")
        XCTAssertEqual(ExtensionShims.withShim("<!DOCTYPE html><HEAD lang=en></HEAD>"),
                       "<!DOCTYPE html><HEAD lang=en>\(tag)</HEAD>")
        XCTAssertEqual(ExtensionShims.withShim("<!doctype html><header>Top</header>"),
                       "<!doctype html>\(tag)<header>Top</header>")
    }

    func testAPageWithoutAHeadKeepsItsDoctypeFirst() {
        XCTAssertEqual(ExtensionShims.withShim("\u{FEFF}<!-- note -->\n<!doctype html>\n<html lang=en><body>Hi</body>"),
                       "\u{FEFF}<!-- note -->\n<!doctype html>\n<html lang=en>\(tag)<body>Hi</body>")
        XCTAssertEqual(ExtensionShims.withShim("<div>Bare</div>"), "\(tag)<div>Bare</div>")
    }

    func testATagPutInFrontOfTheDoctypeIsMendedAndARightPageKept() {
        let mended = ExtensionShims.withShim("\(tag)<!doctype html><body></body>")
        XCTAssertEqual(mended, "<!doctype html>\(tag)<body></body>")
        XCTAssertEqual(ExtensionShims.withShim(mended), mended)
    }
}
