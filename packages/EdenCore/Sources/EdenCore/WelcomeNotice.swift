import SwiftUI

/// Opening the default browser could put the terms behind setup itself.
/// Ship the site's Markdown in both apps so the reader also works offline.
enum WelcomeDocument: String, Identifiable {
    case terms, privacy

    var id: String { rawValue }
    var title: String { self == .terms ? "Terms of Use" : "Privacy Policy" }

    init?(link: URL) {
        guard link.host() == "edenbrowser.site" else { return nil }
        self.init(rawValue: link.lastPathComponent)
    }

    static func paragraphs(in source: String) -> [String] {
        // Skip the site's front matter, keeping its effective date.
        let parts = source.components(separatedBy: "\n---\n")
        var lines = [String]()
        if let date = parts.first?.components(separatedBy: "\n").first(where: { $0.hasPrefix("effective: ") }) {
            lines.append("Effective " + date.dropFirst("effective: ".count))
        }
        let body = parts.dropFirst().isEmpty ? source : parts.dropFirst().joined(separator: "\n---\n")
        lines += body.components(separatedBy: "\n").filter { !$0.isEmpty }
        return lines
    }

    private static let termsText = Self.terms.read()
    private static let privacyText = Self.privacy.read()

    var paragraphs: [String] { self == .terms ? Self.termsText : Self.privacyText }

    private func read() -> [String] {
        guard let file = Bundle.main.url(forResource: rawValue, withExtension: "md"),
              let source = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return Self.paragraphs(in: source)
    }
}

struct WelcomeNotice: View {
    @Binding var document: WelcomeDocument?

    private static let notice: AttributedString = {
        func link(_ page: WelcomeDocument) -> AttributedString {
            var label = AttributedString(page.title)
            label.link = URL(string: "https://edenbrowser.site/\(page.rawValue)")
            label.underlineStyle = .single
            return label
        }
        return AttributedString("By continuing, you agree to the ") + link(.terms)
            + AttributedString(". See our ") + link(.privacy) + AttributedString(".")
    }()

    var body: some View {
        Text(Self.notice)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.8))
            .tint(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { link in
                guard let page = WelcomeDocument(link: link) else { return .systemAction }
                document = page
                return .handled
            })
    }
}

struct WelcomeReader: View {
    @Environment(\.dismiss) private var dismiss
    @State var document: WelcomeDocument

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(document.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("welcome-legal-done")
            }.padding()
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    let lines = document.paragraphs
                    VStack(alignment: .leading, spacing: 12) {
                        if lines.isEmpty {
                            Text("This document is unavailable.").foregroundStyle(.secondary)
                        }
                        ForEach(lines.indices, id: \.self) { index in
                            let line = lines[index]
                            if line.hasPrefix("## ") {
                                Text(line.dropFirst(3)).font(.title3.bold()).padding(.top, 8)
                                    .accessibilityAddTraits(.isHeader)
                            } else {
                                let item = line.hasPrefix("- ") ? "• " + line.dropFirst(2) : line
                                let text = try? AttributedString(markdown: item, options: .init(interpretedSyntax: .inlineOnly),
                                                                 baseURL: URL(string: "https://edenbrowser.site/\(document.rawValue)"))
                                Text(text ?? AttributedString(item))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineSpacing(3).textSelection(.enabled).padding()
                }
                .id(document)
                .environment(\.openURL, OpenURLAction { link in
                    guard let page = WelcomeDocument(link: link) else { return .systemAction }
                    document = page
                    if let section = link.fragment {
                        DispatchQueue.main.async {
                            let lines = page.paragraphs
                            if let index = lines.firstIndex(where: { $0.lowercased() == "## " + section.replacingOccurrences(of: "-", with: " ") }) {
                                reader.scrollTo(index, anchor: .top)
                            }
                        }
                    }
                    return .handled
                })
            }
        }
        .foregroundStyle(Color.primary)
        .tint(.accentColor)
        #if os(macOS)
        .frame(width: 540, height: 470)
        #endif
    }
}
