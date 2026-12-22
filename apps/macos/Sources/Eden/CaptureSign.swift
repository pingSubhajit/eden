import SwiftUI
import WebKit

/// The same marks in a row, on a pin and in the switcher. Screen sharing
/// already puts up the recording pill. It gets just one mark here too.
extension Tab.Capture {
    func words(recording: Bool) -> [String] {
        var words: [String] = []
        switch camera {
        case .active: words.append("Using the camera")
        case .muted: words.append("Camera paused")
        default: break
        }
        switch microphone {
        case .active: words.append("Using the microphone")
        case .muted: words.append("Microphone paused")
        default: break
        }
        if screen { words.append("Sharing the screen") }
        else if recording { words.append("Recording") }
        return words
    }
}

/// The camera and microphone can be paused independently. Their colours
/// follow the green and amber of the Mac's menu bar. A paused one is grey
/// and struck through. The screen still stops from the recording pill.
struct CaptureSign: View {
    @ObservedObject var tab: Tab
    var colour: Color = Palette.muted
    static let buttonWidth: CGFloat = 17

    var body: some View {
        if tab.capture.devices {
            // A narrow row can already have a speaker, a shortcut and a
            // close button. Keep the marks, with the actions in its menu.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    // As with the speaker, the actual buttons sit above the
                    // row's press. Only this layout leaves room for them.
                    let both = tab.capture.camera != .none && tab.capture.microphone != .none
                    Color.clear
                        .frame(width: Self.buttonWidth * (both ? 2 : 1), height: RowCross.size)
                        .anchorPreference(key: CapturePlace.self, value: .bounds) { $0 }
                    if tab.recording || tab.capture.screen { recording.help(recordingLabel) }
                }
                .fixedSize()
                if tab.recording || tab.capture.screen {
                    recording
                        .overlay(alignment: .topLeading) { CaptureDot(tabs: [tab]).offset(x: -3, y: -3) }
                        .help(Self.words([tab]))
                } else {
                    CaptureDot(tabs: [tab])
                        .help(Self.words([tab]))
                }
            }
            .layoutPriority(1)
        } else if tab.recording || tab.capture.screen {
            recording.help(recordingLabel)
        }
    }

    private var recordingLabel: String { tab.capture.screen ? "Sharing the screen" : "Recording" }

    private var recording: some View {
        Image(systemName: "record.circle")
            .font(.system(size: 10))
            .foregroundStyle(colour.opacity(0.8))
            .fixedSize()
    }

    /// One square or switcher card may stand for several pages.
    static func words(_ tabs: [Tab]) -> String {
        var result: [String] = []
        for tab in tabs where tab.capture.any || tab.recording {
            for word in tab.capture.words(recording: tab.recording) where !result.contains(word) {
                result.append(word)
            }
        }
        return result.joined(separator: ", ")
    }
}

private struct CapturePlace: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

extension View {
    /// Outside both TabPress and the row's click. Pausing a background
    /// call mustn't open its tab or move the focus to another split pane.
    func captureButtons(tab: Tab, colour: Color, interactive: Bool) -> some View {
        overlayPreferenceValue(CapturePlace.self) { place in
            if let place {
                GeometryReader { proxy in
                    let box = proxy[place]
                    HStack(spacing: 0) { CaptureMenuItems(tab: tab, colour: colour) }
                        .position(x: box.midX, y: box.midY)
                        .allowsHitTesting(interactive)
                }
            }
        }
    }
}

/// The row's buttons, also offered by name in its menu and to VoiceOver.
struct CaptureMenuItems: View {
    @ObservedObject var tab: Tab
    /// Only the row asks for symbols.
    var colour: Color?

    var body: some View {
        if tab.capture.camera != .none {
            let live = tab.capture.camera == .active
            mark(live ? "Pause Camera" : "Resume Camera", symbol: live ? "video.fill" : "video.slash.fill",
                 tint: live ? Palette.safe : nil) { tab.pauseCamera(live) }
        }
        if tab.capture.microphone != .none {
            let live = tab.capture.microphone == .active
            mark(live ? "Pause Microphone" : "Resume Microphone", symbol: live ? "mic.fill" : "mic.slash.fill",
                 tint: live ? Palette.unsafe : nil) { tab.pauseMicrophone(live) }
        }
    }

    @ViewBuilder
    private func mark(_ label: String, symbol: String, tint: Color?, act: @escaping () -> Void) -> some View {
        if let colour {
            Button(action: act) {
                Image(systemName: symbol)
                    .font(.system(size: 9))
                    .foregroundStyle(tint ?? colour.opacity(0.7))
                    .frame(width: CaptureSign.buttonWidth, height: RowCross.size)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
        } else {
            Button(label, action: act)
        }
    }
}

/// One dot where there's no room for buttons. Live devices take precedence
/// over paused ones. The tab's menu still offers each device separately.
struct CaptureDot: View {
    let tabs: [Tab]

    private var tint: Color? {
        if tabs.contains(where: { $0.capture.camera == .active }) { return Palette.safe }
        if tabs.contains(where: { $0.capture.microphone == .active }) { return Palette.unsafe }
        if tabs.contains(where: { $0.capture.screen || $0.recording }) { return Palette.ink }
        return tabs.contains(where: { $0.capture.devices }) ? Palette.muted : nil
    }

    var body: some View {
        if let tint {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .overlay(Circle().strokeBorder(Palette.ground, lineWidth: 1))
        }
    }
}
