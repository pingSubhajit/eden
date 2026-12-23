import CoreGraphics
import XCTest
@testable import EdenCore

/// A site's icon as every Eden finds it (IconPick): which site an address
/// is, which declared icon is tried first, and the colour an icon wears.
final class IconPickTests: XCTestCase {
    private let page = URL(string: "https://example.com/a/b")!

    private func icon(_ href: String, rel: String = "icon", sizes: String = "", type: String = "",
                      media: String = "") -> [String: String] {
        ["href": href, "rel": rel, "sizes": sizes, "type": type, "media": media]
    }

    func testASiteIsItsHostAndAnyPortOfItsOwn() {
        XCTAssertEqual(IconPick.site(URL(string: "https://Example.com/x")!), "example.com")
        XCTAssertEqual(IconPick.site(URL(string: "http://localhost:3000/")!), "localhost:3000")
        XCTAssertEqual(IconPick.site(URL(string: "https://example.com:443/")!), "example.com")
        XCTAssertNil(IconPick.site(URL(string: "file:///tmp/a.html")!))
    }

    func testAPagesAnswerSaysWhichPageItIsAndWhetherAllOfItIsIn() throws {
        let declared = [icon("https://example.com/a.png")]
        let whole = try XCTUnwrap(IconPick.Answer(["url": "https://example.com/a/b", "finished": true, "icons": declared]))
        XCTAssertEqual(whole.page, page)
        XCTAssertTrue(whole.finished)
        XCTAssertEqual(whole.icons, declared)
        XCTAssertEqual(IconPick.Answer(["url": "https://example.com/", "finished": false, "icons": declared])?.finished, false)
        XCTAssertNil(IconPick.Answer(["finished": true, "icons": declared]))
        XCTAssertNil(IconPick.Answer(nil))
    }

    func testACrispIconComesBeforeATinyOneAndTheTouchIcon() {
        let ranked = IconPick.rank([
            icon("/tiny.png", sizes: "16x16"),
            icon("/touch.png", rel: "apple-touch-icon"),
            icon("/crisp.png", sizes: "32x32"),
        ], page: page, dark: false)
        XCTAssertEqual(ranked.map(\.path), ["/crisp.png", "/touch.png", "/tiny.png", "/favicon.ico"])
    }

    func testAnSVGIsTriedAfterThePicturesThatNeedNoDrawing() {
        let ranked = IconPick.rank([
            icon("/any", sizes: "any"),
            icon("/plain.png"),
            icon("/crisp.png", sizes: "32x32"),
            icon("/touch.png", rel: "apple-touch-icon"),
        ], page: page, dark: false)
        XCTAssertEqual(ranked.map(\.path), ["/crisp.png", "/touch.png", "/any", "/plain.png", "/favicon.ico"])
    }

    func testASiteWithOnlyAnSVGHasItTried() {
        for only in [icon("/mark.svg"), icon("/vector", type: "image/svg+xml"), icon("/mark.svg", rel: "apple-touch-icon")] {
            XCTAssertEqual(IconPick.rank([only], page: page, dark: false).map(\.absoluteString),
                           ["https://example.com" + (only["href"] ?? ""), "https://example.com/favicon.ico"])
        }
    }

