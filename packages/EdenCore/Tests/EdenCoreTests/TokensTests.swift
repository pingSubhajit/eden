import CoreGraphics
import EdenCore
import Foundation
import Testing

/// The springs a hand-driven motion is moved on (Tokens.Spring): where they
/// start and end, how they set off, and how long they take, which is what
/// lets the deck's display link stop on time.
struct TokensTests {
    private static let springs = [Tokens.Motion.glide, Tokens.Motion.settle, Tokens.Motion.closeUp, Tokens.Motion.land,
                                  Tokens.Motion.flight, Tokens.Motion.thrown,
                                  Tokens.Spring(response: 0.3, damping: 1.4)]

    @Test(arguments: springs)
    func startsAtNoughtAndEndsAtOne(_ spring: Tokens.Spring) {
        #expect(spring.value(at: 0) == 0)
        #expect(abs(spring.value(at: 3) - 1) < 0.0001)
    }

    /// Starting at a speed, it leaves at that speed: a finger's flick
    /// carries on into the spring without a jolt.
    @Test(arguments: springs)
    func setsOffAtTheVelocityGiven(_ spring: Tokens.Spring) {
        let step = 0.000_01
        for velocity in [0.0, 4, -3] {
            let start = spring.value(at: step, velocity: velocity) / step
            #expect(abs(start - velocity) < 0.01)
        }
    }

    /// Either side of damped all the way, the three ways of working it out
    /// agree, so a spring tuned across the line doesn't jump.
    @Test func dampingBranchesMeet() {
        let under = Tokens.Spring(response: 0.38, damping: 0.999)
        let even = Tokens.Spring(response: 0.38, damping: 1)
        let over = Tokens.Spring(response: 0.38, damping: 1.001)
        for time in stride(from: 0.0, to: 0.8, by: 0.05) {
            #expect(abs(under.value(at: time, velocity: 3) - even.value(at: time, velocity: 3)) < 0.002)
            #expect(abs(over.value(at: time, velocity: 3) - even.value(at: time, velocity: 3)) < 0.002)
        }
    }

    /// Once its time is up it stays put, and not long before then it hadn't.
    @Test(arguments: springs)
    func durationIsWhenItStaysPut(_ spring: Tokens.Spring) {
        let done = spring.duration()
        #expect(done > 0.1 && done < 2)
        for time in stride(from: done, to: done + 1, by: 1.0 / 120) {
            #expect(abs(1 - spring.value(at: time)) <= 0.001)
        }
        // The last frame before it was still outside.
        #expect(abs(1 - spring.value(at: done - 1.0 / 240)) > 0.001)
    }

    @Test(arguments: [false, true])
    func increasedContrastOnlyMovesTheQuieterGreys(_ dark: Bool) {
        typealias Palette = Tokens.Palette
        let quiet = [Palette.muted, Palette.off, Palette.faint]
        let usual: [CGFloat] = dark ? [0.58, 0.44, 0.32] : [0.55, 0.58, 0.83]
        #expect(quiet.map { $0.white(dark: dark) } == usual)
        let ink = Palette.ink.white(dark: dark)
        var distance: CGFloat = 0
        for tone in quiet {
            let stronger = tone.white(dark: dark, increasedContrast: true)
            #expect(abs(stronger - ink) > distance)
            #expect(abs(stronger - ink) < abs(tone.white(dark: dark) - ink))
            distance = abs(stronger - ink)
        }
        for tone in [Palette.ink, Palette.ground, Palette.deck, Palette.wash, Palette.pinLive,
                     Palette.hover, Palette.hairline, Palette.backdrop] {
            #expect(tone.white(dark: dark, increasedContrast: true) == tone.white(dark: dark))
        }
    }

    @Test(arguments: [false, true])
    func increasedContrastIsReadableOnTheDeckAndTiles(_ dark: Bool) {
        typealias Palette = Tokens.Palette
        func luminance(_ tone: Tokens.Tone) -> CGFloat {
            let white = tone.white(dark: dark, increasedContrast: true)
            return white <= 0.04045 ? white / 12.92 : pow((white + 0.055) / 1.055, 2.4)
        }
        for ground in [Palette.ground, Palette.deck, Palette.wash, Palette.pinLive] {
            for tone in [Palette.muted, Palette.off, Palette.faint] {
                let a = luminance(ground), b = luminance(tone)
                #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= 4.5)
            }
        }
    }
}

extension Tokens.Spring: CustomTestStringConvertible {
    public var testDescription: String { "spring(\(response), \(damping))" }
}
