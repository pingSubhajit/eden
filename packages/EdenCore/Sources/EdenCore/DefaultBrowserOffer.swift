import SwiftUI

/// One invitation per device. Moving between windows, or between an iPad's
/// sidebar and New Tab, keeps the same invitation until the app leaves focus.
@MainActor
public final class DefaultBrowserOffer: ObservableObject {
    public static let shared = DefaultBrowserOffer(
        settings: Store.settings,
        preview: ProcessInfo.processInfo.environment["EDEN_DEFAULT_PREVIEW"]
            ?? Bundle.main.object(forInfoDictionaryKey: "EdenDefaultPreview") as? String
    )

    @Published public private(set) var visible = false
    private let settings: UserDefaults
    private let preview: String?
    private var counted = false
    private static let key = "defaultBrowser.invitation"

    private struct History: Codable {
        var days = 0
        var lastDay: Date?
        var appearances = 0
        var declined = 0
        var next: Date?
        var finished = false
    }

    private var history: History

    init(settings: UserDefaults, preview: String? = nil) {
        self.settings = settings
        self.preview = preview
        if let data = settings.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(History.self, from: data) {
            history = saved
        } else {
            // The old banner wrote false for either button. Keep that promise.
            history = History(finished: settings.object(forKey: FirstRun.defaultOffer) as? Bool == false)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(history) { settings.set(data, forKey: Self.key) }
    }

    public func active(isDefault: Bool?, now: Date = Date()) {
        if let preview {
            visible = settings.string(forKey: "defaultBrowser.previewDismissed") != preview
            return
        }
        if isDefault == true, !history.finished {
            history.finished = true
            save()
        }
        guard isDefault == false, !history.finished else {
            visible = false
            return
        }
        if history.days < 3, history.lastDay.map({ !Calendar.current.isDate($0, inSameDayAs: now) }) ?? true {
            history.days += 1
            history.lastDay = now
            save()
        }
        if !counted {
            visible = history.days >= 3 && history.appearances < 3 && (history.next ?? .distantPast) <= now
        }
    }

    public func leave() {
        guard preview == nil else { return }
        counted = false
        visible = false
    }

    /// An eligible day alone doesn't count. The card must have reached the screen.
    public func appeared(now: Date = Date()) {
        guard visible, !counted, preview == nil else { return }
        counted = true
        history.appearances += 1
        history.next = Calendar.current.date(byAdding: .day, value: 7, to: now)
        save()
    }

    func respond(notNow: Bool, now: Date = Date()) {
        guard visible else { return }
        if let preview {
            settings.set(preview, forKey: "defaultBrowser.previewDismissed")
        } else {
            if notNow { history.declined += 1 }
            history.finished = history.declined >= 2
            // Opening Settings or a system confirmation doesn't mean the user accepted.
            history.next = Calendar.current.date(byAdding: .day, value: 30, to: now)
            save()
        }
        visible = false
    }
}

/// Only the sidebar has a pointer shortcut for “Not now”. Keep the whole
/// hit area inside the card so crossing onto the button keeps it visible.
public struct DefaultBrowserClose: ViewModifier {
    @State private var hovering = false

    public init() {}

    public func body(content: Content) -> some View {
        let mac = FirstPages.desktop
        let size: CGFloat = mac ? 18 : 24
        let target: CGFloat = mac ? 30 : 44
        content
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Button { DefaultBrowserOffer.shared.respond(notNow: true) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: mac ? 9 : 11, weight: .bold))
                            .foregroundStyle(FirstPages.paper)
                            .frame(width: size, height: size)
                            .background(.black.opacity(0.6), in: Circle())
                            .overlay { Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1) }
                            .frame(width: target, height: target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss default browser suggestion")
                    .accessibilityIdentifier("default-browser-close")
                    .help("Not now")
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// The paths meet at Eden's gate. The trees on the left continue into the
/// shade behind the words, leaving the open sky for the rest of the card.
public struct DefaultBrowserCard: View {
    private let choose: () -> Void
    private static let ways = FirstPages.image("ways", "png")
    private static let shade = Color(red: 33 / 255, green: 31 / 255, blue: 59 / 255)
    private let mac = FirstPages.desktop

    public init(choose: @escaping () -> Void) {
        self.choose = choose
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: mac ? 13 : 18, style: .continuous)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: mac ? 9 : 12) {
                    Text(Self.twoLines)
                        .font(titleFont)
                        .foregroundStyle(FirstPages.paper)
                    row
                }
                .fixedSize()
                .padding(.leading, mac ? 12 : 16)
                .padding(.trailing, 6)
                .padding(.vertical, mac ? 12 : 14)
                Color.clear.frame(minWidth: mac ? 104 : 124)
                    .background {
                        landscape.mask(LinearGradient(colors: [.clear, .black], startPoint: .leading,
                                                      endPoint: UnitPoint(x: 0.25, y: 0.5)))
                    }
            }
            VStack(spacing: 0) {
                Color.clear
                    .aspectRatio(3.15, contentMode: .fit)
                    .overlay { landscape }
                    .clipped()
                // SwiftUI balances short titles. Keep “default” on the first
                // line when it fits, and let larger text wrap freely.
                ViewThatFits(in: .horizontal) {
                    Text(Self.question).fixedSize()
                    Text(Self.twoLines).fixedSize()
                    Text(Self.question).fixedSize(horizontal: false, vertical: true)
                }
                .font(titleFont)
                .foregroundStyle(FirstPages.paper)
                .padding(.horizontal, 8)
                .padding(.vertical, mac ? 9 : 12)
                VStack(spacing: mac ? 2 : 0) { buttons }
                    .padding(.horizontal, mac ? 14 : 16)
                    .padding(.bottom, mac ? 4 : 3)
            }
            .multilineTextAlignment(.center)
        }
        .fixedSize(horizontal: false, vertical: true)
        .font(mac ? .system(size: 12, weight: .medium) : .subheadline.weight(.medium))
        .buttonStyle(.plain)
        .background(Self.shade)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("default-browser-card")
    }

    private static let question = "Use Eden as your default browser?"
    private static let twoLines = "Use Eden as your default\nbrowser?"
    private var titleFont: Font { mac ? .system(size: 14, weight: .semibold) : .headline }

    private var row: some View {
        HStack(spacing: mac ? 8 : 12) { buttons }.fixedSize()
    }

    @ViewBuilder private var buttons: some View {
        Button {
            DefaultBrowserOffer.shared.respond(notNow: false)
            choose()
        } label: {
            Text(mac ? "Make default" : "Open Settings")
                .fontWeight(.semibold)
                .padding(.horizontal, mac ? 10 : 14)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: mac ? 26 : 44)
                .foregroundStyle(FirstPages.ink)
                .background(FirstPages.paper, in: Capsule())
                .contentShape(Capsule())
        }
        .accessibilityIdentifier("default-browser-choose")
        Button { DefaultBrowserOffer.shared.respond(notNow: true) } label: {
            Text("Not now").foregroundStyle(FirstPages.paper)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: mac ? 26 : 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("default-browser-later")
    }

    private var landscape: some View {
        GeometryReader { box in
            let width = box.size.width, height = box.size.height
            // The arch is at x = 600 in the 1000 × 260 drawing.
            // Crop the leftmost trees first to keep the gate centred.
            let scale = max(width / 800, height / 260)
            Self.ways?.resizable()
                .frame(width: 1000 * scale, height: 260 * scale)
                .position(x: width / 2 - 100 * scale, y: height * 0.5)
        }
    }
}
