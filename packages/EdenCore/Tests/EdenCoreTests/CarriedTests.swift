import XCTest
@testable import EdenCore

/// A new bundle id that loses these is a browser signed out of every site.
final class CarriedTests: XCTestCase {
    func testAStoreThatFailedIsCarriedNextTimeOverWhatWebKitMadeMeanwhile() throws {
        let files = FileManager.default
        let library = files.temporaryDirectory.appendingPathComponent("carried-\(UUID().uuidString)")
        let locked = library.appendingPathComponent("WebKit/old/WebsiteData/Default/db")
        defer {
            try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)
            try? files.removeItem(at: library)
        }
        func write(_ path: String, _ text: String) throws {
            let file = library.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: library.appendingPathComponent(path), encoding: .utf8) }
        try write("HTTPStorages/old.binarycookies", "signed in")
        try write("WebKit/old/WebsiteDataStore/A/Cookies", "a")
        try write("WebKit/old/WebExtensions/Default/state", "extension")
        try write("WebKit/old/WebsiteData/Default/db", "site")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        var done: Set<String> = []

        XCTAssertNotNil(Carried.sites(from: "old", to: "new", in: library, done: &done))
        XCTAssertEqual(read("HTTPStorages/new.binarycookies"), "signed in", "one store's failure is its own")
        XCTAssertEqual(read("WebKit/new/WebsiteDataStore/A/Cookies"), "a")
        XCTAssertEqual(read("WebKit/new/WebExtensions/Default/state"), "extension")
        XCTAssertNil(read("WebKit/new/WebsiteData/Default/db"))

        // Eden ran all the same: WebKit made the missing store, and a site
        // signed in to since then is in one that did arrive.
        try write("WebKit/new/WebsiteData/Default/db", "empty")
        try write("WebKit/new/WebsiteDataStore/A/Cookies", "a, and more")
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)

        XCTAssertNil(Carried.sites(from: "old", to: "new", in: library, done: &done))
        XCTAssertEqual(read("WebKit/new/WebsiteData/Default/db"), "site")
        XCTAssertEqual(read("WebKit/new/WebsiteDataStore/A/Cookies"), "a, and more")
        XCTAssertEqual(read("WebKit/old/WebsiteData/Default/db"), "site", "the old app keeps its own")
    }

    func testSettingsComeAlongButNotTheOldAppsNotes() throws {
        let suite = "com.subhajit.eden.test.carried-\(ProcessInfo.processInfo.processIdentifier)"
        let fresh = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { fresh.removePersistentDomain(forName: suite) }
        fresh.set("mine", forKey: "engine")

        Carried.settings(["engine": "theirs", "theme": "dark", "carriedSites": true, "cloud.inbox.a": Data()], into: fresh)

        XCTAssertEqual(fresh.string(forKey: "engine"), "mine")
        XCTAssertEqual(fresh.string(forKey: "theme"), "dark")
        XCTAssertFalse(fresh.bool(forKey: "carriedSites"), "or its sites would be left behind")
        XCTAssertNil(fresh.object(forKey: "cloud.inbox.a"), "a place in another container's changes")
    }
}
