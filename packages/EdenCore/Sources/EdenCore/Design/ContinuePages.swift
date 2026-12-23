import SwiftUI

/// Keep the order for one presentation of New Tab. Only device IDs
/// persist here, so a closed page or a device removed from sync drops out.
public struct ContinuePages<Content: View>: View {
    private let devices: [DeviceTabs]
    private let content: ([Elsewhere.Offer]) -> Content
    @State private var order: [String] = []

    public init(_ devices: [DeviceTabs], @ViewBuilder content: @escaping ([Elsewhere.Offer]) -> Content) {
        self.devices = devices
        self.content = content
    }

    public var body: some View {
        // Activity is recorded on minute boundaries. Expire old cards
        // even while the page is still and no sync update arrives.
        TimelineView(.everyMinute) { _ in
            let pages = Elsewhere.continuations(from: devices, now: Date().timeIntervalSince1970, keeping: order)
            content(pages)
                .onChange(of: pages.map(\.device), initial: true) { _, ids in order = ids }
        }
    }
}
