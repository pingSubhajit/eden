import SwiftUI

/// A tab's title: always the page's own, on the tab you're on as on any
/// other. Where the page on the tab you're on warns (AtRest.warning), a
/// small glyph comes before the title and says why in its tooltip: an open
/// lock for plain http, a triangle for a name shown as the punycode it is.
/// The title itself never gives way to it.
struct TabTitle: View {
    let label: String
    /// What the page warns of, on the tab you're on; nil on every other.
    let warning: AtRest?
    let size: CGFloat
    let colour: Color
    var memory: String? = nil
    var pullRequestStatus: PullRequestStatus? = nil
    var badgeClearance: CGFloat = 0

    var body: some View {
        if let pullRequestStatus {
            // Measure the space left by the row's other controls. A long
            // title can fade, but keep a memory reading whole before adding
            // the mark. Without room, the title gets the full width back.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.rowSpacing) {
                    line.frame(idealWidth: memory == nil ? Metrics.tabTitleRoom : nil, alignment: .leading)
                    PullRequestSign(state: pullRequestStatus)
                }
                .padding(.trailing, badgeClearance)
                line
            }
        } else {
            line
        }
    }

    private var line: some View {
        HStack(spacing: 4) {
            if let warning {
                Image(systemName: warning.kind == .notSecure ? "lock.open" : "exclamationmark.triangle")
                    .font(.system(size: size - 2, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .help(Self.note(warning))
                    .accessibilityLabel(Self.note(warning))
            }
            Text(memory ?? label)
                .font(.system(size: size))
                .lineLimit(1)
                .foregroundStyle(colour)
                .fadesOut(memory ?? label)
        }
    }

    /// What the glyph means, as its tooltip says it.
    private static func note(_ warning: AtRest) -> String {
        warning.kind == .notSecure
            ? "Not secure"
            : "Shown as \(warning.lead + warning.name): its name could pass for another site's"
    }
}
