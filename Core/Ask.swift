import Foundation

// Every reason that is given to Face ID or Touch ID, in one place.
//
// The Mac builds its question from the reason: "TouchSafe is trying to <reason>." So each reason is a short verb phrase
// in lowercase, and the Mac shows it as it is. An iPhone or iPad shows the reason alone, under the face or the finger,
// so there it begins with a capital letter. Nothing else in the app writes a reason.
enum Ask: String, CaseIterable, Sendable {
    case open, setUp, showPIN, showSSN, copySSN, shareSSNCard, shareSSN, sharePIN, setAccessPIN, turnOffPIN, startOver, changeKey, eraseCloud
    case showKey, copyKey, export, removeDevice, changeAccessPIN, deleteRest, turnOffCloud

    // Settings asks nothing when it opens and nothing for its pages: it only opens while the vault is open, also when the
    // Access PIN opened it. Exactly these steps of Settings ask Face ID or Touch ID once more, once each time, in their own
    // words, and never take the Access PIN in its place (decided on 2026-12-21): Show, Copy and Change Recovery Key,
    // Set (a first PIN), Change and Turn Off Access PIN, Export, Remove a device, Start Over in iCloud, Delete the iCloud Copy
    // (asked at the delete itself, its page asks nothing), Delete the Rest and Turn Off iCloud.
    static let settingsSteps: [Ask] = [.showKey,.copyKey,.changeKey,.setAccessPIN,.changeAccessPIN,.turnOffPIN,.export,.removeDevice,.startOver,.eraseCloud,.deleteRest,.turnOffCloud]

    // As it completes "TouchSafe is trying to ...".
    var phrase: String {
        switch self {
        case .open: return "open your vault"
        case .setUp: return "set up your vault"
        case .showPIN: return "show the PIN"
        case .showSSN: return "show your Social Security number"
        case .copySSN: return "copy your Social Security number"
        case .shareSSNCard: return "share your Social Security card"
        case .shareSSN: return "share your Social Security number"
        case .sharePIN: return "share the PIN"
        case .setAccessPIN: return "set your Access PIN"
        case .turnOffPIN: return "turn off your Access PIN"
        case .startOver: return "start over in iCloud"
        case .changeKey: return "change your Recovery Key"
        case .eraseCloud: return "delete the iCloud copy"
        case .showKey: return "show your Recovery Key"
        case .copyKey: return "copy your Recovery Key"
        case .export: return "export your vault"
        case .removeDevice: return "remove a device"
        case .changeAccessPIN: return "change your Access PIN"
        case .deleteRest: return "delete the rest of the iCloud copy"
        case .turnOffCloud: return "turn off iCloud"
        }
    }

    // What is handed to the system on that device.
    func text(on device: Device) -> String { device == .mac ? phrase : phrase.prefix(1).uppercased()+phrase.dropFirst() }
    var text: String { text(on:Device.now) }

    // The number or the PIN of a form.
    static func show(_ field: Field) -> Ask { field == .pin ? .showPIN : .showSSN }
}
