import EdenCore
import Foundation
import Observation
import QuickLook
import UIKit
import UniformTypeIdentifiers
import WebKit

// What a page hands over instead of showing: a file, written to Eden's own
// Downloads folder, which the Files app shows under On My iPhone › Eden.
// The folder is the list: what is in it is what Downloads shows, so a file
// taken away in Files is gone here too. A private tab's files are written
// apart, kept only while the tab is open, and never in that folder.

/// One file a page handed over: coming, come, or stopped on the way.
@Observable
final class Download: Identifiable {
    enum State: Equatable {
        case going, done, failed
    }

    let id = UUID()
    private(set) var name: String
    /// Where it is written: known once WebKit has asked, and for one that
    /// came, its file.
    private(set) var file: URL?
    private(set) var state: State
    /// How far along, nought to one; nil while its size isn't known.
    private(set) var fraction: Double?
    /// How much of it has come, and how much there is, in bytes; nought for
    /// a size not known.
    private(set) var received: Int64 = 0
    private(set) var expected: Int64 = 0
    let date: Date
    /// The private tab it came from, which takes it when it closes. Nil for
    /// an ordinary tab's, kept in the Downloads folder.
    let privateTab: Tab.ID?
    /// WebKit's download, while it comes, and what watches it.
    @ObservationIgnored fileprivate var task: WKDownload?
    @ObservationIgnored fileprivate var watch: NSKeyValueObservation?

    fileprivate init(name: String, state: State, file: URL? = nil, date: Date = Date(), privateTab: Tab.ID? = nil) {
        self.name = name
        self.state = state
        self.file = file
        self.date = date
        self.privateTab = privateTab
    }

    fileprivate func lands(at file: URL, expecting size: Int64) {
        self.file = file
        name = file.lastPathComponent
        expected = max(0, size)
    }

    /// How far along, from WebKit's progress: only what has changed, so a
    /// row redraws no more often than it moves.
    fileprivate func measure() {
        guard let progress = task?.progress else { return }
        let size = progress.totalUnitCount
        let now: Double? = size > 0 ? min(1, max(0, progress.fractionCompleted)) : nil
        if now != fraction { fraction = now }
        if progress.completedUnitCount != received { received = progress.completedUnitCount }
        if size > 0, size != expected { expected = size }
    }

    fileprivate func ended(_ state: State) {
        watch?.invalidate()
        watch = nil
        task = nil
        self.state = state
        if state == .done {
            fraction = 1
            if expected <= 0 { expected = received }
        }
    }

    /// What kind of file it is, for its symbol.
    var kind: UTType? {
        UTType(filenameExtension: (name as NSString).pathExtension)
    }
}

@Observable
final class Downloads: NSObject {
    /// Newest first: those coming and come this session, then the rest of
    /// the folder as it was found.
    private(set) var items: [Download] = []
    /// How far everything still coming has come, as one; nil when nothing is.
    private(set) var part: Double?
    /// Who is told when one comes or doesn't (Browser.announce).
    @ObservationIgnored weak var browser: Browser?
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let privateFolder: URL

    /// Where an ordinary tab's files go: the Downloads folder in the app's
    /// Documents, which Files shows; a test run's in its own world
    /// (Store.folder), never the one somebody uses.
    static var folder: URL {
        if Store.testing { return Store.folder.appendingPathComponent("Downloads", isDirectory: true) }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Where a private tab's files go, each tab's in a folder of its own,
    /// and what a private tab left when the app last ended is let go.
    static var privateFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Private Downloads", isDirectory: true)
    }

    init(folder: URL = Downloads.folder, privateFolder: URL = Downloads.privateFolder) {
        self.folder = folder
        self.privateFolder = privateFolder
        super.init()
        // Nothing of a private tab outlives the run it was open in.
        try? FileManager.default.removeItem(at: privateFolder)
        items = Self.found(in: folder)
    }

    /// The private ones, while their tabs are open.
    var privateItems: [Download] { items.filter { $0.privateTab != nil } }
    var ordinaryItems: [Download] { items.filter { $0.privateTab == nil } }

    // MARK: - coming

    /// A download WebKit has begun for `tab`: listed, and watched as it comes.
    func take(_ task: WKDownload, from tab: Tab) {
        let named = task.originalRequest?.url?.lastPathComponent ?? ""
        let item = Download(name: DownloadNames.file(named), state: .going, privateTab: tab.isPrivate ? tab.id : nil)
        item.task = task
        task.delegate = self
        item.watch = task.progress.observe(\.fractionCompleted) { [weak self] _, _ in
            Task { @MainActor in self?.measure() }
        }
        items.insert(item, at: 0)
        measure()
    }

    /// Each one coming, and all of them as one: one whose size isn't known
    /// counts as a sliver, so the ring shows something has begun.
    private func measure() {
        var sum = 0.0
        var count = 0
        for item in items where item.state == .going {
            item.measure()
            sum += item.fraction ?? 0.04
            count += 1
        }
        let now = count > 0 ? min(1, sum / Double(count)) : nil
        if now != part { part = now }
    }

