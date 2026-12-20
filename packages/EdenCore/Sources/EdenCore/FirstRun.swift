import Foundation

/// Finishing setup travels with the account. Seeing this device's greeting,
/// and dismissing its offers, belong to this device alone.
public enum FirstRun {
    public static let seen = "welcome.seen"
    public static let guideOffer = "welcome.guideOffer"
    public static let defaultOffer = "welcome.defaultOffer"
    public static let completion = "set:welcome.finished"

    /// A device that hasn't finished must never undo another one's setup.
    public static func record(finished: Bool, agreed: [String: String], in items: inout [String: String]) {
        if finished || known(agreed) { items[completion] = SyncMerge.text(true) }
    }

    public static func known(_ live: [String: String]) -> Bool {
        live[completion].flatMap { SyncMerge.value(Bool.self, $0) } == true
    }

    public enum Exit {
        case skip, finished, newTab, resume(Elsewhere.Offer)
    }

    public static func resume(from devices: [DeviceTabs], now: Double = Date().timeIntervalSince1970) -> Elsewhere.Offer? {
        guard let offer = Elsewhere.continuing(from: devices, now: now, frontHere: nil),
              Continuity.page(URL(string: offer.page.url)) != nil else { return nil }
        return offer
    }

    public enum Guides { case none, foreground, background }

    /// Opening Eden from a link keeps that page in front of the guide.
    public static func guides(_ exit: Exit, replay: Bool, hasPage: Bool) -> Guides {
        guard case .finished = exit, !replay else { return .none }
        return hasPage ? .background : .foreground
    }

    public static func checking(_ status: CloudSync.Status) -> Bool {
        switch status {
        case .idle, .syncing: return true
        case .problem, .synced: return false
        }
    }
}
