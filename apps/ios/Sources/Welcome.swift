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
            case .finished:
                Store.settings.set(true, forKey: FirstRun.defaultOffer)
            case .skip: break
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
    @AppStorage(FirstRun.defaultOffer, store: Store.settings) private var makeDefault = false
    @Environment(\.openURL) private var openURL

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
            .buttonStyle(.plain).frame(minHeight: 44)
        } else if makeDefault, browser.ordinaryTabs.contains(where: { Continuity.page($0.url) != nil }),
                  let url = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Open links in Eden").font(.headline)
                Text("Choose Eden in Default Apps to open links from other apps here.").font(.callout)
                HStack(spacing: 20) {
                    Button("Open Default Apps") {
                        makeDefault = false
                        openURL(url)
                    }.buttonStyle(.borderedProminent)
                    Button("Not now") { makeDefault = false }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}
