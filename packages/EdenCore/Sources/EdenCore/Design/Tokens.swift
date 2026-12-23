import CoreGraphics
import Foundation

// The numbers Eden is drawn with, kept once for every device: the greys, the
// springs, the sizes and the corners. Two apps that share a look should share
// the numbers that make it, not each keep a copy that drifts. Only numbers
// live here, no AppKit and no UIKit: each app turns them into its own colours
// and animations (Design.swift on the Mac and on the iPhone), so a change
// here reaches both.

/// Eden's design tokens. Each one has a single meaning, said beside it; a
/// view that wants something the tokens don't say asks for a new one rather
/// than picking a number of its own.
public enum Tokens {}

// MARK: - palette

extension Tokens {
    /// A grey, as a white level for a light window and one for a dark: 0 is
    /// black and 1 white.
    public struct Tone: Equatable, Sendable {
        public let light: CGFloat
        public let dark: CGFloat
        private let increasedLight, increasedDark: CGFloat

        public init(light: CGFloat, dark: CGFloat, increasedContrast: (light: CGFloat, dark: CGFloat)? = nil) {
            self.light = light
            self.dark = dark
            increasedLight = increasedContrast?.light ?? light
            increasedDark = increasedContrast?.dark ?? dark
        }

        /// Only the quieter text and symbols move towards ink with Increase
        /// Contrast. The ground they sit on stays put.
        public func white(dark isDark: Bool, increasedContrast: Bool = false) -> CGFloat {
            if increasedContrast { return isDark ? increasedDark : increasedLight }
            return isDark ? dark : light
        }
    }

    /// A colour that isn't grey, for a light window and a dark one.
    public struct Tint: Equatable, Sendable {
        public struct RGB: Equatable, Sendable {
            public let red, green, blue: CGFloat

            public init(red: CGFloat, green: CGFloat, blue: CGFloat) {
                self.red = red
                self.green = green
                self.blue = blue
            }
        }

        public let light: RGB
        public let dark: RGB

        public init(light: RGB, dark: RGB) {
            self.light = light
            self.dark = dark
        }

        public func rgb(dark isDark: Bool) -> RGB { isDark ? dark : light }
    }

    /// Eden's colours. Everything the browser draws is one of these greys:
    /// the page is the only colour on the screen. No accent colour, no brand
    /// colour; the dusk of the icon and the welcome painting stays there.
    public enum Palette {
        /// What chrome sits on: sheets, the start page, under a menu's glass.
        public static let ground = Tone(light: 1.0, dark: 0.11)
        /// Text and symbols on chrome.
        public static let ink = Tone(light: 0.09, dark: 0.93)
        /// Secondary text and symbols at rest.
        public static let muted = Tone(light: 0.55, dark: 0.58, increasedContrast: (0.28, 0.78))
        /// Quieter still: an address under its title, a card's edge.
        public static let faint = Tone(light: 0.83, dark: 0.32, increasedContrast: (0.40, 0.62))
        /// A choice that can't be made now, on glass: still readable, plainly off.
        public static let off = Tone(light: 0.58, dark: 0.44, increasedContrast: (0.34, 0.70))
        /// Separators.
        public static let hairline = Tone(light: 0.91, dark: 0.20)
        /// A filled row or tile at rest: the live tab, a pin, a stand-in.
        public static let wash = Tone(light: 0.937, dark: 0.175)
        /// The pin you are on, among pins that already wear the wash.
        public static let pinLive = Tone(light: 0.90, dark: 0.21)
        /// A row under the pointer or the finger.
        public static let hover = Tone(light: 0.965, dark: 0.15)
        /// Behind pages while they move between each other.
        public static let backdrop = Tone(light: 0.86, dark: 0.04)
        /// The ground of the tab deck. The private room is always the dark
        /// value, whatever the device's appearance.
        public static let deck = Tone(light: 0.95, dark: 0.07)

        /// The only two colours that aren't grey: a deep green, lighter on
        /// a dark window, for a connection nobody can read on the way, and
        /// an amber for one anybody can.
        public static let safe = Tint(light: Tint.RGB(red: 0.08, green: 0.50, blue: 0.24),
                                      dark: Tint.RGB(red: 0.29, green: 0.87, blue: 0.50))
        public static let unsafe = Tint(light: Tint.RGB(red: 0.71, green: 0.33, blue: 0.04),
                                        dark: Tint.RGB(red: 0.98, green: 0.75, blue: 0.14))
    }
}

