import EdenCore
import SwiftUI

/// Bringing things over from another browser, all in one place: which
/// browser, which of its profiles, and what of it. Opened from Settings ›
/// Passwords and from Bring in… in Passwords; the Welcome has
/// the short version of it. From Settings › Extensions it opens on the
/// extensions alone.
///
/// What each browser holds is counted as the sheet opens, off the main
/// thread and from its files alone — no key is asked for and nothing is
/// decrypted, so nothing prompts until Bring them in is pressed. Then macOS
/// asks once for that browser's key, if it keeps one.
struct ImportPanel: View {
    @ObservedObject var browser: Browser
    struct Welcome {
        let back: () -> Void
        let next: () -> Void
    }
    var welcome: Welcome? = nil
    @State private var confirmingPasswords = false
    @State private var bookmarkFile: URL?
    @State private var needsFolder: Chromium.Source?
    @State private var safari = false
    @State private var scan = 0
    @State private var pendingProfile: String?
    @State private var icons: [String: Image] = [:]

    @State private var sources: [ImportSource] = []
    @State private var unreadable: [Chromium.Unavailable] = []
    @State private var folderError: String?
    @State private var looking = true
    @State private var pick: ImportSource?
    /// Each browser's profiles, and the one used most recently.
    @State private var profiles: [String: [ImportSource.Profile]] = [:]
    @State private var usual: [String: String] = [:]
    /// The profile chosen for a browser, where it isn't the usual one:
    /// a folder's name, or "" for all of them.
    @State private var chosen: [String: String] = [:]
    @State private var previews: [String: ImportSource.Preview] = [:]

    @State private var wantsPasswords = true
    @State private var wantsBookmarks = true
    @State private var wantsHistory = true
    @State private var wantsExtensions = false
    /// A Chromium browser's open tabs and tab groups (see takeSession).
    /// Off unless asked for.
    @State private var wantsTabs = false
    /// What came from this browser before goes, and its bookmarks come
    /// fresh. Off unless asked for; passwords are never taken out.
    @State private var replaceBookmarks = false
    /// Arc's spaces, their pinned tabs and its favourites (see takeArc).
    @State private var wantsArc = true
    /// How many spaces and pinned things Arc has, by browser and profile.
    @State private var arcCounts: [String: (spaces: Int, pinned: Int)] = [:]
    /// Opened for the extensions: the first browser counted with some is
    /// picked, until you pick one yourself.
    @State private var forExtensions = false
    @State private var bringing = false
    @State private var brought: [Said]?

    struct Said: Hashable {
        let ok: Bool
        let text: String
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nothing in the other browser changes. Passwords go into your keychain.")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.muted)

            if looking {
                HStack(spacing: 8) {
                    Ring(size: 10)
                    Text("Looking on this Mac…").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            } else if sources.isEmpty {
                Card { Nothing(unreadable.isEmpty ? "No other browser found on this Mac." : "Choose a browser's data folder below to allow Eden to read it.") }
            } else {
                Caption("On this Mac")
                Card {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 { Rule() }
                        Row(name: source.name, detail: detail(of: source), chosen: pick == source) {
                            guard !bringing else { return }
                            pick = source
                            replaceBookmarks = false
                            forExtensions = false
                            brought = nil
                        }
                    }
                }
            }

            notes

