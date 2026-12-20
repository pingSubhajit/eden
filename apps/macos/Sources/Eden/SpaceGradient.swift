import AppKit
import EdenCore
import SwiftUI

// The sidebar and the frame around the page draw their own parts of one
// gradient. Mix in OKLab to keep the middle of two strong colours from
// fading to grey. Limit lightness so both window appearances stay legible.

extension SpaceGradient {
    var drawn: [OKLab] { stopsInUse.compactMap(OKLab.init(hex:)).map(\.held) }

    /// What the gradient is drawn with: its colours mixed in OKLab at
    /// `count` stops, evenly spaced. SwiftUI blends between neighbours,
    /// which are close enough that how it blends doesn't show.
    func stops(count: Int = 24, strength: SpaceStrength = .subtle, dark: Bool = false) -> [Gradient.Stop] {
        let lab = drawn.map { strength.tone($0, dark: dark) }
        guard count >= 2, lab.count >= 2 else { return [] }
        return (0..<count).map { step in
            let t = Double(step) / Double(count - 1)
            let (r, g, b) = OKLab.along(lab, at: t).srgb
            return Gradient.Stop(color: Color(.sRGB, red: r, green: g, blue: b), location: t)
        }
    }

    /// Its first colour as drawn: for the space's dot and its menu.
    var lead: Color? {
        drawn.first.map { lab in let (r, g, b) = lab.srgb; return Color(.sRGB, red: r, green: g, blue: b) }
    }

    /// Where it starts and ends, as unit points of a box at `frame` in a
    /// window `room` big: the line through the window's middle at `angle`,
    /// long enough that the window's corners lie on its ends, as in CSS.
    /// The column and the ground then each show their part of
    /// one gradient. No room (drawn off screen) is the box alone.
    func points(frame: CGRect, room: CGSize) -> (start: UnitPoint, end: UnitPoint) {
        let box = room.width > 0 && room.height > 0 ? CGRect(origin: .zero, size: room) : CGRect(origin: frame.origin, size: frame.size)
        let radians = angle.truncatingRemainder(dividingBy: 360) * .pi / 180
        let dx = sin(radians), dy = -cos(radians)
        let length = abs(box.width * dx) + abs(box.height * dy)
        let mid = CGPoint(x: box.midX, y: box.midY)
        let start = CGPoint(x: mid.x - dx * length / 2, y: mid.y - dy * length / 2)
        let end = CGPoint(x: mid.x + dx * length / 2, y: mid.y + dy * length / 2)
        func unit(_ p: CGPoint) -> UnitPoint {
            UnitPoint(x: frame.width > 0 ? (p.x - frame.minX) / frame.width : 0,
                      y: frame.height > 0 ? (p.y - frame.minY) / frame.height : 0)
        }
        return (unit(start), unit(end))
    }

    // MARK: - choices

    /// The colours the editor offers: twelve hues at one lightness and
    /// chroma, so each washes as strongly as the next, and two quiet ones.
    static let swatches: [(name: String, hex: String)] = {
        let hues: [(String, Double)] = [
            ("Red", 25), ("Orange", 55), ("Amber", 85), ("Lime", 125), ("Green", 150), ("Teal", 185), ("Cyan", 215),
            ("Blue", 250), ("Indigo", 275), ("Violet", 300), ("Magenta", 330), ("Pink", 355),
        ]
        return hues.map { ($0.0, OKLab(lightness: 0.70, chroma: 0.14, hue: $0.1).hex) }
            + [("Graphite", OKLab(lightness: 0.62, chroma: 0.015, hue: 260).hex),
               ("Sand", OKLab(lightness: 0.78, chroma: 0.045, hue: 75).hex)]
    }()

    private static func swatch(_ name: String) -> String { swatches.first { $0.name == name }?.hex ?? "#808080" }

    static let presets: [(name: String, gradient: SpaceGradient)] = [
        ("Sunrise", SpaceGradient(colours: [swatch("Amber"), swatch("Pink")])),
        ("Lagoon", SpaceGradient(colours: [swatch("Teal"), swatch("Blue")])),
        ("Orchard", SpaceGradient(colours: [swatch("Lime"), swatch("Teal")])),
        ("Dusk", SpaceGradient(colours: [swatch("Indigo"), swatch("Magenta"), swatch("Orange")])),
        ("Glacier", SpaceGradient(colours: [swatch("Cyan"), swatch("Indigo")])),
        ("Ember", SpaceGradient(colours: [swatch("Red"), swatch("Amber")])),
    ]

