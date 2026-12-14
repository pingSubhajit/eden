import Foundation

// A script an extension puts in a page reads its own address.
//
// WebKit masks an extension's address in the page's own world
// (webkit-masked-url://hidden/), a script element's `src` and
// document.currentScript.src included. A bundle a content script adds to a
// page builds the addresses of its styles, fonts and chunks from its own,
// and with the masked one loaded nothing. In the page's world, ahead of its
// scripts, a masked `src` is asked of the extension that wrote it, by an
// event on the element; its content-script world answers with the address
// only for its own script element whose file the page already has (see the
// shim, at "eden-extension-address"). Anything else reads as before.

enum ExtensionPageAddress {
    /// The script, or nil while no loaded extension makes a file
    /// web-accessible: then there is nothing to answer.
    @MainActor static var script: String? {
        guard #available(macOS 15.4, *) else { return nil }
        guard Extensions.shared.contexts.values.contains(where: {
            !($0.webExtension.manifest["web_accessible_resources"] as? [Any] ?? []).isEmpty
        }) else { return nil }
        return source
    }

    /// Taken from the page's own functions as it starts, so a page that
    /// replaces them later changes nothing here.
    nonisolated static let source = """
    (() => {
      const Script = window.HTMLScriptElement;
      const d = Script && Object.getOwnPropertyDescriptor(Script.prototype, "src");
      if (!d || !d.get || !d.configurable) return;
      const apply = Reflect.apply, read = d.get, Ask = Event, target = EventTarget.prototype;
      const dispatch = target.dispatchEvent, listen = target.addEventListener, unlisten = target.removeEventListener;
      const prefix = String.prototype.startsWith;
      const getter = Object.getOwnPropertyDescriptor({
        get src() {
          const value = apply(read, this, []);
          if (typeof value !== "string" || !apply(prefix, value, ["webkit-masked-url:"])) return value;
          let address = null;
          const hear = (event) => { if (typeof event.detail === "string") address = event.detail; };
          apply(listen, this, ["eden-extension-address-is", hear]);
          try { apply(dispatch, this, [new Ask("eden-extension-address")]); } catch (e) {}
          apply(unlisten, this, ["eden-extension-address-is", hear]);
          return address || value;
        },
      }, "src").get;
      Object.defineProperty(Script.prototype, "src", { configurable: true, enumerable: d.enumerable, get: getter, set: d.set });
    })();
    """
}
