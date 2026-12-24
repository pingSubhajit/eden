import EdenCore
import Testing

struct SpaceWashTests {
    @Test func aGroupsColourIsReadByNameAndAnUnknownOneIsStone() {
        for colour in GroupColour.allCases { #expect(GroupColour(synced: colour.rawValue) == colour) }
        #expect(GroupColour(synced: nil) == .stone)
        #expect(GroupColour(synced: "chartreuse") == .stone)
    }
}
