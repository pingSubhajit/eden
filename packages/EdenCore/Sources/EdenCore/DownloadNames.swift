import Foundation

/// What a downloaded file is called where it lands, the same on the Mac and
/// the iPhone: the page's own name for it, kept to one plain name, and never
/// over a file already there.
public enum DownloadNames {
    /// What the file is written as: the last part of what the page
    /// suggested, so a name with slashes in it can't reach another folder,
    /// and "download" for one that names nothing.
    public static func file(_ suggested: String) -> String {
        let last = (suggested as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["", ".", "..", "/"].contains(last) ? "download" : last
    }

    /// `name` in `folder`, or "name 2.pdf", "name 3.pdf" and on where that
    /// is there already, or `taken` by another download still on its way,
    /// which has its place but not yet its file.
    public static func free(_ name: String, in folder: URL, taken: Set<String> = []) -> URL {
        let stem = (name as NSString).deletingPathExtension
        let kind = (name as NSString).pathExtension
        var candidate = name
        var count = 2
        while taken.contains(candidate)
            || FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = kind.isEmpty ? "\(stem) \(count)" : "\(stem) \(count).\(kind)"
            count += 1
        }
        return folder.appendingPathComponent(candidate)
    }
}
