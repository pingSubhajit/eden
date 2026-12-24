import Combine
import EdenCore
import SwiftUI

/// Keep the place in the list with its tab, including while a result is
/// open. The rows themselves are read afresh so a deletion stays deleted.
@Observable
final class HistoryState: Identifiable, Hashable {
    let id = UUID()
    var query = ""
    var site: String?
    var device: String?
    var focus = 0
    var chosenDay: DateComponents?

    // The phone's bar stays above the navigation stack, even while a
    // swipe back is in progress. The page still owns filtering and jumps.
    enum Input {
        case search(String)
        case jump(Date)
    }
    let input = PassthroughSubject<Input, Never>()
    let endEditing = PassthroughSubject<Void, Never>()
    private var collapsed: Set<Date> = []
    // Searching should reveal every match, then leave the timeline as it was.
    var collapsedResults: Set<Date> = []

    var folded: Set<Date> {
        get { query.isEmpty && site == nil && device == nil ? collapsed : collapsedResults }
        set {
            if query.isEmpty && site == nil && device == nil { collapsed = newValue }
            else { collapsedResults = newValue }
        }
    }
    @ObservationIgnored var anchor: History.Moment.ID?

    static func == (lhs: HistoryState, rhs: HistoryState) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct HistoryPage: View {
    let browser: Browser
    let state: HistoryState
    let phone: Bool
    private static let listWidth: CGFloat = 710
    private static let calendarWidth: CGFloat = 260
    private static let columnGap: CGFloat = 12
    static let maximumWidth = listWidth + columnGap + calendarWidth + 24
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var searching: Bool
    @State private var destination: Destination?
    @AccessibilityFocusState(for: .voiceOver) private var focusedVisit: History.Moment.ID?
    @State private var visits: [History.Moment] = []
    @State private var days: [Day] = []
    @State private var loaded = false
    @State private var calendarShown = false
    @State private var selecting = false
    @State private var picked: Set<History.Moment.ID> = []
    @State private var highlighted: History.Moment.ID?
    @State private var clearing: HistoryRange?
    @State private var deleting = false

    /// A second jump to the same visit should restart its highlight.
    private struct Destination: Identifiable {
        let id = UUID()
        let visit: History.Moment.ID
        var day: Date?
        var anchor: UnitPoint = .top
        var mark = false
    }

    private struct Day: Identifiable {
        let id: Date
        let rows: [History.Moment]

        var title: String {
            if Calendar.current.isDateInToday(id) { return "Today" }
            if Calendar.current.isDateInYesterday(id) { return "Yesterday" }
            let format = Date.FormatStyle().weekday(.wide).day().month(.wide)
            return id.formatted(Calendar.current.isDate(id, equalTo: Date(), toGranularity: .year) ? format : format.year())
        }
    }

    @ViewBuilder var body: some View {
        if phone {
            page.onReceive(state.input) { input in
                switch input {
                case .search(let text): searchFor(text)
                case .jump(let date): jump(to: date)
                }
            }
        } else {
            page
                .searchable(text: Binding(get: { state.query }, set: searchFor),
                            placement: .toolbar, prompt: "Search History")
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .searchFocused($searching)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }

    private var page: some View {
        GeometryReader { room in
            let wide = !phone && room.size.width >= 880 && !typeSize.isAccessibilitySize
            let inset: CGFloat = phone ? 18 : (room.size.width > 540 ? 24 : 16)
            ScrollViewReader { proxy in
                HStack(alignment: .top, spacing: Self.columnGap) {
                    VStack(spacing: 0) {
                        siteFilter.padding(.horizontal, inset)
                        timeline(inset: inset)
                    }
                    .frame(maxWidth: Self.listWidth)
                    if wide {
                        VStack(spacing: 8) {
                            // Give spare height to the date list, not the weeks.
                            HistoryCalendar(state: state, jump: jump(to:)).fixedSize(horizontal: false, vertical: true)
                            Divider()
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(days) { day in
                                        Button { jump(day) } label: {
                                            Text(day.title).font(.footnote).foregroundStyle(Palette.muted)
                                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(HistoryPress())
                                    }
                                }
                            }
                        }
                        .frame(width: Self.calendarWidth)
                        .padding(.top, 10).padding(.trailing, inset)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbar {
                    if phone {
                        ToolbarItem(placement: .principal) {
                            if selecting { title }
                            else { phoneDeviceMenu }
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarLeading) {
                            title.fixedSize().padding(.leading, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                        if !selecting {
                            ToolbarItem(placement: .topBarLeading) { deviceMenu(compact: room.size.width < 640) }
                        }
                        if !wide && !selecting {
                            ToolbarItem(placement: .topBarTrailing) { dateButton }
                            ToolbarSpacer(.fixed, placement: .topBarTrailing)
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) { actions }
                }
                .onAppear {
                    let anchor = state.anchor
                    refresh()
                    if let anchor { destination = Destination(visit: anchor) }
                }
                .task(id: destination?.id) { [destination] in
                    guard let target = destination else { return }
                    // Let the filtered sections settle before asking for a row.
                    // A new search or jump cancels both the old scroll and its fade.
                    await Task.yield()
                    guard !Task.isCancelled, self.destination?.id == target.id else { return }
                    if let day = target.day { proxy.scrollTo(day, anchor: .top) }
                    else { proxy.scrollTo(target.visit, anchor: target.anchor) }
                    if target.mark {
                        highlighted = target.visit
                        focusedVisit = target.visit
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        highlighted = nil
                    }
                    self.destination = nil
                }
                .onDisappear {
                    destination = nil
                    highlighted = nil
                }
                .onChange(of: searching) { if searching { calendarShown = false } }
                .onChange(of: devices, initial: true) {
                    if let id = state.device, id != browser.sync?.device, !devices.contains(where: { $0.id == id }) {
                        state.device = nil
                        filter()
                    }
                }
                .onChange(of: wide) { if wide { calendarShown = false } }
                .onChange(of: state.focus) { searching = true }
            }
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.ground)
        .onReceive(browser.history.visitChanges) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .confirmationDialog("Clear history?", isPresented: Binding(
            get: { clearing != nil }, set: { if !$0 { clearing = nil } }
        ), presenting: clearing) { span in
            Button("Clear History", role: .destructive) {
                browser.clearHistory(since: span.cutoff)
                state.site = nil
                state.query = ""
                destination = nil
                highlighted = nil
                refresh()
            }
        } message: { span in
            Text("\(span.rawValue). This also removes recently closed pages in that period. History changes sync to your other devices when sync is on.")
        }
        .confirmationDialog("Remove selected visits?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Remove \(picked.count)", role: .destructive) {
                remove(picked)
                finishSelection()
            }
        }
    }

    private var title: some View {
        Text("History").displayFont(phone ? 24 : 28).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("history-title")
    }

    @ViewBuilder private var actions: some View {
        if selecting {
            Button("Cancel", systemImage: "xmark") { finishSelection() }
                .accessibilityIdentifier("history-cancel")
            Button("Remove \(picked.count)", systemImage: "trash") { deleting = true }
                .accessibilityIdentifier("history-remove")
                .disabled(picked.isEmpty)
                .animation(Motion.quick, value: picked.isEmpty)
        } else {
            Menu {
                Button("Select", systemImage: "checkmark.circle") {
                    endSearch()
                    calendarShown = false
                    destination = nil
                    highlighted = nil
                    withAnimation(still ? nil : Motion.settle) { selecting = true }
                }
                .disabled(days.isEmpty)
                Menu("Clear History", systemImage: "trash") {
                    ForEach(HistoryRange.allCases, id: \.self) { span in
                        Button(span.rawValue, role: .destructive) { clearing = span }
                    }
                }
                .accessibilityIdentifier("clear-history")
            } label: {
                Label("History options", systemImage: "ellipsis").labelStyle(.iconOnly)
            }
            .accessibilityIdentifier("history-options")
        }
    }

    private var siteFilter: some View {
        VStack(spacing: 0) {
            if let site = state.site {
                Button {
                    state.site = nil
                    filter()
                } label: {
                    Label(site, systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Remove filter for \(site)")
                .accessibilityIdentifier("history-site")
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .animation(still ? nil : Motion.settle, value: state.site)
    }

    private func endSearch() {
        if phone { state.endEditing.send() }
        else { searching = false }
    }

    private func searchFor(_ value: String) {
        guard value != state.query else { return }
        state.query = value
        filter()
    }

    private var devices: [HistoryDevice] { browser.sync?.historyDevices ?? [] }

    private var localDevice: DeviceTabs.Kind { phone ? .iphone : .ipad }
    private var selectedDevice: HistoryDevice? { devices.first { $0.id == state.device } }
    private var deviceName: String {
        state.device == nil ? "All Devices" : (selectedDevice?.name ?? "This \(localDevice.name)")
    }

    private var devicePicker: some View {
        Picker("Device", selection: Binding(get: { state.device }, set: { id in
            guard id != state.device else { return }
            state.device = id
            filter()
        })) {
            Label("All Devices", systemImage: "desktopcomputer.and.macbook").tag(String?.none)
            if let local = browser.sync?.device {
                Label("This \(localDevice.name)", systemImage: localDevice.symbol).tag(Optional(local))
            }
            ForEach(devices) { device in
                Label(device.name, systemImage: device.kind.symbol).tag(Optional(device.id))
            }
        }
    }

    private var phoneDeviceMenu: some View {
        Menu {
            devicePicker
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Text("History").displayFont(state.device == nil ? 24 : 20)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                }
                if state.device != nil {
                    Text(deviceName).font(.caption2).foregroundStyle(Palette.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("History")
        .accessibilityValue(deviceName)
        .accessibilityHint("Filter by device")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("history-title")
    }

    private func deviceMenu(compact: Bool) -> some View {
        Menu {
            devicePicker
        } label: {
            HStack(spacing: 5) {
                if compact {
                    Image(systemName: state.device == nil ? "desktopcomputer.and.macbook" : selectedDevice?.kind.symbol ?? localDevice.symbol)
                } else {
                    Text(deviceName).lineLimit(1).fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline)
        }
        .accessibilityLabel(deviceName)
        .accessibilityIdentifier("history-devices")
    }

    private var dateButton: some View {
        Button("Jump to date", systemImage: "calendar") {
            endSearch()
            calendarShown = true
        }
        .accessibilityIdentifier("history-calendar")
        .historyCalendar(state: state, shown: $calendarShown, jump: jump(to:))
    }

    private func jump(to target: Date) {
        if let day = days.first(where: { $0.id <= target }) ?? days.last { jump(day) }
    }

    private func jump(_ day: Day) {
        calendarShown = false
        endSearch()
        state.folded.remove(day.id)
        if let first = day.rows.first {
            destination = Destination(visit: first.id, day: day.id, mark: true)
        }
    }

    private func dateHeading(_ day: Day, inset: CGFloat) -> some View {
        let folded = state.folded.contains(day.id)
        return Button {
            withAnimation(still ? nil : Motion.settle) {
                if folded {
                    state.folded.remove(day.id)
                } else {
                    state.folded.insert(day.id)
                    // Never leave hidden visits queued for deletion.
                    if selecting { picked.subtract(day.rows.map(\.id)) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(day.title).displayFont(20).foregroundStyle(Palette.ink)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(folded ? 0 : (direction == .rightToLeft ? -90 : 90)))
                    .foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.title)
        .accessibilityValue(folded ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("history-day")
        .listRowInsets(EdgeInsets(top: day.id == days.first?.id ? 8 : 36, leading: inset,
                                  bottom: 4, trailing: inset))
        .listRowSeparator(.hidden)
        .listRowBackground(Palette.ground)
    }

    private func timeline(inset: CGFloat) -> some View {
        List {
            ForEach(days) { day in
                // An ordinary row scrolls with its visits. Pinned section
                // headers otherwise put a strip of material across the list.
                dateHeading(day, inset: inset).id(day.id)
                if !state.folded.contains(day.id) {
                    ForEach(day.rows) { row in
                        entry(row)
                            .swipeActions {
                                if !selecting {
                                    Button("Remove", systemImage: "trash", role: .destructive) {
                                        remove([row.id])
                                    }
                                }
                            }
                            .onGeometryChange(for: Bool.self) { geometry in
                                let frame = geometry.frame(in: .named("history-list"))
                                return frame.minY <= 44 && frame.maxY > 44
                            } action: { top in
                                if top { state.anchor = row.id }
                            }
                            .listRowInsets(EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Palette.ground)
                    }
                }
            }
        }
        .coordinateSpace(name: "history-list")
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            ZStack {
                if loaded && days.isEmpty {
                    ContentUnavailableView(state.query.isEmpty && state.site == nil && state.device == nil ? "No History" : "Nothing Found",
                                           systemImage: "clock")
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
            .animation(Motion.quick, value: loaded && days.isEmpty)
        }
    }

    private func entry(_ row: History.Moment) -> some View {
        let site = row.site
        let origin = row.remote(from: browser.sync?.device)
        let source = origin.map { remote in devices.first { $0.id == remote.id }?.name ?? remote.kind.name }
        let selected = picked.contains(row.id)
        let marked = highlighted == row.id
        let title = row.title.isEmpty ? Address.pretty(row.url) : row.title
        return HStack(spacing: ColumnLook.spacing) {
            if selecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .contentTransition(.opacity)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            SiteMark(url: row.url, icon: browser.icons.knownIcon(for: row.url), size: ColumnLook.mark)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .allowsHitTesting(false)
                Button { showSite(site) } label: {
                    Text(site).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                        // Include the gap below the site without shifting the title.
                        .padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(!selecting)
                .padding(.horizontal, -6).padding(.top, -2).padding(.bottom, -5)
            }
            Spacer(minLength: 0)
            if let origin {
                Image(systemName: origin.kind.symbol)
                    .font(.caption).foregroundStyle(Palette.muted)
                    .allowsHitTesting(false)
            }
            Text(row.id.date, style: .time)
                .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: true, vertical: false)
                .allowsHitTesting(false)
        }
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .background {
            // The site name has its own action. The rest of the row is a
            // button so scrolling, swiping and dragging cancel its press.
            Button { activate(row) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(HistoryPress(lit: selected || marked, showsPress: !selecting))
        }
        .animation(Motion.quick, value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(site), \(row.id.date.formatted(date: .omitted, time: .shortened))")
        .accessibilityValue(source ?? "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { activate(row) }
        .accessibilityActions {
            if !selecting { Button("More from \(site)") { showSite(site) } }
        }
        .accessibilityFocused($focusedVisit, equals: row.id)
        .accessibilityIdentifier("history-row")
        .contextMenu {
            if !selecting {
                Button("Show surrounding pages", systemImage: "clock") {
                    state.site = nil
                    state.device = nil
                    state.query = ""
                    endSearch()
                    state.folded.remove(Calendar.current.startOfDay(for: row.id.date))
                    group()
                    destination = Destination(visit: row.id, anchor: .center, mark: true)
                }
                OpenInNewTab(browser: browser, url: row.url, source: browser.active)
                Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = row.url }
                Button("Remove", systemImage: "trash", role: .destructive) {
                    remove([row.id])
                }
            }
        }
        .draggable(row.url)
    }

    private func activate(_ row: History.Moment) {
        if selecting {
            if !picked.insert(row.id).inserted { picked.remove(row.id) }
        } else {
            endSearch()
            browser.openFromHistory(row.url, state: state)
        }
    }

    private func finishSelection() {
        withAnimation(still ? nil : Motion.settle) {
            selecting = false
            picked = []
        }
    }

    private func remove(_ ids: Set<History.Moment.ID>) {
        browser.history.forget(visits: ids)
        // Only close the gap for a local removal. Background sync and
        // typing should never animate a whole list of changes.
        withAnimation(still ? nil : Motion.settle) {
            visits.removeAll { ids.contains($0.id) }
            group()
        }
    }

    private func showSite(_ site: String) {
        endSearch()
        state.site = site
        state.query = ""
        filter()
    }

    private func filter() {
        state.collapsedResults.removeAll()
        highlighted = nil
        group()
        destination = days.first?.rows.first.map {
            Destination(visit: $0.id, day: days.first?.id)
        }
    }

    private func refresh() {
        visits = browser.history.timeline()
        group()
        loaded = browser.history.isLoaded
    }

    private func group() {
        let calendar = Calendar.current
        let rows = HistoryFilter(query: state.query, site: state.site, device: state.device).matches(in: visits)
        let grouped = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.id.date) }
        days = grouped.map { Day(id: $0.key, rows: $0.value) }.sorted { $0.id > $1.id }
        if selecting {
            // Clearing a filter can restore folded days.
            let visible = days.lazy.filter { !state.folded.contains($0.id) }
            picked.formIntersection(visible.flatMap(\.rows).map(\.id))
        }
    }
}

private struct HistoryCalendar: View {
    let state: HistoryState
    let jump: (Date) -> Void

    var body: some View {
        // A jump can be repeated, including to today. DatePicker ignores
        // taps on its selected date. Keep just the last tap in this picker.
        let clock = Calendar.current
        let selection = Binding<Set<DateComponents>>(
            get: { state.chosenDay.map { [$0] } ?? [] },
            set: { dates in
                guard let choice = dates.first(where: { $0 != state.chosenDay }) ?? state.chosenDay,
                      let date = clock.date(from: choice) else { return }
                state.chosenDay = choice
                jump(clock.startOfDay(for: date))
            }
        )
        return MultiDatePicker("Jump to date", selection: selection, in: ..<Date.now)
    }
}

extension View {
    func historyCalendar(state: HistoryState, shown: Binding<Bool>, jump: @escaping (Date) -> Void) -> some View {
        popover(isPresented: shown) {
            HistoryCalendar(state: state) { date in
                shown.wrappedValue = false
                jump(date)
            }
            .frame(idealWidth: 320)
            .padding()
            .presentationCompactAdaptation(horizontal: .popover, vertical: .sheet)
        }
    }
}

private struct HistoryPress: ButtonStyle {
    var lit = false
    // In Select mode the checkmark and fill should appear together. A
    // separate press fill fades out before the selection reaches the row.
    var showsPress = true

    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, lit: lit, pressed: showsPress && configuration.isPressed)
    }

    private struct Face: View {
        let label: ButtonStyleConfiguration.Label
        let lit: Bool
        let pressed: Bool
        @State private var hovering = false

        var body: some View {
            label
                .background {
                    RoundedRectangle(cornerRadius: ColumnLook.radius)
                        .fill(pressed || lit ? Palette.selection : hovering ? Palette.hover : .clear)
                        .padding(.horizontal, -ColumnLook.edge)
                        .animation(pressed ? nil : Motion.quick, value: pressed)
                        .animation(Motion.quick, value: hovering)
                        .animation(Motion.quick, value: lit)
                }
                .onHover { hovering = $0 }
        }
    }
}
