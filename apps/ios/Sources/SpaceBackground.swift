import EdenCore
import SwiftUI

/// Keep the appearance and background local to the form until Save.
struct SpaceBackground: View {
    @Binding var space: Space
    @Binding var theme: PhonePreferences.Theme
    let wide: Bool
    var sidebar = false

    var body: some View {
        SpaceThemePicker(space: $space, scheme: Binding(get: { theme.scheme }, set: { value in
            theme = value == .light ? .light : value == .dark ? .dark : .system
        }), wide: wide, sidebar: sidebar, tick: { Feel.tick.play() }) {
            if !sidebar {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.primary.opacity(0.035))
                    .strokeBorder(.primary.opacity(0.09), lineWidth: 0.5)
            }
        }
    }
}
