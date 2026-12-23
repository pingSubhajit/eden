import EdenCore
import SwiftUI

enum When {
    private static let ago: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static func said(_ date: Date) -> String {
        ago.localizedString(for: date, relativeTo: Date())
    }

    private static let hour: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    private static let plain: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    /// The time of day. Once a list is grouped by day, that is all a row needs.
    static func clock(_ date: Date) -> String { hour.string(from: date) }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return plain.string(from: date)
    }
}

extension History {
    /// The ranges offered by the Mac's History menu.
    enum Span: String, CaseIterable, Identifiable {
        case lastHour
        case today
        case todayAndYesterday
        case lastDay
        case lastWeek
        case lastMonth
        case all
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .lastHour: return "The last hour"
            case .today: return "Today"
            case .todayAndYesterday: return "Today and yesterday"
            case .lastDay: return "Last 24 hours"
            case .lastWeek: return "Last 7 days"
            case .lastMonth: return "Last 30 days"
            case .all: return "All history"
            case .custom: return "Custom…"
            }
        }

        /// The earliest moment cleared, or nil for all history or an unset custom date.
        func cutoff(now: Date = Date(), calendar: Calendar = .current, custom: Date? = nil) -> Date? {
            switch self {
            case .lastHour:
                return now.addingTimeInterval(-3600)
            case .today:
                return calendar.startOfDay(for: now)
            case .todayAndYesterday:
                let startOfToday = calendar.startOfDay(for: now)
                return calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
            case .lastDay:
                return now.addingTimeInterval(-86_400)
            case .lastWeek:
                return calendar.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 86_400)
            case .lastMonth:
                return calendar.date(byAdding: .day, value: -30, to: now) ?? now.addingTimeInterval(-30 * 86_400)
            case .all:
                return nil
            case .custom:
                return custom
            }
        }
    }
}

/// Kept on the tab so Back can return to the same search and visit.
@Observable
final class HistoryPlace {
    var filter = HistoryFilter()
    var collapsed: Set<Date> = []
    var foldedResults: Set<Date> = []
    var anchor: History.Moment.ID?
    var previous: (filter: HistoryFilter, visit: History.Moment.ID, folded: Set<Date>, month: Date, day: Date?)?
    var selectedDay: Date?
    var month = Date()

    var folded: Set<Date> {
        get { filter == HistoryFilter() ? collapsed : foldedResults }
        set {
            if filter == HistoryFilter() { collapsed = newValue }
            else { foldedResults = newValue }
        }
    }

    func surround(_ visit: History.Moment.ID) {
        if previous == nil { previous = (filter, visit, folded, month, selectedDay) }
        month = visit.date
        selectedDay = Calendar.current.startOfDay(for: visit.date)
        filter = HistoryFilter()
        folded.remove(Calendar.current.startOfDay(for: visit.date))
        anchor = visit
    }

    func restore() {
        guard let previous else { return }
        filter = previous.filter
        folded = previous.folded
        month = previous.month
        selectedDay = previous.day
        anchor = previous.visit
        self.previous = nil
    }
}

