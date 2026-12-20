import AppKit
import EdenCore
import SwiftUI
import WebKit

// Developer Mode floats over the corner so the page keeps its size.
// Local sites start with it on. The site controls, View menu and the
// bar's close button change it for just that host, across ports.

@MainActor
final class DevMode: ObservableObject {
    static let shared = DevMode()

    /// The settings key for the choices made site by site.
    nonisolated static let sitesKey = "developer.sites"
    /// The settings key for local sites turning it on by themselves.
    nonisolated static let localKey = "developer.local"

    /// Sites turned on (true) or off (false) by hand, by host.
    @Published private(set) var sites: [String: Bool]
    /// Private choices last only until Eden quits.
    @Published private var shySites: [String: Bool] = [:]
    /// All reloads for this host skip the cache until Eden quits.
    @Published private var cacheOff: Set<String> = []

    /// Each page's presses of the bar's reload arrow: a count, and when the
    /// last one happened, so the turn still plays if reloading rebuilds the
    /// bar, and only on the page that was clicked.
    @Published private(set) var reloadSpins: [Tab.ID: Spin] = [:]

    struct Spin {
        var count: Int
        var at: Date
    }

    init(store: UserDefaults = Store.settings) {
        self.store = store
        sites = store.dictionary(forKey: Self.sitesKey) as? [String: Bool] ?? [:]
    }

    private let store: UserDefaults

    /// Tests can supply their own default without changing Settings.
    var localOverride: Bool?
    private var local: Bool { localOverride ?? Shared.prefs.developerLocal }

    /// The host as kept: lowercased, without IPv6's brackets.
    static func host(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        return host
    }

    /// A name or address that only ever means this Mac, or one a developer
    /// gave a site of their own: localhost and its subdomains, the loopback
    /// addresses, and .test, which is never a real site (RFC 6761).
    static func isLocal(_ host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.hasSuffix(".") { host.removeLast() }
        if host == "localhost" || host == "::1" || host == "0.0.0.0" { return true }
        if host.hasSuffix(".localhost") || host.hasSuffix(".test") { return true }
        // 127.0.0.0/8, written out in full.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127"
            && parts.allSatisfy { part in !part.isEmpty && part.count <= 3 && part.allSatisfy(\.isASCII) && UInt8(part) != nil }
    }

    /// Whether the page at `url` is in Developer Mode.
    func isOn(_ url: URL?, shy: Bool) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        if shy, let chosen = shySites[host] { return chosen }
        if let chosen = sites[host] { return chosen }
        return local && Self.isLocal(host)
    }

    func isOn(_ tab: Tab) -> Bool { isOn(tab.pageAddress, shy: tab.shy) }

    /// Turned on or off for the site at `url`. Back to what it would be by
    /// itself, nothing is kept.
    func set(_ on: Bool, for url: URL?, shy: Bool) {
        guard let host = Self.host(of: url) else { return }
        let byItself = local && Self.isLocal(host)
        if shy {
            shySites[host] = on
            return
        }
        if on == byItself { sites[host] = nil } else { sites[host] = on }
        if sites.isEmpty { store.removeObject(forKey: Self.sitesKey) } else { store.set(sites, forKey: Self.sitesKey) }
    }

    func toggle(_ tab: Tab) { set(!isOn(tab), for: tab.pageAddress, shy: tab.shy) }

    /// Whether reloads of the site at `url` skip the cache.
    func skipsCache(_ url: URL?) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        return cacheOff.contains(host)
    }

    func setSkipsCache(_ on: Bool, for url: URL?) {
        guard let host = Self.host(of: url) else { return }
        if on { cacheOff.insert(host) } else { cacheOff.remove(host) }
    }

    /// The bar's reload arrow on `tab` turns once more.
    func spinReload(_ tab: Tab.ID) {
        let now = Date()
        let count = (reloadSpins[tab]?.count ?? 0) + 1
        // Turns long finished are forgotten, so closed tabs leave nothing.
        reloadSpins = reloadSpins.filter { now.timeIntervalSince($0.value.at) < 5 }
        reloadSpins[tab] = Spin(count: count, at: now)
    }
}

