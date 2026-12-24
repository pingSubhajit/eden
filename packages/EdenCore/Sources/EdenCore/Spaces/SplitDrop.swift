import CoreGraphics
import Foundation

/// Where a tab carried over a page would split it: the bands along the
/// page's sides that take it, as drawn and as read.
public enum SplitDrop {
    /// A page's sides split it, a band of either side two fifths of its
    /// width, and no narrower than this: only a strip down the middle,
    /// crossed on the way elsewhere, splits nothing. A quarter of the width
    /// was too little: a split often showed only once the tab was right at
    /// the page's edge.
    private static let band: CGFloat = 120
    private static let bandShare: CGFloat = 0.4

    /// The band along a page's top or bottom that stacks a page there:
    /// under a fifth of its height, no less than `downBand`, never
    /// more than half. Much narrower than the sides', which split it side
    /// by side, the way most pages are split: a tab carried in from the
    /// column at a row's height, or to the middle for a window of its own,
    /// passes over the top of the page and shouldn't stack it there.
    private static let downBand: CGFloat = 64
    private static let downShare: CGFloat = 0.18

    /// How far out of the band the hand goes before a shown split lets go.
    private static let slack: CGFloat = 20

    /// The band of either side of a page `width` wide that splits it, never
    /// more than half.
    public static func band(forWidth width: CGFloat) -> CGFloat {
        min(width / 2, max(band, width * bandShare))
    }

    /// The band along the top or bottom of a page `height` tall.
    public static func band(forHeight height: CGFloat) -> CGFloat {
        min(height / 2, max(downBand, height * downShare))
    }

    /// The side of a page `size` big that a hand at `point`, from the page's
    /// top left, would put a page on, nil over the middle: the band it is
    /// least deep into, of the bands of `allowed` it is in. The side already
    /// `shown` keeps `slack` more before it lets go.
    public static func edge(at point: CGPoint, in size: CGSize, shown: TabSplit.Edge? = nil,
                            allowed: Set<TabSplit.Edge>) -> TabSplit.Edge? {
        guard point.x >= 0, point.x <= size.width, point.y >= 0, point.y <= size.height else { return nil }
        let inside = TabSplit.Edge.allCases.compactMap { edge -> (edge: TabSplit.Edge, depth: CGFloat)? in
            guard allowed.contains(edge) else { return nil }
            let band = edge.across ? band(forWidth: size.width) : band(forHeight: size.height)
            let depth = switch edge {
            case .left: point.x
            case .right: size.width - point.x
            case .top: point.y
            case .bottom: size.height - point.y
            }
            return depth <= band + (shown == edge ? slack : 0) ? (edge, depth / max(1, band)) : nil
        }
        // The side shown wins a tie, so the hand on a corner doesn't flicker.
        return inside.min { a, b in a.depth == b.depth ? a.edge == shown : a.depth < b.depth }?.edge
    }
}
