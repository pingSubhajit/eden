import Foundation

extension SpaceGradient {
    enum Harmony: String, Codable, CaseIterable {
        case opposite, nearby, split, neighbours, triangle

        var offsets: [Double] {
            switch self {
            case .opposite: [0, 180]
            case .nearby: [0, -50]
            case .split: [0, 150, 210]
            case .neighbours: [0, 50, -50]
            case .triangle: [0, 120, 240]
            }
        }
    }

    public func noiseOpacity(strength: SpaceStrength, dark: Bool) -> Double {
        guard grain else { return 0 }
        guard let grainStep else { return strength.grain(dark: dark) }
        return Double(grainStep) / 15 * 0.15
    }
}

/// The field is a colour wheel without the rainbow painted under it.
/// The angle picks a hue and the radius runs from black to white.
struct ThemePoint {
    let hue: Double
    let radius: Double

    init(hue: Double, radius: Double) {
        self.hue = hue
        self.radius = min(1, max(0, radius))
    }

    init(hex: String) {
        let rgb = SpaceGradient.rgb(hex) ?? 0
        let r = Double(rgb >> 16), g = Double((rgb >> 8) & 255), b = Double(rgb & 255)
        let high = max(r, g, b), low = min(r, g, b), span = high - low
        if span == 0 { hue = 0 }
        else if high == r { hue = 60 * (g - b) / span }
        else if high == g { hue = 120 + 60 * (b - r) / span }
        else { hue = 240 + 60 * (r - g) / span }
        radius = (high + low) / 510
    }

    /// Nearby hues can overlap. Resolve the touch once, then keep that
    /// handle for the whole drag, including when the points cross.
    static func hit(_ touch: CGPoint, positions: [CGPoint], selected: Int) -> Int? {
        var closest: Int?
        var distance = 24.0
        for (i, position) in positions.enumerated() {
            let d = hypot(position.x - touch.x, position.y - touch.y)
            if d < distance || (d == distance && i == selected) {
                distance = d
                closest = i
            }
        }
        return closest
    }

    var hex: String {
        let h = (hue / 30).truncatingRemainder(dividingBy: 12)
        let amplitude = (0.9 + radius * 0.1) * min(radius, 1 - radius)
        func channel(_ shift: Double) -> Int {
            let k = (shift + h + 12).truncatingRemainder(dividingBy: 12)
            return Int(((radius - amplitude * max(-1, min(k - 3, 9 - k, 1))) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", channel(0), channel(8), channel(4))
    }
}

extension Space {
    // A constant gradient is a custom solid on older builds too. Named
    // solids still use their original index until adjusted.
    var themeColours: [String] {
        if let gradient, gradient.usable {
            let stops = gradient.stopsInUse
            return stops.count == 2 && stops.first == stops.last ? Array(stops.prefix(1)) : stops
        }
        guard let tintIndex else { return [] }
        let c = SpaceAppearance.colours[tintIndex]
        return [OKLab(r: c.red, g: c.green, b: c.blue).hex]
    }

    var themeOpacity: Double {
        gradient?.opacity ?? washStrength.opacity(dark: false) / SpaceStrength.bold.opacity(dark: false)
    }

    var themeGrain: Int {
        guard let gradient, gradient.grain else { return 0 }
        return gradient.grainStep ?? Int((washStrength.grain(dark: false) * 100).rounded())
    }

    var themeHarmony: SpaceGradient.Harmony? {
        guard let harmony = gradient?.harmony, harmony.offsets.count == themeColours.count else { return nil }
        return harmony
    }

    mutating func changeTheme(_ change: (inout SpaceGradient) -> Void) {
        let colours = themeColours
        guard !colours.isEmpty else { return }
        var next = editableGradient
        next.colours = colours
        change(&next)
        guard let first = next.colours.first else { chooseLook(.none); return }
        if next.colours.count == 1 { next.colours.append(first) }
        setGradient(next)
    }

    /// Choosing a named solid after turning the dial keeps the adjustments.
    /// With no adjustments, leave the solid in its original, indexed form.
    mutating func pickTheme(_ choice: SpaceLookChoice) {
        let wasEmpty = look == nil
        let previous = gradient
        chooseLook(choice)
        if wasEmpty, look != nil { setStrength(.vivid) }
        if case .colour = choice, let previous, previous.opacity != nil || previous.grain {
            changeTheme {
                $0.opacity = previous.opacity
                $0.grain = previous.grain
                $0.texture = previous.texture
                $0.grainStep = previous.grainStep
                $0.angle = previous.angle
            }
        }
        showColour()
    }

    /// A colour picked while the opacity is at nothing would change nothing
    /// on screen, so it comes back at the strength a first colour has.
    mutating func showColour() {
        if look != nil, themeOpacity == 0 { setThemeOpacity(0.4) }
    }

    mutating func setThemeOpacity(_ amount: Double) {
        let value = min(1, max(0, amount))
        guard look != nil else { return }
        changeTheme { $0.opacity = value }
        // Also keep the contrast of sidebar text in step with the tint.
        setStrength(value > 0.55 ? .bold : value > 0.3 ? .vivid : value > 0.14 ? .rich : .subtle)
    }

    mutating func setGrain(_ step: Int, texture: SpaceGradient.Texture? = nil) {
        changeTheme {
            $0.grain = step > 0
            $0.grainStep = step > 0 ? min(step, 15) : nil
            $0.texture = step > 0 ? texture ?? $0.texture : nil
        }
    }

    mutating func applyHarmony(_ harmony: SpaceGradient.Harmony) {
        guard let first = themeColours.first else { return }
        let point = ThemePoint(hex: first)
        // At black and white the handles would all sit on top of each other.
        let radius = min(0.92, max(0.34, point.radius))
        changeTheme { next in
            next.harmony = harmony
            next.colours = harmony.offsets.map { ThemePoint(hue: point.hue + $0, radius: radius).hex }
            if radius == point.radius { next.colours[0] = first }
        }
    }

    /// Where every handle sits once one has moved. In a harmony the others
    /// turn with it.
    func themePoints(_ points: [ThemePoint], moving index: Int, to point: ThemePoint) -> [ThemePoint] {
        guard points.indices.contains(index) else { return points.isEmpty ? [point] : points }
        if let offsets = themeHarmony?.offsets {
            let radius = min(0.98, max(0.16, point.radius))
            return offsets.map { ThemePoint(hue: point.hue + $0 - offsets[index], radius: radius) }
        }
        var next = points
        next[index] = point
        return next
    }

    mutating func moveColour(_ index: Int, to point: ThemePoint) {
        let colours = themeColours
        if colours.isEmpty {
            gradient = SpaceGradient(colours: [point.hex, point.hex])
            setThemeOpacity(0.4)
        } else if colours.indices.contains(index) {
            let turned = themeHarmony == nil ? nil
                : themePoints(colours.map(ThemePoint.init(hex:)), moving: index, to: point).map(\.hex)
            changeTheme { next in
                if let turned { next.colours = turned } else { next.colours[index] = point.hex }
            }
            showColour()
        }
    }

    mutating func removeColour(_ index: Int) {
        guard themeColours.indices.contains(index) else { return }
        changeTheme {
            $0.colours.remove(at: index)
            $0.harmony = nil
        }
    }
}