extension Browser {
    var canToggleDeveloperMode: Bool { DevMode.host(of: active?.pageAddress) != nil }

    /// View › Developer Mode changes the site in front.
    func toggleDeveloperMode() {
        guard let tab = active else { return }
        DevMode.shared.toggle(tab)
    }
}

/// The tool whose tooltip the bar is showing, or about to.
private enum DevTool: Hashable {
    case inspector, reload, cache, copy, close
}

/// The bar's own timings: quick off the mark, gliding to a stop, and none
/// of it with Reduce Motion on.
private enum DevMotion {
    static var hover: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    }

    static var tip: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14)
    }

    static var press: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
    }

    /// One turn of the reload arrow, quick off the mark and easing into rest.
    static var spin: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.45)
    }
}

/// The bar, over the page's bottom corner while its site is in Developer
/// Mode: the whole address, then the tools.
struct DevBar: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject private var mode = DevMode.shared
    @ObservedObject private var packages = DevToolsPackages.shared
    /// For Settings' switch for local sites.
    @ObservedObject private var prefs = Shared.prefs

    @State private var barHovered = false
    @State private var hoveredTool: DevTool?
    /// A tooltip has shown since the pointer came on the bar: the next one
    /// comes at once, without the wait.
    @State private var tipShown = false
    @State private var copied = false
    /// The package tells us when its dock opens or closes. WebKit doesn't,
    /// so only its own inspector needs watching.
    private struct NativeWatch: Equatable {
        let tab: Tab.ID
        let pressed: Date
    }
    @State private var nativeOpen: Tab.ID?
    @State private var lastPress = Date.distantPast

    var body: some View {
        // The page that is on screen, never one only on its way: the bar
        // shows and copies the address of what the tab actually holds.
        if let url = tab.restAddress, mode.isOn(url, shy: tab.shy) {
            let noCache = mode.skipsCache(url)
            let spin = mode.reloadSpins[tab.id]
            let inspector = packages.choice.inspector(for: tab)
            let inspectorOpen = inspector == .full
                ? tab.built.map { packages.loadedPrimary?.inspecting(webView: $0) == true } ?? false
                : nativeOpen == tab.id
            HStack(spacing: 1) {
                badge
                address(url)
                Capsule()
                    .fill(Palette.hairline)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 4)
                tool(.inspector, symbol: "hammer", activeSymbol: "hammer.fill",
                     title: inspectorOpen ? "Close \(inspector.rawValue)" : inspector.rawValue,
                     detail: inspectorOpen ? "Put the inspector away"
                                           : "Inspect elements, styles and scripts",
                     keys: "view.inspector", on: inspectorOpen) {
                    browser.toggleInspector(on: tab)
                    if inspector == .web {
                        lastPress = Date()
                    }
                }
                tool(.reload, symbol: "arrow.clockwise", title: "Reload Ignoring Cache",
                     detail: "Load once fresh from the server", keys: "view.reloadOrigin",
                     spinCount: spin?.count ?? 0,
                     spinAt: spin?.at ?? .distantPast) {
                    mode.spinReload(tab.id)
                    tab.reload(fromOrigin: true)
                }
                tool(.cache,
                     symbol: "externaldrive.badge.xmark",
                     activeSymbol: "externaldrive.fill.badge.xmark",
                     title: noCache ? "Cache Off for This Site" : "Keep Cache Off",
                     detail: noCache ? "Reloads skip the cache — turn it back on"
                                     : "Skip the cache for this site's reloads",
                     on: noCache) {
                    mode.setSkipsCache(!noCache, for: url)
                }
                tool(.close, symbol: "xmark", title: "Turn Off Developer Mode",
                     detail: "Hide this bar for this site", keys: "view.developerMode",
                     danger: true) {
                    mode.set(false, for: url, shy: tab.shy)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 34)
            .background(Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(barHovered ? Palette.faint.opacity(0.75) : Palette.hairline,
                                            lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
            .coordinateSpace(.named("developerBar"))
            .padding(10)
            .onHover { inside in
                barHovered = inside
                if !inside {
                    withAnimation(DevMotion.tip) {
                        hoveredTool = nil
                        tipShown = false
                    }
                }
            }
            .animation(DevMotion.hover, value: barHovered)
            .transition(.opacity)
            .task(id: hoveredTool) {
                guard let tool = hoveredTool, !tipShown else { return }
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled, hoveredTool == tool else { return }
                withAnimation(DevMotion.tip) { tipShown = true }
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled else { return }
                copied = false
            }
            .task(id: inspector == .web ? NativeWatch(tab: tab.id, pressed: lastPress) : nil) {
                guard inspector == .web else { return }
                while !Task.isCancelled {
                    let open = tab.built.map { Browser.webInspectorOpen(on: $0) } ?? false
                    if open != (nativeOpen == tab.id) { nativeOpen = open ? tab.id : nil }
                    // Quick right after a click, while WebKit opens or
                    // closes it; at rest a look a second, not a busy loop.
                    let settling = Date().timeIntervalSince(lastPress) < 1
                    try? await Task.sleep(for: .milliseconds(settling ? 100 : 1000))
                }
            }
        }
    }

    private func hover(_ tool: DevTool, _ inside: Bool) {
        if inside {
            hoveredTool = tool
        } else if hoveredTool == tool {
            hoveredTool = nil
        }
    }

    private var badge: some View {
        Image(systemName: "chevron.left.forwardslash.chevron.right")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Palette.muted)
            .padding(.leading, 9)
            .padding(.trailing, 4)
    }

    /// The address and its copy icon are one control: one hover state, and
    /// a click anywhere on it copies the whole address.
    private func address(_ url: URL) -> some View {
        let hot = hoveredTool == .copy
        return Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            copied = true
        } label: {
            HStack(spacing: 4) {
                DevAddressFit(cap: 420) { DevAddressText(url: url) }
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(copied ? Palette.safe : hot ? Palette.ink : Palette.muted)
                    .frame(width: 22, height: 26)
                    .contentTransition(Motion.reduced ? .identity : .symbolEffect(.replace))
            }
            .frame(height: 26)
            .padding(.leading, 6)
            .padding(.trailing, 4)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hot ? Palette.wash : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(DevPress(scale: 0.985))
        .accessibilityLabel(copied ? "Copied" : "Copy address")
        .accessibilityValue(DevAddress(url).joined)
        .accessibilityHint(copied ? "The full address is on the clipboard"
                                  : "Copy the full address to the clipboard")
        .onHover { inside in hover(.copy, inside) }
        .overlay(alignment: .topTrailing) {
            if tipShown && hot {
                DevTip(title: copied ? "Copied" : "Copy Address",
                       detail: copied ? "The full address is on the clipboard"
                                      : "Copy the full address to the clipboard")
                    .transition(.devTip)
            }
        }
        .animation(DevMotion.hover, value: copied)
    }

    private func tool(_ kind: DevTool, symbol: String, activeSymbol: String? = nil,
                      title: String, detail: String? = nil,
                      keys: String? = nil, on: Bool = false,
                      spinCount: Int = 0, spinAt: Date = .distantPast,
                      danger: Bool = false, action: @escaping () -> Void) -> some View {
        DevToolButton(symbol: symbol, activeSymbol: activeSymbol, title: title, detail: detail,
                      keys: keys, on: on, spinCount: spinCount, spinAt: spinAt,
                      danger: danger, hovered: hoveredTool == kind,
                      tipShown: tipShown && hoveredTool == kind, action: action)
            .onHover { inside in hover(kind, inside) }
    }
}

