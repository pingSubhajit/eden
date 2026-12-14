import EdenCore
import Foundation
import WebKit

// Clear Site Data and Reload…, in the site's controls' “…” menu: everything
// the site in front keeps in its space's store let go of, and the page
// loaded afresh. Cookies, the cache, local and session storage, IndexedDB,
// service workers and the copies they keep in Cache Storage all go at once,
// so a site that has got itself into a bad state starts over as on a first
// visit. Its session cookies kept for the next launch (SessionCookies) go
// from their file too, or the sign-in would come back at the next start.
// It takes the place of clearing the cookies or the cache alone: cookies
// gone with the storage left behind signed you out of half a site, and
// Reload Page From Origin already loads a page without its cache.

@MainActor
enum SiteDataClear {
    static let title = "Clear Site Data and Reload…"

    /// The site behind `address`, as WebKit groups a store's data: its
    /// registrable domain, or an address as it is. Nil for anything but a
    /// web page, which keeps nothing of its own in the store.
    static func site(of address: URL?) -> String? {
        guard let address, let scheme = address.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = address.host(percentEncoded: false), !host.isEmpty else { return nil }
        return domain(host)
    }

    /// Whether `host`, a data record's name or a cookie's domain, is the
    /// site's: every name under its registrable domain, as WebKit clears
    /// a record for all of them at once.
    static func includes(_ host: String, in site: String) -> Bool {
        domain(host) == site
    }

    private static func domain(_ host: String) -> String {
        let ascii = Hosts.ascii(host).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return Hosts.isAddress(ascii) ? ascii : Vault.registrable(ascii)
    }

    /// Everything `site` keeps in `store`, its kept session cookies with it.
    /// False when those couldn't be taken from their file.
    @discardableResult
    static func clear(_ site: String, in store: WKWebsiteDataStore) async -> Bool {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        return await SessionCookies.shared.clearing(store, matching: { includes($0, in: site) }) {
            let records = await store.dataRecords(ofTypes: types).filter { includes($0.displayName, in: site) }
            guard !records.isEmpty else { return }
            await store.removeData(ofTypes: types, for: records)
        }
    }
}

extension Browser {
    /// Asked first, with Return on Cancel, since it can't be undone: it
    /// signs you out of the site in every tab of the space, and takes what
    /// its pages kept but never sent. Then cleared in the store the tab's
    /// page uses, and the tab loaded again, if it is still on the site.
    func clearSiteAndReload(_ tab: Tab) {
        guard let address = tab.pageAddress, let site = SiteDataClear.site(of: address) else { return }
        let store = tab.built?.configuration.websiteDataStore ?? Spaces.store(for: spaceID)
        let name = SiteName.of(address)
        Ask.sure(
            "Clear Data for \(name)?",
            detail: "Its cookies, storage and cached files are cleared from this space, and the page loads again. You'll be signed out of \(name) in every tab of this space, and anything not yet saved on it may be lost.",
            confirm: "Clear and Reload",
            returnCancels: true
        ) { [weak self, weak tab] in
            Task { @MainActor in
                let kept = await SiteDataClear.clear(site, in: store)
                if let tab, SiteDataClear.site(of: tab.pageAddress) == site { tab.reload(fromOrigin: true) }
                // Said when the copy kept for the next launch couldn't be
                // changed: the sign-in may come back then.
                if kept {
                    self?.announce("Data cleared for \(name)", look: .done)
                } else {
                    self?.announce("Data cleared for \(name), but its sign-in may come back at the next launch", look: .problem)
                }
            }
        }
    }
}
