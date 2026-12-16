import EdenCore
import Testing
@testable import Eden

/// The iPhone's bar folding as the page is read (BarTuck): it follows the
/// page point for point, settles to the nearer end, and stays open while
/// something holds it.
@MainActor
struct BarTests {
    @Test func foldFollowsThePageAndSettlesToTheNearerEnd() {
        let tuck = BarTuck()
        tuck.follow(Metrics.foldTravel / 4)
        #expect(abs(tuck.fold - 0.25) < 0.001)
        tuck.rest()
        #expect(tuck.fold == 0)
        tuck.follow(Metrics.foldTravel * 0.75)
        tuck.rest()
        #expect(tuck.fold == 1)
        // Back up the page, it opens as far.
        tuck.follow(-Metrics.foldTravel / 2)
        #expect(abs(tuck.fold - 0.5) < 0.001)
        // Never past either end.
        tuck.follow(Metrics.foldTravel * 4)
        #expect(tuck.fold == 1)
        tuck.follow(-Metrics.foldTravel * 4)
        #expect(tuck.fold == 0)
    }

    @Test func heldOrOpenedByHandItStaysOpen() {
        let tuck = BarTuck()
        tuck.follow(Metrics.foldTravel)
        tuck.held = true
        #expect(tuck.fold == 0)
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 0)
        tuck.held = false
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 1)
        // A tap opens it until a finger next takes the page.
        tuck.show()
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 0)
        tuck.touched()
        tuck.follow(Metrics.foldTravel)
        #expect(tuck.fold == 1)
    }
}
