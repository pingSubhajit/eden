import Foundation

/// Who this build is to Apple, as Identity.xcconfig had it when the app was
/// built: both apps carry it in their Info.plist. A test runner has no such
/// keys, and is Eden as released.
public enum Identity {
    /// The app's own id. Not Bundle.main's: a test copy of the app runs under
    /// another (Store.ownContainer).
    public static let bundle = value("EdenBundleIdentifier") ?? "com.subhajit.eden"
    /// The team that signs Eden, its developer tools and its feed.
    public static let team = value("EdenTeam") ?? "85L83GK488"
    /// What the app was called by before, newest first: another team's app
    /// to Apple, so what macOS keeps by bundle id is carried over (Carried).
    static let former = ["com.subhajit.eden.beta", "com.driceroland.officebrowser"].filter { $0 != bundle }

    private static func value(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
