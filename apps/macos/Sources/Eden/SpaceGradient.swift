import AppKit
import EdenCore
import SwiftUI

// The sidebar and the frame around the page draw their own parts of one
// gradient. Its colours, strengths and grain are worked out in EdenCore
// (SpaceWash.swift), as the iPad's are; here they are drawn, and chosen from.

extension Color {
    init(_ colour: OKLab) {
        let (r, g, b) = colour.srgb
        self.init(.sRGB, red: r, green: g, blue: b)
    }
}

extension SpaceGradient {
    /// What the gradient is drawn with, as SwiftUI takes it.
    func stops(count: Int = 24, strength: SpaceStrength = .subtle, dark: Bool = false) -> [Gradient.Stop] {
        mixed(count: count, strength: strength, dark: dark).map { Gradient.Stop(color: Color($0.colour), location: $0.at) }
    }

    /// Its first colour as drawn: for the space's dot and its menu.
    var lead: Color? { drawn.first.map(Color.init) }

    /// Where it starts and ends in a box at `frame` of a window `room` big.
    func points(frame: CGRect, room: CGSize) -> (start: UnitPoint, end: UnitPoint) {
        let ends = ends(frame: frame, room: room)
        return (UnitPoint(x: ends.start.x, y: ends.start.y), UnitPoint(x: ends.end.x, y: ends.end.y))
    }
}

// MARK: - drawing

extension Spaces {
    static func toned(_ index: Int, _ strength: SpaceStrength, dark: Bool) -> Color {
        guard let c = SpaceAppearance.toned(index, strength, dark: dark) else { return .clear }
        // Subtle is the colour as the lists and menus draw it.
        return strength == .subtle ? colours[index] : Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
    }
}

extension Browser {
    var wash: SpaceWash {
        guard prefs.usesSpaces, !isPopup else { return SpaceWash() }
        if let spaceEditor { return SpaceWash(spaceEditor.draft) }
        if let themePreview, themePreview.id == spaceID { return SpaceWash(themePreview) }
        return SpaceWash(space)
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
    private let previewing: Bool
    private let glass: Bool

    init(browser: Browser, onFrame: Bool, glass: Bool = false) {
        self.glass = glass
        offset = browser.spaceSwipeOffset
        width = browser.prefs.columnWidth
        from = browser.wash
        previewing = browser.themePreview != nil || browser.spaceEditor != nil
        enabled = browser.prefs.usesSpaces && !browser.isPopup
        ground = onFrame ? Palette.frame : Palette.ground
    }

    static func share(offset: CGFloat, width: CGFloat) -> Double {
        width > 0 ? min(1, abs(offset) / width) : 0
    }

    var body: some View {
        ZStack {
            WashLayer(wash: from, glass: glass)
                .animation(previewing ? nil : Motion.quick, value: from)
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
        let opacity = wash.opacity(dark: dark, glass: glass)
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
                    if gradient.grain, (!glass || gradient.grainStep != nil), let tile = Grain.image(gradient.texture) {
                        // Start the tile at the same pixel on both sides
                        // of the seam, including with the column on the right.
                        let side = CGFloat(Grain.side) / 2
                        let x = frame.minX - floor(frame.minX / side) * side
                        let y = frame.minY - floor(frame.minY / side) * side
                        tile
                            .frame(width: geo.size.width + x, height: geo.size.height + y)
                            .offset(x: -x, y: -y)
                            .opacity(gradient.noiseOpacity(strength: strength, dark: dark))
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

extension Grain {
    /// The tile (Grain.pixels), at two pixels a point: one grain to a pixel
    /// on a Retina screen.
    @MainActor static let tile: NSImage = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: side * 4, bitsPerPixel: 32)
        if let target = rep?.bitmapData {
            let pixels = Grain.pixels()
            target.update(from: pixels, count: pixels.count)
        }
        let image = NSImage(size: NSSize(width: side / 2, height: side / 2))
        if let rep { image.addRepresentation(rep) }
        return image
    }()
}
