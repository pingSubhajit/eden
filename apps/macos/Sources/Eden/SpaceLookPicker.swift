import AppKit
import EdenCore
import SwiftUI

// MARK: - choosing

/// What a space wears, as the picker names it: nothing, one of the colours,
/// one of the ready-made gradients, or a gradient of one's own.
enum SpaceLookChoice: Equatable {
    case none
    case colour(Int)
    case preset(Int)
    case custom
}

extension Space {
    var lookChoice: SpaceLookChoice {
        if let gradient, gradient.usable {
            let at = SpaceGradient.presets.firstIndex { $0.gradient.colours == gradient.colours }
            return at.map(SpaceLookChoice.preset) ?? .custom
        }
        return tintIndex.map(SpaceLookChoice.colour) ?? .none
    }

    /// What the picker's preview says it is.
    var lookName: String {
        switch lookChoice {
        case .none: return "No colour"
        case .colour(let colour): return SpaceAppearance.colourNames[colour]
        case .preset(let at): return SpaceGradient.presets[at].name
        case .custom: return "Custom gradient"
        }
    }

    var editableGradient: SpaceGradient {
        guard var gradient, gradient.usable else { return .starting(from: colour) }
        gradient.colours = gradient.stopsInUse
        return gradient
    }
}

extension Browser {
    /// A choice in the picker, made to the space at once: the window is the
    /// preview. A colour (or none) takes the gradient away; a ready-made
    /// gradient keeps the direction and grain the space's gradient had.
    func chooseLook(_ id: UUID, _ choice: SpaceLookChoice) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        let current = space.gradient.flatMap { $0.usable ? $0 : nil }
        switch choice {
        case .none: setSpaceColour(id, to: 0)
        case .colour(let colour): setSpaceColour(id, to: colour)
        case .preset(let at):
            guard SpaceGradient.presets.indices.contains(at) else { return }
            setSpaceGradient(id, to: SpaceGradient(colours: SpaceGradient.presets[at].gradient.colours,
                                                   angle: current?.angle ?? SpaceGradient.defaultAngle,
                                                   grain: current?.grain ?? false))
        case .custom:
            setSpaceGradient(id, to: current ?? SpaceGradient.starting(from: space.colour))
        }
    }

    /// The space's own gradient changed by `change`: its current one, or a
    /// first one from its colour.
    func editGradient(_ id: UUID, _ change: (inout SpaceGradient) -> Void) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        var gradient = space.editableGradient
        change(&gradient)
        setSpaceGradient(id, to: gradient)
    }

    /// Escape restores the three choices in one write. Keep edits to the
    /// name, icon or sign-ins made in another window while the picker was up.
    func restoreLook(_ before: Space) {
        changeLook(before.id) {
            $0.colour = before.colour
            $0.gradient = before.gradient
            $0.strength = before.strength
        }
    }
}

// MARK: - the picker

