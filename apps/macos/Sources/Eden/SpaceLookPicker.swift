import AppKit
import EdenCore
import SwiftUI

// MARK: - choosing

extension Browser {
    /// A choice in the picker, made to the space at once: the window is the
    /// preview. A colour (or none) takes the gradient away; a ready-made
    /// gradient keeps the direction and grain the space's gradient had.
    func chooseLook(_ id: UUID, _ choice: SpaceLookChoice) {
        changeLook(id) { $0.chooseLook(choice) }
    }

    /// The space's own gradient changed by `change`: its current one, or a
    /// first one from its colour.
    func editGradient(_ id: UUID, _ change: (inout SpaceGradient) -> Void) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        var gradient = space.editableGradient
        change(&gradient)
        setSpaceGradient(id, to: gradient)
    }

    /// Restore the three choices in one write. Keep edits to the
    /// name, icon or sign-ins made in another window while the picker was up.
    func restoreLook(_ before: Space) {
        changeLook(before.id) {
            $0.colour = before.colour
            $0.gradient = before.gradient
            $0.strength = before.strength
        }
    }
}

// MARK: - the picker

struct SpaceLookPicker: View {
    @ObservedObject var browser: Browser
    let id: UUID
    let close: () -> Void

    private var draft: Binding<Space> {
        Binding(get: { browser.themePreview ?? browser.space }, set: { next in
            guard next.id == id, browser.spaceID == id else { return }
            browser.themePreview = next
        })
    }

    private var appearance: Binding<ColorScheme?> {
        Binding(get: {
            switch browser.prefs.look {
            case .light: .light
            case .dark: .dark
            case .system: nil
            }
        }, set: { value in
            browser.prefs.look = value == .light ? .light : value == .dark ? .dark : .system
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            SpaceThemePicker(space: draft, scheme: appearance, tick: {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }) {
                Palette.ground.overlay { WashLayer(wash: SpaceWash(draft.wrappedValue)) }
            }
            if browser.prefs.glass {
                let prefs = browser.prefs
                DisclosureGroup("Glass · All spaces") {
                    GlassSlider(name: "Transparency", value: Binding(get: { prefs.glassClear }, set: { prefs.glassClear = $0 }))
                    GlassSlider(name: "Grain", value: Binding(get: { prefs.glassGrain }, set: { prefs.glassGrain = $0 }))
                }
                .font(.system(size: 12))
                .padding(12)
            }
        }
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: browser.spaceID == id && browser.prefs.usesSpaces && !browser.makingSpace) { _, active in
            if !active { close() }
        }
    }
}

/// Anchor the picker at the click that opened the Space menu. The menu
/// itself has gone by the time the popover appears.
@MainActor
final class SpaceLookPopover: NSObject, NSPopoverDelegate {
    private static var shown: SpaceLookPopover?
    private let popover = NSPopover()
    private weak var browser: Browser?
    private let before: Space
    private let appearance: Look
    private let glass: (Double, Double)?

    private init(browser: Browser, before: Space) {
        self.browser = browser
        self.before = before
        appearance = browser.prefs.look
        glass = browser.prefs.glass ? (browser.prefs.glassClear, browser.prefs.glassGrain) : nil
    }

    static func show(for browser: Browser, id: UUID, at anchor: NSPoint) {
        guard browser.spaceID == id, browser.prefs.usesSpaces, !browser.makingSpace,
              let window = browser.window, window.isVisible, let content = window.contentView,
              let before = browser.spaces.first(where: { $0.id == id }) else { return }
        shown?.popover.close()
        let picker = SpaceLookPopover(browser: browser, before: before)
        shown = picker
        let host = NSHostingController(rootView: SpaceLookPicker(browser: browser, id: id) { [weak picker] in
            picker?.popover.close()
        })
        host.sizingOptions = .preferredContentSize
        let popover = picker.popover
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = !Motion.reduced
        popover.delegate = picker
        let point = content.convert(window.convertPoint(fromScreen: anchor), from: nil)
        let spot = NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
        popover.show(relativeTo: spot, of: content, preferredEdge: browser.prefs.sidePosition == .right ? .minX : .maxX)
        guard popover.isShown else { shown = nil; return }
    }

    static func cancel(in window: NSWindow?) -> Bool {
        guard let window, let picker = shown,
              window === picker.popover.contentViewController?.view.window || window === picker.browser?.window else { return false }
        picker.browser?.themePreview = nil
        picker.browser?.prefs.look = picker.appearance
        if let glass = picker.glass, let prefs = picker.browser?.prefs {
            (prefs.glassClear, prefs.glassGrain) = glass
        }
        picker.popover.close()
        return true
    }

    func popoverWillClose(_ notification: Notification) {
        guard Self.shown === self else { return }
        Self.shown = nil
        // During a drag only this window previews the draft. Save once,
        // merging into the latest copy in case another window edited it.
        guard let browser, let draft = browser.themePreview else { return }
        browser.themePreview = nil
        guard draft.id == before.id else { return }
        browser.changeLook(before.id) { space in
            if draft.colour != before.colour || draft.gradient != before.gradient {
                space.colour = draft.colour
                space.gradient = draft.gradient
            }
            if draft.strength != before.strength || draft.look == nil { space.strength = draft.strength }
        }
    }
}

private struct GlassSlider: View {
    let name: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
            Slider(value: $value, in: 0...1)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityLabel(name)
        }
    }
}
