import AppKit

/// Setup uses the browser's own window so the last page can reveal its
/// real sidebar. Its temporary frame never becomes the saved browsing size.
@MainActor
final class WelcomeWindow {
    private struct Original {
        let frame: NSRect
        let autosave: String
        let resizable: Bool
        let behavior: NSWindow.CollectionBehavior
    }

    private var original: Original?
    private var restoreFullScreen = false
    var browsingFrame: NSRect? { original?.frame }
    var leavingFullScreen: Bool { restoreFullScreen && original == nil }

    static func frame(in visible: NSRect) -> NSRect {
        let width = min(920, visible.width)
        let height = min(680, visible.height)
        return NSRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    func begin(_ window: NSWindow) {
        guard original == nil, let screen = window.screen ?? NSScreen.main else { return }
        if window.styleMask.contains(.fullScreen) {
            guard !restoreFullScreen else { return }
            restoreFullScreen = true
            window.toggleFullScreen(nil)
            return
        }
        original = Original(frame: window.frame, autosave: window.frameAutosaveName,
                            resizable: window.styleMask.contains(.resizable), behavior: window.collectionBehavior)
        window.setFrameAutosaveName("")
        window.collectionBehavior = window.collectionBehavior.subtracting([.fullScreenPrimary, .fullScreenAuxiliary])
            .union(.fullScreenNone)
        window.styleMask.remove(.resizable)
        window.setFrame(Self.frame(in: screen.visibleFrame), display: true)
    }

    func end(_ window: NSWindow) {
        let fullScreen = restoreFullScreen
        restoreFullScreen = false
        guard let original else { return }
        self.original = nil
        if original.resizable { window.styleMask.insert(.resizable) }
        window.collectionBehavior = original.behavior
        window.setFrame(window.constrainFrameRect(original.frame, to: window.screen), display: true)
        if !original.autosave.isEmpty { window.setFrameAutosaveName(original.autosave) }
        if fullScreen { window.toggleFullScreen(nil) }
    }
}
