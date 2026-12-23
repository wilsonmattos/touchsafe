import Foundation

enum Kind: String, Codable, CaseIterable, Sendable { case card, license, passport, insurance, membership, note, bank, vehicle, socialSecurity, otherID }

// One text field of an item. The raw value is what is saved, so it never changes.
enum Field: String, Codable, CaseIterable, Sendable {
    case name, number, expires, code, code2, phone, notes
    case state, licenseClass, issued, born, address
    case country, authority
    case insurer, group, plan, rxBIN, rxPCN
    case organization, text
    case pin, billing                           // billing: the address of a card's bill
    case accountType, routing, wireRouting, swift, iban
    case plate, vin, year
    case ssn                                    // the Social Security number
}

enum Side: String, Codable, CaseIterable, Sendable { case front, back, other }

// What a screen may know about a photo. Its key is never in here.
struct PhotoInfo: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var side: Side
    let width: Int, height: Int
    var file: FileInfo? = nil       // a file kept as it came, besides the pictures, see Core/Files.swift
    var newer = false               // of a kind that only a newer TouchSafe can show. It is kept, and nothing here opens it
}

struct Item: Identifiable, Equatable, Hashable, Sendable {
    var id = UUID()
    var kind: Kind
    var title = ""
    var fields: [Field: String] = [:]       // an empty field is left out
    var photos: [PhotoInfo] = []
    var shown: Shown? = nil                 // how the vault showed it. Pass it on as it came, also after an edit
    var question: Question? = nil           // two devices changed it apart, see Choosing.swift. Only an item in the list has one
    // Of a kind that only a newer TouchSafe knows. It has its title and nothing else, is shown as a plain row and is never
    // opened, changed or deleted for good here. The vault keeps all of it and passes it on, see Design/FORMAT.md.
    var newer = false
}

// A picture that is ready to be sealed: drawn again, so it holds no place, camera or date.
struct CleanPicture: Equatable, Sendable { let jpeg: Data, width: Int, height: Int }
struct NewPhoto: Equatable, Sendable {
    var picture: CleanPicture, side: Side
    var file: FileInfo? = nil       // a file: `picture` holds its bytes as they came, see NewPhoto.file in Core/Files.swift
}

enum LockProblem: Error, Equatable, Sendable {
    case canceled, failed, lockedOut, notEnrolled, turnedOff, noPasscode, unopenable, notNow
    case faceUnread             // what is remembered about the faces could not be read. The vault is fine
    case newFace                // the enrolled faces changed: the Recovery Key comes first
    case newFaceWaits(Int)      // the same without iCloud, so there is no password. Minutes left
}

// Thrown by open when the enrolled faces changed. The vault stays behind the gate, and dropping that drops the key.
struct FaceChanged: Error { let gate: any VaultGate }
protocol VaultGate: Sendable {
    // The Recovery Key of this very vault. A wrong one changes nothing and can be repeated.
    func enter(_ password: String) async throws -> any VaultSession
}

protocol VaultService: Sendable {
    var exists: Bool { get }                // never asks, never waits
    var unlockName: String { get }          // "Face ID" or "Touch ID"
    func open(_ reason: String) async throws -> any VaultSession    // asks once; makes an empty vault when there is none
    func clearLockout() async throws
    func setAside() async throws            // the vault and its photos are renamed, never deleted
    // This device was removed on another one: the vault, its photos and files, earlier vaults that were set aside, the Access PIN
    // and the note of this device's name go. The Recovery Key in iCloud Keychain and the record of the trusted faces stay.
    func eraseHere() async throws
    // The Access PIN, see AccessPin.swift. Each has a default for a vault without one.
    func pinState() async -> PinState       // never asks
    func open(pin: String) async throws -> any VaultSession     // throws PinProblem, LockProblem or FaceChanged
    // Asks Face ID or Touch ID once more, with `reason`: setAccessPIN for a first PIN, changeAccessPIN for a new one.
    // `pass`: once it ended, also after the yes, nothing is written.
    func setPin(_ pin: String,for session: any VaultSession,asking reason: Ask,while pass: StepPass) async throws
    func turnOffPin(while pass: StepPass) async throws
    // Face ID or Touch ID once more, while the vault is open, before a PIN or a Social Security number is shown. Opens nothing.
    func confirm(_ reason: String) async throws
    // Without a question: throws LockProblem.newFace when a face or finger was added since the vault opened. Opens nothing.
    func stillKnown() async throws
}
extension VaultService {
    func eraseHere() async throws { throw Problem("Nothing can be erased here.") }
    func pinState() async -> PinState { .off }
    func open(pin: String) async throws -> any VaultSession { throw PinProblem.off }
    func setPin(_ pin: String,for session: any VaultSession,asking reason: Ask,while pass: StepPass) async throws { throw Problem("An Access PIN is not available here.") }
    func setPin(_ pin: String,for session: any VaultSession) async throws { try await setPin(pin,for:session,asking:.setAccessPIN,while:StepPass()) }
    func turnOffPin(while pass: StepPass) async throws {}
    func turnOffPin() async throws { try await turnOffPin(while:StepPass()) }
    func confirm(_ reason: String) async throws { throw Problem("\(unlockName) cannot be asked here.") }
    func stillKnown() async throws { throw LockProblem.faceUnread }          // nothing to look at is no answer
}