            if let source = pick {
                options(for: source)
            }
        }
    }

    var body: some View {
        if let welcome {
            firstImport(welcome)
        } else {
            regular
        }
    }

    private var regular: some View {
        Plate("Bring things over", width: 580, close: { browser.bringingIn = nil }) {
            // As tall as it needs to be, and scrolling past what the window
            // can hold: many browsers, or a small window.
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
                    .scrollBounceBehavior(.basedOnSize)
            }
        } foot: {
            VStack(alignment: .leading, spacing: 10) {
                if let brought {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(brought, id: \.self) { said in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: said.ok ? "checkmark" : "exclamationmark.circle")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(said.ok ? Palette.ink : Palette.muted)
                                    .frame(width: 12)
                                Text(said.text)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(said.ok ? Palette.ink : Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .transition(.opacity)
                }
                HStack(spacing: 8) {
                    if brought != nil {
                        Pill("Show passwords") { browser.lead(to: InternalPage(.passwords)) }
                    } else if let source = pick {
                        Pill(bringing ? "Bringing…" : "Bring them in", filled: true) { bring(from: source) }
                            .disabled(bringing || !(wantsPasswords || wantsBookmarks || wantsHistory || (wantsExtensions && !fresh(source).isEmpty)
                                                     || (wantsArc && arcCounts[key(source, profile(of: source))] != nil)
                                                     || (wantsTabs && bringsTabs(source))))
                        if bringing { Ring(size: 10) }
                    }
                    Spacer(minLength: 8)
                    Pill("File…") { browser.importFile() }
                        .disabled(bringing)
                }
            }
        }
        .animation(Motion.settle, value: brought)
        .animation(Motion.settle, value: pick)
        .onAppear {
            if browser.bringingExtensions {
                browser.bringingExtensions = false
                forExtensions = true
                wantsExtensions = true
                wantsPasswords = false
                wantsBookmarks = false
                wantsHistory = false
            }
            look()
        }
        .onChange(of: previews) { _, _ in
            guard forExtensions, let pick, fresh(pick).isEmpty,
                  let other = sources.first(where: { !fresh($0).isEmpty }) else { return }
            self.pick = other
        }
        // Asked for again at another browser while still open.
        .onChange(of: browser.bringingIn) { _, name in
            guard !bringing, let found = sources.first(where: { $0.name == name }) else { return }
            pick = found
            brought = nil
        }
    }

    /// What Arc's side of the import will do: its pinned pages become rows
    /// under the pins, in its folders as folders of rows.
    private func arcDetail(_ arc: (spaces: Int, pinned: Int)) -> String {
        let spaces = arc.spaces == 1 ? "1 space" : "\(arc.spaces) spaces"
        return "\(spaces), \(arc.pinned) pinned — each a space here, the favourites as pins"
            + ", its pinned pages as rows under them, in its folders as folders of rows"
    }

    /// Whether Arc's own spaces are coming over: they hold its tabs, which
    /// its session file holds again, so its open tabs then stay behind.
    private func takesArc(_ source: ImportSource) -> Bool {
        wantsArc && arcCounts[key(source, profile(of: source))] != nil
    }

    /// Whether the open tabs switch, on, would bring anything.
    private func bringsTabs(_ source: ImportSource) -> Bool {
        (previews[key(source, profile(of: source))]?.session.tabs ?? 0) > 0 && !takesArc(source)
    }

    /// What the open tabs side of the import will do.
    private func tabsDetail(_ preview: ImportSource.Preview?, _ source: ImportSource) -> String {
        guard let session = preview?.session, session.tabs > 0 else { return "None open in \(source.name)" }
        if takesArc(source) { return "They come with Arc's spaces; turn those off to bring its open tabs instead" }
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        let tabs = session.found > session.tabs
            ? "The first \(session.tabs.formatted()) of \(session.found.formatted()) tabs" : count(session.tabs, "tab")
        let groups = session.groups.isEmpty ? "" : " in \(count(session.groups.count, "group"))"
        return "\(tabs)\(groups) — asleep at the end of this space, pinned tabs as pins"
    }

    /// Safari, and browsers on this Mac with nothing where their data should
    /// be: said by name rather than left out.
    @ViewBuilder
    private var notes: some View {
        if ImportSource.safari || !unreadable.isEmpty || folderError != nil {
            VStack(alignment: .leading, spacing: 4) {
                if ImportSource.safari {
                    Text("Safari — macOS keeps its data from other apps: in Safari, File › Export Browsing Data, then bring the file in below.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.faint)
                }
                ForEach(unreadable.indices, id: \.self) { index in
                    let missing = unreadable[index]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(missing.message)
                        Spacer(minLength: 4)
                        Pill("Choose folder…") { chooseFolder(for: missing.source) }
                    }
                }
                if let folderError {
                    Text(folderError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.faint)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 2)
        }
    }

    /// macOS protects another app's data. Choosing its folder in the system
    /// panel grants this browser access without asking for Full Disk Access.
    private func chooseFolder(for source: Chromium.Source) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = source.root.deletingLastPathComponent()
        panel.message = "Choose \(source.name)'s browser data folder"
        panel.prompt = "Use Folder"
        panel.begin { answer in
            guard answer == .OK, let folder = panel.url else { return }
            looking = true
            DispatchQueue.global(qos: .userInitiated).async {
                var selected = source
                selected.rootOverride = folder.resolvingSymlinksInPath()
                let found = !selected.profiles.isEmpty
                DispatchQueue.main.async {
                    guard found else {
                        looking = false
                        folderError = welcome == nil
                            ? "No browser profile was found in \(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")). Choose the folder that contains Default or Profile 1."
                            : "No profile found. Choose the folder containing Default or Profile 1."
                        return
                    }
                    Chromium.useForSession(folder, for: source)
                    folderError = nil
                    previews = [:]
                    profiles = [:]
                    usual = [:]
                    if welcome != nil { chosen = [:] }
                    look(preferred: welcome == nil ? nil : source.name)
                }
            }
        }
    }

    private func options(for source: ImportSource) -> some View {
        let preview = previews[key(source, profile(of: source))]
        let extensions = fresh(source)
        return Card {
            if case .chromium(let chromium) = source,
               let root = Chromium.chosenRoot(for: chromium.name), !Store.testing {
                Text("From \(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                Rule()
            }
            if let record = ImportRecords.of(source.name) {
                Line("Brought before", broughtBefore(record)) { EmptyView() }
                Rule()
            }
            if let choices = profiles[source.id], choices.count > 1 {
                Line("Profile") {
                    Picker("", selection: Binding(
                        get: { chosen[source.id] ?? usual[source.id] ?? "" },
                        set: { value in
                            chosen[source.id] = value
                            brought = nil
                            count(source)
                        }
                    )) {
                        ForEach(choices) { profile in
                            Text(profile.id == usual[source.id] ? "Most recent: \(profile.name)" : profile.name).tag(profile.id)
                        }
                        Divider()
                        Text("All profiles").tag("")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Rule()
            }
            // A kind the browser has none of is said so, and can't be picked.
            Line("Passwords", !source.importsPasswords ? "Not supported for \(source.name)" : preview?.passwords == 0 ? "None in \(source.name)" : source.asksForKey
                 ? "macOS asks once for \(source.name)'s keychain key"
                 : "Read from \(source.name)'s own files, unless it has a primary password") {
                option($wantsPasswords, none: !source.importsPasswords || preview?.passwords == 0)
            }
            Rule()
            Line("Bookmarks", preview?.bookmarks == 0 ? "None in \(source.name)" : "As pinned rows, in a “\(PinShelf.folderName(import: source.name))” folder") {
                option($wantsBookmarks, none: preview?.bookmarks == 0)
            }
            // Brought before: only what is new comes, unless what came from
            // it last time is to go first. An import from before this was
            // kept has nothing recorded, and nothing is guessed at.
            if wantsBookmarks, preview?.bookmarks != 0, let record = ImportRecords.of(source.name) {
                Rule()
                let recorded = !record.bookmarkIDs.isEmpty
                Line("Replace what came from \(source.name) before",
                     recorded ? "Its bookmarks from \(record.date.formatted(.dateTime.day().month())) go, and these come fresh; passwords only ever add"
                              : "Nothing recorded from \(source.name) yet — only what is new comes") {
                    option($replaceBookmarks, none: !recorded)
                }
            }
            Rule()
            Line("History", preview?.places == 0 ? "None in \(source.name)" : "The last \((preview.map { $0.places } ?? 3000).formatted()) places") {
                option($wantsHistory, none: preview?.places == 0)
            }
            // Its open tabs and tab groups, asleep at the end of this space.
            if case .chromium = source {
                Rule()
                Line("Open tabs & tab groups", tabsDetail(preview, source)) {
                    option($wantsTabs, none: !bringsTabs(source))
                }
            }
            // Arc's own: its spaces, what is pinned in them, its favourites.
            if let arc = arcCounts[key(source, profile(of: source))], arc.spaces + arc.pinned > 0 {
                Rule()
                Line("Spaces and pinned tabs", arcDetail(arc)) {
                    Switch(on: $wantsArc)
                }
            }
            if !extensions.isEmpty {
                Rule()
                Line("Extensions", "\(extensions.count) found — installed fresh from the Chrome Web Store, you say yes to each one") {
                    Switch(on: $wantsExtensions)
                }
            }
        }
    }

    // MARK: - counting

    private func key(_ source: ImportSource, _ profile: String?) -> String {
        "\(source.id)/\(profile ?? "")"
    }

    /// The profile to read: the one chosen, or the one used most recently;
    /// nil for all of them.
    private func profile(of source: ImportSource) -> String? {
        let id = chosen[source.id] ?? usual[source.id] ?? ""
        return id.isEmpty ? nil : id
    }

    private func detail(of source: ImportSource) -> String {
        guard let preview = previews[key(source, profile(of: source))] else { return "Counting…" }
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        var parts: [String] = []
        if let choices = profiles[source.id], choices.count > 1 { parts.append("\(choices.count) profiles") }
        // What it has; a kind it has none of isn't worth a word.
        for (n, one) in [(preview.bookmarks, "bookmark"), (preview.places, "place"), (preview.passwords, "password")] where n > 0 {
            parts.append(count(n, one))
        }
        if preview.session.found > 0 { parts.append(count(preview.session.found, "open tab")) }
        if let arc = arcCounts[key(source, profile(of: source))], arc.spaces > 0 {
            parts.append(count(arc.spaces, "space"))
        }
        if let record = ImportRecords.of(source.name) {
            parts.append("brought \(record.date.formatted(.dateTime.day().month()))")
        }
        return parts.isEmpty ? "Nothing to bring in" : parts.joined(separator: " · ")
    }

    /// What was brought from it before, in a line: "312 bookmarks, 1,204
    /// places and 58 passwords, 27 Sep".
    private func broughtBefore(_ record: ImportRecord) -> String {
        func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
        let parts = [(record.bookmarks, "bookmark"), (record.places, "place"), (record.passwords, "password"),
                     (record.spaces ?? 0, "space"), (record.pinned ?? 0, "pinned tab")]
            .filter { $0.0 > 0 }.map { count($0.0, $0.1) }
        let what = parts.isEmpty ? "Nothing new" : ListFormatter.localizedString(byJoining: parts)
        return "\(what), \(record.date.formatted(.dateTime.day().month()))"
    }

    /// A kind's switch; off and out of reach when there is none of it.
    @ViewBuilder
    private func option(_ on: Binding<Bool>, none: Bool) -> some View {
        if none {
            Switch(on: .constant(false)).disabled(true).opacity(0.4)
        } else {
            Switch(on: on)
        }
    }

    /// The store extensions it has that aren't here already.
    private func fresh(_ source: ImportSource) -> [String] {
        guard #available(macOS 15.4, *), let preview = previews[key(source, profile(of: source))] else { return [] }
        let have = Set(Extensions.shared.installed.map(\.id))
        return preview.extensions.filter { !have.contains($0) }
    }

    /// Every browser on this Mac, its profiles and what each holds, found
    /// off the main thread.
    private func look(preferred: String? = nil) {
        let wanted = preferred ?? browser.bringingIn ?? ""
        scan += 1
        let current = scan
        DispatchQueue.global(qos: .userInitiated).async {
            let found = ImportSource.installed()
            let missing = Chromium.unreadable()
            let lists = found.map { ($0.id, $0.profiles, $0.usual) }
            DispatchQueue.main.async {
                guard scan == current else { return }
                sources = found
                unreadable = missing
                for (id, list, most) in lists {
                    profiles[id] = list
                    usual[id] = most
                }
                pick = found.first { $0.name == wanted } ?? found.first
                if welcome != nil {
                    let browsers = found + missing.map { ImportSource.chromium($0.source) }
                    for source in browsers {
                        let app = switch source {
                        case .chromium(let browser): browser.app
                        case .mozilla(let browser): browser.name + ".app"
                        }
                        if icons[app] == nil { icons[app] = appIcon(app) }
                    }
                    if ImportSource.safari { icons["Safari.app"] = appIcon("Safari.app") }
                    needsFolder = pick == nil ? missing.first?.source : nil
                    safari = false
                    wantsPasswords = false
                }
                looking = false
                found.forEach { count($0) }
            }
        }
    }

    /// What a browser holds in the profile chosen for it, unless counted
    /// already.
    private func count(_ source: ImportSource, selecting: String? = nil) {
        let profile = selecting ?? profile(of: source)
        let key = key(source, profile)
        if let selecting {
            pendingProfile = key
            if previews[key] != nil {
                show(source, profile: selecting)
                return
            }
            // Swap the name and counts together for a quick read. Only a
            // slower profile needs a loading state between the two.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if pendingProfile == key { show(source, profile: selecting) }
            }
        } else if previews[key] != nil { return }
        let current = scan
        DispatchQueue.global(qos: .userInitiated).async {
            let preview = source.preview(profile: profile)
            let arc = source.arcCounts(profile: profile)
            DispatchQueue.main.async {
                guard scan == current else { return }
                if let arc { arcCounts[key] = arc }
                previews[key] = preview
                if let selecting, pendingProfile == key { show(source, profile: selecting) }
            }
        }
    }

    private func show(_ source: ImportSource, profile: String) {
        pendingProfile = nil
        pick = source
        chosen[source.id] = profile
        needsFolder = nil
        safari = false
        folderError = nil
        wantsPasswords = false
    }

    // MARK: - bringing

    private func bring(from source: ImportSource) {
        let profile = profile(of: source)
        let extensions = wantsExtensions ? fresh(source) : []
        // A kind it has none of isn't read at all: no keychain question for
        // a browser with no passwords.
        let preview = previews[key(source, profile)]
        let passwords = wantsPasswords && source.importsPasswords && preview?.passwords != 0
        let marks = wantsBookmarks && preview?.bookmarks != 0
        let places = wantsHistory && preview?.places != 0
        bringing = true
        var said: [Int: Said] = [:]
        let group = DispatchGroup()
        if passwords {
            group.enter()
            // The one moment macOS asks for the key, if the browser keeps one.
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    switch outcome {
                    case .success(let found):
                        let kept = browser.keep(found)
                        ImportRecords.note(source.name, passwords: kept)
                        let skipped = found.skipped > 0 ? " (\(found.skipped.formatted()) skipped: no address)" : ""
                        // Ones that didn't decrypt: said, so an import that
                        // brought nothing says why rather than "0 passwords".
                        let locked = found.undecrypted > 0
                            ? " — \(found.undecrypted.formatted()) couldn't be decrypted with \(source.name)'s key" : ""
                        said[0] = Said(ok: kept > 0 || found.undecrypted == 0,
                                       text: (kept == 1 ? "1 password" : "\(kept.formatted()) passwords") + skipped + locked)
                    case .failure(Chromium.Trouble.noPassphrase):
                        said[0] = Said(ok: false, text: "macOS didn't hand over \(source.name)'s key — allow it and try again")
                    case .failure(Mozilla.Trouble.primaryPassword):
                        said[0] = Said(ok: false, text: "\(source.name) has a primary password: export your passwords from it and bring in the CSV file")
                    case .failure:
                        said[0] = Said(ok: false, text: "No passwords readable in \(source.name)")
                    }
                    group.leave()
                }
            }
        }
        if marks {
            let (added, already, kept) = browser.takeBookmarks(from: source, profile: profile, replacing: replaceBookmarks)
            said[1] = kept
                ? Said(ok: false, text: "Couldn't read all of \(source.name)'s bookmarks: what came from it before was kept, \(added.formatted()) new")
                : Said(ok: true, text: added == 0 && already == 0 ? "No bookmarks in \(source.name)"
                           : already == 0 ? "\(added.formatted()) bookmarks"
                           : "\(added.formatted()) new bookmarks, \(already.formatted()) already here")
        }
        if places {
            group.enter()
            browser.takePlaces(from: source, profile: profile) { count in
                said[2] = Said(ok: true, text: "\(count.formatted()) places")
                group.leave()
            }
        }
        if #available(macOS 15.4, *), !extensions.isEmpty {
            // Each from the store, fresh and checked, one question at a time.
            Task { for id in extensions { await Extensions.shared.install(id: id) } }
            said[3] = Said(ok: true, text: extensions.count == 1 ? "1 extension to confirm" : "\(extensions.count) extensions to confirm")
        }
        if wantsArc, arcCounts[key(source, profile)] != nil, let sidebar = source.arcSidebar(profile: profile) {
            let (spaces, pins) = browser.takeArc(sidebar, from: source, profile: profile)
            ImportRecords.note(source.name, spaces: spaces, pinned: pins)
            func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
            said[4] = Said(ok: true, text: spaces + pins == 0 ? "Arc's spaces and pins were all here already"
                           : "\(count(spaces, "new space")), \(count(pins, "pin"))")
        }
        // From what was read when the sheet counted, not read again here.
        if wantsTabs, bringsTabs(source), let session = preview?.session {
            let got = browser.takeSession(session, from: source, profile: profile)
            func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(one)s" }
            var parts = [count(got.tabs, "open tab")]
            if got.groups > 0 { parts.append(count(got.groups, "new group")) }
            if got.pins > 0 { parts.append(count(got.pins, "pin")) }
            said[5] = Said(ok: true, text: got.tabs + got.pins == 0 ? "\(source.name)'s open tabs were all here already"
                           : parts.joined(separator: ", "))
        }
        group.notify(queue: .main) {
            bringing = false
            brought = said.keys.sorted().compactMap { said[$0] }
        }
    }

    /// One browser to choose, and what it holds.
    private struct Row: View {
        let name: String
        let detail: String
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            HStack(spacing: 12) {
                Circle()
                    .strokeBorder(chosen ? Palette.ink : Palette.faint, lineWidth: chosen ? 4.5 : 1.2)
                    .frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onTapGesture(perform: pick)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }
}

