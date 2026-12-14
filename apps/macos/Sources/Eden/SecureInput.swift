import AppKit
import Carbon.HIToolbox
import WebKit

/// Keeps macOS's Secure Event Input from staying on in Eden after a password
/// field loses the keys, or its page is hidden, taken out of the window or
/// left behind in another tab or desktop.
///
/// A password field in a page turns Secure Event Input on while it has the
/// keys, and WebKit turns it off again when the page gives them up. A page
/// taken out of the window, or made unseen, with the field still holding
/// the keys never gives them up the usual way, and the count WebKit took
/// stays: no other app can then watch the keyboard, so global shortcuts,
/// text expanders and launchers stop answering until Eden quits.
@MainActor
enum SecureInput {
    /// The keys taken from `view`, if it or anything in it has them, so
    /// WebKit hears it lose them and gives back its own count before the
    /// view is hidden or taken out.
    static func resign(_ view: NSView) {
        guard let window = view.window,
              let responder = window.firstResponder as? NSView,
              responder === view || responder.isDescendant(of: view) else { return }
        window.makeFirstResponder(nil)
    }

    /// Whether anything in Eden may rightly hold Secure Event Input now: a
    /// page with the keys in the key window, whether or not Eden is the app
    /// in front (the floating video's window can be key with Eden behind,
    /// and WebKit keeps its own count there), or a native password field
    /// with the keys while Eden is in front.
    static func mayNeedSecureInput(appActive: Bool? = nil, keyWindow: NSWindow? = nil) -> Bool {
        guard let window = keyWindow ?? NSApp.keyWindow,
              window.isVisible,
              !window.isMiniaturized,
              let responder = window.firstResponder else { return false }
        if let view = responder as? NSView, let web = enclosingWebView(of: view) {
            // Never while a page has the keys in the key window, seen or not:
            // the stage puts a page that hasn't drawn yet in at no opacity
            // just as a tab switch asks for a release, and WebKit won't turn
            // Secure Event Input on again while it thinks it still has it.
            return web.window === window
        }
        guard appActive ?? NSApp.isActive else { return false }
        if responder is NSSecureTextField { return true }
        if let text = responder as? NSTextView {
            return text.delegate is NSSecureTextField || NSStringFromClass(type(of: text)).contains("Secure")
        }
        return false
    }

    private static func enclosingWebView(of view: NSView) -> WKWebView? {
        var current: NSView? = view
        while let node = current {
            if let web = node as? WKWebView { return web }
            current = node.superview
        }
        return nil
    }

    /// Gives back whatever count Eden still holds when nothing with the keys
    /// may rightly want it. `DisableSecureEventInput()` lowers only this
    /// app's own count, and fails once that is at zero, so another app's
    /// Secure Event Input is never touched. How many were given back.
    @discardableResult
    static func releaseIfUnfocused(appActive: Bool? = nil, keyWindow: NSWindow? = nil) -> Int {
        guard !mayNeedSecureInput(appActive: appActive, keyWindow: keyWindow) else { return 0 }
        return drain()
    }

    /// The same, on the next turn of the main run loop: AppKit and WebKit
    /// first finish handing the keys over or taking the view out, and only
    /// a count left over after that is given back.
    static func scheduleRelease() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { _ = releaseIfUnfocused() }
        }
    }

    @discardableResult
    static func drain(limit: Int = 32) -> Int {
        var released = 0
        while released < limit, IsSecureEventInputEnabled(), DisableSecureEventInput() == noErr {
            released += 1
        }
        return released
    }
}