/// A tool on the Developer Mode bar: its icon lights up and takes a wash
/// while the pointer is on it, gives a little under a press, and its
/// tooltip says what it does above the bar.
private struct DevToolButton: View {
    let symbol: String
    var activeSymbol: String? = nil
    let title: String
    var detail: String? = nil
    var keys: String? = nil
    var on = false
    var spinCount: Int = 0
    var spinAt: Date = .distantPast
    var danger = false
    var hovered = false
    var tipShown = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DevToolIcon(symbol: symbol, activeSymbol: activeSymbol, on: on,
                        foreground: foreground, fill: fill, shape: shape,
                        spinCount: spinCount, spinAt: spinAt)
        }
        .buttonStyle(DevPress())
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
        .overlay(alignment: .topTrailing) {
            if tipShown {
                DevTip(title: title, detail: detail,
                       keys: keys.flatMap { ShortcutStore.shared.key(for: $0)?.display })
                    .transition(.devTip)
            }
        }
        .animation(DevMotion.hover, value: hovered)
        .animation(DevMotion.hover, value: on)
    }

    /// Rounded squares like the other tools; the close button's trailing
    /// corners round further to nest inside the bar's capsule end.
    private var shape: AnyShape {
        if danger {
            return AnyShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7,
                                                   bottomTrailingRadius: 12, topTrailingRadius: 12,
                                                   style: .continuous))
        }
        return AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var foreground: Color {
        if danger { return Color(nsColor: .systemRed).opacity(hovered ? 1 : 0.85) }
        if on { return Palette.ground }
        return hovered ? Palette.ink : Palette.muted
    }

    /// On is a solid ink tile; off is clear until the pointer lights it.
    private var fill: Color {
        if on { return Palette.ink.opacity(hovered ? 0.88 : 1) }
        if danger { return hovered ? Color(nsColor: .systemRed).opacity(0.14) : .clear }
        return hovered ? Palette.wash : .clear
    }
}

