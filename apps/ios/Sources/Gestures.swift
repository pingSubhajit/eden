import EdenCore
import SwiftUI
import UIKit

// UIKit's recognizers, for what SwiftUI's gestures can't say on the bar: a
// tap that gives way to a hold, and a hold that opens the page menu while
// the finger is still down rather than once it lifts. SwiftUI's own pair on
// one view fires the tap as well when a long press ends.

/// A tap, said once the finger lifts. Off, it lets the tap through to one
/// further out.
struct Tap: UIGestureRecognizerRepresentable {
    var enabled = true
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.isEnabled = enabled
        return tap
    }

    func updateUIGestureRecognizer(_ recognizer: UITapGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { action() }
    }
}

/// A finger held still for Tokens.Motion.hold, said as the hold counts, the
/// finger still down. Off, it lets the hold through to one further out.
struct Hold: UIGestureRecognizerRepresentable {
    var enabled = true
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = Tokens.Motion.hold
        hold.isEnabled = enabled
        return hold
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.state == .began { action() }
    }
}
