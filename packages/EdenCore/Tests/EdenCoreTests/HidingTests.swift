import WebKit
import XCTest
@testable import EdenCore

/// Hidden elements (Curtain, Veiling, VeilRelay): what is kept per site and
/// how, the stylesheet and commands that reach the page whatever they carry,
/// and the touch picker in a real web view — a tap offers, Bigger widens,
/// Hide hides, and a link tapped while picking goes nowhere.
@MainActor
final class HidingTests: XCTestCase {
    private var folder: URL!
    private var holding: [NSObject] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("hiding-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        holding = []
        Disk.drain()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - what is kept

    func testHiddenThingsAreKeptPerSiteWithoutWww() throws {
        let file = folder.appendingPathComponent("hidden.json")
        let curtain = Curtain(file: file)
        let host = try XCTUnwrap(curtain.host(of: URL(string: "https://www.Example.com/page")))
        XCTAssertEqual(host, "example.com")
        curtain.hide(Veil(selector: "#banner", label: "Banner", note: "390×80 · top centre", date: Date()), on: host)
        curtain.hide(Veil(selector: "#banner", label: "Banner again", note: "", date: Date()), on: host)
        curtain.hide(Veil(selector: ".cookie", label: "Cookies", note: "", date: Date()), on: host)
        XCTAssertEqual(curtain.veils(on: host).map(\.selector), ["#banner", ".cookie"], "each once")
        XCTAssertEqual(curtain.css(on: host, without: ".cookie"), Curtain.rule("#banner"))
        Disk.drain()
        XCTAssertEqual(Curtain(file: file).veils(on: host).map(\.label), ["Banner", "Cookies"], "kept in hidden.json")
        XCTAssertEqual(curtain.undo(on: host)?.selector, ".cookie")
        curtain.restoreAll(on: host)
        XCTAssertTrue(curtain.veils(on: host).isEmpty)
    }

    func testAnUnreadableFileIsSetAsideNotWrittenOver() throws {
        let file = folder.appendingPathComponent("hidden.json")
        try Data("{not json".utf8).write(to: file)
        let curtain = Curtain(file: file)
        XCTAssertTrue(curtain.byHost.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "moved aside")
    }

    func testAMessageFromThePageIsReadForWhatItIs() {
        let choice = VeilMessage.Choice(selector: "#a", label: "A", note: "1×1")
        XCTAssertEqual(VeilMessage(["selector": "#a", "label": "A", "note": "1×1"]), .picked(choice))
        let placed = VeilMessage.Choice(selector: "body > div:nth-of-type(2)", label: "A", note: "1×1",
                                        likeness: "div\n\nA", family: "div.card")
        XCTAssertEqual(VeilMessage(["selector": "body > div:nth-of-type(2)", "label": "A", "note": "1×1",
                                    "likeness": "div\n\nA", "family": "div.card"]), .picked(placed))
        XCTAssertEqual(VeilMessage(["selector": "#a", "label": "A", "note": "1×1", "likeness": "", "family": ""]),
                       .picked(choice), "empty is none")
        XCTAssertEqual(VeilMessage(["selector": "#a", "label": "A", "note": "1×1", "offered": true]), .offered(choice))
        XCTAssertEqual(VeilMessage(["off": true]), .ended)
        XCTAssertEqual(VeilMessage(["withdrawn": true]), .withdrawn)
        XCTAssertEqual(VeilMessage(["trouble": "no"]), .trouble("no"))
        XCTAssertNil(VeilMessage(["what": 1]))
        XCTAssertNil(VeilMessage("text"))
    }

    // MARK: - the page

    func testWhatReachesThePageIsWhatWasMeant() async throws {
        let (web, _) = try await page("<p id='x'>X</p><div id='odd'>O</div>")
        _ = try await web.evaluateJavaScript("document.getElementById('odd').title = '`${x}`\\\\\"'")
        let css = "div[title=\"`${x}`\\\\\\\"\"] { display: none !important; }\n#x { color: red; }"
        _ = try await web.evaluateJavaScript(Veiling.style(css), contentWorld: .page)
        let odd = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('odd')).display") as? String
        XCTAssertEqual(odd, "none", "backticks, ${}, quotes, backslashes and lines, all as they were")
        let red = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('x')).color") as? String
        XCTAssertEqual(red, "rgb(255, 0, 0)")
    }

    func testEachPagePutsOnItsOwnSitesStylesheetOnly() async throws {
        let script = Veiling.style(byHost: [
            "example.com": "#x { display: none !important; }",
            "other.org": "p { color: red; }",
            "empty.net": "",
        ])
        let shown = "getComputedStyle(document.getElementById('x')).display"

        let (here, _) = try await page("<p id='x'>X</p>", at: URL(string: "https://www.example.com/a"))
        _ = try await here.evaluateJavaScript(script, contentWorld: .page)
        let mine = try await here.evaluateJavaScript(shown) as? String
        XCTAssertEqual(mine, "none", "www. or not, the page's own site")

        let (elsewhere, _) = try await page("<p id='x'>Y</p>", at: URL(string: "https://unknown.test/"))
        _ = try await elsewhere.evaluateJavaScript(script, contentWorld: .page)
        let none = try await elsewhere.evaluateJavaScript(
            "document.adoptedStyleSheets.length === 0 && document.getElementById('office-veil') === null") as? Bool
        XCTAssertEqual(none, true, "a site with nothing hidden gets no stylesheet")

        // A page showing, restyled: everything restored takes its rules away.
        _ = try await here.evaluateJavaScript(Veiling.style(byHost: [:]), contentWorld: .page)
        let cleared = try await here.evaluateJavaScript(shown) as? String
        XCTAssertEqual(cleared, "block")
    }

    /// A site whose security policy limits styles turned a <style> element
    /// away: what was hidden stayed on the page while Eden said it was gone.
    func testASiteThatLimitsStylesStillLosesWhatIsHidden() async throws {
        let (web, _) = try await page("<p id='x'>X</p>",
                                      head: "<meta http-equiv='Content-Security-Policy' content=\"style-src 'none'\">")
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.rule("#x")), contentWorld: eden)
        let shown = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('x')).display") as? String
        XCTAssertEqual(shown, "none")
    }

    /// A page's own more particular `!important` rule no longer keeps a
    /// thing on screen; its own `style="… !important"` still can, and the
    /// check after hiding says so.
    func testAPagesOwnImportantRuleIsOutrankedAndAnInlineOneIsSeen() async throws {
        let (web, _) = try await page("""
            <style>#consent #banner { display: block !important; }</style>
            <div id='consent'><div id='banner'>B</div></div>
            <div id='stubborn' style='display: block !important'>S</div>
            """)
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.rule("#banner") + "\n" + Curtain.rule("#stubborn")),
                                             contentWorld: eden)
        let banner = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('banner')).display") as? String
        XCTAssertEqual(banner, "none")
        func shows(_ selector: String) async throws -> Bool? {
            try await web.callAsyncJavaScript(Veiling.stillShows, arguments: ["selector": selector], in: nil,
                                              contentWorld: eden) as? Bool
        }
        let gone = try await shows("#banner")
        let kept = try await shows("#stubborn")
        let nothing = try await shows("#nowhere")
        XCTAssertEqual(gone, false)
        XCTAssertEqual(kept, true)
        XCTAssertEqual(nothing, false, "nothing matching is not still there")
    }

    // MARK: - naming what was picked

    /// A class, a role or a label unique when picked named every thing
    /// wearing it on a later visit. What was picked is named by its place,
    /// with what it was, and only that thing is hidden later.
    func testAThingIsNamedByItsPlaceNotByAClassItSharesLater() async throws {
        let (web, heard) = try await page("""
            <div class='feed'><div class='promo' role='note' aria-label='Offer' style='height:60px'>Buy one get one free today</div>
            <div class='post' style='height:60px'>A post</div></div>
            """)
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "s"), contentWorld: eden)
        try await tapAt("document.querySelector('.promo')", in: web)
        guard case .offered(let offered) = heard.said.last else { return XCTFail("offered") }
        XCTAssertTrue(offered.selector.contains("nth-of-type"), offered.selector)
        XCTAssertNotEqual(offered.selector, "div.promo")
        XCTAssertNotNil(offered.likeness, "a thing named by its place comes with what it was")
        XCTAssertEqual(offered.family, "div.promo")

        // A later visit, with more promos above it: only the one picked goes.
        let css = Curtain.css(for: [Veil(offered)])
        let (later, _) = try await page("""
            <div class='feed'><div class='promo' id='first'>Another offer entirely</div>
            <div class='promo' id='second'>Buy one get one free today</div><div class='post'>A post</div></div>
            """)
        _ = try await later.evaluateJavaScript(Veiling.style(css), contentWorld: eden)
        let shown = try await later.evaluateJavaScript("""
            [].map.call(document.querySelectorAll('.feed > div'), function (d) { return getComputedStyle(d).display; }).join(',')
            """) as? String
        XCTAssertEqual(shown, "block,none,block", "the one alike, found among its kind, and nothing else")
    }

    /// A list built by script after the page loads put another thing at the
    /// place a hidden one was named by: it was hidden instead, and the hidden
    /// one came back. Only what is seen to be that thing is hidden, as the
    /// page changes.
    func testAListBuiltAfterLoadHidesOnlyWhatWasHidden() async throws {
        let veil = Veil(selector: "body > div:nth-of-type(1) > div.card:nth-of-type(2)", label: "Card", note: "",
                        date: Date(), likeness: "div\n\nSponsored fresh lemonade from the farm 2 for 3", family: "div.card")
        let (web, _) = try await page("<div id='list'></div>")
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        let display = """
            [].map.call(document.querySelectorAll('#list > div'), function (d) {
              return d.textContent.split(' ')[0] + ':' + getComputedStyle(d).display; }).join(',')
            """
        // Something else at its place: left alone.
        _ = try await web.evaluateJavaScript("""
            document.getElementById('list').innerHTML = "<div class='card'>Milk</div><div class='card'>Bread</div>";
            """)
        try await settle()
        var shown = try await web.evaluateJavaScript(display) as? String
        XCTAssertEqual(shown, "Milk:block,Bread:block")
        // It arrives, at another place: hidden there, as the page changes.
        _ = try await web.evaluateJavaScript("""
            document.getElementById('list').insertAdjacentHTML('beforeend', "<div class='card'>Sponsored fresh lemonade from the farm 2 for 3</div>");
            """)
        try await settle()
        shown = try await web.evaluateJavaScript(display) as? String
        XCTAssertEqual(shown, "Milk:block,Bread:block,Sponsored:none")
        // And at its own place, with a price changed: still it, three
        // quarters of its words the same.
        _ = try await web.evaluateJavaScript("""
            document.getElementById('list').innerHTML =
              "<div class='card'>Milk</div><div class='card'>Sponsored fresh lemonade from the farm 2 for 4</div>";
            """)
        try await settle()
        shown = try await web.evaluateJavaScript(display) as? String
        XCTAssertEqual(shown, "Milk:block,Sponsored:none")
        let target = try await web.evaluateJavaScript("document.querySelectorAll('\(veil.target)').length") as? Int
        XCTAssertEqual(target, 1, "its target finds it, for peeking and the check after hiding")
    }

    /// The same words with another picture are another thing: a card
    /// reading Shop now is not the one hidden for its picture.
    func testAnotherPictureIsAnotherThing() async throws {
        let veil = Veil(selector: "body > div:nth-of-type(1) > div.card:nth-of-type(1)", label: "Card", note: "",
                        date: Date(), likeness: "div\nhttps://shop.test/image?product=A\nShop now", family: "div.card")
        let (web, _) = try await page("<div id='list'><div class='card'><img src='https://shop.test/image?product=B'>Shop now</div></div>",
                                      at: URL(string: "https://shop.test/"))
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        var shown = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.card')).display") as? String
        XCTAssertEqual(shown, "block")
        _ = try await web.evaluateJavaScript("document.querySelector('.card img').setAttribute('src', 'https://shop.test/image?product=A')")
        try await settle()
        shown = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.card')).display") as? String
        XCTAssertEqual(shown, "none", "its own picture")
    }

    /// Responsive pictures count whole: two cards sharing a fallback and
    /// their words, whose srcset differs, however long, are two things.
    func testAResponsivePictureCountsWhole() async throws {
        let long = String(repeating: "x", count: 400)
        let (web, _) = try await page("""
            <div class='card' id='a'><img src='/f.png' srcset='/\(long)-a.png 1x, /\(long)-a@2x.png 2x'>Shop now</div>
            <div class='card' id='b'><picture><source srcset='/\(long)-b.webp'><img src='/f.png'></picture>Shop now</div>
            """)
        let same = try await web.evaluateJavaScript("""
            window.__officeLikeness(document.getElementById('a')) === window.__officeLikeness(document.getElementById('b'))
            """, contentWorld: eden) as? Bool
        XCTAssertEqual(same, false)
    }

    /// A picture is told by where it really is, and one gained or lost
    /// makes another thing: hero.jpg under /a/ and under /b/ are two, and a
    /// card with the same words and no picture is not the pictured one.
    func testAPictureIsWhereItReallyIsAndNoneIsNotOne() async throws {
        let (web, _) = try await page("""
            <div class='card' id='a'><img src='hero.jpg' srcset='hero-2x.jpg 2x'>Shop now</div>
            <div class='card' id='b'>Shop now</div>
            """, at: URL(string: "https://shop.test/a/"))
        let likeness = try await web.evaluateJavaScript("window.__officeLikeness(document.getElementById('a'))",
                                                        contentWorld: eden) as? String
        XCTAssertEqual(likeness, "div\nhttps://shop.test/a/hero.jpg https://shop.test/a/hero-2x.jpg 2x\nShop now")
        let veil = Veil(selector: "#b", label: "Card", note: "", date: Date(), likeness: likeness)
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        let shown = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('b')).display") as? String
        XCTAssertEqual(shown, "block", "the same words with no picture are another thing")
    }

    /// A page that moves its <base> moves its pictures with it: the hidden
    /// card, now showing another picture, is shown again.
    func testAPictureMovedByThePagesBaseIsAnotherThing() async throws {
        let (web, _) = try await page("<div class='card' id='a'><img src='hero.jpg'>Shop now</div>",
                                      head: "<base href='https://shop.test/product-a/'>")
        let likeness = try await web.evaluateJavaScript("window.__officeLikeness(document.getElementById('a'))",
                                                        contentWorld: eden) as? String
        let veil = Veil(selector: "#a", label: "Card", note: "", date: Date(), likeness: likeness)
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        var shown = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('a')).display") as? String
        XCTAssertEqual(shown, "none")
        _ = try await web.evaluateJavaScript("document.querySelector('base').href = 'https://shop.test/product-b/'")
        try await settle()
        shown = try await web.evaluateJavaScript("getComputedStyle(document.getElementById('a')).display") as? String
        XCTAssertEqual(shown, "block")
    }

    /// A card that is a link, reused by the page for another product with
    /// the same words, leads elsewhere and is another thing; a new click id
    /// in its query is the same card.
    func testALinkCardReusedForAnotherProductIsAnotherThing() async throws {
        let (web, _) = try await page("<a class='card' id='a' href='/product/a?click=1'>Shop now</a>",
                                      at: URL(string: "https://shop.test/"))
        let likeness = try await web.evaluateJavaScript("window.__officeLikeness(document.getElementById('a'))",
                                                        contentWorld: eden) as? String
        XCTAssertEqual(likeness, "a\nhttps://shop.test/product/a\nShop now")
        let veil = Veil(selector: "#a", label: "Card", note: "", date: Date(), likeness: likeness)
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        let display = "getComputedStyle(document.getElementById('a')).display"
        _ = try await web.evaluateJavaScript("document.getElementById('a').setAttribute('href', '/product/a?click=2')")
        try await settle()
        var shown = try await web.evaluateJavaScript(display) as? String
        XCTAssertEqual(shown, "none", "a new click id: the same card")
        _ = try await web.evaluateJavaScript("document.getElementById('a').setAttribute('href', '/product/b')")
        try await settle()
        shown = try await web.evaluateJavaScript(display) as? String
        XCTAssertEqual(shown, "inline", "another product: shown again")
    }

    /// A card the page reuses for another product, changing only the id its
    /// saved name reads, is shown again at once.
    func testACardReusedForAnotherProductIsShownAgain() async throws {
        let veil = Veil(selector: "div[data-product-id=\"A\"]", label: "Card", note: "", date: Date(),
                        likeness: "div\n\nLemonade")
        let (web, _) = try await page("<div class='card' data-product-id='A'>Lemonade</div>")
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        var shown = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.card')).display") as? String
        XCTAssertEqual(shown, "none")
        _ = try await web.evaluateJavaScript("document.querySelector('.card').setAttribute('data-product-id', 'B')")
        try await settle()
        shown = try await web.evaluateJavaScript("getComputedStyle(document.querySelector('.card')).display") as? String
        XCTAssertEqual(shown, "block")
    }

    /// Two things hidden one after the other can be named by the same place:
    /// each is its own, kept, listed and put back on its own.
    func testTwoThingsNamedByOnePlaceAreEachTheirOwn() throws {
        let curtain = Curtain(file: folder.appendingPathComponent("hidden.json"))
        let place = "body > div:nth-of-type(1)"
        let first = Veil(selector: place, label: "A", note: "", date: Date(), likeness: "div\n\nFirst card")
        let second = Veil(selector: place, label: "B", note: "", date: Date(), likeness: "div\n\nSecond card")
        curtain.hide(first, on: "shop.test")
        curtain.hide(second, on: "shop.test")
        XCTAssertEqual(curtain.veils(on: "shop.test").map(\.label), ["A", "B"])
        XCTAssertNotEqual(first.target, second.target)
        XCTAssertFalse(curtain.css(on: "shop.test", without: first.id).contains(first.target))
        XCTAssertTrue(curtain.css(on: "shop.test", without: first.id).contains(second.target))
        curtain.restore(first, on: "shop.test")
        XCTAssertEqual(curtain.veils(on: "shop.test").map(\.label), ["B"])
    }

    /// A thing that is checked but wasn't marked as itself still shows: the
    /// check after hiding falls back on its place.
    func testTheCheckAfterHidingSeesAnUnmarkedThing() async throws {
        let veil = Veil(selector: "#list > div:nth-of-type(1)", label: "A", note: "", date: Date(), likeness: "div\n\nSomething else")
        let (web, _) = try await page("<div id='list'><div>A card</div></div>")
        _ = try await web.evaluateJavaScript(Veiling.style(Curtain.css(for: [veil])), contentWorld: eden)
        let shows = try await web.callAsyncJavaScript(Veiling.stillShows, arguments: Veiling.stillShowsArguments(veil),
                                                      in: nil, contentWorld: eden) as? Bool
        XCTAssertEqual(shows, true)
    }

    /// With the pointer, ↑ outlines what holds the thing pointed at and ↓
    /// goes back in: the words of a banner, then the banner.
    func testArrowUpWidensWhatThePointerPicks() async throws {
        let (web, heard) = try await page("<div id='banner' style='padding:30px'><p id='words'>Cookies!</p></div>")
        _ = try await web.evaluateJavaScript(Veiling.on(touch: false), contentWorld: eden)
        _ = try await web.evaluateJavaScript("""
            var r = document.getElementById('words').getBoundingClientRect(), x = r.left + 5, y = r.top + 5;
            document.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: x, clientY: y }));
            function key(k) { document.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true })); }
            key('ArrowUp'); key('ArrowUp'); key('ArrowDown'); key('ArrowUp');
            document.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: x + 1, clientY: y }));
            document.getElementById('words').dispatchEvent(new PointerEvent('pointerdown', {
              bubbles: true, cancelable: true, clientX: x, clientY: y }));
            """, contentWorld: .page)
        try await settle()
        guard case .picked(let picked) = heard.said.last else { return XCTFail("picked") }
        XCTAssertEqual(picked.selector, "#banner", "up, never past the banner to the body, down and up again; still over the words, it stays")
    }

    func testATapOffersBiggerWidensHideHidesAndLinksStay() async throws {
        let (web, heard) = try await page("""
            <div id="card" style="padding:40px"><a id="link" href="https://example.com/away" style="display:block;height:60px">LINK</a></div>
            """)
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true), contentWorld: .world(name: "Eden"))
        _ = try await web.evaluateJavaScript("""
            var r = document.getElementById('link').getBoundingClientRect();
            document.getElementById('link').dispatchEvent(new MouseEvent('click', {
              bubbles: true, cancelable: true, clientX: r.left + 5, clientY: r.top + 5 }));
            """, contentWorld: .page)
        try await settle()
        XCTAssertEqual(heard.said.last, .offered(.init(selector: "#link", label: "LINK", note: heard.lastNote)))
        XCTAssertEqual(web.url?.host(), nil, "the tapped link went nowhere")

        _ = try await web.evaluateJavaScript(Veiling.widen, contentWorld: .world(name: "Eden"))
        try await settle()
        guard case .offered(let wider) = heard.said.last else { return XCTFail("widened, offered again") }
        XCTAssertEqual(wider.selector, "#card")

        _ = try await web.evaluateJavaScript(Veiling.confirm, contentWorld: .world(name: "Eden"))
        try await settle()
        guard case .picked(let picked) = heard.said.last else { return XCTFail("confirmed, picked") }
        XCTAssertEqual(picked.selector, "#card")

        _ = try await web.evaluateJavaScript(Veiling.off(), contentWorld: .world(name: "Eden"))
        try await settle()
        XCTAssertEqual(heard.said.last, .ended)
    }

    func testWhatAPageSaysCarriesItsSessionAndAnOldOneCannotEndANewOne() async throws {
        let (web, heard) = try await page("<div id='a' style='height:80px'>A</div>")
        let eden = WKContentWorld.world(name: "Eden")
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "one"), contentWorld: eden)
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "two"), contentWorld: eden)
        _ = try await web.evaluateJavaScript(Veiling.off(session: "one"), contentWorld: eden)
        try await settle()
        XCTAssertTrue(heard.said.isEmpty, "begun again, nothing said; the old session's off ignored")
        try await tap("a", in: web)
        XCTAssertEqual(heard.sessions.last, "two")
        _ = try await web.evaluateJavaScript(Veiling.off(session: "two"), contentWorld: eden)
        try await settle()
        XCTAssertEqual(heard.said.last, .ended)
        XCTAssertEqual(heard.sessions.last, "two")
    }

    func testAFrameIsCoveredWhereverItGoesAndUncoveredWhenHidden() async throws {
        let (web, heard) = try await page("""
            <div id="spacer" style="height:10px"></div><iframe id="f" style="width:200px;height:100px;border:0"></iframe>
            """)
        let eden = WKContentWorld.world(name: "Eden")
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "s"), contentWorld: eden)
        let covered = "(function(){var f=document.getElementById('f').getBoundingClientRect();" +
            "var e=document.elementFromPoint(f.left+5,f.top+5);return !!e && e!==document.getElementById('f');})()"
        var over = try await web.evaluateJavaScript(covered) as? Bool
        XCTAssertEqual(over, true, "the frame is under a cover")
        _ = try await web.evaluateJavaScript("document.getElementById('spacer').style.height='300px'")
        try await settle()
        over = try await web.evaluateJavaScript(covered) as? Bool
        XCTAssertEqual(over, true, "the cover followed the frame down the page")
        _ = try await web.evaluateJavaScript("document.getElementById('spacer').textContent = 'one\\ntwo\\nthree'; " +
                                             "document.getElementById('spacer').style.cssText = 'white-space:pre'")
        _ = try await web.evaluateJavaScript("document.getElementById('spacer').firstChild.data += '\\nfour\\nfive'")
        try await settle()
        over = try await web.evaluateJavaScript(covered) as? Bool
        XCTAssertEqual(over, true, "and again when only text above it changed")
        try await tap("f", in: web)
        guard case .offered(let offered) = heard.said.last else { return XCTFail("the frame offered") }
        XCTAssertEqual(offered.selector, "#f")
        _ = try await web.evaluateJavaScript(Veiling.style("#f { display: none !important; }"), contentWorld: eden)
        try await settle()
        let left = try await web.evaluateJavaScript(
            "Array.prototype.filter.call(document.documentElement.children, function (c) { return c.style.zIndex === '2147483645'; }).length") as? Int
        XCTAssertEqual(left, 0, "a hidden frame keeps no cover")
    }

    func testWhatLeavesThePageAfterBeingOfferedIsNeverHidden() async throws {
        let (web, heard) = try await page("<div><div id='banner' style='height:60px'>BANNER</div></div>")
        let eden = WKContentWorld.world(name: "Eden")
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "s"), contentWorld: eden)
        try await tap("banner", in: web)
        guard case .offered(let offered) = heard.said.last else { return XCTFail("offered") }
        XCTAssertEqual(offered.selector, "#banner")
        _ = try await web.evaluateJavaScript("document.getElementById('banner').remove()")
        _ = try await web.evaluateJavaScript(Veiling.confirm, contentWorld: eden)
        try await settle()
        XCTAssertEqual(heard.said.last, .withdrawn, "not a rule for every div")
        XCTAssertFalse(heard.said.contains { if case .picked = $0 { true } else { false } })

        // Nor widened from: there is nothing left to widen.
        _ = try await web.evaluateJavaScript("document.body.insertAdjacentHTML('beforeend', \"<div id='ad' style='height:60px'>AD</div>\")")
        try await tap("ad", in: web)
        _ = try await web.evaluateJavaScript("document.getElementById('ad').remove()")
        _ = try await web.evaluateJavaScript(Veiling.widen, contentWorld: eden)
        try await settle()
        XCTAssertEqual(heard.said.last, .withdrawn)
    }

    func testATapOnSomethingOverAFrameOffersThatThing() async throws {
        let (web, heard) = try await page("""
            <iframe id="video" style="width:300px;height:200px;border:0"></iframe>
            <div id="banner" style="position:absolute;left:0;top:0;width:300px;height:50px;z-index:10;background:#eee">BANNER</div>
            """)
        _ = try await web.evaluateJavaScript(Veiling.on(touch: true, session: "s"), contentWorld: .world(name: "Eden"))
        try await tap("banner", in: web)
        guard case .offered(let banner) = heard.said.last else { return XCTFail("offered") }
        XCTAssertEqual(banner.selector, "#banner", "what is on top, not the frame under it")
        _ = try await web.evaluateJavaScript("""
            var r = document.getElementById('video').getBoundingClientRect();
            var x = r.left + r.width / 2, y = r.bottom - 20;
            document.elementFromPoint(x, y).dispatchEvent(new MouseEvent('click', {
              bubbles: true, cancelable: true, clientX: x, clientY: y }));
            """, contentWorld: .page)
        try await settle()
        guard case .offered(let video) = heard.said.last else { return XCTFail("offered") }
        XCTAssertEqual(video.selector, "#video", "and the frame where nothing lies over it")
    }

    // MARK: - helpers

    /// What the relay heard, in order.
    private final class Heard {
        var said: [VeilMessage] = []
        var sessions: [String?] = []
        var lastNote: String {
            if case .offered(let choice)? = said.last { return choice.note }
            return ""
        }
    }

    private let eden = WKContentWorld.world(name: "Eden")

    private func page(_ body: String, at address: URL? = nil, head: String = "") async throws -> (WKWebView, Heard) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let relay = VeilRelay()
        let heard = Heard()
        relay.received = { said, origin in heard.said.append(said); heard.sessions.append(origin.session) }
        configuration.userContentController.add(relay, contentWorld: .world(name: "Eden"), name: VeilRelay.name)
        configuration.userContentController.addUserScript(WKUserScript(source: Veiling.picker, injectionTime: .atDocumentStart,
                                                                       forMainFrameOnly: true, in: .world(name: "Eden")))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: configuration)
        let loaded = Loaded()
        holding += [relay, loaded]
        web.navigationDelegate = loaded
        web.loadHTMLString("<!doctype html><meta name=viewport content='width=device-width'>\(head)<body>\(body)</body>",
                           baseURL: address)
        try await loaded.wait()
        return (web, heard)
    }

    /// A click at the middle of the element `id`, as a tap ends.
    private func tap(_ id: String, in web: WKWebView) async throws {
        _ = try await web.evaluateJavaScript("""
            var r = document.getElementById('\(id)').getBoundingClientRect();
            var x = r.left + r.width / 2, y = r.top + r.height / 2;
            document.elementFromPoint(x, y).dispatchEvent(new MouseEvent('click', {
              bubbles: true, cancelable: true, clientX: x, clientY: y }));
            """, contentWorld: .page)
        try await settle()
    }

    /// A click at the middle of what `element` finds, as a tap ends.
    private func tapAt(_ element: String, in web: WKWebView) async throws {
        _ = try await web.evaluateJavaScript("""
            var r = (\(element)).getBoundingClientRect();
            var x = r.left + r.width / 2, y = r.top + r.height / 2;
            document.elementFromPoint(x, y).dispatchEvent(new MouseEvent('click', {
              bubbles: true, cancelable: true, clientX: x, clientY: y }));
            """, contentWorld: .page)
        try await settle()
    }

    /// Messages from the page arrive a turn later.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 150_000_000)
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false

        func wait() async throws {
            if done { return }
            try await withCheckedThrowingContinuation { self.continuation = $0 }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            done = true
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
