import EdenCore
import SwiftUI
import UIKit

// What the iPad's window is painted with, behind the column of tabs and
// round the page's card: a plain grey, or a space's colour washed over it,
// from the same numbers the Mac's window has (EdenCore's SpaceWash and
// Tokens.Column).

/// The greys the column is drawn in, which change with what is under them:
/// opaque on the plain ground, and on a space's colour a share of black or
/// white over it, or an opaque grey would blot the colour out.
struct Greys {
    let wash: Color
    let hover: Color
    let tile: Color
    let pinLive: Color
    /// Behind the letter that stands for a site's icon.
    var letter = Palette.wash
    var muted = Palette.muted
    var faint = Palette.faint
    /// On a bold colour, where even a heading is drawn in the ink.
    var strong = false

    static let plain = Greys(wash: tone(Tokens.Column.wash), hover: tone(Tokens.Column.hover),
                             tile: tone(Tokens.Column.tile), pinLive: tone(Tokens.Column.pinLive))
    static let tinted = glazed(Tokens.Column.tinted)
    static let bold = glazed(Tokens.Column.bold, strong: true)

    /// On a space's colour, or on glass (`overPage`), which lets some of the
    /// page through: there an opaque grey would be no step from what is under
    /// it. A private tab's column has no colour.
    static func on(_ wash: SpaceWash, isPrivate: Bool, overPage: Bool = false) -> Greys {
        guard !isPrivate, wash.look != nil else { return overPage ? tinted : plain }
        return wash.strength == .bold ? bold : tinted
    }

    private static func tone(_ tone: Tokens.Tone) -> Color { Color(uiColor: UIColor(tone)) }

    private static func glazed(_ glazes: Tokens.Column.Glazes, strong: Bool = false) -> Greys {
        Greys(wash: Color(uiColor: UIColor(glazes.wash)), hover: Color(uiColor: UIColor(glazes.hover)),
              tile: Color(uiColor: UIColor(glazes.tile)), pinLive: Color(uiColor: UIColor(glazes.pinLive)),
              letter: Color(uiColor: UIColor(glazes.wash)),
              // The words, as the plain greys do, make way for Increase
              // Contrast.
              muted: Color(uiColor: UIColor(glazes.muted, increasedContrast: Tokens.Column.bold.muted)),
              faint: Color(uiColor: UIColor(glazes.faint, increasedContrast: Tokens.Column.bold.faint)), strong: strong)
    }
}

extension EnvironmentValues {
    @Entry var greys = Greys.plain
}

extension UIColor {
    /// A share of black over a light ground, or of white over a dark one.
    nonisolated convenience init(_ glaze: Tokens.Glaze, increasedContrast: Tokens.Glaze? = nil) {
        self.init { @Sendable traits in
            let dark = traits.userInterfaceStyle == .dark
            let glaze = traits.accessibilityContrast == .high ? increasedContrast ?? glaze : glaze
            return UIColor(white: dark ? 1 : 0, alpha: dark ? glaze.dark : glaze.light)
        }
    }
}

extension Color {
    init(_ colour: OKLab) {
        let (r, g, b) = colour.srgb
        self.init(.sRGB, red: r, green: g, blue: b)
    }
}

/// The window's ground: the space's wash, and as the column is swiped to
/// another space, that one's coming up over it as far as the finger has gone.
struct ChromeGround: View {
    let wash: SpaceWash
    var toward: SpaceWash?
    var share: Double = 0

    static let base = Color(uiColor: UIColor(Tokens.Column.frame))

