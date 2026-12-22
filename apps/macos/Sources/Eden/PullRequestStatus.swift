import EdenCore
import SwiftUI

enum PullRequestStatus: String {
    case open, draft, merged, closed

    var label: String { "Pull request \(rawValue)" }

    /// The conversation path identifies the PR across GitHub's tabbed views.
    static func path(for url: URL?) -> String? {
        guard let url, url.scheme?.lowercased() == "https", url.host()?.lowercased() == "github.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return nil }
        let path = url.path(percentEncoded: true)
        let route = #/(?<pr>/[A-Za-z0-9-]+/[A-Za-z0-9_.-]+/pull/[1-9][0-9]*)(?:/(?:checks|(?:files|changes|commits)(?:/[0-9a-fA-F]{40})?))?/?/#
        guard let match = path.wholeMatch(of: route) else { return nil }
        return match.pr.lowercased()
    }

    /// GitHub's React header identifies the PR by its Conversation link. The
    /// older Files header puts the same identity on the state partial itself.
    /// Never read labels in comments, related issues or timeline events.
    static let readHeader = """
    const header = document.querySelector('[data-telemetry-action="pull_requests.header.region"]');
    if (header) {
      const conversation = header.querySelector('a[data-telemetry-action="pull_requests.navigation.conversation"]');
      if (conversation?.getAttribute('href')?.toLowerCase() !== path) return null;
      const label = header.querySelector('[data-component="PageHeader.Description"] [data-component="StateLabel"]');
      switch (label?.dataset.status) {
        case 'pullOpened': return 'open';
        case 'pullClosed': return 'closed';
        case 'pullMerged': return 'merged';
        case 'draft': return 'draft';
        default: return null;
      }
    }
    const partial = document.querySelector('#pull-state');
    if (partial?.dataset.url?.toLowerCase() !== path + '/partials/state') return null;
    switch (partial.querySelector(':scope > .State')?.title) {
      case 'Status: Open': return 'open';
      case 'Status: Closed': return 'closed';
      case 'Status: Merged': return 'merged';
      case 'Status: Draft': return 'draft';
      default: return null;
    }
    """

    static let inspect = """
    const href = new URL(address).href;
    if (location.href !== href) return null;
    const read = () => {
      \(readHeader)
    };
    const state = read() ?? '';
    if (state !== previous) return state;
    // Changes to the same PR can arrive without a navigation. Watch the
    // header and its removal, without rescanning for edits to comments.
    // Only watch the whole document while waiting for a missing header.
    return await new Promise(resolve => {
      const finish = value => {
        observer.disconnect();
        clearTimeout(timeout);
        delete window.__edenCancelPRRead;
        resolve(value);
      };
      const observer = new MutationObserver(() => {
        if (location.href !== href) { finish(null); return; }
        const now = read() ?? '';
        if (now !== previous) finish(now);
        else if (root && !root.isConnected) watch();
      });
      const timeout = state ? undefined : setTimeout(() => finish(null), 10000);
      window.__edenCancelPRRead = () => finish(null);
      let root;
      function watch() {
        observer.disconnect();
        root = state && (document.querySelector('[data-telemetry-action="pull_requests.header.region"]')
                         || document.querySelector('#pull-state'));
        observer.observe(root || document, {subtree: true, childList: true, attributes: true,
                                            attributeFilter: ['href', 'data-url', 'data-status', 'title']});
        for (let node = root?.parentNode; node; node = node.parentNode)
          observer.observe(node, {childList: true});
      }
      watch();
    });
    """
}

/// GitHub's small Octicons, tinted as template images in the tab's appearance.
struct PullRequestSign: View {
    let state: PullRequestStatus
    @Environment(\.greys) private var greys

    private static let images: [PullRequestStatus: NSImage] = Octicons.svg.compactMapValues { svg in
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.size = NSSize(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
        return image
    }

    private var colour: Color {
        switch state {
        case .open: return GroupColour.sage.title
        case .merged: return GroupColour.heather.title
        case .closed: return GroupColour.madder.title
        case .draft: return greys.muted
        }
    }

    var body: some View {
        if let image = Self.images[state] {
            Image(nsImage: image)
                .renderingMode(.template)
                .foregroundStyle(colour)
                .frame(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
                .accessibilityLabel(state.label)
                .help(state.label)
        }
    }
}
