import EdenCore
import SwiftUI
import UIKit

/// Observe the finger here, below the controls, menus and glass. The
/// spring interpolates the same distance as the pages after release.
struct SlideMotion: ViewModifier {
    let slide: AddressSlide?
    var incoming = false
    var moves = false
    var control = false

    func body(content: Content) -> some View {
        let direction = slide?.direction ?? 0
        let distance = direction == 0 ? 0 : (slide?.walk?.offset ?? 0) / (slide?.reach ?? 1)
        content.modifier(SlideFrame(animatableData: distance, incoming: incoming,
                                    travel: moves && !Motion.reduced ? direction : 0, control: control))
    }
}

private struct SlideFrame: ViewModifier, Animatable {
    var animatableData: CGFloat
    let incoming: Bool
    let travel: CGFloat
    let control: Bool

    func body(content: Content) -> some View {
        let progress = AddressSlide.progress(animatableData)
        let shift = travel * (incoming ? progress - 1 : progress)
        let opacity = incoming ? progress : 1 - progress
        content
            .visualEffect { view, proxy in view.offset(x: shift * proxy.size.width) }
            .opacity(control ? max(0, 3 * opacity - 2) : opacity)
    }
}

/// A tap stays in the current browsing mode. Hold to choose either kind of tab.
struct BarNewTab: View {
    let isPrivate: Bool
    let open: (Bool) -> Void

    var body: some View {
        Menu {
            Button("New Tab", systemImage: "plus.square") { open(false) }
            Button("New Private Tab", systemImage: "eye.slash") { open(true) }
        } label: {
            Label(isPrivate ? "New Private Tab" : "New Tab", systemImage: "plus")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .frame(width: Metrics.bar, height: Metrics.bar)
                .contentShape(Rectangle())
        } primaryAction: {
            Feel.tick.play()
            open(isPrivate)
        }
        .accessibilityIdentifier("bar-new-tab")
    }
}

