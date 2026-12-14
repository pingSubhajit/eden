import WebKit

/// Whether a page holds something typed by hand and not yet sent: a draft,
/// a half-filled form. A page that does is kept awake, and closing it asks
/// first, since nothing can bring that back.
///
/// Every frame counts, an editor or a form embedded from another site as
/// much as the page's own boxes, which were the only ones asked about. A
/// frame says so only once something is typed in it: it registers with Eden
/// then, and WebKit names the frame. Only those frames are asked, and each
/// only whether it still holds a draft.
@MainActor
final class PageDrafts: NSObject, WKScriptMessageHandler {
    static let name = "officeDrafts"
    static let shared = PageDrafts()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let web = message.webView as? PageView, message.body as? Bool == true else { return }
        web.draftFrames.append(message.frameInfo)
    }

    /// Asks every frame that was typed in. A frame that is gone, or no
    /// longer holds anything, is let go of; one that can't answer for
    /// another reason is still counted. A PDF, an image, a page whose process
    /// has gone, holds nothing.
    static func unsaved(in web: PageView?, _ done: @escaping (Bool) -> Void) {
        guard let web, !web.draftFrames.isEmpty else { return done(false) }
        let asked = DispatchGroup()
        for frame in web.draftFrames {
            asked.enter()
            web.evaluateJavaScript("!!globalThis.__officeDrafts?.()", in: frame, in: Web.world) { result in
                defer { asked.leave() }
                switch result {
                case .success(let answer):
                    guard answer as? Bool == false else { return }
                case .failure(let error as WKError):
                    guard [.javaScriptInvalidFrameTarget, .webContentProcessTerminated, .webViewInvalidated]
                        .contains(error.code) else { return }
                case .failure:
                    return
                }
                web.draftFrames.removeAll { $0 === frame }
            }
        }
        // A frame first typed in while the others answered counts too.
        asked.notify(queue: .main) { done(!web.draftFrames.isEmpty) }
    }

    /// Every frame, in Eden's world, from its start.
    static let script = """
    (() => {
      if (globalThis.__officeDrafts) return;
      const fields = new Set();
      let registered = false;
      // A box worth keeping: not a search box, a password or a checkbox.
      function eligible(el) {
        return el instanceof HTMLTextAreaElement || el.isContentEditable ||
          (el instanceof HTMLInputElement && ['text','email','url','tel','number'].includes(el.type));
      }
      function register() {
        if (registered || !fields.size) return;
        registered = true;
        window.webkit.messageHandlers.officeDrafts.postMessage(true);
      }
      document.addEventListener('input', event => {
        const el = event.target;
        if (!event.isTrusted || !el || fields.has(el)) return;
        if (!eligible(el)) return;
        for (const old of fields) if (!old.isConnected) fields.delete(old);
        fields.add(el);
        register();
      }, true);
      // A box emptied by sending, a chat's, no longer counts.
      globalThis.__officeDrafts = () => {
        for (const el of fields) {
          if (!el.isConnected || !eligible(el)) continue;
          if (el.isContentEditable ? el.textContent.trim() :
              el.value.trim() && el.value !== el.defaultValue) return true;
        }
        fields.clear();
        registered = false;
        return false;
      };
      // Back from the back-forward cache, still holding what it held.
      window.addEventListener('pageshow', event => {
        if (event.persisted) { registered = false; register(); }
      });
    })();
    """
}
