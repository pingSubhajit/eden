import SwiftUI

/// A colour field, paged swatches and two adjustments. The host supplies
/// the same ground it uses behind the tabs, in the chosen appearance.
public struct SpaceThemePicker<Ground: View>: View {
    @Binding private var space: Space
    @Binding private var scheme: ColorScheme?
    private let ground: Ground
    private let wide: Bool
    private let sidebar: Bool
    private let tick: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var page = 0
    @State private var dragging: Int?
    @State private var selection = 0
    /// From the pointer to the middle of the handle it picked up.
    @State private var grab = CGSize.zero
    /// Where the handles were put, for as long as the colours stay the same.
    /// A colour can't give its place back: white and black have no hue, and
    /// near them a rounded one is several points out.
    @State private var placed: (colours: [String], points: [ThemePoint])?

    public init(space: Binding<Space>, scheme: Binding<ColorScheme?>, wide: Bool = false, sidebar: Bool = false,
                tick: @escaping () -> Void,
                @ViewBuilder ground: () -> Ground) {
        _space = space
        _scheme = scheme
        self.wide = wide
        self.sidebar = sidebar
        self.tick = tick
        self.ground = ground()
        _page = State(initialValue: space.wrappedValue.themeColours.count > 1 ? 1 : 0)
    }

    private var colours: [String] { space.themeColours }
    private var points: [ThemePoint] {
        if let placed, placed.colours == colours { return placed.points }
        return colours.map(ThemePoint.init(hex:))
    }
    private var empty: Bool { colours.isEmpty }
    private var spring: Animation? { reduced ? nil : .spring(duration: 0.4, bounce: 0.3) }
    #if os(macOS)
    // The Mac column can be pulled down to 176 points, including its margins.
    private var target: CGFloat { sidebar ? 26 : 32 }
    private var swatchHeight: CGFloat { target }
    private var coloursPerPage: Int { 7 }
    private var arrowWidth: CGFloat { sidebar ? 20 : target }
    #else
    private var target: CGFloat { sidebar ? 36 : 44 }
    private var swatchHeight: CGFloat { 44 }
    private var coloursPerPage: Int { 5 }
    private var arrowWidth: CGFloat { sidebar ? 26 : 36 }
    #endif

