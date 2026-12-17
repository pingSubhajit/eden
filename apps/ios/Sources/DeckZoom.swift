import EdenCore
import QuartzCore
import SwiftUI
import UIKit

/// Where the zoom is, handed to the deck as it moves, so the deck never
/// reads the director while it lays itself out: a read there would be
/// watched, and lay the deck out again on every frame.
struct DeckZoom {
    /// How far the zoom has come (DeckDirector.progress).
    var progress: CGFloat = 0
    /// The card the page goes into and comes out of, its picture lent it,
    /// and the colour behind the clock over it (DeckDirector).
    var hero: Tab.ID?
    var picture: UIImage?
    var band: UIColor?
    /// The deck at rest, to be touched.
    var resting = false
}

/// What the deck draws the zoom on (CardDeck): handed the zoom each time it
/// moves or comes to rest, asked whether a tab's card is there to grow out
/// of, and handed the card a finger pulled down far enough to open.
@MainActor
protocol DeckStage: AnyObject {
    /// The zoom has moved, or come to rest: every card placed again for it.
    func zoomMoved(_ zoom: DeckZoom)
    /// Whether `tab`'s card is in sight, for its page to grow out of.
    func shows(_ tab: Tab.ID) -> Bool
    /// A card pulled down and let go to open: its tab is picked, and its page
    /// grows on out of it from where the finger left it. False if it can't
    /// be (its tab gone meanwhile), for the deck to stay.
    func chose(_ tab: Tab.ID, velocity: CGFloat) -> Bool
}

/// The page's zoom into its card in the deck and back out, as one number
/// (`progress`) that a finger moves and a spring settles: nought with the
/// page on the whole screen, one with every card in its place. A swipe up on
/// the pill lifts it point for point, a card pulled down brings it back the
/// same way, and a tap runs it on its own; let go, it lands at whichever
/// end the finger's speed, or else how far it came, says, carrying that
/// speed. The deck places its cards from it every frame (CardDeck), the bar
/// turns from the page's into the deck's with it (PhoneBrowser), and the
/// deck's head comes in with it.
@MainActor
@Observable
final class DeckDirector {
    /// Where the zoom is: the page alone, under a finger, on its way to an
    /// end, or the deck at rest.
    enum Phase {
        case page, following, settling, deck
    }

    private(set) var phase = Phase.page {
        didSet { told.resting = phase == .deck }
    }
    /// How far the zoom has come; a little past one while lifted on beyond
    /// the deck. Moves on every frame of the zoom: read only where drawing
    /// again is cheap, the bar and the deck's head.
    private(set) var progress: CGFloat = 0 {
        didSet {
            guard progress != oldValue else { return }
            let over = progress >= 0.5
            if over != deckSide { deckSide = over }
            let clock = progress >= Self.clockLine
            if clock != clockOnDeck { clockOnDeck = clock }
            told.progress = progress
            stage?.zoomMoved(told)
        }
    }
    /// Over half way to the deck: the status bar and the bar are drawn as
    /// the deck's. Changes only as the zoom crosses half way.
    private(set) var deckSide = false
    /// The clock is over the deck's ground rather than the page: the band
    /// behind it half gone. The status bar reads on the deck from here.
    private(set) var clockOnDeck = false
    /// Half way through the band's fade (the first quarter of the zoom).
    private static let clockLine: CGFloat = 0.125
    /// The tab whose page goes into its card and comes back out of it; nil
    /// when there is no picture of it to grow, and the deck fades instead.
    private(set) var hero: Tab.ID? {
        didSet { told.hero = hero }
    }
    /// The page as it showed the moment the zoom began, lent its card, sharp
    /// on the whole screen; nil for the card's own picture.
    @ObservationIgnored private(set) var picture: UIImage? {
        didSet { told.picture = picture }
    }
    /// The colour behind the clock over the hero's page, which its picture
    /// doesn't have: it goes into the card with the page, gone a quarter of
    /// the way.
    @ObservationIgnored private(set) var band: UIColor? {
        didSet { told.band = band }
    }
    /// Only the local group on top receives tabs made with the deck's +.
    @ObservationIgnored var groupID: UUID?
    /// The deck drawing the zoom, told where it is as soon as it comes.
    @ObservationIgnored weak var stage: DeckStage? {
        didSet { if stage !== oldValue { stage?.zoomMoved(told) } }
    }
    /// The zoom as the deck is told it: kept beside the watched values, so
    /// handing it over is never itself watched.
    @ObservationIgnored private var told = DeckZoom()