    /// Stopped on its way, and what had come of it thrown away.
    func stop(_ item: Download) {
        guard item.state == .going else { return }
        let task = item.task
        let file = item.file
        item.ended(.failed)
        items.removeAll { $0 === item }
        measure()
        // Thrown away once WebKit has let go of the file: before, it went on
        // writing, and the half file stayed.
        task?.cancel { _ in
            Task { @MainActor in if let file { try? FileManager.default.removeItem(at: file) } }
        }
    }

    /// Taken off the list, and its file with it: the list is the folder.
    func delete(_ item: Download) {
        if item.state == .going { return stop(item) }
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        items.removeAll { $0 === item }
    }

    /// A private tab closed: what came from it goes with it, coming or come.
    func forget(privateTab id: Tab.ID) {
        let gone = items.filter { $0.privateTab == id }
        guard !gone.isEmpty else { return }
        for item in gone where item.state == .going { stop(item) }
        items.removeAll { $0.privateTab == id }
        let place = privateFolder.appendingPathComponent(id.uuidString, isDirectory: true)
        // Later than a stop's own clearing up, which waits on WebKit.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            try? FileManager.default.removeItem(at: place)
        }
    }

    /// The folder read again, for files taken away or added in Files since.
    func refresh() {
        items.removeAll { item in
            guard item.privateTab == nil, item.state == .done, let file = item.file else { return false }
            return !FileManager.default.fileExists(atPath: file.path)
        }
        let listed = Set(items.compactMap { $0.privateTab == nil ? $0.file?.standardizedFileURL : nil })
        let added = Self.found(in: folder).filter { found in
            found.file.map { !listed.contains($0.standardizedFileURL) } ?? false
        }
        guard !added.isEmpty else { return }
        items = (items + added).sorted { $0.date > $1.date }
    }

    /// What the folder holds, newest first, each as a download that came.
    private static func found(in folder: URL) -> [Download] {
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                   options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file -> Download? in
            let values = try? file.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { return nil }
            let item = Download(name: file.lastPathComponent, state: .done, file: file,
                                date: values?.creationDate ?? .distantPast)
            item.lands(at: file, expecting: Int64(values?.fileSize ?? 0))
            item.ended(.done)
            return item
        }
        .sorted { $0.date > $1.date }
    }

    private func item(for task: WKDownload) -> Download? {
        items.first { $0.task === task }
    }
}

// MARK: - WebKit's questions

extension Downloads: WKDownloadDelegate {
    /// In the folder, under the page's name for it, never over a file
    /// already there or one another download has claimed on its way.
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        guard let item = item(for: download) else { return nil }
        let place = item.privateTab.map { privateFolder.appendingPathComponent($0.uuidString, isDirectory: true) } ?? folder
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let taken = Set(items.compactMap { other -> String? in
            guard other !== item, other.state == .going, let file = other.file,
                  file.deletingLastPathComponent().standardizedFileURL == place.standardizedFileURL else { return nil }
            return file.lastPathComponent
        })
        let file = DownloadNames.free(DownloadNames.file(suggestedFilename), in: place, taken: taken)
        item.lands(at: file, expecting: response.expectedContentLength)
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = item(for: download) else { return }
        item.ended(.done)
        measure()
        Feel.done.play()
        guard let file = item.file else { return }
        browser?.announce("Downloaded \(item.name)", look: .done,
                          action: Toast.Action("Open", identifier: "download-open") { FileActions.open(file) },
                          key: "download")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        // Stopped by hand, and off the list already: nothing to say.
        guard let item = item(for: download) else { return }
        item.ended(.failed)
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        measure()
        Feel.refuse.play()
        browser?.announce("\(item.name) didn't download", look: .problem, symbol: "exclamationmark.triangle",
                          key: "download")
    }
}

// MARK: - doing things with a file

/// A file opened, saved elsewhere or shared, over whatever the app shows.
@MainActor
enum FileActions {
    /// Shown by Quick Look, which has its own Share and Markup.
    static func open(_ file: URL) {
        guard let top = Presenter.top else { return }
        let preview = QLPreviewController()
        let source = PreviewSource(file)
        preview.dataSource = source
        preview.delegate = source
        // Kept while it shows: Quick Look holds its source only weakly.
        PreviewSource.showing = source
        top.present(preview, animated: true)
    }

    /// A copy saved wherever Files offers: iCloud Drive, another app's
    /// folder, a drive.
    static func save(_ file: URL) {
        guard let top = Presenter.top else { return }
        top.present(UIDocumentPickerViewController(forExporting: [file], asCopy: true), animated: true)
    }

    static func share(_ file: URL) {
        ShareSheet.present(file)
    }
}

/// Quick Look's one file, kept for as long as it shows.
private final class PreviewSource: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    static var showing: PreviewSource?
    private let file: URL

    init(_ file: URL) {
        self.file = file
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        file as NSURL
    }

    func previewControllerDidDismiss(_ controller: QLPreviewController) {
        if PreviewSource.showing === self { PreviewSource.showing = nil }
    }
}

/// The view controller over everything else in the window in front: what a
/// sheet of UIKit's is presented from, whatever SwiftUI shows.
@MainActor
enum Presenter {
    static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              var top = scene.keyWindow?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }
}
