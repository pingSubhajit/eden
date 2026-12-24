import CoreGraphics
import Foundation
import Testing
@testable import Eden

/// The iPad's column before it is drawn (ColumnPlan.swift): where each line
/// of it lies, and where something carried over it lands.
struct ColumnPlanTests {
    private let sizes = ColumnPlan.Sizes(width: 240)
    private let ids = (0..<8).map { _ in UUID() }
    private let folder = UUID()
    private let group = UUID()

    /// Two squares, a pinned row and a folder of two; a tab, a group of two
    /// and another tab open.
    private var contents: ColumnContents {
        ColumnContents(squares: [ids[0], ids[1]],
                       kept: [.row(ids[2]), .block(.init(id: folder, rows: [ids[3], ids[4]]))],
                       open: [.row(ids[5]), .block(.init(id: group, rows: [ids[6]])), .row(ids[7])])
    }

    private func aim(_ cargo: ColumnCargo, in contents: ColumnContents? = nil, keeps: Bool = true, isShared: Bool = false) -> ColumnAim {
        ColumnAim(contents: contents ?? self.contents, cargo: cargo, sizes: sizes, keeps: keeps, isShared: isShared)
    }

    // MARK: - laying out

    @Test func linesRunDownWithoutOverlapping() {
        let plan = ColumnPlan(contents, sizes: sizes)
        let rows = plan.lines.filter { !$0.isSquare }
        #expect(rows.map(\.id) == [.tab(ids[2]), .block(folder), .tab(ids[3]), .tab(ids[4]), .line, .newTab,
                                   .tab(ids[5]), .block(group), .tab(ids[6]), .tab(ids[7])])
        for (above, below) in zip(rows, rows.dropFirst()) { #expect(above.frame.maxY <= below.frame.minY) }
        for line in plan.lines { #expect(line.frame.minX >= 0 && line.frame.maxX <= sizes.width) }
        #expect(plan.height == rows.last?.frame.maxY)
        #expect(plan.surfaces.map(\.id) == [.block(folder), .block(group)])
        for surface in plan.surfaces {
            guard case .block(let id) = surface.id else { continue }
            for line in plan.lines where line.block == id { #expect(surface.frame.contains(line.frame)) }
        }
    }

    @Test func aFoldedBlockGoesOnShowingTheTabInFront() {
        var folded = contents
        folded.kept[1] = .block(.init(id: folder, rows: [ids[3], ids[4]], folded: true))
        #expect(ColumnPlan(folded, sizes: sizes).lines.filter { $0.block == folder }.isEmpty)
        #expect(ColumnPlan(folded, sizes: sizes).surfaces.first?.bare == true)
        folded.front = ids[4]
        #expect(ColumnPlan(folded, sizes: sizes).lines.filter { $0.block == folder }.map(\.id) == [.tab(ids[4])])
        #expect(ColumnPlan(folded, sizes: sizes).surfaces.first?.bare == false)
    }

    @Test func draggingATabOverADeviceFindsItsHeadingAndItsNestedPages() throws {
        var column = contents
        let section = ColumnContents.Device.Section(group: group, pages: ["a"])
        column.devices = [.init(id: "mac", sections: [section], opened: true)]
        let target = aim(.tab(ids[5]), in: column)
        for id in [ColumnPlan.ID.device("mac"), .section("mac", group), .page("mac", "a")] {
            let frame = try #require(target.plan(at: nil).frame(of: id))
            let point = CGPoint(x: frame.midX, y: frame.midY)
            #expect(target.device(at: point, holding: nil) == "mac")
            #expect(aim(.block(folder), in: column).device(at: point, holding: nil) == nil)
        }
        #expect(target.device(at: .zero, holding: nil) == nil)
    }

    @Test func anotherDevicesPagesShowOnlyOnceOpened() {
        let section = ColumnContents.Device.Section(group: group, pages: ["a", "b"])
        var column = ColumnContents(devices: [.init(id: "mac", sections: [.init(group: nil, pages: ["c"]), section])])
        #expect(ColumnPlan(column, sizes: sizes).lines.map(\.id) == [.device("mac"), .line, .newTab])
        column.devices[0].opened = true
        #expect(ColumnPlan(column, sizes: sizes).lines.map(\.id)
                == [.device("mac"), .page("mac", "c"), .section("mac", group), .page("mac", "a"), .page("mac", "b"), .line, .newTab])
    }

    // MARK: - moving

    @Test func everythingFindsItsPlaceAndGoesBackToIt() throws {
        let cargo = ids.map(ColumnCargo.tab) + [.block(folder), .block(group)]
        for one in cargo {
            let place = try #require(contents.place(of: one))
            #expect(contents.removing(one).putting(one, block: contents.block(one.id), at: place) == contents, "\(place)")
        }
        #expect(contents.place(of: .tab(ids[3])) == .folder(folder, 0))
        #expect(contents.place(of: .tab(UUID())) == nil)
    }

    // MARK: - aiming

    /// Wherever it is over the column, asking again under the same finger
    /// with the room already made gives the same answer: nothing flickers.
    @Test func anAnswerHoldsUnderAStillFinger() {
        let cargo: [ColumnCargo] = [.tab(ids[0]), .tab(ids[2]), .tab(ids[4]), .tab(ids[5]), .tab(ids[7]), .block(folder), .block(group)]
        for one in cargo {
            let aim = aim(one)
            for x in [20.0, 120, 220] {
                var held: ColumnPlace?
                for y in stride(from: 0.0, through: 640, by: 3) {
                    let point = CGPoint(x: x, y: y)
                    var last = aim.place(at: point, holding: held)
                    var turns = 0
                    while turns < 4 {
                        let next = aim.place(at: point, holding: last)
                        if next == last { break }
                        last = next
                        turns += 1
                    }
                    #expect(turns < 4, "\(one) at \(point) never settles")
                    held = last
                }
            }
        }
    }

    @Test func aTabGoesOverTheLineIntoAFolderAndAmongTheSquares() throws {
        let cargo = ColumnCargo.tab(ids[7]), aim = aim(cargo)
        let bare = ColumnPlan(contents.removing(cargo), sizes: sizes, carrying: true, shelf: true)
        let inFolder = try #require(bare.frame(of: .tab(ids[4])))
        #expect(aim.place(at: CGPoint(x: 120, y: inFolder.minY + 4), holding: nil) == .folder(folder, 1))
        let row = try #require(bare.frame(of: .tab(ids[2])))
        #expect(aim.place(at: CGPoint(x: 120, y: row.minY + 4), holding: nil) == .kept(0))
        #expect(aim.place(at: CGPoint(x: 5, y: 10), holding: nil) == .square(0))
        #expect(aim.place(at: CGPoint(x: 235, y: 10), holding: nil) == .square(2))
        #expect(aim.place(at: CGPoint(x: 120, y: 2_000), holding: nil) == .open(2))
    }

    @Test func aPageThatCantBePinnedStaysUnderTheLine() {
        let aim = aim(.tab(ids[7]), keeps: false)
        for y in stride(from: 0.0, through: 640, by: 7) {
            #expect(!aim.place(at: CGPoint(x: 120, y: y), holding: nil).isKept)
        }
    }

    @Test func aBlockGoesInNoBlockAndNoSquare() {
        for cargo in [ColumnCargo.block(folder), .block(group)] {
            for y in stride(from: 0.0, through: 640, by: 7) {
                let place = aim(cargo).place(at: CGPoint(x: 120, y: y), holding: nil)
                #expect(place.block == nil)
                if case .square = place { Issue.record("a block among the squares") }
            }
        }
    }

    /// The pins every space shows stay ahead of a space's own, whichever of
    /// them is carried.
    @Test func sharedPinsStayAheadOfASpacesOwn() {
        var column = contents
        column.sharedSquares = 1
        column.sharedRows = 1
        let own = aim(.tab(ids[1]), in: column), everywhere = aim(.tab(ids[0]), in: column, isShared: true)
        for x in stride(from: 0.0, through: 240, by: 20) {
            for y in stride(from: 0.0, through: 640, by: 9) {
                let point = CGPoint(x: x, y: y)
                switch own.place(at: point, holding: nil) {
                case .square(let at): #expect(at >= 1)
                case .kept(let at): #expect(at >= 1)
                default: break
                }
                switch everywhere.place(at: point, holding: nil) {
                case .square(let at): #expect(at == 0)
                case .kept(let at): #expect(at <= 1)
                case .folder: Issue.record("a shared pin in a space's folder")
                default: break
                }
            }
        }
    }
}
