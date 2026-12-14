import Combine
import Foundation
import WebKit

// Taking things off a page and keeping them off, on the Mac, iPhone and iPad.
//
// Point at a cookie bar, a newsletter overlay, a sidebar of related nonsense —
// it goes, and it is still gone next time. Everything is remembered by site, as
// a list of selectors (Curtain, hidden.json), and put back on by a stylesheet
// injected before the page has drawn a single frame (Veiling.style), so
// nothing is ever seen appearing and vanishing. A thing named by where it sat,
// rather than by a name of its own, is kept with what it was, and hidden on a
// later visit only once it is seen to be that thing again (Veiling.marks). Choosing what to hide is the
// picker's (Veiling.picker): pointing and clicking on the Mac; on a touch
// screen a tap offers the element, which can be widened to what holds it,
// and a second word hides it. Each app keeps its own controls.

public struct Veil: Codable, Identifiable, Equatable, Sendable {
    public var selector: String
    /// What it was, in words, so the list of what you have hidden reads like
    /// something rather than like a stylesheet.
    public var label: String
    /// How big it was and where it sat — measured when you hid it, because a
    /// hidden thing has no size to measure later. Two elements can easily read
    /// the same; they rarely have the same shape in the same corner.
    public var note: String?
    public var date: Date
    /// What it was, in words: its kind, the picture it carried, what it said
    /// (Veiling.marks). Kept for a thing named by where it sat, or by an id
    /// the site gives its products, and checked on every later visit before
    /// it is hidden: on a page built by script after it loads, the same place
    /// held another thing, and that was hidden instead. Nil for a thing with
    /// an id of its own or a site's test hook, and for everything hidden
    /// before, which are worn as they always were.
    public var likeness: String?
    /// Where else to look for it when its place holds something else: its
    /// kind and steady classes, with no place (`div.card.promo`). Only a
    /// thing alike word for word, and only one, is hidden there.
    public var family: String?

    /// Which thing it is: its selector, and for one that is checked what it
    /// was too. Two things hidden one after another can be named by the same
    /// place, the second having come to the first's place once the first was
    /// found elsewhere; by selector alone the second was taken for the first
    /// and never kept.
    public var id: String { likeness.map { selector + "\n" + $0 } ?? selector }

    public init(selector: String, label: String, note: String?, date: Date,
                likeness: String? = nil, family: String? = nil) {
        self.selector = selector
        self.label = label
        self.note = note
        self.date = date
        self.likeness = likeness
        self.family = family
    }

    /// What the picker chose, hidden now.
    public init(_ choice: VeilMessage.Choice, date: Date = Date()) {
        self.init(selector: choice.selector, label: choice.label, note: choice.note, date: date,
                  likeness: choice.likeness, family: choice.family)
    }

    /// The name the page's marks give it (data-office-veiled), the same from
    /// one launch to the next.
    var key: String {
        var hash: UInt32 = 2_166_136_261
        for byte in (selector + "\n" + (likeness ?? "")).utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return "v" + String(hash, radix: 36)
    }

    /// What finds it on the page as hidden: the mark for one that is checked,
    /// the selector for one that isn't.
    public var target: String { likeness == nil ? selector : "[data-office-veiled~=\"\(key)\"]" }

    /// What the page script reads to check one (Veiling.marks).
    private struct Guard: Encodable {
        let k: String
        let s: String
        let p: String
        let f: String
    }

    /// Its rule in the site's stylesheet. One that is checked hides only what
    /// the page script marked as it, and carries what to check in a comment
    /// the script reads from the same stylesheet.
    public var rule: String {
        guard let likeness else { return Curtain.rule(selector) }
        let check = Guard(k: key, s: selector, p: likeness, f: family ?? "")
        // JSONEncoder writes "/" as "\/", so no "*/" ends the comment early.
        let json = (try? JSONEncoder().encode(check)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "/*office-guard \(json)*/\n" + Curtain.rule(target)
    }
}

@MainActor
public final class Curtain: ObservableObject {
    @Published public private(set) var byHost: [String: [Veil]] = [:]
    private let file: URL

    /// `file`: where it is kept; tests hand one of their own.
    public init(file: URL = Store.file("hidden.json")) {
        self.file = file
        load()
    }

