import EdenCore
import SwiftUI
import WebKit

/// The same failure in a tab, a peek and a little window. The page underneath
/// can still be live, including the form someone just tried to send.
struct Trouble: View {
    let tab: Tab
    let message: String
    @ObservedObject private var portal = CaptivePortal.shared

    var body: some View {
        let reason = message == CaptivePortal.message && portal.portalURL == nil ? "The page didn't load." : message
        let words = TroubleWords(reason, at: tab.failedAt ?? tab.failedVisit ?? tab.address)
        GeometryReader { geo in
            let wide = geo.size.width >= 740 && geo.size.height >= 420
            let compact = geo.size.height < 360 || geo.size.width < 340
            let artWidth = min(310, max(210, geo.size.width * 0.27))
            ScrollView {
                HStack(spacing: wide ? 44 : 0) {
                    column(words, compact: compact, wide: wide)
                    if wide {
                        TroubleArt()
                            .frame(width: artWidth, height: artWidth * 248 / 320)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: wide ? 440 + 44 + artWidth : 460, alignment: .leading)
                .padding(.horizontal, wide ? 40 : (compact ? 18 : 36))
                .padding(.vertical, compact ? 18 : 36)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .contentShape(Rectangle())
        }
        .background(Palette.ground)
    }

    private func column(_ words: TroubleWords, compact: Bool, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Logomark()
                    .fill(Palette.ink)
                    .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
                    .frame(height: compact ? 14 : 18)
                    .accessibilityHidden(true)
                Text("Eden").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Palette.ink)
            .padding(.bottom, compact ? 14 : 26)

            VStack(alignment: .leading, spacing: 0) {
                if !words.lead.isEmpty { Text(words.lead).foregroundStyle(Palette.muted) }
                Text(words.tail).foregroundStyle(Palette.ink)
            }
            .displayFont(compact ? 24 : (wide ? 38 : 32))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            words.detail(size: compact ? 12.5 : 14.5)
                .lineSpacing(compact ? 2 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, compact ? 8 : 16)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { actions(words) }
                VStack(alignment: .leading, spacing: 10) { actions(words) }
            }
            .padding(.top, compact ? 16 : 28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func actions(_ words: TroubleWords) -> some View {
        ActionButton(tab.retryTitle, symbol: words.form ? "arrow.uturn.backward" : "arrow.clockwise", filled: true) {
            tab.reload()
        }
        .help(help(tab.retryTitle, "view.reload"))
        if tab.canGoBack && !words.form {
            // Back from the menu goes to the active tab, even in a peek.
            let active = (tab.delegate as? Browser)?.active === tab
            ActionButton("Go back", symbol: "chevron.left") { tab.back() }
                .help(active ? help("Go back", "tabs.back") : "Go back")
        }
    }

    private func help(_ title: String, _ command: String) -> String {
        guard let key = ShortcutStore.shared.key(for: command) else { return title }
        return title + "   " + key.display
    }
}

private struct ActionButton: View {
    let title: String
    let symbol: String
    var filled = false
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, symbol: String, filled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(filled ? Palette.ground : Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9.5)
            .background(
                filled ? Palette.ink.opacity(hovering ? 0.85 : 1)
                       : (hovering ? Palette.hover : Palette.ground),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(filled ? Color.clear : Palette.hairline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.9 : 1)
                .animation(Motion.quick, value: configuration.isPressed)
        }
    }
}

/// Keep Tab.failure intact for the retry policy and the bench. Only the
/// host and port go into the text, never credentials, paths or query strings.
struct TroubleWords {
    let lead: String
    let tail: String
    let before: String
    let site: String?
    let after: String
    let form: Bool

