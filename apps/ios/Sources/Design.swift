import EdenCore
import SwiftUI
import UIKit

// Eden's design tokens (EdenCore's Tokens), as the iPhone and iPad draw them:
// colours that follow the device's appearance, animations that give way to
// a short ease when the person has asked for less motion, the haptics, and
// the cap on the chrome's text. A view takes its colours, curves, sizes and
// corners from here, never a number of its own.

/// Eden's colours: greys, so the page is the only colour on the screen.
/// Each is Tokens.Palette's grey for the appearance it is drawn in, the
/// device's or one a view sets (a private room is always dark).
enum Palette {
    static let ground = tone(Tokens.Palette.ground)
    static let ink = tone(Tokens.Palette.ink)
    static let muted = tone(Tokens.Palette.muted)
    static let faint = tone(Tokens.Palette.faint)
    static let off = tone(Tokens.Palette.off)
    static let hairline = tone(Tokens.Palette.hairline)
    static let wash = tone(Tokens.Palette.wash)
    static let pinLive = tone(Tokens.Palette.pinLive)
    static let hover = tone(Tokens.Palette.hover)
    static let backdrop = tone(Tokens.Palette.backdrop)
    static let deck = tone(Tokens.Palette.deck)
    /// A connection anybody can read on the way: plain http.
    static let unsafe = Color(uiColor: UIColor(Tokens.Palette.unsafe))

    /// What is picked among its neighbours, where an app would use its accent
    /// colour: the room shown, the tab in front, an icon chosen.
    static let selection = ink.opacity(0.10)
    /// How far a page has loaded.
    static let loading = ink.opacity(0.55)
    /// A card or a tile on a menu's glass, a shade off the glass itself.
    static let raised = ink.opacity(0.07)
    /// Over the page while typing: the page still there, quietened, so the
    /// suggestions over it read.
    static let veil = ground.opacity(0.74)
    /// Over a menu's glass and under its words: enough of the ground that a
    /// photo or a bright logo on the page doesn't read through, and still
    /// glass.
    static let underGlass = ground.opacity(0.55)

    private static func tone(_ tone: Tokens.Tone) -> Color { Color(uiColor: UIColor(tone)) }
}

// Nonisolated, as the app's code is the main actor's unless it says so: SwiftUI
// resolves colours on its own rendering thread too, and a provider tied to the
// main actor stops the app there.
extension UIColor {
    /// A token's grey, for the appearance it is drawn in.
    nonisolated convenience init(_ tone: Tokens.Tone) {
        self.init { @Sendable traits in
            let white = tone.white(dark: traits.userInterfaceStyle == .dark,
                                   increasedContrast: traits.accessibilityContrast == .high)
            return UIColor(white: white, alpha: 1)
        }
    }

    /// A token's colour, for the appearance it is drawn in.
    nonisolated convenience init(_ tint: Tokens.Tint) {
        self.init { @Sendable traits in
            let rgb = tint.rgb(dark: traits.userInterfaceStyle == .dark)
            return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
    }
}

/// How things move: Tokens.Motion's springs as SwiftUI animations. With
/// Reduce Motion on, each is a 0.14 second ease in place of its spring: a
/// change still shows where it happens, but nothing swings or overshoots on
/// the way.
enum Motion {
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Something moving between two places (Tokens.Motion.glide).
    static var glide: Animation { spring(Tokens.Motion.glide) }
    /// Something arriving or leaving (Tokens.Motion.settle).
    static var settle: Animation { spring(Tokens.Motion.settle) }
    /// Things making room, with a little give (Tokens.Motion.closeUp).
    static var closeUp: Animation { spring(Tokens.Motion.closeUp) }
    /// The page into its card and back, with no overshoot (Tokens.Motion.land).
    static var land: Animation { spring(Tokens.Motion.land) }
    /// The bar's glass to the column's side and up to its height, and back:
    /// whichever comes second a little later (Tokens.Motion.columnSlide and
    /// the rest).
    static func columnSlide(opening: Bool) -> Animation {
        opening ? spring(Tokens.Motion.columnSlide) : later(spring(Tokens.Motion.columnSlide))
    }
    static func columnGrow(opening: Bool) -> Animation {
        opening ? later(spring(Tokens.Motion.columnGrow)) : spring(Tokens.Motion.columnShrink)
    }
    private static func later(_ animation: Animation) -> Animation {
        reduced ? animation : animation.delay(Tokens.Motion.columnLag)
    }
    /// A card thrown away (Tokens.Motion.flight).
    static var flight: Animation { spring(Tokens.Motion.flight) }
    /// Fades, and everything under Reduce Motion.
    static var quick: Animation { .easeOut(duration: Tokens.Motion.quick) }
    /// The loading line moving on, and fading once the page is in. Eases,
    /// not springs, so they stay as they are under Reduce Motion.
    static var loading: Animation { .easeOut(duration: Tokens.Motion.loading) }
    static var loaded: Animation { .easeOut(duration: Tokens.Motion.loaded) }
    /// One colour giving way to another behind the clock. An ease, so it
    /// stays as it is under Reduce Motion.
    static var recolour: Animation { .easeOut(duration: Tokens.Motion.recolour) }

