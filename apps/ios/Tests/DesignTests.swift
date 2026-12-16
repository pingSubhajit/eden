import EdenCore
import SwiftUI
import Testing
import UIKit
@testable import Eden

/// The iPhone's side of the design tokens (Design.swift): the chrome's text
/// stops growing at its cap, so the bar holds together at the largest text
/// sizes, and the greys follow the appearance they are drawn in.
@MainActor
struct DesignTests {
    @Test func chromeTextStopsGrowingAtItsCap() {
        let capped = ChromeType.pointSize(.body, at: ChromeType.cap)
        #expect(ChromeType.pointSize(.body, at: .accessibility5) == capped)
        #expect(ChromeType.pointSize(.body, at: .accessibility2) == capped)
        // Below the cap it still follows Dynamic Type.
        #expect(ChromeType.pointSize(.body, at: .small) < ChromeType.pointSize(.body, at: .large))
        #expect(ChromeType.pointSize(.body, at: .large) < capped)
    }

    @Test func greysFollowTheAppearance() {
        let ink = UIColor(Tokens.Palette.ink)
        var white: CGFloat = 0
        var alpha: CGFloat = 0
        ink.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getWhite(&white, alpha: &alpha)
        #expect(abs(white - Tokens.Palette.ink.light) < 0.001)
        ink.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
        #expect(abs(white - Tokens.Palette.ink.dark) < 0.001)
    }

    /// SwiftUI resolves colours on its own rendering thread as well as the
    /// main one; a grey resolved off the main thread must not stop the app.
    @Test func greysResolveOffTheMainThread() async {
        let deck = UIColor(Tokens.Palette.deck)
        let white = await Task.detached {
            var white: CGFloat = 0
            var alpha: CGFloat = 0
            deck.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
            return white
        }.value
        #expect(abs(white - Tokens.Palette.deck.dark) < 0.001)
    }
}
