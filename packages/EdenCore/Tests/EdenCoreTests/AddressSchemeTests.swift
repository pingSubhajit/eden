import XCTest
@testable import EdenCore

/// Which scheme a typed address gets: plain http for a server at home or on
/// this Mac, which almost never has a certificate, and https for a website
/// whatever its name looks like.
final class AddressSchemeTests: XCTestCase {
    private func assertScheme(_ typed: String, _ wanted: String?, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Address.url(from: typed)?.absoluteString, wanted, typed, file: file, line: line)
    }

    func testAServerOnThisMacOrTheLocalNetworkGetsHTTP() {
        assertScheme("localhost:3000", "http://localhost:3000")
        assertScheme("printer.local", "http://printer.local")
        assertScheme("127.0.0.1:8080", "http://127.0.0.1:8080")
        assertScheme("0.0.0.0:8080", "http://0.0.0.0:8080")
        assertScheme("10.0.0.1", "http://10.0.0.1")
        assertScheme("10.255.255.254:9000", "http://10.255.255.254:9000")
        assertScheme("192.168.1.1", "http://192.168.1.1")
        assertScheme("172.16.0.1", "http://172.16.0.1")
        assertScheme("172.31.255.254", "http://172.31.255.254")
    }

    func testTheNamesAHomeRouterHandsOutGetHTTP() {
        assertScheme("umbrel.lan", "http://umbrel.lan")
        assertScheme("nas.home:5000", "http://nas.home:5000")
        assertScheme("router.home.arpa", "http://router.home.arpa")
        assertScheme("pi.localdomain", "http://pi.localdomain")
        assertScheme("wiki.internal/x", "http://wiki.internal/x")
        assertScheme("NAS.Lan", "http://NAS.Lan")
    }

    // In any case a name is the same name, and what was typed goes as it was.
    func testCaseIsKeptAsTyped() {
        assertScheme("LOCALHOST:3000/Status?item=ABC#Top", "http://LOCALHOST:3000/Status?item=ABC#Top")
        assertScheme("Dev.LocalHost:3000/Dashboard", "http://Dev.LocalHost:3000/Dashboard")
        assertScheme("Printer.LOCAL:8080/Status", "http://Printer.LOCAL:8080/Status")
        assertScheme("Example.COM/Status", "https://Example.COM/Status")
    }

    func testAWebsiteGetsHTTPS() {
        assertScheme("example.com", "https://example.com")
        assertScheme("lan.example.com", "https://lan.example.com")
        assertScheme("homework.com", "https://homework.com")
        assertScheme("local.dev", "https://local.dev")
        // Just outside 172.16.0.0/12.
        assertScheme("172.15.0.1", "https://172.15.0.1")
        assertScheme("172.32.0.1", "https://172.32.0.1")
    }

    // 10.io, 10.ai and 10.org are registered domains, and a name whose first
    // labels read as a private address is still a name.
    func testANameThatStartsLikeAPrivateAddressIsStillAName() {
        assertScheme("10.io", "https://10.io")
        assertScheme("10.org/about", "https://10.org/about")
        assertScheme("10.0.0.1.example.com", "https://10.0.0.1.example.com")
        assertScheme("192.168.1.1.example.com", "https://192.168.1.1.example.com")
    }

    func testWordsAreNotAPlace() {
        assertScheme("hello world", nil)
        assertScheme("todo", nil)
    }
}