private struct ColourSwatches: View {
    let selected: Int?
    let choose: (Int) -> Void
    static let dot: CGFloat = 22

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Spaces.colours.indices, id: \.self) { index in
                Self.swatch(selected: selected == index, name: SpaceAppearance.colourNames[index],
                            action: { choose(index) }) {
                    if index == 0 {
                        ZStack {
                            Circle().strokeBorder(Palette.faint, lineWidth: 1)
                            Rectangle().fill(Palette.faint).frame(width: 1, height: Self.dot - 4)
                                .rotationEffect(.degrees(45))
                        }
                    } else {
                        Circle().fill(Spaces.colours[index])
                    }
                }
            }
        }
    }

    /// One size for every choice: the dot, and a ring round the one chosen.
    static func swatch(selected: Bool, name: String, action: @escaping () -> Void,
                        @ViewBuilder _ fill: () -> some View) -> some View {
        Button(action: action) {
            fill()
                .frame(width: Self.dot, height: Self.dot)
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Palette.ink.opacity(0.75) : .clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Colour…: everything a space can wear, in one popover by its icon. At the
/// top, the space's icon on its look and the look's name; under it the
/// colours with None, then the ready-made gradients, then a gradient of
/// one's own, folded until wanted. The ring is on what the space has. Every
/// pick is made to the space at once, so the window is the preview too; a
/// click elsewhere keeps it, Escape puts back what was there.
struct SpaceLookPicker: View {
    @ObservedObject var browser: Browser
    let id: UUID
    private let close: () -> Void
    @State private var customOpen: Bool
    /// The colour the swatches below the wells set.
    @State private var well = 0

    static let width: CGFloat = 288

    init(browser: Browser, id: UUID, close: @escaping () -> Void) {
        self.close = close
        self.browser = browser
        self.id = id
        let space = browser.spaces.first { $0.id == id } ?? browser.space
        _customOpen = State(initialValue: space.lookChoice == .custom)
    }

    private var space: Space { browser.spaces.first { $0.id == id } ?? browser.space }
    private var choice: SpaceLookChoice { space.lookChoice }
    private var solidColour: Int? {
        switch choice {
        case .none: return 0
        case .colour(let index): return index
        default: return nil
        }
    }
    /// The gradient the custom part shows: the space's, or the one a first
    /// change would make.
    private var shownGradient: SpaceGradient {
        space.editableGradient
    }

    static let directions: [(angle: Double, symbol: String, name: String)] = [
        (0, "arrow.up", "Up"), (45, "arrow.up.right", "Up and right"), (90, "arrow.right", "Right"),
        (135, "arrow.down.right", "Down and right"), (180, "arrow.down", "Down"), (225, "arrow.down.left", "Down and left"),
        (270, "arrow.left", "Left"), (315, "arrow.up.left", "Up and left"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            preview

            section("Colour") {
                ColourSwatches(selected: solidColour) { index in
                    browser.chooseLook(id, index == 0 ? .none : .colour(index))
                }
            }

            section("Gradient", canRemove: space.gradient?.usable == true) {
                HStack(spacing: 10) {
                    ForEach(SpaceGradient.presets.indices, id: \.self) { at in
                        let preset = SpaceGradient.presets[at]
                        ColourSwatches.swatch(selected: choice == .preset(at), name: preset.name,
                                              action: { browser.chooseLook(id, .preset(at)) }) {
                            Circle().fill(LinearGradient(stops: preset.gradient.stops(count: 8),
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                }
            }

            section("Strength") { strengthControl }

            if browser.prefs.glass {
                section("Glass · All spaces") {
                    VStack(alignment: .leading, spacing: 10) {
                        let prefs = browser.prefs
                        GlassSlider(name: "Transparency", value: Binding(get: { prefs.glassClear }, set: { prefs.glassClear = $0 }))
                        GlassSlider(name: "Grain", value: Binding(get: { prefs.glassGrain }, set: { prefs.glassGrain = $0 }))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(Motion.quick) { customOpen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(customOpen ? 90 : 0))
                        Text("Custom gradient")
                            .font(.system(size: 11, weight: .medium))
                        if choice == .custom {
                            Circle().fill(Palette.ink.opacity(0.7)).frame(width: 5, height: 5)
                                .accessibilityLabel("Chosen")
                        }
                    }
                    .foregroundStyle(Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if customOpen { custom.transition(.opacity) }
            }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .onChange(of: browser.spaceID == id && browser.prefs.usesSpaces && !browser.makingSpace) { _, active in
            if !active { close() }
        }
        // Switching from a three-stop preset to a pair may remove the
        // selected well. The next swatch must still have somewhere to go.
        .onChange(of: shownGradient.colours.count) { _, count in well = min(well, count - 1) }
    }

    // MARK: pieces

    /// Use the same ground and strength as the sidebar in both appearances.
    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            shape.fill(browser.glassy || browser.asCards ? Palette.frame : Palette.ground)
            WashLayer(wash: SpaceWash(space), glass: browser.glassy)
                .opacity(browser.glassy ? (1 - browser.prefs.glassClear) * GlassGround.mostTint : 1)
                .clipShape(shape)
            Image(systemName: space.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(choice == .none ? Palette.muted : Palette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(space.lookName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.ink.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
        .frame(height: 76)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(space.name): \(space.lookName)")
    }

    /// Subtle, Rich, Vivid or Bold, for the colour and the gradient alike, in
    /// the same small segmented row as the gradient's directions. With no
    /// colour there is nothing to strengthen: shown, but not to be had.
    private var strengthControl: some View {
        let current = space.washStrength
        let off = choice == .none
        return HStack(spacing: 0) {
            ForEach(SpaceStrength.allCases, id: \.self) { strength in
                let on = current == strength
                Button { browser.setSpaceStrength(id, to: strength) } label: {
                    Text(strength.name)
                        .font(.system(size: 11, weight: on ? .medium : .regular))
                        .foregroundStyle(on ? Palette.ink : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Palette.ground)
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(strength.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.hover))
        .opacity(off ? 0.45 : 1)
        .disabled(off)
        .help(off ? "Choose a colour or a gradient first" : "How strongly the space's colour shows")
    }

    private var custom: some View {
        let gradient = shownGradient
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ForEach(gradient.colours.indices, id: \.self) { index in
                    ColourSwatches.swatch(selected: well == index, name: "Colour \(index + 1)", action: { well = index }) {
                        Circle().fill(colour(gradient.colours[index]))
                    }
                }
                if gradient.colours.count < SpaceGradient.most {
                    round("plus", "Add a Colour") {
                        browser.editGradient(id) {
                            if $0.colours.count < SpaceGradient.most, let last = $0.colours.last { $0.colours.append(last) }
                        }
                        well = min(gradient.colours.count, SpaceGradient.most - 1)
                    }
                } else {
                    round("minus", "Remove the Last Colour") {
                        browser.editGradient(id) { if $0.colours.count > 2 { $0.colours.removeLast() } }
                        well = min(well, gradient.colours.count - 2)
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(ColourSwatches.dot), spacing: 10), count: 7), alignment: .leading, spacing: 10) {
                ForEach(SpaceGradient.swatches, id: \.hex) { pick in
                    let on = gradient.colours.indices.contains(well) && gradient.colours[well] == pick.hex
                    Button {
                        browser.editGradient(id) { if $0.colours.indices.contains(well) { $0.colours[well] = pick.hex } }
                    } label: {
                        Circle().fill(colour(pick.hex))
                            .frame(width: ColourSwatches.dot, height: ColourSwatches.dot)
                            .overlay {
                                if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(pick.name)
                    .accessibilityLabel(pick.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 0) {
                ForEach(Self.directions, id: \.angle) { direction in
                    let on = gradient.angle.rounded() == direction.angle
                    Button { browser.editGradient(id) { $0.angle = direction.angle } } label: {
                        Image(systemName: direction.symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(on ? Palette.ink : Palette.muted)
                            .frame(width: 30, height: 22)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Palette.ground)
                                        .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(direction.name)
                    .accessibilityLabel(direction.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.hover))
            if !browser.glassy {
                HStack {
                    Text("Grain").font(.system(size: 12)).foregroundStyle(Palette.ink)
                    Spacer()
                    Toggle("Gradient grain", isOn: Binding(get: { gradient.grain }, set: { on in browser.editGradient(id) { $0.grain = on } }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                }
            }
        }
    }

    private func section(_ title: String, canRemove: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                if canRemove {
                    Spacer()
                    Button("Remove Gradient") { browser.setSpaceGradient(id, to: nil) }
                        .buttonStyle(.plain)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.secondary)
            content()
        }
    }

    private func round(_ symbol: String, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Palette.muted)
                .frame(width: ColourSwatches.dot, height: ColourSwatches.dot)
                .background(Circle().fill(Palette.hover))
                .padding(3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    private func colour(_ hex: String) -> Color {
        guard let lab = OKLab(hex: hex) else { return .gray }
        let (r, g, b) = lab.srgb
        return Color(.sRGB, red: r, green: g, blue: b)
    }
}

/// Anchor the picker at the click that opened the Space menu. The menu
/// itself has gone by the time the popover appears.
@MainActor
final class SpaceLookPopover: NSObject, NSPopoverDelegate {
    private static var shown: SpaceLookPopover?
    private let popover = NSPopover()
    private weak var browser: Browser?
    private let before: Space
    private let glass: (Double, Double)?

    private init(browser: Browser, before: Space) {
        self.browser = browser
        self.before = before
        glass = browser.prefs.glass ? (browser.prefs.glassClear, browser.prefs.glassGrain) : nil
    }

    static func show(for browser: Browser, id: UUID, at anchor: NSPoint) {
        guard browser.spaceID == id, browser.prefs.usesSpaces, !browser.makingSpace,
              let window = browser.window, window.isVisible, let content = window.contentView,
              let before = browser.spaces.first(where: { $0.id == id }) else { return }
        shown?.popover.close()
        let picker = SpaceLookPopover(browser: browser, before: before)
        shown = picker
        let host = NSHostingController(rootView: SpaceLookPicker(browser: browser, id: id) { [weak picker] in
            picker?.popover.close()
        })
        host.sizingOptions = .preferredContentSize
        let popover = picker.popover
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = !Motion.reduced
        popover.delegate = picker
        let point = content.convert(window.convertPoint(fromScreen: anchor), from: nil)
        let spot = NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
        popover.show(relativeTo: spot, of: content, preferredEdge: browser.prefs.sidePosition == .right ? .minX : .maxX)
        guard popover.isShown else { shown = nil; return }
    }

    static func cancel(in window: NSWindow?) -> Bool {
        guard let window, let picker = shown,
              window === picker.popover.contentViewController?.view.window || window === picker.browser?.window else { return false }
        picker.browser?.restoreLook(picker.before)
        if let glass = picker.glass, let prefs = picker.browser?.prefs {
            (prefs.glassClear, prefs.glassGrain) = glass
        }
        picker.popover.close()
        return true
    }

    func popoverWillClose(_ notification: Notification) {
        if Self.shown === self { Self.shown = nil }
    }
}

private struct GlassSlider: View {
    let name: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
            Slider(value: $value, in: 0...1)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityLabel(name)
        }
    }
}
