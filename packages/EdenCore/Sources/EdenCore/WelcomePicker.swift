import SwiftUI

/// Measure the selector before the menu opens. A wrapped label must fit
/// inside the moving card all the way back to its resting position.
private struct ChoiceAnchor: PreferenceKey {
    var card: Anchor<CGRect>?
    var lineHeight: CGFloat = FirstPages.controlHeight

    static var defaultValue: Self { Self() }
    static func reduce(value: inout Self, nextValue: () -> Self) {
        let next = nextValue()
        value.card = next.card ?? value.card
        value.lineHeight = max(value.lineHeight, next.lineHeight)
    }
}

/// Both selectors put a second sheet of paper over their parent, anchored
/// to the same line. The parent owns the selection and its side effects.
public struct WelcomePicker<Choice: Hashable> {
    let title: String
    let symbol: String
    let identifier: String
    let choices: [Choice]
    let selected: Choice
    @Binding var choosing: Bool
    let animation: Animation?
    let name: (Choice) -> String
    let icon: (Choice) -> Image
    let select: (Choice) -> Void

    public init(_ title: String, symbol: String, identifier: String, choices: [Choice], selected: Choice,
                choosing: Binding<Bool>, animation: Animation?, name: @escaping (Choice) -> String,
                icon: @escaping (Choice) -> Image, select: @escaping (Choice) -> Void) {
        self.title = title
        self.symbol = symbol
        self.identifier = identifier
        self.choices = choices
        self.selected = selected
        _choosing = choosing
        self.animation = animation
        self.name = name
        self.icon = icon
        self.select = select
    }

    @MainActor public var button: some View { ChoiceButton(picker: self) }
}

public extension View {
    func welcomePickerCard<Choice>(_ picker: WelcomePicker<Choice>) -> some View {
        modifier(ChoiceExpansion(layer: .card, progress: picker.choosing ? 1 : 0))
            .animation(picker.animation, value: picker.choosing)
            .transformAnchorPreference(key: ChoiceAnchor.self, value: .bounds) { $0.card = $1 }
    }

    func welcomePickerMenu<Choice>(_ picker: WelcomePicker<Choice>) -> some View {
        allowsHitTesting(!picker.choosing)
            .accessibilityHidden(picker.choosing)
            .overlayPreferenceValue(ChoiceAnchor.self) { anchor in
                GeometryReader { space in
                    if let card = anchor.card {
                        ChoiceMenu(picker: picker, source: space[card], lineHeight: anchor.lineHeight, size: space.size)
                    }
                }
                .animation(picker.animation, value: picker.choosing)
            }
    }
}

private struct ChoiceMark: View {
    let image: Image

    var body: some View {
        let size: CGFloat = FirstPages.desktop ? 16 : 20
        image.resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The header lands on the selector. Keep the label's type and position
/// independent of the value that appears beside it.
private struct ChoiceLine: View, Animatable {
    let title: String
    let symbol: String
    var name: String?
    var icon: Image?
    var progress: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var disclosure: CGFloat { min(1, max(0, progress / ChoiceExpansion.handoff)) }

    var body: some View {
        let stacked = typeSize > .xLarge
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(title, systemImage: symbol)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if !stacked { value }
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.medium))
                    .rotationEffect(.degrees((direction == .rightToLeft ? -90 : 90) * disclosure))
            }
            .frame(minHeight: FirstPages.controlHeight)
            .background {
                if name != nil {
                    GeometryReader { line in
                        Color.clear.preference(key: ChoiceAnchor.self, value: .init(lineHeight: line.size.height))
                    }
                }
            }
            if stacked { value }
        }
        .font(.body)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var value: some View {
        if let name, let icon {
            HStack(spacing: 7) {
                ChoiceMark(image: icon)
                Text(name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            }
            .opacity(1 - disclosure)
        }
    }
}

private struct ChoiceButton<Choice: Hashable>: View {
    let picker: WelcomePicker<Choice>
    @AccessibilityFocusState private var spoken: Bool
    @FocusState private var focused: Bool

    var body: some View {
        Button { picker.choosing = true } label: {
            ChoiceLine(title: picker.title, symbol: picker.symbol, name: picker.name(picker.selected),
                       icon: picker.icon(picker.selected), progress: picker.choosing ? 1 : 0)
        }
        .buttonStyle(.plain)
        // The value is transparent while the menu folds back into place.
        // Keep it in the button's spoken name throughout that transition.
        .accessibilityLabel("\(picker.title), \(picker.name(picker.selected))")
        .accessibilityIdentifier(picker.identifier)
        .accessibilityFocused($spoken)
        .focused($focused)
        .onChange(of: picker.choosing) {
            if !picker.choosing { focused = true; spoken = true }
        }
    }
}

private struct ChoiceMenu<Choice: Hashable>: View {
    let picker: WelcomePicker<Choice>
    let source: CGRect
    let lineHeight: CGFloat
    let size: CGSize
    @ScaledMetric private var phoneRow: CGFloat = 44
    @AccessibilityFocusState private var spoken: Choice?
    @FocusState private var focused: Bool
    @State private var highlighted: Choice?

    private var rowHeight: CGFloat { FirstPages.desktop ? 32 : min(76, max(44, phoneRow)) }
    private var headerHeight: CGFloat {
        FirstPages.paperInset + lineHeight + FirstPages.controlSpacing
    }

