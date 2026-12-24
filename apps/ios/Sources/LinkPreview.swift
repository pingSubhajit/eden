import EdenCore
import SwiftUI
import UIKit
import WebKit

// A link held on a page: the page it leads to, live, in a card over the one
// you're on, the page under it quietened. Scroll it to look further; tap it
// to go there; or pick from the menu under it. A tap anywhere else puts it
// away. Eden's own, not the system's preview: WebKit's menu is kept off web
// links by a style on every page (LinkHold.callout), so a hold on one does
// only this.

/// Over everything, on iPhone and iPad: the preview, while there is one.
struct LinkPreview: View {
    let browser: Browser

    var body: some View {
        ZStack {
            if let peek = browser.peek {
                Palette.veil
                    .ignoresSafeArea()
                    .putAway(browser.dropPeek)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                PreviewCard(browser: browser, peek: peek)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: browser.peek?.id)
    }
}

/// The page in its card, its site over it, and the menu under it.
private struct PreviewCard: View {
    let browser: Browser
    let peek: Browser.Peek

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.floating, style: .continuous) }

    var body: some View {
        GeometryReader { space in
            ScrollView {
                cardContent(height: space.size.height)
                    .frame(minHeight: space.size.height)
                    .frame(maxWidth: .infinity)
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture { browser.dropPeek() })
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func cardContent(height: CGFloat) -> some View {
        let tab = peek.tab
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if tab.isLoading {
                    LoadingRing().foregroundStyle(Palette.muted)
                } else if tab.isPrivate {
                    Image(systemName: "eye.slash")
                } else {
                    Image(systemName: "globe")
                }
                Text(tab.title.isEmpty ? Address.pretty(peek.url) : tab.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .accessibilityElement(children: .combine)

            Group {
                if let failure = tab.failure {
                    FailurePage(failure: failure, retryLabel: tab.retryLabel, retry: tab.retry)
                } else if tab.previewIsFile {
                    ContentUnavailableView("Download", systemImage: "arrow.down.circle",
                                           description: Text("Open the link to download this file."))
                } else {
                    PreviewStage(tab: tab, tapped: browser.openPeek)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Preview of \(tab.title.isEmpty ? Address.pretty(peek.url) : tab.title)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens the page")
                        .accessibilityAction { browser.openPeek() }
                        .accessibilityIdentifier("link-preview")
                }
            }
            .frame(maxWidth: .infinity, minHeight: max(200, height * 0.52))
            .background(Palette.ground)
            .clipShape(card)
            .overlay { card.strokeBorder(Palette.hairline, lineWidth: 1) }
            .shadow(color: .black.opacity(0.18), radius: 22, y: 8)

            PreviewMenu(browser: browser, peek: peek)
                .frame(maxWidth: Metrics.previewMenuWidth)
        }
        .frame(maxWidth: Metrics.previewWidth)
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, browser.dropPeek)
        .accessibilityAction(named: "Close Preview", browser.dropPeek)
    }
}

/// Open, Open in New Tab, Open in Private Tab, Copy Link and Share, on a
/// pane of glass: each felt as a tap, and each putting the preview away.
private struct PreviewMenu: View {
    let browser: Browser
    let peek: Browser.Peek

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.previewMenu, style: .continuous) }

    private struct Item: Identifiable {
        let title: String
        let symbol: String
        let identifier: String
        let act: () -> Void
        var id: String { identifier }
    }

    private var items: [Item] {
        let url = peek.url
        var list = [
            Item(title: "Open", symbol: "arrow.up.right.square", identifier: "preview-open", act: browser.openPeek),
            Item(title: "Open in New Tab", symbol: "plus.square.on.square", identifier: "preview-new-tab",
                 act: { browser.keepPeek() }),
        ]
        if browser.hasRoomBeside(peek.opener) {
            list.append(Item(title: "Open in Split View", symbol: "rectangle.split.2x1", identifier: "preview-split") {
                browser.keepPeek(inSplit: true)
            })
        }
        // A private page's new tab is private already.
        if !peek.opener.isPrivate {
            list.append(Item(title: "Open in Private Tab", symbol: "eye.slash", identifier: "preview-private") {
                browser.dropPeek()
                browser.newTab(url: url, private: true, select: false, after: peek.opener)
            })
        }
        list += [
            Item(title: "Copy Link", symbol: "doc.on.doc", identifier: "preview-copy") {
                browser.dropPeek()
                UIPasteboard.general.url = url
            },
            Item(title: "Share", symbol: "square.and.arrow.up", identifier: "preview-share") {
                browser.dropPeek()
                // Once the preview has gone, so the sheet comes up over the
                // page rather than going with it.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(Tokens.Motion.quick * 2))
                    ShareSheet.present(url)
                }
            },
        ]
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Palette.hairline.frame(height: 1).padding(.leading, Metrics.menuRowInset) }
                Button {
                    Feel.tick.play()
                    item.act()
                } label: {
                    HStack(spacing: Metrics.menuRowGap) {
                        Text(item.title).font(.callout)
                        Spacer(minLength: 0)
                        Image(systemName: item.symbol)
                            .font(.callout)
                            .frame(width: Metrics.menuSymbol)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, Metrics.menuRowInset)
                    .frame(minHeight: Metrics.previewRow)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Pressed())
                .accessibilityIdentifier(item.identifier)
            }
        }
        .clipShape(shape)
        .background(Palette.underGlass, in: shape)
        .glassEffect(.regular, in: shape)
    }
}