    public var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 4))
        layout {
            field.frame(maxWidth: wide ? 246 : nil)
            VStack(spacing: wide ? 22 : 4) {
                swatches
                ThemeAdjustments(space: $space, tick: tick)
                    .disabled(empty)
                    .opacity(empty ? 0.36 : 1)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(sidebar ? 8 : 10)
        .background { ground.allowsHitTesting(false) }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var field: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.038))
            Canvas { context, size in
                let dot = Path(ellipseIn: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8))
                var grid = Path()
                for y in stride(from: 4.0, to: size.height, by: 6) {
                    for x in stride(from: 4.0, to: size.width, by: 6) {
                        grid.addPath(dot, transform: CGAffineTransform(translationX: x, y: y))
                    }
                }
                context.fill(grid, with: .color(.primary.opacity(0.10)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            if empty {
                #if os(macOS)
                Text("Click to add a colour")
                #else
                Text("Tap to add a colour")
                #endif
            }
            GeometryReader { geo in
                let size = geo.size.width
                let radius = max(1, size / 2 - target - (sidebar ? 19 : 24))
                let centre = CGPoint(x: size / 2, y: size / 2)
                let stops = colours
                let positions = points.map { point in
                    let radians = point.hue * .pi / 180
                    return CGPoint(x: centre.x + cos(radians) * point.radius * radius,
                                   y: centre.y + sin(radians) * point.radius * radius)
                }
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle())
                        .accessibilityElement()
                        .accessibilityLabel("Add a colour")
                        .accessibilityHidden(!empty)
                        .accessibilityAction { move(0, to: ThemePoint(hue: 165, radius: 0.5)) }
                    if positions.count > 1 {
                        Path { path in
                            path.addLines(positions)
                            if positions.count == 3 { path.closeSubpath() }
                        }
                        .stroke(.primary.opacity(0.32), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
                        .allowsHitTesting(false)
                    }
                    ForEach(positions.indices, id: \.self) { index in
                        point(index, hex: stops[index])
                            .position(positions[index])
                            .zIndex(index == selection ? 1 : 0)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let index: Int
                    if let dragging { index = dragging }
                    else {
                        let hit = ThemePoint.hit(drag.startLocation, positions: positions, selected: selection)
                        index = hit ?? 0
                        dragging = index
                        selection = index
                        if let hit {
                            grab = CGSize(width: positions[hit].x - drag.startLocation.x,
                                          height: positions[hit].y - drag.startLocation.y)
                            return
                        }
                        grab = .zero
                    }
                    let x = drag.location.x + grab.width - centre.x, y = drag.location.y + grab.height - centre.y
                    let point = ThemePoint(hue: atan2(y, x) * 180 / .pi, radius: hypot(x, y) / radius)
                    withAnimation(drag.translation == .zero ? spring : nil) { move(index, to: point) }
                }.onEnded { _ in withAnimation(spring) { dragging = nil } })
            }
            VStack {
                HStack(spacing: sidebar ? 6 : 12) {
                    appearance(nil, "sparkles", "System")
                    appearance(.light, "sun.max.fill", "Light")
                    appearance(.dark, "moon.stars.fill", "Dark")
                }
                Spacer()
                buttons
            }
            .padding(6)
        }
        .font(.system(size: sidebar ? 12 : 13, weight: .semibold))
        .aspectRatio(1, contentMode: .fit)
    }

    private func move(_ index: Int, to point: ThemePoint) {
        var next = space
        let points = next.themePoints(points, moving: index, to: point)
        next.moveColour(index, to: point)
        placed = (next.themeColours, points)
        space = next
    }

    private func point(_ index: Int, hex: String) -> some View {
        let active = index == selection
        let size: CGFloat = sidebar ? (active ? 32 : 26) : (active ? 46 : 36)
        return Circle().fill(Self.colour(hex))
            .overlay(Circle().strokeBorder(.white, lineWidth: sidebar ? 3 : (active ? 5 : 3)))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: dragging == index ? 9 : 4, y: 2)
            .scaleEffect(dragging == index ? 1.1 : 1)
            .accessibilityElement()
            .accessibilityLabel("Colour \(index + 1)")
            .accessibilityValue(hex)
            .accessibilityAdjustableAction { direction in
                guard points.indices.contains(index) else { return }
                let p = points[index]
                move(index, to: ThemePoint(hue: p.hue + (direction == .increment ? 10 : -10), radius: p.radius))
            }
            .accessibilityAction(named: "Remove Colour") { remove(index) }
            .contextMenu {
                Button("Remove Colour") { remove(index) }
                if space.gradient != nil {
                    Button("Remove Gradient") { space.setGradient(nil); selection = 0 }
                }
            }
    }

    private func appearance(_ value: ColorScheme?, _ symbol: String, _ name: String) -> some View {
        control(symbol, name, selected: scheme == value) { scheme = value }
    }

    private func control(_ symbol: String, _ name: String, selected: Bool = false, angle: Double = 0, action: @escaping () -> Void) -> some View {
        Button {
            tick()
            withAnimation(spring) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: sidebar ? 13 : 15, weight: .medium))
                .rotationEffect(.degrees(angle))
                .frame(width: sidebar ? 24 : 30, height: sidebar ? 24 : 30)
                .background(.primary.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 6))
                .frame(width: symbol.hasPrefix("chevron.") ? arrowWidth : target, height: target).contentShape(Rectangle())
        }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var buttons: some View {
        HStack(spacing: sidebar ? 6 : 12) {
            control("plus", "Add a Colour") {
                space.applyHarmony(colours.count == 1 ? .opposite : .split)
                selection = 0
            }.disabled(empty || colours.count == 3)
            control("minus", "Remove Last Colour") { remove(colours.count - 1) }.disabled(empty)
            control("point.3.connected.trianglepath.dotted", "Change harmony") {
                let options = SpaceGradient.Harmony.allCases.filter { $0.offsets.count == colours.count }
                guard !options.isEmpty else { return }
                let last = options.firstIndex { $0 == space.themeHarmony } ?? -1
                space.applyHarmony(options[(last + 1) % options.count])
                selection = 0
            }.disabled(colours.count < 2)
            if colours.count > 1 {
                let angle = space.editableGradient.angle
                control("arrow.up", "Gradient direction", angle: angle) {
                    space.changeTheme { $0.angle += 45 }
                }
                .accessibilityValue("\(Int(angle))°")
                .accessibilityIdentifier("gradient-direction")
            }
        }
    }

    private func remove(_ index: Int) {
        space.removeColour(index)
        selection = 0
    }

    private static func colour(_ hex: String) -> Color {
        let value = SpaceGradient.rgb(hex) ?? 0
        return Color(.sRGB, red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    private var pageCount: Int {
        2 + (SpaceGradient.swatches.count + coloursPerPage - 1) / coloursPerPage
    }

    private var swatches: some View {
        HStack(spacing: 0) {
            control("chevron.left", "Previous colours") { page -= 1 }.disabled(page == 0)
            #if os(iOS)
            GeometryReader { room in
                TabView(selection: $page) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        palette(index, width: room.size.width).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // A quick tap after an arrow must land on the new swatch.
                // Swipes still follow the finger and settle with the pager.
                .animation(nil, value: page)
            }
            .frame(height: swatchHeight)
            #else
            palette(page)
                .id(page)
                .transition(.opacity)
                .clipped()
            #endif
            control("chevron.right", "Next colours") { page += 1 }.disabled(page == pageCount - 1)
        }
    }

    private func palette(_ page: Int, width: CGFloat = 0) -> some View {
        let picks = SpaceGradient.swatches.dropFirst(max(0, page - 2) * coloursPerPage).prefix(coloursPerPage)
        #if os(iOS)
        // Leave room for the selection ring even in a resized iPad sidebar.
        let count = page == 0 ? SpaceAppearance.colours.count : page == 1 ? SpaceGradient.presets.count : picks.count
        let size = min(36, max(1, floor(width / CGFloat(count)) - 6))
        #else
        let size: CGFloat = sidebar ? 13 : 25
        #endif
        return HStack(spacing: 0) {
            if page == 0 {
                ForEach(SpaceAppearance.colours.indices, id: \.self) { index in
                    let c = SpaceAppearance.colours[index]
                    swatch(SpaceAppearance.colourNames[index], size: size, choice: index == 0 ? .none : .colour(index)) {
                        if index == 0 {
                            Image(systemName: "circle.slash")
                                .font(.system(size: min(size, target - 12), weight: .light))
                                .opacity(0.7)
                        } else {
                            Circle().fill(Color(red: c.red, green: c.green, blue: c.blue))
                        }
                    }
                }
            } else if page == 1 {
                ForEach(SpaceGradient.presets.indices, id: \.self) { index in
                    let preset = SpaceGradient.presets[index]
                    swatch(preset.name, size: size, choice: .preset(index)) {
                        Circle().fill(LinearGradient(colors: preset.gradient.colours.map(Self.colour),
                                                     startPoint: .bottomLeading, endPoint: .topTrailing))
                    }
                }
            } else {
                ForEach(picks, id: \.hex) { pick in
                    Button {
                        tick()
                        if empty { space.moveColour(0, to: ThemePoint(hex: pick.hex)) }
                        space.changeTheme {
                            $0.harmony = nil
                            $0.colours[min(selection, $0.colours.count - 1)] = pick.hex
                        }
                        space.showColour()
                    } label: {
                        dot(size: size, selected: colours.indices.contains(selection) && colours[selection] == pick.hex) {
                            Circle().fill(Self.colour(pick.hex))
                        }
                    }.accessibilityLabel(pick.name).help(pick.name)
                }
            }
        }
    }

    private func dot(size: CGFloat, selected: Bool, @ViewBuilder fill: () -> some View) -> some View {
        fill().frame(width: size, height: size)
            .padding(sidebar ? 1.5 : 2)
            .overlay(Circle().strokeBorder(.primary.opacity(selected ? 0.8 : 0), lineWidth: 1.5))
            .frame(maxWidth: .infinity, minHeight: swatchHeight)
            .contentShape(Rectangle())
    }

    private func swatch(_ name: String, size: CGFloat, choice: SpaceLookChoice, @ViewBuilder fill: () -> some View) -> some View {
        Button {
            tick()
            withAnimation(spring) {
                space.pickTheme(choice)
                selection = 0
            }
        } label: { dot(size: size, selected: choice != .none && space.lookChoice == choice, fill: fill) }
        .accessibilityLabel(name).help(name)
        .accessibilityAddTraits(space.lookChoice == choice ? .isSelected : [])
    }
}