/// The address at rest, inside the bar's pill: the site's icon (a turning
/// ring while it loads), its name in the middle, and Reload at its end with
/// as much room kept at its start, so the name stays centred. A tap types
/// over it; on the iPhone a hold opens the page menu. As the bar folds
/// (`fold`, 0 to 1) everything but the name gives its room back and the name
/// grows smaller, every step between drawn as the page scrolls. It draws no
/// surface of its own: each layout puts it on its own.
struct AddressPill: View {
    let tab: Tab?
    var height: CGFloat = 44
    /// How far the iPhone's bar has folded: 0 open, 1 the site's name alone.
    var fold: CGFloat = 0
    var slide: AddressSlide = .init()
    /// Other ways to move from here, for VoiceOver: the tabs either side.
    var steps: [Step] = []
    let tap: () -> Void
    /// Held: the page menu. None, on the iPad, whose bar has its own.
    var hold: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.greys) private var greys

    var body: some View {
        let f = max(0, min(1, fold))
        let changing = slide.changes(tab)
        let switchControl = changing && (tab?.isLoading != slide.target?.isLoading
            || (tab?.url == nil) != (slide.target?.url == nil))
        ZStack {
            face(tab, fold: f, motion: SlideMotion(slide: changing ? slide : nil, moves: true))
            if changing {
                face(slide.target, fold: f, motion: SlideMotion(slide: slide, incoming: true, moves: true))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(Capsule())
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        // A short name still has the whole address as its target, up to Reload.
        .contentShape(.accessibility, AddressTarget(reload: f < 0.5 && ReloadButton.shows(for: tab)))
        .accessibilityLabel(tab?.url == nil ? "Search or enter address" : "Address, \(label)")
        .accessibilityValue(Address.spokenState(of: tab))
        .accessibilityHint(f > 0.5 ? "Shows the toolbar" : hold == nil ? "" : "Hold for the page menu")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(f > 0.5 ? "address-tucked" : "address")
        .accessibilityAction { tap() }
        .accessibilityActions {
            if let hold { Button("Page Menu", action: hold) }
            ForEach(steps) { step in Button(step.name, action: step.go) }
        }
        // Keep the button separate from the address for VoiceOver.
        .overlay(alignment: .trailing) {
            if let tab, ReloadButton.shows(for: tab), f < 0.5 {
                reloadButton(tab, shown: 1 - f * 2)
                    .modifier(SlideMotion(slide: switchControl ? slide : nil, control: true))
            }
            if switchControl, let target = slide.target, ReloadButton.shows(for: target), f < 0.5 {
                reloadButton(target, shown: 1 - f * 2)
                    .modifier(SlideMotion(slide: slide, incoming: true, control: true))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) {
            LoadProgress(tab: tab)
                .id(tab?.id)
                .clipShape(Capsule())
                .modifier(SlideMotion(slide: slide))
        }
        .contentShape(Capsule())
        // The hold before the tap, so a finger held opens the menu while it
        // is still down and lifts without typing as well.
        .onLongPressGesture(minimumDuration: Tokens.Motion.hold) {
            // Without a menu to open (the iPad's), a slow press still types.
            if let hold { hold() } else { tap() }
        } onPressingChanged: { pressing in
            // Woken as the finger lands, so the hold is felt the moment it
            // counts rather than a beat later.
            if pressing, hold != nil { Feel.nudge.prepare() }
        }
        .onTapGesture(perform: tap)
    }

    private nonisolated struct AddressTarget: Shape {
        let reload: Bool

        func path(in rect: CGRect) -> Path {
            let end = reload ? Metrics.pillEnd + Metrics.pillGap : 0
            return Path(CGRect(x: rect.minX, y: rect.minY, width: max(0, rect.width - end), height: rect.height))
        }
    }

    /// Keep Reload anchored. Only the site and its mark travel together.
    private func face(_ tab: Tab?, fold f: CGFloat, motion: SlideMotion) -> some View {
        let reload: CGFloat = ReloadButton.shows(for: tab) ? max(0, 1 - f * 2) : 0
        let edge = Metrics.pillEdge - (Metrics.pillEdge - Metrics.pillEdgeFolded) * f
        // Keep the moving text inside the space before Reload. Give the
        // leading end the same room unless the address needs it.
        let end = Metrics.pillEnd * reload
        return ViewThatFits(in: .horizontal) {
            page(f, tab).padding(.leading, end)
            page(f, tab)
        }
        .padding(.horizontal, edge)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .modifier(motion)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edge)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edge)
            }
        }
        .padding(.trailing, end)
    }

    /// What is before the name folds away with the bar, with the finger: no
    /// step where it vanishes all at once.
    private func page(_ f: CGFloat, _ tab: Tab?) -> some View {
        HStack(spacing: 0) {
            if let tab, tab.isPrivate {
                Image(systemName: "eye.slash")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.muted)
                    .collapsing(f)
            }
            if let tab, let url = tab.url {
                AddressMark(tab: tab, url: url, size: Metrics.pillIcon).collapsing(f)
            }
            if tab?.url?.scheme == "http" {
                // Keep the warning without squeezing the host down to a few
                // letters when the tab controls take more of the bar.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        Text("Not Secure")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.muted)
                            .collapsing(f)
                        name(f, tab)
                    }
                    VStack(spacing: 0) {
                        if f < 0.5 {
                            Text("Not Secure")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .opacity(1 - 2 * f)
                        }
                        name(f, tab)
                    }
                }
            } else {
                name(f, tab)
            }
        }
    }

    /// The site's name, its size itself moving from the callout's to the
    /// caption's so it is laid out, and fits, at every size between. An
    /// empty tab's words in full where they fit, never cut in the middle.
    @ViewBuilder private func name(_ f: CGFloat, _ tab: Tab?) -> some View {
        let size = nameSize(f)
        if tab?.url == nil {
            ViewThatFits(in: .horizontal) {
                Text("Search or enter address")
                Text("Search")
            }
            .modifier(EasedFont(size: size))
            .foregroundStyle(Palette.muted)
            .lineLimit(1)
        } else {
            Text(Address.label(for: tab))
                .modifier(EasedFont(size: size))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    /// The name's size `f` of the way from open to folded.
    private func nameSize(_ f: CGFloat) -> CGFloat {
        Self.fullSize(at: typeSize) - (Self.fullSize(at: typeSize) - Self.foldedSize(at: typeSize)) * f
    }

    /// Reload inside the pill at its end: a button of its own, deeper than
    /// the pill, so its tap is never the pill's.
    private func reloadButton(_ tab: Tab, shown: CGFloat) -> some View {
        ReloadButton(tab: tab, size: CGSize(width: Metrics.pillEnd, height: height))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(greys.muted)
            .buttonStyle(.plain)
            // In from the end, as far as the capsule's curve.
            .padding(.trailing, Metrics.pillGap)
            .opacity(Double(shown))
            .allowsHitTesting(shown > 0.5)
    }

    private var label: String { Address.label(for: tab) }
}

/// What stands before a site's name where its address is shown: its icon, a
/// turning ring while it loads, or a warning over plain http.
struct AddressMark: View {
    let tab: Tab
    let url: URL
    let size: CGFloat

    var body: some View {
        if tab.isLoading {
            LoadingRing()
        } else if FieldGuide(url: url) != nil {
            Logomark().frame(width: size, height: size)
        } else if url.scheme == "http" {
            // Plain http always says so.
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Palette.unsafe)
        } else {
            SiteMark(url: url, icon: SiteIcons.shared.icon(for: tab), size: size)
        }
    }
}

