import AppKit
import EdenPluginAPI
import SwiftUI
import WebKit

/// The package's settings: the host's store for it, deleted with the
/// package. Until the host hands it over, a store kept in memory only.
enum DevDefaults {
    nonisolated(unsafe) static var store: UserDefaults = DevMemoryDefaults()
}

/// A settings store kept in memory only: every read and write of
/// UserDefaults a caller can make is answered from a dictionary, so
/// nothing ever reaches a preferences file or another domain.
final class DevMemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    private let lock = NSLock()

    init() { super.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { lock.withLock { values[key] } }
    override func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
    override func removeObject(forKey key: String) { lock.withLock { values[key] = nil } }
    override func set(_ value: Bool, forKey key: String) { set(value as Any, forKey: key) }
    override func set(_ value: Int, forKey key: String) { set(value as Any, forKey: key) }
    override func set(_ value: Swift.Float, forKey key: String) { set(value as Any, forKey: key) }
    override func set(_ value: Double, forKey key: String) { set(value as Any, forKey: key) }
    override func set(_ url: URL?, forKey key: String) { set(url?.absoluteString as Any?, forKey: key) }
    override func string(forKey key: String) -> String? { object(forKey: key) as? String }
    override func array(forKey key: String) -> [Any]? { object(forKey: key) as? [Any] }
    override func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
    override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    override func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
    override func integer(forKey key: String) -> Int { (object(forKey: key) as? NSNumber)?.intValue ?? 0 }
    override func float(forKey key: String) -> Swift.Float { (object(forKey: key) as? NSNumber)?.floatValue ?? 0 }
    override func double(forKey key: String) -> Double { (object(forKey: key) as? NSNumber)?.doubleValue ?? 0 }
    override func bool(forKey key: String) -> Bool { (object(forKey: key) as? NSNumber)?.boolValue ?? false }
    override func url(forKey key: String) -> URL? { (object(forKey: key) as? String).flatMap(URL.init(string:)) }
    override func dictionaryRepresentation() -> [String: Any] { lock.withLock { values } }
    override func register(defaults registrationDictionary: [String: Any]) {
        lock.withLock { for (key, value) in registrationDictionary where values[key] == nil { values[key] = value } }
    }
    override func synchronize() -> Bool { true }
    override func removePersistentDomain(forName domainName: String) {}
    override func setPersistentDomain(_ domain: [String: Any], forName domainName: String) {}
}

typealias Palette = Look

/// Eden's quick spring, and the Mac's Reduce Motion.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var quick: Animation? { reduced ? nil : .easeOut(duration: Tokens.Motion.quick) }
}

extension View {
    /// Has a small button take a press past its edges, looking as it did
    /// (EdenCore's reach). In place of a button style, on the button.
    func reach(_ by: CGFloat = 4) -> some View {
        buttonStyle(ReachStyle(by: by)).padding(-by)
    }
}

private struct ReachStyle: ButtonStyle {
    let by: CGFloat
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(by)
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}

/// The arrow over a sheet's dimmed ground (Eden's CursorGround).
struct CursorGround: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Ground() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Ground: NSView {
        override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.invalidateCursorRects(for: self)
        }
        override func layout() {
            super.layout()
            window?.invalidateCursorRects(for: self)
        }
    }
}

/// Eden, for the parts that only need to reach it (FullPlugin sets it).
@MainActor
enum DevHost {
    static weak var host: EdenDevToolsHost?

    /// An address in a new tab in front, http(s) only.
    static func open(_ url: URL) { host?.openURL(url) }

    /// The package's own content world: never the page's, never Eden's.
    static var world: WKContentWorld { host?.isolatedWorld ?? .defaultClient }

    static func isPrivate(_ web: WKWebView?) -> Bool {
        guard let web else { return true }
        return host?.isPrivate(web) ?? !web.configuration.websiteDataStore.isPersistent
    }
}

/// A settings line, as Eden's Settings draws one (Plate.swift).
struct Line<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let control: () -> Control

    init(_ title: String, _ detail: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13)).foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

/// A card of settings lines (Plate.swift).
struct Card<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(Palette.ground)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

/// The hairline between two lines of a card (Plate.swift).
struct Rule: View {
    var inset: CGFloat? = nil
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, inset ?? 0)
    }
}

/// A small symbol button, as Eden's toolbar draws one (Side.swift).
struct Door: View {
    let icon: String
    var help = ""
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : Palette.muted)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}
