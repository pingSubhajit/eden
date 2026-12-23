import CoreGraphics
import Foundation

// What a space washes the browser's chrome with, worked out once for every
// device: its colour or its gradient, how strongly, and where one gradient
// runs across the whole window. Only numbers: each app draws them in its own
// colours (SpaceGradient.swift on the Mac, ChromeGround.swift on the iPad).

/// What a space washes the chrome with: one of SpaceAppearance.colours, or
/// its gradient. Nil is nothing at all, the look every space had before.
public enum SpaceLook: Hashable, Sendable {
    case colour(Int)
    case gradient(SpaceGradient)
}

extension Space {
    public var look: SpaceLook? {
        if let gradient, gradient.usable { return .gradient(gradient) }
        return tintIndex.map(SpaceLook.colour)
    }

    /// How strongly it washes the chrome: Subtle unless chosen.
    public var washStrength: SpaceStrength { strength ?? .subtle }
}

/// Keep each end of a swipe at its own strength, including a space
/// with no colour at all.
public struct SpaceWash: Hashable, Sendable {
    public let look: SpaceLook?
    public let strength: SpaceStrength

    public func opacity(dark: Bool, glass: Bool = false) -> Double {
        guard case .gradient(let gradient) = look, let amount = gradient.opacity else {
            return glass ? 1 : strength.opacity(dark: dark)
        }
        return amount * (glass ? 1 : SpaceStrength.bold.opacity(dark: dark))
    }

    public init(_ space: Space? = nil) {
        look = space?.look
        strength = look == nil ? .subtle : space?.washStrength ?? .subtle
    }
}

extension SpaceGradient {
    /// Its colours as they may be drawn (OKLab.held). Lightness is limited
    /// so both window appearances stay legible.
    public var drawn: [OKLab] { stopsInUse.compactMap(OKLab.init(hex:)).map(\.held) }

    /// What the gradient is drawn with: its colours mixed in OKLab at
    /// `count` stops, evenly spaced. The system blends between neighbours,
    /// which are close enough that how it blends doesn't show.
    public func mixed(count: Int = 24, strength: SpaceStrength = .subtle, dark: Bool = false) -> [(colour: OKLab, at: Double)] {
        let lab = drawn.map { colour in
            guard let opacity else { return strength.tone(colour, dark: dark) }
            // Blend the existing contrast limits too. Snapping between them
            // would make a slow drag suddenly change the colour.
            return OKLab.along(SpaceStrength.allCases.map { $0.tone(colour, dark: dark) }, at: opacity)
        }
        guard count >= 2, lab.count >= 2 else { return [] }
        return (0..<count).map { step in
            let t = Double(step) / Double(count - 1)
            return (OKLab.along(lab, at: t), t)
        }
    }

    /// Where it starts and ends, as shares of a box at `frame` in a window
    /// `room` big: the line through the window's middle at `angle`, long
    /// enough that the window's corners lie on its ends, as in CSS. The
    /// column and the ground then each show their part of one gradient. No
    /// room (drawn off screen) is the box alone.
    public func ends(frame: CGRect, room: CGSize) -> (start: CGPoint, end: CGPoint) {
        let box = room.width > 0 && room.height > 0 ? CGRect(origin: .zero, size: room) : CGRect(origin: frame.origin, size: frame.size)
        let radians = angle.truncatingRemainder(dividingBy: 360) * .pi / 180
        let dx = sin(radians), dy = -cos(radians)
        let length = abs(box.width * dx) + abs(box.height * dy)
        let mid = CGPoint(x: box.midX, y: box.midY)
        let start = CGPoint(x: mid.x - dx * length / 2, y: mid.y - dy * length / 2)
        let end = CGPoint(x: mid.x + dx * length / 2, y: mid.y + dy * length / 2)
        func share(_ p: CGPoint) -> CGPoint {
            CGPoint(x: frame.width > 0 ? (p.x - frame.minX) / frame.width : 0,
                    y: frame.height > 0 ? (p.y - frame.minY) / frame.height : 0)
        }
        return (share(start), share(end))
    }
}

extension SpaceStrength {
    /// How much of the colour lies over the ground.
    public func opacity(dark: Bool) -> Double {
        switch self {
        case .subtle: return dark ? 0.11 : 0.07
        case .rich: return dark ? 0.22 : 0.18
        case .vivid: return dark ? 0.40 : 0.30
        case .bold: return dark ? 0.72 : 0.86
        }
    }

    /// The colour as this strength washes with it: more chroma, and its
    /// lightness held so the washed ground stays light in a light window
    /// (Vivid: no darker than 0.62) and deep in a dark one (Rich: no
    /// lighter than 0.72, Vivid: 0.48 to 0.58). Subtle is the colour as held.
    public func tone(_ colour: OKLab, dark: Bool) -> OKLab {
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
    public func grain(dark: Bool) -> Double {
        let base = dark ? Grain.dark : Grain.light
        switch self {
        case .subtle: return base
        case .rich: return base * 1.25
        case .vivid: return base * 1.5
        case .bold: return base * 1.75
        }
    }
}

extension SpaceAppearance {
    /// One of the plain colours as `strength` washes with it, in sRGB; nil
    /// for a place that is no colour.
    public static func toned(_ index: Int, _ strength: SpaceStrength, dark: Bool) -> (red: Double, green: Double, blue: Double)? {
        guard colours.indices.contains(index) else { return nil }
        let c = colours[index]
        guard strength != .subtle else { return (c.red, c.green, c.blue) }
        let (r, g, b) = strength.tone(OKLab(r: c.red, g: c.green, b: c.blue), dark: dark).srgb
        return (r, g, b)
    }
}

/// The grain: noise, half lighter and half darker than what is under it, in
/// one tile, made the first time an app wants it, and tiled. Never moves.
public enum Grain {
    /// How much of the tile shows. Faint enough to be felt, not seen as dots.
    public static let light = 0.035
    public static let dark = 0.04
    /// The tile's side, in pixels.
    public static let side = 128

    /// The tile, four bytes to a pixel: red, green, blue and alpha, each
    /// premultiplied. The same noise every launch, on every device.
    public static func pixels(texture: SpaceGradient.Texture = .grain) -> [UInt8] {
        var seed: UInt32 = 0x9E3779B9
        func next() -> Double {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return Double(seed) / Double(UInt32.max)
        }
        var out = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            // White or black, by how far from the middle.
            let x = i % side, y = i / side
            let noise = next() * 2 - 1
            let v: Double
            switch texture {
            case .grain: v = noise
            case .sand: v = noise > 0 ? sqrt(noise) : -sqrt(-noise)
            case .denim: v = noise * 0.6 + ((x + y) % 4 < 2 ? 0.4 : -0.4)
            case .tweed: v = noise * 0.55 + ((x / 3 + y / 3).isMultiple(of: 2) ? 0.45 : -0.45)
            }
            let alpha = UInt8(min(abs(v), 1) * 255)
            let ink: UInt8 = v > 0 ? alpha : 0
            out[i * 4] = ink; out[i * 4 + 1] = ink; out[i * 4 + 2] = ink; out[i * 4 + 3] = alpha
        }
        return out
    }
}
