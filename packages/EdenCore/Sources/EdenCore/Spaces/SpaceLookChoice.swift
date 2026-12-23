// The Mac and iOS pickers offer the same choices. Both edit a single
// Space, either in the window or as a draft before the user saves it.
extension SpaceGradient {
    /// The colours the editor offers: twelve hues at one lightness and
    /// chroma, so each washes as strongly as the next, and two quiet ones.
    public static let swatches: [(name: String, hex: String)] = {
        let hues: [(String, Double)] = [
            ("Red", 25), ("Orange", 55), ("Amber", 85), ("Lime", 125), ("Green", 150), ("Teal", 185), ("Cyan", 215),
            ("Blue", 250), ("Indigo", 275), ("Violet", 300), ("Magenta", 330), ("Pink", 355),
        ]
        return hues.map { ($0.0, OKLab(lightness: 0.70, chroma: 0.14, hue: $0.1).hex) }
            + [("Graphite", OKLab(lightness: 0.62, chroma: 0.015, hue: 260).hex),
               ("Sand", OKLab(lightness: 0.78, chroma: 0.045, hue: 75).hex)]
    }()

    private static func swatch(_ name: String) -> String { swatches.first { $0.name == name }?.hex ?? "#808080" }

    public static let presets: [(name: String, gradient: SpaceGradient)] = [
        ("Sunrise", SpaceGradient(colours: [swatch("Amber"), swatch("Pink")])),
        ("Lagoon", SpaceGradient(colours: [swatch("Teal"), swatch("Blue")])),
        ("Orchard", SpaceGradient(colours: [swatch("Lime"), swatch("Teal")])),
        ("Dusk", SpaceGradient(colours: [swatch("Indigo"), swatch("Magenta"), swatch("Orange")])),
        ("Glacier", SpaceGradient(colours: [swatch("Cyan"), swatch("Indigo")])),
        ("Ember", SpaceGradient(colours: [swatch("Red"), swatch("Amber")])),
    ]

    /// A first gradient for a space: its colour, if it has one, into the
    /// hue beside it; Lagoon otherwise.
    public static func starting(from colour: Int) -> SpaceGradient {
        let from = ["", "Blue", "Green", "Orange", "Red", "Violet"]
        let to = ["", "Violet", "Teal", "Pink", "Amber", "Pink"]
        guard from.indices.contains(colour), colour > 0 else { return presets[1].gradient }
        return SpaceGradient(colours: [swatch(from[colour]), swatch(to[colour])])
    }
}

extension SpaceStrength {
    public var name: String {
        switch self {
        case .subtle: return "Subtle"
        case .rich: return "Rich"
        case .vivid: return "Vivid"
        case .bold: return "Bold"
        }
    }
}

/// What a space wears, as the picker names it: nothing, one of the colours,
/// one of the ready-made gradients, or a gradient of one's own.
public enum SpaceLookChoice: Equatable, Sendable {
    case none
    case colour(Int)
    case preset(Int)
    case custom
}

extension Space {
    public var lookChoice: SpaceLookChoice {
        if let gradient, gradient.usable {
            if let tintIndex, themeColours.count == 1 {
                let c = SpaceAppearance.colours[tintIndex]
                if themeColours.first == OKLab(r: c.red, g: c.green, b: c.blue).hex { return .colour(tintIndex) }
            }
            let at = SpaceGradient.presets.firstIndex { $0.gradient.colours == gradient.colours }
            return at.map(SpaceLookChoice.preset) ?? .custom
        }
        return tintIndex.map(SpaceLookChoice.colour) ?? .none
    }

    /// What the picker's preview says it is.
    public var lookName: String {
        switch lookChoice {
        case .none: return "No colour"
        case .colour(let colour): return SpaceAppearance.colourNames[colour]
        case .preset(let at): return SpaceGradient.presets[at].name
        case .custom: return themeColours.count == 1 ? "Custom colour" : "Custom gradient"
        }
    }

    public var editableGradient: SpaceGradient {
        guard var gradient, gradient.usable else { return .starting(from: colour) }
        gradient.colours = gradient.stopsInUse
        return gradient
    }
}

extension Space {
    /// A preset changes only the stops. Keep the underlying solid colour
    /// so removing a gradient goes back to the colour chosen before it.
    public mutating func chooseLook(_ choice: SpaceLookChoice) {
        switch choice {
        case .none:
            colour = 0
            gradient = nil
            strength = nil
        case .colour(let index):
            guard SpaceAppearance.colours.indices.contains(index) else { return }
            colour = index
            gradient = nil
            if index == 0 { strength = nil }
        case .preset(let index):
            guard SpaceGradient.presets.indices.contains(index) else { return }
            var next = editableGradient
            next.harmony = nil
            next.colours = SpaceGradient.presets[index].gradient.colours
            setGradient(next)
        case .custom:
            setGradient(editableGradient)
        }
    }

    public mutating func setGradient(_ value: SpaceGradient?) {
        gradient = value.flatMap {
            guard $0.usable else { return nil }
            var next = $0
            next.colours = $0.stopsInUse
            next.angle = SpaceGradient(colours: [], angle: $0.angle).angle
            return next
        }
        if gradient == nil && tintIndex == nil { strength = nil }
    }

    public mutating func setStrength(_ value: SpaceStrength) {
        strength = value == .subtle ? nil : value
    }
}