/// The previewed page's own web view, scrolled by the finger; a tap on it
/// opens it. A separate scroll view takes the touches so no button or
/// script on the page receives the tap that opens the preview.
private struct PreviewStage: UIViewRepresentable {
    let tab: Tab
    let tapped: () -> Void

    func makeUIView(context: Context) -> Holder { Holder() }

    func updateUIView(_ holder: Holder, context: Context) {
        // Only while it is still a preview: kept as a tab, the page is the
        // tab's to show, and this lets go of it.
        guard tab.peeking else { return }
        holder.hold(tab.webView, tapped: tapped)
    }

    static func dismantleUIView(_ holder: Holder, coordinator: ()) {
        holder.letGo()
    }

    final class Holder: UIView, UIScrollViewDelegate {
        private weak var page: WKWebView?
        private let surface = UIScrollView()
        private var size: NSKeyValueObservation?
        private var tapped: (() -> Void)?

        func hold(_ next: WKWebView, tapped: @escaping () -> Void) {
            if next.superview !== self {
                next.removeFromSuperview()
                next.translatesAutoresizingMaskIntoConstraints = true
                next.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                next.frame = bounds
                // Nothing lies over it in its card: no bar, no clock.
                next.obscuredContentInsets = .zero
                next.scrollView.contentInset = .zero
                next.scrollView.contentInsetAdjustmentBehavior = .never
                addSubview(next)
            }
            self.tapped = tapped
            guard page !== next else { return }
            page = next
            surface.frame = bounds
            surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            surface.contentInsetAdjustmentBehavior = .never
            surface.delegate = self
            surface.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(open)))
            addSubview(surface)
            size = next.scrollView.observe(\.contentSize, options: [.initial, .new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.surface.contentSize = scroll.contentSize }
            }
        }

        @objc private func open() { tapped?() }

        func scrollViewDidScroll(_ scroll: UIScrollView) {
            guard let page, page.superview === self else { return }
            page.scrollView.contentOffset = scroll.contentOffset
        }

        func letGo() {
            size = nil
            surface.delegate = nil
            tapped = nil
        }
    }
}

/// A finger held still on a page: where, for the page to say whether a link
/// is there (Tab.held). Beside WebKit's own gestures, never in their way.
final class LinkHold: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
    private let found: (CGPoint) -> Void

    init(found: @escaping (CGPoint) -> Void) {
        self.found = found
        super.init(target: nil, action: nil)
        minimumPressDuration = Tokens.Motion.hold
        delegate = self
        addTarget(self, action: #selector(held))
    }

    @objc private func held() {
        guard state == .began, let page = view as? WKWebView else { return }
        found(location(in: page.scrollView))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// The link under a point of the document, `x` and `y`, if it leads to a
    /// web page: its address, or null.
    static let probe = """
    var e = document.elementFromPoint(x - window.scrollX, y - window.scrollY);
    var a = e && e.closest ? e.closest('a[href]') : null;
    return a && /^https?:/i.test(a.href) ? a.href : null;
    """

    /// Keeps the system's own link menu and preview off links to web pages,
    /// written whole or as a path (/a, ./a, #top, ?q=, page.html): only a
    /// link to another app (mailto:, tel:) keeps it.
    static let callout = """
    (function () {
      var s = document.createElement('style');
      s.textContent = 'a[href] { -webkit-touch-callout: none !important; } '
        + 'a[href*=":"]:not([href^="http:" i]):not([href^="https:" i]):not([href^="/"])'
        + ':not([href^="."]):not([href^="#"]):not([href^="?"]) { -webkit-touch-callout: default !important; }';
      (document.head || document.documentElement).appendChild(s);
    })();
    """
}
