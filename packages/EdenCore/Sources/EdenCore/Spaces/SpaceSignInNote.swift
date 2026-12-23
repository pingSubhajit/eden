import SwiftUI

/// Both explanations take part in layout so the switch stays put when
/// one wraps to another line, even in a narrow sidebar or at large text sizes.
public struct SpaceSignInNote: View {
    private let shared: Bool

    public init(shared: Bool) {
        self.shared = shared
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            explanation(true).opacity(shared ? 1 : 0).accessibilityHidden(!shared)
            explanation(false).opacity(shared ? 0 : 1).accessibilityHidden(shared)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func explanation(_ sharing: Bool) -> Text {
        #if os(macOS)
        Text(sharing ? "Uses this profile’s cookies and sign-ins." : "Starts signed out and keeps its own cookies.")
        #else
        Text(sharing
             ? "This space will use the profile’s cookies and sign-ins. You can’t change this later."
             : "This space will start signed out and keep its own cookies. You can’t change this later.")
        #endif
    }
}
