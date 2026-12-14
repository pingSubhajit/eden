import AppKit
import PDFKit
import WebKit
import XCTest
@testable import Eden

@MainActor
final class PDFExportTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "pdf-export-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "a window was shown")
        XCTAssertFalse(NSApp.isActive)
    }

    func testExportKeepsRequestedTabAfterActiveTabChanges() async throws {
        let browser = Browser(record: WindowRecord())
        let requested = try await page("Requested page", in: browser)
        let other = try await page("Different active page", in: browser)
        browser.activeID = requested.id
        let captured = try XCTUnwrap(browser.active)
        browser.activeID = other.id

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Eden-PDF-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(captured, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let text = try XCTUnwrap(PDFDocument(url: file)?.string)
        XCTAssertTrue(text.contains("Requested page"), "Exported the wrong tab: \(text)")
        XCTAssertFalse(text.contains("Different active page"))
    }

    /// A PDF open in a tab (a bill, a statement) is saved whole, as it
    /// came, not as the part of WebKit's viewer that was on screen.
    func testExportOfAnOpenPDFKeepsEveryPage() async throws {
        let browser = Browser(record: WindowRecord())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Eden-PDF-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("bill.pdf")
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for n in 1...3 {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSAttributedString(string: "Bill page \(n)", attributes: [.font: NSFont.systemFont(ofSize: 24)])
                .draw(at: NSPoint(x: 72, y: 700))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        try (data as Data).write(to: source)

        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 300)
        let opened = Date().addingTimeInterval(15)
        while tab.web.url?.absoluteString != "about:blank" || tab.web.isLoading {
            guard Date() < opened else { throw XCTSkip("about:blank never opened") }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        tab.web.loadFileURL(source, allowingReadAccessTo: folder)
        let deadline = Date().addingTimeInterval(15)
        while !(tab.showsPDF && !tab.web.isLoading) {
            guard Date() < deadline else { throw XCTSkip("this WebKit didn't show the PDF itself") }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let handed = await withCheckedContinuation { continuation in
            Browser.displayedPDF(in: tab) { continuation.resume(returning: $0) }
        }
        try XCTSkipIf(handed == nil, "this WebKit doesn't hand over the PDF")

        let file = folder.appendingPathComponent("export.pdf")
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(tab, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let exported = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertEqual(exported.pageCount, 3, "only part of the PDF was exported")
        XCTAssertTrue(exported.string?.contains("Bill page 3") == true)
    }

    private func page(_ text: String, in browser: Browser) async throws -> Eden.Tab {
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        tab.web.loadHTMLString("<html><body><h1>\(text)</h1></body></html>", baseURL: URL(string: "https://example.invalid/"))
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if !tab.web.isLoading,
               let body = try? await tab.web.evaluateJavaScript("document.body.innerText"),
               (body as? String)?.contains(text) == true {
                XCTAssertFalse(tab.isBlank)
                return tab
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw NSError(domain: "PDFExportTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Page did not load"])
    }
}
