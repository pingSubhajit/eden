import EdenCore
import XCTest
@testable import Eden

/// RSS, Atom, discovery, local storage and layout. No network requests.
final class LiveFoldersTests: XCTestCase {
    private var base: URL {
        get throws { try XCTUnwrap(URL(string: "https://blog.example/feeds/main.xml")) }
    }

    private func read(_ xml: String) throws -> Feed.Read {
        try XCTUnwrap(Feed.parse(Data(xml.utf8), url: base))
    }

    // MARK: - reading

    func testRSSReadsTitlesLinksAndTheFeedsName() throws {
        let read = try read("""
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel>
          <title>A Blog</title><link>https://blog.example/</link>
          <item><title>First post</title><link>https://blog.example/1</link></item>
          <item><title>Second post</title><link>https://blog.example/2</link></item>
        </channel></rss>
        """)
        XCTAssertEqual(read.title, "A Blog")
        XCTAssertEqual(read.feed, try base)
        XCTAssertEqual(read.items.map(\.title), ["First post", "Second post"])
        XCTAssertEqual(read.items.map(\.link.absoluteString), ["https://blog.example/1", "https://blog.example/2"])
    }

    func testCDATAAndEntitiesReadAsText() throws {
        let read = try read("""
        <rss version="2.0"><channel><title>Tom &amp; Jerry&#8217;s</title>
          <item><title><![CDATA[Cats <b>&</b> dogs]]></title><link>https://x.example/a</link></item>
          <item><title>Fish &amp;amp; chips &#x2014; again</title><link>https://x.example/b</link></item>
          <item><title>  spread
              over lines  </title><link>https://x.example/c</link></item>
        </channel></rss>
        """)
        XCTAssertEqual(read.title, "Tom & Jerry’s")
        XCTAssertEqual(read.items.map(\.title), ["Cats <b>&</b> dogs", "Fish & chips — again", "spread over lines"])
    }

    func testAPostWithNoTitleIsCalledWhereItGoesAndOneWithNoLinkIsLeftOut() throws {
        let read = try read("""
        <rss version="2.0"><channel><title>T</title>
          <item><link>https://x.example/notes/7</link></item>
          <item><title>Nowhere</title></item>
          <item><title>By guid</title><guid>https://x.example/g</guid></item>
          <item><title>Not a link</title><guid isPermaLink="false">tag:x,1</guid></item>
        </channel></rss>
        """)
        XCTAssertEqual(read.items.map(\.title), ["x.example/notes/7", "By guid"])
    }

    func testRelativeLinksAreReadAgainstTheFeedAndOnlyWebOnesKept() throws {
        let read = try read("""
        <rss version="2.0"><channel><title>T</title>
          <item><title>Root</title><link>/posts/1</link></item>
          <item><title>Beside</title><link>two.html</link></item>
          <item><title>Script</title><link>javascript:alert(1)</link></item>
        </channel></rss>
        """)
        XCTAssertEqual(read.items.map(\.link.absoluteString), ["https://blog.example/posts/1", "https://blog.example/feeds/two.html"])
    }

    func testXMLBaseIsInheritedAndScopedToItsElement() throws {
        let atom = try read("""
        <feed xmlns="http://www.w3.org/2005/Atom" xml:base="https://site.example/blog/">
          <entry xml:base="news/"><link xml:base="week/" href="one"/></entry>
          <entry><link href="two"/></entry>
        </feed>
        """)
        XCTAssertEqual(atom.items.map(\.link.absoluteString), [
            "https://site.example/blog/news/week/one", "https://site.example/blog/two"
        ])
        XCTAssertEqual(atom.feed, try base)
        let rss = try read("""
        <rss><channel xml:base="../">
          <item><link xml:base="updates/">one</link></item>
          <item><guid>two</guid></item>
        </channel></rss>
        """)
        XCTAssertEqual(rss.items.map(\.link.absoluteString), [
            "https://blog.example/updates/one", "https://blog.example/two"
        ])
    }

