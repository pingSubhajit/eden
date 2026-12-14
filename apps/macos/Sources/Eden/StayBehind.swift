import AppKit

/// The browser's windows left behind the app a small window was opened
/// over, and that app given the front back once the small window closes.
///
/// Brought forward for a link, the small window came with every browser
/// window over the app you were in: macOS brings an app's main window with
/// its key one, the app sending the link may make Eden the app in front
/// before the small window exists, and when Eden isn't let in front, the
/// second ask (Links.comeForward) brings every window. So once Eden is in
/// front, each browser window that was behind the app you were in goes back
/// under that app's front window, in the order it had; the small window,
/// alone, stays over it. The app is noted too, for the small window to hand
/// the front back to as it closes (LittleWindow.cameOver).
@MainActor
enum StayBehind {
    /// The app in front before Eden, and when Eden took over from it.
    private static var lastOther: pid_t?
    private static var becameActive: TimeInterval = 0
    private static var watching: [NSObjectProtocol] = []
    /// The app's window to go under while a small window comes in, and
    /// until when that is still being asked.
    private static var pending: (window: Int, until: TimeInterval)?

    /// How long after Eden came in front a small window still counts as
    /// what brought it: the app sending a link may make Eden the app in
    /// front a moment before the window is made.
    static let window: TimeInterval = 1.5

    /// The app the last small window came over, and when: taken by the
    /// small window as it comes forward.
    private static var cameOver: (pid: pid_t, at: TimeInterval)?

    /// The app a small window coming forward now came over, if it just
    /// came: once, so a later one brought forward from inside Eden doesn't
    /// take it.
    static func takeCameOver() -> pid_t? {
        defer { cameOver = nil }
        guard let cameOver, ProcessInfo.processInfo.systemUptime - cameOver.at < window else { return nil }
        return cameOver.pid
    }

    static func start() {
        guard watching.isEmpty else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        watching.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let pid else { return }
                if pid == own { becameActive = ProcessInfo.processInfo.systemUptime } else { lastOther = pid }
            }
        })
        watching.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { settle() }
        })
    }

    /// A small window is coming forward for a link from another app: note
    /// the app it came over, and that app's front window, to put the
    /// browser's windows back under once Eden is in front (now, or when it
    /// gets there).
    static func smallWindowComing() {
        let now = ProcessInfo.processInfo.systemUptime
        let own = ProcessInfo.processInfo.processIdentifier
        let other: pid_t?
        if !NSApp.isActive {
            other = NSWorkspace.shared.frontmostApplication?.processIdentifier
        } else {
            other = now - becameActive < window ? lastOther : nil
        }
        guard let other, other != own else { return }
        cameOver = (other, now)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let cover = frontWindow(of: other, in: list)
        else { return }
        pending = (cover, now + window)
        if NSApp.isActive { settle() }
        // Once more after the second ask (comeForward's, at 0.25 s), which
        // brings every window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { settle(last: true) }
    }

    /// A browser window chosen by hand while a small window comes in: it is
    /// left where it was brought, not put back behind that app.
    static func chosen() { pending = nil }

    private static func settle(last: Bool = false) {
        guard let pending, ProcessInfo.processInfo.systemUptime < pending.until, NSApp.isActive else { return }
        // Done once the second ask is past: a window brought forward by
        // hand after that is left where it was brought.
        if last { self.pending = nil }
        let windows = NSApp.orderedWindows.filter {
            $0.isVisible && !$0.isMiniaturized && $0.isOnActiveSpace && Browsers.isBrowserWindow($0)
                && !$0.styleMask.contains(.fullScreen)
        }
        // Back first, so each lands just under the app's window above the
        // one put there before it: their order among themselves is kept.
        for window in windows.reversed() {
            window.order(.below, relativeTo: pending.window)
        }
    }

    /// The front window of the app with `pid` in a window list as
    /// CGWindowListCopyWindowInfo gives it, front first: a plain window
    /// (layer 0), not its menu bar items or panels above.
    nonisolated static func frontWindow(of pid: pid_t, in list: [[String: Any]]) -> Int? {
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue
            else { continue }
            return number
        }
        return nil
    }
}