    /// The site, as what is hidden is kept by: its host, without "www.".
    public static func host(of url: URL?) -> String? {
        guard let host = url?.host()?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public func host(of url: URL?) -> String? { Self.host(of: url) }

    public func veils(on host: String?) -> [Veil] {
        guard let host else { return [] }
        return byHost[host] ?? []
    }

    public func hide(_ veil: Veil, on host: String) {
        var list = byHost[host] ?? []
        guard !list.contains(where: { $0.id == veil.id }) else { return }
        list.append(veil)
        byHost[host] = list
        save()
    }

    /// Put one back.
    public func restore(_ veil: Veil, on host: String) {
        byHost[host] = (byHost[host] ?? []).filter { $0.id != veil.id }
        if byHost[host]?.isEmpty == true { byHost[host] = nil }
        save()
    }

    /// Put the last one back — ⌘Z, while you are still pointing at things.
    @discardableResult
    public func undo(on host: String) -> Veil? {
        guard var list = byHost[host], let last = list.popLast() else { return nil }
        byHost[host] = list.isEmpty ? nil : list
        save()
        return last
    }

    public func restoreAll(on host: String) {
        byHost[host] = nil
        save()
    }

    /// The stylesheet for a site. Each selector stands alone in its own rule:
    /// one selector the browser can't parse would otherwise take the whole
    /// list down with it.
    /// One thing may be left out, by its id — that is how a row in the list
    /// shows you what it is offering to bring back, without bringing it back.
    public func css(on host: String?, without spared: String? = nil) -> String {
        Curtain.css(for: veils(on: host), without: spared)
    }

    /// The stylesheet for these veils (a private tab's own, say).
    public static func css(for veils: [Veil], without spared: String? = nil) -> String {
        veils
            .filter { $0.id != spared }
            .map(\.rule)
            .joined(separator: "\n")
    }

    /// One thing taken off. A page that wants its banner seen says so with
    /// `!important` too, and the more particular of two such rules wins:
    /// `#consent #banner { display: block !important }` kept `#banner` on
    /// screen while the list said it was hidden. Three ids no element has
    /// lift this rule above any a page is likely to write; only a page's own
    /// `style="… !important"` still outranks it. `:is()` keeps what was
    /// picked whole, and one it can't read matches nothing rather than taking
    /// the rule down.
    nonisolated public static func rule(_ selector: String) -> String {
        ":is(\(selector)):not(#office-veiled):not(#office-veiled):not(#office-veiled) { display: none !important; }"
    }

    // MARK: - the file

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        guard let stored = try? JSONDecoder().decode([String: [Veil]].self, from: data) else {
            // Set aside rather than written over.
            Store.quarantine(file)
            return
        }
        byHost = stored
    }

    /// Off the main thread, the newest list winning (Disk).
    private func save() {
        let snapshot = byHost
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
    }
}

/// What the picker says (Veiling.picker).
public enum VeilMessage: Equatable, Sendable {
    /// What it is, in words, how big and where: enough to hide it by.
    public struct Choice: Equatable, Sendable {
        public var selector: String
        public var label: String
        public var note: String
        /// What it is, for one named by where it sits (Veil.likeness).
        public var likeness: String?
        /// Its kind and classes, where else to look for it (Veil.family).
        public var family: String?

        public init(selector: String, label: String, note: String, likeness: String? = nil, family: String? = nil) {
            self.selector = selector
            self.label = label
            self.note = note
            self.likeness = likeness
            self.family = family
        }
    }

    /// Chosen to hide.
    case picked(Choice)
    /// Tapped, on a touch screen: offered, to hide, widen or let go.
    case offered(Choice)
    /// What was offered left the page before it was hidden: a selector made
    /// for it now would name something else, so it must be tapped afresh.
    case withdrawn
    /// Picking ended from the page.
    case ended
    case trouble(String)

    /// What a message from the page says, or nil for one it doesn't.
    public init?(_ body: Any) {
        guard let body = body as? [String: Any] else { return nil }
        if let trouble = body["trouble"] as? String {
            self = .trouble(trouble)
        } else if body["off"] as? Bool == true {
            self = .ended
        } else if body["withdrawn"] as? Bool == true {
            self = .withdrawn
        } else if let selector = body["selector"] as? String, !selector.isEmpty {
            let likeness = body["likeness"] as? String, family = body["family"] as? String
            let choice = Choice(selector: selector, label: body["label"] as? String ?? selector,
                                note: body["note"] as? String ?? "",
                                likeness: likeness?.isEmpty == false ? likeness : nil,
                                family: family?.isEmpty == false ? family : nil)
            self = body["offered"] as? Bool == true ? .offered(choice) : .picked(choice)
        } else {
            return nil
        }
    }
}

/// Carries what the picker says back from the page, to whoever listens, with
/// where it came from: one relay can serve every page sharing a content
/// controller (a pop-up shares its opener's).
public final class VeilRelay: NSObject, WKScriptMessageHandler {
    public static let name = "officeVeil"

    /// Where a message came from.
    public struct Origin {
        /// The picking session it is for (Veiling.on), if one was named.
        public let session: String?
        /// The page that said it.
        public let page: WKWebView?
    }

    /// Told on the main actor.
    public var received: (@MainActor (VeilMessage, Origin) -> Void)?

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let said = VeilMessage(message.body) else { return }
        let origin = Origin(session: (message.body as? [String: Any])?["session"] as? String, page: message.webView)
        MainActor.assumeIsolated { received?(said, origin) }
    }
}

public enum Veiling {
    /// A stylesheet put in before the document has a body, so nothing is ever
    /// seen arriving and then leaving.
    public static func style(_ css: String) -> String {
        "(function () {\n" +
        "  var css = \(literal(css));\n" +
        "\(sheets)\n\(marks)\n\(wear)" +
        "})();"
    }

