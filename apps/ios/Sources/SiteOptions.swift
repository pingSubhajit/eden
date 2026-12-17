import EdenCore
import SwiftUI
import WebKit

/// A host's reading size and the kind of page it should send. A private
/// tab keeps its own choices in memory for just that tab.
struct SiteOptions: Codable, Equatable {
    var percent = 100
    var desktop: Bool?
    static let sizes = [75, 85, 90, 100, 110, 125, 150, 175, 200]
}

extension Tab {
    func options(for host: String) -> SiteOptions {
        (isPrivate ? privateSites[host] : browser?.settings.sites[host]) ?? SiteOptions()
    }

    func setOptions(_ options: SiteOptions, for host: String) {
        guard url?.host()?.lowercased() == host, let browser else { return }
        let previous = self.options(for: host)
        guard previous.desktop == options.desktop || canChangeMode else { return }
        let kept = options == SiteOptions() ? nil : options
        if isPrivate {
            privateSites[host] = kept
        } else {
            browser.settings.sites[host] = kept
        }
        if previous.desktop != options.desktop {
            if isBuilt { reload() }
        } else {
            for tab in browser.tabs where tab === self || (!isPrivate && !tab.isPrivate) {
                if tab.url?.host()?.lowercased() == host { tab.applyTextSize() }
            }
        }
    }

    /// Change only the text. Removing our sheet restores whatever the
    /// page itself specified, including its own accessibility rules.
    func applyTextSize() {
        guard let host = url?.host()?.lowercased() else { return }
        guard isBuilt, let encoded = try? JSONEncoder().encode(host) else { return }
        let size = options(for: host).percent
        // The address bar may have moved on while the previous document
        // is still on screen. Check the document again inside WebKit.
        run("""
        (() => {
          if (location.hostname.toLowerCase() !== \(String(decoding: encoded, as: UTF8.self))) return;
          const old = globalThis.edenSizeSheet;
          if (old) document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== old);
          if (\(size) === 100) return;
          const sheet = new CSSStyleSheet();
          sheet.replaceSync(':root, :root body, :root body * { -webkit-text-size-adjust: \(size)% !important; }');
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
          globalThis.edenSizeSheet = sheet;
        })();
        """)
    }
}

struct SiteControls: View {
    let tab: Tab
    let host: String
    var done: () -> Void = {}
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let choice = tab.options(for: host)
        let desktop = choice.desktop ?? (UIDevice.current.userInterfaceIdiom == .pad)
        let title = desktop ? "Request Mobile Site" : "Request Desktop Site"
        let symbol = desktop ? "iphone" : "desktopcomputer"
        if width == .regular {
            Menu("Text Size (\(choice.percent)%)", systemImage: "textformat.size") {
                ForEach(SiteOptions.sizes, id: \.self) { size in
                    Button("\(size)%") { resize(size) }
                }
            }
            Button(title, systemImage: symbol) { request(!desktop) }
                .disabled(!tab.canChangeMode)
        } else {
            let step = SiteOptions.sizes.firstIndex(of: choice.percent) ?? 3
            HStack(spacing: 0) {
                Text("Text Size").font(.callout)
                Spacer(minLength: 0)
                Button("Smaller Text", systemImage: "minus") { resize(SiteOptions.sizes[step - 1]) }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .disabled(step == 0)
                Button("\(choice.percent)%") { resize(100) }
                    .font(.callout.monospacedDigit())
                    .accessibilityHint("Resets text size")
                    .accessibilityIdentifier("site-size")
                Button("Larger Text", systemImage: "plus") { resize(SiteOptions.sizes[step + 1]) }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .disabled(step == SiteOptions.sizes.count - 1)
                    .accessibilityIdentifier("site-larger")
            }
            .padding(.horizontal, Metrics.menuRowInset)
            .tint(Palette.ink)
            Palette.hairline.frame(height: 1).padding(.leading, Metrics.menuLineInset)
            Button { request(!desktop) } label: {
                HStack(spacing: Metrics.menuRowGap) {
                    Image(systemName: symbol).frame(width: Metrics.menuSymbol)
                    Text(title)
                    Spacer(minLength: 0)
                }
                .font(.callout)
                .padding(.horizontal, Metrics.menuRowInset)
                .frame(minHeight: Metrics.menuRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressed())
            .disabled(!tab.canChangeMode)
            .accessibilityIdentifier("site-mode")
            Palette.hairline.frame(height: 1).padding(.leading, Metrics.menuLineInset)
        }
    }

    private func resize(_ percent: Int) {
        Feel.tick.play()
        var options = tab.options(for: host)
        options.percent = percent
        tab.setOptions(options, for: host)
    }

    private func request(_ desktop: Bool) {
        Feel.tick.play()
        done()
        var options = tab.options(for: host)
        options.desktop = desktop
        tab.setOptions(options, for: host)
    }
}
