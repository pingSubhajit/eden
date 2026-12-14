import Foundation

// `<=` and `>=` between two Dates, written here rather than taken from
// Foundation.
//
// The macOS 27.2 SDK gives Date its own `<=` and `>=`, back-deployed: built
// against it, every `a <= b` on Dates becomes a check for macOS 27.2 and, when
// it passes, a call into Foundation's copy, weakly linked. Some builds of
// macOS 27.2 pass the check yet have no such copy, so the call jumped to
// address 0 and Eden crashed: building the menu bar, looking for tabs to put
// to sleep, and anywhere else two dates are compared.
//
// Declared in this module, these are the ones Swift picks for every `<=` and
// `>=` on Dates in the app, and both stand on `<`, which every macOS has. A
// build importing Foundation's again shows up as
// `dyld_info -fixups .build/debug/Eden | grep 'DateV2[lg]e'`.
extension Date {
    @inline(__always) static func <= (lhs: Date, rhs: Date) -> Bool { !(rhs < lhs) }
    @inline(__always) static func >= (lhs: Date, rhs: Date) -> Bool { !(lhs < rhs) }
}
