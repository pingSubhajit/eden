// A download lifts off from the click and lands on the downloads button.
// With the sidebar folded away, a copy of the button slides in at that
// edge until the last file arrives. Neither view takes clicks.

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

enum DownloadFlight {
    static let settingKey = "motion.downloads"
    static let duration: Double = 0.6
    /// In Low Power Mode, as the pulse is quicker there (FetchDoor.pulse).
    static let lightDuration: Double = 0.4
    /// How far the curve bows up: its bend stands twice this above the
    /// higher end, the click or the button.
    static let lift: CGFloat = 90
    /// Keep the bend inside the window even for a click near its top.
    static let roof: CGFloat = 6
    /// The parts of the flight it takes to appear, and to go into the button.
    static let fadeIn: CGFloat = 0.2
    static let fadeOut: CGFloat = 0.12
    /// Its size at the top of the arc, and on landing, against its own.
    static let swell: CGFloat = 1.55
    static let landing: CGFloat = 0.5
    static let iconSize: CGFloat = 32
    /// A press older than this didn't start the download (a redirect or a
    /// page's script did, later): nothing is thrown, and the pulse plays.
    static let pressAge: CFTimeInterval = 2
    /// How long the check stays once the file is in, its fade included, and
    /// how long it takes to fade.
    static let check: Double = 0.16 + 0.9
    static let checkFade: Double = 0.16
    /// The tab at the window's edge: its size, the same distance from the
    /// side and the bottom, and how far it travels out when it goes.
    static let edgeSize: CGFloat = 24
    static let edgeInset: CGFloat = 12
    static let edgeTravel: CGFloat = 36
    /// How far the link bubble at the page's foot moves over while the tab
    /// is there, which stands where the bubble's corner is (LinkBubble).
    static let edgeRoom: CGFloat = edgeSize + 10

    static func duration(light: Bool) -> Double { light ? lightDuration : duration }

    struct Press {
        let at: CGPoint
        let time: CFTimeInterval
    }

    /// One click can start several downloads. Only the first gets the icon.
    static func take(_ press: inout Press?, now: CFTimeInterval, enabled: Bool, reduced: Bool) -> CGPoint? {
        defer { press = nil }
        guard enabled, !reduced, let press, (0..<pressAge).contains(now - press.time) else { return nil }
        return press.at
    }

    static func edgeCenter(in size: CGSize, onRight: Bool) -> CGPoint {
        let inset = edgeInset + edgeSize / 2
        return CGPoint(x: onRight ? size.width - inset : inset, y: size.height - inset)
    }

    /// Where the file is at `t` (0…1), along a gentle curve that bows up
    /// toward a point `lift` × 2 above the higher end, easing out of the
    /// click and into the button: a glide, as the interface's own things
    /// move, rather than a throw.
    static func point(from a: CGPoint, to b: CGPoint, at t: CGFloat, lift: CGFloat = lift) -> CGPoint {
        let e = glide(t), u = 1 - e
        let bend = CGPoint(x: (a.x + b.x) / 2, y: max(roof, min(a.y, b.y) - lift * 2))
        return CGPoint(x: u * u * a.x + 2 * u * e * bend.x + e * e * b.x,
                       y: u * u * a.y + 2 * u * e * bend.y + e * e * b.y)
    }

    /// Slow off, quick through the middle, slow in.
    static func glide(_ t: CGFloat) -> CGFloat {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// Its size at `t`: from its own toward `landing`, swollen at the top.
    static func scale(at t: CGFloat) -> CGFloat {
        let base = 1 + (landing - 1) * t
        return base * (1 + (swell - 1) * sin(.pi * min(1, t * 1.15)))
    }

    /// Fading in as it lifts off, out as it goes into the button.
    static func opacity(at t: CGFloat) -> Double {
        let coming = 1 - pow(1 - min(1, t / fadeIn), 2)
        let going = t > 1 - fadeOut ? (1 - t) / fadeOut : 1
        return Double(max(0, min(coming, going)))
    }
}

/// A file on its way to the downloads button.
struct DownloadTrip: Equatable {
    let id = UUID()
    /// Where the press was, in the window's top-left points.
    let from: CGPoint
    let icon: NSImage
    let began = Date()
    let duration: Double
    /// Keep this window's pulse at its previous count until the icon lands.
    let previousBeat: Int

