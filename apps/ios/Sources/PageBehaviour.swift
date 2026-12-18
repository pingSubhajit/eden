import LocalAuthentication
import SwiftUI
import WebKit

/// WebKit continues to own both edges. This recognizer is only for
/// single-finger horizontal swipes that started inside the page.
final class PageSwipe: UISwipeGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var tab: Tab?

    static func install(on view: WKWebView, tab: Tab) {
        for direction: Direction in [.right, .left] {
            let swipe = PageSwipe(target: nil, action: nil)
            swipe.tab = tab
            swipe.direction = direction
            swipe.delegate = swipe
            swipe.cancelsTouchesInView = false
            swipe.addTarget(swipe, action: #selector(move))
            view.addGestureRecognizer(swipe)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let tab, let browser = tab.browser, browser.active === tab,
              browser.settings.phone.swipeAnywhere, browser.picking == nil,
              let view = view as? WKWebView, view.scrollView.zoomScale <= view.scrollView.minimumZoomScale,
              view.scrollView.contentSize.width <= view.bounds.width + 1 else { return false }
        let x = touch.location(in: view).x
        return x > 40 && x < view.bounds.width - 40
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func move() {
        guard let tab, tab.browser?.active === tab, state == .ended else { return }
        if direction == .right { tab.goBack() } else { tab.goForward() }
    }
}

/// Replaces the browser, including any presented sheet and key commands,
/// while private pages are locked. Cancellation always leaves it locked.
struct PrivateLock: View {
    let browser: Browser
    @Environment(\.scenePhase) private var phase
    @State private var pending = false
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.largeTitle)
            Text("Private tabs locked").displayFont(27)
            if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
            Button("Unlock") {
                pending = true
                Task {
                    defer { pending = false }
                    do {
                        let ok = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                                                                     localizedReason: "Unlock your private tabs")
                        if ok && phase != .background { browser.privateLocked = false }
                    } catch {
                        failure = error.localizedDescription
                    }
                }
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.ink)
            .disabled(pending)
            Button("Close All Private Tabs", role: .destructive) {
                browser.closeAll(private: true)
                browser.privateLocked = false
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ground.ignoresSafeArea())
    }
}
