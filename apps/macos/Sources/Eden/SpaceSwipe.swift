import EdenCore
import SwiftUI

// Spaces, paged through: in the column, two fingers sideways go from one to
// the next, the rows following them, as in Arc — or a mouse wheel's notch,
// one space at a time, or the mouse's back and forward buttons with the
// pointer over the tabs. Past the last space a new one is made in place.
// The space's icon turns over as it goes (see SpaceDot).

/// The swipe between spaces. It reads the trackpad's own scroll events
/// before anything else sees them, and takes only a gesture that starts over
/// the tabs and sets off clearly sideways; everything else (scrolling the
/// tabs) goes on as it would have.
@MainActor
final class SpaceSwipe {
    static let shared = SpaceSwipe()

    private weak var browser: Browser?
    private var monitor: Any?
    private var buttons: Any?
    private enum Axis { case undecided, across, along }
    private var axis = Axis.undecided
    private var tracking = false
    /// The glide after a swipe that was taken, which is taken too.
    private var gliding = false
    private var gathered = CGSize.zero
    /// When the wheel last turned over the bar, whether a space came of it
    /// or not. A spin of the wheel is a run of notches close together, and
    /// it brings one space: the next waits for the wheel to have rested.
    private var notched = Date.distantPast
    /// Until when a new gesture is let go by: the hand that just brought a
    /// space is often still moving, and its next stroke would take one more.
    private var resting = Date.distantPast
    /// A gesture let go by while resting, kept whole, glide included.
    private var ignoring = false

    /// How long after a space comes before another can.
    static let rest: TimeInterval = 0.4
    static let travel = Animation.easeOut(duration: 0.22)

    /// How far the fingers have to go for the next space to come.
    static let enough: CGFloat = 50

