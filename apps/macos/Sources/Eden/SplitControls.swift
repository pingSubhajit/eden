import EdenCore
import SwiftUI

/// The capsule itself, over the top of one page of a split.
struct SplitPaneControls: View {
    @ObservedObject var browser: Browser
    let tab: Tab
    /// Where the page stands in the sidebar's reading order.
    let index: Int
    let count: Int

    private func arrow(_ step: Int) -> TabSplit.Edge {
        browser.split(for: tab)?.edge(from: index, by: step) ?? (step < 0 ? .left : .right)
    }

    private func move(_ step: Int) -> some View {
        let side = arrow(step)
        let direction = side == .top ? "up" : side == .bottom ? "down" : side.rawValue
        let enabled = (0..<count).contains(index + step)
        return Door(icon: "chevron.\(direction)", help: "Move \(direction.capitalized)") {
            browser.moveInSplit(tab, by: step)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    var body: some View {
        HStack(spacing: 2) {
            move(-1)
            move(1)
            // Remove from Split View in the tab's menu; of a pair, the same
            // as Separate Split Tabs.
            Door(icon: "rectangle.portrait.and.arrow.right", help: "Remove from Split View") { browser.leaveSplit(tab) }
            // As the row's cross: a grouped page is put away rather than closed.
            Door(icon: "xmark", help: "Close Tab") { browser.closeTab(tab) }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule(style: .continuous).fill(.regularMaterial))
        .overlay(Capsule(style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}