private extension AnyTransition {
    /// A tooltip rises a hair out of the bar as it fades in, from the corner
    /// of the thing it belongs to.
    static var devTip: AnyTransition {
        .opacity
            .combined(with: .scale(scale: 0.96, anchor: .bottomTrailing))
            .combined(with: .offset(y: 4))
    }
}

/// The words of a tooltip: name and shortcut on one line, what it does
/// under it.
private struct DevTipContent: View {
    let title: String
    var detail: String? = nil
    var keys: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .lineLimit(1)
                if let keys {
                    Text(keys)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.ground.opacity(0.86))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Palette.ground.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.ground.opacity(0.68))
                    .lineLimit(1)
            }
        }
    }
}

/// A tool's icon tile. The symbol's replace morph is paced to land with the
/// tile's fill, so the black and the icon arrive together; the reload arrow
/// turns a whole turn on each pulse, even if the bar was rebuilt.
private struct DevToolIcon: View {
    let symbol: String
    var activeSymbol: String? = nil
    let on: Bool
    let foreground: Color
    let fill: Color
    let shape: AnyShape
    var spinCount: Int = 0
    var spinAt: Date = .distantPast
    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: on ? activeSymbol ?? symbol : symbol)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(foreground)
            .frame(width: 26, height: 26)
            // The replace morph runs at twice its default pace so the glyph
            // and the tile's fill, on DevMotion.hover, land together.
            .contentTransition(Motion.reduced ? .identity : .symbolEffect(.replace, options: .speed(2)))
            .rotationEffect(.degrees(angle))
            .background(fill, in: shape)
            .contentShape(shape)
            .animation(DevMotion.spin, value: angle)
            .onAppear { followSpin() }
            .onChange(of: spinCount) { _, _ in followSpin() }
    }

    private func followSpin() {
        guard spinCount > 0, !Motion.reduced else { return }
        let target = Double(spinCount) * 360
        // A pulse just now, on a bar that has only just come back: start a
        // fresh turn next runloop, so the change is seen and animated.
        if Date().timeIntervalSince(spinAt) < 0.6 {
            let base = target - 360
            if angle != base {
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { angle = base }
            }
            DispatchQueue.main.async {
                if angle != target { angle = target }
            }
        }
    }
}

/// A tooltip above the bar: the tool's name, what it does, and its shortcut
/// as a keycap, on the ink of the interface turned inside out.
private struct DevTip: View {
    let title: String
    var detail: String? = nil
    var keys: String? = nil

