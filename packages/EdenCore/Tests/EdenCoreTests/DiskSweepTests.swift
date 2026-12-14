import Foundation
import XCTest
@testable import EdenCore

/// A write cut short before its rename leaves `.<name>.<turn>.writing`
/// beside its file, with the same rows: the sweep at launch and with Clear
/// History takes it, a crash a moment ago's too, but never anything else in
/// the folder, nor a write of this run while it lands.
final class DiskSweepTests: XCTestCase {
    private let files = FileManager.default
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("disk-sweep-\(UUID().uuidString)", isDirectory: true)

    override func setUpWithError() throws {
        try files.createDirectory(at: folder.appendingPathComponent("inside"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? files.removeItem(at: folder)
    }

    private func file(_ name: String, age: TimeInterval) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(#"{"tabs":["#.utf8).write(to: url)
        try files.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }

    func testAStrayLeftByAWriteCutShortGoes() throws {
        let old = try file(".history.json.4711.writing", age: 3600)
        let deeper = try file("inside/.picture.png.12.writing", age: 120)
        let fresh = try file(".history.json.13.writing", age: 1)
        Disk.sweepStrays(in: folder)
        XCTAssertFalse(files.fileExists(atPath: old.path), "a stray outlived the sweep")
        XCTAssertFalse(files.fileExists(atPath: fresh.path), "a crash a moment ago left one for good")
        XCTAssertFalse(files.fileExists(atPath: deeper.path), "a stray in a folder inside outlived the sweep")
    }

    func testEverythingElseStays() throws {
        let kept = try file("history.json", age: 3600)
        let shown = try file("notes.writing", age: 3600)
        let hidden = try file(".hidden.json", age: 3600)
        Disk.sweepStrays(in: folder)
        for url in [kept, shown, hidden] {
            XCTAssertTrue(files.fileExists(atPath: url.path), url.lastPathComponent)
        }
    }

    /// Writes and sweeps asked for together: every write lands whole, and
    /// nothing is left beside it.
    func testWritesLandWholeWhileSweepsRun() throws {
        let target = folder.appendingPathComponent("busy.json")
        for turn in 0..<200 {
            Disk.write(target) { Data("\(turn)".utf8) }
            if turn % 3 == 0 { Disk.sweep(folder) }
        }
        let done = expectation(description: "now writes")
        DispatchQueue.global().async {
            for turn in 200..<400 { Disk.write(target, now: true) { Data("\(turn)".utf8) } }
            done.fulfill()
        }
        for _ in 0..<50 { Disk.sweep(folder) }
        wait(for: [done], timeout: 10)
        Disk.drain()
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "399")
        let left = try files.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".writing") }
        XCTAssertEqual(left, [])
    }
}
