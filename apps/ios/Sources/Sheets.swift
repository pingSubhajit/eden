import EdenCore
import SwiftUI

/// Where you have been, newest first, searchable: tap to go back, swipe to
/// forget one place, or clear it all.
struct HistorySheet: View {
    let browser: Browser
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var asking = false
    /// Read again after each change to the history, or to what is searched.
    @State private var traces: [History.Trace] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(traces) { trace in
                    Button {
                        open(trace.url)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(trace.title.isEmpty ? trace.address : trace.title).lineLimit(1)
                            Text("\(trace.address) · \(trace.last.formatted(.relative(presentation: .named)))")
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { OpenInNewTab(browser: browser, url: trace.url, source: browser.active) }
                    .accessibilityIdentifier("history-row")
                }
                .onDelete { offsets in
                    for index in offsets { browser.history.forget(traces[index].key) }
                    reread()
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search History")
            .onChange(of: query) { _, _ in reread() }
            .onAppear(perform: reread)
            // A visit recorded, or the history finishing its load, behind the
            // sheet: read again once the change has landed (History says it
            // is coming before it does).
            .onReceive(browser.history.objectWillChange) { _ in
                Task { @MainActor in
                    await Task.yield()
                    reread()
                }
            }
            .overlay {
                if traces.isEmpty {
                    ContentUnavailableView(query.isEmpty ? "No History" : "Nothing Found", systemImage: "clock")
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", role: .destructive) { asking = true }
                        .disabled(traces.isEmpty && query.isEmpty)
                        .accessibilityIdentifier("clear-history")
                }
            }
            .confirmationDialog("Clear all history?", isPresented: $asking, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) {
                    browser.clearHistory(since: nil)
                    reread()
                }
            } message: {
                Text("Every place you have been, on this device. Bookmarks and open tabs stay.")
            }
        }
    }

    private func reread() {
        traces = browser.history.everything(matching: query)
    }
}
