import SwiftUI

struct ThemeAdjustments: View {
    @Binding var space: Space
    let tick: () -> Void
    // Only actions on the dial should pulse. Picking a preset can change grain too.
    @State private var grainPulse = false

    var body: some View {
        HStack(spacing: 20) {
            wave
            dial
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 5)
    }

    private func adjust(_ amount: Double) {
        let value = min(1, max(0, amount))
        if (value * 10).rounded() != (space.themeOpacity * 10).rounded() { tick() }
        space.setThemeOpacity(value)
    }

    private var wave: some View {
        let value = space.themeOpacity
        return GeometryReader { geo in
            let width = max(1, geo.size.width - 16)
            let x = width * value + 8
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.08)).frame(height: 15)
                Canvas { context, size in
                    var path = Path()
                    for i in 0...180 {
                        let t = Double(i) / 180
                        let point = CGPoint(x: 8 + width * t, y: size.height / 2 - 18 * value * sin(12 * .pi * t))
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    let stroke = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                    context.stroke(path, with: .color(.primary.opacity(0.25)), style: stroke)
                    context.clip(to: Path(CGRect(x: 0, y: 0, width: x, height: size.height)))
                    context.stroke(path, with: .color(.primary.opacity(0.5)), style: stroke)
                }
                Capsule().fill(.primary).frame(width: 11 + value * 12, height: 42 + value * 10)
                    .position(x: x, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { adjust(($0.location.x - 8) / width) })
        }
        .frame(height: 60)
        .help("Colour opacity")
        .accessibilityElement()
        .accessibilityLabel("Colour opacity")
        .accessibilityIdentifier("theme-opacity")
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in adjust(value + (direction == .increment ? 0.05 : -0.05)) }
    }

    private func turn(_ step: Int) {
        guard step != space.themeGrain else { return }
        grainPulse.toggle()
        space.setGrain(step)
    }

    private func cycle() {
        grainPulse.toggle()
        let textures = SpaceGradient.Texture.allCases
        if space.themeGrain == 0 { space.setGrain(10, texture: .grain) }
        else if let index = textures.firstIndex(of: space.gradient?.texture ?? .grain), index + 1 < textures.count {
            space.setGrain(space.themeGrain, texture: textures[index + 1])
        } else { space.setGrain(0) }
    }

    private var dial: some View {
        let step = space.themeGrain
        let texture = space.gradient?.texture ?? .grain
        return ZStack {
            Circle().fill(.primary.opacity(0.04))
                .overlay { Grain.image(texture)?.opacity(step == 0 ? 0.15 : 0.35 + Double(step) / 25) }
                .clipShape(Circle()).frame(width: 41, height: 41)
            ForEach(0..<16, id: \.self) { i in
                let on = i == step
                Capsule().fill(.primary.opacity(on ? 0.8 : 0.14))
                    .frame(width: on ? 6 : 4, height: on ? 12 : 4)
                    .offset(y: -33)
                    .rotationEffect(.degrees(Double(i) * 22.5))
            }
        }
        .frame(width: 78, height: 78)
        #if os(macOS)
        .sensoryFeedback(.levelChange, trigger: grainPulse)
        #else
        .sensoryFeedback(.selection, trigger: grainPulse)
        #endif
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let x = drag.location.x - 39, y = drag.location.y - 39
            guard hypot(x, y) > 20 else { return }
            turn((Int((atan2(x, -y) * 8 / .pi).rounded()) + 16) % 16)
        }.onEnded { drag in
            if hypot(drag.startLocation.x - 39, drag.startLocation.y - 39) < 20,
               hypot(drag.translation.width, drag.translation.height) < 6 { cycle() }
        })
        .help("Drag to adjust grain. Click the centre to change texture.")
        .accessibilityElement()
        .accessibilityLabel("Grain")
        .accessibilityIdentifier("theme-grain")
        .accessibilityValue(step == 0 ? "Off" : "\(texture.rawValue.capitalized), \(step) of 15")
        .accessibilityAdjustableAction { direction in turn(min(15, max(0, step + (direction == .increment ? 1 : -1)))) }
        .accessibilityAction { cycle() }
    }
}