// MARK: - the column of tabs

extension Tokens {
    /// A share of black over a light ground, or of white over a dark one:
    /// for greys on a space's colour, where an opaque one would hide it.
    public struct Glaze: Equatable, Sendable {
        public let light: CGFloat
        public let dark: CGFloat

        public init(light: CGFloat, dark: CGFloat) {
            self.light = light
            self.dark = dark
        }
    }

    /// The window round the page's card, and the column of tabs on it: a
    /// touch off the page's ground, so the card reads as one, and greys that
    /// keep the same steps from it that the page's keep from the white.
    public enum Column {
        public static let frame = Tone(light: 0.955, dark: 0.075)
        /// The live tab, the one under the pointer or the finger, a pinned
        /// square at rest, and the live one.
        public static let wash = Tone(light: 0.895, dark: 0.155)
        public static let hover = Tone(light: 0.915, dark: 0.13)
        public static let tile = Tone(light: 0.925, dark: 0.115)
        public static let pinLive = Tone(light: 0.86, dark: 0.19)

        /// The same on a space's colour, each the same step from the ground,
        /// with the quieter words and the lines.
        public struct Glazes: Equatable, Sendable {
            public let wash, hover, tile, pinLive, muted, faint: Glaze
        }

        public static let tinted = Glazes(wash: Glaze(light: 0.0628, dark: 0.0865), hover: Glaze(light: 0.0419, dark: 0.0595),
                                          tile: Glaze(light: 0.0314, dark: 0.0432), pinLive: Glaze(light: 0.0995, dark: 0.1243),
                                          muted: Glaze(light: 0.4241, dark: 0.5459), faint: Glaze(light: 0.1309, dark: 0.2649))
        /// On a bold colour, where the titles are drawn in the ink.
        public static let bold = Glazes(wash: Glaze(light: 0.10, dark: 0.28), hover: Glaze(light: 0.06, dark: 0.16),
                                        tile: Glaze(light: 0.07, dark: 0.20), pinLive: Glaze(light: 0.16, dark: 0.42),
                                        muted: Glaze(light: 0.66, dark: 0.82), faint: Glaze(light: 0.42, dark: 0.62))
    }
}

// MARK: - motion

extension Tokens {
    /// A spring, as SwiftUI describes one: `response` is how long one swing
    /// takes undamped, in seconds, and `damping` how much of the swing is
    /// taken out, 1 settling with no overshoot at all.
    public struct Spring: Equatable, Sendable {
        public let response: Double
        public let damping: Double

        /// `response` above nought, `damping` nought or more: anything else
        /// is no spring, and would move a view to infinity.
        public init(response: Double, damping: Double) {
            precondition(response > 0 && damping >= 0, "A spring needs a response above 0 and damping of 0 or more")
            self.response = response
            self.damping = damping
        }

        /// How far the spring has come from 0 towards 1 after `time` seconds,
        /// starting at `velocity` (in distances per second, so a finger's
        /// speed divided by the distance left). For a view moved by hand,
        /// frame by frame, as UIKit's display link moves the deck; SwiftUI
        /// and Core Animation work out their own.
        public func value(at time: Double, velocity: Double = 0) -> Double {
            guard time > 0 else { return 0 }
            let omega = 2 * Double.pi / response
            if damping < 1 {
                let decay = damping * omega
                let ringing = omega * (1 - damping * damping).squareRoot()
                let sway = (decay - velocity) / ringing
                return 1 - exp(-decay * time) * (cos(ringing * time) + sway * sin(ringing * time))
            }
            if damping == 1 {
                return 1 - exp(-omega * time) * (1 + (omega - velocity) * time)
            }
            // Over-damped: two decays, the slower one last to settle.
            let spread = (damping * damping - 1).squareRoot()
            let fast = -omega * (damping + spread), slow = -omega * (damping - spread)
            let share = (-velocity - fast) / (slow - fast)
            return 1 - share * exp(slow * time) - (1 - share) * exp(fast * time)
        }

