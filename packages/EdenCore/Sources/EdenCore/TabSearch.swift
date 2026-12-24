import Foundation

/// Callers supply local tabs in the order they would switch to them.
public enum TabSearch {
    public struct Local {
        public let row: Suggestion
        let aliases: [String]

        public init(_ row: Suggestion, aliases: [String?] = []) {
            self.row = row
            self.aliases = aliases.compactMap { $0 }
        }
    }

    /// Group before filtering. A different title on another device can
    /// find a page here, and a nonmatching copy still earns its glyph.
    public static func results(for text: String, local: [Local], devices: [DeviceTabs],
                               excluding: Set<String> = []) -> [Suggestion] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
        var rows: [Suggestion] = []
        var index: [String: Int] = [:]
        var matches = Set<Int>()
        func include(_ row: @autoclosure () -> Suggestion, url: URL, fields: [String],
                     device: DeviceTabs? = nil) {
            let key = History.identity(for: url)
            guard !excluding.contains(key) else { return }
            let position = index[key] ?? rows.count
            if position == rows.count {
                index[key] = position
                rows.append(row())
            } else if let device, !rows[position].devices.contains(where: { $0.id == device.device }) {
                rows[position].devices.append(.init(id: device.device, name: device.name, kind: device.kind))
            }
            guard !matches.contains(position) else { return }
            let value = (fields + [url.absoluteString, key]).joined(separator: " ").lowercased()
            if words.allSatisfy({ value.contains($0) }) { matches.insert(position) }
        }

        for tab in local {
            include(tab.row, url: tab.row.url, fields: [tab.row.key, tab.row.title] + tab.aliases)
        }
        for device in devices {
            for page in device.tabs {
                guard let url = Continuity.page(URL(string: page.url)) else { continue }
                if words.isEmpty, index[History.identity(for: url)] == nil { continue }
                include(Suggestion(Elsewhere.Offer(device: device, page: page)), url: url,
                        fields: [page.title], device: device)
            }
        }
        return rows.indices.compactMap { matches.contains($0) ? rows[$0] : nil }
    }
}

/// A whole command may take Return. An abbreviation or typo only earns a row.
public enum FieldCommand: String, CaseIterable, Sendable {
    case settings, newTab, newPrivateTab, newSpace, history, downloads, passwords

    public var aliases: [String] {
        switch self {
        case .settings: ["settings", "preferences"]
        case .newTab: ["new tab"]
        case .newPrivateTab: ["new private tab", "private tab"]
        case .newSpace: ["new space"]
        default: [rawValue]
        }
    }

    public static func match(_ text: String, available: [Self], partial: Bool) -> Self? {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = available.first(where: { $0.aliases.contains(needle) }) { return partial ? nil : exact }
        guard partial, needle.count >= 3 else { return nil }
        let word = Fuzzy.Word(Array(needle.utf8))
        let tests: [(String) -> Bool] = [
            { $0.hasPrefix(needle) || $0.split(separator: " ").contains { $0.hasPrefix(needle) } },
            { $0.split(separator: " ").contains { Fuzzy.abbreviates(needle, $0) } },
            word.nearly(in:),
        ]
        for test in tests {
            if let found = available.first(where: { $0.aliases.contains(where: test) }) { return found }
        }
        return nil
    }
}
