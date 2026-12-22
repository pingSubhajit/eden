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

/// What this device unlocks with, for the setting to name: the lock itself
/// asks the system, which picks (PrivateLock).
enum Unlocking {
    case face, touch, passcode

    init(_ biometry: LABiometryType) {
        switch biometry {
        case .faceID: self = .face
        case .touchID: self = .touch
        default: self = .passcode
        }
    }

    static let here: Self = {
        let context = LAContext()
        // It knows which only once asked. The answer doesn't matter: a face
        // or finger not set up yet is still what the device has.
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return Self(context.biometryType)
    }()

    var name: String {
        switch self {
        case .face: "Face ID"
        case .touch: "Touch ID"
        case .passcode: "passcode"
        }
    }

    /// The ways past the lock when that isn't to hand.
    var otherwise: String {
        self == .passcode ? "close all private tabs" : "use your passcode or close all private tabs"
    }

    var symbol: String {
        switch self {
        case .face: "faceid"
        case .touch: "touchid"
        case .passcode: "lock"
        }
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
