import EdenCore
import SwiftUI

struct Welcome: View {
    let browser: Browser
    var replay = false
    let finish: () -> Void
    @State private var choosing = false

    var body: some View {
        @Bindable var settings = browser.settings
        let cloud = browser.sync
        FirstSteps(engine: $settings.engine, custom: settings.customEngine, choosing: $choosing,
                   sync: Binding(get: { settings.syncs }, set: { on in
                       if on { cloud?.turnOn() } else { cloud?.turnOff() }
                   }), replay: replay, known: cloud?.setupKnown == true,
                   devices: browser.elsewhere,
                   checking: settings.syncs && Syncing.possible && FirstRun.checking(cloud?.status ?? .idle),
                   animation: Motion.reduced ? nil : Motion.flight) { exit in
            finish()
            guard !replay else { return }
            browser.changed?()
            let hasPage = browser.active?.url != nil
            let guides = FirstRun.guides(exit, replay: replay, hasPage: hasPage)
            if guides != .none { browser.openFieldGuide(inFront: guides == .foreground) }
            switch exit {
            case .resume(let offer):
                browser.open(offer, in: browser.draft)
                Store.settings.set(true, forKey: FirstRun.guideOffer)
            case .newTab:
                browser.newTab()
                Store.settings.set(true, forKey: FirstRun.guideOffer)
            case .finished, .skip: break
            }
        }
        .interactiveDismissDisabled()
    }
}

extension Browser {
    func openFieldGuide(inFront: Bool = true) {
        guard let first = FieldGuide.train.url, let next = FieldGuide.devices.url else { return }
        let train = backgroundTab(url: first, title: FieldGuide.train.title, in: spaceID)
        backgroundTab(url: next, title: FieldGuide.devices.title, in: spaceID)
        if inFront { select(train) }
    }
}

/// A later device gets a link on New Tab, so continuing a page stays one tap.
struct FirstTabOffers: View {
    let browser: Browser
    @AppStorage(FirstRun.guideOffer, store: Store.settings) private var guide = false

    var body: some View {
        if guide {
            HStack {
                Button {
                    guide = false
                    browser.openFieldGuide()
                } label: {
                    Label("Eden Field Guide", systemImage: "book")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                Spacer()
                Button { guide = false } label: {
                    Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Both places on iPad share the same action and dismissal.
struct DefaultAppsCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let url = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) {
            DefaultBrowserCard { openURL(url) }
        }
    }
}
