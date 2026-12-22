import CoreGraphics
import Foundation

// The colours a tab group, or a folder of pins, can wear, and what each is
// drawn with in the column: one tinted surface, its heading, the card of the
// tab in front. Only numbers: each app turns them into its own colours
// (GroupLook.swift on the Mac and on the iPad).

/// The colours a group can wear: Eden's eight, taken from the landscape
/// paintings it is made around, in the order the menu shows them. Kept by
/// name, so a colour can be retuned without a group changing.
public enum GroupColour: String, Codable, CaseIterable, Identifiable, Sendable {
    case stone, sage, sky, heather, ochre, rose, madder, umber

    public var id: String { rawValue }
    public var name: String { rawValue.capitalized }

    /// A colour as another device, or a folder, names it: none, or one this
    /// Eden doesn't know, is Stone.
    public init(synced name: String?) {
        self = name.flatMap(GroupColour.init(rawValue:)) ?? .stone
    }
}

extension GroupColour {
    /// A colour in sRGB, laid this strongly over what is under it.
    public struct Shade: Equatable, Sendable {
        public let red, green, blue, alpha: CGFloat

        init(_ rgb: (CGFloat, CGFloat, CGFloat), alpha: CGFloat = 1) {
            (red, green, blue) = rgb
            self.alpha = alpha
        }
    }

    /// The swatch itself, as the paintings have it.
    private var rgb: (CGFloat, CGFloat, CGFloat) {
        let (r, g, b): (CGFloat, CGFloat, CGFloat) = switch self {
        case .stone: (0xA3, 0x9E, 0x93)
        case .sage: (0x7F, 0x96, 0x72)
        case .sky: (0x7E, 0xA2, 0xB6)
        case .heather: (0x8E, 0x81, 0xA3)
        case .ochre: (0xC9, 0xA0, 0x4A)
        case .rose: (0xC7, 0x90, 0x8F)
        case .madder: (0xA9, 0x5C, 0x54)
        case .umber: (0xB0, 0x6F, 0x42)
        }
        return (r / 255, g / 255, b / 255)
    }

    /// What the surfaces are tinted with. Stone, the neutral, goes much
    /// darker on dark, a quiet grey a little off the column's own; the
    /// colours keep their swatch.
    private func tint(dark: Bool) -> (CGFloat, CGFloat, CGFloat) {
        dark && self == .stone ? (0x44 / 255.0, 0x42 / 255.0, 0x3F / 255.0) : rgb
    }

    public var swatch: Shade { Shade(rgb) }
    /// The surface: the colour laid thinly over whatever ground the column has.
    public func fill(dark: Bool) -> Shade { Shade(tint(dark: dark), alpha: dark ? 0.30 : 0.24) }
    /// The same, stronger, while something carried over it would join it.
    public func lit(dark: Bool) -> Shade { Shade(tint(dark: dark), alpha: dark ? 0.46 : 0.40) }
    /// Its fine edge.
    public func edge(dark: Bool) -> Shade { Shade(tint(dark: dark), alpha: dark ? 0.45 : 0.40) }

    /// A heading's name, icon and chevron at rest: as strong as the title of
    /// a tab you aren't on (`grey`, its white level in sRGB), so a heading
    /// labels its tabs rather than outshining them. Stone's is that grey; a
    /// colour keeps its hue, taken lighter or darker until it is exactly as
    /// bright. A fixed step toward the ink left the swatches as uneven as
    /// they are: madder and umber stood out on light, ochre on dark.
    public func title(dark: Bool, grey: CGFloat) -> Shade {
        guard self != .stone else { return Shade((grey, grey, grey)) }
        return Shade(Self.mixed(tint(dark: dark), toLuminance: Self.luminance(of: (grey, grey, grey))))
    }

    /// The colour at full strength: darkened on light, lightened on dark, to
    /// read on its own surface. Nil for Stone, whose ink is the column's own.
    public func ink(dark: Bool) -> Shade? {
        guard self != .stone else { return nil }
        let (r, g, b) = tint(dark: dark)
        let to: CGFloat = dark ? 1 : 0, t: CGFloat = dark ? 0.30 : 0.32
        return Shade((r + (to - r) * t, g + (to - g) * t, b + (to - b) * t))
    }

    /// The tab in front, on the surface: white on light, the colour stronger
    /// on dark; on Stone's near-black, a lift of white.
    public func card(dark: Bool) -> Shade {
        guard dark else { return Shade((1, 1, 1), alpha: 0.92) }
        return self == .stone ? Shade((1, 1, 1), alpha: 0.09) : Shade(tint(dark: dark), alpha: 0.42)
    }

    /// A row on the surface under the pointer or the finger.
    public func hover(dark: Bool) -> Shade {
        dark && self == .stone ? Shade((1, 1, 1), alpha: 0.05) : Shade(tint(dark: dark), alpha: dark ? 0.20 : 0.16)
    }

    /// How bright a colour reads: its relative luminance, from sRGB.
    private static func luminance(of rgb: (CGFloat, CGFloat, CGFloat)) -> CGFloat {
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.0) + 0.7152 * linear(rgb.1) + 0.0722 * linear(rgb.2)
    }

    /// The colour mixed toward white, or black, until it is `target` bright.
    /// The mix only ever brightens, or darkens, as it goes, so halving the
    /// step finds it.
    private static func mixed(_ rgb: (CGFloat, CGFloat, CGFloat), toLuminance target: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let lighter = luminance(of: rgb) < target
        let to: CGFloat = lighter ? 1 : 0
        func mix(_ t: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
            (rgb.0 + (to - rgb.0) * t, rgb.1 + (to - rgb.1) * t, rgb.2 + (to - rgb.2) * t)
        }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<20 {
            let t = (low + high) / 2
            let short = lighter ? luminance(of: mix(t)) < target : luminance(of: mix(t)) > target
            if short { low = t } else { high = t }
        }
        return mix((low + high) / 2)
    }
}
