import Foundation

/// The last name published to iCloud, even if there are no open tabs.
public struct HistoryDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: DeviceTabs.Kind

    // Reading the roster should not decode every page on every device.
    private struct Registration: Decodable {
        let device: String
        let name: String
        let kind: DeviceTabs.Kind
    }

    public static func registered(in live: [String: String], except local: String) -> [Self] {
        let devices = live.compactMap { key, text -> Self? in
            guard key.hasPrefix("tabs:"), key != SyncItems.tabsKey(local),
                  let entry = SyncMerge.value(Registration.self, text), !entry.device.isEmpty,
                  key == SyncItems.tabsKey(entry.device) else { return nil }
            let name = entry.name.isEmpty ? entry.kind.name : entry.name
            return Self(id: entry.device, name: name, kind: entry.kind)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        // Two phones can both report “iPhone”. Number matching names in
        // stable device order, keeping the actual filter keyed by id.
        let groups = Dictionary(grouping: devices, by: \.name)
        var seen: [String: Int] = [:]
        return devices.map { device in
            guard let group = groups[device.name], group.count > 1 else { return device }
            seen[device.name, default: 0] += 1
            let name = "\(device.name) \(seen[device.name, default: 0])"
            return Self(id: device.id, name: name, kind: device.kind)
        }
    }
}

extension History.Moment {
    public var site: String { Address.withoutWWW(url.host()?.lowercased() ?? Address.pretty(url)) }

    public func remote(from local: String?) -> History.Origin? {
        guard let origin = id.origin, origin.id != local else { return nil }
        return origin
    }
}

public struct HistoryFilter: Equatable, Sendable {
    public var query: String
    public var site: String?
    public var device: String?
    public var range: ClosedRange<Date>?

    public init(query: String = "", site: String? = nil, device: String? = nil, range: ClosedRange<Date>? = nil) {
        self.query = query
        self.site = site
        self.device = device
        self.range = range
    }

    public func matches(in visits: [History.Moment], calendar: Calendar = .current) -> [History.Moment] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let days = range.map { calendar.startOfDay(for: $0.lowerBound)...calendar.startOfDay(for: $0.upperBound) }
        return visits.filter { row in
            if let device, row.id.origin?.id != device { return false }
            if let days, !days.contains(calendar.startOfDay(for: row.id.date)) { return false }
            if let site, row.site != site { return false }
            return text.isEmpty || row.title.localizedStandardContains(text)
                || Address.pretty(row.url).localizedStandardContains(text)
                || row.url.absoluteString.localizedStandardContains(text)
        }
    }
}
