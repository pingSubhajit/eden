import SwiftUI

public extension View {
    /// Has a small button, a bare symbol or word, take a press `by` points
    /// past its edges, looking as it did and where it was. In place of a
    /// button style, on the button. `across` is for its sides, where what is
    /// beside it is nearer than that.
    func reach(_ by: CGFloat, across: CGFloat? = nil) -> some View {
        // A button takes no press outside its own frame, whatever shape its
        // label claims: so it is made that big, and laid out as if it weren't.
        let across = across ?? by
        return buttonStyle(ReachStyle(by: by, across: across))
            .padding(.vertical, -by)
            .padding(.horizontal, -across)
    }
}

private struct ReachStyle: ButtonStyle {
    let by: CGFloat
    let across: CGFloat
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, by)
            .padding(.horizontal, across)
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}
