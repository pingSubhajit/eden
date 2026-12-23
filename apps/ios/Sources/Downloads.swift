import EdenCore
import Foundation
import Observation
import QuickLook
import UIKit
import UniformTypeIdentifiers
import WebKit

// What a page hands over instead of showing: a file, written to Eden's own
// Downloads folder, which the Files app shows under On My iPhone › Eden ›
// Downloads. The folder is the list: what is in it is what Downloads shows,
// so a file taken away in Files is gone here too. A file is written under a
// temporary name of its own while it comes, and takes its real name only once
// it is whole, so the folder never holds half a file under a name, and two
// of the same name never write over each other. A private tab's files are
// written apart, kept only while the tab is open, and never in that folder.

/// One file a page handed over: coming, come, or stopped on the way.
@Observable
final class Download: Identifiable {
    enum State: Equatable {
        case going
        /// Whole, at its file.
        case done(URL)
        case failed
    }

    let id = UUID()
    private(set) var name: String
    private(set) var state: State
    /// How far along, nought to one; nil while its size isn't known.
    private(set) var fraction: Double?
    /// How much of it has come, and how much there is, in bytes; nought for
    /// a size not known.
    private(set) var received: Int64 = 0
    private(set) var expected: Int64 = 0
    let date: Date
    /// The private tab it goes with, and goes when it closes. Nil for an
    /// ordinary tab's, kept in the Downloads folder.
    let privateTab: Tab.ID?
    /// WebKit's download while it comes, what watches it, the folder it
    /// lands in and the temporary file it is written to until it is whole.
    @ObservationIgnored fileprivate var task: WKDownload?
    @ObservationIgnored fileprivate var watching: [NSKeyValueObservation] = []
    @ObservationIgnored fileprivate var place: URL?
    @ObservationIgnored fileprivate var partial: URL?

    /// One on its way.
    fileprivate init(coming name: String, privateTab: Tab.ID?) {
        self.name = name
        state = .going
        date = Date()
        self.privateTab = privateTab
    }

    /// One already in the folder.
    fileprivate init(found file: URL, size: Int64, date: Date) {
        name = file.lastPathComponent
        state = .done(file)
        expected = size
        received = size
        fraction = 1
        self.date = date
        privateTab = nil
    }

    /// Its file, once it is whole.
    var file: URL? {
        if case .done(let file) = state { return file }
        return nil
    }

    var isGoing: Bool { state == .going }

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

    fileprivate func named(_ name: String, expecting size: Int64) {
        self.name = name
        if size > 0 { expected = size }
    }

    fileprivate func ended(_ state: State) {
        watching.forEach { $0.invalidate() }
        watching = []
        task = nil
        partial = nil
        if case .done(let file) = state {
            name = file.lastPathComponent
            fraction = 1
            if expected <= 0 { expected = received }
        }
        self.state = state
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
    /// Whether anything is coming: changes only as the first begins and the
    /// last ends, for what needs no more than that.
    private(set) var busy = false
    /// How far everything still coming has come, as one, in hundredths;
    /// nil when nothing is. Only the ring round Tabs reads it.
    private(set) var part: Double?
    /// The same in tenths, for VoiceOver to say on Tabs: it changes ten
    /// times a download, not on every piece that comes.
    private(set) var tenths: Int?
    /// Who is told when one comes or doesn't (Browser.announce).
    weak var browser: Browser? {
        didSet { measure() }
    }
    // Progress changes often. Keep the work proportional to the files
    // in flight, even when Downloads holds years of finished files.
    @ObservationIgnored private var active: [Download] = []
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let privateFolder: URL

    /// Outside Documents, so cleanup can never remove a file the user
    /// put in Downloads, even if its name looks like an unfinished one.
    @ObservationIgnored private let staging: URL

    /// Where an ordinary tab's files go: the Downloads folder in the app's
    /// Documents, which Files shows; a test run's in its own world
    /// (Store.folder), never the one somebody uses.
    static var folder: URL {
        if Store.testing { return Store.folder.appendingPathComponent("Downloads", isDirectory: true) }
        return URL.documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }

    /// The same folder as the Files app shows it: Files names the place it
    /// is in after the device.
    static var place: String { "On My \(DeviceTabs.Kind.here.name) › Eden › Downloads" }

    /// Where a private tab's files go, each tab's in a folder of its own.
    static var privateFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Private Downloads", isDirectory: true)
    }

