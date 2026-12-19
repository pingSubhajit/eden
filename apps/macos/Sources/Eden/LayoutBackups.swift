import AppKit
import CloudKit
import Combine
import EdenCore
import SwiftUI

/// Live sync has to follow deletions. A recovery copy must stay as it was
/// that day, outside the live replica. Consent belongs to this Mac and the
/// Apple Account that was in use when the switch was turned on.
@MainActor
final class LayoutBackups: ObservableObject {
    static let shared = LayoutBackups(cloud: LayoutCloud(device: Sync.shared.device), settings: Store.settings) {
        let mark = Disk.mark()
        for browser in Browsers.saved { browser.writeSession() }
        Browsers.save()
        return try await Task.detached(priority: .utility) {
            guard Disk.drain(since: mark) else { throw Failure.read }
            let snapshot = try Backups.snapshot()
            let archive = try LayoutArchive.capture(files: snapshot)
            return try JSONEncoder().encode(archive)
        }.value
    }

    enum Action {
        case refresh, enable, disable, automatic, save, remove(LayoutCopy), restore(LayoutCopy)
    }

    private enum Failure: Error { case read, tooLarge, changed }
    private enum Key {
        static let owner = "layouts.owner"
        static let saved = "layouts.saved"
        static let writers = "layouts.writers"
        static let pending = "layouts.clear"
    }

    private let cloud: LayoutStorage
    private let settings: UserDefaults
    private let capture: () async throws -> Data
    private var listeners = Set<AnyCancellable>()
    private var generation = 0
    private var needsAccountCheck = false
    private var listedFor: String?
    @Published private(set) var enabled: Bool
    @Published private(set) var copies: [LayoutCopy] = []
    @Published private(set) var busy = false
    @Published private(set) var problem: String?
    @Published private(set) var restored: String?

    init(cloud: LayoutStorage, settings: UserDefaults, capture: @escaping () async throws -> Data) {
        self.cloud = cloud
        self.settings = settings
        self.capture = capture
        enabled = settings.string(forKey: Key.owner) != nil
    }

    func start() {
        guard listeners.isEmpty, Sync.possible else { return }
        let center = NotificationCenter.default
        center.publisher(for: Backups.didClearNotification)
            .sink { [weak self] _ in self?.cleared() }.store(in: &listeners)
        center.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.accountChanged()
                self?.check()
            }.store(in: &listeners)
        center.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.check() }.store(in: &listeners)
        Timer.publish(every: 3600, tolerance: 300, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.check() }.store(in: &listeners)
        check()
    }

    private func check() {
        Task { await run(.automatic) }
    }

    /// Even after today's upload, the old account must not appear to
    /// have given consent on behalf of the new one.
    func accountChanged() {
        invalidate()
        needsAccountCheck = settings.string(forKey: Key.owner) != nil
        enabled = false
    }

    private func invalidate() {
        generation += 1
        copies = []
        listedFor = nil
        restored = nil
    }

    private var pending: Set<String> {
        get { Set(settings.stringArray(forKey: Key.pending) ?? []) }
        set { settings.set(Array(newValue), forKey: Key.pending) }
    }

    /// Record the request before touching iCloud. Even if an upload is in
    /// flight or the Mac is offline, clear it before the next read or write.
    func cleared() {
        invalidate()
        pending.formUnion(settings.stringArray(forKey: Key.writers) ?? [])
        if !pending.isEmpty { check() }
    }

    private func due(_ date: Date) -> Bool {
        guard let last = settings.object(forKey: Key.saved) as? Date else { return true }
        return floor(date.timeIntervalSince1970 / 86400) != floor(last.timeIntervalSince1970 / 86400)
    }

    func run(_ action: Action, now: Date = Date()) async {
        guard !busy else { return }
        if case .automatic = action, !needsAccountCheck && pending.isEmpty && (!enabled || !due(now)) { return }
        if case .disable = action {
            settings.removeObject(forKey: Key.owner)
            enabled = false
            return
        }
        let ticket = generation
        busy = true
        problem = nil
        restored = nil
        defer {
            busy = false
            if generation != ticket { check() }
        }
        do {
            let account = try await cloud.account()
            guard generation == ticket else { return }
            let owner = Replica.recordName(account)
            needsAccountCheck = false
            if let previous = settings.string(forKey: Key.owner) {
                enabled = previous == owner
                if !enabled { settings.removeObject(forKey: Key.owner) }
            }
            if listedFor != owner { copies = [] }
            if pending.contains(owner) {
                try await cloud.purge(account: account)
                guard generation == ticket else { return }
                pending.remove(owner)
                settings.set(now, forKey: Key.saved)
            }
            switch action {
            case .enable, .save, .automatic:
                if case .enable = action {
                    settings.set(owner, forKey: Key.owner)
                    enabled = true
                }
                guard enabled else { return }
                if case .automatic = action, !due(now) { return }
                let data = try await capture()
                guard data.count <= 850_000 else { throw Failure.tooLarge }
                guard generation == ticket else { return }
                var writers = Set(settings.stringArray(forKey: Key.writers) ?? [])
                writers.insert(owner)
                settings.set(Array(writers), forKey: Key.writers)
                try await cloud.save(data, date: now, account: account)
                guard generation == ticket else { return }
                settings.set(now, forKey: Key.saved)
                if case .automatic = action { return }
            case .remove(let copy):
                guard listedFor == owner, copies.contains(copy) else { throw Failure.changed }
                try await cloud.delete(copy, account: account)
            case .restore(let copy):
                guard listedFor == owner, copies.contains(copy) else { throw Failure.changed }
                let data = try await cloud.read(copy, account: account)
                let archive = try JSONDecoder().decode(LayoutArchive.self, from: data)
                guard generation == ticket else { return }
                let made = try archive.restore()
                restored = "Recovered " + archive.summary
                if let first = made.first { Browsers.open(profile: first.id) }
                return
            case .refresh: break
            case .disable: return
            }
            guard generation == ticket else { return }
            let list = try await cloud.list(account: account)
            guard generation == ticket else { return }
            listedFor = owner
            copies = list
        } catch {
            guard generation == ticket else { return }
            if !pending.isEmpty {
                problem = "Some copies are waiting for iCloud to remove them. Eden will try again."
            } else if case Failure.tooLarge = error {
                problem = "This layout is too large to save. Older copies are still available."
            } else if case Failure.changed = error {
                problem = "The list changed. Refresh it before choosing a copy."
            } else if let failure = error as? LocalizedError, let message = failure.errorDescription {
                problem = message
            } else {
                problem = "Eden couldn’t read this layout. Check your connection and try again."
            }
        }
    }
}