// One unlocked visit. Dropping the last reference drops the keys. Every change returns the new list.
protocol VaultSession: Sendable {
    func items() async -> [Item]
    // A new item, or a new version of one. `item.photos` are the saved ones that stay, `adding` the new ones.
    func save(_ item: Item, adding: [NewPhoto]) async throws -> [Item]
    func photo(_ id: UUID) async throws -> Data                     // the JPEG, in memory only
    func trash() async -> Trash
    func change(_ change: TrashChange) async throws -> [Item]       // delete, put back, delete for good
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item]
    // One encrypted file with everything that is in the list, and what is new from such a file. See ExportFile.swift.
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported
    // Sharing with a person: one item as it leaves, People, and a share that came added as a new item, once. See
    // Core/ShareVault.swift for the defaults and the steps made of these.
    func shareItem(_ id: UUID,pictures: Bool,files: Bool) async throws -> ShareItem
    func people() async -> SharingBook
    func sharing<T: Sendable>(_ work: @escaping @Sendable (_ book: SharingBook,_ device: UUID,_ now: Int) throws -> (T,SharingBook)) async throws -> T
    func take(_ received: ReceivedShare,as id: UUID,adding: [NewPhoto]) async throws -> [Item]
    // iCloud, see CloudTypes.swift. Each has a default for a vault without it.
    func connect(_ secret: CloudSecret) async throws -> [Item]
    func useThisAccount() async throws -> [Item]                    // after a change of the Apple Account
    func startedOver(_ secret: CloudSecret) async throws -> [Item]  // after a Start Over
    func oldItems(_ key: OldKey,without: Bool,while pass: StepPass) async throws -> OldItems      // Get My Items, see OldItems.swift
    func changeKey(_ secret: CloudSecret) async throws               // Change Recovery Key
    func disconnect() async throws
    func sync() async -> [Item]
    func cloud() async -> CloudStatus
    func cloudHasNews() async -> Bool
    func finish() async
    func backupPassword() async -> String?
    func notePasswordSaved() async throws
    func isBackupPassword(_ password: String) async throws -> Bool
    func devices() async -> [KnownDevice]
    func rename(_ name: String) async throws                        // this device, see DeviceLabel
    func remove(device: UUID) async throws
    func copies() async -> [DailyCopy]
    func items(in copy: DailyCopy) async throws -> [Item]
    func bring(_ item: UUID,from copy: DailyCopy,without: Set<UUID>) async throws -> Brought      // PicturesAway asks, see CloudRound.swift
    func eraseCheck() async -> EraseCheck                           // Delete the iCloud Copy
    func eraseCloud() async throws -> Erased
    func eraseRest() async throws -> Erased
}

protocol PictureCleaner: Sendable {
    // Any picture data iOS or macOS can read. Upright, longest side 3000 pixels at most, JPEG without metadata.
    func clean(_ data: Data) async throws -> CleanPicture
    // The same without the table around a card and without a shadow on it. nil: there is nothing to do, or it is not certain.
    func tidied(_ data: Data) async throws -> CleanPicture?
}
extension PictureCleaner { func tidied(_ data: Data) async throws -> CleanPicture? { nil } }

struct Services: Sendable {
    var vault: any VaultService
    var pictures: any PictureCleaner
    var text: any TextReader = VisionTextReader()
    var cloud: any CloudService = NoCloud()
    var share: ShareDevice? = nil                   // this device's sharing keys (ShareDevice.live); nil: sharing is not offered
}
