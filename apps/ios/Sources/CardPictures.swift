import EdenCore
import UIKit
import WebKit

// Pictures of pages for the tab overview's cards. A tab whose page has been
// seen has its own (Tab.capture), and an ordinary one's is kept on disk by
// its page (PagePictures, as the Mac's hover cards keep theirs), so a tab
// brought back at the next launch shows its page at once.
// One with none at all has its page loaded out of sight, behind the app, and
// photographed there, the tabs nearest the one in front first, one at a
// time, while the overview is open. Never on disk for a private tab, and
// Clear History takes them all.

@MainActor
final class CardPictures {
    static let shared = CardPictures()
    /// The other devices' cards, and where every picture is kept on disk.
    let fronts: RemotePictures.Fronts
    private var pages: PagePictures { fronts.pages }

    /// The app has the one set (`shared`). A test's browser has its own, so
    /// one that clears history can't reach a picture another is taking.
    init(fronts: RemotePictures.Fronts = RemotePictures.Fronts()) {
        self.fronts = fronts
    }

    /// To take before drawing a picture to keep (PagePictures).
    func ticket() -> PagePictures.Ticket { pages.ticket() }

    /// Tabs still to have a picture, nearest the one in front first.
    private var waiting: [Tab] = []
    private var working = false
    /// Where a page is loaded and photographed out of sight: behind the
    /// app's own view, in its window.
    private var stage: UIView?

    /// The longest a page has to load before it is photographed as it is.
    static let patience: TimeInterval = 10

    /// WebKit reserves the clock's space but Eden paints it above the
    /// web view. Include that colour in the picture before it is reused
    /// by another card, where the original tab may no longer exist.
    nonisolated struct Clock: Sendable {
        let colour: UIColor
        let share: CGFloat

        func draw(in bounds: CGRect, scale: CGFloat, context: UIGraphicsImageRendererContext) {
            let height = ceil(bounds.height * share * scale) / scale
            colour.setFill()
            context.fill(CGRect(origin: bounds.origin, size: CGSize(width: bounds.width, height: height)))
        }
    }

    /// The part of a picture a card shows, in shares of it. One taller than
    /// the card, from a window of another shape, is cut at its foot and not
    /// at both ends: a page is known by its top.
    nonisolated static func shown(_ picture: CGSize, on card: CGSize) -> CGRect {
        guard picture.width > 0, picture.height > 0, card.width > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(x: 0, y: 0, width: 1, height: min(1, picture.width * card.height / card.width / picture.height))
    }

    /// The tab checks the document and clear-history ticket again
    /// when the card returns from the background queue.
    nonisolated static func thumbnail(_ image: UIImage, clock: Clock? = nil) -> UIImage {
        let width: CGFloat = 290
        let size = CGSize(width: width, height: (image.size.height * width / max(1, image.size.width)).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let bounds = CGRect(origin: .zero, size: size)
            image.draw(in: bounds)
            clock?.draw(in: bounds, scale: format.scale, context: context)
        }
    }

    private let writes = DispatchQueue(label: "Eden.cardPictures", qos: .utility)

    /// An ordinary tab's picture of `url`, drawn with the website store
    /// `store`, kept for the next launch; `ticket` taken before it was drawn.
    func keep(_ picture: UIImage, for url: URL, store: UUID?, ticket: PagePictures.Ticket) {
        writes.async { [pages] in
            guard let data = picture.jpegData(compressionQuality: 0.72) else { return }
            pages.keep(data, for: url, store: store, ticket: ticket)
        }
    }

    /// Pictures for `tabs`, in their order: those kept on disk first, then
    /// the rest by loading their pages out of sight.
    func want(_ tabs: [Tab]) {
        waiting = tabs.filter { $0.snapshot == nil && $0.url != nil }
        guard !working, !waiting.isEmpty else { return }
        working = true
        Task {
            await work()
            working = false
        }
    }

    /// The overview gone: no more pages loaded for it.
    func stop() {
        waiting = []
    }

    /// Clear History: every picture kept goes.
    func forgetAll() {
        fronts.clear()
        fronts.saved.forgetAll()
        pages.forgetAll()
    }

    private func work() async {
        // Those kept on disk: quick, so all of them first.
        for tab in waiting where !tab.isPrivate {
            guard tab.snapshot == nil, let url = tab.url else { continue }
            let ticket = ticket()
            let data = await pages.kept(for: url, store: tab.storeID)
            if let data, let picture = UIImage(data: data),
               ticket == self.ticket(), tab.url == url { tab.adopt(snapshot: picture) }
        }
        // The rest, one page at a time.
        while !waiting.isEmpty {
            let tab = waiting.removeFirst()
            // Closed pins and group members stay asleep until picked.
            guard tab.snapshot == nil, tab.url != nil, !tab.restsAtHome, !tab.putAway else { continue }
            await photograph(tab)
        }
    }

    /// `tab`'s page, made and loaded if it wasn't, behind the app where it
    /// can't be seen, and photographed once it has drawn.
    private func photograph(_ tab: Tab) async {
        guard let stage = stageInWindow() else { return }
        let page = tab.webView
        // Shown somewhere already: its own picture comes from there.
        guard page.superview == nil else { return }
        page.scrollView.contentInsetAdjustmentBehavior = .never
        page.translatesAutoresizingMaskIntoConstraints = true
        page.frame = stage.bounds
        stage.addSubview(page)
        defer { if page.superview === stage { page.removeFromSuperview() } }
        let deadline = Date().addingTimeInterval(Self.patience)
        try? await Task.sleep(for: .milliseconds(300))
        while page.superview === stage, page.isLoading || page.estimatedProgress < 1, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(150))
        }
        // A moment to draw what it has loaded.
        try? await Task.sleep(for: .milliseconds(350))
        guard page.superview === stage else { return }
        _ = await tab.capture()
    }

    func stageInWindow() -> UIView? {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        guard let window else { return nil }
        if let stage, stage.window === window {
            stage.frame = window.bounds
            return stage
        }
        let made = UIView(frame: window.bounds)
        made.isUserInteractionEnabled = false
        made.accessibilityElementsHidden = true
        made.clipsToBounds = true
        // Under the app's own view, which covers it.
        window.insertSubview(made, at: 0)
        stage = made
        return made
    }
}
