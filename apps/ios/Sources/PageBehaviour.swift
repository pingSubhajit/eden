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

/// Counts how long Eden has been left alone, and locks once that is long
/// enough: the nearest there is to being told somebody has gone
/// (Browser.locksWhenIdle).
@MainActor
final class IdleLock {
    /// Long enough to read what is on screen without touching it.
    static let patience: Duration = .seconds(120)

    private let patience: Duration
    private let lock: () -> Void
    private(set) var used = ContinuousClock.now
    private var waiting: Task<Void, Never>?

    init(patience: Duration = IdleLock.patience, lock: @escaping () -> Void) {
        self.patience = patience
        self.lock = lock
    }

    /// A touch, a key, a scroll, or something playing aloud.
    func use() { used = .now }

    /// Counts from now while `on`.
    func watch(_ on: Bool) {
        guard on != (waiting != nil) else { return }
        waiting?.cancel()
        waiting = nil
        guard on else { return }
        use()
        waiting = Task { [weak self] in
            // Slept up to the moment it would lock, and again if Eden was
            // used meanwhile, so a touch only has to note the time.
            while let left = self?.left, !Task.isCancelled {
                if left > .zero {
                    try? await Task.sleep(for: left)
                } else {
                    self?.waiting = nil
                    self?.lock()
                    return
                }
            }
        }
    }

    private var left: Duration { patience - used.duration(to: .now) }
}

/// Tells the idle lock of everything done in Eden's window, sheets and
/// pages included.
struct IdleWatch: UIViewRepresentable {
    let idle: IdleLock

    func makeUIView(context: Context) -> Probe { Probe(idle: idle) }

    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        private let idle: IdleLock
        private let watcher: Watcher

        init(idle: IdleLock) {
            self.idle = idle
            watcher = Watcher { [weak idle] in idle?.use() }
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            // The keyboard is a window of the system's, so its touches never
            // reach the watcher. A page tells of its own keys (UseRelay).
            for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(typed), name: name, object: nil)
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        @objc private func typed() { idle.use() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            window?.addGestureRecognizer(watcher)
        }
    }

    /// On the window, it is asked about every touch and scroll in it first.
    /// It notes that there was one and takes none. A pan, as only those are
    /// asked about a trackpad's scrolls.
    private final class Watcher: UIPanGestureRecognizer {
        private let used: () -> Void

        init(used: @escaping () -> Void) {
            self.used = used
            super.init(target: nil, action: nil)
            allowedScrollTypesMask = .all
        }

        override func shouldReceive(_ event: UIEvent) -> Bool {
            used()
            return false
        }
    }
}

/// What only a page knows of somebody being there: a key pressed in it, on
/// screen or off, and something playing aloud, as they may be watching. Said
/// once a second at most while it goes on, and never which key.
///
/// A page left alone says neither. It can put words in a field of its own,
/// so keys count and what they write doesn't. Many have a video turning over
/// for nobody, so one that is muted or has no soundtrack doesn't either.
final class UseRelay: NSObject, WKScriptMessageHandler {
    static let name = "edenUse"
    weak var browser: Browser?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        browser?.idle.use()
    }

    static let script = """
    (() => {
      let said = 0;
      const tell = event => {
        if (!event.isTrusted || Date.now() - said < 1000) return;
        said = Date.now();
        window.webkit.messageHandlers.edenUse.postMessage(null);
      };
      const heard = ({ target: m }) => !m.paused && !m.muted && m.volume > 0 && m.audioTracks?.length > 0;
      addEventListener('keydown', tell, { capture: true, passive: true });
      // Sent a few times a second by whatever is playing.
      addEventListener('timeupdate', event => { if (heard(event)) tell(event); }, { capture: true, passive: true });
    })();
    """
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
