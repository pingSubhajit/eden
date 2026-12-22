import EdenCore
import SwiftUI
import UIKit

/// Home Screen actions arrive either with the new scene or in the one
/// already running. Keep the request until the browser can take it.
enum HomeAction: String, CaseIterable {
    case newTab, newPrivateTab, search

    var item: UIApplicationShortcutItem {
        let title: String
        let icon: String
        switch self {
        case .newTab: (title, icon) = ("New Tab", "plus")
        case .newPrivateTab: (title, icon) = ("New Private Tab", "eye.slash")
        case .search: (title, icon) = ("Search", "magnifyingglass")
        }
        return UIApplicationShortcutItem(type: rawValue, localizedTitle: title, localizedSubtitle: nil,
                                         icon: UIApplicationShortcutIcon(systemImageName: icon), userInfo: nil)
    }
}

final class BrowserScene: NSObject, UIWindowSceneDelegate {
    private var privacyScreen: UIView?

    // iOS can take the app-switcher snapshot before SwiftUI has replaced
    // the page. Cover the whole window, including any presented sheet.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let window = (scene as? UIWindowScene)?.keyWindow, let browser = AppDelegate.browser,
              browser.settings.phone.lockPrivate || browser.settings.phone.closePrivate,
              browser.active?.isPrivate == true || !browser.privateTabs.isEmpty else { return }
        privacyScreen?.removeFromSuperview()
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = UIColor(Palette.ground)
        window.addSubview(cover)
        privacyScreen = cover
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        privacyScreen?.removeFromSuperview()
        privacyScreen = nil
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let action = HomeAction(rawValue: shortcutItem.type), let browser = AppDelegate.browser else {
            completionHandler(false)
            return
        }
        browser.homeAction = action
        completionHandler(true)
    }
}

extension Browser {
    /// Explicit Home Screen choices have fixed meanings. The keyboard
    /// resolves New Tab against the room before asking for either one.
    func openLocation(_ action: HomeAction, privateRoom: Bool) {
        switch action {
        case .newTab: newTab()
        case .newPrivateTab: newTab(private: true)
        case .search:
            if active?.isPrivate != privateRoom { newTab(private: privateRoom) }
        }
    }

    func reopenLast(privateRoom: Bool = false) {
        if let action = toasts.current?.action, action.identifier == "reopen-tab" {
            // A deck swipe restores the card without selecting it. Select
            // that new card before the keyboard takes us out of the deck.
            let existing = Set(tabs.map(\.id))
            toasts.dismiss()
            action.perform()
            if let restored = tabs.last(where: { !existing.contains($0.id) }) { select(restored) }
            return
        }
        guard !privateRoom, active?.isPrivate != true else { return }
        reopenClosedTab()
    }

    /// Follow the sidebar, counting a folder's tabs where it stands.
    private func shortcutTabs(privateRoom: Bool?) -> [Tab] {
        if privateRoom ?? (active?.isPrivate == true) { return privateTabs }
        return columnTabs(in: spaceID)
    }

    func selectNumber(_ number: Int, privateRoom: Bool? = nil) {
        let row = shortcutTabs(privateRoom: privateRoom)
        let index = number == 9 ? row.count - 1 : number - 1
        if row.indices.contains(index) { select(row[index]) }
    }

    func nextTab(privateRoom: Bool? = nil) { stepTab(1, privateRoom: privateRoom) }

    /// The next tab along, or the one before, round from either end.
    func stepTab(_ step: Int, privateRoom: Bool? = nil) {
        let row = shortcutTabs(privateRoom: privateRoom)
        guard !row.isEmpty else { return }
        let index = row.firstIndex(where: { $0.id == activeID }) ?? (step > 0 ? -1 : row.count)
        select(row[(index + step + row.count) % row.count])
    }
}