/// Keep the same order across profiles. Empty categories don't offer a
/// switch, and only a source that can supply passwords can ask for a key.
enum WelcomeImport {
    enum Kind { case tabs, bookmarks, history, passwords }

    struct Option: Identifiable {
        let id: Kind
        let title: String
        let symbol: String
        let count: Int
    }

    static func options(_ preview: ImportSource.Preview?, passwords: Bool) -> [Option] {
        guard let preview else { return [] }
        return [
            Option(id: .tabs, title: "Open tabs and groups", symbol: "rectangle.on.rectangle", count: preview.session.tabs),
            Option(id: .bookmarks, title: "Bookmarks and folders", symbol: "pin", count: preview.bookmarks),
            Option(id: .history, title: "History", symbol: "clock", count: preview.places),
            Option(id: .passwords, title: "Passwords", symbol: "key", count: passwords ? preview.passwords : 0)
        ].filter { $0.count > 0 }
    }
}

// The shorter first-run view uses the same counts, profile selection and
// import jobs as Settings. Nothing is read from the keychain for a preview.
private extension ImportPanel {
    func firstImport(_ flow: Welcome) -> some View {
        let detail = brought != nil || bringing || bookmarkFile != nil || confirmingPasswords
        let picker = sourcePicker
        // Move the two full pages. Clipping to the shorter receipt would
        // cut the switches off while they're still moving out.
        return ZStack {
            if detail {
                WelcomeLayout(nil, back: bringing ? nil : {
                    confirmingPasswords = false
                    bookmarkFile = nil
                    brought = nil
                }) { compact in
                    importDetail(flow, compact: compact)
                }
                .transition(.move(edge: .trailing))
            } else {
                WelcomeLayout(nil, back: flow.back) { compact in
                    importChoices(flow, picker: picker, compact: compact)
                }
                .welcomePickerMenu(picker)
                .transition(.move(edge: .leading))
            }
        }
        .clipped()
        .welcomeLandscape(.cable, detail: detail)
        .animation(Motion.welcome, value: detail)
        .onAppear {
            wantsPasswords = false
            wantsArc = false
            wantsTabs = true
            look()
        }
    }