        /// How long until the spring stays within `tolerance` of where it is
        /// going: when a hand-driven motion can stop and call itself done.
        public func duration(velocity: Double = 0, within tolerance: Double = 0.001) -> Double {
            let frame = 1.0 / 240
            var last = 0.0
            var time = frame
            // Long past what any of Eden's springs takes, so a mistaken one
            // still ends.
            while time < 4 {
                if abs(1 - value(at: time, velocity: velocity)) > tolerance { last = time }
                time += frame
            }
            return last + frame
        }
    }

    /// The handful of curves everything in Eden moves on. Using the same few
    /// everywhere is most of why the app feels like one piece of software
    /// rather than a pile of views.
    public enum Motion {
        /// Something moving between two places: rooms switching, the bar
        /// changing shape, welcome pages.
        public static let glide = Spring(response: 0.34, damping: 0.82)
        /// Something arriving or leaving: a menu, a panel, the bar folding
        /// and coming to rest.
        public static let settle = Spring(response: 0.30, damping: 0.86)
        /// Things making room for each other, with a little give: the rest
        /// closing up round a tab gone, a snap back, pins reordering.
        public static let closeUp = Spring(response: 0.38, damping: 0.74)
        /// The page into its card and back, a walk between tabs landing: no
        /// overshoot, since the page is coming to rest where it is read.
        public static let land = Spring(response: 0.38, damping: 1.0)
        /// The iPad's bar turning into its column: its glass goes to the
        /// side, and `columnLag` seconds later up to the window's height.
        /// Going back it comes down first, quicker than it went up, and then
        /// away from the side.
        public static let columnSlide = Spring(response: 0.28, damping: 0.92)
        public static let columnGrow = Spring(response: 0.36, damping: 0.86)
        public static let columnShrink = Spring(response: 0.21, damping: 1.0)
        public static let columnLag: Double = 0.09
        /// A card thrown away.
        public static let flight = Spring(response: 0.28, damping: 0.95)
        /// Any gesture let go into a spring, which carries on at the finger's
        /// speed (see `thrownLimit`).
        public static let thrown = Spring(response: 0.34, damping: 0.86)
        /// A finger's speed handed to `thrown`, as distances per second, is
        /// held within this either way, so a flick over a short way doesn't
        /// shoot past it.
        public static let thrownLimit: Double = 12
        /// The same for the page let go into its card or back out on
        /// `land`: held closer, so a hard flick near the end doesn't start
        /// the page faster than the eye can follow it slowing.
        public static let landLimit: Double = 8
        /// How long a finger holds still before it lifts for its speed to
        /// count as none, whatever its last moves said, in seconds.
        public static let still: Double = 0.08
        /// Fades, and every motion when the person has asked for less of it:
        /// an ease-out this long, in seconds.
        public static let quick: Double = 0.14
        /// The loading line moving on as the page comes in, and fading once
        /// it has: ease-outs this long, in seconds.
        public static let loading: Double = 0.22
        public static let loaded: Double = 0.3
        /// One colour giving way to the next behind the clock as the page
        /// scrolls or changes: an ease-out this long, in seconds.
        public static let recolour: Double = 0.2
        /// The colour at the page's top read again as it scrolls, at most
        /// this often, in seconds.
        public static let edgeRead: Double = 0.15
        /// How long a finger stays on the bar, or on a link, for its hold to
        /// count, in seconds: the page menu, or the link's preview, opens
        /// then.
        public static let hold: Double = 0.35
        /// One turn of the ring a loading page shows, in seconds.
        public static let ringTurn: Double = 0.85
    }
}

// MARK: - sizes