struct HistoryPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var sync = Sync.shared
    @Bindable var place: HistoryPlace
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var hunting: Bool
    @State private var visits: [History.Moment] = []
    @State private var days: [Day] = []
    @State private var calendarShown = false
    @State private var rangeShown = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var selecting = false
    @State private var picked: Set<History.Moment.ID> = []
    @State private var marked: History.Moment.ID?
    @State private var destination: Destination?
    @State private var removal: Removal?
    @State private var clearsSpan: History.Span = .lastHour
    @State private var customStart = Calendar.current.startOfDay(for: Date())

    private struct Day: Identifiable {
        let id: Date
        let rows: [History.Moment]

        var title: String {
            let clock = Calendar.current
            if clock.isDateInToday(id) { return "Today" }
            if clock.isDateInYesterday(id) { return "Yesterday" }
            let format = Date.FormatStyle().weekday(.wide).day().month(.wide)
            return id.formatted(clock.isDate(id, equalTo: Date(), toGranularity: .year) ? format : format.year())
        }
    }

    private struct Destination: Identifiable {
        let id = UUID()
        var day: Date?
        var visit: History.Moment.ID?
    }

    private enum Removal {
        case page(History.Moment)
        case selection(Set<History.Moment.ID>)
        case period(History.Span, Date)

        var title: String {
            switch self {
            case .page: return "Remove all visits to this page?"
            case .selection(let ids): return ids.count == 1 ? "Remove this visit?" : "Remove \(ids.count) visits?"
            case .period: return "Clear history?"
            }
        }

        var detail: String {
            switch self {
            case .page(let row): return Address.pretty(row.url) + " · All dates and devices, including hidden results."
            case .selection: return "Other visits will stay in History."
            case .period(let span, let date):
                let period = span == .custom ? "Since " + date.formatted() : span.title
                return "\(period). This applies to all devices and sites, including visits outside this view. Archived tabs in this period are also cleared."
            }
        }
    }

    private var clearing: Binding<Bool> {
        Binding(get: { browser.recallMode == .clearing }, set: { browser.recallMode = $0 ? .clearing : .history })
    }

    var body: some View {
        GeometryReader { box in
            let wide = box.size.width >= 860
            VStack(alignment: .leading, spacing: 16) {
                header(wide: wide, compact: box.size.width < 640)
                filters
                HStack(alignment: .top, spacing: 44) {
                    timeline
                    if wide { dates.frame(width: 226) }
                }
            }
            .padding(.horizontal, box.size.width < 640 ? 16 : 32)
            .padding(.top, box.size.height < 520 ? 16 : 32)
            .frame(maxWidth: 1060, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Palette.ink)
        .onAppear {
            hunting = browser.recallMode != .clearing
            refresh()
            if let anchor = place.anchor { destination = Destination(visit: anchor) }
        }
        .onReceive(browser.history.visitChanges) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .onChange(of: browser.searchFind) { if browser.active?.page?.kind == .history { hunting = true } }
        .onChange(of: sync.historyDevices, initial: true) {
            if let id = place.filter.device, id != sync.device, !sync.historyDevices.contains(where: { $0.id == id }) {
                change { $0.device = nil }
            }
        }
        .alert(removal?.title ?? "", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
               presenting: removal) { action in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { remove(action) }
        } message: { action in
            Text(action.detail + (sync.on ? " Changes sync to your other devices." : ""))
        }
    }

    private func header(wide: Bool, compact: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                Text("History").displayFont(28).fixedSize()
                Spacer(minLength: 0)
                if !compact { deviceMenu }
                if !wide {
                    Button { calendarShown.toggle() } label: { Image(systemName: "calendar") }
                        .buttonStyle(.plain).help("Jump to date")
                        .popover(isPresented: $calendarShown) { calendar.frame(width: 226).padding(16) }
                }
                if !compact { search.frame(maxWidth: 310) }
                actions
            }
            if compact { HStack { deviceMenu; search } }
        }
    }

    private var search: some View {
        Hunt(text: Binding(get: { place.filter.query }, set: { value in change { $0.query = value } }),
             prompt: "Search History", focus: $hunting)
    }

    private var deviceMenu: some View {
        Picker("Device", selection: Binding(get: { place.filter.device }, set: { id in change { $0.device = id } })) {
            Text("All Devices").tag(String?.none)
            Label("This Mac", systemImage: "laptopcomputer").tag(Optional(sync.device))
            ForEach(sync.historyDevices) { device in
                Label(device.name, systemImage: device.kind.symbol).tag(Optional(device.id))
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .buttonStyle(.borderless)
        .frame(maxWidth: 148)
        .accessibilityLabel("History device")
    }

    private var actions: some View {
        Menu {
            Button("Filter by Date…") {
                start = place.filter.range?.lowerBound ?? Calendar.current.startOfDay(for: Date())
                end = place.filter.range?.upperBound ?? Date()
                rangeShown = true
            }
            Button("Select Visits") { selecting = true }.disabled(days.isEmpty || selecting)
            Divider()
            Button("Clear History…") { clearing.wrappedValue = true }
        } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("History options")
        .popover(isPresented: $rangeShown) {
            VStack(alignment: .trailing, spacing: 12) {
                DatePicker("From", selection: $start, in: ...end, displayedComponents: .date)
                DatePicker("To", selection: $end, in: start...max(start, Date()), displayedComponents: .date)
                Button("Apply") {
                    rangeShown = false
                    change { $0.range = min(start, end)...max(start, end) }
                }
            }.padding(16)
        }
        .popover(isPresented: clearing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Clear History").displayFont(20)
                Picker("Time range", selection: $clearsSpan) {
                    ForEach(History.Span.allCases) { span in Text(span.title).tag(span) }
                }
                if clearsSpan == .custom {
                    DatePicker("Since", selection: $customStart, in: ...Date())
                }
                Text("Across all sites and devices in this profile. Cookies and sign-ins stay.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { clearing.wrappedValue = false }
                    Button("Continue…") {
                        clearing.wrappedValue = false
                        removal = .period(clearsSpan, customStart)
                    }
                }
            }.padding(18).frame(width: 320)
        }
    }

    @ViewBuilder private var filters: some View {
        if selecting {
            HStack {
                Text("\(picked.count) selected").foregroundStyle(Palette.muted)
                Spacer()
                Button("Cancel") { finishSelection() }
                Button("Remove…", role: .destructive) { removal = .selection(picked) }.disabled(picked.isEmpty)
            }
        } else if place.previous != nil {
            Button("Back to Results", systemImage: "arrow.backward") {
                place.restore()
                group()
                destination = Destination(visit: place.anchor)
            }.buttonStyle(.plain)
        } else if place.filter.site != nil || place.filter.range != nil {
            HStack {
                if let site = place.filter.site {
                    Button(site, systemImage: "xmark.circle.fill") { change { $0.site = nil } }
                }
                if let range = place.filter.range {
                    Button(range.lowerBound.formatted(date: .abbreviated, time: .omitted) + " – " +
                           range.upperBound.formatted(date: .abbreviated, time: .omitted), systemImage: "xmark.circle.fill") {
                        change { $0.range = nil }
                    }
                }
            }.buttonStyle(.plain).lineLimit(1).foregroundStyle(Palette.muted)
        }
    }

    private var calendar: some View {
        HistoryCalendar(active: Set(days.map(\.id)), jump: jump, selected: $place.selectedDay, month: $place.month)
    }

    private var dates: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                calendar
                Rule()
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days) { day in
                        Button { jump(day.id) } label: {
                            Text(day.title).font(.system(size: 12))
                                .foregroundStyle(day.id == place.selectedDay ? Palette.ink : Palette.muted)
                                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(.bottom, 24)
        }.scrollIndicators(.hidden)
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days) { day in
                        heading(day).id(day.id)
                        if !place.folded.contains(day.id) {
                            ForEach(day.rows) { row in
                                entry(row).id(row.id)
                            }
                        }
                    }
                }.padding(.bottom, 36)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                }
            }
            .overlay {
                if days.isEmpty && browser.history.isLoaded {
                    Text(visits.isEmpty ? "No history yet" : "No matching visits").foregroundStyle(Palette.muted)
                }
            }
            .task(id: destination?.id) { [destination] in
                guard let target = destination else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if let day = target.day { proxy.scrollTo(day, anchor: .top) }
                else if let visit = target.visit { proxy.scrollTo(visit, anchor: .center) }
                marked = target.visit
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                marked = nil
            }
        }
    }

    private func heading(_ day: Day) -> some View {
        let folded = place.folded.contains(day.id)
        return Button {
            withAnimation(still ? nil : Motion.settle) {
                if folded { place.folded.remove(day.id) }
                else {
                    place.folded.insert(day.id)
                    picked.subtract(day.rows.map(\.id))
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(day.title).displayFont(19)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(folded ? 0 : 90)).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityValue(folded ? "Collapsed" : "Expanded")
        .padding(.leading, 8).padding(.top, days.first?.id == day.id ? 12 : 30).padding(.bottom, 10)
    }

    private func entry(_ row: History.Moment) -> some View {
        let remote = row.remote(from: sync.device)
        let name = remote.map { source in sync.historyDevices.first { $0.id == source.id }?.name ?? source.kind.name }
        return HistoryRow(row: row, remote: remote, name: name, selecting: selecting,
                          selected: picked.contains(row.id), marked: marked == row.id) {
            if selecting {
                if !picked.insert(row.id).inserted { picked.remove(row.id) }
            } else {
                place.anchor = row.id
                browser.pageTab(.history)?.go(to: row.url)
            }
        } site: {
            change { $0.site = row.site }
        }
        .contextMenu {
            if !selecting {
                Button("More from \(row.site)") { change { $0.site = row.site } }
                Button("Show Surrounding Pages") {
                    place.surround(row.id)
                    group()
                    destination = Destination(visit: row.id)
                }
                Divider()
                Button("Remove This Visit", role: .destructive) {
                    browser.history.forget(visits: [row.id])
                }
                Button("Remove All Visits to This Page…", role: .destructive) { removal = .page(row) }
            }
        }
    }

    private func jump(_ date: Date) {
        calendarShown = false
        guard let day = days.first(where: { $0.id <= date }) ?? days.last else { return }
        place.selectedDay = day.id
        place.month = day.id
        place.folded.remove(day.id)
        destination = Destination(day: day.id, visit: day.rows.first?.id)
    }

    private func remove(_ action: Removal) {
        switch action {
        case .page(let row): browser.history.forget(row.id.key)
        case .selection(let ids): browser.history.forget(visits: ids)
        case .period(let span, let date): browser.clearHistory(span: span, since: span == .custom ? date : nil)
        }
        finishSelection()
        refresh()
    }

    private func finishSelection() {
        picked.removeAll()
        selecting = false
    }

    private func change(_ edit: (inout HistoryFilter) -> Void) {
        edit(&place.filter)
        place.previous = nil
        place.foldedResults.removeAll()
        place.anchor = nil
        place.selectedDay = nil
        marked = nil
        group()
        destination = days.first.map { Destination(day: $0.id) }
    }

    private func refresh() {
        visits = browser.history.timeline()
        group()
    }

    private func group() {
        let clock = Calendar.current
        let matches = place.filter.matches(in: visits, calendar: clock)
        let grouped = Dictionary(grouping: matches) { clock.startOfDay(for: $0.id.date) }
        days = grouped.map { Day(id: $0.key, rows: $0.value) }.sorted { $0.id > $1.id }
        if selecting {
            let visible = days.filter { !place.folded.contains($0.id) }
            picked.formIntersection(visible.flatMap(\.rows).map(\.id))
        }
    }

    /// A slice of a card: rounded at the top on its first line and at the
    /// bottom on its last, as the whole card would be.
    struct Slice: InsettableShape {
        let first: Bool
        let last: Bool
        var inset: CGFloat = 0

        func path(in rect: CGRect) -> Path {
            let radius: CGFloat = 11 - inset
            let top = first ? radius : 0, bottom = last ? radius : 0
            return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
                .path(in: rect.insetBy(dx: inset, dy: inset))
        }

        func inset(by amount: CGFloat) -> Slice {
            var copy = self
            copy.inset += amount
            return copy
        }
    }

}

private struct HistoryRow: View {
    let row: History.Moment
    let remote: History.Origin?
    let name: String?
    let selecting: Bool
    let selected: Bool
    let marked: Bool
    let activate: () -> Void
    let site: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            if selecting { Image(systemName: selected ? "checkmark.circle.fill" : "circle") }
            Mark(icon: Favicons.shared.cached(for: row.url),
                 letter: row.site.first.map { String($0).uppercased() } ?? "•", size: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title.isEmpty ? Address.pretty(row.url) : row.title).font(.system(size: 13))
                if selecting {
                    Text(row.site).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                } else {
                    Text(row.site).onTapGesture(perform: site)
                        .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .help("More from \(row.site)")
                }
            }.lineLimit(1)
            Spacer(minLength: 6)
            if let remote {
                Image(systemName: remote.kind.symbol).font(.system(size: 12)).foregroundStyle(Palette.muted)
                    .help(name ?? remote.kind.name).accessibilityLabel(name ?? remote.kind.name)
            }
            Text(When.clock(row.id.date)).font(.system(size: 11.5)).monospacedDigit()
                .foregroundStyle(Palette.muted).fixedSize()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(selected || marked ? Palette.wash : hovering ? Palette.hover : .clear,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: activate)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { activate() }
        .accessibilityActions { if !selecting { Button("More from \(row.site)", action: site) } }
        .help(row.url.absoluteString)
    }
}