    func start(for browser: Browser) {
        self.browser = browser
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            MainActor.assumeIsolated { SpaceSwipe.shared.takes(event) } ? nil : event
        }
        buttons = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe]) { event in
            MainActor.assumeIsolated { SpaceSwipe.shared.pressed(event) } ? nil : event
        }
    }

    /// The mouse's back and forward buttons over the tabs: the space before,
    /// or the one after. Over the page they stay the page's back and forward
    /// (PageView.otherMouseDown). Past the last space, as with the wheel,
    /// the card for a new one.
    ///
    /// Most mice send them as buttons 3 and 4. A Logitech mouse set up with
    /// Logi Options+, Logitech's own driver, doesn't: it turns them into the
    /// swipe a trackpad sends for going back or forward a page — deltaX 1
    /// for back, -1 for forward, which is how Safari reads it. A swipe of
    /// that kind over the tabs is taken the same way, whoever sends it.
    private func pressed(_ event: NSEvent) -> Bool {
        let step: Int
        switch event.type {
        case .otherMouseDown where event.buttonNumber == 3: step = -1
        case .otherMouseDown where event.buttonNumber == 4: step = 1
        case .swipe where event.deltaX != 0: step = event.deltaX > 0 ? -1 : 1
        default: return false
        }
        guard let browser = Browsers.browser(for: event.window), !browser.isPopup, browser.prefs.usesSpaces,
              !browser.folded || browser.peeking, overTabs(event, in: browser) else { return false }
        self.browser = browser
        let here = browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
        let target = here + step
        if let other = beyond(browser, target) {
            leave(browser, for: other, step: step)
        } else if target >= 0, target <= browser.spaces.count {
            slide(browser, to: target, from: here)
        }
        return true
    }

    /// With profiles in one window, past this window's first space or its
    /// last: the space of the profile that comes before or after.
    private func beyond(_ browser: Browser, _ target: Int) -> UUID? {
        if target < 0 { return browser.spaceBeyond(-1) }
        if target >= browser.spaces.count, !browser.makingSpace { return browser.spaceBeyond(1) }
        return nil
    }

    /// Off to another profile's space: this window's rows go the way the
    /// fingers went, and that profile's window takes this one's place, its
    /// rows coming in from the other side (see OneWindow.swift).
    private func leave(_ browser: Browser, for space: UUID, step: Int) {
        let width = browser.prefs.columnWidth
        browser.spaceStep = step
        resting = Date().addingTimeInterval(SpaceSwipe.rest)
        browser.spaceSwipeOffset.toward = SpaceWash(Spaces.known[space])
        carry(browser, to: CGFloat(-step) * width) {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                browser.switchSpace(to: space)
                browser.spaceSwipe = 0
            }
            guard let next = Browsers.front, next !== browser, next.spaceID == space else { return }
            self.browser = next
            next.spaceStep = step
            guard !Motion.reduced else { return }
            // The other window has already faded to this space.
            next.spaceSwipeOffset.toward = next.wash
            withTransaction(still) { next.spaceSwipe = CGFloat(step) * width }
            withAnimation(Self.travel) { next.spaceSwipe = 0 }
        }
    }

    /// The rows carried on to `offset`, where the next space's lie, and then
    /// `arrived`. With Reduce Motion on nothing travels: `arrived` at once,
    /// and the space is simply there, as a swipe let go short already
    /// snaps back without moving (Motion.settle).
    private func carry(_ browser: Browser, to offset: CGFloat, then arrived: @escaping () -> Void) {
        guard !Motion.reduced else { return arrived() }
        withAnimation(Self.travel, completionCriteria: .removed) {
            browser.spaceSwipe = offset
        } completion: {
            arrived()
        }
    }

    /// Where the tabs are: the column.
    private func overTabs(_ event: NSEvent, in browser: Browser) -> Bool {
        guard !browser.welcoming, let window = event.window, window === browser.window else { return false }
        return browser.prefs.sidePosition == .right
            ? event.locationInWindow.x >= window.frame.width - browser.prefs.columnWidth
            : event.locationInWindow.x < browser.prefs.columnWidth
    }

    /// True for an event the swipe keeps for itself.
    private func takes(_ event: NSEvent) -> Bool {
        // The window the fingers are over, at the start of a gesture or a
        // turn of the wheel; the rest of a gesture stays with it.
        if event.phase == .began || !event.hasPreciseScrollingDeltas, let over = Browsers.browser(for: event.window) {
            browser = over
        }
        guard let browser, browser.prefs.usesSpaces, !browser.folded || browser.peeking else { return false }
        // A mouse wheel over the tabs: a notch sideways brings one space,
        // only a notch more sideways than up or down: scrolling the tabs is
        // never taken for it.
        if !event.hasPreciseScrollingDeltas {
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            let step = abs(dx) > abs(dy) ? dx : 0
            guard step != 0, overTabs(event, in: browser) else { return false }
            let now = Date()
            let rested = now.timeIntervalSince(notched) > 0.3 && now > resting
            notched = now
            guard rested else { return true }
            let here = browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
            let target = here + (step < 0 ? 1 : -1)
            if let other = beyond(browser, target) {
                leave(browser, for: other, step: target - here)
            } else if target >= 0, target <= browser.spaces.count {
                slide(browser, to: target, from: here)
            }
            return true
        }
        if !event.momentumPhase.isEmpty { return gliding }
        switch event.phase {
        case .began:
            gliding = false
            ignoring = false
            // Only a gesture that starts over the tabs.
            guard overTabs(event, in: browser) else {
                tracking = false
                return false
            }
            began()
            if ignoring { return true }
            return moved(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        case .changed:
            if ignoring { return true }
            guard tracking else { return false }
            return moved(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        case .ended, .cancelled:
            if ignoring {
                ignoring = false
                gliding = true
                return true
            }
            guard tracking else { return false }
            let taken = axis == .across
            ended(cancelled: event.phase == .cancelled)
            gliding = taken
            return taken
        default:
            return false
        }
    }

    // MARK: - the gesture, apart from where its events come from (the bench drives these)

    func began() {
        axis = .undecided
        gathered = .zero
        // Just after a space came: the same hand's next stroke is let go by.
        ignoring = Date() <= resting
        tracking = !ignoring
    }

    /// True while the gesture is this one's to take. The spaces lie
    /// sideways.
    @discardableResult
    func moved(dx: CGFloat, dy: CGFloat) -> Bool {
        guard tracking, let browser else { return false }
        gathered.width += dx
        gathered.height += dy
        if axis == .undecided {
            guard abs(gathered.width) + abs(gathered.height) > 6 else { return false }
            axis = abs(gathered.width) > abs(gathered.height) * 1.5 ? .across : .along
        }
        guard axis == .across else { return false }
        let distance = resisted(gathered.width, in: browser)
        let side = distance > 0 ? 1 : distance < 0 ? -1 : 0
        if side != browser.spaceSwipeSide { browser.spaceSwipeOffset.toward = browser.washToward(side) }
        browser.spaceSwipe = distance
        return true
    }

    /// Along the spaces' axis — for the bench.
    @discardableResult
    func moved(along travel: CGFloat) -> Bool {
        moved(dx: travel, dy: 0)
    }

    func ended(cancelled: Bool = false) {
        defer { tracking = false }
        guard let browser, axis == .across else { return }
        let travel = gathered.width
        let here = browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
        // Fingers to the left, or up, bring what is next.
        let target = cancelled || abs(travel) < SpaceSwipe.enough ? here : here + (travel < 0 ? 1 : -1)
        if target != here, let other = beyond(browser, target) {
            leave(browser, for: other, step: target - here)
            return
        }
        guard target != here, target >= 0, target <= browser.spaces.count else {
            withAnimation(Motion.settle) { browser.spaceSwipe = 0 }
            return
        }
        slide(browser, to: target, from: here)
    }

    /// Nothing that way: the rows give a little, and come back.
    private func resisted(_ travel: CGFloat, in browser: Browser) -> CGFloat {
        let here = browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
        let blocked = (travel > 0 && here == 0 && browser.profileBeyond(-1) == nil) || (travel < 0 && here == browser.spaces.count)
        return blocked ? travel / 4 : travel
    }

    /// The pages carry on the way the fingers went until the next one is
    /// where this one was; then it becomes the one on screen, in the same
    /// frame and without anything moving — it was already there. One past
    /// the last space is the card for a new one.
    func slide(_ browser: Browser, to target: Int, from here: Int) {
        if browser.makingSpace, target != browser.spaces.count {
            browser.cancelSpaceCreation()
        }
        // A page is the column's width.
        let width = browser.prefs.columnWidth
        let away: CGFloat = target > here ? -1 : 1
        browser.spaceStep = target > here ? 1 : -1
        resting = Date().addingTimeInterval(SpaceSwipe.rest)
        // New Space from the menu can skip over several coloured spaces.
        browser.spaceSwipeOffset.toward = SpaceWash(browser.spaces.indices.contains(target) ? browser.spaces[target] : nil)
        carry(browser, to: away * width) {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if target == browser.spaces.count {
                    browser.makingSpace = true
                } else {
                    browser.makingSpace = false
                    browser.switchSpace(to: browser.spaces[target].id)
                }
                browser.spaceSwipe = 0
            }
        }
    }
}

