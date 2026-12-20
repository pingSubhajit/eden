import XCTest
@testable import Eden

final class TroubleTests: XCTestCase {
    func testRefusedLocalServerAndRemoteSiteGetDifferentAdvice() throws {
        let refused = "The site refused the connection."
        let local = TroubleWords(refused, at: URL(string: "http://localhost:2409/callback?code=hidden"))
        XCTAssertEqual(local.site, "localhost:2409")
        XCTAssertTrue(local.after.contains("running"))
        let remote = TroubleWords(refused, at: URL(string: "https://user@example.com:8443/private?q=hidden#part"))
        XCTAssertEqual(remote.site, "example.com:8443")
        XCTAssertTrue(remote.after.contains("refused"))
        XCTAssertEqual(local.lead, remote.lead)
        XCTAssertEqual(local.tail, remote.tail)
        XCTAssertNil(FailureSite(URL(string: "eden://settings")))
        XCTAssertNil(FailureSite(URL(fileURLWithPath: "/tmp/private")))
        XCTAssertNil(FailureSite(nil))
    }

    func testLocalNamesAndAddresses() throws {
        for host in ["localhost", "app.localhost", "router.lan", "printer.local.", "nas.home.arpa",
                     "127.0.0.2", "192.168.1.20", "10.1.0.2", "172.16.0.1", "[::1]", "[fd00::2]"] {
            let site = try XCTUnwrap(FailureSite(URL(string: "http://\(host):8000")))
            XCTAssertTrue(site.local, host)
        }
        XCTAssertEqual(FailureSite(URL(string: "http://[::1]:8080/"))?.text, "[::1]:8080")
        for host in ["localhost.example.com", "127.0.0.1.example.com", "172.32.1.1", "10.io", "[2001:db8::1]"] {
            let site = try XCTUnwrap(FailureSite(URL(string: "https://\(host)")))
            XCTAssertFalse(site.local, host)
        }
    }

    func testDNSRetryAndFinalFailureKeepDifferentHints() {
        let address = URL(string: "https://example.com/path")
        let trying = TroubleWords(DNSRetryPolicy.trying, at: address)
        let stopped = TroubleWords(DNSRetryPolicy.gaveUp, at: address)
        XCTAssertEqual(trying.site, "example.com")
        XCTAssertEqual(stopped.site, trying.site)
        XCTAssertTrue(trying.after.contains("trying again"))
        XCTAssertTrue(stopped.after.contains("typos"))
    }

    func testFormAndOtherFailuresKeepTheirOwnHelp() {
        let form = TroubleWords("The form didn't go.", at: nil)
        XCTAssertTrue(form.form)
        XCTAssertTrue(form.before.contains("form"))
        let other = TroubleWords("Failed.\nCheck this file.", at: nil)
        XCTAssertFalse(other.form)
        XCTAssertEqual(other.tail, "Failed.")
        XCTAssertEqual(other.before, "Check this file.")
        for message in ["The site took too long to answer.", "No connection.", "The connection isn't secure.",
                        "This page kept crashing.", "This page kept running out of memory.", CaptivePortal.message] {
            let words = TroubleWords(message, at: nil)
            XCTAssertEqual(words.lead + " " + words.tail, message)
            XCTAssertFalse(words.before.isEmpty)
        }
    }
}
