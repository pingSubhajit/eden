import ImageIO
import XCTest
@testable import EdenCore

/// An SVG icon drawn into a picture (SVGIcons), in a real web view.
@MainActor
final class SVGIconsTests: XCTestCase {
    private func svg(_ inside: String) -> Data {
        Data("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'>\(inside)</svg>".utf8)
    }

    /// The colour in the middle of what was drawn, each part 0 to 255.
    private func middle(of png: Data) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, image.height)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let side = CGFloat(image.width)
        context.draw(image, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
        return pixel
    }

    func testEachLookDrawsTheIconInItsOwn() async throws {
        let icon = svg("""
        <style>rect { fill: #f00 } @media (prefers-color-scheme: dark) { rect { fill: #00f } }</style>
        <rect width='32' height='32'/>
        """)
        let light = await SVGIcons.drawer(dark: false).png(from: icon), dark = await SVGIcons.drawer(dark: true).png(from: icon)
        XCTAssertEqual(try middle(of: XCTUnwrap(light)), [255, 0, 0, 255])
        XCTAssertEqual(try middle(of: XCTUnwrap(dark)), [0, 0, 255, 255])
    }

    func testWhatIsNoSVGIsNotDrawn() async {
        let broken = await SVGIcons.drawer(dark: false).png(from: Data("<svg xmlns='http://www.w3.org/2000/svg'><rect".utf8))
        XCTAssertNil(broken)
        let heavy = await SVGIcons.drawer(dark: false).png(from: Data(count: SVGIcons.limit + 1))
        XCTAssertNil(heavy)
    }
}
