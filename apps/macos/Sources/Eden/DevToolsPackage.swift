import EdenCore
import CryptoKit
import EdenPluginAPI
import Foundation
import Security

/// Only code shipped inside this copy of Eden is installable. Installing
/// records the choice in place. No executable ever lives in a writable
/// settings folder, and the packages update with the app.
enum DevToolsPackage: String, CaseIterable, Identifiable {
    case lite, full

    var id: String { rawValue }
    var title: String { self == .lite ? "Developer Tools Lite" : "Developer Tools Full" }
    var summary: String {
        switch self {
        case .lite: "Run Lighthouse audits, record a flow or test a phone layout."
        case .full: "All Lite tools, plus Elements, Console, Network, Sources, Performance and Memory."
        }
    }

    var product: String { self == .lite ? "DevToolsLite" : "DevToolsFull" }
    var identifier: String { "\(Identity.bundle).devtools.\(id)" }
    var principal: String { "Eden\(product)" }
    var hashKey: String { "\(principal)SHA256" }
    var bundled: Bool { Bundle.main.infoDictionary?[hashKey] is String }

    enum Refused: LocalizedError {
        case signature, mismatch, unavailable

        var errorDescription: String? {
            switch self {
            case .signature: "Eden could not verify the signature of these tools."
            case .mismatch: "These tools do not match this copy of Eden."
            case .unavailable: "These tools are missing from this build of Eden."
            }
        }
    }

    func matches(_ info: [String: Any]) -> Bool {
        info["CFBundleIdentifier"] as? String == identifier
            && info["CFBundlePackageType"] as? String == "BNDL"
            && info["CFBundleExecutable"] as? String == product
            && info["NSPrincipalClass"] as? String == principal
            && info[EdenDevToolsAPI.infoKey] as? Int == EdenDevToolsAPI.version
    }

    /// Check at install and again immediately before loading. Apple Development
    /// and Developer ID builds both use their own signing certificate. A valid
    /// signature from another team, or another build, is insufficient.
    func verifiedBundle() throws -> Bundle {
        guard let directory = Bundle.main.builtInPlugInsURL, bundled else { throw Refused.unavailable }
        let url = directory.appendingPathComponent("\(product).bundle", isDirectory: true)
        let file = url.appendingPathComponent("Contents/MacOS/\(product)")
        guard file.resolvingSymlinksInPath().path == file.path,
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Refused.unavailable
        }

        var running: SecCode?
        var host: SecStaticCode?
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let rule = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(Updater.team)\""
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCheckValidity(running, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(running, [], &host) == errSecSuccess, let host,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { throw Refused.signature }

        let app = try Self.signingInfo(host)
        let tools = try Self.signingInfo(code)
        guard app[kSecCodeInfoIdentifier as String] as? String == Identity.bundle,
              let signer = (app[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first,
              let leaf = (tools[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first,
              CFEqual(signer, leaf) else { throw Refused.signature }
        guard let info = tools[kSecCodeInfoPList as String] as? [String: Any], matches(info),
              let manifest = app[kSecCodeInfoPList as String] as? [String: Any],
              let expected = manifest[hashKey] as? String else { throw Refused.mismatch }
        let hash = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe))
        guard hash.map({ String(format: "%02x", $0) }).joined() == expected,
              let bundle = Bundle(url: url), bundle.executableURL?.path == file.path else { throw Refused.mismatch }
        return bundle
    }

    private static func signingInfo(_ code: SecStaticCode) throws -> [String: Any] {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let result = info as? [String: Any] else { throw Refused.signature }
        return result
    }

    @MainActor
    func load() throws -> EdenDevToolsPlugin {
        let bundle = try verifiedBundle()
        try bundle.loadAndReturnError()
        guard let kind = bundle.principalClass as? EdenDevToolsPlugin.Type,
              NSStringFromClass(kind) == principal, kind.apiVersion == EdenDevToolsAPI.version else {
            throw Refused.mismatch
        }
        return kind.init()
    }
}

/// Full is ready on first use. Its code is verified and loaded only when
/// a tool opens. A saved empty list means the user removed the tools.
struct DevToolsChoice: Equatable {
    private(set) var installed: Set<DevToolsPackage>
    private(set) var primary: DevToolsPackage?
    private(set) var useFull: Bool

    init(settings: UserDefaults, available: Set<DevToolsPackage>) {
        if available.contains(.full), settings.object(forKey: "devtools.installed") == nil,
           settings.object(forKey: "devtools.primary") == nil,
           settings.object(forKey: "devtools.inspectWithFull") == nil {
            installed = [.full]
            primary = .full
            useFull = true
            return
        }
        let installed = Set((settings.stringArray(forKey: "devtools.installed") ?? [])
            .compactMap(DevToolsPackage.init(rawValue:))).intersection(available)
        self.installed = installed
        let preferred = settings.string(forKey: "devtools.primary").flatMap(DevToolsPackage.init(rawValue:))
        primary = preferred.flatMap { installed.contains($0) ? $0 : nil } ?? DevToolsPackage.allCases.first(where: installed.contains)
        useFull = primary == .full && settings.bool(forKey: "devtools.inspectWithFull")
    }

    func save(to settings: UserDefaults) {
        settings.set(installed.map(\.id).sorted(), forKey: "devtools.installed")
        settings.set(primary?.id, forKey: "devtools.primary")
        settings.set(useFull, forKey: "devtools.inspectWithFull")
    }

    mutating func install(_ package: DevToolsPackage) {
        installed.insert(package)
        select(package)
    }

    mutating func select(_ package: DevToolsPackage) {
        guard installed.contains(package) else { return }
        primary = package
        if primary != .full { useFull = false }
    }

    mutating func inspectWithFull(_ on: Bool) { useFull = on && primary == .full }

    mutating func remove(_ package: DevToolsPackage) {
        installed.remove(package)
        if primary == package { primary = installed.first }
        if primary != .full { useFull = false }
    }
}
