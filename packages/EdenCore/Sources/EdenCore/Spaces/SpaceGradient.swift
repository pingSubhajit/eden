import Foundation

/// The colours run in order, in sRGB. Angles follow CSS, clockwise from up.
/// A bad appearance in spaces.json must never cost the user the whole list.
public struct SpaceGradient: Codable, Hashable, Sendable {
    public var colours: [String]
    public var angle: Double
    public var grain: Bool
    // Keep the old grain flag and strength as fallbacks for earlier devices.
    public internal(set) var opacity: Double?
    public internal(set) var texture: Texture?
    public internal(set) var grainStep: Int?
    var harmony: Harmony?

    public enum Texture: String, Codable, CaseIterable, Sendable {
        case grain, sand, denim, tweed
    }

    public static let defaultAngle: Double = 135
    public static let most = 3

    public init(colours: [String], angle: Double = SpaceGradient.defaultAngle, grain: Bool = false) {
        self.colours = colours
        self.angle = angle.isFinite ? angle.truncatingRemainder(dividingBy: 360) : Self.defaultAngle
        if self.angle < 0 { self.angle += 360 }
        self.grain = grain
    }

    private enum CodingKeys: String, CodingKey { case colours, angle, grain, opacity, texture, grainStep, harmony }

    public init(from decoder: Decoder) throws {
        let fields = try? decoder.container(keyedBy: CodingKeys.self)
        self.init(colours: (try? fields?.decode([String].self, forKey: .colours)) ?? [],
                  angle: (try? fields?.decode(Double.self, forKey: .angle)) ?? Self.defaultAngle,
                  grain: (try? fields?.decode(Bool.self, forKey: .grain)) ?? false)
        if let value = try? fields?.decode(Double.self, forKey: .opacity), (0...1).contains(value) { opacity = value }
        if grain {
            texture = try? fields?.decode(Texture.self, forKey: .texture)
            if let step = try? fields?.decode(Int.self, forKey: .grainStep), (1...15).contains(step) { grainStep = step }
        }
        harmony = try? fields?.decode(Harmony.self, forKey: .harmony)
    }

    /// The same two or three stops for the editor and the window. Keep the
    /// original strings on disk until the user actually changes the gradient.
    public var stopsInUse: [String] {
        Array(colours.lazy.filter { Self.rgb($0) != nil }.prefix(Self.most))
    }

    public var usable: Bool { angle.isFinite && stopsInUse.count >= 2 }

    /// The window can draw part of a damaged or newer gradient. Only a
    /// complete one can be sent to another device.
    var syncable: Bool {
        angle.isFinite && (2...Self.most).contains(colours.count) && colours.allSatisfy { Self.rgb($0) != nil }
    }

    public static func rgb(_ hex: String) -> UInt32? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.utf8.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(text, radix: 16)
    }
}

/// Subtle is the default. A newer device's choice can wait for a build
/// that knows it without stopping the other spaces from loading.
public enum SpaceStrength: String, CaseIterable, Hashable, Codable, Sendable {
    case subtle, rich, vivid, bold

    public init(from decoder: Decoder) throws {
        let text = try? decoder.singleValueContainer().decode(String.self)
        self = text.flatMap(SpaceStrength.init(rawValue:)) ?? .subtle
    }
}