struct LayoutBackupControl: View {
    @State private var showing = false

    var body: some View {
        Pill("Manage…") { showing = true }
            .sheet(isPresented: $showing) { LayoutCopies() }
    }
}

private struct LayoutCopies: View {
    @ObservedObject private var backups = LayoutBackups.shared
    @Environment(\.dismiss) private var dismiss
    @State private var choice: LayoutCopy?
    @State private var removing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Layout backups").font(.title2.weight(.semibold))
                Spacer()
                if backups.busy { ProgressView().controlSize(.small) }
                Pill("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Text("Back up this Mac daily").fontWeight(.medium)
                Spacer()
                Switch(on: Binding(get: { backups.enabled }, set: { run($0 ? .enable : .disable) }))
                    .accessibilityLabel("Back up this Mac daily")
                    .disabled(backups.busy || !Sync.possible)
            }
            Text("Keep up to 14 copies per Mac in your private iCloud account, separately from sync. Copies include profiles, spaces, pins, groups and open web tabs. Private tabs, cookies and passwords stay out.")
                .foregroundStyle(Palette.muted)
            Text("Turning this off keeps existing copies. Clearing history or deleting a profile removes this Mac’s copies.")
                .foregroundStyle(Palette.muted)
            HStack {
                Text("Saved layouts").fontWeight(.medium)
                Spacer()
                Pill("Refresh") { run(.refresh) }
                Pill("Save Now", filled: true) { run(.save) }.disabled(!backups.enabled)
            }
            .disabled(backups.busy || !Sync.possible)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(backups.copies) { copy in
                        HStack(spacing: 12) {
                            Image(systemName: "laptopcomputer").foregroundStyle(Palette.muted)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(copy.device).lineLimit(1)
                                Text(copy.date.formatted(date: .abbreviated, time: .shortened))
                                    .foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Pill("Restore…") { removing = false; choice = copy }
                            Button { removing = true; choice = copy } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete copy")
                        }
                        .padding(12)
                        Divider()
                    }
                }
            }
            .frame(height: 200)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 12))
            .disabled(backups.busy)
            .overlay {
                if backups.copies.isEmpty && !backups.busy && backups.problem == nil {
                    Text("No saved layouts").foregroundStyle(Palette.muted)
                }
            }
            if let message = backups.problem ?? backups.restored {
                Text(message).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(24)
        .frame(width: 490)
        .background(Palette.ground)
        .task { await backups.run(.refresh) }
        .alert(item: $choice) { copy in
            let source = copy.device + " · " + copy.date.formatted(date: .abbreviated, time: .shortened)
            if removing {
                return Alert(title: Text("Delete this copy from iCloud?"), message: Text(source),
                             primaryButton: .destructive(Text("Delete")) { run(.remove(copy)) },
                             secondaryButton: .cancel())
            }
            return Alert(title: Text("Restore as new profiles?"),
                         message: Text(source + "\nYour current tabs and profiles will stay in place."),
                         primaryButton: .default(Text("Restore")) { run(.restore(copy)) },
                         secondaryButton: .cancel())
        }
    }

    private func run(_ action: LayoutBackups.Action) {
        Task { await backups.run(action) }
    }
}
