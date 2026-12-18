import Foundation

/// The same names, symbols and search rules on every device. Each app
/// chooses which pages to show and how to lay out their controls.
public enum SettingsPage: String, CaseIterable, Identifiable, Sendable {
    case general, appearance, tabs, browsing, spaces, passwords, privacy, ai, extensions, keyboard, about
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .tabs: return "Tabs"
        case .browsing: return "Browsing"
        case .spaces: return "Spaces & Pins"
        case .passwords: return "Passwords"
        case .privacy: return "Privacy"
        case .ai: return "AI"
        case .extensions: return "Extensions"
        case .keyboard: return "Keyboard & Mouse"
        case .about: return "About"
        }
    }
    public var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .tabs: return "square.on.square"
        case .browsing: return "globe"
        case .spaces: return "square.stack"
        case .passwords: return "key"
        case .privacy: return "hand.raised"
        case .ai: return "sparkles"
        case .extensions: return "puzzlepiece.extension"
        case .keyboard: return "keyboard"
        case .about: return "info.circle"
        }
    }
    /// A section by its name in an address or in the settings file,
    /// the old names included: Downloads is in General now, Shortcuts
    /// is Keyboard & Mouse.
    public static func named(_ name: String) -> SettingsPage? {
        switch name.lowercased() {
        case "downloads": return .general
        case "shortcuts", "mouse": return .keyboard
        default: return SettingsPage(rawValue: name.lowercased())
        }
    }

    public static func matches(_ words: [String], in fields: [String]) -> Bool {
        let text = fields.joined(separator: " ").lowercased()
        return words.allSatisfy { text.contains($0.lowercased()) }
    }
}
