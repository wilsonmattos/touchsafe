import Foundation

// What the screens know of iCloud. No screen touches iCloud or the Keychain itself. Everything slow is async and
// works away from the main thread. The same for iPhone, iPad and Mac, see Design/PHOTOS.md.

// What locks the files in iCloud. It is in the vault, so that a save can send without asking.
struct CloudSecret: Equatable, Sendable {
    var password: String
    var salt: Data
    var key: Data                   // made from the password once, because that takes a moment
}

// What iCloud holds, as far as this device can tell right now.
enum CloudFinding: Equatable, Sendable {
    case off                        // iCloud Drive is off, or nobody is signed in
    case looking                    // iCloud has not given its first full answer
    case downloading(Int)           // files that are still on their way
    case ready(Int)                 // one touch connects. 0: the password is here before the files
    case needsPassword(Int)         // files are here, and the password that counts is not
    case unproven                   // no file is here, and this iCloud had other passwords before: only the person knows the newest one
    case missing(Int)               // iCloud named files and never brought them, so nothing shows which password is the newest one.
                                    // The number of device files at the top, here or not
    case asksPassword(Int)          // both are here, but the enrolled faces changed, so somebody has to type it
    case nothing                    // a full answer, and it is empty
}

// Before and while connecting. Needs no open vault.
protocol CloudService: Sendable {
    var isThere: Bool { get }                       // false: this build has no iCloud, and no screen speaks of it
    // Until the reader stops listening. Sends what it knows first. `own` is CloudStatus.older?.own: this device is connected, and
    // only what uses an older password than its own counts.
    func search(_ own: Data?) -> AsyncStream<CloudFinding>
    // nil takes the password from iCloud Keychain. Changes nothing by itself, see VaultSession.connect.
    func join(password: String?,_ own: Data?) async throws -> CloudSecret
    // Looks once more. Connects with what has turned up, and only otherwise makes a new Recovery Key. nil: something turned up
    // that needs the person, and search() says what.
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)?
    // For somebody who lost the Recovery Key: every TouchSafe file in iCloud is moved into a folder of its own, byte for
    // byte, and a new Recovery Key is made. Nothing is erased. Changes nothing in the vault, see VaultSession.startedOver.
    // Then the new key is kept there, or undoStartOver puts everything back. `pass`: once it ended, nothing is begun.
    func startOver(while pass: StepPass) async throws -> CloudSecret
    func undoStartOver() async throws
    // A new Recovery Key for Change Recovery Key, see VaultSession.changeKey. Changes nothing by itself.
    func newKey() async throws -> CloudSecret
}

// Where a picture is that does not open here. None of these says missing or deleted.
enum PhotoPlace: Equatable, Sendable { case downloading, notYet, offline
    var words: String {
        switch self { case .downloading: return "Downloading"; case .notYet: return "Not on this \(Device.name) yet"; case .offline: return "Offline" }
    }
}

// Another device uses an older Recovery Key than this one. That one stays, so this device is the one that connects.
struct OlderPassword: Equatable, Sendable {
    var own: Data                           // of this device, for search() and join()
    var isHere = false                      // iCloud Keychain has the older one, so one touch is enough
}

struct CloudStatus: Equatable, Sendable {
    var on = false
    var otherAccount = false                // another Apple Account than the one that was chosen. Nothing is read or sent
    var unsent = false                      // a change made here has not reached iCloud yet
    var received: Date?                     // when changes of another device last arrived here
    var problem: String?                    // in plain words, for Settings
    var passwordSaved = true                // the person said that the Recovery Key is kept somewhere else
    var needsUpdate = false                 // a device uses a newer version of TouchSafe
    var away: [UUID:PhotoPlace] = [:]       // the pictures that are not on this device
    var onlyInOther: Int = 0                // pictures that are only in the iCloud of the other Apple Account
    var older: OlderPassword?               // two devices each made a Recovery Key, and the other one is older. Or, with
                                            // leftBehind, the files in iCloud use a newer one
    var leftBehind = false                  // another device started over in iCloud and set this device's Recovery Key aside.
                                            // Nothing is read, sent or erased there until this device connects with the new one
    var keyChanged = false                  // the Recovery Key was changed on another device, and the new one is not here. `older` asks for it
    var foreign = false                     // its own file is gone from iCloud, and the files there have a Recovery Key that it never had.
                                            // Another copy was begun, or this device was removed and the key changed. `older` asks for it
    var gone = false                        // off: the iCloud copy was deleted elsewhere, so iCloud was turned off here. The items stay
    var unfinished = false                  // off: Delete the iCloud Copy did not erase everything yet
    var removed = false                     // this device was removed on another one, and erases everything TouchSafe keeps here
}

