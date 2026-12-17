import EdenCore
import SwiftUI
import UIKit
import WebKit

extension EnvironmentValues {
    /// How much of the page's bottom the browser's own bar covers, the page
    /// running on under it (PhoneBrowser).
    @Entry var pageCovered: CGFloat = 0
    /// What lies over the screen's foot now, the keyboard and the field on
    /// it included while typing (PhoneBrowser): the start page keeps its
    /// tiles just above it, by the thumb, where a page's own content is told
    /// only `pageCovered`, as the page stays still under the veil.
    @Entry var footNow: CGFloat = 0
    /// How much of its top the status bar covers, the page running on up
    /// under it as in Safari (PhoneBrowser). None where the page starts below
    /// a bar of the browser's own (PadBrowser).
    @Entry var pageTop: CGFloat = 0
    /// Told how far a finger moves the page, so the bar can fold out of the
    /// way as it is read (PhoneBrowser). Nothing is told by default.
    @Entry var barTuck: BarTuck?
}

/// The tab's page, in a plain view that swaps web views as tabs change:
/// each tab keeps its own, with its scroll and its history, while it isn't
/// shown.
struct PageView: UIViewRepresentable {
    let tab: Tab
    @Environment(\.pageCovered) private var covered
    @Environment(\.pageTop) private var top
    @Environment(\.barTuck) private var tuck

    func makeCoordinator() -> ScrollFollower { ScrollFollower() }

    func makeUIView(context: Context) -> PageHost {
        let host = PageHost()
        host.show(tab.webView)
        context.coordinator.follow(tab.webView.scrollView)
        return host
    }

    func updateUIView(_ host: PageHost, context: Context) {
        context.coordinator.tuck = tuck
        let page = tab.webView
        if page.superview !== host {
            host.show(page)
            context.coordinator.follow(page.scrollView)
        }
        host.edges(bottom: covered)
        host.lightness(tab.isLight)
        // The strip under the bar lower as the bar folds, told by the bar's
        // own fold rather than through this view, which isn't drawn again
        // as the page scrolls.
        tuck?.foldMoved = { [weak host] fold, animated in host?.folded(fold, animated: animated) }
        // The page told what lies over it — the status bar above, the bar
        // and the home indicator below — so it starts clear of the one and
        // ends clear of the other, scrolling on under both, and what it
        // keeps fixed at its top or bottom is kept out from under them.
        // Every page the same way, whatever covered it before: the insets
        // are these alone, never the system's guess beside them.
        let scroll = page.scrollView
        scroll.contentInsetAdjustmentBehavior = .never
        let obscured = UIEdgeInsets(top: top, left: 0, bottom: covered, right: 0)
        guard page.obscuredContentInsets != obscured else { return }
        // A page at its top stays at its top, now further down.
        let atTop = scroll.contentOffset.y <= -scroll.contentInset.top
        page.obscuredContentInsets = obscured
        scroll.contentInset.top = top
        scroll.contentInset.bottom = covered
        scroll.verticalScrollIndicatorInsets.top = top
        scroll.verticalScrollIndicatorInsets.bottom = covered
        if atTop { scroll.contentOffset.y = -top }
    }
}

/// Holds the page shown, and over its foot where the bar lies a blur that
/// softens the page toward the screen's edge (LayeredBlur), so what lies
/// there stays legible on any page while the page under the bar is still
/// the page. As tall as the bar covers, lower as the bar folds, and drawn
/// in the page's own lightness, so a white page in dark mode isn't darkened
/// under the bar. The status bar has the page's own colour behind it
/// instead (ClockBand).
final class PageHost: UIView {
    private let blur = LayeredBlur()
    private var blurHeight: NSLayoutConstraint?
    /// What the bar covers open, the home indicator's room beneath it
    /// included.
    private var covered: CGFloat = 0
    private var fold: CGFloat = 0