    var body: some View {
        ZStack {
            WashLayer(wash: wash).animation(Motion.quick, value: wash)
            if let toward, toward != wash, share > 0 {
                // With the ground under it, so a swipe to a space of no
                // colour fades this one out as evenly.
                WashLayer(wash: toward).compositingGroup().opacity(share)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A space's colour or gradient over the window's grey, with its grain.
private struct WashLayer: View {
    let wash: SpaceWash
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            ChromeGround.base
            switch wash.look {
            case .colour(let index):
                if let c = SpaceAppearance.toned(index, wash.strength, dark: dark) {
                    Color(.sRGB, red: c.red, green: c.green, blue: c.blue).opacity(wash.strength.opacity(dark: dark))
                }
            case .gradient(let gradient):
                GeometryReader { room in
                    let ends = gradient.ends(frame: CGRect(origin: .zero, size: room.size), room: room.size)
                    let stops = gradient.mixed(strength: wash.strength, dark: dark)
                        .map { Gradient.Stop(color: Color($0.colour), location: $0.at) }
                    LinearGradient(stops: stops, startPoint: UnitPoint(x: ends.start.x, y: ends.start.y),
                                   endPoint: UnitPoint(x: ends.end.x, y: ends.end.y))
                        .opacity(wash.strength.opacity(dark: dark))
                    if gradient.grain, let tile = Grain.tile {
                        Image(uiImage: tile).resizable(resizingMode: .tile).opacity(wash.strength.grain(dark: dark))
                    }
                }
            case nil:
                EmptyView()
            }
        }
    }
}

extension Grain {
    /// The tile (Grain.pixels), at two pixels a point: one grain to a pixel
    /// on an iPad's screen.
    @MainActor static let tile: UIImage? = {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels()) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }()
}

// MARK: - a block's colour

/// A folder's or a tab group's colour as the column draws it, for the
/// appearance it is drawn in (EdenCore's GroupColour).
extension GroupColour {
    var fill: Color { Self.looks[self]?.fill ?? .clear }
    var lit: Color { Self.looks[self]?.lit ?? .clear }
    var edge: Color { Self.looks[self]?.edge ?? .clear }
    var title: Color { Self.looks[self]?.title ?? Palette.muted }
    var card: Color { Self.looks[self]?.card ?? .clear }
    var hover: Color { Self.looks[self]?.hover ?? .clear }
    /// Its swatch, to pick it by.
    var dot: UIColor { UIColor(swatch) }

    private struct Look {
        let fill, lit, edge, title, card, hover: Color
    }

    /// Made once: the title's shade takes some working out, and a column
    /// asks for it for every heading each time it is drawn.
    private static let looks: [GroupColour: Look] = Dictionary(uniqueKeysWithValues: allCases.map { colour in
        let grey = Tokens.Palette.muted
        return (colour, Look(fill: shade { colour.fill(dark: $0) }, lit: shade { colour.lit(dark: $0) },
                             edge: shade { colour.edge(dark: $0) },
                             title: Color(uiColor: titled(colour, light: grey.white(dark: false), dark: grey.white(dark: true),
                                                          strongLight: grey.white(dark: false, increasedContrast: true),
                                                          strongDark: grey.white(dark: true, increasedContrast: true))),
                             card: shade { colour.card(dark: $0) }, hover: shade { colour.hover(dark: $0) }))
    })

    private static func shade(_ of: (Bool) -> Shade) -> Color {
        let light = UIColor(of(false)), dark = UIColor(of(true))
        return Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    /// As bright as the title of a tab you aren't on, with Increase Contrast
    /// too.
    private static func titled(_ colour: GroupColour, light: CGFloat, dark: CGFloat,
                               strongLight: CGFloat, strongDark: CGFloat) -> UIColor {
        let plain = (UIColor(colour.title(dark: false, grey: light)), UIColor(colour.title(dark: true, grey: dark)))
        let strong = (UIColor(colour.title(dark: false, grey: strongLight)), UIColor(colour.title(dark: true, grey: strongDark)))
        return UIColor { @Sendable traits in
            let (light, dark) = traits.accessibilityContrast == .high ? strong : plain
            return traits.userInterfaceStyle == .dark ? dark : light
        }
    }
}

private extension UIColor {
    convenience init(_ shade: GroupColour.Shade) {
        self.init(red: shade.red, green: shade.green, blue: shade.blue, alpha: shade.alpha)
    }
}