    func importDetail(_ flow: Welcome, compact: Bool) -> some View {
        VStack(spacing: FirstPages.spacing(compact: compact)) {
            if let brought {
                heading("Your pages")
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(brought, id: \.self) { item in
                        Label(item.text, systemImage: item.ok ? "checkmark.circle" : "exclamationmark.circle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.font(.body).welcomePaper()
                WelcomeButton("Continue", action: flow.next)
                    .padding(.bottom, FirstPages.secondarySpace)
            } else if bringing {
                heading("Importing your pages")
                ProgressView().controlSize(.small)
                    .padding(.bottom, FirstPages.secondarySpace)
            } else if let file = bookmarkFile {
                heading("Import bookmarks")
                VStack(spacing: FirstPages.actionSpacing) {
                    Label(file.lastPathComponent, systemImage: "doc").font(.headline)
                    Text("Eden keeps your folders and adds the pages as pins.").font(.body)
                }.welcomePaper()
                VStack(spacing: FirstPages.actionSpacing) {
                    WelcomeButton("Import bookmarks") {
                        bringing = true
                        Task {
                            let result = await browser.takeFile(file)
                            brought = [Said(ok: !result.cancelled && result.bookmarks + result.already > 0, text: result.said)]
                            bookmarkFile = nil
                            bringing = false
                        }
                    }
                    secondary("Cancel") { bookmarkFile = nil }
                }
            } else if confirmingPasswords, let pick {
                heading("Import passwords?")
                Text("Eden saves passwords in your Mac keychain. macOS may ask you to unlock them for \(pick.name).")
                    .multilineTextAlignment(.center).font(.body).welcomePaper()
                VStack(spacing: FirstPages.actionSpacing) {
                    WelcomeButton("Allow and import") {
                        confirmingPasswords = false
                        bring(from: pick)
                    }
                    secondary("Cancel") { confirmingPasswords = false }
                }
            }
        }
    }

    func heading(_ title: String) -> some View {
        Text(title).displayFont(30).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body).padding(.horizontal, 10).frame(minHeight: 26)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    func importChoices(_ flow: Welcome, picker: WelcomePicker<Source>, compact: Bool) -> some View {
        let preview = pick.flatMap { previews[key($0, profile(of: $0))] }
        let options = WelcomeImport.options(preview, passwords: pick?.importsPasswords == true)
        return VStack(spacing: FirstPages.spacing(compact: compact)) {
            heading("Bring your pages with you")
            VStack(spacing: 0) {
                picker.button
                    .disabled(looking)
                    .padding(.bottom, 9)
                Divider()
                // The source and action never move while a profile is counted.
                // Only this space changes, even for an empty or locked source.
                Group {
                    if looking || (pick != nil && preview == nil) {
                        ProgressView().controlSize(.small).accessibilityLabel("Checking profiles")
                    } else if let needsFolder {
                        Text(folderError ?? "Choose the \(needsFolder.name) data folder to let Eden read its profiles.")
                    } else if safari {
                        Text("Export your bookmarks as HTML from Safari, then choose the file here.")
                    } else if pick == nil {
                        Text("Choose an HTML bookmarks file exported from your browser.")
                    } else if options.isEmpty {
                        Text("There’s nothing to import from this profile.")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(options) { option in
                                firstOption(option)
                                    .frame(maxHeight: compact ? 40 : 48)
                                    .overlay(alignment: .top) {
                                        if option.id != options.first?.id { Divider() }
                                    }
                            }
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 120 : 144)
            }
            .font(.body).welcomePaper()
            .welcomePickerCard(picker)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("welcome-import-card")
            VStack(spacing: FirstPages.actionSpacing) {
                importAction(options)
                    .allowsHitTesting(pendingProfile == nil)
                    .accessibilityHidden(pendingProfile != nil)
                    .accessibilityIdentifier("welcome-import-action")
                secondary("Start fresh", action: flow.next)
                    .accessibilityIdentifier("welcome-import-skip")
            }
        }
    }

    @ViewBuilder func importAction(_ options: [WelcomeImport.Option]) -> some View {
        if let needsFolder {
            WelcomeButton("Choose folder…") { if pendingProfile == nil { chooseFolder(for: needsFolder) } }
                .disabled(looking)
        } else if let pick {
            let passwords = wantsPasswords && options.contains { $0.id == .passwords }
            WelcomeButton(passwords ? "Continue to Keychain" : "Import from \(pick.name)") {
                guard pendingProfile == nil else { return }
                if passwords { confirmingPasswords = true }
                else { bring(from: pick) }
            }
            .disabled(looking || !options.contains { selection($0.id).wrappedValue })
        } else {
            WelcomeButton(looking ? "Looking for browsers…" : "Choose bookmarks file…", action: chooseBookmarks)
                .disabled(looking)
        }
    }

    func selection(_ kind: WelcomeImport.Kind) -> Binding<Bool> {
        switch kind {
        case .tabs: $wantsTabs
        case .bookmarks: $wantsBookmarks
        case .history: $wantsHistory
        case .passwords: $wantsPasswords
        }
    }

    func firstOption(_ option: WelcomeImport.Option) -> some View {
        Toggle(isOn: selection(option.id)) {
            HStack(spacing: 10) {
                Image(systemName: option.symbol).frame(width: 18)
                Text(option.title)
                Spacer()
                Text(option.count.formatted()).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityLabel("\(option.title), \(option.count.formatted())")
    }

    enum Source: Hashable {
        case profile(ImportSource, ImportSource.Profile)
        case folder(Chromium.Source)
        case safari, file, scanning
    }

    var sourcePicker: WelcomePicker<Source> {
        var choices = sources.flatMap { item in
            (profiles[item.id] ?? []).map { Source.profile(item, $0) }
        }
        choices += unreadable.map { .folder($0.source) }
        if icons["Safari.app"] != nil { choices.append(.safari) }
        choices.append(.file)
        let current: Source
        if looking { current = .scanning }
        else if let pick, let profile = profiles[pick.id]?.first(where: { $0.id == profile(of: pick) }) {
            current = .profile(pick, profile)
        } else if let needsFolder { current = .folder(needsFolder) }
        else { current = safari ? .safari : .file }
        return WelcomePicker("Browser", symbol: "globe", identifier: "welcome-source",
                             choices: choices, selected: current, choosing: browser.choosing(in: .bring),
                             animation: Motion.welcome, name: sourceName, icon: sourceIcon, select: selectSource)
    }

    func sourceName(_ choice: Source) -> String {
        switch choice {
        case .profile(let source, let profile): source.name + " · " + profile.name
        case .folder(let source):
            unreadable.contains { $0.source == source && $0.partial } ? "More \(source.name) profiles…" : source.name
        case .safari: "Safari"
        case .file: "Bookmarks file…"
        case .scanning: "Looking on this Mac…"
        }
    }

    func selectSource(_ choice: Source) {
        pendingProfile = nil
        switch choice {
        case .profile(let item, let profile):
            if item != pick || profile.id != self.profile(of: item) {
                count(item, selecting: profile.id)
            }
        case .folder, .safari:
            pick = nil
            folderError = nil
            safari = choice == .safari
            if case .folder(let source) = choice { needsFolder = source }
            else { needsFolder = nil }
        case .file: chooseBookmarks()
        case .scanning: break
        }
    }

    func sourceIcon(_ choice: Source) -> Image {
        let fallback = Image(systemName: "globe")
        switch choice {
        case .profile(.chromium(let browser), _), .folder(let browser): return icons[browser.app] ?? fallback
        case .profile(.mozilla(let browser), _): return icons[browser.name + ".app"] ?? fallback
        case .safari: return icons["Safari.app"] ?? fallback
        case .file: return Image(systemName: "doc")
        case .scanning: return fallback
        }
    }

    func appIcon(_ app: String) -> Image? {
        let paths = ["/Applications", NSHomeDirectory() + "/Applications"].map { $0 + "/" + app }
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        return Image(nsImage: NSWorkspace.shared.icon(forFile: path))
    }

    func chooseBookmarks() {
        guard pendingProfile == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html]
        panel.message = "Choose a bookmarks file exported as HTML."
        panel.prompt = "Choose"
        panel.begin { answer in
            if answer == .OK { bookmarkFile = panel.url }
        }
    }
}
