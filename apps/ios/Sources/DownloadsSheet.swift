import EdenCore
import SwiftUI
import UniformTypeIdentifiers

/// What pages have handed over, newest first: tap one to open it, hold it
/// to save it elsewhere or share it, swipe it away to delete it. A private
/// tab's files are listed apart, while it is open.
struct DownloadsSheet: View {
    let downloads: Downloads
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                section(downloads.ordinaryItems)
                if !downloads.privateItems.isEmpty {
                    Section {
                        rows(downloads.privateItems)
                    } header: {
                        Text("Private")
                    } footer: {
                        Text("Gone when their private tab closes. Save one to Files to keep it.")
                    }
                }
            }
            .overlay {
                if downloads.ordinaryItems.isEmpty && downloads.privateItems.isEmpty {
                    ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
                                           description: Text("Files you download from pages are kept here, and in the Files app."))
                }
            }
            // Files taken away, or added, in the Files app since.
            .onAppear(perform: downloads.refresh)
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func section(_ items: [Download]) -> some View {
        if !items.isEmpty {
            Section { rows(items) }
        }
    }

    private func rows(_ items: [Download]) -> some View {
        ForEach(items) { item in
            DownloadRow(item: item) { downloads.stop(item) }
                .swipeActions {
                    Button(item.isGoing ? "Stop" : "Delete", role: .destructive) { downloads.delete(item) }
                }
                .contextMenu {
                    if let file = item.file {
                        Button("Open", systemImage: "eye") { FileActions.open(file) }
                        Button("Save to Files", systemImage: "folder") { FileActions.save(file) }
                        Button("Share", systemImage: "square.and.arrow.up") { FileActions.share(file) }
                        Divider()
                    }
                    if item.isGoing {
                        Button("Stop Download", systemImage: "xmark", role: .destructive) { downloads.stop(item) }
                    } else {
                        Button("Delete", systemImage: "trash", role: .destructive) { downloads.delete(item) }
                    }
                }
        }
    }
}

/// One file: what kind it is, its name, and how it is coming or how big it
/// came. Its own view, so a file coming redraws only its row.
private struct DownloadRow: View {
    let item: Download
    let stop: () -> Void
    /// The kind's tile, as large as the text beside it.
    @ScaledMetric(relativeTo: .body) private var tile = Metrics.siteIcon + 8

    var body: some View {
        Group {
            if let file = item.file {
                Button { FileActions.open(file) } label: { contents }
                    .buttonStyle(.plain)
            } else {
                contents
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if item.isGoing { Button("Stop Download", action: stop) }
        }
        .accessibilityIdentifier("download-row")
    }

    private var contents: some View {
        HStack(spacing: 12) {
            symbol
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Palette.ink)
                if item.isGoing {
                    ProgressView(value: item.fraction ?? 0)
                        .tint(Palette.ink)
                        .accessibilityHidden(true)
                }
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            if item.isGoing {
                Button("Stop Download", systemImage: "xmark.circle.fill", action: stop)
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(Palette.muted)
                    .reach(11)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The file's kind, on a tile of the wash as a site's icon is.
    private var symbol: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.icon, style: .continuous)
        return Image(systemName: Self.symbol(for: item.kind))
            .font(.body)
            .foregroundStyle(item.state == .failed ? Palette.off : Palette.ink)
            .frame(width: tile, height: tile)
            .background(Palette.wash, in: shape)
            .accessibilityHidden(true)
    }

    private var detail: String {
        let style = ByteCountFormatStyle(style: .file)
        switch item.state {
        case .going:
            guard item.expected > 0 else { return item.received > 0 ? item.received.formatted(style) : "Waiting…" }
            return "\(item.received.formatted(style)) of \(item.expected.formatted(style))"
        case .done:
            let when = item.date.formatted(.relative(presentation: .named))
            return item.expected > 0 ? "\(item.expected.formatted(style)) · \(when)" : when
        case .failed:
            return "Didn't finish"
        }
    }

    static func symbol(for kind: UTType?) -> String {
        guard let kind else { return "doc" }
        if kind.conforms(to: .pdf) { return "doc.richtext" }
        if kind.conforms(to: .image) { return "photo" }
        if kind.conforms(to: .movie) || kind.conforms(to: .video) { return "film" }
        if kind.conforms(to: .audio) { return "music.note" }
        if kind.conforms(to: .archive) { return "doc.zipper" }
        if kind.conforms(to: .text) { return "doc.text" }
        return "doc"
    }
}

/// Round Tabs while files come: how far they have, as one ring, inside the
/// button's edge. Its own view, and the only one that reads how far, so
/// only it redraws as they come.
struct DownloadRing: View {
    let downloads: Downloads

    var body: some View {
        ZStack {
            if let part = downloads.part {
                Circle()
                    .stroke(Palette.faint, lineWidth: Metrics.downloadRingLine)
                Circle()
                    .trim(from: 0, to: part)
                    .stroke(Palette.ink, style: StrokeStyle(lineWidth: Metrics.downloadRingLine, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.loading, value: part)
            }
        }
        .padding(Metrics.downloadRingInset)
        .animation(Motion.quick, value: downloads.busy)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
