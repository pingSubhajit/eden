import ImageIO
import SwiftUI

/// The same illustrated pages in the phone's cover and the Mac's window.
public enum FirstPages {
    public static let ink = Color(red: 16 / 255, green: 17 / 255, blue: 17 / 255)
    public static let paper = Color(red: 251 / 255, green: 249 / 255, blue: 241 / 255)
    #if os(macOS)
    static let desktop = true
    #else
    static let desktop = false
    #endif
    static let paperInset: CGFloat = desktop ? 16 : 18
    static let paperRadius: CGFloat = desktop ? 16 : 22
    static let controlHeight: CGFloat = desktop ? 24 : 44
    static let controlSpacing: CGFloat = desktop ? 9 : 10
    public static func spacing(compact: Bool) -> CGFloat { compact ? 12 : 18 }
    public static let actionSpacing: CGFloat = 12
    public static let leading: CGFloat = 4

    /// Keep the Mac's primary action at the same height on pages that
    /// don't have a second action beneath it.
    public static let secondarySpace: CGFloat = desktop ? 26 + actionSpacing : 0

    static func image(_ name: String, _ type: String) -> Image? {
        guard let url = Bundle.main.url(forResource: name, withExtension: type, subdirectory: "FirstPages"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return Image(decorative: image, scale: 1)
    }
}

public enum WelcomeScene: String {
    case dawn, cable, paths, room

    var shade: Color {
        switch self {
        case .dawn: return Color(red: 4 / 255, green: 21 / 255, blue: 28 / 255)
        case .paths: return Color(red: 27 / 255, green: 16 / 255, blue: 39 / 255)
        case .cable: return Color(red: 35 / 255, green: 16 / 255, blue: 35 / 255)
        case .room: return Color(red: 32 / 255, green: 12 / 255, blue: 22 / 255)
        }
    }

    // The heading sits higher on pages with a taller card. Keep the
    // strongest part of the shade behind it and leave the sky clear.
    var shading: (start: CGFloat, lift: CGFloat, heading: CGFloat, spread: CGFloat) {
        switch self {
        case .dawn: return (0.30, 0.47, 0.69, 0.29)
        case .paths: return (0.23, 0.39, 0.55, 0.23)
        case .cable: return (0.21, 0.34, 0.45, 0.18)
        case .room: return (0.39, 0.55, 0.69, 0.22)
        }
    }
}

public struct WelcomeLayout<Content: View>: View {
    let scene: WelcomeScene?
    let back: (() -> Void)?
    let skip: (() -> Void)?
    let content: (_ compact: Bool) -> Content

    public init(_ scene: WelcomeScene?, back: (() -> Void)? = nil, skip: (() -> Void)? = nil,
                @ViewBuilder content: @escaping (_ compact: Bool) -> Content) {
        self.scene = scene
        self.back = back
        self.skip = skip
        self.content = content
    }