    func testAnIconWrittenIntoThePageIsTriedAsItsBytes() throws {
        let emoji = "data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg'><path fill='%2300f'/></svg>"
        let ranked = IconPick.rank([icon(emoji), icon("data:image/png;base64,iVBO Rw0K")], page: page, dark: false)
        XCTAssertEqual(ranked.count, 3)
        let sent = try ranked.prefix(2).map { try Data(contentsOf: $0) }
        XCTAssertTrue(sent.contains(Data("<svg xmlns='http://www.w3.org/2000/svg'><path fill='#00f'/></svg>".utf8)))
        XCTAssertTrue(sent.contains(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])))
    }

    func testWhatIsNoPictureIsPassedOver() {
        let ranked = IconPick.rank([
            icon("/pinned.svg", rel: "mask-icon"),
            icon("ftp://example.com/old.png"),
            icon("data:image/png;base64," + String(repeating: "A", count: 1_000_000)),
        ], page: page, dark: false)
        XCTAssertEqual(ranked.map(\.absoluteString), ["https://example.com/favicon.ico"])
    }

    func testTheIconForThisAppearanceComesFirstAndTheOtherNever() {
        let declared = [
            icon("/plain.png", sizes: "32x32"),
            icon("/light.png", media: "(prefers-color-scheme: light)"),
            icon("/dark.png", media: "(prefers-color-scheme: dark)"),
        ]
        XCTAssertEqual(IconPick.rank(declared, page: page, dark: true).map(\.path), ["/dark.png", "/plain.png", "/favicon.ico"])
        XCTAssertEqual(IconPick.rank(declared, page: page, dark: false).map(\.path), ["/light.png", "/plain.png", "/favicon.ico"])
    }

    func testTheSameIconTwiceIsAskedForOnce() {
        let ranked = IconPick.rank([icon("/favicon.ico"), icon("https://example.com/favicon.ico")], page: page, dark: false)
        XCTAssertEqual(ranked.map(\.absoluteString), ["https://example.com/favicon.ico"])
    }

    func testThePageStillLoadingHasOnlyWhatItDeclaredTried() {
        XCTAssertEqual(IconPick.rank([icon("/a.png")], page: page, dark: false, root: false).map(\.path), ["/a.png"])
        XCTAssertEqual(IconPick.rank([], page: page, dark: false, root: false), [])
    }

    func testASiteNeverSeenIsGuessedAtItsRoot() {
        XCTAssertEqual(IconPick.guesses(for: page).map(\.absoluteString),
                       ["https://example.com/apple-touch-icon.png", "https://example.com/favicon.ico"])
        XCTAssertEqual(IconPick.guesses(for: URL(string: "about:blank")!), [])
    }

    /// An image of coloured bands, each this share of it, top to bottom.
    private func image(_ parts: [((Double, Double, Double), Double)]) throws -> CGImage {
        let side = 48
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var y = 0.0
        for ((r, g, b), share) in parts {
            context.setFillColor(red: r, green: g, blue: b, alpha: 1)
            context.fill(CGRect(x: 0, y: y, width: Double(side), height: Double(side) * share))
            y += Double(side) * share
        }
        return try XCTUnwrap(context.makeImage())
    }

    func testTheColourIsTheHueMostOfItSharesNotTheirAverage() throws {
        // Gmail-like: mostly red with blue, green and yellow; averaged, brown.
        let gmail = try image([((0.9, 0.2, 0.15), 0.55), ((0.2, 0.4, 0.95), 0.15),
                               ((0.2, 0.7, 0.3), 0.15), ((0.95, 0.75, 0.1), 0.15)])
        let found = try XCTUnwrap(IconPick.accent(of: gmail))
        XCTAssertGreaterThan(found.red, 0.7)
        XCTAssertLessThan(found.green, 0.35)
    }

    func testAGreyIconHasNoColour() throws {
        XCTAssertNil(IconPick.accent(of: try image([((0, 0, 0), 0.5), ((1, 1, 1), 0.5)])))
        XCTAssertNil(IconPick.accent(of: try image([((0.3, 0.3, 0.3), 0.97), ((0.9, 0.1, 0.1), 0.03)])),
                     "a speck of colour isn't its colour")
    }

    /// A disc of one colour on nothing, filling `share` of the width, as
    /// GitHub's black cat is drawn.
    private func disc(_ colour: (Double, Double, Double), share: Double = 0.8) throws -> CGImage {
        let side = 48.0
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: colour.0, green: colour.1, blue: colour.2, alpha: 1)
        let inset = side * (1 - share) / 2
        context.fillEllipse(in: CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2))
        return try XCTUnwrap(context.makeImage())
    }

    func testAGreyIconOnNothingHasTheInkOfItsTone() throws {
        XCTAssertEqual(IconPick.ink(of: try disc((0.05, 0.05, 0.06))), .dark, "GitHub's black cat")
        XCTAssertEqual(IconPick.ink(of: try disc((0.97, 0.97, 0.97))), .light)
    }

    func testAnIconWithColourOrAGroundOfItsOwnKeepsIt() throws {
        XCTAssertNil(IconPick.ink(of: try disc((0.9, 0.2, 0.15))), "coloured: reads on any tile")
        XCTAssertNil(IconPick.ink(of: try disc((0.5, 0.5, 0.5))), "a mid grey reads on either")
        XCTAssertNil(IconPick.ink(of: try image([((0, 0, 0), 1)])), "a square filled to its edges")
    }
}