    init() {
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        let blurHeight = blur.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurHeight,
        ])
        self.blurHeight = blurHeight
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// `page` in place of the one shown, under the blur.
    func show(_ page: WKWebView) {
        subviews.filter { $0 is WKWebView }.forEach { $0.removeFromSuperview() }
        page.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(page, at: 0)
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: leadingAnchor),
            page.trailingAnchor.constraint(equalTo: trailingAnchor),
            page.topAnchor.constraint(equalTo: topAnchor),
            page.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // The blur under the bar is Eden's own, and the page's own colour
        // runs up behind the clock: none of the system's edges.
        page.scrollView.topEdgeEffect.isHidden = true
        page.scrollView.bottomEdgeEffect.isHidden = true
    }

    /// How much the bar covers of the page's foot, open.
    func edges(bottom: CGFloat) {
        guard bottom != covered else { return }
        covered = bottom
        place(animated: false)
    }

    /// The bar folded this far: the blur lower with it, on the bar's own
    /// spring when it settles.
    func folded(_ fold: CGFloat, animated: Bool) {
        guard fold != self.fold else { return }
        self.fold = fold
        place(animated: animated)
    }

    /// The page's lightness, which the blur under the bar is drawn in.
    func lightness(_ light: Bool?) {
        let style: UIUserInterfaceStyle = light.map { $0 ? .light : .dark } ?? .unspecified
        if blur.overrideUserInterfaceStyle != style { blur.overrideUserInterfaceStyle = style }
    }

    private func place(animated: Bool) {
        // Folded, the bar covers this much less, whatever the home
        // indicator's room beneath it; never below nothing (an iPad's page
        // has no bar below).
        let saved = Tokens.Metrics.foot(safe: 0) - Tokens.Metrics.foot(safe: 0, folded: true)
        let folded = max(0, covered - saved)
        let height = covered - (covered - folded) * fold
        // Nothing to blur where nothing lies over the page's foot.
        blur.isHidden = height == 0
        guard blurHeight?.constant != height else { return }
        blurHeight?.constant = height
        guard animated, window != nil else { return }
        if Motion.reduced {
            UIView.animate(withDuration: Tokens.Motion.quick, delay: 0, options: .curveEaseOut) {
                self.layoutIfNeeded()
            }
        } else {
            let spring = Tokens.Motion.settle
            UIView.animate(springDuration: spring.response, bounce: 1 - spring.damping) {
                self.layoutIfNeeded()
            }
        }
    }
}

/// A blur that grows toward its foot, with no tint of its own: the page
/// shows through, only softer the lower it is. UIKit has no public blur
/// that varies, so it is a few plain blurs of rising strength
/// (Tokens.Blur), each held part-way through its animation, where the
/// radius has moved and the material's tint not yet, and each shown over a
/// band that overlaps the next. With Reduce Transparency on, none: the page
/// as it is.
final class LayeredBlur: UIView {
    private var layers: [(view: UIVisualEffectView, mask: GradientView)] = []
    private var animators: [UIViewPropertyAnimator] = []

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        for step in Tokens.Blur.steps {
            let view = UIVisualEffectView(effect: nil)
            // A mask view, not a mask layer: an effect view drops its blur
            // under a layer's mask.
            let mask = GradientView()
            let start = max(0, step.from - Tokens.Blur.fadeAbove)
            let end = min(1, step.from + Tokens.Blur.fadeBelow)
            mask.gradient?.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
            mask.gradient?.locations = [NSNumber(value: Double(start)), NSNumber(value: Double(end))]
            view.mask = mask
            addSubview(view)
            layers.append((view, mask))
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hold),
                           name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        // A blur held part-way loses its place while the app is away.
        center.addObserver(self, selector: #selector(hold), name: UIApplication.didBecomeActiveNotification, object: nil)
        // Held with the look they were made in: made again as it changes.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LayeredBlur, _) in
            view.hold()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func hold() {
        release()
        // Held only in a window, where they take.
        guard window != nil else { return }
        let solid = UIAccessibility.isReduceTransparencyEnabled
        for (layer, step) in zip(layers, Tokens.Blur.steps) {
            layer.view.effect = nil
            layer.view.isHidden = solid
            guard !solid else { continue }
            let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
                layer.view.effect = UIBlurEffect(style: .regular)
            }
            animator.pausesOnCompletion = true
            animator.fractionComplete = step.strength
            animators.append(animator)
        }
    }