    static func == (a: DownloadTrip, b: DownloadTrip) -> Bool { a.id == b.id }
}

extension Browser {
    /// The button moves as the sidebar slides. Read its position on each
    /// frame, in the same top-left coordinates as the click.
    var downloadsCenter: CGPoint? {
        guard let view = downloadsButton, let window, view.window === window,
              let content = window.contentView, !view.isHiddenOrHasHiddenAncestor else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        let center = CGPoint(x: rect.midX, y: content.bounds.height - rect.midY)
        return content.bounds.contains(center) ? center : nil
    }

    var downloadEdge: Edge? {
        guard downloadsEdge, folded, !peeking else { return nil }
        return prefs.sidePosition == .right ? .trailing : .leading
    }

    func launchFlight(for download: WKDownload) {
        guard lastPress != nil else { return }
        guard let from = DownloadFlight.take(&lastPress, now: CACurrentMediaTime(),
                                            enabled: prefs.animatesDownloads, reduced: Motion.reduced),
              !isPopup, !frontFillsHere, window?.isVisible == true else { return }
        let ext = download.originalRequest?.url?.pathExtension ?? ""
        let type = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
        let trip = DownloadTrip(from: from, icon: NSWorkspace.shared.icon(for: type),
                                duration: DownloadFlight.duration(light: Motion.light),
                                previousBeat: flight?.previousBeat ?? fetches.started - 1)
        // This window owns the progress marker until the transfer ends.
        // Peeking only changes where it draws, even after the icon lands.
        withAnimation(.easeOut(duration: 0.2)) { downloadsEdge = true }
        flight = trip
        DispatchQueue.main.asyncAfter(deadline: .now() + trip.duration) { [weak self] in
            guard let self, self.flight == trip else { return }
            self.flight = nil
        }
    }
}

/// Over the whole window, taking no clicks: the file on its way, and the
/// tab at the window's edge while the column is folded away.
struct DownloadFlightLayer: View {
    @ObservedObject var browser: Browser
    @ObservedObject var fetches: Fetches
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var enabled: Bool { browser.prefs.animatesDownloads && !reduceMotion && !Motion.reduced }

    private var cancelled: Bool {
        (browser.flight != nil || browser.downloadsEdge) && (!enabled || !fetches.showing)
    }

    /// The column on the right: the edge tab comes in there.
    let onRight: Bool

    var body: some View {
        GeometryReader { box in
            let origin = box.frame(in: .global).origin
            let edge = DownloadFlight.edgeCenter(in: box.size, onRight: onRight)
            ZStack(alignment: .topLeading) {
                if enabled, browser.downloadEdge != nil {
                    FetchGlyph(browser: browser, fetches: fetches, check: true)
                        .frame(width: DownloadFlight.edgeSize, height: DownloadFlight.edgeSize)
                        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1))
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        .position(edge)
                        .transition(.offset(x: onRight ? DownloadFlight.edgeTravel : -DownloadFlight.edgeTravel)
                            .combined(with: .opacity))
                }
                if enabled, let trip = browser.flight {
                    TimelineView(.animation) { context in
                        let t = CGFloat(min(1, max(0, context.date.timeIntervalSince(trip.began) / trip.duration)))
                        let from = CGPoint(x: trip.from.x - origin.x, y: trip.from.y - origin.y)
                        let button = browser.downloadEdge == nil ? browser.downloadsCenter : nil
                        let to = button.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) } ?? edge
                        Image(nsImage: trip.icon)
                            .resizable()
                            .frame(width: DownloadFlight.iconSize, height: DownloadFlight.iconSize)
                            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                            .scaleEffect(DownloadFlight.scale(at: DownloadFlight.glide(t)))
                            .opacity(DownloadFlight.opacity(at: t))
                            .position(DownloadFlight.point(from: from, to: to, at: t))
                    }
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: cancelled, initial: true) { _, cancelled in
            guard cancelled else { return }
            browser.flight = nil
            browser.downloadsEdge = false
        }
        // A second download cancels the first dismissal, even when both
        // finish between two draws of the window.
        .task(id: browser.downloadsEdge ? fetches.finishedAt : nil) {
            guard let end = fetches.finishedAt, browser.downloadsEdge else { return }
            try? await Task.sleep(until: end + .seconds(DownloadFlight.check), clock: .continuous)
            guard !Task.isCancelled, end == fetches.finishedAt else { return }
            withAnimation(.timingCurve(0.4, 0, 1, 1, duration: 0.26)) { browser.downloadsEdge = false }
        }
    }
}
