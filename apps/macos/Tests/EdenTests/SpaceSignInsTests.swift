import AppKit
import EdenCore
import WebKit
import XCTest
@testable import Eden

@MainActor
final class SpaceSignInsTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "space-sign-ins-\(getpid())", 1)
        super.setUp()
    }

    func testClearTakesOnlyTheSpacesOwnCookiesAndSleepingSession() async throws {
        _ = NSApplication.shared
        let before = Spaces.read()
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        Spaces.write(before + [work])
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        defer {
            browser.closeAll()
            Spaces.write(before)
            Spaces.erase(work.id)
        }
        let home = Profiles.store(Profile.personalID)
        let own = Spaces.store(for: work.id)
        await withCheckedContinuation { ready in
            SessionCookies.shared.whenRestored(own) { ready.resume() }
        }
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: ".space.example", .name: UUID().uuidString, .value: "example", .path: "/",
        ]))
        await home.httpCookieStore.setCookie(cookie)
        await own.httpCookieStore.setCookie(cookie)
        await SessionCookies.shared.flush()
        let saved = Store.file("Session cookies").appendingPathComponent(work.id.uuidString + ".sealed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))

        let tab = Tab(space: work.id)
        let address = try XCTUnwrap(URL(string: "https://space.example/work"))
        tab.restore(url: address, title: "Work")
        let shy = Tab(shy: true)
        let privateStore = shy.store
        browser.parked[work.id] = Parked(tabs: [tab, shy], active: tab.id)
        KeptSession.remember("[]", for: tab, in: browser)
        XCTAssertNotNil(KeptSession.script(for: tab))
        await browser.setSpaceSignIns(work.id, to: .clear)
        await SessionCookies.shared.flush()
        let left = await own.httpCookieStore.allCookies()
        let shared = await home.httpCookieStore.allCookies()
        await home.httpCookieStore.deleteCookie(cookie)
        await SessionCookies.shared.flush()
        XCTAssertFalse(left.contains { $0.name == cookie.name })
        XCTAssertTrue(shared.contains { $0.name == cookie.name })
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
        XCTAssertNil(KeptSession.script(for: tab))
        XCTAssertEqual(tab.pending, address)
        XCTAssertFalse(tab.store === own)
        XCTAssertNotEqual(tab.store.identifier, own.identifier)
        XCTAssertEqual(tab.store.identifier, Spaces.ownStoreID(for: work.id))
        XCTAssertTrue(tab.store === Spaces.store(for: work.id))
        // A response from the discarded page can still arrive after the wipe.
        await own.httpCookieStore.setCookie(cookie)
        let fresh = await tab.store.httpCookieStore.allCookies()
        XCTAssertFalse(fresh.contains { $0.name == cookie.name })
        await own.httpCookieStore.deleteCookie(cookie)
        XCTAssertTrue(shy.store === privateStore)
        XCTAssertTrue(Spaces.ownsStore(work.id))
    }

    func testClearReplacesRunningViewsAndForgetsBothPicturesAndLateCaptures() async throws {
        _ = NSApplication.shared
        let before = Spaces.read()
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        Spaces.write(before + [work])
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        defer {
            browser.closeAll()
            Spaces.write(before)
            Spaces.erase(work.id)
        }

        let tab = Tab(space: work.id)
        let page = try XCTUnwrap(URL(string: "https://work.example/"))
        let oldWeb = tab.web
        tab.setAddressOptimistically(page)
        browser.parked[work.id] = Parked(tabs: [tab], active: tab.id)
        let oldID = try XCTUnwrap(tab.store.identifier)
        let caches = [PagePictures.shared, PagePictures.covers]
        let tickets = caches.map { $0.ticket() }
        for (cache, ticket) in zip(caches, tickets) {
            cache.keep(Data([1]), for: page, store: oldID, ticket: ticket)
            await cache.settled()
            XCTAssertTrue(cache.has(page, store: oldID))
        }

        await browser.setSpaceSignIns(work.id, to: .clear)
        XCTAssertNil(tab.built, "a parked page must let go of its signed-in view")
        XCTAssertNotEqual(tab.store.identifier, oldWeb.configuration.websiteDataStore.identifier)
        let freshID = try XCTUnwrap(tab.store.identifier)
        for (cache, ticket) in zip(caches, tickets) {
            cache.keep(Data([2]), for: page, store: oldID, ticket: ticket)
            await cache.settled()
            let afterRestart = PagePictures(folder: cache.folder)
            XCTAssertFalse(afterRestart.has(page, store: oldID))
            XCTAssertFalse(afterRestart.has(page, store: freshID))
        }
        XCTAssertFalse(tab.hasPreview)
        await browser.setSpaceSignIns(work.id, to: .clear)
        XCTAssertNotEqual(tab.store.identifier, freshID)
        XCTAssertNotEqual(tab.store.identifier, oldID)
    }

    func testChangingSharingRehomesParkedTabsAndLeavesSyncAgreementAlone() async throws {
        _ = NSApplication.shared
        let before = Spaces.read()
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: true)
        let agreed = SyncItems.spaces([work])
        Spaces.write(before + [work])
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        defer {
            browser.closeAll()
            Spaces.write(before)
            Spaces.erase(work.id)
        }
        let tab = Tab(space: work.id)
        browser.parked[work.id] = Parked(tabs: [tab], active: tab.id)
        let shared = tab.store.identifier
        var entry = Session.Entry(url: "https://space.example/", title: "Closed")
        entry.keepsake = Browser.Keepsake(state: "saved state")
        browser.record.rows[work.id.uuidString] = Session.Shape(tabs: [entry], active: 0)
        await browser.setSpaceSignIns(Space.firstID, to: .separate)
        await browser.setSpaceSignIns(work.id, to: .clear)
        XCTAssertFalse(Spaces.ownsStore(Space.firstID))
        XCTAssertFalse(Spaces.ownsStore(work.id))

        await browser.setSpaceSignIns(work.id, to: .separate)
        XCTAssertNotEqual(tab.store.identifier, work.id)
        XCTAssertEqual(tab.store.identifier, Spaces.ownStoreID(for: work.id))
        let closed = try XCTUnwrap(browser.record.rows[work.id.uuidString]?.tabs.first)
        XCTAssertNil(closed.keepsake)
        let saved = try XCTUnwrap(Spaces.read().first { $0.id == work.id })
        XCTAssertEqual(saved.sharesSignIns, false)
        XCTAssertEqual(SyncItems.spaces([saved], base: agreed), agreed)
        await browser.setSpaceSignIns(work.id, to: .share)
        XCTAssertEqual(tab.store.identifier, shared)
        XCTAssertEqual(Spaces.read().first { $0.id == work.id }?.sharesSignIns, true)
    }
}