/// Reload, or Stop while the page loads, drawn as its place has it.
struct ReloadButton: View {
    let tab: Tab?
    let size: CGSize

    private var stops: Bool { tab?.isLoading == true }

    /// Stop always, Reload where Settings hasn't taken it away.
    static func shows(for tab: Tab?) -> Bool {
        guard let tab, tab.url != nil else { return false }
        return tab.isLoading || tab.browser?.settings.phone.showReload != false
    }

    var body: some View {
        Button {
            Feel.tick.play()
            if stops { tab?.stop() } else { tab?.reload() }
        } label: {
            Label(stops ? "Stop" : "Reload", systemImage: stops ? "xmark" : "arrow.clockwise")
                .labelStyle(.iconOnly)
                .transaction { $0.animation = nil }
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
        }
        .disabled(tab?.url == nil)
        .accessibilityIdentifier("reload")
    }
}

extension AddressPill {
    /// One of the pill's accessibility actions beyond typing and the menu.
    struct Step: Identifiable {
        let name: String
        let go: () -> Void
        var id: String { name }
    }

    /// The name's size open, and folded: the callout's and the caption's, at
    /// `size` as far as the chrome's cap (ChromeType). Worked out rather
    /// than set by text style, so the size itself can move between the two.
    static func fullSize(at size: DynamicTypeSize) -> CGFloat { ChromeType.pointSize(.callout, at: size) }
    static func foldedSize(at size: DynamicTypeSize) -> CGFloat { ChromeType.pointSize(.caption1, at: size) }

    /// How wide the site's name is folded: what the folded pill closes in on.
    static func foldedNameWidth(_ tab: Tab?, at size: DynamicTypeSize) -> CGFloat {
        let name = Address.label(for: tab) as NSString
        return name.size(withAttributes: [.font: UIFont.systemFont(ofSize: foldedSize(at: size))]).width.rounded(.up)
    }
}

/// A font whose size moves smoothly as it changes, every size between laid
/// out as it goes.
private struct EasedFont: ViewModifier, Animatable {
    var size: CGFloat

    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size))
    }
}

/// A piece of the pill that folds away with the bar: it fades, shrinks and
/// gives back its width and the gap after it, all in step with the fold.
private struct Collapsing: ViewModifier {
    let fold: CGFloat