// A name that the person gives a device: one line, without spaces at the ends, at most 40 characters.
enum DeviceLabel {
    static let longest = 40
    static let problem = "Give it a name of 1 to \(longest) characters."
    static func tidy(_ typed: String) -> String? {
        let one = typed.components(separatedBy:.newlines).joined(separator:" ").trimmingCharacters(in:.whitespaces)
        return one.isEmpty || one.count > longest ? nil : one
    }
}

// Before Delete the iCloud Copy: what still needs it. It may be erased only when nothing does.
struct EraseCheck: Equatable, Sendable {
    var devices: [KnownDevice] = []         // other devices that may still use it. Each turns iCloud off, or is removed in Settings
    var notHere = 0                         // pictures and files of this vault whose only copy may be in iCloud
    var problem: String?                    // iCloud cannot tell right now
    var mayErase: Bool { devices.isEmpty && notHere == 0 && problem == nil }
}
// What Delete the iCloud Copy erased, and what it could not.
struct Erased: Equatable, Sendable {
    var devices = 0, copies = 0, pictures = 0, folders = 0, others = 0     // folders: those that a Start Over set aside
    var left = 0                            // entries still in iCloud. Then the Recovery Key stays in iCloud Keychain too
    var stopped = false                     // a Not Put Back folder could not go, so nothing after it was erased, see CloudBox.eraseAll
    var keys = 0, keysLeft = 0              // Recovery Keys removed from iCloud Keychain, and those that could not be
    var files: Int { devices+copies+pictures+others }
    // Nothing is left in iCloud, and no Recovery Key in iCloud Keychain. Until then Settings offers Delete the Rest.
    var finished: Bool { left == 0 && keysLeft == 0 }
    // In plain words, for the page that shows it
    var words: String {
        func count(_ n: Int,_ one: String,_ many: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(one)" : "\(n) \(many)" }
        let parts = [count(devices,"device file","device files"),count(copies,"daily backup","daily backups"),count(pictures,"picture or file","pictures and files"),
                     count(folders,"Set Aside folder","Set Aside folders"),count(others,"other file","other files")].compactMap { $0 }
        var said = parts.isEmpty ? "There was nothing in iCloud to erase." : "Erased from iCloud: "+(parts.count == 1 ? parts[0] : parts.dropLast().joined(separator:", ")+" and "+parts.last!)+"."
        if keys > 0 { said += keys == 1 ? " The Recovery Key was removed from iCloud Keychain." : " \(keys) Recovery Keys were removed from iCloud Keychain." }
        return said
    }
}

struct KnownDevice: Identifiable, Equatable, Sendable {
    let id: UUID, name: String              // "iPhone", or "Another device"
    let isThis: Bool
    let lastSeen: Date?                     // to the day. nil: it has no file in iCloud right now
    var off = false                         // its last word in iCloud says that iCloud was turned off there
    // What Settings, Devices says under its name
    var seen: String {
        if off { return "iCloud is off there" }
        return lastSeen.map { "Last used \($0.formatted(date:.abbreviated,time:.omitted))" } ?? "Not in iCloud right now"
    }
    // Deleted pictures that it has not downloaded can be lost when somebody removes it too early.
    func wasUsedLately(_ now: Date) -> Bool { lastSeen.map { now.timeIntervalSince($0) < 30*86_400 } ?? false }
}

// One daily copy of this device. It has no pictures of its own.
struct DailyCopy: Identifiable, Equatable, Sendable {
    let id: String, day: Date
}
// What came back from a copy, the pictures that were deleted for good, and how many the person went on without.
struct Brought: Equatable, Sendable {
    var items: [Item], missing: [PhotoInfo] = [], without = 0
    func words(_ title: String) -> String {
        func some(_ n: Int,_ one: String,_ more: String) -> String? { n == 0 ? nil : n == 1 ? "1 picture or file that \(one)" : "\(n) pictures or files that \(more)" }
        let parts = [some(missing.count,"was deleted for good","were deleted for good"),some(without,"did not come","did not come")].compactMap { $0 }
        return "\(title) is back"+(parts.isEmpty ? "" : " without "+parts.joined(separator:" and "))
    }
}

// All of this works on an open vault. The defaults are a vault without iCloud, for demos and tests.
extension VaultSession {
    func connect(_ secret: CloudSecret) async throws -> [Item] { throw Problem("iCloud is not available here.") }
    func useThisAccount() async throws -> [Item] { throw Problem("iCloud is not available here.") }
    // After CloudService.startOver: connects with the new Recovery Key, and every picture that is here is sent again.
    func startedOver(_ secret: CloudSecret) async throws -> [Item] { throw Problem("iCloud is not available here.") }
    // Get My Items: what a typed key that was replaced opens comes into the list. Connects nothing.
    func oldItems(_ key: OldKey,without: Bool,while pass: StepPass) async throws -> OldItems { throw Problem("iCloud is not available here.") }
    // Change Recovery Key: the new one is kept, the old one stays until every file that it locks was sealed again.
    func changeKey(_ secret: CloudSecret) async throws { throw Problem("iCloud is not available here.") }
    func disconnect() async throws {}
    // One whole visit to iCloud: read, combine, seal again, fetch, send, erase. Never throws: what went wrong is in
    // cloud(). Returns the list as it is afterward. Call it after opening, after changes and when cloudHasNews() says so.
    func sync() async -> [Item] { await items() }
    func cloud() async -> CloudStatus { CloudStatus() }
    func cloudHasNews() async -> Bool { false }
    // Before dropping the session at a lock: what was changed is still sent, and nothing else begins.
    func finish() async {}
    func backupPassword() async -> String? { nil }
    func notePasswordSaved() async throws {}
    func isBackupPassword(_ password: String) async throws -> Bool { false }
    func devices() async -> [KnownDevice] { [] }
    func rename(_ name: String) async throws { throw Problem("iCloud is not available here.") }
    func remove(device: UUID) async throws {}
    func copies() async -> [DailyCopy] { [] }
    func items(in copy: DailyCopy) async throws -> [Item] { [] }
    func bring(_ item: UUID,from copy: DailyCopy,without: Set<UUID>) async throws -> Brought { throw Problem("This backup cannot be opened.") }
    func bring(_ item: UUID,from copy: DailyCopy) async throws -> Brought { try await bring(item,from:copy,without:[]) }
    // Delete the iCloud Copy, see "Deleting the iCloud copy" in Design/PHOTOS.md. The check looks at iCloud once more first.
    func eraseCheck() async -> EraseCheck { EraseCheck(problem:"iCloud is not available here.") }
    // Checks again, turns iCloud off here as Turn Off does, then erases everything in iCloud and, once nothing is left there, the
    // Recovery Keys in iCloud Keychain. Throws only before anything changed. The items here are never touched.
    func eraseCloud() async throws -> Erased { throw Problem("iCloud is not available here.") }
    // After an erase that did not finish, with iCloud off: the rest.
    func eraseRest() async throws -> Erased { throw Problem("iCloud is not available here.") }
}

extension CloudService {
    func startOver() async throws -> CloudSecret { try await startOver(while:StepPass()) }
    func undoStartOver() async throws {}
}

// A build or a test without iCloud
struct NoCloud: CloudService {
    var isThere: Bool { false }
    func search(_ own: Data?) -> AsyncStream<CloudFinding> { AsyncStream { $0.yield(.off); $0.finish() } }
    func join(password: String?,_ own: Data?) async throws -> CloudSecret { throw Problem("iCloud is not available here.") }
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)? { throw Problem("iCloud is not available here.") }
    func startOver(while pass: StepPass) async throws -> CloudSecret { throw Problem("iCloud is not available here.") }
    func newKey() async throws -> CloudSecret { throw Problem("iCloud is not available here.") }
}

extension VaultBody {
    // What a device calls itself, such as "iPad", or the name the person gave it. nil: it never said so.
    func deviceName(_ id: UUID) -> String? { labels[id]?.name ?? names[id] }
}