    func testRedirectsResolvePostsAtTheFinalAddressWithoutReplacingTheSubscription() throws {
        let xml = """
        <feed><entry><link href="post"/></entry><entry><link href=""/></entry>
          <entry><link href="https://name@blog.example/secret"/></entry></feed>
        """
        let final = try XCTUnwrap(URL(string: "https://cdn.example/posts/rss"))
        let parsed = try XCTUnwrap(Feed.parse(Data(xml.utf8), url: base, base: final))
        XCTAssertEqual(parsed.feed, try base)
        XCTAssertEqual(parsed.items.map(\.link.absoluteString), ["https://cdn.example/posts/post"])
        XCTAssertNil(try Feed.parse(Data(repeating: 0, count: Feed.maxBytes + 1), url: base))
    }

    func testAtomReadsTheAlternateLinkAndHTMLTitles() throws {
        let read = try read("""
        <?xml version="1.0" encoding="utf-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title type="text">Releases from owner/repo</title>
          <link rel="self" href="https://code.example/owner/repo/releases.atom"/>
          <entry>
            <title type="html">v1.2 &lt;em&gt;stable&lt;/em&gt;</title>
            <link rel="self" href="https://api.example/entries/1"/>
            <link rel="alternate" type="text/html" href="/owner/repo/releases/tag/v1.2"/>
            <source><title>Not this one</title></source>
          </entry>
          <entry><title>No rel</title><link href="https://x.example/norel"/></entry>
          <entry><title>Only self</title><link rel="self" href="https://x.example/self"/></entry>
        </feed>
        """)
        XCTAssertEqual(read.title, "Releases from owner/repo")
        XCTAssertEqual(read.items.map(\.title), ["v1.2 stable", "No rel"])
        XCTAssertEqual(read.items.first?.link.absoluteString, "https://blog.example/owner/repo/releases/tag/v1.2")
    }

    func testRSS1IsAFeedToo() throws {
        let read = try read("""
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/">
          <channel><title>Old School</title></channel>
          <item><title>One</title><link>https://x.example/1</link></item>
        </rdf:RDF>
        """)
        XCTAssertEqual(read.title, "Old School")
        XCTAssertEqual(read.items.map(\.title), ["One"])
    }

