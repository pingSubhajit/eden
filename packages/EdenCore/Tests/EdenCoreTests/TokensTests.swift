import CoreGraphics
import EdenCore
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

    /// Damped all the way, the page lands without passing where it goes.
    @Test func landNeverOvershoots() {
        var time = 0.0
        while time < 1 {
            #expect(Tokens.Motion.land.value(at: time) <= 1)
            time += 1.0 / 240
        }
    }

    /// A little give: closing up passes its place before settling.
    @Test func closeUpOvershoots() {
        let most = stride(from: 0.0, to: 1, by: 1.0 / 240).map { Tokens.Motion.closeUp.value(at: $0) }.max() ?? 0
        #expect(most > 1.01)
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

    @Test func tonesResolveByAppearance() {
        #expect(Tokens.Palette.ink.white(dark: false) == 0.09)
        #expect(Tokens.Palette.ink.white(dark: true) == 0.93)
        #expect(Tokens.Palette.unsafe.rgb(dark: true).green == 0.75)
    }

    /// The page menu's cards run parallel to its edge, inside its padding.
    @Test func panelCardsSitInsideThePanel() {
        #expect(Tokens.Radius.panel - Tokens.Radius.panelCard == Tokens.Metrics.menuPadding)
        #expect(Tokens.Metrics.menuPadding == 10)
    }

    /// What the bar covers of the screen's foot: the bar, the air above
    /// and below it, and the home indicator's safe area.
    @Test func footCoversTheBar() {
        let safe: CGFloat = 34
        #expect(Tokens.Metrics.foot(safe: safe) == safe + 70)
        #expect(Tokens.Metrics.foot(safe: safe, folded: true) == safe + 36)
    }

    /// The blur under the bar grows toward the screen's edge: each band
    /// starts lower and blurs more than the one before.
    @Test func theBlurRisesTowardTheEdge() {
        let steps = Tokens.Blur.steps
        #expect(steps.first?.from == 0)
        for (upper, lower) in zip(steps, steps.dropFirst()) {
            #expect(lower.from > upper.from)
            #expect(lower.strength > upper.strength)
        }
        #expect(steps.allSatisfy { $0.from < 1 && $0.strength < 1 })
    }
}

extension Tokens.Spring: CustomTestStringConvertible {
    public var testDescription: String { "spring(\(response), \(damping))" }
}