    /// The overview is over the page, wherever the zoom is.
    var shown: Bool { phase != .page }
    /// The deck at rest: its own bar, head and cards to touch.
    var resting: Bool { phase == .deck }

    /// The finger set off from the deck (a card pulled down) rather than the
    /// page (the pill swiped up).
    @ObservationIgnored private var fromDeck = false
    // The spring the zoom settles on once let go.
    @ObservationIgnored private var clock: FrameClock?
    @ObservationIgnored private var from: CGFloat = 0
    @ObservationIgnored private var to: CGFloat = 0
    /// When the spring's first frame was drawn; nil until it has been.
    @ObservationIgnored private var began: CFTimeInterval?
    /// The finger's speed handed to the spring, as distances per second.
    @ObservationIgnored private var share: Double = 0
    @ObservationIgnored private var length: Double = 0
    /// A short ease rather than the spring: Reduce Motion was on as the zoom
    /// was let go, decided once so it never changes curve half way.
    @ObservationIgnored private var eased = false
    /// When the zoom will be felt to land, in seconds after it was let go;
    /// nil once felt, or for a zoom ending where it began.
    @ObservationIgnored private var landsAt: Double?

    /// How far a finger lifting the pill `up` points has brought the deck:
    /// point for point over Metrics.liftTravel, then giving a little.
    static func lifted(_ up: CGFloat) -> CGFloat {
        let travel = Metrics.liftTravel
        guard up > travel else { return max(0, up / travel) }
        return 1 + give(up - travel) / travel
    }

    /// How far a finger pulling a card `down` points has left the deck: back
    /// to the page point for point, giving a little pushed up past it.
    static func pulled(_ down: CGFloat) -> CGFloat {
        let travel = Metrics.liftTravel
        guard down < 0 else { return max(0, 1 - down / travel) }
        return 1 + give(-down) / travel
    }

    /// Past the deck, a few points and no more.
    private static func give(_ over: CGFloat) -> CGFloat {
        Metrics.liftGive * (1 - exp(-over / Metrics.liftGiveScale))
    }

    /// Whether a zoom let go at `progress`, moving at `velocity` (of the
    /// whole way per second, towards the deck), ends on the deck. A finger
    /// still moving says where it was going; one at rest finishes what it
    /// began once it is a third of the way, and takes back what it began
    /// only from a third back.
    static func endsOnDeck(_ progress: CGFloat, velocity: CGFloat, fromDeck: Bool) -> Bool {
        let flick = Metrics.liftFlick / Metrics.liftTravel
        let floor = Metrics.liftFloor / Metrics.liftTravel
        // A flick counts from a little way off where it began, either way:
        // under that it is a finger's wobble.
        if velocity > flick, fromDeck || progress > floor { return true }
        if velocity < -flick, !fromDeck || progress < 1 - floor { return false }
        return progress > (fromDeck ? Metrics.liftStay : Metrics.liftCommit)
    }

    /// How much of the deck's head and its cards' names show at `progress`:
    /// in from 15 % of the way to 75 %, and gone as early as the deck leaves.
    static func chrome(_ progress: CGFloat) -> CGFloat {
        min(1, max(0, (progress - 0.15) / 0.6))
    }

    // MARK: - set off