    /// Held once in a window, and let go out of one: a paused animator is
    /// never left to be released mid-way.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { hold() } else { release() }
    }

    private func release() {
        animators.forEach { $0.stopAnimation(true) }
        animators = []
    }

    // Should it go without leaving a window first, still never a paused
    // animator let go mid-way.
    isolated deinit {
        release()
    }

    // Laid out with the strip, inside its spring as it folds, so the bands
    // grow and shrink with it rather than jump to their end.
    override func layoutSubviews() {
        super.layoutSubviews()
        for layer in layers {
            layer.view.frame = bounds
            layer.mask.frame = layer.view.bounds
        }
    }

    /// A view drawn as a vertical gradient, for a mask.
    final class GradientView: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        var gradient: CAGradientLayer? { layer as? CAGradientLayer }
    }
}

/// Watches the page shown being scrolled by a finger, and the fling after
/// it, and moves the bar's fold (BarTuck) by as far as the page goes.
@MainActor
final class ScrollFollower: NSObject {
    weak var tuck: BarTuck?
    private var watching: NSKeyValueObservation?
    private weak var scroll: UIScrollView?
    private var last: CGFloat = 0
    /// Where the page's end was when the bar came back there: it stays
    /// until the page is truly left, back up it.
    private var heldAt: CGFloat?
    /// Whether the finger on the page now took it at its end — only such a
    /// pull, a second one after reaching the end, brings the bar back there.
    /// Lost as soon as the page leaves its end, so reading back down to it
    /// later starts over.
    private var tookAtEnd = false
    /// Waits for a fling to stop, for the bar to settle then.
    private var resting: Task<Void, Never>?

    /// How far back up from the end the page goes before the bar may fold
    /// again: more than the end moves as the bar's own size changes it.
    private static let leave: CGFloat = 80

    func follow(_ scroll: UIScrollView) {
        self.scroll?.panGestureRecognizer.removeTarget(self, action: #selector(panned(_:)))
        self.scroll = scroll
        scroll.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        last = scroll.contentOffset.y
        heldAt = nil
        tookAtEnd = false
        resting?.cancel()
        watching = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
            MainActor.assumeIsolated { self?.moved(scroll) }
        }
    }

    /// A finger taking the page, and letting it go: the bar settles once the
    /// page has stopped, at once or after its fling.
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard let scroll else { return }
        switch pan.state {
        case .began:
            resting?.cancel()
            tuck?.touched()
            tookAtEnd = Self.atEnd(scroll)
        case .ended, .cancelled:
            resting?.cancel()
            resting = Task { [weak self, weak scroll] in
                // The page's scroll view is WebKit's, its delegate WebKit's
                // too: asked, rather than told, when the fling stops.
                while let scroll, scroll.isDecelerating, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                guard !Task.isCancelled else { return }
                self?.tuck?.rest()
            }
        default:
            break
        }
    }

    private static func end(of scroll: UIScrollView) -> CGFloat {
        scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
    }

    private static func atEnd(_ scroll: UIScrollView) -> Bool {
        let end = end(of: scroll)
        return end > -scroll.adjustedContentInset.top && scroll.contentOffset.y >= end - 1
    }

    private func moved(_ scroll: UIScrollView) {
        let y = scroll.contentOffset.y
        let step = y - last
        last = y
        // Back at the top, however it got there (a tap on the status bar
        // too): the bar open.
        if y <= -scroll.adjustedContentInset.top + 1 {
            heldAt = nil
            tuck?.untuck()
            return
        }
        // Only a finger's scrolling, and the fling after it: a page jumping
        // to an anchor, or put back where it was read, leaves the bar be,
        // and so does a pinch, which moves the offset as it zooms.
        guard scroll.isDragging || scroll.isDecelerating, !scroll.isZooming, !scroll.isZoomBouncing else { return }
        let end = Self.end(of: scroll)
        // At the end: reading on to it, and the page springing back from
        // it, leave the bar as it is; a finger that takes the page there and
        // pulls it on past the end brings the bar back open, to go on from
        // there. Then it stays — its coming back moves the end out a little,
        // as it covers more, and that is no reading on.
        if Self.atEnd(scroll) {
            if heldAt == nil, scroll.isDragging, tookAtEnd, y > end + 8 {
                heldAt = end
                tuck?.untuck()
            }
            return
        }
        // Off the end: whatever pull took the page there no longer counts.
        tookAtEnd = false
        if let heldAt {
            guard y < heldAt - Self.leave else { return }
            self.heldAt = nil
        }
        // A page too short to scroll only bounces: no reading on.
        guard end > -scroll.adjustedContentInset.top else { return }
        tuck?.follow(step)
    }
}
