import SwiftUI
import WebKit

// MARK: - Around the page

/// What a loaded package puts around the page: a bar over it, the page at a
/// device's size, a panel beside. Nothing loaded, the page as it was.
struct DevToolsStage: ViewModifier {
    @ObservedObject var browser: Browser
    @ObservedObject var packages = DevToolsPackages.shared

    func body(content: Content) -> some View {
        // Keep one page in the view tree when the dock opens, moves or
        // closes. Replacing it leaves the address field without focus.
        if let plugin = packages.loadedPrimary {
            let web = DevToolsPackages.eligiblePage(browser.active)
            let size = web.flatMap { plugin.viewportSize(webView: $0)?.sizeValue }
            let dock = web.flatMap { plugin.dockView(webView: $0) }
            let bar = web.flatMap { plugin.barView(webView: $0) }
            let placement = dock == nil ? nil : web.flatMap { plugin.dockPlacement(webView: $0) }
            let edge = placement?["edge"] as? String ?? "right"
            let length = CGFloat((placement?["size"] as? NSNumber)?.doubleValue ?? 360)
            GeometryReader { room in
                let across = edge == "bottom" ? room.size.height : room.size.width
                // The page keeps a strip it can be dragged back from.
                let docked = dock == nil ? 0 : min(max(length, 120), max(0, across - 80))
                let seam = DockSeam(vertical: edge == "bottom", sign: edge == "right" || edge == "bottom" ? -1 : 1,
                                    length: docked, resizable: placement != nil) { value in
                    if let web { plugin.setDockSize(value, webView: web) }
                }
                // One layout whichever edge: AnyLayout keeps its children,
                // the page among them, when it changes.
                let stack = edge == "bottom" ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                stack {
                    if let dock, edge == "left" {
                        Hosted(view: dock).id(ObjectIdentifier(dock)).frame(width: docked)
                        seam
                    }
                    VStack(spacing: 0) {
                        if let bar {
                            Hosted(view: bar).id(ObjectIdentifier(bar)).frame(height: 32)
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                        }
                        GeometryReader { inner in
                            let zoom = web?.pageZoom ?? 1
                            let wanted = size.map { CGSize(width: min($0.width * zoom, inner.size.width), height: min($0.height * zoom, inner.size.height)) }
                            content
                                .frame(width: wanted?.width, height: wanted?.height)
                                .frame(width: inner.size.width, height: inner.size.height)
                        }
                    }
                    .background(size == nil ? .clear : Palette.frame)
                    if let dock, edge != "left" {
                        seam
                        if edge == "bottom" {
                            Hosted(view: dock).id(ObjectIdentifier(dock)).frame(height: docked)
                        } else {
                            Hosted(view: dock).id(ObjectIdentifier(dock)).frame(width: docked)
                        }
                    }
                }
                .frame(width: room.size.width, height: room.size.height)
            }
        } else {
            content
        }
    }

    private struct Hosted: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ nsView: NSView, context: Context) {}
    }

    /// The line between the page and the panel; a package that places its
    /// panel can have it dragged, with the sidebar's grip.
    private struct DockSeam: View {
        let vertical: Bool
        /// Which way dragging grows the panel.
        let sign: CGFloat
        let length: CGFloat
        let resizable: Bool
        let resize: (Double) -> Void
        @State private var start: CGFloat?
        @State private var over = false

        var body: some View {
            Rectangle().fill(Palette.hairline)
                .frame(width: vertical ? nil : 1, height: vertical ? 1 : nil)
                .overlay {
                    if resizable {
                        Color.clear
                            .frame(width: vertical ? nil : 9, height: vertical ? 9 : nil)
                            .overlay { EdgeGrip(lit: over || start != nil).rotationEffect(.degrees(vertical ? 90 : 0)) }
                            .contentShape(Rectangle())
                            .onHover { inside in
                                over = inside
                                if inside { (vertical ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push() } else { NSCursor.pop() }
                            }
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                .onChanged { value in
                                    if start == nil { start = length }
                                    let moved = vertical ? value.translation.height : value.translation.width
                                    resize(Double((start ?? length) + sign * moved))
                                }
                                .onEnded { _ in start = nil })
                            .accessibilityLabel("Resize the developer tools")
                    }
                }
                .zIndex(1)
        }
    }
}
