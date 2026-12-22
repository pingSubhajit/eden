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
    @Test func welcomeArtLeavesOutTheMacSidebar() throws {
        let folder = try #require(Bundle.main.resourceURL).appendingPathComponent("FirstPages")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let scenes = ["dawn.jpg", "balloons.jpg", "cable.jpg"]
        let guides = ["commute.svg", "field.svg", "garden.svg"]
        let logos = Engine.allCases.filter { $0 != .custom }.map { $0.rawValue + ".png" }
        #expect(Set(files) == Set(scenes + guides + logos + ["first-light.png"]))
    }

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

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func greysFollowContrast(_ style: UIUserInterfaceStyle) {
        let greys = [(Palette.muted, Tokens.Palette.muted), (Palette.faint, Tokens.Palette.faint),
                     (Palette.off, Tokens.Palette.off), (Palette.deck, Tokens.Palette.deck)]
        for (colour, tone) in greys {
            let grey = UIColor(colour)
            for contrast in [UIAccessibilityContrast.normal, .high, .normal] {
                let traits = UITraitCollection {
                    $0.userInterfaceStyle = style
                    $0.accessibilityContrast = contrast
                }
                let expected = tone.white(dark: style == .dark, increasedContrast: contrast == .high)
                var white: CGFloat = 0
                var alpha: CGFloat = 0
                let read = grey.resolvedColor(with: traits).getWhite(&white, alpha: &alpha)
                #expect(read)
                #expect(abs(white - expected) < 0.001)
            }
        }
    }

    /// A layer keeps the colour it was given until the view redraws it.
    @Test func aLoadingRingFollowsContrastWithoutBeingRecreated() throws {
        let view = LoadingRing.RingView()
        let ring = try #require(view.layer.sublayers?.first as? CAShapeLayer)
        view.traitOverrides.userInterfaceStyle = .light
        for contrast in [UIAccessibilityContrast.normal, .high, .normal] {
            view.traitOverrides.accessibilityContrast = contrast
            view.updateTraitsIfNeeded()
            view.layoutIfNeeded()
            let white = Tokens.Palette.muted.white(dark: false, increasedContrast: contrast == .high)
            #expect(ring.strokeColor == UIColor(white: white, alpha: 1).cgColor)
        }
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
