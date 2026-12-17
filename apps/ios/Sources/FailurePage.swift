import EdenCore
import SwiftUI

/// A page that never arrived: why, in one plain sentence, what to do about
/// it, the address it was going to, and Try Again in a capsule of glass. On
/// the app's own ground, whatever the page before it was.
struct FailurePage: View {
    let failure: PageFailure
    let retryLabel: String
    let retry: () -> Void

    var body: some View {
        // In the middle where it fits; scrolling, at the largest text sizes,
        // where it doesn't.
        ViewThatFits(in: .vertical) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView { content.padding(.vertical, 40) }
        }
        .background(Palette.ground.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("failure")
    }

    private var content: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text(failure.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if !failure.advice.isEmpty {
                    Text(failure.advice)
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }
                if let address = failure.address {
                    // Quieter than the words above it, by its size: the
                    // pill says it too.
                    Text(Address.pretty(address))
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .padding(.top, 2)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            CapsuleButton(action: retry) {
                Label(retryLabel, systemImage: "arrow.clockwise")
            }
            .accessibilityIdentifier("try-again")
        }
        .padding(.horizontal, 32)
    }
}