    /// The page sets off into its card, a finger on the pill or a tap on
    /// Tabs: `hero`'s card, lent `picture`, the page as it shows. With no
    /// picture the deck fades in instead.
    func begin(hero: Tab.ID?, picture: UIImage?, band: UIColor?) {
        guard phase == .page else { return }
        stop()
        fromDeck = false
        self.hero = picture == nil ? nil : hero
        self.picture = picture
        self.band = picture == nil ? nil : band
        progress = 0
        phase = .following
        stage?.zoomMoved(told)
        Feel.cross.prepare()
    }

    /// A card taken by a finger pulling it down: its page grows out of it.
    func grab(_ tab: Tab.ID, band: UIColor?) {
        guard phase == .deck else { return }
        fromDeck = true
        hero = tab
        picture = nil
        self.band = band
        phase = .following
        stage?.zoomMoved(told)
        Feel.cross.prepare()
    }

    /// The finger has brought the zoom to `progress`, felt as it passes
    /// where letting go would commit.
    func follow(_ progress: CGFloat) {
        guard phase == .following else { return }
        let line = fromDeck ? Metrics.liftStay : Metrics.liftCommit
        if (self.progress > line) != (progress > line) { Feel.cross.play() }
        self.progress = progress
    }

    /// Let go, moving at `velocity` (of the whole way per second, towards
    /// the deck): on to the deck, or back to the page. A card pulled down
    /// far enough is picked, and the browser brings its page out (leave).
    func release(velocity: CGFloat) {
        guard phase == .following else { return }
        if Self.endsOnDeck(progress, velocity: velocity, fromDeck: fromDeck) {
            settle(to: 1, velocity: velocity)
        } else if fromDeck {
            // Its tab picked, the browser brings its page out (leave); one
            // gone meanwhile, and the deck stays.
            if let hero, stage?.chose(hero, velocity: velocity) == true, phase != .following { return }
            settle(to: 1, velocity: 0)
        } else {
            settle(to: 0, velocity: velocity)
        }
    }

    /// The deck was taken away under a finger pulling a card (its room
    /// emptied, another space): the pull can't end there, so the zoom goes
    /// back to the deck rather than wait for it.
    func dropped() {
        guard phase == .following, fromDeck else { return }
        settle(to: 1, velocity: 0)
    }

    /// A tap on Tabs: the deck comes all the way, as a lift let go would.
    func arrive() {
        guard phase == .following else { return }
        settle(to: 1, velocity: 0)
    }

    /// Back to the page of `tab`, picked or in front, its card growing to the
    /// whole screen from wherever the zoom is (`velocity` the finger's, for
    /// a card pulled down); one with no card in sight to grow, or no picture
    /// on it (`grows` false), and the deck fades instead.
    func leave(to tab: Tab?, grows: Bool, velocity: CGFloat) {
        guard phase == .deck || (phase == .following && fromDeck) else { return }
        let held = phase == .deck ? nil : hero
        fromDeck = true
        if let tab, tab.id == held || (grows && stage?.shows(tab.id) == true) {
            if tab.id != held { picture = nil }
            hero = tab.id
            band = tab.url == nil ? nil : tab.behindClock
        } else {
            hero = nil
            band = nil
            picture = nil
        }
        settle(to: 0, velocity: velocity)
    }

    // MARK: - the spring

