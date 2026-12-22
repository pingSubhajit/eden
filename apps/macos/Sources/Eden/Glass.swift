import AppKit
import EdenCore
import SwiftUI
import WebKit

extension Browser {
    /// Only a browser window has a glass ground. A pop-up and a full-screen
    /// window keep their own solid backgrounds.
    var glassy: Bool { prefs.glass && !fullScreen && !isPopup && !reduceTransparency }
    var pagesOnGlass: Bool { glassy && prefs.glassPages && active?.shy == false }

    /// While the column slides away the page already has its room. Carry
    /// a frosted pane with it until it has gone, then give it a solid
    /// ground for when it comes out over the page.
    var glassUnder: Bool { glassy && !folded }
    var columnGlass: Bool { glassy && leavingOnGlass }
    var columnGround: Bool { !glassUnder && !columnGlass }

    func leaveOnGlass(_ on: Bool, after delay: TimeInterval = 0) {
        leaveTicket += 1
        let ticket = leaveTicket
        let set = { [weak self] in
            guard let self, ticket == self.leaveTicket, self.leavingOnGlass != on else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { self.leavingOnGlass = on }
        }
        guard delay > 0 else { set(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { set() } }
    }
}

/// One blur under the sidebar and frame. The space colour fades out as
/// transparency goes up. The blur itself always stays at full strength.
struct GlassGround: View {
    @ObservedObject var browser: Browser
    var frosted = false

    static let mostTint = 0.31
    static let mostGrain = 0.113

    var body: some View {
        let prefs = browser.prefs
        ZStack {
            if !frosted, prefs.glassStyle == .liquid, #available(macOS 26, *) {
                LiquidGlass(cornerRadius: 0)
            } else {
                BehindWindow(holed: !frosted)
            }
            WindowWash(browser: browser, onFrame: true, glass: true)
                .compositingGroup()
                .opacity((1 - prefs.glassClear) * Self.mostTint)
            if prefs.glassGrain > 0 {
                Image(nsImage: Grain.tile)
                    .resizable(resizingMode: .tile)
                    .opacity(prefs.glassGrain * Self.mostGrain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A floating panel's ground (⌘L's and ⌘K's field and the list under it,
/// the ⌃Tab switcher): with the window on glass, a pane of the same glass,
/// Liquid or frosted as Settings › Glass › Style has it, over the page
/// rather than the desktop; otherwise the plain ground it always had.
struct PanelGround: View {
    /// The host window has glass (Browser.glassy).
    let glassy: Bool
    let style: GlassStyle
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if glassy {
            if style == .liquid, #available(macOS 26, *) {
                LiquidGlass(cornerRadius: cornerRadius)
            } else {
                FrostedPanel().clipShape(shape)
            }
        } else {
            shape.fill(Palette.ground)
        }
    }
}

/// Liquid Glass, rounded as the panel is, bending what lies under it.
@available(macOS 26, *)
private struct LiquidGlass: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.cornerRadius = cornerRadius
    }
}

/// The Mac's frosted blur of what is in the window under the panel.
struct FrostedPanel: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .withinWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Keep the blur active when another app comes forward.
private struct BehindWindow: NSViewRepresentable {
    var holed = false

    func makeNSView(context: Context) -> NSView {
        holed ? GlassPanes() : GlassPanes.pane()
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? GlassPanes)?.unsettle()
    }
}

/// The window server needn't blur the desktop under an opaque page on
/// every frame of a scroll or video. Once the page stands still, four
/// panes leave a hole safely inside its corners. Keep the blur whole
/// during layout, in a split and under a page with no ground.
final class GlassPanes: NSView {
    /// Past the card's round corners (Metrics.cardRadius), and a little
    /// more for the hairline at its edge.
    static let inset: CGFloat = Metrics.cardRadius + 4
    /// How long everything must stand still before the hole is cut.
    static let calm: TimeInterval = 0.3

    private let panes = (0..<4).map { _ in GlassPanes.pane() }
    private var settleTicket = 0
    /// The hole, in this view's coordinates; nil while the blur is whole.
    private(set) var hole: CGRect?
    private static let all = NSHashTable<GlassPanes>.weakObjects()

    static func pane() -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for pane in panes { addSubview(pane) }
        Self.all.add(self)
        whole()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func unsettle(_ window: NSWindow?) {
        guard all.count > 0, let window else { return }
        for glass in all.allObjects where glass.window === window { glass.unsettle() }
    }

    func unsettle() {
        settleTicket += 1
        // Even a whole pane can still be at its initial zero size when
        // the window first opens or comes back from full screen.
        if hole != nil || panes[0].frame != bounds {
            whole()
        }
        let ticket = settleTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.calm) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, ticket == self.settleTicket else { return }
                self.cut()
            }
        }
    }

    override func layout() {
        super.layout()
        unsettle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unsettle()
    }

    private func whole() {
        hole = nil
        panes[0].frame = bounds
        for pane in panes.dropFirst() { pane.frame = .zero }
    }

    private func cut() {
        guard let found = Self.opaquePage(in: window, under: self) else { whole(); return }
        let rect = found.insetBy(dx: Self.inset, dy: Self.inset).intersection(bounds)
        guard rect.width > 40, rect.height > 40 else { whole(); return }
        hole = rect
        // Top and bottom the whole width; left and right between them.
        panes[0].frame = CGRect(x: 0, y: 0, width: bounds.width, height: rect.minY)
        panes[1].frame = CGRect(x: 0, y: rect.maxY, width: bounds.width, height: bounds.height - rect.maxY)
        panes[2].frame = CGRect(x: 0, y: rect.minY, width: rect.minX, height: rect.height)
        panes[3].frame = CGRect(x: rect.maxX, y: rect.minY, width: bounds.width - rect.maxX, height: rect.height)
    }

    /// The page on show in the window's one stage, in `view`'s coordinates
    /// as Core Animation places it (the slide's offsets included), when it
    /// is there whole, opaque and drawing its own ground; nil otherwise.
    static func opaquePage(in window: NSWindow?, under view: NSView) -> CGRect? {
        guard let window, !window.styleMask.contains(.fullScreen), let content = window.contentView,
              let mine = view.layer else { return nil }
        // The window's stage holds a slot (a StageView) for each page on
        // show: one, unless two are side by side in Split View.
        var stages: [StageView] = []
        func walk(_ v: NSView) {
            if let stage = v as? StageView {
                if !stage.isHidden, stage.frame.width > 0, stage.frame.height > 0 { stages.append(stage) }
                return
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(content)
        guard stages.count == 1, let stage = stages.first, !stage.isHiddenOrHasHiddenAncestor,
              stage.layer?.mask == nil, let stageLayer = stage.layer else { return nil }
        guard !stage.transparent, let page = stage.opaquePage,
              page.frame.contains(stage.bounds.insetBy(dx: 1, dy: 1)) else { return nil }
        // Seen fully: nothing between it and the window faded.
        var layer: CALayer? = stageLayer
        while let at = layer {
            if at.opacity < 1 || at.isHidden { return nil }
            layer = at.superlayer
        }
        return mine.convert(stageLayer.bounds, from: stageLayer)
    }
}

/// The glass's kind: the Mac's frosted blur, or Liquid Glass.
enum GlassStyle: String, CaseIterable, Identifiable {
    case frosted, liquid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frosted: return "Frosted"
        case .liquid: return "Liquid"
        }
    }

    /// Liquid Glass is the Mac's from macOS 26; before that there is only
    /// frosted, and the choice isn't offered.
    static var liquidAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }
}
