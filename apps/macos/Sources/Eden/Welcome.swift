import EdenCore
import SwiftUI

/// Lives in the browser's own window. The last step uncovers its real column.
struct WelcomePanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var sync = Sync.shared
    let step: Step
    let replay: Bool
    @State private var wasFolded = false

    enum Step { case intro, bring, side }

    @Namespace private var selection

    var body: some View {
        ZStack {
            if step == .side {
                sidebar
                    .padding(prefs.sidePosition == .left ? .leading : .trailing, prefs.columnWidth)
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture {})
                    .transition(.offset(x: 116))
            } else {
                // Keep the pager's position when going back from Import.
                // Recreating it shows the first landscape before Settings.
                GeometryReader { space in
                    FirstSteps(engine: $prefs.engine, custom: prefs.customEngine,
                               choosing: browser.choosing(in: .intro),
                               sync: Binding(get: { sync.on }, set: { on in
                                   if on { sync.turnOn() } else { sync.turnOff() }
                               }), replay: replay, known: sync.setupKnown, devices: sync.elsewhere,
                               checking: sync.on && Sync.possible && FirstRun.checking(sync.status),
                               animation: Motion.welcome, next: { browser.welcomeStep = .bring }, finish: finish)
                        .clipped()
                        .offset(x: step == .bring ? -space.size.width : 0)
                        .allowsHitTesting(step == .intro)
                        .accessibilityHidden(step != .intro)
                    if step == .bring {
                        ImportPanel(browser: browser, welcome: .init(back: { browser.welcomeStep = .intro }, next: {
                            browser.addStarterPins()
                            wasFolded = browser.folded
                            browser.folded = false
                            browser.welcomeStep = .side
                        }))
                        .transition(.move(edge: .trailing))
                    }
                }
                .clipped()
                .transition(.move(edge: .leading))
                .zIndex(1)
            }
        }
        .clipped()
        .welcomeViewport(motion: !Motion.reduced)
        .animation(Motion.welcome, value: step)
    }

    private var sidebar: some View {
        WelcomeLayout(.room) { compact in
            VStack(spacing: FirstPages.spacing(compact: compact)) {
                Text("Choose a side for your tabs").displayFont(30)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 2) {
                    ForEach(SidebarPosition.allCases) { side in
                        let selected = prefs.sidePosition == side
                        Button {
                            withAnimation(Motion.welcome) { prefs.sidePosition = side }
                        } label: {
                            Label(side.title, systemImage: side == .left ? "sidebar.left" : "sidebar.right")
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .foregroundStyle(selected ? Color.white : FirstPages.ink)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 8).fill(FirstPages.ink)
                                            .matchedGeometryEffect(id: "sidebar", in: selection)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4).frame(maxWidth: 244)
                .background(FirstPages.paper, in: RoundedRectangle(cornerRadius: 12))
                WelcomeButton(replay ? "Done" : "Open Eden") { finish(.finished) }
                    .accessibilityIdentifier("welcome-finish")
                    .padding(.bottom, FirstPages.secondarySpace)
            }
        }
    }

    private func finish(_ exit: FirstRun.Exit) {
        if step == .side { browser.folded = wasFolded }
        browser.welcoming = false
        guard !replay else { return }
        if case .skip = exit { browser.addStarterPins() }
        prefs.welcomed = true
        let hasPage = browser.active.map { !$0.isBlank } ?? false
        let guides = FirstRun.guides(exit, replay: replay, hasPage: hasPage)
        if guides != .none { browser.openFieldGuide(inFront: guides == .foreground) }
        switch exit {
        case .resume(let offer):
            if browser.launching { browser.dismiss() }
            browser.open(offer)
            Store.settings.set(true, forKey: FirstRun.guideOffer)
        case .newTab:
            Store.settings.set(true, forKey: FirstRun.guideOffer)
            browser.newTab()
        case .finished:
            Store.settings.set(!Links.isDefault, forKey: FirstRun.defaultOffer)
        case .skip:
            if !hasPage { browser.newTab() }
        }
    }
}