/// Named buttons give the system both a shortcut and its discoverability
/// title. They occupy no space in the touch interface.
struct BrowserKeys: ViewModifier {
    let browser: Browser
    let typing: Typing
    var deckPrivate: Bool? = nil
    /// Puts the iPad's column away, or back.
    var toggleColumn: (() -> Void)? = nil
    let prepare: () -> Void

    private var privateRoom: Bool { deckPrivate ?? (browser.active?.isPrivate == true) }

    /// The tab a shortcut is for. Each one asks as its key is pressed: the
    /// system can run the shortcut as it was set up for the tab before, for
    /// a moment after another comes to the front.
    private var front: Tab? {
        guard let tab = browser.active, tab.isPrivate == privateRoom else { return nil }
        return tab
    }

    private func take(_ action: HomeAction) {
        let room = privateRoom
        prepare()
        typing.cancel()
        browser.openLocation(action, privateRoom: room)
        typing.start(over: browser.active)
    }

    private func step(_ step: Int) {
        typing.cancel()
        browser.stepTab(step, privateRoom: privateRoom)
        prepare()
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: browser.homeAction, initial: true) { _, action in
                guard let action else { return }
                browser.homeAction = nil
                take(action)
            }
            .background {
                if browser.peek == nil && browser.picking == nil {
                    VStack {
                        Button("New Tab") { take(privateRoom ? .newPrivateTab : .newTab) }.keyboardShortcut("t")
                        Button("New Private Tab") { take(.newPrivateTab) }.keyboardShortcut("n", modifiers: [.command, .shift])
                        Button("Close Tab") {
                            guard browser.active?.isPrivate == privateRoom else { return }
                            prepare()
                            typing.cancel()
                            if let tab = browser.active { browser.closeWithUndo(tab) }
                        }.keyboardShortcut("w")
                        Button("Reopen Closed Tab") {
                            typing.cancel()
                            browser.reopenLast(privateRoom: privateRoom)
                            prepare()
                        }.keyboardShortcut("t", modifiers: [.command, .shift])
                        Button("Open Location") { take(.search) }.keyboardShortcut("l")
                        if let tab = front {
                            Button("Reload") { front?.reload() }.keyboardShortcut("r")
                            Button("Back") { front?.goBack() }.keyboardShortcut("[")
                            Button("Forward") { front?.goForward() }.keyboardShortcut("]")
                            Button("Find on Page") {
                                guard let tab = front else { return }
                                prepare()
                                typing.cancel()
                                tab.find()
                            }.keyboardShortcut("f")
                            Button(tab.pin == nil ? "Pin Tab" : "Unpin Tab") {
                                guard let tab = front else { return }
                                if tab.pin != nil { browser.unpin(tab) } else if browser.canPin(tab) { browser.pin(tab) }
                            }
                            .keyboardShortcut("d")
                            .disabled(tab.pin == nil && !browser.canPin(tab))
                        }
                        Button("Next Tab") { step(1) }.keyboardShortcut(.tab, modifiers: .control)
                        Button("Previous Tab") { step(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
                        Button("Next Tab") { step(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
                        Button("Previous Tab") { step(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
                        if let toggleColumn {
                            Button("Show or Hide Sidebar", action: toggleColumn).keyboardShortcut("s")
                        }
                        if browser.settings.usesSpaces {
                            ForEach(Array(browser.spaces.prefix(9).enumerated()), id: \.element.id) { index, space in
                                Button(space.name) {
                                    typing.cancel()
                                    browser.enter(space.id)
                                    prepare()
                                }.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control)
                            }
                        }
                        ForEach(1...9, id: \.self) { number in
                            Button(number == 9 ? "Last Tab" : "Tab \(number)") {
                                typing.cancel()
                                browser.selectNumber(number, privateRoom: privateRoom)
                                prepare()
                            }.keyboardShortcut(KeyEquivalent(Character(String(number))))
                        }
                    }
                    .frame(width: 0, height: 0)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}
