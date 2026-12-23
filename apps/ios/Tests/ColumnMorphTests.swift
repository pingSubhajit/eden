import CoreGraphics
import EdenCore
import Testing
@testable import Eden

/// Where the iPad's glass is between the bar and the column.
struct ColumnMorphTests {
    private let stage = ColumnStage(window: CGSize(width: 834, height: 1210), bottom: 20, column: 268, name: 120)

    @Test func theGlassIsTheBarsAddressAtOneEndAndTheColumnAtTheOther() {
        #expect(stage.glass(.away, fold: 0) == stage.address(0))
        #expect(stage.glass(.away, fold: 1) == stage.address(1))
        #expect(stage.glass(.over, fold: 0) == CGRect(x: 8, y: 8, width: 268, height: 1194))
        #expect(stage.glass(.beside, fold: 0) == CGRect(x: 0, y: 0, width: 268, height: 1210))
    }

    @Test func theBarIsInTheMiddleOpenAndFolded() {
        for width: CGFloat in [500, 600, 834, 1210] {
            let stage = ColumnStage(window: CGSize(width: width, height: 800), bottom: 20, column: 268, name: 120)
            let open = stage.address(0), side = 2 * (Metrics.bar + Metrics.barGap)
            #expect(open.minX - side >= Metrics.gutter)
            #expect(open.midX == width / 2)
            #expect(stage.address(0.5).midX == width / 2)
        }
        #expect(stage.address(1).midX == stage.window.width / 2)
        #expect(stage.address(1).size == CGSize(width: 120, height: Metrics.barFolded))
    }

    @Test func itGoesToTheSideAlongTheFootAndGrowsUpFromThere() {
        let aside = stage.glass(ColumnShape(across: 1), fold: 0)
        #expect(aside.minX == 8 && aside.width == 268)
        #expect(aside.height == Metrics.bar && aside.maxY == stage.window.height - 8)
        let half = stage.glass(ColumnShape(across: 1, up: 0.5), fold: 0)
        #expect(half.maxY == aside.maxY && half.height > aside.height)
    }

    @Test func theBarsWordsAreGoneBeforeTheColumnsRowsCome() {
        #expect(ColumnShape.away.barShown == 1 && ColumnShape.away.columnShown == 0)
        #expect(ColumnShape.over.barShown == 0 && ColumnShape.over.columnShown == 1)
        for step in stride(from: CGFloat(0), through: 1, by: 0.05) {
            let shape = ColumnShape(across: 1, up: step)
            #expect(shape.barShown == 0 || shape.columnShown == 0)
        }
    }

    @Test func theCornerIsNeverRounderThanTheGlassIsWide() {
        for across in stride(from: CGFloat(0), through: 1, by: 0.25) {
            for up in stride(from: CGFloat(0), through: 1, by: 0.25) {
                let shape = ColumnShape(across: across, up: up)
                #expect(stage.corner(shape, fold: 0) <= stage.glass(shape, fold: 0).height / 2)
            }
        }
        #expect(stage.corner(.beside, fold: 0) == 0)
    }
}
