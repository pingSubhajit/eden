import Foundation

// `<=` and `>=` between two Dates, written here rather than taken from
// Foundation, for the same reason as the app's own (see DateOrder.swift in
// apps/macos): built against the macOS 27.2 SDK, Foundation's are
// back-deployed and weakly linked, and some builds of macOS 27.2 pass the
// check for them yet have none, so a comparison jumped to address 0.
// Internal, so each module that compares dates picks its own copy, and both
// stand on `<`, which every system has.
extension Date {
    @inline(__always) static func <= (lhs: Date, rhs: Date) -> Bool { !(rhs < lhs) }
    @inline(__always) static func >= (lhs: Date, rhs: Date) -> Bool { !(lhs < rhs) }
}
