import EdenCore
import SwiftUI

// The iPad's column put away is a bar at the page's foot, and the two are
// one piece of glass: the bar's address slides to the column's side of the
// window and narrows to its width, then grows as tall as the window, and
// goes back the same way. Here is where that glass is at every step, and how
// much shows of what is on it.

/// How far the glass has gone from the bar to the column. Its parts move on
/// springs of their own, one a little behind the other.
struct ColumnShape: Equatable {
    /// To the column's side of the window, and its width.
    var across: CGFloat = 0
    /// To the window's height.
    var up: CGFloat = 0
    /// From over the page, 0, to beside it, 1: a part of the window, with no
    /// glass to see.
    var beside: CGFloat = 0

    /// Under Reduce Motion nothing travels: the column is where it will be,
    /// and comes and goes as the bar does the other way.
    var settled: ColumnShape { ColumnShape(across: 1, up: 1, beside: beside) }

    static let away = ColumnShape()
    static let over = ColumnShape(across: 1, up: 1)
    static let beside = ColumnShape(across: 1, up: 1, beside: 1)

    /// The bar's words and buttons, gone before the glass is far from where
    /// they stood.
    var barShown: CGFloat { 1 - Self.ease(max(across * 1.9, up * 6)) }
    /// The column's rows, coming into focus as the glass grows round them.
    var columnShown: CGFloat { Self.ease((up - 0.06) / 0.62) }

    private static func ease(_ share: CGFloat) -> CGFloat {
        let t = min(1, max(0, share))
        return t * t * (3 - 2 * t)
    }
}

/// What the glass moves between, in the window's own space.
struct ColumnStage: Equatable {
    let window: CGSize
    /// The safe area at the window's foot.
    let bottom: CGFloat
    /// The column's width.
    let column: CGFloat
    /// The site's name alone, as wide as the bar is folded.
    var name: CGFloat = 0

    /// Round the column where it is over the page.
    static let margin: CGFloat = 8
    /// The bar's address, open.
    static let address: CGFloat = 300

    /// The bar's height, and the room each round piece takes in it, as it
    /// folds to the site's name.
    static func height(_ fold: CGFloat) -> CGFloat { Metrics.bar - (Metrics.bar - Metrics.barFolded) * fold }
    static func gap(_ fold: CGFloat) -> CGFloat { Metrics.barGap * (1 - fold) }
    static func lift(_ fold: CGFloat) -> CGFloat { Metrics.barLift - (Metrics.barLift - Metrics.barLiftFolded) * fold }

    /// Two controls on each side keep the address centred as the bar folds.
    func address(_ fold: CGFloat) -> CGRect {
        let available = window.width - 2 * Metrics.gutter - 4 * (Metrics.bar + Metrics.barGap)
        let open = min(Self.address, max(1, available))
        let height = Self.height(fold), width = open + (name - open) * fold
        return CGRect(x: (window.width - width) / 2, y: window.height - bottom - Self.lift(fold) - height,
                      width: width, height: height)
    }

    /// The column, over the page or beside it.
    func column(_ beside: CGFloat) -> CGRect {
        let margin = Self.margin * (1 - beside)
        return CGRect(x: margin, y: margin, width: column, height: window.height - margin * 2)
    }

    /// The glass at any step. Its foot goes along with it to the side, and
    /// it grows up from there.
    func glass(_ shape: ColumnShape, fold: CGFloat) -> CGRect {
        let from = address(fold), to = column(shape.beside)
        func between(_ a: CGFloat, _ b: CGFloat, _ share: CGFloat) -> CGFloat { a + (b - a) * share }
        let height = max(1, between(from.height, to.height, shape.up))
        return CGRect(x: between(from.minX, to.minX, shape.across), y: between(from.maxY, to.maxY, shape.across) - height,
                      width: max(1, between(from.width, to.width, shape.across)), height: height)
    }