    /// A gesture let go into a spring, carrying on at the finger's speed:
    /// `velocity` in points per second, `distance` the points left to go.
    static func thrown(velocity: CGFloat, distance: CGFloat) -> Animation {
        guard !reduced else { return quick }
        guard abs(distance) > 0.5 else { return glide }
        let limit = Tokens.Motion.thrownLimit
        let share = max(-limit, min(limit, Double(velocity / distance)))
        let spring = Tokens.Motion.thrown
        return .interpolatingSpring(Spring(response: spring.response, dampingRatio: spring.damping),
                                    initialVelocity: share)
    }

    /// The keyboard's own curve and length, for something that moves with
    /// it: the address becoming the field, and back.
    static func keyboard(duration: TimeInterval) -> Animation {
        reduced ? quick : .timingCurve(0.380, 0.700, 0.125, 1.000, duration: max(0.2, duration))
    }

    /// Where a flick at `velocity` (points per second) would come to rest,
    /// slowing as a scroll view does at its normal rate.
    static func project(velocity: CGFloat) -> CGFloat {
        let rate: CGFloat = 0.998
        return velocity / 1000 * rate / (1 - rate)
    }

    private static func spring(_ spring: Tokens.Spring) -> Animation {
        reduced ? quick : .spring(response: spring.response, dampingFraction: spring.damping)
    }
}

/// The touch chrome's lengths (Tokens.Metrics) and corners (Tokens.Radius).
typealias Metrics = Tokens.Metrics
typealias Radius = Tokens.Radius

/// Eden's haptics: five, each with one meaning, so a feel says what happened
/// without a look. A gesture that may end in one prepares it as it begins,
/// so it is felt the moment the gesture commits, not a beat later. Going
/// into the tab overview and back out is never felt.
enum Feel {
    /// A tap on chrome: a button, a room, a card closed; and each card
    /// passing the middle as the deck is walked.
    case tick
    /// A hold that opens something: a menu, a preview; pinning.
    case nudge
    /// A drag passing the point where letting go commits it.
    case cross
    /// Something finished: a download.
    case done
    /// Something that can't be done.
    case refuse

    func play() {
        switch self {
        case .tick: Self.light.impactOccurred()
        case .nudge: Self.medium.impactOccurred()
        case .cross: Self.selection.selectionChanged()
        case .done: Self.notice.notificationOccurred(.success)
        case .refuse: Self.notice.notificationOccurred(.warning)
        }
    }

    /// Wakes the Taptic Engine for this feel, for a gesture just begun.
    func prepare() {
        engine.prepare()
    }

    private var engine: UIFeedbackGenerator {
        switch self {
        case .tick: Self.light
        case .nudge: Self.medium
        case .cross: Self.selection
        case .done, .refuse: Self.notice
        }
    }

    // One of each, kept, so what `prepare` woke is what plays.
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()
}

/// The chrome's text: the bar, the deck's head and its cards' names. It
/// grows with Dynamic Type up to `cap`, about 1.4 times its usual size, and
/// no further, so the bar's pieces never run into each other. Pages, sheets
/// and Settings are never capped.
enum ChromeType {
    static let cap = DynamicTypeSize.xxxLarge

    /// `style`'s size in points at `size`, held at `cap`: for chrome laid
    /// out by measuring its text.
    static func pointSize(_ style: UIFont.TextStyle, at size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(size, cap)))
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
    }
}

extension View {
    /// Text in this view grows with Dynamic Type only up to ChromeType.cap.
    func chromeText() -> some View {
        dynamicTypeSize(...ChromeType.cap)
    }
}

/// One thing giving way to another as `progress` goes from 0 to 1: the
/// leaving one gone by half way, the coming one only from there, shrinking
/// and growing by `shrink` of its size. Worked out on every frame, since two
/// opacities left to SwiftUI blend straight and show both at once half way.
struct Handover: ViewModifier, Animatable {
    var progress: CGFloat
    let leaving: Bool
    var shrink: CGFloat = 0

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, min(1, progress))
        content
            .opacity(Double(leaving ? max(0, 1 - p * 2) : max(0, p * 2 - 1)))
            .scaleEffect(leaving ? 1 - shrink * p : 1 - shrink + shrink * p)
    }
}

/// A capsule of glass with one thing to do in it, under an empty state or
/// an error: the empty room's New Tab, the error page's Try Again. Taller
/// with the text, never cut.
struct CapsuleButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.body.weight(.semibold))
                .padding(.horizontal, Metrics.capsuleInset)
                .padding(.vertical, 8)
                .frame(minHeight: Metrics.capsule)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}