extension Tokens {
    /// Lengths of the touch chrome, the iPhone's and the iPad's, in points.
    /// The Mac's window has its own (Metrics there).
    public enum Metrics {
        /// From the screen's sides to the bar, the deck and the menus.
        public static let gutter: CGFloat = 16
        /// The bar's pieces: Back, the address and Tabs. Folded while a page
        /// is read, the address alone, this tall.
        public static let bar: CGFloat = 48
        public static let barFolded: CGFloat = 30
        /// Between the bar's pieces.
        public static let barGap: CGFloat = 8
        /// The bar's foot above the safe area, at rest and folded.
        public static let barLift: CGFloat = 8
        public static let barLiftFolded: CGFloat = 2
        /// How far a page scrolls to fold the bar all the way.
        public static let foldTravel: CGFloat = 44
        /// Between two pages while walking from one tab to the next.
        public static let walkGap: CGFloat = 12
        /// Walking: how far the page moves before it has stepped all the way
        /// back from the screen, and how much smaller it is then; how much
        /// of the finger's way it follows past an end, where there is
        /// nothing to walk to; how far across the page a walk goes before it
        /// is felt and the pill names where it would land; how far before
        /// letting go lands it; and how much of the finger's speed, in
        /// seconds of it, counts towards that.
        public static let walkEase: CGFloat = 60
        public static let walkShrink: CGFloat = 0.04
        public static let walkGive: CGFloat = 0.25
        public static let walkCommit: CGFloat = 1.0 / 3
        public static let walkLand: CGFloat = 0.5
        public static let walkThrow: CGFloat = 0.15
        /// The page lifted into the deck, or a card pulled back down into
        /// its page, let go at rest: how far of the way (of liftTravel) the
        /// tabs must have come up to open, and how much of it they must still
        /// show to stay. Let go moving faster than `liftFlick` points a
        /// second, the way the finger was going decides instead, opening
        /// from as little as `liftFloor` up.
        public static let liftCommit: CGFloat = 0.3
        public static let liftStay: CGFloat = 0.7
        public static let liftFlick: CGFloat = 120
        public static let liftFloor: CGFloat = 16
        /// Lifted on past the deck, it gives at most this far, less the
        /// further the finger goes (over this many points of it).
        public static let liftGive: CGFloat = 8
        public static let liftGiveScale: CGFloat = 40
        /// How far a finger moves on the bar before it is a swipe rather
        /// than a tap or a hold, as far as the system's own taps allow, and
        /// its way decided from there: sideways walks, up lifts. A drag on
        /// what lies over the page (the page menu's backdrop, the veil while
        /// typing) puts it away from as far.
        public static let barSlop: CGFloat = 10
        /// How far a finger lifts the page for the tabs to come all the way
        /// up, the page shrinking into its card point for point.
        public static let liftTravel: CGFloat = 200
        /// The page menu's foot above the safe area, clear of the bar.
        public static let menuAbove: CGFloat = bar + 18
        /// The page menu at its widest, and its room from the screen's sides.
        public static let menuWidth: CGFloat = 440
        public static let menuInset: CGFloat = 12
        /// Inside the page menu: the room round and between its cards (whose
        /// corner, Radius.panelCard, is the panel's less this, so the two run
        /// parallel).
        public static let menuPadding: CGFloat = 10
        /// The page menu's address, its big tiles, and its rows.
        public static let menuAddress: CGFloat = 58
        public static let menuTile: CGFloat = 72
        public static let menuRow: CGFloat = 46
        /// Back, Forward, Copy Link and Reload under the address.
        public static let menuButton: CGFloat = 48
        /// A row's room at its sides, the column its symbol sits in and the
        /// gap before its words; the line under the row starts under the
        /// words, past the symbol.
        public static let menuRowInset: CGFloat = 18
        public static let menuSymbol: CGFloat = 22
        public static let menuRowGap: CGFloat = 14
        public static let menuLineInset: CGFloat = menuRowInset + menuSymbol + menuRowGap

