import XCTest
@testable import EdenCore

/// A new bundle id that loses these is a browser signed out of every site.
final class CarriedTests: XCTestCase {
    func testSitesDataComesAlongAndNothingIsOverwritten() throws {
        let files = FileManager.default
        let library = files.temporaryDirectory.appendingPathComponent("carried-\(UUID().uuidString)")
        defer { try? files.removeItem(at: library) }
        func write(_ path: String, _ text: String) throws {
            let file = library.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: library.appendingPathComponent(path), encoding: .utf8) }
        try write("WebKit/old/WebsiteDataStore/A/Cookies", "a")
        try write("WebKit/old/WebsiteDataStore/B/db", "old b")
        try write("WebKit/old/WebsiteDataStore/B/db-wal", "old b's")
        try write("WebKit/old/WebExtensions/Default/state", "extension")
        try write("HTTPStorages/old.binarycookies", "signed in")
        // The new id has been run already, and has a store of its own.
        try write("WebKit/new/WebsiteDataStore/B/db", "new b")

        try Carried.sites(from: "old", to: "new", in: library)

        XCTAssertEqual(read("WebKit/new/WebsiteDataStore/A/Cookies"), "a")
        XCTAssertEqual(read("WebKit/new/WebExtensions/Default/state"), "extension")
        XCTAssertEqual(read("HTTPStorages/new.binarycookies"), "signed in")
        XCTAssertEqual(read("WebKit/new/WebsiteDataStore/B/db"), "new b")
        XCTAssertNil(read("WebKit/new/WebsiteDataStore/B/db-wal"), "two stores' files in one is a broken database")
        XCTAssertEqual(read("WebKit/old/WebsiteDataStore/A/Cookies"), "a", "the old app keeps its own")
    }

    func testSettingsComeAlongButNotTheOldAppsNoteOfItsOwn() throws {
        let suite = "com.subhajit.eden.test.carried-\(ProcessInfo.processInfo.processIdentifier)"
        let fresh = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { fresh.removePersistentDomain(forName: suite) }
        fresh.set("mine", forKey: "engine")

        Carried.settings(["engine": "theirs", "theme": "dark", "carried": true, "carriedSites": true], into: fresh)

        XCTAssertEqual(fresh.string(forKey: "engine"), "mine")
        XCTAssertEqual(fresh.string(forKey: "theme"), "dark")
        XCTAssertFalse(fresh.bool(forKey: "carriedSites"), "or its sites would be left behind")
    }
}
