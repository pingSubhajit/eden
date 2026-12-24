import Foundation
import SwiftUI

/// These choices belong to this phone. The small set of shared preferences
/// remains in Settings.syncItems, with the same keys the Mac uses.
struct PhonePreferences: Codable, Equatable {
    enum Theme: String, CaseIterable, Codable {
        case system = "System", light = "Light", dark = "Dark"

        var scheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    enum Lifetime: String, CaseIterable, Codable {
        case never = "Never", day = "After a day", week = "After a week", month = "After a month"

        func cutoff(from now: Date) -> Date? {
            let calendar = Calendar.current
            switch self {
            case .never: return nil
            case .day: return calendar.date(byAdding: .day, value: -1, to: now)
            case .week: return calendar.date(byAdding: .weekOfYear, value: -1, to: now)
            case .month: return calendar.date(byAdding: .month, value: -1, to: now)
            }
        }
    }

    enum Placement: String, CaseIterable, Codable {
        case end = "At the end", next = "Next to current"
    }

    enum Capture: String, CaseIterable, Codable {
        case ask = "Ask", block = "Block"
    }

    init() {}

    /// Read each choice on its own. Adding a preference or retiring a
    /// menu value must never reset the privacy choices of an older install.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? values.decode(T.self, forKey: key)) ?? fallback
        }
        theme = read(.theme, theme)
        darkPages = read(.darkPages, darkPages)
        showReload = read(.showReload, showReload)
        collapseBar = read(.collapseBar, collapseBar)
        lifetime = read(.lifetime, lifetime)
        placement = read(.placement, placement)
        closePrivate = read(.closePrivate, closePrivate)
        lockPrivate = !closePrivate && read(.lockPrivate, lockPrivate)
        suggestions = try? values.decode(Bool.self, forKey: .suggestions)
        shiftEngine = try? values.decode(String.self, forKey: .shiftEngine)
        hiddenSites = read(.hiddenSites, hiddenSites)
        let size = read(.textSize, textSize)
        if SiteOptions.sizes.contains(size) { textSize = size }
        swipeAnywhere = read(.swipeAnywhere, swipeAnywhere)
        desktop = read(.desktop, desktop)
        externalSpace = read(.externalSpace, externalSpace)
        camera = read(.camera, camera)
        microphone = read(.microphone, microphone)
        sharePictures = read(.sharePictures, sharePictures)
        downloadFolder = read(.downloadFolder, downloadFolder)
        columnWidth = try? values.decode(Double.self, forKey: .columnWidth)
        columnHidden = read(.columnHidden, columnHidden)
    }

    var theme = Theme.system
    var darkPages = false
    var showReload = true
    var collapseBar = true
    var lifetime = Lifetime.never
    var placement = Placement.end
    var lockPrivate = false
    var closePrivate = false
    // Old builds wrote the whole form, including an untouched Off switch.
    // Keep that local fallback until the first shared choice arrives.
    private(set) var suggestions: Bool?
    var shiftEngine: String?
    var hiddenSites: Set<String> = []
    var swipeAnywhere = false
    var textSize = 100
    var desktop = false
    var externalSpace: UUID?
    var camera = Capture.ask
    var microphone = Capture.ask
    var sharePictures = true
    var downloadFolder = ""
    /// The iPad's column of tabs: as wide as its edge was pulled to, or nil
    /// for its usual width; and whether it is put away.
    var columnWidth: Double?
    var columnHidden = false
}