// MARK: - the sidebar editor

/// Each window keeps its own unsaved changes. A cancelled swipe never
/// installs the preview of the incoming page as an editor.
struct SpaceEditor {
    let original: Space?
    var draft: Space
    let initialLook: Look
    var look: Look
    var creating: Bool { original == nil }
    var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var scheme: ColorScheme? {
        get {
            switch look {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
        set { look = newValue == .light ? .light : newValue == .dark ? .dark : .system }
    }

    @MainActor init(browser: Browser, original: Space? = nil) {
        self.original = original
        draft = original ?? Space(id: UUID(), name: "", colour: 0, icon: browser.freeIcon, sharesSignIns: true,
                                  profile: browser.profileID == Profile.personalID ? nil : browser.profileID)
        initialLook = browser.prefs.look
        look = initialLook
    }
}

struct SpaceEditorView: View {
    @ObservedObject var browser: Browser
    let editor: SpaceEditor?
    @State private var choosing = false
    @FocusState private var typing: Bool

    private var form: Binding<SpaceEditor> {
        let value = editor ?? SpaceEditor(browser: browser)
        return Binding(get: {
            guard let active = browser.spaceEditor, active.draft.id == value.draft.id else { return value }
            return active
        }, set: { updated in
            guard editor != nil, updated.draft.id == browser.spaceEditor?.draft.id else { return }
            browser.spaceEditor = updated
        })
    }

    var body: some View {
        let fields = form
        let creating = editor?.creating ?? true
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .medium))
                        .frame(width: 22, height: 28).contentShape(Rectangle())
                }
                .help("Cancel")
                .accessibilityLabel("Cancel")
                Text(creating ? "New Space" : "Edit Space")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.leading, 6)
                Spacer(minLength: 4)
                Pill(creating ? "Create" : "Save", filled: true, action: browser.saveSpaceEditor)
                    .fixedSize()
                    .disabled(fields.wrappedValue.name.isEmpty)
            }
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .padding(.bottom, 14)
            HStack(spacing: 6) {
                Button {
                    withAnimation(Motion.quick) { choosing.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: fields.wrappedValue.draft.symbol)
                            .font(.system(size: 14, weight: .medium))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(choosing ? 180 : 0))
                    }
                    .frame(width: 36, height: 32).contentShape(Rectangle())
                }
                .help("Choose an icon")
                .accessibilityLabel("Choose an icon")
                TextField("Space name", text: fields.draft.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .focused($typing)
                    .onSubmit(browser.saveSpaceEditor)
            }
            .padding(.leading, 4)
            .padding(.trailing, 8)
            .background(.primary.opacity(0.085), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 8)
            ScrollView {
                VStack(spacing: 0) {
                    if choosing {
                        icons(fields.draft)
                    } else {
                        SpaceThemePicker(space: fields.draft, scheme: fields.scheme, sidebar: true, tick: {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }) { EmptyView() }
                    }
                    signIns(fields.draft, creating: creating)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .buttonStyle(.plain)
        .disabled(editor == nil)
        .onAppear { typing = editor?.creating == true }
        .onExitCommand(perform: cancel)
    }

    private func icons(_ draft: Binding<Space>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 28), spacing: 3)], spacing: 4) {
            ForEach(Array(zip(SpaceAppearance.icons, SpaceAppearance.iconNames)), id: \.0) { symbol, name in
                Button {
                    draft.wrappedValue.icon = symbol
                    withAnimation(Motion.quick) { choosing = false }
                    typing = true
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                        .background(.primary.opacity(symbol == draft.wrappedValue.symbol ? 0.12 : 0),
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .help(name)
                .accessibilityLabel(name)
            }
        }
        .padding(10)
    }

    private func signIns(_ draft: Binding<Space>, creating: Bool) -> some View {
        let shared = creating ? draft.wrappedValue.sharesSignIns == true : !Spaces.ownsStore(draft.wrappedValue.id)
        let profile = Profiles.shared.profile(browser.profileID).name
        return VStack(alignment: .leading, spacing: 6) {
            if creating {
                Toggle("Share Sign-Ins with \(profile)", isOn: Binding(
                    get: { draft.wrappedValue.sharesSignIns == true },
                    set: { draft.wrappedValue.sharesSignIns = $0 }
                ))
                .toggleStyle(.checkbox)
                .fixedSize(horizontal: false, vertical: true)
                SpaceSignInNote(shared: shared)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.leading, 21)
            } else {
                Label(shared ? "Shared with \(profile)" : "Separate sign-ins", systemImage: shared ? "person" : "lock")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private func cancel() {
        guard editor != nil else { return }
        if browser.makingSpace { browser.cancelSpaceCreation() }
        browser.spaceEditor = nil
    }
}

/// How far a swipe between spaces has carried the rows (`Browser.spaceSwipe`).
final class SwipeOffset: ObservableObject {
    // Resolve the neighbour once per direction, outside the drawing path.
    // Looking up the next profile can involve a read of spaces.json.
    var toward = SpaceWash()
    @Published var value: CGFloat = 0
}

/// Moves what it is put on sideways with the swipe, `by` further: the one
/// view that redraws as the fingers go.
struct SwipeShift: ViewModifier {
    @ObservedObject var offset: SwipeOffset
    var by: CGFloat = 0
    var moving = true

    func body(content: Content) -> some View {
        content.offset(x: moving ? offset.value + by : 0)
    }
}