/// The first squares have icons before their sites have been visited.
/// Loading a page or contacting an icon service can wait for a click.
@MainActor
struct StarterPin {
    let title: String
    let home: String
    let letter: String
    let icon: NSImage?

    private init(_ title: String, _ home: String, _ letter: String, _ asset: String) {
        self.title = title
        self.home = home
        self.letter = letter
        icon = Bundle.main.url(forResource: asset, withExtension: "svg", subdirectory: "FirstPages")
            .flatMap { NSImage(contentsOf: $0) }
    }

    static let all = [
        StarterPin("Gmail", "https://mail.google.com/", "G", "gmail"),
        StarterPin("Google Calendar", "https://calendar.google.com/", "C", "google-calendar"),
        StarterPin("ChatGPT", "https://chatgpt.com/", "C", "openai")
    ]
}

extension Browser {
    /// The first two pages stay mounted behind Import. Only the visible
    /// page owns the menu, including when Escape comes through AppKit.
    func choosing(in step: WelcomePanel.Step) -> Binding<Bool> {
        Binding(get: { self.welcomePicker == step }, set: { open in
            if open, self.welcomeStep == step { self.welcomePicker = step }
            else if self.welcomePicker == step { self.welcomePicker = nil }
        })
    }

    /// Import may already have brought over a pinned inbox with a specific
    /// account. Keep that square, and leave bookmarks in their folders.
    func addStarterPins() {
        guard !prefs.welcomed, !Sync.shared.setupKnown, !Sync.shared.elsewhere.contains(where: \.hasTabs) else { return }
        let own = Pins.defs(spaceID)
        let squares = (own + Pins.shared(profileID)).filter { $0.listed != true }
        let new = StarterPin.all.compactMap { item -> PinDef? in
            guard let url = URL(string: item.home), !squares.contains(where: { Browser.samePin($0, url) }) else { return nil }
            return PinDef(id: UUID(), letter: item.letter, home: item.home, title: item.title)
        }
        guard !new.isEmpty else { return }
        Pins.set(spaceID, new + own, from: self)
        pinsChanged(in: spaceID)
    }

    func openFieldGuide(inFront: Bool = true) {
        guard let first = FieldGuide.column.url, let next = FieldGuide.field.url else { return }
        if inFront, launching { dismiss() }
        if inFront, active?.isBlank == true, active?.shy == false, typed.isEmpty {
            visit(first)
        } else {
            open(first, foreground: inFront, atEnd: !inFront, loose: true)
        }
        open(next, foreground: false, atEnd: !inFront, loose: true)
        writeSessionSoon()
    }
}

struct FirstTabOffers: View {
    let browser: Browser
    @AppStorage(FirstRun.guideOffer, store: Store.settings) private var guide = false
    @AppStorage(FirstRun.defaultOffer, store: Store.settings) private var makeDefault = false

    var body: some View {
        if guide {
            HStack {
                Button {
                    guide = false
                    browser.openFieldGuide()
                } label: {
                    Label("Eden Field Guide", systemImage: "book")
                }
                Spacer()
                Button("Dismiss", systemImage: "xmark") { guide = false }.labelStyle(.iconOnly)
            }
            .buttonStyle(.plain).padding(14)
        } else if makeDefault, browser.tabs.contains(where: { !$0.shy && Continuity.page($0.restAddress) != nil }),
                  !Links.isDefault {
            ViewThatFits {
                HStack { Text("Open links in Eden"); Spacer(); actions }
                actions
            }.padding(12)
        }
    }

    @ViewBuilder private var actions: some View {
        Pill("Not now") { makeDefault = false }
        Pill("Make default", filled: true) {
            makeDefault = false
            Links.becomeDefault { worked in
                if !worked { browser.announce("macOS didn’t change the default browser", look: .problem) }
            }
        }
    }
}
