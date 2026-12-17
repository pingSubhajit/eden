import EdenCore
import SwiftUI

/// First launch and Settings share the same four pages. Revisiting them
/// never changes the owner's sync choice.
struct Welcome: View {
    let browser: Browser
    let finish: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.openURL) private var openURL
    @AccessibilityFocusState private var heading: Bool

    private static let painting = Bundle.main.url(forResource: "welcome", withExtension: "jpg")
        .flatMap { UIImage(contentsOfFile: $0.path) }

    private struct Slide {
        let symbol: String
        let title: String
        let words: String
    }

    private var slides: [Slide] {
        [
            Slide(symbol: "globe", title: "Welcome to Eden",
                  words: "Open a page, follow a link and come back to your tabs whenever you like."),
            Slide(symbol: "pin", title: "Pins and spaces",
                  words: "Pin the pages you return to. Turn on Spaces in Settings to keep work and home apart."),
            Slide(symbol: "laptopcomputer.and.iphone", title: "Your tabs on every device",
                  words: browser.settings.syncs
                    ? "iCloud sync is on. Pick up a page on another device signed in to your Apple Account."
                    : "Turn on iCloud sync in Settings to pick up a page on another device."),
            Slide(symbol: "checkmark.circle", title: "Make Eden yours",
                  words: "Choose Eden as your default browser to open links here from other apps.")
        ]
    }

    var body: some View {
        let slide = slides[page]
        let last = page == slides.count - 1
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 24) {
                    HStack {
                        Text("Step \(page + 1) of \(slides.count)").font(.subheadline)
                        Spacer()
                        Button(last ? "Done" : "Skip", action: finish)
                            .buttonStyle(.glass)
                            .accessibilityIdentifier("welcome-dismiss")
                    }
                    Spacer(minLength: 22)
                    Image(systemName: slide.symbol)
                        .font(.system(size: 36, weight: .light))
                        .frame(width: 88, height: 88)
                        .glassEffect(.regular, in: Circle())
                        .accessibilityHidden(true)
                    Text(slide.title)
                        .displayFont(Tokens.Display.title)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($heading)
                    Text(slide.words).font(.body).lineSpacing(4).foregroundStyle(.white.opacity(0.84))
                    Spacer(minLength: 30)
                    Button {
                        if last {
                            finish()
                            if let url = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) {
                                openURL(url)
                            }
                        } else {
                            Feel.tick.play()
                            withAnimation(still ? nil : Motion.glide) { page += 1 }
                            heading = true
                        }
                    } label: {
                        Text(last ? "Open Default Apps" : "Continue")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("welcome-next")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500, minHeight: max(0, space.size.height - 48))
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            if let painting = Self.painting {
                GeometryReader { bounds in
                    Image(uiImage: painting)
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .overlay {
                            LinearGradient(colors: [.black.opacity(0.48), .black.opacity(0.65), .black.opacity(0.52)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }
}