    init(_ message: String, at address: URL?) {
        let name = FailureSite(address)
        form = message == "The form didn't go."
        switch message {
        case "The site refused the connection.":
            lead = "The site refused"
            tail = "the connection."
            site = name?.text
            if name?.local == true {
                before = "Nothing answered at "
                after = ". If it's your server, check that it's running and listening on this port."
            } else {
                before = site == nil ? "The server" : "The server at "
                after = " refused the connection. It may be down or too busy to take requests."
            }
        case "No connection.":
            lead = "No"
            tail = "connection."
            site = nil
            before = "Your Mac lost its connection. Check your Wi-Fi or network cable, then try again."
            after = ""
        case "The site took too long to answer.":
            lead = "The site took"
            tail = "too long to answer."
            site = name?.text
            before = site == nil ? "The site" : "The site at "
            after = " didn't answer in time. It may be busy or temporarily out of reach."
        case "The connection isn't secure.":
            lead = "The connection isn't"
            tail = "secure."
            site = name?.text
            before = "Eden couldn't make a secure connection" + (site == nil ? "" : " to ")
            after = ". The site's certificate may have expired or may not belong to this site."
        case DNSRetryPolicy.gaveUp, DNSRetryPolicy.trying:
            lead = "Couldn't find"
            tail = "this site."
            site = name?.text
            before = site == nil ? "Eden couldn't find this site" : "Eden couldn't find a site at "
            after = message == DNSRetryPolicy.trying
                ? ". Eden is trying again and will show the page as soon as the site answers."
                : ". Check the address for typos and make sure you're connected to the internet."
        case "This page kept crashing.":
            lead = "This page kept"
            tail = "crashing."
            site = nil
            before = "The page stopped more than once while loading. If it keeps happening, try again later."
            after = ""
        case "This page kept running out of memory.":
            lead = "This page kept"
            tail = "running out of memory."
            site = nil
            before = "Close a few other tabs to free up memory, then try again."
            after = ""
        case CaptivePortal.message:
            lead = "This Wi-Fi needs you"
            tail = "to sign in first."
            site = nil
            before = "Sign in to the Wi-Fi network, then try loading this page again."
            after = ""
        case "The form didn't go.":
            lead = "The form"
            tail = "didn't go."
            site = nil
            before = "Go back to the form to check your answers and send it again."
            after = ""
        case "The page didn't load.":
            lead = "The page didn't"
            tail = "load."
            site = name?.text
            before = site == nil ? "Eden couldn't load this page" : "Eden couldn't load the page at "
            after = ". Check the address and try again."
        default:
            let lines = message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            lead = ""
            tail = lines.first.map(String.init) ?? message
            site = nil
            before = lines.count > 1 ? String(lines[1]) : "Check the address and try again."
            after = ""
        }
    }

    func detail(size: CGFloat) -> Text {
        let label = Text(verbatim: site ?? "")
            .font(.system(size: size - 1, weight: .medium, design: .monospaced))
            .foregroundStyle(Palette.ink)
        return Text("\(before)\(label)\(after)")
            .font(.system(size: size))
            .foregroundStyle(Palette.muted)
    }
}

/// A name on this Mac or its home network calls for different advice.
/// Treat IP literals separately from names, including bracketed IPv6.
struct FailureSite {
    let text: String
    let local: Bool

    init?(_ url: URL?) {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        let ascii = Hosts.ascii(host).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let shown = ascii.contains(":") ? "[\(ascii)]" : Hosts.display(ascii)
        text = url.port.map { "\(shown):\($0)" } ?? shown
        local = Self.localHost(ascii)
    }

    static func localHost(_ host: String) -> Bool {
        if Hosts.isLoopback(host) || host == "0.0.0.0" { return true }
        if host.contains(":") {
            guard let first = host.split(separator: ":", omittingEmptySubsequences: false).first,
                  let prefix = UInt16(first, radix: 16) else { return false }
            return prefix & 0xfe00 == 0xfc00 || prefix & 0xffc0 == 0xfe80
        }
        if Hosts.isAddress(host) {
            let parts = host.split(separator: ".").compactMap { UInt8($0) }
            return parts[0] == 10 || (parts[0] == 192 && parts[1] == 168)
                || (parts[0] == 172 && (16...31).contains(parts[1]))
                || (parts[0] == 169 && parts[1] == 254)
        }
        return !host.contains(".") || [".local", ".lan", ".home", ".home.arpa", ".localdomain", ".internal", ".test"]
            .contains { host.hasSuffix($0) }
    }
}

/// The hatched arch and its two dashed arcs stay still. A failed page may
/// sit in a tab for hours without needing another frame.
private struct TroubleArt: View {
    var body: some View {
        ZStack {
            Canvas { context, size in
                let orbit = SquircleOrbit.shared
                let canvas = artContext(context, size)
                // Each arc is 10 whole dash periods ([4, 10]) long, so its
                // dashes are never cut short.
                for start in [orbit.perimeter * 0.125, orbit.perimeter * 0.625] {
                    canvas.stroke(orbit.path(from: start - 70, length: 140),
                                  with: .color(Palette.ink.opacity(0.22)),
                                  style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 10]))
                }
            }
            TroubleMark()
        }
        .aspectRatio(320 / 248, contentMode: .fit)
    }
}