struct DownloadsPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var loot: Loot
    @ObservedObject var fetches: Fetches
    /// Under the downloads button or in the side panel (Settings ›
    /// Downloads › Open Downloads): the same list in a narrower place, with
    /// its own title line and cross instead of the plate's.
    let compact: Bool
    let close: (() -> Void)?

    init(browser: Browser, loot: Loot, compact: Bool = false, close: (() -> Void)? = nil) {
        self.browser = browser
        self.loot = loot
        self.fetches = browser.fetches
        self.compact = compact
        self.close = close
    }

    var body: some View {
        if compact { small } else { plate }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Downloads")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Door(icon: "folder", help: "Open the Downloads Folder") {
                    NSWorkspace.shared.open(browser.downloadsFolder)
                }
                if let close { Door(icon: "xmark", help: "Close", act: close) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            list
                .padding(12)
            if !loot.kept.isEmpty {
                Spacer(minLength: 0)
                Rectangle().fill(Palette.hairline).frame(height: 1)
                HStack {
                    Spacer()
                    Pill("Clear list") { loot.forgetAll() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var plate: some View {
        Plate("Downloads", width: 560, close: close ?? { browser.hoarding = false }) {
            list
        } foot: {
            HStack {
                Text(loot.kept.isEmpty ? "Files land in \(browser.downloadsFolder.lastPathComponent)"
                     : "Clearing the list leaves the files where they are")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                Spacer()
                if !loot.kept.isEmpty {
                    Pill("Clear list") { loot.forgetAll() }
                }
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        if fetches.entries.isEmpty && loot.kept.isEmpty {
            Card { Nothing("Nothing downloaded yet.") }
        } else {
            FadingScroll(spotlight: fetches.spotlight) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !fetches.entries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Caption("Current downloads")
                            Card {
                                ForEach(Array(fetches.entries.enumerated()), id: \.element.id) { index, entry in
                                    if index > 0 { Rule() }
                                    FetchRow(
                                        entry: entry,
                                        pause: { browser.pauseDownload(entry) },
                                        resume: { browser.resumeDownload(entry) },
                                        retry: { browser.retryDownload(entry) },
                                        cancel: { browser.cancelDownload(entry) }
                                    )
                                    .id(entry.id)
                                }
                            }
                        }
                    }

                    if !loot.kept.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Caption("Completed")
                            Card {
                                ForEach(Array(loot.kept.enumerated()), id: \.element.id) { index, keep in
                                    if index > 0 { Rule() }
                                    KeptRow(
                                        keep: keep,
                                        open: { loot.open(keep) },
                                        reveal: { loot.reveal(keep) },
                                        forget: { loot.forget(keep) }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 2)
            }
            // Hairlines from edge to edge, as Settings' are: the cards hold
            // icons, not text, at the inset a rule would start from.
            .environment(\.ruleInset, 0)
            .listHeight(420)
        }
    }

    /// The list's scroll, fading out at its foot while more lies below
    /// rather than cutting a line in half; less as the end comes up, and
    /// not at all once it is in view. A mask, so it is the same in light
    /// and dark and over whatever the list is drawn on.
    private struct FadingScroll<Content: View>: View {
        let spotlight: UUID?
        @ViewBuilder let content: () -> Content
        /// Where the list ends, and how tall the scroll is: the end lies
        /// below the foot by the difference.
        @State private var end: CGFloat = 0
        @State private var height: CGFloat = 0
        private let fade: CGFloat = 24
        private static var space: String { "downloads.list" }

        var body: some View {
            ScrollViewReader { proxy in
                scroll.onChange(of: spotlight, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }

        private var scroll: some View {
            ScrollView {
                content()
                    // Read where it is rather than sent up as a preference:
                    // one from inside the scroll never came out of it here.
                    .background(GeometryReader { list in
                        let bottom = list.frame(in: .named(Self.space)).maxY
                        Color.clear
                            .onAppear { end = bottom }
                            .onChange(of: bottom) { _, new in end = new }
                    })
            }
            .coordinateSpace(name: Self.space)
            // Measured beside the scroll, not around it, so it sizes itself
            // as it always has.
            .background(GeometryReader { view in
                Color.clear
                    .onAppear { height = view.size.height }
                    .onChange(of: view.size.height) { _, new in height = new }
            })
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(1 - min(1, max(0, end - height) / fade))],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                }
            }
        }
    }

    private struct FetchRow: View {
        @ObservedObject var entry: FetchEntry
        let pause: () -> Void
        let resume: () -> Void
        let retry: () -> Void
        let cancel: () -> Void

        private var bytes: String {
            let received = ByteCountFormatter.string(fromByteCount: entry.completedBytes, countStyle: .file)
            guard entry.totalBytes > 0 else { return received + " downloaded" }
            let total = ByteCountFormatter.string(fromByteCount: entry.totalBytes, countStyle: .file)
            return "\(received) of \(total)"
        }

        private var stateLabel: String {
            switch entry.state {
            case .downloading: return entry.stalled ? "Stalled" : "Downloading"
            case .pausing: return entry.stopping
            case .paused: return "Paused"
            case .resuming: return "Resuming…"
            case .failed: return "Failed"
            }
        }

        private var icon: String {
            switch entry.state {
            case .downloading, .pausing, .resuming: return "arrow.down.circle"
            case .paused: return "pause.circle"
            case .failed: return "exclamationmark.circle"
            }
        }

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 18)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 7) {
                        if let fraction = entry.fraction {
                            // Grey, as the ring in the chrome is.
                            Capsule()
                                .fill(Palette.hairline)
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(Palette.ink.opacity(0.6))
                                        .frame(width: 68 * min(1, max(0, fraction)))
                                }
                                .frame(width: 68, height: 3)
                        }
                        Text("\(stateLabel) · \(bytes)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if case .failed = entry.state {
                        Text(entry.errorDescription ?? "The download failed.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 4)
                controls
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Palette.ink.opacity(entry.spotlit ? 0.07 : 0))
            .animation(.easeOut(duration: 0.3), value: entry.spotlit)
            .contentShape(Rectangle())
            .contextMenu { if let address = entry.address { CopyAddress(address: address) } }
        }

        @ViewBuilder
        private var controls: some View {
            switch entry.state {
            case .downloading:
                HStack(spacing: 4) {
                    if entry.canPause { Quick("Pause", act: pause) }
                    Quick("Cancel", act: cancel)
                }
            case .pausing:
                HStack(spacing: 4) {
                    Quick(entry.stopping, act: {})
                        .disabled(true)
                    Quick("Cancel", act: cancel)
                }
            case .paused:
                HStack(spacing: 4) {
                    if entry.canResume {
                        Quick("Resume", act: resume)
                    } else if entry.canRetry {
                        Quick("Retry", act: retry)
                            .help("Start the download again from the beginning")
                    }
                    Quick("Remove", act: cancel)
                }
            case .resuming:
                HStack(spacing: 4) {
                    Quick("Resuming…", act: {})
                        .disabled(true)
                    Quick("Cancel", act: cancel)
                }
            case .failed:
                HStack(spacing: 4) {
                    if entry.canResume { Quick("Resume", act: resume) }
                    if entry.canRetry {
                        Quick("Retry", act: retry)
                            .help("Start the download again from the beginning")
                    }
                    Quick("Remove", act: cancel)
                }
            }
        }
    }

    private struct KeptRow: View {
        let keep: Keep
        let open: () -> Void
        let reveal: () -> Void
        let forget: () -> Void

        @State private var hovering = false

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: keep.stillThere ? "doc" : "doc.badge.ellipsis")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(keep.stillThere ? Palette.muted : Palette.faint)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(keep.name)
                        .font(.system(size: 13))
                        .foregroundStyle(keep.stillThere ? Palette.ink : Palette.faint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(keep.from.isEmpty ? When.said(keep.date) : "\(keep.from) · \(When.said(keep.date))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if hovering {
                    if keep.stillThere { Quick("Show in Finder", act: reveal) }
                    Quick("Remove", tint: .red.opacity(0.75), act: forget)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .contextMenu { if let address = keep.address { CopyAddress(address: address) } }
            .onTapGesture { if keep.stillThere { open() } }
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    /// A row's right-click, for handing the download to another app.
    private struct CopyAddress: View {
        let address: String

        var body: some View {
            Button("Copy Address") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
            }
        }
    }
}