    /// Every site's stylesheet in one script, which puts on the one for the
    /// site the page is actually on — or takes away what was on, for a site
    /// with nothing hidden: the same script serves every page of a content
    /// controller (a pop-up shares its opener's), whatever site each is at,
    /// and restyles a page already showing. `byHost`: CSS by host as Curtain
    /// keys it (Curtain.host(of:)).
    public static func style(byHost: [String: String]) -> String {
        let rules = byHost.filter { !$0.value.isEmpty }
        let map = (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "(function () {\n" +
        "  var rules = \(map);\n" +
        "  var host = location.hostname.toLowerCase().replace(/^www\\./, '');\n" +
        "  var css = Object.prototype.hasOwnProperty.call(rules, host) ? rules[host] : '';\n" +
        "\(sheets)\n\(marks)\n\(wear)" +
        "})();"
    }

    /// The page's hiding stylesheet set to `css`, and what it checks checked.
    private static let wear = """
          window.__officeSheet('office-veil', css);
          window.__officeGuard(css);

        """

    /// `__officeSheet(id, css)`: puts `css` in the sheet named `id`, made only
    /// when there is something to put in it. A sheet made by script and
    /// adopted by the document, not a <style> element: a site whose security
    /// policy limits styles turned the element away, and everything hidden
    /// stayed on the page while Eden said it was gone. The element is kept
    /// only for a WebKit without adopted sheets.
    static let sheets = """
        if (!window.__officeSheet) window.__officeSheet = function (id, css) {
          var all = window.__officeSheets || (window.__officeSheets = {});
          try {
            var made = all[id];
            if (!made) {
              if (!css) return;
              made = new CSSStyleSheet();
            }
            made.replaceSync(css);
            all[id] = made;
            var adopted = document.adoptedStyleSheets;
            if (adopted.indexOf(made) < 0) document.adoptedStyleSheets = adopted.concat([made]);
            return;
          } catch (e) {}
          var s = document.getElementById(id);
          if (!s) {
            if (!css) return;
            s = document.createElement('style');
            s.id = id;
            (document.head || document.documentElement).appendChild(s);
          }
          s.textContent = css;
        };
        """

    /// What a thing is, and the marks that say which things on the page are
    /// the ones hidden. A thing named by where it sat, or by an id a site
    /// gives its products, is hidden only once it is seen to be the same
    /// thing: what it says close enough at the same place, or word for word,
    /// the only one, elsewhere among its kind. Checked again whenever the
    /// page changes, before it is drawn (an observer's turn comes before the
    /// frame), so a list built after load, or in another order, gets neither
    /// a hidden card back nor another thing hidden in its stead. Nothing the
    /// same enough, nothing hidden: a missed hide is put right with one more
    /// pick, a wrong one hides what you came for.
    static let marks = """
        if (!window.__officeLikeness) {
          // Its kind, the picture it carries, and what it says, from the
          // document rather than the screen, so a hidden thing reads the same.
          // The picture whole, every address it may show: its src, its
          // srcset and those of the <picture> around it, uncut and resolved
          // against the page, as /image?product=A and ?product=B, two
          // products sharing a fallback, or hero.jpg under /a/ and under
          // /b/, are two things. A picture whose address changes on each
          // visit is only missed, put right with one more pick.
          var resolved = function (address) {
            if (!address) return '';
            try { return new URL(address, document.baseURI).href; } catch (e) { return address; }
          };
          var candidates = function (srcset) {
            return (srcset || '').split(',').map(function (c) {
              var bits = c.trim().split(/\\s+/);
              return bits[0] ? [resolved(bits[0])].concat(bits.slice(1)).join(' ') : '';
            }).filter(function (c) { return c; }).join(', ');
          };
          var picture = function (media) {
            var said = [resolved(media.getAttribute('src')), candidates(media.getAttribute('srcset'))];
            var frame = media.parentElement;
            if (frame && frame.tagName === 'PICTURE') {
              Array.prototype.forEach.call(frame.querySelectorAll('source'), function (s) {
                said.push(candidates(s.getAttribute('srcset')));
              });
            }
            return said.join(' ').replace(/\\s+/g, ' ').trim();
          };
          // Where it leads, for a thing that is a link or holds one: a card
          // the page reuses for another product keeps its words and picture
          // but not its link. Its site and path only: a promo's link carries
          // a click id in its query that is new on every visit, and counting
          // it would leave the promo hidden once and never again.
          var link = function (el) {
            var a = el.tagName === 'A' ? el : el.querySelector('a[href]');
            var href = a && a.getAttribute('href');
            if (!href) return '';
            try {
              var to = new URL(href, document.baseURI);
              return to.origin + to.pathname;
            } catch (e) { return href.split(/[?#]/)[0]; }
          };
          // The second of its lines, what it shows and where it leads, is
          // the same or it is another thing (alike).
          window.__officeLikeness = function (el) {
            var media = /^(IMG|VIDEO|IFRAME)$/.test(el.tagName) ? el : el.querySelector('img,video,iframe');
            var src = ((media ? picture(media) : '') + ' ' + link(el)).trim();
            var text = (el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 160);
            return el.tagName.toLowerCase() + '\\n' + src + '\\n' + text;
          };
          var parts = function (likeness) {
            var at = likeness.indexOf('\\n'), next = likeness.indexOf('\\n', at + 1);
            return { tag: likeness.slice(0, at), src: likeness.slice(at + 1, next), text: likeness.slice(next + 1) };
          };
          var words = function (text) {
            var set = {};
            text.toLowerCase().split(' ').forEach(function (w) { if (w) set[w] = true; });
            return Object.keys(set);
          };
          // The same thing at the same place: of the same kind, with the same
          // picture and link or none as it had none, and three quarters of its words
          // in common (a price or a date may move), or no words as it had
          // none.
          var alike = function (el, likeness) {
            var was = parts(likeness), now = parts(window.__officeLikeness(el));
            if (was.tag !== now.tag) return false;
            // Another picture or link is another thing, whatever it says,
            // and so is one gained or lost: a card reading Shop now is not
            // the one hidden for its picture, nor for where it led.
            if (was.src !== now.src) return false;
            if (!was.text || !now.text) return !was.text && !now.text;
            var a = words(was.text), b = words(now.text), shared = 0;
            a.forEach(function (w) { if (b.indexOf(w) >= 0) shared++; });
            return shared / (a.length + b.length - shared) >= 0.75;
          };
          var guards = [], seen = null;
          var mark = function (el, key, on) {
            var list = (el.getAttribute('data-office-veiled') || '').split(' ').filter(function (k) { return k && k !== key; });
            if (on) list.push(key);
            if (list.length) el.setAttribute('data-office-veiled', list.join(' '));
            else el.removeAttribute('data-office-veiled');
          };
          var pass = function () {
            guards.forEach(function (g) {
              var found = [];
              try {
                found = Array.prototype.filter.call(document.querySelectorAll(g.s), function (el) { return alike(el, g.p); });
              } catch (e) {}
              // Not at its place: word for word, and the only one, among its kind.
              var said = parts(g.p).text;
              if (!found.length && g.f && said.length >= 4) {
                try {
                  var kin = document.querySelectorAll(g.f);
                  for (var i = 0; i < kin.length && i < 1000; i++) {
                    if (window.__officeLikeness(kin[i]) === g.p) found.push(kin[i]);
                  }
                } catch (e) {}
              }
              if (found.length !== 1) found = [];
              document.querySelectorAll('[data-office-veiled~="' + g.k + '"]').forEach(function (el) {
                if (found.indexOf(el) < 0) mark(el, g.k, false);
              });
              found.forEach(function (el) { mark(el, g.k, true); });
            });
          };
          // The attributes a change of which can make a thing another: its
          // picture's and link's, the page's <base> they are read against, its
          // classes and id, and any its saved names read
          // (data-product-id, say), so a card the page reuses for another
          // product is looked at again. Only those: a page busy changing
          // styles never runs the checks.
          var watched = '';
          var attributesOf = function () {
            var names = { src: true, srcset: true, href: true, 'class': true, id: true };
            guards.forEach(function (g) {
              var re = /\\[([\\w-]+)[~|^$*]?=/g, m;
              while ((m = re.exec(g.s + ' ' + g.f))) names[m[1].toLowerCase()] = true;
            });
            return Object.keys(names).sort();
          };
          // The things to check, read from the comments in the site's sheet.
          window.__officeGuard = function (css) {
            guards = [];
            var re = /\\/\\*office-guard (.*?)\\*\\//g, m;
            while ((m = re.exec(css))) {
              try { guards.push(JSON.parse(m[1])); } catch (e) {}
            }
            var filter = guards.length ? attributesOf() : [];
            if (guards.length && filter.join(' ') !== watched) {
              if (seen) seen.disconnect();
              seen = seen || new MutationObserver(function () { if (guards.length) pass(); });
              seen.observe(document, { childList: true, subtree: true, characterData: true,
                                       attributes: true, attributeFilter: filter });
              watched = filter.join(' ');
            }
            pass();
          };
        }
        """

    /// Picking on: by touch (a tap offers) or by pointer (a press hides).
    /// `session`: carried back on everything the picker says, so what a page
    /// said for one session is never taken for another's.
    public static func on(touch: Bool, session: String? = nil) -> String {
        call("on", touch ? "true" : "false", session.map(literal) ?? "null")
    }

    /// Picking off — only that session's, when one is named.
    public static func off(session: String? = nil) -> String { call("off", session.map(literal) ?? "null") }
    /// The element offered, widened to what holds it (touch).
    public static let widen = call("widen")
    /// The element offered, hidden (touch).
    public static let confirm = call("confirm")
    /// The element offered, let go (touch).
    public static let clear = call("clear")

    /// One hidden thing shown, outlined and scrolled to: the stylesheet
    /// without it, so it comes back with the layout it had.
    public static func peek(_ selector: String, keeping css: String) -> String {
        call("peek", literal(css), literal(selector))
    }

    public static func unpeek(_ css: String) -> String { call("unpeek", literal(css)) }

    /// A function body, called with `selector` (a Veil's target) and
    /// `picked` (its selector) once its stylesheet is on: whether what was
    /// picked is still on screen. A page can keep a thing there with its own
    /// `style="… !important"`, and Hidden was said of it all the same. A thing
    /// that is checked but wasn't marked as itself is still there too.
    /// Nothing matching either is not "still there".
    public static let stillShows = """
        try {
          var el = document.querySelector(selector) || document.querySelector(picked);
          return !!el && getComputedStyle(el).display !== 'none';
        } catch (e) { return false; }
        """

    /// The arguments `stillShows` is called with, for `veil`.
    public static func stillShowsArguments(_ veil: Veil) -> [String: Any] {
        ["selector": veil.target, "picked": veil.selector]
    }

    private static func call(_ method: String, _ arguments: String...) -> String {
        "window.__officeVeil && window.__officeVeil.\(method)(\(arguments.joined(separator: ", ")))"
    }

    /// A string as a JavaScript literal, whatever it holds.
    static func literal(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let array = String(data: data, encoding: .utf8) else { return "''" }
        return String(array.dropFirst().dropLast())
    }

    /// The pointing mode. Loaded on every page but asleep: it costs one closure
    /// and a few functions until somebody actually asks for it.
    public static let picker = """
    (function () {
      if (window.__officeVeil) return;
      // `touch`: a tap offers what it landed on (`offered`), which can be
      // widened to what holds it and is hidden only when confirmed; with a
      // pointer, a press hides what it is over at once.
      var frame = null, tag = null, target = null, live = false, touch = false, session = null;
      // What the pointer is over, and the things ↓ steps back into once ↑
      // has made the outline wider than that.
      var pointed = null, trail = [];

      \(sheets)
      \(marks)

      function chrome() {
        if (frame) return frame;
        frame = document.createElement('div');
        frame.style.cssText = 'position:fixed;z-index:2147483646;pointer-events:none;' +
          'border:2px solid rgba(23,23,23,.9);background:rgba(23,23,23,.07);' +
          'border-radius:4px;transition:all .07s ease-out;display:none';
        tag = document.createElement('div');
        tag.style.cssText = 'position:absolute;font:500 11px -apple-system,' +
          'BlinkMacSystemFont,sans-serif;color:#fff;background:#171717;padding:2px 7px;' +
          'border-radius:5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis';
        frame.appendChild(tag);
        document.documentElement.appendChild(frame);
        return frame;
      }

      function place(el) {
        var box = chrome(), r = el.getBoundingClientRect();
        box.style.display = 'block';
        box.style.left = r.left + 'px';
        box.style.top = r.top + 'px';
        box.style.width = r.width + 'px';
        box.style.height = r.height + 'px';
        tag.textContent = name(el);
        // Above the element if there is sky above it, tucked inside its top
        // edge if there isn't — an element flush with the top of the window
        // would otherwise have its name cut off by the window.
        tag.style.top = r.top >= 26 ? '-21px' : '3px';
        // And never off the left or right edge either.
        tag.style.left = Math.max(2, -r.left + 4) + 'px';
        tag.style.maxWidth = Math.max(80, window.innerWidth - Math.max(0, r.left) - 16) + 'px';
      }

      var known = {
        nav: 'Navigation', header: 'Header', footer: 'Footer', aside: 'Sidebar',
        form: 'Form', dialog: 'Dialog', video: 'Video', img: 'Image',
        button: 'Button', iframe: 'Embed', figure: 'Figure', table: 'Table'
      };

      // What it is, in the order a person would answer the question: what it
      // calls itself, then what kind of thing it is, then what it says.
      function name(el) {
        var said = el.getAttribute && (el.getAttribute('aria-label') || el.getAttribute('title'));
        if (said && said.trim()) return clip(said.trim(), 40);
        var tagName = el.tagName.toLowerCase();
        if (known[tagName]) return known[tagName];
        var role = el.getAttribute && el.getAttribute('role');
        if (role) return role.charAt(0).toUpperCase() + role.slice(1);
        var text = (el.innerText || '').trim().replace(/\\s+/g, ' ');
        return text ? clip(text, 40) : tagName;
      }

      /// How big, and which corner. Two sidebars read alike; they are rarely
      /// the same shape in the same place.
      function shape(el) {
        var r = el.getBoundingClientRect();
        var cx = r.left + r.width / 2, cy = r.top + r.height / 2;
        var side = cx < window.innerWidth / 3 ? 'left'
                 : (cx > window.innerWidth * 2 / 3 ? 'right' : 'centre');
        var band = cy < window.innerHeight / 3 ? 'top'
                 : (cy > window.innerHeight * 2 / 3 ? 'bottom' : 'middle');
        return Math.round(r.width) + '×' + Math.round(r.height) + ' · ' + band + ' ' + side;
      }

      function clip(text, n) { return text.length > n ? text.slice(0, n) + '…' : text; }

      // A class worth hanging a rule on: a word, not a build artefact.
      function steady(c) {
        return /^[a-zA-Z][\\w-]{2,29}$/.test(c) && !/\\d{3,}/.test(c) &&
               !/^(css|sc|jsx|emotion|svelte|styles?)-/.test(c);
      }

      // Its steady classes, at most six.
      function classes(el) {
        return (typeof el.className === 'string' ? el.className.trim().split(/\\s+/) : [])
          .filter(steady).slice(0, 6);
      }

      // What the selector names must be this one thing, now: not one like
      // it, and not several (a list of cards, one of them picked).
      function only(sel, el) {
        try {
          var all = document.querySelectorAll(sel);
          return all.length === 1 && all[0] === el;
        } catch (e) { return false; }
      }

      // An id a person gave it, not one a framework counted out.
      function steadyId(id) {
        return /^[a-zA-Z][\\w-]{0,59}$/.test(id) && !/\\d{3,}/.test(id);
      }

      // Its place among its parent's children of its kind, always written
      // out: a step without it would match every one of its kind that a
      // later visit brings.
      function step(node) {
        var tagName = node.tagName.toLowerCase(), parent = node.parentElement;
        if (!parent) return tagName;
        var kin = Array.prototype.filter.call(parent.children, function (c) {
          return c.tagName === node.tagName;
        });
        return tagName + ':nth-of-type(' + (kin.indexOf(node) + 1) + ')';
      }

      // A path of such steps from the nearest thing with a steady id of its
      // own (or from the body), the picked thing's own step with its first
      // steady classes too: it names one element at most, and on a later
      // visit laid out otherwise it names none rather than the wrong one.
      function path(el, anchored) {
        var parts = [], node = el;
        while (node && node.nodeType === 1 && node !== document.documentElement) {
          if (node === document.body) { parts.unshift('body'); break; }
          if (anchored && node !== el && node.id && steadyId(node.id) && only('#' + CSS.escape(node.id), node)) {
            parts.unshift('#' + CSS.escape(node.id));
            break;
          }
          var here = step(node);
          if (node === el) {
            var own = classes(el).slice(0, 2);
            if (own.length) here = here.replace(/:nth-of-type/, '.' + own.map(CSS.escape).join('.') + ':nth-of-type');
          }
          parts.unshift(here);
          node = node.parentElement;
        }
        return parts.join(' > ');
      }

      // Its kind and every steady class, with no place: where to look for it
      // when its place holds something else. Every class, not the first few,
      // which every product of a list may share. None without a class, which
      // would be every element of its kind.
      function family(el) {
        var own = classes(el);
        return own.length ? el.tagName.toLowerCase() + '.' + own.map(CSS.escape).join('.') : '';
      }

      // A data-* attribute that names the thing itself (a product's id, a
      // SKU) rather than a state or a place.
      var identities = /(^|-)(id|sku|ean|gtin|ref|product|item|offer)(-|$)/i;

      // The most particular name that still holds on the page's next visit:
      // its own steady id; a hook the site put there for its own tests; the
      // product id it carries; else its place. Each checked to name exactly
      // this element, or none is given and nothing is hidden. Words a page
      // reuses (a role, a label, a class on its own) once named the only one
      // there was, and on a later visit every one of them. The last two come
      // with what the thing is, and are hidden on a later visit only once
      // they are seen to be that thing again (Veiling.marks).
      function selectorFor(el) {
        if (el.id && steadyId(el.id) && only('#' + CSS.escape(el.id), el)) return { s: '#' + CSS.escape(el.id) };

        var tagName = el.tagName.toLowerCase();
        var hooks = ['data-testid', 'data-test', 'data-qa', 'data-cy'];
        for (var i = 0; i < hooks.length; i++) {
          var v = el.getAttribute && el.getAttribute(hooks[i]);
          if (v) {
            var s = tagName + '[' + hooks[i] + '="' + CSS.escape(v) + '"]';
            if (only(s, el)) return { s: s };
          }
        }

        var likeness = window.__officeLikeness(el);
        var attributes = el.attributes || [];
        for (var j = 0; j < attributes.length; j++) {
          var a = attributes[j];
          if (a.name.indexOf('data-') !== 0 || !identities.test(a.name.slice(5))) continue;
          if (!a.value || a.value.length > 80) continue;
          var named = tagName + '[' + a.name + '="' + CSS.escape(a.value) + '"]';
          if (only(named, el)) return { s: named, p: likeness };
        }

        var anchored = path(el, true);
        if (only(anchored, el)) return { s: anchored, p: likeness, f: family(el) };
        var whole = path(el, false);
        return only(whole, el) ? { s: whole, p: likeness, f: family(el) } : null;
      }

      function onMove(e) {
        if (!live) return;
        var el = document.elementFromPoint(e.clientX, e.clientY);
        if (!el || el === frame || el === document.documentElement || el === document.body) return;
        // Still over the same thing: a wider choice made with ↑ stays, drawn
        // again where it is now.
        if (el === pointed && target) return place(target);
        pointed = el;
        trail = [];
        target = el;
        place(el);
      }

      // ↑ the thing around the one outlined, ↓ back in again. The pointer
      // lands on what is innermost, the words of a cookie banner rather than
      // the banner, and hiding those left the banner where it was.
      function onKey(e) {
        if (!live || touch || !target || e.metaKey || e.ctrlKey || e.altKey) return;
        if (e.key === 'ArrowUp') {
          var up = target.parentElement;
          if (plain(up)) {
            trail.push(target);
            target = up;
            place(target);
          }
        } else if (e.key === 'ArrowDown') {
          if (trail.length) {
            target = trail.pop();
            place(target);
          }
        } else {
          return;
        }
        swallow(e);
      }

      // Everything a press can be, swallowed. Real pages act on pointerdown or
      // mousedown and are gone before a click ever completes — which looked
      // exactly like nothing happening.
      function swallow(e) {
        if (!live) return;
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
      }

      // What it is, to hide it by; thrown for a thing with no name of its
      // own on this page, which is then never hidden.
      function choice(el) {
        var named = selectorFor(el);
        if (!named) throw 'it has no name of its own on this page';
        var said = { selector: named.s, label: name(el), note: shape(el) };
        if (named.p) said.likeness = named.p;
        if (named.f) said.family = named.f;
        return said;
      }

      // Everything said to the app carries the session it is for.
      function post(body) {
        if (session) body.session = session;
        window.webkit.messageHandlers.officeVeil.postMessage(body);
      }

      // `el`, to hide — or, by touch, offered. One the page has taken away
      // meanwhile is never named: its selector would be for some other thing
      // ('div', say) and hide all of that instead.
      function report(el, offered) {
        if (!el.isConnected) return withdraw();
        try {
          var said = choice(el);
          if (offered) said.offered = true;
          post(said);
        } catch (err) {
          post({ trouble: String(err) });
        }
      }

      // What was offered let go, the page having taken it away.
      function withdraw() {
        target = null;
        if (frame) frame.style.display = 'none';
        post({ withdrawn: true });
      }

      function plain(el) {
        return el && el !== frame && !el.__officeCover && el !== document.documentElement && el !== document.body;
      }

      // A finger touching down or lifting, kept from the page — which may act
      // on either — but never held back: a scroll is still a scroll, and the
      // tap still becomes a click.
      function muffle(e) {
        e.stopPropagation();
        e.stopImmediatePropagation();
      }

      // A tap: what it landed on, offered, outlined until it is hidden,
      // widened or let go. Only a tap — a scroll is still a scroll.
      function onTap(e) {
        if (!live) return;
        swallow(e);
        var el = under(e.clientX, e.clientY);
        if (plain(el)) offer(el);
      }

      // What is really on top at a point: looked for through the frames'
      // covers, which take every tap over a frame — the frame itself, or
      // whatever lies over it, a banner over a video, say.
      function under(x, y) {
        covers.forEach(function (c) { c.style.pointerEvents = 'none'; });
        var el = document.elementFromPoint(x, y);
        covers.forEach(function (c) { c.style.pointerEvents = ''; });
        return el;
      }

      function offer(el) {
        target = el;
        place(el);
        report(el, true);
      }

      // A frame's own taps never reach this page: while picking by touch,
      // each gets a cover of this page's, which takes them (see under), kept
      // over its frame as the page scrolls, resizes or changes.
      var covers = [];
      function cover() {
        var frames = document.querySelectorAll('iframe, frame, embed, object'), used = 0;
        for (var i = 0; i < frames.length; i++) {
          var r = frames[i].getBoundingClientRect();
          if (r.width < 4 || r.height < 4) continue;
          var c = covers[used] || makeCover();
          c.style.left = r.left + 'px';
          c.style.top = r.top + 'px';
          c.style.width = r.width + 'px';
          c.style.height = r.height + 'px';
          used++;
        }
        covers.splice(used).forEach(function (c) { c.remove(); });
      }
      function makeCover() {
        var c = document.createElement('div');
        c.__officeCover = true;
        c.style.cssText = 'position:fixed;z-index:2147483645;background:transparent;cursor:pointer';
        document.documentElement.appendChild(c);
        covers.push(c);
        return c;
      }
      function uncover() {
        covers.forEach(function (c) { c.remove(); });
        covers = [];
      }

      // The outline and the covers follow the page, about once a frame at
      // most: a scroll, or a page busy changing, says so far more often.
      var queued = false;
      function relayout() {
        if (queued || !live || !touch) return;
        queued = true;
        setTimeout(function () {
          queued = false;
          if (!live || !touch) return;
          if (target && target.isConnected) place(target);
          cover();
        }, 16);
      }

      // The page changing under the covers — never the picker's own outline
      // and covers changing, which would only start it again.
      function ours(node) {
        return !!node && (!!node.__officeCover || (!!frame && frame.contains(node)));
      }
      function theirs(node) { return !ours(node); }
      function onChange(records) {
        for (var i = 0; i < records.length; i++) {
          var r = records[i];
          if (ours(r.target)) continue;
          if (r.type !== 'childList' || Array.prototype.some.call(r.addedNodes, theirs) ||
              Array.prototype.some.call(r.removedNodes, theirs)) return relayout();
        }
      }

      function onPress(e) {
        if (!live) return;
        swallow(e);
        // The pointer may have arrived without ever moving — a click on the
        // very first element under it, or a trackpad tap.
        var el = (target && target.isConnected) ? target : document.elementFromPoint(e.clientX, e.clientY);
        if (!el || el === frame || el === document.documentElement || el === document.body) return;
        report(el, false);
        target = null;
        pointed = null;
        trail = [];
        if (frame) frame.style.display = 'none';
      }

      // What picking listens to, to be let go of exactly.
      var listening = [], watcher = null, sizes = null;
      function listen(on, kind, fn, options) {
        on.addEventListener(kind, fn, options);
        listening.push([on, kind, fn, options]);
      }

      function start(byTouch, id) {
        live = true;
        touch = !!byTouch;
        session = id || null;
        chrome();
        var root = document.documentElement;
        if (touch) {
          // iOS sends a tap's click only to what looks tappable: with a
          // pointer cursor everything does, so any element can be offered.
          root.style.cursor = 'pointer';
          ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'dblclick', 'contextmenu'].forEach(function (kind) {
            listen(document, kind, swallow, true);
          });
          listen(document, 'click', onTap, true);
          listen(document, 'touchstart', muffle, { capture: true, passive: true });
          listen(document, 'touchend', muffle, { capture: true, passive: true });
          listen(window, 'scroll', relayout, { capture: true, passive: true });
          listen(window, 'resize', relayout, { passive: true });
          // What moves things without the markup changing: an image or a
          // font arriving, an animation finishing.
          ['load', 'transitionend', 'animationend'].forEach(function (kind) {
            listen(document, kind, relayout, { capture: true, passive: true });
          });
          watcher = new MutationObserver(onChange);
          watcher.observe(root, { childList: true, subtree: true, attributes: true, characterData: true });
          sizes = new ResizeObserver(relayout);
          sizes.observe(root);
          if (document.body) sizes.observe(document.body);
          cover();
        } else {
          root.style.cursor = 'crosshair';
          listen(document, 'mousemove', onMove, true);
          listen(document, 'pointermove', onMove, true);
          listen(document, 'keydown', onKey, true);
          ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click',
           'dblclick', 'contextmenu', 'touchstart'].forEach(function (kind) {
            listen(document, kind, kind === 'pointerdown' ? onPress : swallow, true);
          });
        }
      }

      // Picking stopped, saying nothing; true if it was on.
      function stop() {
        if (!live) return false;
        listening.forEach(function (l) { l[0].removeEventListener(l[1], l[2], l[3]); });
        listening = [];
        if (watcher) watcher.disconnect();
        if (sizes) sizes.disconnect();
        watcher = null;
        sizes = null;
        live = false;
        touch = false;
        target = null;
        pointed = null;
        trail = [];
        if (frame) frame.style.display = 'none';
        document.documentElement.style.cursor = '';
        uncover();
        return true;
      }

      // A page leaving — for good, or into the back-forward cache — ends
      // picking, and says so: a page coming back is never found still
      // picking, nor the app still thinking it is.
      window.addEventListener('pagehide', function () { end(); });

      function end() {
        if (!stop()) return;
        post({ off: true });
        session = null;
      }

      window.__officeVeil = {
        // Begun again when already on, so the newest session is the one.
        on: function (byTouch, id) {
          stop();
          start(byTouch, id);
        },
        off: function (id) {
          if (!id || id === session) end();
        },
        // What was offered, widened to what holds it.
        widen: function () {
          if (!live || !target) return;
          if (!target.isConnected) return withdraw();
          var up = target.parentElement;
          if (plain(up)) offer(up);
        },
        // What was offered, hidden.
        confirm: function () {
          if (!live || !target) return;
          report(target, false);
          target = null;
          if (frame) frame.style.display = 'none';
        },
        // What was offered, let go.
        clear: function () {
          target = null;
          if (frame) frame.style.display = 'none';
        },
        // Show one hidden thing for as long as the pointer rests on its row.
        // The stylesheet is rebuilt without that one selector rather than
        // fighting it with another rule, so the element comes back with the
        // layout it actually had.
        peek: function (css, sel) {
          window.__officeSheet('office-veil', css);
          window.__officeGuard(css);
          window.__officeSheet('office-peek', sel +
            ' { outline: 2px solid rgba(23,23,23,.9) !important; outline-offset: 2px !important; }');
          try {
            var el = document.querySelector(sel);
            if (el) el.scrollIntoView({ block: 'center', behavior: 'smooth' });
          } catch (e) {}
        },
        unpeek: function (css) {
          window.__officeSheet('office-veil', css);
          window.__officeGuard(css);
          window.__officeSheet('office-peek', '');
        }
      };
    })();
    """
}