/// Hatch only the arch and its columns, leaving their gaps open.
private struct TroubleMark: View {
    var body: some View {
        Canvas { context, size in
            let canvas = artContext(context, size)
            let ink = Palette.ink
            let markRect = CGRect(x: 98, y: 54, width: 124, height: 140)
            let mark = Logomark().path(in: markRect)
            var hatch = canvas
            hatch.clip(to: mark, style: FillStyle(eoFill: true))
            var lines = Path()
            let top = markRect.minY - 12, bottom = markRect.maxY + 12
            let span = bottom - top
            var x = markRect.minX - span
            while x < markRect.maxX + 12 {
                lines.move(to: CGPoint(x: x, y: bottom))
                lines.addLine(to: CGPoint(x: x + span, y: top))
                x += 8.5
            }
            hatch.stroke(lines, with: .color(ink.opacity(0.20)),
                         style: StrokeStyle(lineWidth: 1, lineCap: .butt))
            canvas.stroke(mark, with: .color(ink.opacity(0.33)),
                          style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
        }
    }
}

/// The artwork's 320 × 248 canvas, scaled to fit and centred.
private func artContext(_ context: GraphicsContext, _ size: CGSize) -> GraphicsContext {
    var context = context
    let scale = min(size.width / 320, size.height / 248)
    context.translateBy(x: (size.width - 320 * scale) / 2, y: (size.height - 248 * scale) / 2)
    context.scaleBy(x: scale, y: scale)
    return context
}

/// The squircle |x / half|^5 + |y / half|^5 = 1, sampled at even distances
/// along it: an angle covers much more of a side than of a corner, so an
/// arc cut by angle stretched and shrank as it went round. Travelling by
/// distance keeps the arcs one size.
private struct SquircleOrbit {
    let points: [CGPoint]
    let step: CGFloat
    let perimeter: CGFloat

    static let shared: SquircleOrbit = {
        let centre = CGPoint(x: 160, y: 124)
        let half: CGFloat = 116
        let exponent: CGFloat = 2 / 5
        func raw(_ angle: CGFloat) -> CGPoint {
            let c = cos(angle), s = sin(angle)
            return CGPoint(x: centre.x + (c < 0 ? -1 : 1) * pow(abs(c), exponent) * half,
                           y: centre.y + (s < 0 ? -1 : 1) * pow(abs(s), exponent) * half)
        }

        let samples = 1024
        var rawPoints = (0..<samples).map { raw(2 * .pi * CGFloat($0) / CGFloat(samples)) }
        rawPoints.append(rawPoints[0])
        var lengths: [CGFloat] = [0]
        for i in 1..<rawPoints.count {
            lengths.append(lengths[i - 1] + hypot(rawPoints[i].x - rawPoints[i - 1].x,
                                                  rawPoints[i].y - rawPoints[i - 1].y))
        }
        let perimeter = lengths[lengths.count - 1]
        let count = Int(perimeter.rounded())
        let step = perimeter / CGFloat(count)
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        var sample = 0
        for i in 0..<count {
            let distance = CGFloat(i) * step
            while sample + 1 < samples, lengths[sample + 1] < distance { sample += 1 }
            let a = rawPoints[sample], b = rawPoints[sample + 1]
            let f = (distance - lengths[sample]) / (lengths[sample + 1] - lengths[sample])
            points.append(CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        }
        return SquircleOrbit(points: points, step: step, perimeter: perimeter)
    }()

    /// The point `distance` along the squircle, wrapping round.
    func point(at distance: CGFloat) -> CGPoint {
        var wrapped = distance.truncatingRemainder(dividingBy: perimeter)
        if wrapped < 0 { wrapped += perimeter }
        let position = wrapped / step
        let index = Int(position) % points.count
        let next = (index + 1) % points.count
        let f = position - floor(position)
        let a = points[index], b = points[next]
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    /// A stretch of fixed `length`, beginning `start` along the squircle.
    func path(from start: CGFloat, length: CGFloat) -> Path {
        var path = Path()
        let steps = max(24, Int(length * 0.5))
        for i in 0...steps {
            let point = point(at: start + length * CGFloat(i) / CGFloat(steps))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
