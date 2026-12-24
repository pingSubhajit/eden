import CoreText
@testable import EdenCore
import Foundation
import Testing

/// Astheric is found by its own name or not at all: a name CoreText doesn't
/// have never counts as installed, whatever font it hands back instead.
struct TypefaceTests {
    /// The face comes from the app's own file, even on a Mac that has it
    /// installed too, so a heading looks the same everywhere.
    @Test func registeringAFolderDrawsFromItsFile() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../brand/\(Typeface.folder)", isDirectory: true)
            .standardizedFileURL
        Typeface.register(facesIn: folder)
        let name = try #require(Typeface.candidates.first(where: Typeface.isInstalled))
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        let file = try #require(CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)
        #expect(file.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            == folder.resolvingSymlinksInPath())
    }
}
