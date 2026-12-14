import CryptoKit
import Foundation

// This device's id in iCloud (`sync.device`), kept with the settings. A Mac
// set up from another with Migration Assistant, or an iPhone restored from
// another's backup, brings that device's settings along, id and all: the
// two then write the same open tabs item and take each other's tabs for
// their own. So beside the id is kept what the hardware it was made on says
// (Mac: its hardware UUID; iPhone: the id iOS gives Eden on that device),
// never as it is but salted and hashed; on hardware that says otherwise, a
// new id is made. What the device holds stays; the other device's items in
// iCloud are left alone, theirs to keep.

public enum DeviceID {
    /// The id, in the settings.
    public static let key = "sync.device"
    /// The hash of the hardware the id was made on, beside it.
    public static let hardwareKey = "sync.device.hardware"

    /// This device's id: the one kept, or a new one when none is kept or the
    /// one kept was made on other hardware. `hardware`: what this device's
    /// hardware says, nil when it says nothing yet (an iPhone not unlocked
    /// since it started): the id kept is then kept, as it is with no hash
    /// beside it, which an Eden from before left, and is taken as this
    /// device's own.
    public static func current(in defaults: UserDefaults, hardware: String?) -> String {
        let mark = hardware.map(hash)
        let keptMark = defaults.string(forKey: hardwareKey)
        if let kept = defaults.string(forKey: key), !kept.isEmpty,
           keptMark == nil || mark == nil || keptMark == mark {
            if keptMark == nil, let mark { defaults.set(mark, forKey: hardwareKey) }
            return kept
        }
        let made = UUID().uuidString
        defaults.set(made, forKey: key)
        if let mark { defaults.set(mark, forKey: hardwareKey) } else { defaults.removeObject(forKey: hardwareKey) }
        return made
    }

    /// What is kept of the hardware's word: salted, hashed and cut short, so
    /// the settings never hold it, and it means nothing anywhere else.
    static func hash(_ hardware: String) -> String {
        SHA256.hash(data: Data(("eden.sync.device:" + hardware).utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
