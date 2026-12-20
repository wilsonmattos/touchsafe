import Foundation

enum AppScene: Equatable, Sendable { case active, inactive, background }

// When to hide, when to lock and when to ask. No clocks and no screens here,
// so every rule can be tested.
struct LockPolicy: Equatable, Sendable {
    enum Step: Equatable, Sendable { case nothing, lock, unlock }
    static let idle: TimeInterval = 180
    private(set) var covered = true
    private var away = true         // a launch counts as coming back
    private var last: Date?         // the newest touch
    init() {}
    // Inactive only covers: the Face ID sheet itself makes the app inactive.
    // Only a real return from the background may ask for unlock by itself.
    mutating func moved(to scene: AppScene,isOpen: Bool,now: Date) -> Step {
        covered = scene != .active
        switch scene {
        case .inactive: return .nothing
        case .background:
            away = true
            return .lock
        case .active:
            let back = away
            away = false
            if isOpen { return check(now,isOpen:true) }
            return back ? .unlock : .nothing
        }
    }
    mutating func touched(_ now: Date) { last = now }
    // A clock that was set back by as much also locks. Guessing would keep cards open.
    func check(_ now: Date,isOpen: Bool) -> Step {
        guard isOpen, let last = last, abs(now.timeIntervalSince(last)) >= Self.idle else { return .nothing }
        return .lock
    }
}

// The word for the device in the hand. The app sets it once, before its first
// screen, and everything else only reads it.
enum Device: String, Sendable {
    case phone = "iPhone", pad = "iPad", mac = "Mac"
    nonisolated(unsafe) static var now = Device.phone
    static var name: String { now.rawValue }
    static var isPad: Bool { now == .pad }
    // What opens the device without a finger, and where it is set up.
    static var passcode: String { now == .mac ? "password" : "passcode" }
    static var settings: String { now == .mac ? "System Settings" : "Settings" }
}

// What the big button does when the app is closed.
enum LockStep: Equatable, Sendable {
    case start, unlock, again, passcode, settings
    var title: String {
        switch self {
        case .start: return "Get Started"
        case .unlock: return "Unlock"
        case .again: return "Try Again"
        case .passcode: return "Enter \(Device.passcode.capitalized)"
        case .settings: return "Open Settings"
        }
    }
    func symbol(_ unlockName: String) -> String {
        switch self {
        case .start, .unlock: return unlockName == "Touch ID" ? "touchid" : "faceid"
        case .again: return "arrow.clockwise"
        case .passcode: return "circle.grid.3x3.fill"
        case .settings: return "gear"
        }
    }
}

extension LockProblem {
    // What to tell the person. nil for a cancel: they know what they did.
    func words(_ unlockName: String) -> (title: String,text: String)? {
        switch self {
        case .canceled: return nil
        case .failed: return ("\(unlockName) did not recognize you","Try again.")
        case .lockedOut: return ("\(unlockName) needs your \(Device.passcode)","There were too many tries. Enter your \(Device.name) \(Device.passcode) once and \(unlockName) works again.")
        case .notEnrolled: return ("Set up \(unlockName) first","TouchSafe opens with \(unlockName). Set it up in \(Device.settings), under \(unlockName) & \(Device.passcode.capitalized). Then come back.")
        // Only Face ID has a switch for each app. Touch ID is there for all of them or for none.
        case .turnedOff where Device.now == .mac:
            return ("Touch ID is not available","Open the Mac, or use a keyboard with Touch ID. If it is set up in System Settings, restart this Mac.")
        case .turnedOff where unlockName == "Touch ID":
            return ("Touch ID is not available","Look in Settings, under Touch ID & Passcode. If it is set up there, restart this \(Device.name).")
        case .turnedOff: return ("\(unlockName) is off for TouchSafe","Turn it on in Settings, under Apps, TouchSafe.")
        case .noPasscode: return ("This \(Device.name) has no \(Device.passcode)","TouchSafe needs a \(Device.passcode) and \(unlockName) to protect your items.")
        case .unopenable: return ("This \(Device.name) cannot open your items","This can happen after moving to a new \(Device.name). Nothing was deleted. Try once more.")
        case .notNow: return ("Your items did not open","Nothing was changed. Try again. If it keeps happening, restart this \(Device.name).")
        case .faceUnread: return ("\(unlockName) could not be checked","Nothing was changed. Try again. If it keeps happening, restart this \(Device.name).")
        case .newFace: return ("\(unlockName) was changed on this \(Device.name)","Enter your Recovery Key once. Then \(unlockName) opens your items again.")
        case .newFaceWaits(let minutes):
            return ("\(unlockName) was changed on this \(Device.name)","To be sure that it was you, your items stay closed for \(minutes == 1 ? "1 more minute" : "\(minutes) more minutes"). Nothing was deleted.")
        }
    }
    // TouchSafe's page in Settings has a switch for Face ID and none for Touch ID.
    func step(_ unlockName: String) -> LockStep {
        switch self {
        case .canceled, .failed: return .unlock
        case .lockedOut: return .passcode
        case .turnedOff: return unlockName == "Touch ID" ? .again : .settings
        case .notEnrolled, .noPasscode, .unopenable, .notNow, .faceUnread, .newFace, .newFaceWaits: return .again
        }
    }
    // Gives up the cards on this device, so it is never the first button and always asks.
    // Never for .notNow: that is any read error we could not name, and the cards may be fine.
    var mayStartAgain: Bool { self == .unopenable || self == .newFace }
    // A face was added while the app was open. Face ID or Touch ID said yes, but the new face counts only from the next opening.
    static func newFaceDuringVisit(_ unlockName: String,_ nothing: String) -> String {
        "\(unlockName) was changed on this \(Device.name). \(nothing) Lock TouchSafe and open it again."
    }
    // What a page says when a step that asked Face ID or Touch ID went wrong
    func during(_ unlockName: String) -> String {
        self == .newFace ? Self.newFaceDuringVisit(unlockName,"Nothing was changed.") : words(unlockName)?.text ?? "Nothing was changed. Try again."
    }
}

extension Device {
    // What this device calls itself to the others, such as the name of a Mac. nil: only what kind of device it is.
    nonisolated(unsafe) static var label: String?
}