    var body: some View {
        let frame = menuFrame
        ZStack {
            if picker.choosing {
                Color.clear.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { picker.choosing = false }
                    .accessibilityHidden(true)
            }
            // Keep the transition inside a stationary frame so that it
            // clips the rows to the expanding card, not the entire page.
            ZStack {
                if picker.choosing {
                    rows
                        .background(FirstPages.paper)
                        .transition(.choiceMenu(drop: source.minY - frame.minY, header: headerHeight))
                }
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
        }
    }

    // The child covers the full width. Only the foot of the parent peeks
    // out below it. Keep the heading in reach when the list needs to scroll.
    private var menuFrame: CGRect {
        let top: CGFloat = FirstPages.desktop ? 44 : 8
        let end = min(size.height - 8, max(source.maxY - 12, top + rowHeight * 3))
        let ideal = headerHeight + rowHeight * CGFloat(picker.choices.count) + 12
        let height = min(max(0, end - top), max(ideal, source.height - 12))
        return CGRect(x: source.minX, y: end - height, width: source.width, height: height)
    }

    private var rows: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                Button { picker.choosing = false } label: {
                    ChoiceLine(title: picker.title, symbol: picker.symbol, progress: 1)
                        .padding([.horizontal, .top], FirstPages.paperInset)
                        .padding(.bottom, FirstPages.controlSpacing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(picker.identifier + "-back")
                .accessibilityHint("Return to setup")
                Divider().padding(.horizontal, FirstPages.paperInset)
                ViewThatFits(in: .vertical) {
                    options.fixedSize(horizontal: false, vertical: true)
                    ScrollView { options }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .task {
                reader.scrollTo(picker.selected)
                await Task.yield()
                focused = true
                spoken = picker.selected
            }
            .onKeyPress(.downArrow) { move(1, reader); return .handled }
            .onKeyPress(.upArrow) { move(-1, reader); return .handled }
            .onKeyPress(.escape) { picker.choosing = false; return .handled }
            .onKeyPress(keys: [.return, .space]) { _ in
                pick(highlighted ?? spoken ?? picker.selected)
                return .handled
            }
        }
        .font(.body)
        .foregroundStyle(FirstPages.ink)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(picker.title)
        .accessibilityIdentifier(picker.identifier + "-menu")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { picker.choosing = false }
        .onDisappear { highlighted = nil }
    }

    private var options: some View {
        VStack(spacing: 0) {
            ForEach(picker.choices, id: \.self) { choice in
                row(choice).id(choice)
            }
        }
        .padding(.horizontal, FirstPages.desktop ? 6 : 8)
        .padding(.vertical, 5)
    }

    private func row(_ choice: Choice) -> some View {
        Button { pick(choice) } label: {
            HStack(spacing: 10) {
                ChoiceMark(image: picker.icon(choice))
                Text(picker.name(choice)).font(.body).lineLimit(FirstPages.desktop ? 1 : nil).truncationMode(.middle)
                Spacer(minLength: 0)
                if choice == picker.selected {
                    Image(systemName: "checkmark").font(.callout.weight(.semibold)).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .contentShape(Rectangle())
            .background(FirstPages.ink.opacity(highlighted == choice ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: FirstPages.paperRadius - 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { over in
            if over { highlighted = choice }
            else if highlighted == choice { highlighted = nil }
        }
        .accessibilityAddTraits(choice == picker.selected ? .isSelected : [])
        .accessibilityFocused($spoken, equals: choice)
    }

    private func move(_ step: Int, _ reader: ScrollViewProxy) {
        let list = picker.choices
        guard !list.isEmpty else { return }
        let index = list.firstIndex(of: highlighted ?? spoken ?? picker.selected) ?? 0
        let next = list[(index + step + list.count) % list.count]
        highlighted = next
        spoken = next
        reader.scrollTo(next)
    }

    private func pick(_ choice: Choice) {
        picker.choosing = false
        picker.select(choice)
    }
}

private extension AnyTransition {
    static func choiceMenu(drop: CGFloat, header: CGFloat) -> Self {
        let layer = ChoiceExpansion.Layer.menu(drop: drop, header: header)
        return .modifier(active: ChoiceExpansion(layer: layer, progress: 0),
                         identity: ChoiceExpansion(layer: layer, progress: 1))
    }
}

private struct ChoiceExpansion: ViewModifier, Animatable {
    enum Layer { case card, menu(drop: CGFloat, header: CGFloat) }
    static let handoff: CGFloat = 0.06
    let layer: Layer
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // Both cards come to rest before the value returns. Only the logo
        // and name fade in, so the label stays at full contrast throughout.
        let handoff = Self.handoff
        let travel = max(0, min(1, (progress - handoff) / (1 - handoff)))
        switch layer {
        case .card:
            content
                .brightness(-0.13 * travel)
                .scaleEffect(1 - 0.04 * travel, anchor: .bottom)
        case let .menu(drop, header):
            content
                .clipShape(Outline(header: header, progress: travel))
                .shadow(color: .black.opacity(0.22 * travel), radius: 14, y: 5)
                .offset(y: drop * (1 - travel))
                .opacity(travel > 0 ? 1 : 0)
        }
    }

    private struct Outline: Shape {
        let header: CGFloat
        let progress: CGFloat

        func path(in rect: CGRect) -> Path {
            var frame = rect
            frame.size.height = header + (rect.height - header) * progress
            return RoundedRectangle(cornerRadius: FirstPages.paperRadius, style: .continuous).path(in: frame)
        }
    }
}