    private func settle(to end: CGFloat, velocity: CGFloat) {
        stop()
        from = progress
        to = end
        let left = end - progress
        let limit = Tokens.Motion.landLimit
        share = abs(left) < 0.02 ? 0 : max(-limit, min(limit, Double(velocity / left)))
        eased = Motion.reduced
        // Done once it is within a pixel or so of the end, not quite still,
        // so the deck takes touches as soon as it looks done: that much of
        // the whole way, whatever is left of it.
        let within = min(1, Self.near / max(abs(left), Self.near))
        length = eased ? Tokens.Motion.quick : Tokens.Motion.land.duration(velocity: share, within: within)
        // Felt as the deck arrives or the page is back, at the end of the
        // move, not its start; not for a lift that only goes back.
        landsAt = (end == 1) != fromDeck ? (eased ? Self.feltEased : Self.felt) : nil
        if landsAt != nil { Feel.land.prepare() }
        phase = .settling
        stage?.zoomMoved(told)
        guard abs(left) > Self.near else {
            progress = end
            finish()
            return
        }
        // Timed from the first frame drawn, not from now: the deck may yet
        // be built before it, and the page would start part way shrunk.
        began = nil
        let ticking = FrameClock { [weak self] in
            guard let self else { return false }
            self.tick()
            return true
        }
        clock = ticking
        ticking.start()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let start = began ?? now
        began = start
        let elapsed = now - start
        if let at = landsAt, elapsed >= at {
            landsAt = nil
            Feel.land.play()
        }
        guard elapsed < length else {
            progress = to
            finish()
            return
        }
        progress = from + (to - from) * Self.travelled(elapsed, length: length, share: share, eased: eased)
    }

    private func finish() {
        stop()
        if landsAt != nil {
            landsAt = nil
            Feel.land.play()
        }
        // At either end the page is in no card: at rest, the deck's cards
        // are its own, wherever they are walked to.
        hero = nil
        picture = nil
        band = nil
        phase = to >= 1 ? .deck : .page
        // Back on the page, the overview goes as it is, the page's card on
        // the whole screen: told nothing more, so the cards aren't put back
        // in their places for its last frame.
        if phase == .deck { stage?.zoomMoved(told) }
    }

    private func stop() {
        clock?.stop()
        clock = nil
    }

    /// How long after letting go the landing is felt: about when the spring
    /// looks done, well before it is quite still.
    private static let felt = 0.26
    private static let feltEased = 0.12
    /// How near its end, of the whole way, the spring counts as done.
    private static let near = 0.004

    /// How far the zoom has come after `t` of its `length`, nought to one:
    /// on the landing spring, carrying `share` of the finger's speed, or
    /// `eased`, a short ease-out.
    private static func travelled(_ t: CFTimeInterval, length: CFTimeInterval, share: Double, eased: Bool) -> CGFloat {
        guard !eased else {
            let left = 1 - min(1, t / length)
            return CGFloat(1 - left * left * left)
        }
        return CGFloat(Tokens.Motion.land.value(at: t, velocity: share))
    }
}

/// A closure run on every frame the screen draws, until stopped or until
/// it says to stop (its owner gone): the display link holds its target, so
/// this, not the director, is held.
@MainActor
private final class FrameClock: NSObject {
    private var link: CADisplayLink?
    private let tick: () -> Bool

    init(tick: @escaping () -> Bool) {
        self.tick = tick
    }

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(fire))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire() {
        if !tick() { stop() }
    }
}

/// What comes in with the deck as the zoom brings it, and goes as early as
/// it leaves (DeckDirector.chrome): the deck's head. Its own view, so only
/// it is drawn again on each frame of the zoom; touched only once the deck
/// is at rest.
struct ComesWithDeck<Content: View>: View {
    let director: DeckDirector
    let content: Content

    init(director: DeckDirector, @ViewBuilder content: () -> Content) {
        self.director = director
        self.content = content()
    }

    var body: some View {
        let shown = DeckDirector.chrome(director.progress)
        content
            .opacity(Double(shown))
            .offset(y: -10 * (1 - shown))
            .allowsHitTesting(director.resting)
    }
}

/// The overview over the page: with no page to grow out of its card, it
/// fades in as the zoom comes, stepping in a little from larger, and out as
/// it goes. Its own view, so the overview within isn't drawn again on each
/// frame of the zoom.
struct DeckFade<Content: View>: View {
    let director: DeckDirector
    let content: Content

    init(director: DeckDirector, @ViewBuilder content: () -> Content) {
        self.director = director
        self.content = content()
    }

    var body: some View {
        let shown = director.hero == nil ? min(1, max(0, director.progress)) : 1
        content
            .opacity(Double(shown))
            .scaleEffect(1 + 0.06 * (1 - shown))
    }
}