    func testAFeedWithNoNameIsCalledByItsSite() throws {
        let read = try read(#"<rss version="2.0"><channel><item><title>A</title><link>https://x.example/a</link></item></channel></rss>"#)
        XCTAssertEqual(read.title, "blog.example")
    }

    func testAtMostTwelveAndNoRepeats() throws {
        let items = (1...50).map { "<item><title>P\($0)</title><link>https://x.example/\($0 <= 25 ? 1 : $0)</link></item>" }.joined()
        let read = try read("<rss version=\"2.0\"><channel><title>T</title>\(items)</channel></rss>")
        XCTAssertEqual(read.items.count, LiveFolders.most)
        XCTAssertEqual(read.items.prefix(2).map(\.title), ["P1", "P26"])
    }

    func testAPageOrBrokenXMLIsNoFeedButKeepsWhatWasRead() throws {
        XCTAssertNil(try Feed.parse(Data("<!doctype html><html><head><title>x</title></head></html>".utf8), url: base))
        XCTAssertNil(try Feed.parse(Data("not xml at all".utf8), url: base))
        let broken = try read("<rss version=\"2.0\"><channel><title>T</title><item><title>Kept</title><link>https://x.example/k</link></item><item><title>Bad &nbsp; entity")
        XCTAssertEqual(broken.items.map(\.title), ["Kept"])
    }

    // MARK: - finding a page's feed

    func testAPagesFeedIsFoundFromItsAlternateLink() throws {
        let page = try XCTUnwrap(URL(string: "https://site.example/blog/"))
        let html = """
        <!doctype html><html><head>
        <link rel="stylesheet" href="/s.css">
        <link rel="alternate" type="application/json" href="/feed.json">
        <LINK REL='alternate' TYPE='application/atom+xml' TITLE='Atom' HREF='atom.xml?a=1&amp;b=2'>
        <link rel="alternate" type="application/rss+xml" href="/rss.xml">
        </head></html>
        """
        XCTAssertEqual(Feed.discover(Data(html.utf8), page: page)?.absoluteString, "https://site.example/blog/atom.xml?a=1&b=2")
        XCTAssertNil(Feed.discover(Data("<html><link rel=alternate type=application/rss+xml href=\"javascript:x\"></html>".utf8), page: page))
        XCTAssertNil(Feed.discover(Data("<html><head></head></html>".utf8), page: page))
    }

    func testWhatIsTypedIsAWebAddressOrNothing() {
        XCTAssertEqual(Feed.address("example.com/feed")?.absoluteString, "https://example.com/feed")
        XCTAssertEqual(Feed.address("  http://example.com/rss  ")?.absoluteString, "http://example.com/rss")
        XCTAssertNil(Feed.address("file:///etc/passwd"))
        XCTAssertNil(Feed.address("javascript:alert(1)"))
        XCTAssertNil(Feed.address("https://name@example.com/feed"))
        XCTAssertNil(Feed.address("http:///feed"))
        XCTAssertNil(Feed.address("two words"))
        XCTAssertNil(Feed.address(""))
    }

    func testARefetchKeepsEachPostsIDByLink() throws {
        let old = [FeedItem(id: UUID(), title: "A", link: try XCTUnwrap(URL(string: "https://x.example/a")))]
        let fresh = [FeedItem(id: UUID(), title: "B", link: try XCTUnwrap(URL(string: "https://x.example/b"))),
                     FeedItem(id: UUID(), title: "A", link: try XCTUnwrap(URL(string: "https://x.example/a")))]
        let kept = Feed.keepingIDs(fresh, from: old)
        XCTAssertEqual(kept[1], old[0])
        XCTAssertEqual(kept[0], fresh[0])
    }

    // MARK: - what stays on this Mac

    private func liveFolder(_ name: String = "News") throws -> TabGroup {
        let post = FeedItem(id: UUID(), title: "Post", link: try XCTUnwrap(URL(string: "https://blog.example/post")))
        return TabGroup(id: UUID(), name: name, collapsed: false, feed: try base, items: [post])
    }

    func testOnlyTheKeptGroupsFileCarriesFeedsAndPosts() throws {
        let space = UUID(), live = try liveFolder()
        let plain = TabGroup(id: UUID(), name: "Work", collapsed: true)
        let stored = KeptGroupsFile.Read(bySpace: [space: [live, plain]])
        let data = try XCTUnwrap(KeptGroupsFile.encode(stored))
        XCTAssertEqual(KeptGroupsFile.decode(data), stored)
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]])
        let fields = try XCTUnwrap(top[space.uuidString]?.last)
        XCTAssertEqual(Set(fields.keys), ["id", "name", "collapsed"])
        let record = try XCTUnwrap(top[space.uuidString]?.first)
        let raw = try JSONSerialization.data(withJSONObject: record)
        // The same keys in an incoming session or layout confer no subscription.
        let other = try JSONDecoder().decode(TabGroup.self, from: raw)
        XCTAssertFalse(other.isLive)
        XCTAssertNil(other.items)
        let encoded = try JSONEncoder().encode(live)
        XCTAssertEqual(try JSONDecoder().decode(TabGroup.self, from: encoded), other)
    }

    func testBrokenPostsLeaveTheFeedAndInvalidAddressesCannotOpen() throws {
        let space = UUID()
        let json = """
        {"\(space.uuidString)":[
            {"id":"\(UUID())","name":"A","feed":"https://blog.example/f","items":[{"title":3}]},
            {"id":"\(UUID())","name":"B","feed":"file:///feed"},
            {"id":"\(UUID())","name":"C","feed":"https://blog.example/f",
             "items":[{"id":"\(UUID())","title":"Bad","link":"javascript:bad()"}]}
        ]}
        """
        let groups = try XCTUnwrap(KeptGroupsFile.decode(Data(json.utf8))?.bySpace[space])
        XCTAssertEqual(groups.map(\.isLive), [true, false, true])
        XCTAssertNil(groups.first?.items)
        XCTAssertEqual(groups.last?.items, [])
    }

    func testLiveFoldersFollowSurvivingNeighboursThroughMerge() throws {
        let a = TabGroup(id: UUID(), name: "A", collapsed: false)
        let b = TabGroup(id: UUID(), name: "B", collapsed: false)
        let one = try liveFolder(), two = try liveFolder("Two"), three = try liveFolder("Three")
        let local = [one, a, two, three, b]
        let stale = TabGroup(id: two.id, name: "Stale", collapsed: true)
        XCTAssertEqual(KeptGroupsFile.keepingLive(local, among: [b, stale, a]), [one, b, a, two, three])
        XCTAssertEqual(KeptGroupsFile.keepingLive(local, among: []), [one, two, three])
        XCTAssertEqual(KeptGroupsFile.keepingLive([], among: [a, one]), [a])
    }

    func testPartialRecoveryNeverReinstatesDeletedOrMovedSubscriptions() throws {
        let current = UUID(), damaged = UUID(), empty = UUID()
        let moved = try liveFolder(), lost = try liveFolder("Lost"), deleted = try liveFolder("Deleted")
        let local = KeptGroupsFile.Read(bySpace: [current: [moved]], unreadable: [damaged])
        let restored = local.recoveringLive(from: [damaged: [moved, lost], empty: [deleted]])
        XCTAssertEqual(restored, [current: [moved], damaged: [lost]])
    }

    func testPortableLayoutsLeaveOutLiveFolders() throws {
        let live = try liveFolder("Local News")
        let plain = TabGroup(id: UUID(), name: "Work", collapsed: true)
        let data = try XCTUnwrap(KeptGroupsFile.encode(.init(bySpace: [Space.firstID: [live, plain]])))
        let archive = try LayoutArchive.capture(files: [
            "spaces.json": SpacesFile.encode([Space.first()]), KeptGroupsFile.name: data,
        ])
        let text = String(decoding: try JSONEncoder().encode(archive), as: UTF8.self)
        XCTAssertTrue(text.contains("Work"))
        for local in ["Local News", live.id.uuidString, "blog.example", "Post"] {
            XCTAssertFalse(text.contains(local), local)
        }
    }

    // MARK: - the column

    func testPostsFoldAwayAndTakeNoPins() throws {
        var live = try liveFolder()
        let post = try XCTUnwrap(live.items?.first)
        let pin = UUID()
        let items = ColumnTree.items([pin], group: { _ in live.id }, groups: [live], keepingEmpty: true)
        let lines = ColumnTree.lines(items)
        XCTAssertEqual(lines, [.heading(live), .item(post, folder: live.id), .tab(pin, group: nil)])
        let metrics = ColumnMetrics(row: 28, heading: 22, gap: 2, inset: 3, line: 18)
        let laid = ColumnLayout<UUID>(.init(kept: items, line: true), metrics: metrics, width: 200, id: { $0 })
        XCTAssertEqual(laid.keptLines, lines)
        XCTAssertEqual(laid.frame(ofRow: pin)?.minY, 60)
        XCTAssertNil(laid.frame(ofRow: post.id))
        for y: CGFloat in [10, 40] {
            XCTAssertEqual(laid.aim(for: .tab(pin), from: ColumnRun(area: .kept),
                                    at: CGPoint(x: 100, y: y), holding: nil) { _ in true }, .refused)
        }
        live.collapsed = true
        let folded: [ColumnItem<UUID>] = [.group(live, []), .tab(pin)]
        let closed = ColumnLayout<UUID>(.init(kept: folded, line: true), metrics: metrics, width: 200, id: { $0 })
        XCTAssertEqual(closed.keptLines, [.heading(live), .tab(pin, group: nil)])
        XCTAssertEqual(ColumnTree.lines(folded), closed.keptLines)
        XCTAssertEqual(closed.frame(ofRow: pin)?.minY, 30)
    }

    func testImportNeverFillsALiveFolderWithTheSameName() throws {
        let live = try liveFolder("Reading")
        let item = ArcSidebar.Item(title: "Page", url: try base)
        let imported = ColumnTree.fromArc([.folder(.init(title: "Reading", items: [.item(item)]))], into: [live])
        XCTAssertEqual(imported.groups.count, 2)
        XCTAssertNotEqual(imported.pages.first?.group, live.id)
        XCTAssertEqual(ColumnTree.withoutEmpty([live], keeping: [], pins: []), [live])
    }
}