    func body(content: Content) -> some View {
        let keep = max(0, 1 - fold)
        FoldingWidth(keep: keep) {
            content
                .fixedSize()
                .scaleEffect(0.6 + 0.4 * keep)
                .opacity(Double(max(0, 1 - fold * 1.6)))
        }
        .clipped()
    }
}

/// Lays out its one piece at its own width and asks only `keep` of that
/// width, and of the gap after it, for itself: worked out as it is laid
/// out, with nothing kept from the last layout, so every candidate a
/// ViewThatFits weighs is measured right the first time.
private struct FoldingWidth: Layout {
    var keep: CGFloat

    var animatableData: CGFloat {
        get { keep }
        set { keep = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let piece = subviews.first else { return .zero }
        let size = piece.sizeThatFits(.unspecified)
        return CGSize(width: (size.width + Metrics.pillGap) * keep, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let piece = subviews.first else { return }
        piece.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
    }
}

private extension View {
    func collapsing(_ fold: CGFloat) -> some View { modifier(Collapsing(fold: fold)) }
}

extension Address {
    /// The site's name without its www, as the Mac's field shows a page at
    /// rest; the page's own address when it has no host; `empty` for a tab
    /// that has no page.
    static func label(for tab: Tab?, empty: String = "Search or enter address") -> String {
        if tab?.historyPage != nil { return "History" }
        guard let url = tab?.url else { return empty }
        if FieldGuide(url: url) != nil { return "Eden Field Guide" }
        if let host = url.host(), !host.isEmpty { return Address.withoutWWW(host) }
        return Address.pretty(url)
    }

    /// What is shown beside the name, for VoiceOver, which hears the address
    /// as one button.
    static func spokenState(of tab: Tab?) -> String {
        guard let tab else { return "" }
        var said: [String] = []
        if tab.isPrivate { said.append("Private") }
        if tab.url?.scheme == "http" { said.append("Not Secure") }
        if tab.isLoading { said.append("Loading") }
        return said.joined(separator: ", ")
    }
}

/// How far the page in front has loaded: a hairline along the pill's foot,
/// moving on as the page comes in and fading once it has.
struct LoadProgress: View {
    let tab: Tab?
    /// The line's length now: eased on as the page comes in, but put back
    /// at once when a new load starts, or it would run backwards from where
    /// the last page ended.
    @State private var shown: CGFloat = 0

    var body: some View {
        let loading = tab?.isLoading ?? false
        let progress = CGFloat(tab?.progress ?? 0)
        GeometryReader { size in
            Rectangle()
                .fill(Palette.loading)
                .frame(width: size.size.width * shown, height: Metrics.loadingLine)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .opacity(loading ? 1 : 0)
        // In at once as a load starts; fading only once it is done.
        .animation(loading ? nil : Motion.loaded, value: loading)
        .onChange(of: progress, initial: true) { last, now in
            if now >= last {
                withAnimation(Motion.loading) { shown = now }
            } else {
                shown = now
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An almost closed ring, turning, in place of a loading page's icon. Turned
/// by Core Animation: a SwiftUI animation repeating for ever would redraw
/// the bar on the main thread every frame.
struct LoadingRing: UIViewRepresentable {
    /// Its width: the bar's, unless a smaller one is asked for, as a pin's
    /// tile asks. Drawn to its bounds, its line the same at any size.
    var size: CGFloat = Metrics.ring

    func makeUIView(context: Context) -> RingView { RingView() }
    func updateUIView(_ view: RingView, context: Context) { view.grey = UIColor(context.environment.greys.muted) }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RingView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    final class RingView: UIView {
        private let ring = CAShapeLayer()
        var grey = UIColor(Tokens.Palette.muted) {
            didSet { if grey != oldValue { setNeedsLayout() } }
        }

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: Metrics.ring, height: Metrics.ring))
            isUserInteractionEnabled = false
            ring.fillColor = nil
            ring.lineWidth = Metrics.ringLine
            ring.lineCap = .round
            ring.strokeEnd = 0.78
            layer.addSublayer(ring)
            // Its grey is a layer's, which doesn't follow the appearance by
            // itself.
            registerForTraitChanges(UITraitCollection.systemTraitsAffectingColorAppearance) { (view: RingView, _) in
                view.setNeedsLayout()
            }
            // The system takes a layer's animations away while the app is
            // in the background: turned again on its way back.
            NotificationCenter.default.addObserver(self, selector: #selector(turn),
                                                   name: UIApplication.willEnterForegroundNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            ring.frame = bounds
            let inset = Metrics.ringLine / 2
            ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset)).cgPath
            ring.strokeColor = grey.resolvedColor(with: traitCollection).cgColor
        }

        // Hidden, as a tab's card keeps it until its page loads, it stops,
        // so a deck of cards isn't turning a ring behind every icon.
        override var isHidden: Bool {
            didSet { if isHidden != oldValue { turn() } }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            turn()
        }

        @objc private func turn() {
            guard window != nil, !isHidden else {
                ring.removeAnimation(forKey: "turn")
                return
            }
            ring.removeAnimation(forKey: "turn")
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = Double.pi * 2
            turn.duration = Tokens.Motion.ringTurn
            turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            ring.add(turn, forKey: "turn")
        }
    }
}

/// The address field while typing: the words, a way to clear them, and the
/// keyboard's Go. Like the field at rest, it draws no surface of its own.
struct AddressEditor: View {
    let browser: Browser
    let offers: [Suggestion]
    @Bindable var typing: Typing
    var focus: FocusState<Bool>.Binding
    var height: CGFloat = 44
    var isPrivate = false
    /// On one surface with its suggestions: its glass over their icons, and
    /// what is typed over their words.
    var isAligned = false
    let submit: () -> Void

    var body: some View {
        HStack(spacing: isAligned ? Metrics.suggestionInset : 8) {
            if let site = typing.site {
                Button {
                    typing.removeScope()
                    focus.wrappedValue = true
                } label: {
                    HStack(spacing: 5) {
                        Text(site.name).lineLimit(1).truncationMode(.tail)
                        Image(systemName: "xmark").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Palette.wash, in: Capsule())
                    .frame(maxWidth: 136, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(site.name) search")
                .accessibilityIdentifier("site-chip")
            } else {
                Image(systemName: isPrivate ? "eye.slash" : "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .frame(width: isAligned ? Metrics.menuSymbol : nil)
            }
            TextField(typing.site == nil ? "Search or enter address" : "Search",
                      text: $typing.text, selection: $typing.selection)
                .frame(minWidth: 58)
                .focused(focus)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(submit)
                .overlay(alignment: .leading) {
                    if let suffix = typing.ending(in: browser, offers: offers) {
                        Text("\(Text(typing.text).foregroundStyle(.clear))\(Text(suffix).foregroundStyle(.secondary))")
                            .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .onKeyPress(.tab) {
                    if let site = typing.suggestedSite(in: browser) {
                        typing.scope(to: site)
                    } else if !typing.acceptCompletion(in: browser, offers: offers) {
                        return .ignored
                    }
                    return .handled
                }
                .onKeyPress(keys: [.return], phases: .down) { press in
                    press.modifiers == .shift ? typing.alternate(in: browser) : .ignored
                }
                .accessibilityIdentifier("address-field")
            if !typing.text.isEmpty {
                ClearButton { typing.text = "" }
            }
        }
        .padding(.horizontal, isAligned ? Metrics.floatingPadding + Metrics.suggestionInset : 14)
        .frame(height: height)
    }
}

/// The cross that empties a field, at its end: small to look at, with a
/// finger's room round it.
struct ClearButton: View {
    let clear: () -> Void

    var body: some View {
        Button("Clear", systemImage: "xmark.circle.fill", action: clear)
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
            // Up to the field's words and no further: a tap at their end is
            // for the cursor.
            .reach(12, across: 8)
    }
}

/// What the typing could mean (Suggestions), in a card of glass over the
/// page: the iPhone's, apart from its field.
struct SuggestionCard: View {
    let browser: Browser
    let typing: Typing
    let offers: [Suggestion]
    /// Whether filling a suggestion in would change the field (Typing).
    let fills: (Suggestion) -> Bool
    let pick: (Suggestion) -> Void
    let fill: (Suggestion) -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.floating, style: .continuous) }

    var body: some View {
        SuggestionRows(browser: browser, typing: typing, offers: offers, fills: fills, pick: pick, fill: fill)
            .clipShape(shape)
            .background(Palette.underGlass, in: shape)
            .glassEffect(.regular, in: shape)
    }
}

/// The suggestions themselves, on whatever they are put: the first, where Go
/// goes, or the one the arrow keys have come to, a shade apart; beside each
/// that would change the field, an arrow that puts it there to go on typing
/// from.
struct SuggestionRows: View {
    let browser: Browser
    let typing: Typing
    let offers: [Suggestion]
    var fixedList = false
    /// What a row is called, and the smaller words under and beside it.
    var titleFont = Font.body
    var detailFont = Font.footnote
    let fills: (Suggestion) -> Bool
    let pick: (Suggestion) -> Void
    let fill: (Suggestion) -> Void
    /// A highlighted row's corner, parallel to that of what the rows are on.
    var corner = Radius.row

    var body: some View {
        let marked = typing.marked(in: offers)
        let site = typing.suggestedSite(in: browser)
        ViewThatFits(in: .vertical) {
            if fixedList {
                // Fit whole rows above the keyboard. Arrow keys can still
                // reach every result, keeping the chosen one in sight.
                ForEach(offers.indices.prefix(10).reversed(), id: \.self) { index in
                    let count = index + 1
                    let start = max(0, marked + 1 - count)
                    VStack(spacing: 0) {
                        rows(offers.dropFirst(start).prefix(count), marked: marked, site: start == 0 ? site : nil)
                    }
                    .padding(Metrics.floatingPadding)
                }
                Color.clear.frame(height: 0)
            } else {
                let list = LazyVStack(spacing: 0) {
                    rows(offers[...], marked: marked, site: site)
                }
                list.padding(Metrics.floatingPadding)
                ScrollViewReader { reader in
                    ScrollView { list }
                        .onChange(of: marked) { _, index in
                            guard offers.indices.contains(index) else { return }
                            reader.scrollTo(index == 0 ? Row.ID.first : .offer(offers[index].id))
                        }
                }
                .contentMargins(Metrics.floatingPadding, for: .scrollContent)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
        // As rows come and go with each letter.
        .animation(Motion.settle, value: offers.map(\.id))
        .task(id: typing.query(in: browser)) {
            await typing.suggest(typing.query(in: browser), in: browser)
        }
        // Capped as the bar's text is, on iPhone and iPad alike.
        .chromeText()
    }

    /// A row as the card keeps it: the first, where Go goes, as one row
    /// whatever it says, so it stays as the letters change it rather than
    /// one going as another comes; the rest by what they offer.
    private struct Row: Identifiable {
        enum ID: Hashable {
            case first
            case offer(String)
        }

        let offer: Suggestion
        let first: Bool
        let marked: Bool
        var id: ID { first ? .first : .offer(offer.id) }
    }

    @ViewBuilder private func rows(_ visible: ArraySlice<Suggestion>, marked: Int, site: SearchSite?) -> some View {
        if let site {
            Button {
                typing.scope(to: site)
            } label: {
                HStack(spacing: Metrics.suggestionInset) {
                    Image(systemName: "globe").frame(width: Metrics.menuSymbol)
                    Text("Search \(site.name)").font(titleFont).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.turn.down.right").font(.footnote)
                }
                .padding(.horizontal, Metrics.suggestionInset)
                .frame(minHeight: Metrics.suggestionRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search-site")
        }
        ForEach(visible.indices.map { Row(offer: visible[$0], first: $0 == 0, marked: $0 == marked) }) { item in
            row(item.offer, first: item.first, marked: item.marked)
                .contextMenu {
                    if !item.offer.kind.isCommand {
                        OpenInNewTab(browser: browser, url: item.offer.url, source: browser.active)
                    }
                }
        }
    }

    /// The row, and beside it, apart from it so VoiceOver finds each, the
    /// arrow that fills it in.
    private func row(_ offer: Suggestion, first: Bool, marked: Bool) -> some View {
        let canFill = fills(offer)
        return HStack(spacing: 0) {
            Button {
                Feel.tick.play()
                pick(offer)
            } label: {
                HStack(spacing: Metrics.suggestionInset) {
                    Group {
                        if !offer.kind.isCommand, browser.active?.isPrivate != true,
                           let image = browser.icons.knownIcon(for: offer.url) {
                            Image(uiImage: image).resizable().scaledToFit().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: symbol(offer.kind)).font(.footnote)
                        }
                    }
                    .frame(width: Metrics.menuSymbol)
                    .foregroundStyle(Palette.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(primary(offer))
                            .font(titleFont.weight(first ? .medium : .regular))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        if let secondary = secondary(offer) {
                            Text(secondary).font(detailFont).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if let shortcut = offer.shortcut, UIDevice.current.userInterfaceIdiom == .pad {
                        Text(shortcut).font(detailFont).foregroundStyle(Palette.muted)
                    }
                    if !offer.devices.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(offer.devices) { device in
                                Image(systemName: device.kind.symbol).accessibilityLabel(device.name)
                            }
                            if offer.devices.count == 1, let source = offer.devices.first {
                                ViewThatFits {
                                    Text("On \(source.name)").fixedSize()
                                    EmptyView()
                                }
                            }
                        }
                        .font(detailFont).foregroundStyle(Palette.muted)
                    } else if offer.kind == .open {
                        Text("Switch to Tab").font(detailFont).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                }
                .padding(.leading, Metrics.suggestionInset)
                .padding(.trailing, canFill ? 0 : Metrics.suggestionInset)
                .frame(minHeight: Metrics.suggestionRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Where Go goes.
            .accessibilityAddTraits(marked ? .isSelected : [])
            .accessibilityIdentifier("suggestion")
            if canFill {
                // Into the field, not gone to: to go on typing from it.
                Button {
                    Feel.tick.play()
                    fill(offer)
                } label: {
                    Image(systemName: "arrow.up.left")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.muted)
                        .frame(width: Metrics.suggestionFill)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fill In \(primary(offer))")
                .accessibilityIdentifier("suggestion-fill")
            }
        }
        // As tall as what it says, and no taller: the arrow, as tall as the
        // row, would otherwise take whatever height the card is offered.
        .fixedSize(horizontal: false, vertical: true)
        .background(marked ? Palette.wash : Color.clear,
                    in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func symbol(_ kind: Suggestion.Kind) -> String {
        switch kind {
        case .search, .suggested, .searched: return "magnifyingglass"
        case .open: return "square.on.square"
        case .elsewhere: return "laptopcomputer.and.iphone"
        case .bookmark: return "book"
        case .visited: return "clock"
        case .known: return "globe"
        case .command: return "command"
        }
    }

    private func primary(_ offer: Suggestion) -> String {
        switch offer.kind {
        case .search, .searched: return offer.key
        default: return offer.title.isEmpty ? offer.key : offer.title
        }
    }

    private func secondary(_ offer: Suggestion) -> String? {
        if let badge = offer.badge, !badge.isEmpty {
            return offer.kind == .open ? badge + " · " + offer.key : badge
        }
        switch offer.kind {
        case .searched: return offer.title
        case .search: return "Search \(offer.title)"
        case .suggested: return nil
        default: return offer.title.isEmpty ? nil : offer.key
        }
    }
}

/// The sheets the menu opens.
enum BrowserSheet: Hashable, Identifiable {
    case downloads, settings, hidden, spaces, newSpace
    case section(SettingsPage), detail(PhoneSetting)
    var id: Self { self }
}