        /// Inside the address pill: its room at either end, open and folded,
        /// and between the pieces before the name.
        public static let pillEdge: CGFloat = 14
        public static let pillEdgeFolded: CGFloat = 10
        public static let pillGap: CGFloat = 6
        /// Inside the address pill: the column Reload sits in at its end,
        /// kept as wide at its start so the site's name stays in the middle.
        public static let pillEnd: CGFloat = 40
        /// The site's icon before its name.
        public static let pillIcon: CGFloat = 15
        /// Folded, the pill closes in on the site's name, this much wider.
        public static let pillFoldedRoom: CGFloat = 36
        /// Back and Tabs move this far outwards as the bar folds.
        public static let foldSlide: CGFloat = 28
        /// The loading line along the pill's foot.
        public static let loadingLine: CGFloat = 2
        /// The ring a loading page shows in place of its icon, and its line.
        public static let ring: CGFloat = 12
        public static let ringLine: CGFloat = 1.6
        /// A pin's tile at the foot of the tabs, and on the start page, where
        /// its name is under it; and the ring in a loading pin's place, as a
        /// share of its icon's size, the Mac's.
        public static let pinTile: CGFloat = 50
        public static let startTile: CGFloat = 56
        public static let pinRing: CGFloat = 11.0 / 16
        /// A capsule of glass with one thing to do in it (an empty room's
        /// New Tab, an error page's Try Again): its height at the usual text
        /// size, and the room either side of its words.
        public static let capsule: CGFloat = 46
        public static let capsuleInset: CGFloat = 20
        /// A link's preview: the card at its widest, the menu under it at
        /// its widest, and its rows.
        public static let previewWidth: CGFloat = 520
        public static let previewMenuWidth: CGFloat = 300
        public static let previewRow: CGFloat = 44
        /// The ring round Tabs while files download, filling as they come:
        /// its line, and its room inside the button's edge.
        public static let downloadRingLine: CGFloat = 2
        public static let downloadRingInset: CGFloat = 4
        /// A site's icon in the page menu's address.
        public static let siteIcon: CGFloat = 28
        /// A suggestion's row while typing, its room before its symbol and
        /// between its pieces, and the column at its end its fill-in arrow
        /// sits in.
        public static let suggestionRow: CGFloat = 44
        public static let suggestionInset: CGFloat = 12
        public static let suggestionFill: CGFloat = 40
        /// The suggestions' card's room round its rows, so a highlighted
        /// row's corner (Radius.row) runs parallel to the card's
        /// (Radius.floating).
        public static let floatingPadding: CGFloat = Radius.floating - Radius.row

        /// What the bar covers of the screen's foot, from the safe area's
        /// `bottom` inset: what a page is told is covered, and how tall the
        /// blur under the bar is. Folded, the address alone.
        public static func foot(safe bottom: CGFloat, folded: Bool = false) -> CGFloat {
            folded ? bottom + barLiftFolded + barFolded + 4 : bottom + barLift + bar + 14
        }
    }

    /// How round corners are, in points, always drawn continuous. Round
    /// pieces (the bar's, buttons, toasts) are capsules and circles, and
    /// need no number.
    public enum Radius {
        /// The page menu's panel, and the cards inside its 10 points of
        /// padding, so the two curves run parallel.
        public static let panel: CGFloat = 30
        public static let panelCard: CGFloat = panel - Metrics.menuPadding
        /// The page menu's big tiles, and another device's page as a tile.
        public static let tile: CGFloat = 18
        /// A card floating over the page: the suggestions, a link's preview.
        public static let floating: CGFloat = 24
        /// A highlighted row inside a floating card.
        public static let row: CGFloat = 18
        /// The menu under a link's preview.
        public static let previewMenu: CGFloat = 20
        /// A tab's card in the deck.
        public static let card: CGFloat = 22
        /// A screen with no home button, which a card zooms from and to.
        public static let screen: CGFloat = 55
        /// A page walked away from, at its furthest from the screen.
        public static let walking: CGFloat = 44
        /// A pin's tile.
        public static let pin: CGFloat = 13
        /// A tile on the start page, a little larger.
        public static let startTile: CGFloat = 14
        /// A site's icon at 28 to 30 points, and at 18.
        public static let icon: CGFloat = 7
        public static let smallIcon: CGFloat = 5
    }

    /// The blur under the iPhone's bar: the page softening toward the
    /// screen's edge, still readable through the upper part. Built of a few
    /// plain blurs of rising strength, each held part-way (`strength`, of a
    /// full blur) and laid over a band of the strip from `from` (0 its top,
    /// 1 the screen's edge) down, fading in over `fadeAbove` before it and
    /// `fadeBelow` after, so no band's edge shows.
    public enum Blur {
        public struct Step: Equatable, Sendable {
            public let strength: CGFloat
            public let from: CGFloat
        }

        public static let steps = [
            Step(strength: 0.03, from: 0),
            Step(strength: 0.06, from: 0.35),
            Step(strength: 0.11, from: 0.6),
            Step(strength: 0.18, from: 0.85),
        ]
        public static let fadeAbove: CGFloat = 0.25
        public static let fadeBelow: CGFloat = 0.15
    }

    /// Sizes for Astheric, the face for headings (Typeface), before Dynamic
    /// Type scales them. Everything else is SF, set by text style.
    public enum Display {
        /// A screen's sections, as the start page's.
        public static let heading: CGFloat = 26
        /// The welcome's titles.
        public static let title: CGFloat = 34
    }
}
