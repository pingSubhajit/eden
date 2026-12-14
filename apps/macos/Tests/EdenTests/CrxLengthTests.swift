import Foundation
import XCTest
@testable import Eden

/// A store package whose header claims a length past its end is refused
/// rather than crashing the parser: a plain one, and one of nine bytes near
/// 2^63, which trapped on `i + length`.
final class CrxLengthTests: XCTestCase {
    private func varint(_ value: Int) -> [UInt8] {
        var value = value, out: [UInt8] = []
        repeat {
            let byte = UInt8(value & 0x7f)
            value >>= 7
            out.append(value == 0 ? byte : byte | 0x80)
        } while value != 0
        return out
    }

    func testALengthPastTheEndIsRefused() {
        for length in [varint(4_000), [UInt8](repeating: 0xff, count: 8) + [0x7f]] {
            let header: [UInt8] = varint(10000 << 3 | 2) + length + [1, 2, 3]
            var size = UInt32(header.count).littleEndian
            var version = UInt32(3).littleEndian
            var package = Data("Cr24".utf8)
            package.append(Data(bytes: &version, count: 4))
            package.append(Data(bytes: &size, count: 4))
            package.append(Data(header))
            XCTAssertThrowsError(try Crx.verifiedZip(package, id: String(repeating: "a", count: 32)))
        }
    }
}
