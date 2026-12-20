import SwiftUI
import WebKit

/// One row above each page in Split View. The sidebar keeps its own controls
/// for the page in front, even when these rows are on.
struct PaneToolbar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let corner: CGFloat

    static let height: CGFloat = 40
    static let lineHeight: CGFloat = 28
    static let topInset = (height - lineHeight) / 2

    var body: some View {
        HStack(spacing: 6) {
            Helm(browser: browser, tab: tab)
            address
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .frame(height: Self.lineHeight)
                .background(Palette.hover, in: RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
            Door(icon: "xmark", help: "Close Tab") { browser.paneAction(.close, on: tab) }
                .accessibilityLabel("Close Tab")
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                .fill(Palette.ground)
                // The stage draws the focus outline around the whole card.
                .padding([.horizontal, .top], FocusCue.width)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
                .padding(.horizontal, FocusCue.width)
        }
        .environment(\.greys, .white)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.label.isEmpty ? "New Tab" : tab.label)
    }

    @ViewBuilder private var address: some View {
        if browser.editingPaneAddress(tab) {
            HStack(spacing: 4) {
                if let site = browser.siteChip {
                    SiteIcon(site: site, size: 14)
                        .accessibilityLabel("Searching \(site.name)")
                }
                AddressField(browser: browser, tab: tab.id, compact: true)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: 18)
            }
            .padding(.horizontal, 10)
        } else {
            let text = tab.shownAddress
            Button {
                browser.paneAction(.edit, on: tab)
            } label: {
                Text(verbatim: text.isEmpty ? "Enter a web address" : text)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit Address")
            .accessibilityValue(text)
        }
    }
}

extension Browser {
    var paneToolbarsShown: Bool { prefs.paneToolbars && activeSplit != nil }

    /// Only one field owns the window's draft. ⌘T and a click in the
    /// sidebar still use their own panels.
    func editingPaneAddress(_ tab: Tab) -> Bool {
        paneToolbarsShown && active === tab && fieldShowing && !launching && barField == nil
    }

    enum PaneAction {
        case edit, back, forward, reload, reloadFromOrigin, stop, close
        case history(WKBackForwardListItem)
    }

    /// A held button's menu can outlive the split. Never follow its tab to
    /// another window, nor let a selection in the sidebar widen a reload.
    func paneAction(_ action: PaneAction, on tab: Tab) {
        guard prefs.paneToolbars, let split = activeSplit, split.contains(tab.id),
              tabs.contains(where: { $0 === tab }), active?.shy == tab.shy else { return }
        func navigate(_ go: () -> Void) {
            focusPane(tab)
            if editing { editing = false; typed = "" }
            go()
        }

        switch action {
        case .close:
            close(tab)
        case .edit:
            focusPane(tab)
            if editingPaneAddress(tab) { askFocus() } else { edit() }
        case .back:
            if tab.canGoBack { navigate { tab.back() } }
        case .forward:
            if tab.canGoForward { navigate { tab.forward() } }
        case .reload:
            if tab.isWeb { navigate { tab.reload() } }
        case .reloadFromOrigin:
            if tab.isWeb { navigate { tab.reload(fromOrigin: true) } }
        case .stop:
            if tab.isWeb && tab.loading { navigate { tab.stop() } }
        case .history(let item):
            guard let list = tab.built?.backForwardList,
                  list.backList.contains(item) || list.forwardList.contains(item) else { return }
            navigate { tab.go(to: item) }
        }
    }
}