    public var body: some View {
        GeometryReader { space in
            let compact = FirstPages.desktop && space.size.height < 620
            let bottom: CGFloat = FirstPages.desktop ? 42 : 28
            let target: CGFloat = FirstPages.desktop ? 28 : 44
            ScrollView {
                VStack(spacing: FirstPages.spacing(compact: compact)) {
                    if back != nil || skip != nil {
                        HStack {
                            if let back {
                                Button(action: back) {
                                    Image(systemName: "chevron.left").frame(width: target, height: target)
                                        .background(.black.opacity(0.48), in: Circle())
                                        .contentShape(Circle())
                                }
                                .accessibilityLabel("Back")
                            }
                            Spacer()
                            if let skip {
                                Button(action: skip) {
                                    Text("Skip").padding(.horizontal, FirstPages.desktop ? 13 : 16).frame(minHeight: target)
                                        .background(.black.opacity(0.48), in: Capsule())
                                        .contentShape(Capsule())
                                }
                                .accessibilityIdentifier("welcome-dismiss")
                            }
                        }
                        // Back sits beside the Mac window controls, on the same center line.
                        .padding(.leading, FirstPages.desktop ? 74 : 0)
                        .font(FirstPages.desktop ? .body.weight(.medium) : .subheadline.weight(.medium))
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    content(compact)
                        .lineSpacing(FirstPages.leading)
                        .frame(maxWidth: 440)
                }
                .padding(.horizontal, 22)
                .padding(.top, FirstPages.desktop ? 12 : 4)
                .padding(.bottom, compact ? 14 : bottom)
                // The landscape fills the whole page. Keep the column that
                // centers the card just as wide, even without a back button.
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(FirstPages.desktop ? .automatic : .hidden)
        }
        .foregroundStyle(.white)
        .welcomeLandscape(scene)
    }
}

private struct Landscape: View {
    let scene: WelcomeScene
    let detail: Bool
    @Environment(\.welcomeMotion) private var motion
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var image: Image?

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, height = space.size.height
            let portrait = scene != .room && width < height
            let artwork = scene.rawValue + (portrait ? "-portrait" : "")
            let parallax = motion && !still && scene != .room
            ZStack {
                scene.shade
                if let image {
                    image.resizable().scaledToFill()
                        .frame(width: width, height: height, alignment: .top)
                        // Zoom just enough to pan when the import details slide in.
                        .scaleEffect(detail && parallax ? 1.06 : 1)
                        .offset(x: detail && parallax ? -width * 0.028 : 0)
                        .visualEffect { art, geometry in
                            let x = geometry.frame(in: .named(WelcomeViewport())).minX
                            return art.offset(x: FirstPages.parallax(x, enabled: parallax))
                        }
                }
                shading(in: space.size)
            }
            .frame(width: width, height: height).clipped()
            .onChange(of: artwork, initial: true) {
                image = FirstPages.image(artwork, "jpg")
            }
        }
        // The next illustration can extend under this page's controls
        // on a narrow screen. Clipping alone doesn't limit its hit area.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func shading(in size: CGSize) -> some View {
        let shade = scene.shade
        let stops = scene.shading
        // On short screens and at large text sizes the copy can reach the sky.
        let minimum: Double = typeSize.isAccessibilitySize ? 0.8 : min(0.8, max(0, (680 - Double(size.height)) / 300))
        return LinearGradient(stops: [
            .init(color: shade.opacity(max(minimum, 0.14)), location: 0),
            .init(color: shade.opacity(max(minimum, 0.035)), location: 0.14),
            .init(color: shade.opacity(max(minimum, 0.05)), location: stops.start),
            .init(color: shade.opacity(max(minimum, 0.28)), location: stops.lift),
            .init(color: shade.opacity(max(minimum, 0.65)), location: stops.heading),
            .init(color: shade.opacity(0.86), location: 0.82),
            .init(color: shade, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .overlay {
            EllipticalGradient(stops: [
                .init(color: shade.opacity(0.78), location: 0),
                .init(color: shade.opacity(0.56), location: 0.35),
                .init(color: shade.opacity(0), location: 1)
            ])
            .frame(width: size.width * 1.06, height: size.height * 2 * stops.spread)
            .position(x: size.width / 2, y: size.height * stops.heading)
        }
        .compositingGroup()
        .opacity(0.75)
    }
}

private struct WelcomeViewport: Hashable {}

private extension EnvironmentValues {
    @Entry var welcomeMotion = false
}

extension FirstPages {
    // Counter the page's displacement rather than starting a second animation.
    // The horizon follows a partial swipe back to precisely its starting point.
    static func parallax(_ x: CGFloat, enabled: Bool) -> CGFloat {
        enabled ? -0.36 * x : 0
    }
}

public extension View {
    func welcomeViewport(motion: Bool) -> some View {
        coordinateSpace(name: WelcomeViewport())
            .environment(\.welcomeMotion, motion)
    }

    func welcomeLandscape(_ scene: WelcomeScene?, detail: Bool = false) -> some View {
        background {
            if let scene { Landscape(scene: scene, detail: detail).ignoresSafeArea() }
        }
    }

    func welcomePaper() -> some View {
        padding(FirstPages.paperInset)
            .frame(maxWidth: 404)
            .background {
                // Only the paper casts a shadow. The switches animate above it.
                RoundedRectangle(cornerRadius: FirstPages.paperRadius, style: .continuous)
                    .fill(FirstPages.paper)
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
            }
            .foregroundStyle(FirstPages.ink)
            .tint(FirstPages.ink)
            .environment(\.colorScheme, .light)
    }
}

public struct WelcomeButton: View {
    let title: String
    let dark: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    public init(_ title: String, dark: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.dark = dark
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, FirstPages.desktop ? 7 : 11)
                .frame(maxWidth: FirstPages.desktop ? 224 : 350, minHeight: FirstPages.desktop ? 34 : Tokens.Metrics.menuButton)
                .foregroundStyle(dark ? Color.white : FirstPages.ink)
                .background(dark ? FirstPages.ink : Color.white, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.55)
    }
}

public struct FirstSteps: View {
    @Binding var engine: Engine
    let custom: String
    @Binding var sync: Bool
    let replay: Bool
    let known: Bool
    let devices: [DeviceTabs]
    let checking: Bool
    let next: (() -> Void)?
    let finish: (FirstRun.Exit) -> Void
    private let animation: Animation?
    @State private var page: Page? = .hello
    @State private var waited = false
    @State private var document: WelcomeDocument?
    @Binding private var choosing: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @AccessibilityFocusState private var heading: Page?
    private enum Page: Hashable { case hello, settings, returning }

    public init(engine: Binding<Engine>, custom: String, choosing: Binding<Bool>, sync: Binding<Bool>, replay: Bool,
                known: Bool, devices: [DeviceTabs], checking: Bool,
                animation: Animation?, next: (() -> Void)? = nil, finish: @escaping (FirstRun.Exit) -> Void) {
        _engine = engine
        _choosing = choosing
        self.custom = custom
        _sync = sync
        self.replay = replay
        self.known = known
        self.devices = devices
        self.checking = checking
        self.animation = animation
        self.next = next
        self.finish = finish
    }

    private var returning: Bool { !replay && sync && (known || devices.contains(where: \.hasTabs)) }
    private var waiting: Bool { checking && !waited && !returning && !replay && page == .hello }
    private var current: Page { returning ? .returning : page ?? .hello }

    public var body: some View {
        // A phone on its side has room beside the safe area. The pages take
        // it too, so the artwork reaches both edges and the next page stays
        // out of sight. Only their controls keep clear of it.
        GeometryReader { space in
            let safe = space.safeAreaInsets
            steps(sides: EdgeInsets(top: 0, leading: safe.leading, bottom: 0, trailing: safe.trailing))
                .ignoresSafeArea(.container, edges: .horizontal)
        }
    }

    private func steps(sides: EdgeInsets) -> some View {
        Group {
            if returning {
                WelcomeLayout(.cable) { compact in
                    VStack(spacing: FirstPages.spacing(compact: compact)) { welcomeBack }
                }
                .safeAreaPadding(sides)
            } else {
                ScrollViewReader { pager in
                    // The artwork extends under the status bar and home indicator.
                    // Each page still lays its controls inside the safe area.
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            WelcomeLayout(.dawn, skip: replay || waiting ? nil : { finish(.skip) }) { compact in
                                hello(compact: compact)
                            }
                            .safeAreaPadding(sides)
                            .containerRelativeFrame(.horizontal)
                            .accessibilityHidden(current != .hello)
                            .id(Page.hello)
                            if !waiting {
                                WelcomeLayout(.paths, back: { go(.hello) }, skip: { finish(.skip) }) { compact in
                                    settings(compact: compact)
                                }
                                .safeAreaPadding(sides)
                                .containerRelativeFrame(.horizontal)
                                .accessibilityHidden(current != .settings)
                                .id(Page.settings)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollClipDisabled(!FirstPages.desktop)
                    .scrollIndicators(.hidden, axes: .horizontal)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $page, anchor: .center)
                    // Rotating or resizing changes the width of every page, but
                    // the pager keeps its old offset and thinks nothing moved.
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                        pager.scrollTo(current, anchor: .center)
                    }
                    // Pulling past either end of the pager exposes its backing.
                    .background {
                        HStack(spacing: 0) {
                            WelcomeScene.dawn.shade
                            WelcomeScene.paths.shade
                        }.ignoresSafeArea().allowsHitTesting(false)
                    }
                    .welcomePickerMenu(engines)
                }
            }
        }
        #if !os(macOS)
        .welcomeViewport(motion: animation != nil)
        #endif
        // Keep the reader outside the landscape's white foreground style.
        .sheet(item: $document) { page in
            WelcomeReader(document: page)
        }
        .onChange(of: current) {
            choosing = false
            heading = current
        }
        .task {
            // Let the first fetch arrive during the reveal. A slow or
            // unreachable account must never keep anyone out of the browser.
            try? await Task.sleep(for: .seconds(2))
            waited = true
        }
    }

    private func go(_ destination: Page) {
        withAnimation(still ? nil : animation) { page = destination }
    }

    private func title(_ text: String, _ size: CGFloat, on target: Page) -> some View {
        Text(text).displayFont(size).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader).accessibilityFocused($heading, equals: target)
    }