    /// A first gradient for a space: its colour, if it has one, into the
    /// hue beside it; Lagoon otherwise.
    static func starting(from colour: Int) -> SpaceGradient {
        let from = ["", "Blue", "Green", "Orange", "Red", "Violet"]
        let to = ["", "Violet", "Teal", "Pink", "Amber", "Pink"]
        guard from.indices.contains(colour), colour > 0 else { return presets[1].gradient }
        return SpaceGradient(colours: [swatch(from[colour]), swatch(to[colour])])
    }
}

extension SpaceStrength {
    var name: String {
        switch self {
        case .subtle: return "Subtle"
        case .rich: return "Rich"
        case .vivid: return "Vivid"
        case .bold: return "Bold"
        }
    }

    func opacity(dark: Bool) -> Double {
        switch self {
        case .subtle: return dark ? Spaces.washDark : Spaces.washLight
        case .rich: return dark ? 0.22 : 0.18
        case .vivid: return dark ? 0.40 : 0.30
        case .bold: return dark ? 0.72 : 0.86
        }
    }

    /// The colour as this strength washes with it: more chroma, and its
    /// lightness held so the washed ground stays light in a light window
    /// (Vivid: no darker than 0.62) and deep in a dark one (Rich: no
    /// lighter than 0.72, Vivid: 0.48 to 0.58). Subtle is the colour as held.
    func tone(_ colour: OKLab, dark: Bool) -> OKLab {
        let (boost, band): (Double, ClosedRange<Double>) = {
            switch self {
            case .subtle: return (1, 0...1)
            case .rich: return (1.15, dark ? 0...0.72 : 0...1)
            case .vivid: return (1.3, dark ? 0.48...0.58 : 0.62...1)
            // Light enough for black ink in a light window, deep enough for white in a dark one.
            case .bold: return (1.6, dark ? 0.40...0.52 : 0.66...0.82)
            }
        }()
        // No more chroma than the band allows a colour, however strong: a
        // blue already near it would otherwise wash the column royal blue.
        let chroma = colour.chroma, wanted = min(chroma * boost, max(chroma, OKLab.mostChroma))
        let scale = chroma > 1e-9 ? wanted / chroma : 1
        return OKLab(L: min(max(colour.L, band.lowerBound), band.upperBound), a: colour.a * scale, b: colour.b * scale)
    }

    /// The grain, a touch stronger on a stronger colour, or it is lost in it.
    func grain(dark: Bool) -> Double {
        let base = dark ? Grain.dark : Grain.light
        switch self {
        case .subtle: return base
        case .rich: return base * 1.25
        case .vivid: return base * 1.5
        case .bold: return base * 1.75
        }
    }
}

extension Space {
    /// How strongly it washes the chrome: Subtle unless chosen.
    var washStrength: SpaceStrength { strength ?? .subtle }
}

/// What a space washes the chrome with: one of Spaces.colours, or its
/// gradient. Nil is nothing at all, the look every space had before.
enum SpaceLook: Hashable {
    case colour(Int)
    case gradient(SpaceGradient)
}

extension Space {
    var look: SpaceLook? {
        if let gradient, gradient.usable { return .gradient(gradient) }
        return tintIndex.map(SpaceLook.colour)
    }
}

// MARK: - OKLab

/// A colour in Björn Ottosson's OKLab: L from black (0) to white (1), a and
/// b its two opponent axes. Even steps in it look even, which sRGB's don't.
struct OKLab: Equatable {
    var L: Double
    var a: Double
    var b: Double

    init(L: Double, a: Double, b: Double) { self.L = L; self.a = a; self.b = b }

    init(lightness: Double, chroma: Double, hue degrees: Double) {
        let h = degrees * .pi / 180
        self.init(L: lightness, a: chroma * cos(h), b: chroma * sin(h))
    }

    init(r: Double, g: Double, b blue: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (lr, lg, lb) = (linear(r), linear(g), linear(blue))
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    }

    /// "#RRGGBB" or "RRGGBB"; nil for anything else.
    init?(hex: String) {
        guard let value = SpaceGradient.rgb(hex) else { return nil }
        self.init(r: Double((value >> 16) & 0xFF) / 255, g: Double((value >> 8) & 0xFF) / 255, b: Double(value & 0xFF) / 255)
    }

