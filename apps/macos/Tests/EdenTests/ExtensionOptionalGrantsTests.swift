import WebKit
import XCTest
@testable import Eden

/// What an extension was given through permissions.request comes back at
/// the next load, as in Chrome, where "scripting" and every website were
/// lost at each relaunch.
@available(macOS 15.4, *)
@MainActor
final class ExtensionOptionalGrantsTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "optional-grants-\(getpid())", 1)
        super.setUp()
    }

    private func fixture(optional: [String] = ["scripting", "cookies"], hosts: [String] = ["*://app.example.com/*"],
                         optionalHosts: [String] = ["https://*/*", "http://*/*"]) async throws -> (URL, WKWebExtension) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("optional-grants-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Optional grants", "version": "1",
            "permissions": ["storage"], "optional_permissions": optional,
            "host_permissions": hosts, "optional_host_permissions": optionalHosts,
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return (folder, try await WKWebExtension(resourceBaseURL: folder))
    }

    private func defaults() throws -> UserDefaults {
        let name = "optional-grants-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func context(_ ext: WKWebExtension) -> WKWebExtensionContext {
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = "optionalgrantsfixture"
        return context
    }

    private func pattern(_ text: String) throws -> WKWebExtension.MatchPattern { try WKWebExtension.MatchPattern(string: text) }

    func testOnlyOptionalGrantsAreKeptAndComeBack() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try defaults()
        let running = context(ext)
        ExtensionOptionalGrants.changed(running, permissions: ["scripting", "storage", "tabs"],
                                        patterns: [try pattern("https://*/*"), try pattern("*://app.example.com/*"), try pattern("file:///*")],
                                        granted: true, in: store)
        let kept = ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store)
        XCTAssertEqual(kept.permissions, ["scripting"], "required and unnamed permissions aren't kept")
        XCTAssertEqual(kept.origins, ["https://*/*"], "required sites and files aren't kept")

        let next = context(ext)
        ExtensionOptionalGrants.restore(next, in: store)
        XCTAssertEqual(next.permissionStatus(for: .scripting), .grantedExplicitly)
        XCTAssertNotEqual(next.permissionStatus(for: .cookies), .grantedExplicitly)
        XCTAssertTrue(next.grantedPermissionMatchPatterns.keys.contains { $0.string == "https://*/*" })
    }


    func testGivenBackIsStruckOff() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try defaults()
        let running = context(ext)
        ExtensionOptionalGrants.changed(running, permissions: ["scripting", "cookies"], patterns: [try pattern("https://*/*"), try pattern("http://*/*")], granted: true, in: store)
        ExtensionOptionalGrants.changed(running, permissions: ["cookies"], patterns: [try pattern("http://*/*")], granted: false, in: store)
        let kept = ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store)
        XCTAssertEqual(kept.permissions, ["scripting"])
        XCTAssertEqual(kept.origins, ["https://*/*"])
        ExtensionOptionalGrants.changed(running, permissions: ["scripting"], patterns: [try pattern("https://*/*")], granted: false, in: store)
        XCTAssertNil(store.dictionary(forKey: ExtensionOptionalGrants.key(running.uniqueIdentifier)))
    }

    func testAPermissionTheManifestNoLongerNamesIsNotGranted() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try defaults()
        ExtensionOptionalGrants.changed(context(ext), permissions: ["scripting"], patterns: [], granted: true, in: store)
        let (newer, updated) = try await fixture(optional: ["cookies"])
        defer { try? FileManager.default.removeItem(at: newer) }
        let next = context(updated)
        ExtensionOptionalGrants.restore(next, in: store)
        XCTAssertNotEqual(next.permissionStatus(for: .scripting), .grantedExplicitly)
    }

    /// Sites are held to what the manifest's patterns cover, a wildcard host
    /// and a bare one told apart, which WebKit's own matching doesn't.
    func testAWildcardHostIsNotTheBareOne() async throws {
        let store = try defaults()
        // Narrowed to the bare host: a wildcard kept from before isn't granted.
        let (narrow, narrowed) = try await fixture(hosts: [], optionalHosts: ["https://example.com/*"])
        defer { try? FileManager.default.removeItem(at: narrow) }
        store.set(["permissions": [String](), "origins": ["https://*.example.com/*"]], forKey: ExtensionOptionalGrants.key("optionalgrantsfixture"))
        let next = context(narrowed)
        ExtensionOptionalGrants.restore(next, in: store)
        XCTAssertFalse(next.grantedPermissionMatchPatterns.keys.contains { $0.string == "https://*.example.com/*" })
        // A bare host required beside an optional wildcard: the wildcard,
        // given, is kept.
        let (wide, widened) = try await fixture(hosts: ["https://example.com/*"], optionalHosts: ["https://*.example.com/*"])
        defer { try? FileManager.default.removeItem(at: wide) }
        let running = context(widened)
        ExtensionOptionalGrants.changed(running, permissions: [], patterns: [try pattern("https://*.example.com/*")], granted: true, in: store)
        XCTAssertEqual(ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store).origins, ["https://*.example.com/*"])
    }
}