    init(folder: URL = Downloads.folder, privateFolder: URL = Downloads.privateFolder) {
        self.folder = folder
        self.privateFolder = privateFolder
        staging = privateFolder.appendingPathComponent("Incoming", isDirectory: true)
        super.init()
        // Nothing of a private tab outlives the run it was open in, and a
        // file cut short when the app last ended is no file.
        try? FileManager.default.removeItem(at: privateFolder)
        items = Self.savedFiles(in: folder)
    }

    /// Ordinary files are shared. A private file and its notice follow
    /// the tab that owns it, even if the download finishes after a switch.
    private func visible(_ item: Download) -> Bool {
        guard let id = item.privateTab else { return true }
        guard let browser, !browser.privateLocked else { return false }
        return browser.draft?.id == id || browser.tabs.contains { $0.id == id }
    }

    var privateItems: [Download] { items.filter { $0.privateTab != nil && visible($0) } }
    var ordinaryItems: [Download] { items.filter { $0.privateTab == nil } }

    // MARK: - coming

    /// A download WebKit has begun, for `tab`: listed, and watched as it
    /// comes. A private tab's goes with that tab.
    func take(_ task: WKDownload, for tab: Tab) {
        let named = task.originalRequest?.url?.lastPathComponent ?? ""
        let item = Download(coming: DownloadNames.file(named), privateTab: tab.isPrivate ? tab.id : nil)
        item.task = task
        task.delegate = self
        // Its fraction, and how much has come, which is all that moves while
        // its size isn't known.
        let moved: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in self?.measure() }
        }
        item.watching = [
            task.progress.observe(\.fractionCompleted) { _, _ in moved() },
            task.progress.observe(\.completedUnitCount) { _, _ in moved() },
        ]
        active.append(item)
        items.insert(item, at: 0)
        measure()
    }

    /// Each one coming, and all of them as one: one whose size isn't known
    /// counts as a sliver, so the ring shows something has begun.
    func measure() {
        var sum = 0.0
        active.removeAll { !$0.isGoing }
        var count = 0
        for item in active where visible(item) {
            count += 1
            item.measure()
            sum += item.fraction ?? 0.04
        }
        let now = count > 0 ? (min(1, sum / Double(count)) * 100).rounded() / 100 : nil
        if now != part { part = now }
        let said = now.map { Int($0 * 10) }
        if said != tenths { tenths = said }
        if busy != (count > 0) { busy = count > 0 }
    }

    /// Stopped on its way, and what had come of it thrown away.
    func stop(_ item: Download) {
        guard item.isGoing else { return }
        let task = item.task
        let partial = item.partial
        item.ended(.failed)
        items.removeAll { $0 === item }
        measure()
        // Thrown away once WebKit has let go of it: before, it went on
        // writing. Its name is its own, so nothing else is.
        task?.cancel { _ in
            Task { @MainActor in if let partial { try? FileManager.default.removeItem(at: partial) } }
        }
    }

    /// Taken off the list, and its file with it: the list is the folder.
    func delete(_ item: Download) {
        if item.isGoing { return stop(item) }
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        items.removeAll { $0 === item }
    }

    /// A private tab's download notice goes away with its files.
    static func noticeKey(_ tab: Tab.ID?) -> String {
        tab.map { "download-" + $0.uuidString } ?? "download"
    }

    func forget(privateTab id: Tab.ID) {
        if browser?.toasts.current?.key == Self.noticeKey(id) { browser?.toasts.dismiss() }
        let gone = items.filter { $0.privateTab == id }
        guard !gone.isEmpty else { return }
        for item in gone where item.isGoing { stop(item) }
        items.removeAll { $0.privateTab == id }
        let place = privateFolder.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: place)
    }

    /// The folder read again, for files taken away or added in Files since.
    func refresh() {
        items.removeAll { item in
            guard item.privateTab == nil, let file = item.file else { return false }
            return !FileManager.default.fileExists(atPath: file.path)
        }
        let listed = Set(items.compactMap { $0.privateTab == nil ? $0.file?.standardizedFileURL : nil })
        let added = Self.savedFiles(in: folder).filter { found in
            found.file.map { !listed.contains($0.standardizedFileURL) } ?? false
        }
        guard !added.isEmpty else { return }
        items = (items + added).sorted { $0.date > $1.date }
    }

    // Files can add or replace a folder while Eden is running. Never
    // follow a linked directory or accept a path in place of a name.
    static func validFolder(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains(":")
            && name.utf8.count <= 128 && !name.contains(where: \.isNewline)
    }

    func destination(_ name: String) throws -> URL {
        if name.isEmpty { return folder }
        guard Self.validFolder(name) else { throw CocoaError(.fileWriteInvalidFileName) }
        let target = folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        guard try target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return target
    }

    private static func savedFiles(in folder: URL) -> [Download] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        let folders = children.filter { child in
            guard let values = try? child.resourceValues(forKeys: keys) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }
        return ([folder] + folders).flatMap { found(in: $0) }.sorted { $0.date > $1.date }
    }

    /// What the folder holds, newest first, each as a download that came.
    /// Hidden files, a file still coming among them, aren't listed.
    private static func found(in folder: URL) -> [Download] {
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                   options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file -> Download? in
            let values = try? file.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { return nil }
            return Download(found: file, size: Int64(values?.fileSize ?? 0), date: values?.creationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    private func item(for task: WKDownload) -> Download? {
        active.first { $0.task === task }
    }

    /// Where a download lands: its private tab's own folder, or Downloads.
    private func place(for item: Download) throws -> URL {
        if let id = item.privateTab { return privateFolder.appendingPathComponent(id.uuidString, isDirectory: true) }
        return try destination(browser?.settings.phone.downloadFolder ?? "")
    }
}

// MARK: - WebKit's questions

extension Downloads: WKDownloadDelegate {
    /// Written under a temporary name of its own while it comes; named as the
    /// page names it once whole (downloadDidFinish).
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        guard let item = item(for: download) else { return nil }
        let place: URL
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            place = try self.place(for: item)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        } catch {
            // Declining a destination need not trigger a failure callback.
            failed(item)
            return nil
        }
        let partial = staging.appendingPathComponent(UUID().uuidString)
        item.place = place
        item.partial = partial
        // Files hides names beginning with a dot, so keep such a download
        // visible both here and after the folder is read at the next launch.
        let name = DownloadNames.file(suggestedFilename)
        item.named(name.hasPrefix(".") ? "download" + name : name, expecting: response.expectedContentLength)
        return partial
    }

    /// Whole: under its own name, never over a file already there.
    func downloadDidFinish(_ download: WKDownload) {
        guard let item = item(for: download) else { return }
        guard let place = item.place, let partial = item.partial else { return failed(item) }
        let file = DownloadNames.free(item.name, in: place)
        do {
            try FileManager.default.moveItem(at: partial, to: file)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            return failed(item)
        }
        item.ended(.done(file))
        measure()
        guard visible(item) else { return }
        Feel.done.play()
        browser?.announce("Downloaded \(item.name)", look: .done,
                          action: Toast.Action("Open", identifier: "download-open") { FileActions.open(file) },
                          key: Self.noticeKey(item.privateTab))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        // Stopped by hand, and off the list already: nothing to say.
        guard let item = item(for: download) else { return }
        if let partial = item.partial { try? FileManager.default.removeItem(at: partial) }
        failed(item)
    }

    private func failed(_ item: Download) {
        item.ended(.failed)
        measure()
        guard visible(item) else { return }
        Feel.refuse.play()
        browser?.announce("\(item.name) didn't download", look: .problem, symbol: "exclamationmark.triangle",
                          key: Self.noticeKey(item.privateTab))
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