    var chroma: Double { (a * a + b * b).squareRoot() }

    /// Linear sRGB, unclamped: outside 0…1 is outside what sRGB can show.
    var linear: (Double, Double, Double) {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    private var inGamut: Bool {
        let (r, g, b) = linear
        let e = 1e-6
        return r >= -e && r <= 1 + e && g >= -e && g <= 1 + e && b >= -e && b <= 1 + e
    }

    /// Gamma-encoded sRGB, 0…1. A colour sRGB can't show keeps its
    /// lightness and hue and loses only as much chroma as it must.
    var srgb: (Double, Double, Double) {
        var colour = self
        if !inGamut {
            var low = 0.0, high = 1.0
            for _ in 0..<16 {
                let mid = (low + high) / 2
                if OKLab(L: L, a: a * mid, b: b * mid).inGamut { low = mid } else { high = mid }
            }
            colour = OKLab(L: L, a: a * low, b: b * low)
        }
        func encode(_ c: Double) -> Double {
            let c = min(max(c, 0), 1)
            return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        let (r, g, b) = colour.linear
        return (encode(r), encode(g), encode(b))
    }

    var hex: String {
        let (r, g, b) = srgb
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// The band a wash colour is held to: the plain colours' own, about
    /// 0.6 to 0.8. A near-black or near-white washed at their strength
    /// would move the ground as far as the grey of the live tab is from it.
    static let lightnessBand = 0.56...0.80
    static let mostChroma = 0.20

    var held: OKLab {
        let lightness = min(max(L, Self.lightnessBand.lowerBound), Self.lightnessBand.upperBound)
        let scale = chroma > Self.mostChroma ? Self.mostChroma / chroma : 1
        return OKLab(L: lightness, a: a * scale, b: b * scale)
    }

    /// Between `self` and `other` at t: straight across OKLab for the hue,
    /// with the chroma going evenly from one end's to the other's, so the
    /// middle is no greyer than the ends.
    func mix(_ other: OKLab, _ t: Double) -> OKLab {
        var out = OKLab(L: L + (other.L - L) * t, a: a + (other.a - a) * t, b: b + (other.b - b) * t)
        let wanted = chroma + (other.chroma - chroma) * t
        let has = out.chroma
        if has > 1e-4 { out.a *= wanted / has; out.b *= wanted / has }
        return out
    }

    /// Along a run of colours, evenly spaced, at t in 0…1.
    static func along(_ colours: [OKLab], at t: Double) -> OKLab {
        guard colours.count > 1 else { return colours.first ?? OKLab(L: 0.7, a: 0, b: 0) }
        let spot = min(max(t, 0), 1) * Double(colours.count - 1)
        let at = min(Int(spot), colours.count - 2)
        return colours[at].mix(colours[at + 1], spot - Double(at))
    }
}

// MARK: - drawing

extension Spaces {
    static let washLight = 0.07
    static let washDark = 0.11

    static func toned(_ index: Int, _ strength: SpaceStrength, dark: Bool) -> Color {
        guard colours.indices.contains(index) else { return .clear }
        guard strength != .subtle else { return colours[index] }
        let c = SpaceAppearance.colours[index]
        let (r, g, b) = strength.tone(OKLab(r: c.red, g: c.green, b: c.blue), dark: dark).srgb
        return Color(.sRGB, red: r, green: g, blue: b)
    }
}

/// Keep each end of a swipe at its own strength, including a space
/// with no colour at all.
struct SpaceWash: Hashable {
    let look: SpaceLook?
    let strength: SpaceStrength

    init(_ space: Space? = nil) {
        look = space?.look
        strength = look == nil ? .subtle : space?.washStrength ?? .subtle
    }
}

extension Browser {
    var wash: SpaceWash {
        SpaceWash(prefs.usesSpaces && !isPopup && !makingSpace ? space : nil)
    }

    /// The rows move one page at a time. Beyond the last page lies
    /// either another profile or the blank card for making a space.
    func washToward(_ side: Int) -> SpaceWash {
        guard prefs.usesSpaces, !isPopup, side != 0,
              let index = spaces.firstIndex(where: { $0.id == spaceID }) else { return wash }
        let step = side < 0 ? 1 : -1
        let next = (makingSpace ? spaces.count : index) + step
        if spaces.indices.contains(next) { return SpaceWash(spaces[next]) }
        if makingSpace { return wash }
        if let id = spaceBeyond(step) { return SpaceWash(Spaces.known[id]) }
        return next < 0 ? wash : SpaceWash()
    }
}

/// Only the two backgrounds watch each frame of the swipe. The incoming
/// layer includes its ground so even a swipe to no colour fades smoothly.
struct WindowWash: View {
    static let coordinates = "spaceWindow"
    @ObservedObject private var offset: SwipeOffset
    private let width: CGFloat
    private let from: SpaceWash
    private let ground: Color
    private let enabled: Bool
    private let glass: Bool

    init(browser: Browser, onFrame: Bool, glass: Bool = false) {
        self.glass = glass
        offset = browser.spaceSwipeOffset
        width = browser.prefs.columnWidth
        from = browser.wash
        enabled = browser.prefs.usesSpaces && !browser.isPopup
        ground = onFrame ? Palette.frame : Palette.ground
    }

    static func share(offset: CGFloat, width: CGFloat) -> Double {
        width > 0 ? min(1, abs(offset) / width) : 0
    }

    var body: some View {
        ZStack {
            WashLayer(wash: from, glass: glass)
                .animation(Motion.quick, value: from)
            if enabled, offset.value != 0, offset.toward != from {
                ground.overlay { WashLayer(wash: offset.toward, glass: glass) }
                    .compositingGroup()
                    .opacity(Self.share(offset: offset.value, width: width))
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WashLayer: View {
    let wash: SpaceWash
    /// Glass uses a single tint and grain over the whole window, even
    /// during a swipe. Both ends of the swipe supply their full colour.
    var glass = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let strength = wash.strength
        let opacity = glass ? 1 : strength.opacity(dark: dark)
        ZStack {
            switch wash.look {
            case .colour(let index):
                Spaces.toned(index, strength, dark: dark).opacity(opacity)
            case .gradient(let gradient):
                GeometryReader { geo in
                    // In the picker there is no window coordinate space.
                    // Its preview uses the same drawing in its own bounds.
                    let room = geo.bounds(of: .named(WindowWash.coordinates)) ?? CGRect(origin: .zero, size: geo.size)
                    let frame = CGRect(x: -room.minX, y: -room.minY, width: geo.size.width, height: geo.size.height)
                    let ends = gradient.points(frame: frame, room: room.size)
                    LinearGradient(stops: gradient.stops(strength: strength, dark: dark), startPoint: ends.start, endPoint: ends.end)
                        .opacity(opacity)
                    if !glass, gradient.grain {
                        // Start the tile at the same pixel on both sides
                        // of the seam, including with the column on the right.
                        let tile = Grain.tile
                        let x = frame.minX - floor(frame.minX / tile.size.width) * tile.size.width
                        let y = frame.minY - floor(frame.minY / tile.size.height) * tile.size.height
                        Image(nsImage: tile)
                            .resizable(resizingMode: .tile)
                            .frame(width: geo.size.width + x, height: geo.size.height + y)
                            .offset(x: -x, y: -y)
                            .opacity(strength.grain(dark: dark))
                    }
                }
                .clipped()
                .id(wash)
                .transition(.opacity)
            case nil:
                if glass { Palette.frame }
            }
        }
    }
}

/// The grain: noise, half lighter and half darker than what is under it,
/// in one tile made the first time it is wanted, and tiled. Never moves.
enum Grain {
    /// How much of the tile shows. Faint enough to be felt, not seen as dots.
    static let light = 0.035
    static let dark = 0.04

    @MainActor static let tile: NSImage = {
        let side = 128
        // The same noise every launch: a little generator of our own.
        var seed: UInt32 = 0x9E3779B9
        func next() -> Double {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return Double(seed) / Double(UInt32.max)
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: side * 4, bitsPerPixel: 32)
        if let pixels = rep?.bitmapData {
            for i in 0..<(side * side) {
                // Premultiplied: white or black, by how far from the middle.
                let v = next() * 2 - 1
                let alpha = UInt8(min(abs(v), 1) * 255)
                let ink: UInt8 = v > 0 ? alpha : 0
                pixels[i * 4] = ink; pixels[i * 4 + 1] = ink; pixels[i * 4 + 2] = ink; pixels[i * 4 + 3] = alpha
            }
        }
        // Two pixels a point: one grain to a pixel on a Retina screen.
        let image = NSImage(size: NSSize(width: side / 2, height: side / 2))
        if let rep { image.addRepresentation(rep) }
        return image
    }()
}