    /// How round it is: a capsule as the bar, a floating card's corner over
    /// the page, and square beside it, where it is the window's own ground.
    func corner(_ shape: ColumnShape, fold: CGFloat) -> CGFloat {
        let glass = glass(shape, fold: fold)
        let open = from(shape.up, address(fold).height / 2, Radius.floating) * (1 - min(1, max(0, shape.beside)))
        return max(0, min(open, glass.width / 2, glass.height / 2))
    }

    private func from(_ share: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * share }
}

extension View {
    /// The column's rows, or the ground under them, as much as the glass has
    /// grown to hold.
    func onColumnGlass(_ shape: ColumnShape, stage: ColumnStage, as part: ColumnGlassPart) -> some View {
        modifier(ColumnGlassReveal(shape: shape, stage: stage, part: part))
    }
}

enum ColumnGlassPart {
    /// The space's colour over the glass, so the column reads over any page
    /// as it does beside one.
    case ground
    case rows
}

/// Clips to the glass and carries what is on it, at each step of its way. A
/// modifier of its own, so a step draws nothing again but this.
private struct ColumnGlassReveal: ViewModifier {
    let shape: ColumnShape
    let stage: ColumnStage
    let part: ColumnGlassPart

    @Environment(\.colorScheme) private var scheme
    /// How much of the ground covers the page's own light: more in the dark,
    /// where a white page would shine through it.
    private var ground: CGFloat { scheme == .dark ? 0.88 : 0.8 }
    private static let blur: CGFloat = 14

    func body(content: Content) -> some View {
        ColumnSteps(shape: shape) { shape in
            // The bar is open by the time there is anything of this to see.
            let placed = Motion.reduced ? shape.settled : shape
            let glass = stage.glass(placed, fold: 0), shown = shape.columnShown
            content
                .blur(radius: part == .rows && !Motion.reduced ? (1 - shown) * Self.blur : 0)
                .offset(part == .rows ? ride(glass, placed) : .zero)
                .opacity(opacity(shown, shape))
                .clipShape(Placed(rect: glass, corner: stage.corner(placed, fold: 0)))
        }
    }

    /// The rows go up with the glass's head, the address first, as it was in
    /// the bar.
    private func ride(_ glass: CGRect, _ shape: ColumnShape) -> CGSize {
        CGSize(width: glass.minX, height: glass.minY - stage.column(shape.beside).minY)
    }

    private func opacity(_ shown: CGFloat, _ shape: ColumnShape) -> CGFloat {
        guard part == .ground else { return shown }
        // Come to rest beside the page, it is the window's own ground.
        guard shape != .beside else { return 0 }
        // Whole by the time it is there, when the glass under it goes
        // unseen.
        let beside = min(1, max(0, shape.beside))
        return shown * (ground + (1 - ground) * beside)
    }

    private struct Placed: Shape {
        let rect: CGRect
        let corner: CGFloat

        nonisolated func path(in _: CGRect) -> Path {
            corner > 0 ? Path(roundedRect: rect, cornerRadius: corner, style: .continuous) : Path(rect)
        }
    }
}

/// Draws `content` at every step of the glass's way. Each part of the shape
/// is stepped by itself: together, the spring set last would take over the
/// others, and the one that is to wait wouldn't.
struct ColumnSteps<Content: View>: View {
    let shape: ColumnShape
    @ViewBuilder let content: (ColumnShape) -> Content

    var body: some View {
        Step(animatableData: shape.across) { across in
            Step(animatableData: shape.up) { up in
                Step(animatableData: shape.beside) { beside in
                    content(ColumnShape(across: across, up: up, beside: beside))
                }
            }
        }
    }

    /// One part, a little past either end too where its spring goes there.
    private struct Step<Inner: View>: View, Animatable {
        var animatableData: CGFloat
        @ViewBuilder let inner: (CGFloat) -> Inner

        var body: some View { inner(animatableData) }
    }
}