    var body: some View {
        DevTipContent(title: title, detail: detail, keys: keys)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Palette.ground.opacity(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 3)
            .fixedSize()
            // Keep the tip clear of the button and inside a narrow split
            // pane, even when the shortened address is only a few letters.
            .visualEffect { content, proxy in
                let left = proxy.frame(in: .named("developerBar")).minX
                return content.offset(x: max(0, -left), y: -(proxy.size.height + 8))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A tool gives a little while pressed, like the app's other controls.
private struct DevPress: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduced ? scale : 1)
            .animation(DevMotion.press, value: configuration.isPressed)
    }
}

/// Lays the address out at its natural width but never wider than `cap`, so
/// a short URL leaves the copy button beside it and a long one truncates.
private struct DevAddressFit: Layout {
    var cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let ideal = text.sizeThatFits(.unspecified)
        let width = min(ideal.width, min(cap, proposal.width ?? cap))
        let measured = text.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: measured.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// The bar's address text.
struct DevAddressText: View {
    let url: URL

    // The address with its host in ink and the rest quieter, so the site
    // reads at a glance without losing the path. Space runs out from the
    // path first; a host too long for the bar loses its start, never its
    // end, so paypal.com.evil.example can never read as paypal.com.
    var body: some View {
        let parts = DevAddress(url)
        func piece(_ text: String, ink: Bool) -> Text {
            Text(text)
                .font(.system(size: 11.5, weight: ink ? .medium : .regular, design: .monospaced))
                .foregroundColor(ink ? Palette.ink : Palette.muted)
        }
        return HStack(spacing: 0) {
            if !parts.lead.isEmpty {
                piece(parts.lead, ink: false)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
            }
            piece(parts.host, ink: true)
                .lineLimit(1)
                .truncationMode(.head)
                .layoutPriority(2)
            if !parts.rest.isEmpty {
                piece(parts.rest, ink: false)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(parts.joined)
    }
}

/// An address cut for the Developer Mode bar: the scheme, the host itself
/// (with its port), and everything after it. The host is the one the
/// address really goes to. A user name or password before an @ is left out
/// of what is shown, so paypal.com@evil.example
/// shows only evil.example; the copy button still copies the whole address.
struct DevAddress: Equatable {
    var lead: String
    var host: String
    var rest: String

    init(lead: String, host: String, rest: String) {
        self.lead = lead
        self.host = host
        self.rest = rest
    }

    init(_ url: URL) {
        let raw = url.absoluteString
        guard let parts = URLComponents(string: raw), parts.string == raw,
              let host = parts.rangeOfHost, !host.isEmpty, let whole = parts.string
        else {
            // Never the whole address as the "host": cut at its start, its
            // path could end in another site's name. Only the host, if any.
            if let name = url.host(percentEncoded: true), !name.isEmpty, let scheme = url.scheme {
                let bracketed = name.contains(":") && !name.hasPrefix("[") ? "[\(name)]" : name
                self.init(lead: scheme + "://", host: bracketed + (url.port.map { ":\($0)" } ?? ""), rest: "")
            } else {
                self.init(lead: "", host: raw, rest: "")
            }
            return
        }
        let end = parts.rangeOfPort?.upperBound ?? host.upperBound
        // The brackets of an IPv6 host sit just outside its range.
        var start = host.lowerBound, stop = end
        if start > whole.startIndex, whole[whole.index(before: start)] == "[" {
            start = whole.index(before: start)
        }
        if parts.rangeOfPort == nil, stop < whole.endIndex, whole[stop] == "]" {
            stop = whole.index(after: stop)
        }
        // The lead ends where the user name starts, so "user:pw@" is dropped.
        let leadEnd = parts.rangeOfUser?.lowerBound ?? parts.rangeOfPassword?.lowerBound ?? start
        self.init(lead: String(whole[..<min(leadEnd, start)]), host: String(whole[start..<stop]),
                  rest: String(whole[stop...]))
    }

    /// The address as the bar shows it: the copied one without its user name.
    var joined: String { lead + host + rest }
}