    private func hello(compact: Bool) -> some View {
        VStack(spacing: FirstPages.spacing(compact: compact)) {
            Logomark().frame(width: 30, height: 34).accessibilityHidden(true)
            title("Welcome to Eden", compact ? 30 : Tokens.Display.title, on: .hello)
            Text("Eden blocks trackers before they load.\nBrowse without an Eden account.")
                .font(.body).multilineTextAlignment(.center)
            VStack(spacing: FirstPages.actionSpacing) {
                WelcomeButton("Set up Eden") { go(.settings) }
                    .accessibilityIdentifier("welcome-next")
                WelcomeNotice(document: $document)
                    .frame(minHeight: FirstPages.desktop ? 26 : 44)
            }
            // Reserve the actual height of the actions, even with large text.
            .opacity(waiting ? 0 : 1)
            .allowsHitTesting(!waiting)
            .accessibilityHidden(waiting)
            .overlay {
                if waiting {
                    ProgressView().controlSize(.small).tint(.white)
                        .accessibilityLabel("Checking iCloud")
                }
            }
        }
    }

    @ViewBuilder private var welcomeBack: some View {
        title("Welcome back", Tokens.Display.title, on: .returning)
        if let offer = FirstRun.resume(from: devices) {
            Text("You were reading this on \(offer.deviceName).").multilineTextAlignment(.center)
            Button { finish(.resume(offer)) } label: {
                HStack(spacing: 12) {
                    Image(systemName: offer.kind == .mac ? "laptopcomputer" : offer.kind == .ipad ? "ipad" : "iphone")
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(offer.page.title.isEmpty ? offer.page.url : offer.page.title)
                            .font(.headline).lineLimit(2)
                        Text(URL(string: offer.page.url)?.host() ?? offer.deviceName)
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        if let scroll = offer.page.scroll {
                            ProgressView(value: DeviceTabs.Page.scroll(scroll))
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }.welcomePaper()
            }
            .buttonStyle(.plain).accessibilityHint("Continue reading")
            .accessibilityIdentifier("welcome-resume")
            secondary("Open a new tab") { finish(.newTab) }
        } else {
            Text("You’ve already set up Eden on another device.").multilineTextAlignment(.center)
            WelcomeButton("Open a new tab") { finish(.newTab) }
                .padding(.bottom, FirstPages.secondarySpace)
        }
    }

    private static let logos = Dictionary(uniqueKeysWithValues: Engine.allCases.compactMap { choice in
        FirstPages.image(choice.rawValue, "png").map { (choice, $0) }
    })

    private var engines: WelcomePicker<Engine> {
        WelcomePicker("Search engine", symbol: "magnifyingglass", identifier: "welcome-engine",
                      choices: Engine.allCases.filter { $0 != .custom || Engine.accepts(custom) }, selected: engine,
                      choosing: $choosing, animation: still ? nil : animation,
                      name: { $0.name(custom: custom) }, icon: { Self.logos[$0] ?? Image(systemName: "globe") },
                      select: { engine = $0 })
    }

    private func settings(compact: Bool) -> some View {
        VStack(spacing: FirstPages.spacing(compact: compact)) {
            title("Make Eden yours", 30, on: .settings)
            VStack(alignment: .leading, spacing: FirstPages.controlSpacing) {
                engines.button
                Divider()
                Toggle(isOn: $sync) {
                    Label("Sync with iCloud", systemImage: "icloud")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch).accessibilityIdentifier("welcome-sync")
                .controlSize(FirstPages.desktop ? .small : .regular)
                .frame(minHeight: FirstPages.controlHeight)
                WelcomeSyncNote(enabled: sync)
                    .animation(still || animation == nil ? nil : .easeInOut(duration: 0.15), value: sync)
            }
            .font(.body).welcomePaper()
            .welcomePickerCard(engines)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("welcome-settings-card")
            WelcomeButton(next != nil ? "Continue" : replay ? "Done" : "Open Eden") {
                if let next { next() } else { finish(.finished) }
            }
            .accessibilityIdentifier("welcome-open")
            .padding(.bottom, FirstPages.secondarySpace)
        }
    }

    private func secondary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(FirstPages.desktop ? .body : .subheadline.weight(.medium))
                .padding(.horizontal, 10)
                .frame(minHeight: FirstPages.desktop ? 26 : 44)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct WelcomeSyncNote: View {
    let enabled: Bool

    var body: some View {
        let on = Text("Your tabs, pins, history and settings sync through your private iCloud. Private tabs stay on this device.")
        let off = Text("Your browsing stays on this device. You can turn sync on later in Settings.")
        // Let both descriptions wrap at the current text size. The taller
        // one holds the switch in place, even when the other is visible.
        ZStack(alignment: .topLeading) {
            on.opacity(enabled ? 1 : 0)
            off.opacity(enabled ? 0 : 1)
        }
        .font(.footnote).foregroundStyle(FirstPages.ink.opacity(0.74))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityRepresentation { enabled ? on : off }
    }
}
