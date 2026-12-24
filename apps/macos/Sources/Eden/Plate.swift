import EdenCore
import SwiftUI

// The pieces every panel is made of, so that Settings, History, Downloads
// and Passwords read as one kind of thing: the same plate, the
// same title with the cross beside it, the same hairline cards with a rule
// between lines, the same field for searching. Built once here; each panel
// only says what goes in it.

/// The plate: a rounded card with a title, a cross, whatever the panel is
/// about, and — when there is one — a foot below a hairline.
struct Plate<Content: View, Foot: View>: View {
    let title: String
    var width: CGFloat = 560
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewBuilder let foot: () -> Foot

    init(
        _ title: String,
        width: CGFloat = 560,
        close: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder foot: @escaping () -> Foot
    ) {
        self.title = title
        self.width = width
        self.close = close
        self.content = content
        self.foot = foot
    }

    @Environment(\.asTab) private var asTab

    var body: some View {
        if asTab { page } else { card }
    }

    /// In a tab of its own (see InternalPages.swift): the same title and
    /// content, as wide as the card was, down the middle of the page. No
    /// card, no shadow, no cross — the tab is what closes.
    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .displayFont(30)
                .foregroundStyle(Palette.ink)
                .padding(.top, 44)
                .padding(.bottom, 20)

            content()

            if Foot.self != EmptyView.self {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                    .padding(.top, 18)
                foot()
                    .padding(.vertical, 14)
            }
            Color.clear.frame(height: 12)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: width, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Door(icon: "xmark", help: "Done   esc", act: close)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 14)

            content()
                .padding(.horizontal, 22)

            if Foot.self != EmptyView.self {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                    .padding(.top, 18)
                foot()
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
            } else {
                Color.clear.frame(height: 20)
            }
        }
        .frame(width: width, alignment: .leading)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 34, y: 12)
    }
}

extension Plate where Foot == EmptyView {
    init(
        _ title: String,
        width: CGFloat = 560,
        close: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(title, width: width, close: close, content: content, foot: { EmptyView() })
    }
}

/// A group of lines in one hairline box.
struct Card<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(Palette.ground)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

/// The hairline between two lines of a card, inset like the text unless
/// the card says otherwise (see EnvironmentValues.ruleInset).
struct Rule: View {
    var inset: CGFloat? = nil
    @Environment(\.ruleInset) private var standard
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, inset ?? standard)
    }
}

private struct RuleInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 14
}

extension EnvironmentValues {
    /// Where a Rule without an inset of its own starts. Settings sets 0, so
    /// every hairline in its cards runs from edge to edge, those drawn by
    /// the lists it borrows from other panels too. A list drawn further in
    /// sets minus its own indent, so its hairlines still reach the edge.
    var ruleInset: CGFloat {
        get { self[RuleInsetKey.self] }
        set { self[RuleInsetKey.self] = newValue }
    }
}

private struct SettingNameKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    /// What the row says it sets, so its control can say it to VoiceOver
    /// too: on screen the words beside the control are enough.
    var settingName: String {
        get { self[SettingNameKey.self] }
        set { self[SettingNameKey.self] = newValue }
    }
}

/// One thing to set or do: what it is on the left, the control on the right.
struct Line<Control: View>: View {
    let title: String
    let detail: String?
    /// For a control that takes room, in a page that can be narrow: it goes
    /// under the words where there isn't enough for both.
    let stacks: Bool
    @ViewBuilder let control: () -> Control

    init(_ title: String, _ detail: String? = nil, stacks: Bool = false, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.stacks = stacks
        self.control = control
    }

