import EdenCore
import SwiftUI
import WebKit

/// A host's reading size and the kind of page it should send. A private
/// tab keeps its own choices in memory for just that tab.
struct SiteOptions: Codable, Equatable {
    /// A mode override must not pin the size to yesterday's default.
    var percent: Int?
    var desktop: Bool?
    static let sizes = [75, 85, 90, 100, 110, 125, 150, 175, 200]
}

extension Tab {
    func options(for host: String) -> SiteOptions {
        (isPrivate ? privateSites[host] : browser?.settings.sites[host])
            ?? SiteOptions()
    }

    func textSize(for host: String) -> Int {
        options(for: host).percent ?? browser?.settings.phone.textSize ?? 100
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
                if tab.url?.host()?.lowercased() == host { tab.applyPageStyle() }
            }
        }
    }

    /// Keep the filter with the sheet that applies it. The page may
    /// already be dark, even when Dark websites is switched on.
    var pageStyleScript: String? {
        guard let host = url?.host()?.lowercased(),
              let encoded = try? JSONEncoder().encode(host) else { return nil }
        let size = textSize(for: host)
        let dark = !isReading && browser?.settings.phone.darkPages == true
        // The address bar may have moved on while the previous document
        // is still on screen. Check the document again inside WebKit.
        return """
        (() => {
          if (location.hostname.toLowerCase() !== \(String(decoding: encoded, as: UTF8.self))) return;
          const old = globalThis.edenPageStyle;
          if (old) {
            document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== old.sheet);
            delete globalThis.edenPageStyle;
          }
          const rules = [];
          let darkened = false;
          if (\(size) !== 100) {
            rules.push(':root, :root body, :root body * { -webkit-text-size-adjust: \(size)% !important; }');
          }
          const root = document.documentElement;
          if (\(dark) && document.body && getComputedStyle(root).filter === 'none') {
            // Some pages paint a full-screen container and leave the body clear.
            const w = innerWidth, h = innerHeight;
            let surface = document.elementFromPoint(w / 2, h / 2);
            while (surface && surface !== document.body && surface !== root) {
              const box = surface.getBoundingClientRect();
              if (box.width >= w * 0.9 && box.height >= h * 0.9) break;
              surface = surface.parentElement;
            }
            let light = !getComputedStyle(root).colorScheme.includes('dark');
            const pen = document.createElement('canvas').getContext('2d');
            if (pen) {
              for (let e = surface || document.body; e; e = e.parentElement) {
                pen.clearRect(0, 0, 1, 1);
                pen.fillStyle = getComputedStyle(e).backgroundColor;
                pen.fillRect(0, 0, 1, 1);
                const [r, g, b, alpha] = pen.getImageData(0, 0, 1, 1).data;
                if (alpha <= 127) continue;
                light = 0.213 * r + 0.715 * g + 0.072 * b > 155;
                break;
              }
            }
            if (light) {
              darkened = true;
              const invert = 'filter: invert(1) hue-rotate(180deg) !important;';
              rules.push(':root { background-color: white; ' + invert + ' }',
                         'img,video,canvas,picture > img,iframe { ' + invert + ' }');
            }
          }
          if (!rules.length) return;
          const sheet = new CSSStyleSheet();
          sheet.replaceSync(rules.join(' '));
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
          globalThis.edenPageStyle = { sheet, darkened };
        })();
        """
    }
}

struct SiteControls: View {
    let tab: Tab
    let host: String
    var done: () -> Void = {}
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let choice = tab.options(for: host)
        let size = tab.textSize(for: host)
        let desktop = choice.desktop ?? (tab.browser?.settings.phone.desktop == true || UIDevice.current.userInterfaceIdiom == .pad)
        let title = desktop ? "Request Mobile Site" : "Request Desktop Site"
        let symbol = desktop ? "iphone" : "desktopcomputer"
        if width == .regular {
            Menu("Text Size (\(size)%)", systemImage: "textformat.size") {
                ForEach(SiteOptions.sizes, id: \.self) { size in
                    Button("\(size)%") { resize(size) }
                }
            }
            Button(title, systemImage: symbol) { request(!desktop) }
                .disabled(!tab.canChangeMode)
        } else {
            let step = SiteOptions.sizes.firstIndex(of: size) ?? 3
            HStack(spacing: 0) {
                Text("Text Size").font(.callout)
                Spacer(minLength: 0)
                Button("Smaller Text", systemImage: "minus") { resize(SiteOptions.sizes[step - 1]) }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .disabled(step == 0)
                Button("\(size)%") { resize(nil) }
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

    private func resize(_ percent: Int?) {
        Feel.tick.play()
        var options = tab.options(for: host)
        options.percent = percent == tab.browser?.settings.phone.textSize ? nil : percent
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