    var body: some View {
        Group {
            if stacks {
                WordsAndControl(gap: 40) {
                    words
                    control()
                }
            } else {
                HStack(alignment: .center, spacing: 16) {
                    words
                    Spacer(minLength: 8)
                    control()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .environment(\.settingName, title)
        .keptRow()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
            if let detail {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Words on the left with their control on the right, or the control under
/// them where there isn't room for both. The control is one view that moves,
/// not a copy in each arrangement: a field being typed in, a shortcut being
/// recorded or an open sheet would be lost with the copy it belonged to.
/// It takes one view for each: several buttons need a stack of their own.
struct WordsAndControl: Layout {
    /// The least there is between the two when they are side by side.
    let gap: CGFloat
    /// True for a control that always goes under the words.
    var under = false

    /// What the words need to stay readable beside a control.
    private static let words: CGFloat = 110
    private static let spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let plan = arrange(proposal.width, subviews)
        guard let control = plan.control else { return CGSize(width: plan.width, height: plan.words.height) }
        return CGSize(width: plan.width, height: plan.beside
            ? max(plan.words.height, control.height)
            : plan.words.height + Self.spacing + control.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = arrange(bounds.width, subviews)
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: plan.beside ? bounds.midY : bounds.minY),
            anchor: plan.beside ? .leading : .topLeading,
            proposal: ProposedViewSize(width: plan.wordsWidth, height: nil))
        guard plan.control != nil else { return }
        subviews[1].place(
            at: plan.beside
                ? CGPoint(x: bounds.maxX, y: bounds.midY)
                : CGPoint(x: bounds.minX, y: bounds.minY + plan.words.height + Self.spacing),
            anchor: plan.beside ? .trailing : .topLeading,
            proposal: ProposedViewSize(width: plan.beside ? nil : bounds.width, height: nil))
    }

    /// Whatever is centred on the row, such as its icon, is centred on the
    /// words, also when the control is under them.
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard guide == .center else { return nil }
        let plan = arrange(bounds.width, subviews)
        return plan.beside ? nil : plan.words.height / 2
    }

    private struct Plan {
        var width: CGFloat
        var beside: Bool
        var wordsWidth: CGFloat
        var words: CGSize
        /// Nil for a row with nothing to set.
        var control: CGSize?
    }

    private func arrange(_ proposed: CGFloat?, _ subviews: Subviews) -> Plan {
        // Asked for no width in particular, a control has the one it wants.
        let wanted = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : nil
        let least = Self.words + (wanted.map { gap + $0.width } ?? 0)
        let width = proposed ?? least
        let beside = !under && width >= least
        let wordsWidth = beside ? width - (wanted.map { gap + $0.width } ?? 0) : width
        return Plan(
            width: width, beside: beside, wordsWidth: wordsWidth,
            words: subviews.first?.sizeThatFits(ProposedViewSize(width: wordsWidth, height: nil)) ?? .zero,
            control: beside || wanted == nil ? wanted : subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)))
    }
}

/// A view at the width it wants, or at the width there is where that is less.
struct NoWiderThanItWants: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { $0.sizeThatFits(room(proposal.width, $0)) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        view.place(at: bounds.origin, proposal: room(proposal.width, view))
    }

    private func room(_ width: CGFloat?, _ view: LayoutSubview) -> ProposedViewSize {
        guard let width, width < view.sizeThatFits(.unspecified).width else { return .unspecified }
        return ProposedViewSize(width: width, height: nil)
    }
}

/// A small heading over a card, for when a panel has more than one.
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Palette.muted)
            .padding(.leading, 2)
    }
}

/// The field for narrowing a list. The wash, the glass, the caret.
struct Hunt: View {
    @Binding var text: String
    var prompt = "Search"
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt).foregroundStyle(Palette.muted.opacity(0.7))
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Palette.ink)
                    .focused(focus)
                    .accessibilityLabel(prompt)
            }
            .font(.system(size: 13))
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.faint)
                }
                .reach(7)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// What a panel says when its list is empty.
struct Nothing: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 18)
    }
}

/// A small text action inside a row — Show, Copy, Remove.
struct Quick: View {
    let title: String
    var tint: Color = Palette.ink
    let act: () -> Void

    init(_ title: String, tint: Color = Palette.ink, act: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.act = act
    }

    var body: some View {
        Button(action: act) {
            // On one line, whatever room is left: in the narrow downloads
            // card, Resume, Retry and Remove broke in the middle of a word.
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(tint)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Palette.wash, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
