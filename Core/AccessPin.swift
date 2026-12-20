import CryptoKit
import Foundation

// The Access PIN: a second way to the same vault key, for when Face ID or Touch ID does not recognize the person
// or cannot be used right now. The vault key is sealed to a second private key in this device's Secure Enclave,
// which works only with the PIN. So every guess has to go through this device's chip: a copied vault file or a
// copy of the Keychain cannot be tried anywhere else. The app counts the tries before the chip sees them.
// Nothing about the PIN, not even its length, is kept anywhere. It never goes to iCloud or into an export.

enum PinState: Equatable, Sendable {
    case off                        // none, or one that belongs to a vault that is gone
    case ready(wrong: Int)          // wrong tries since the last opening
    case waits(TimeInterval)        // seconds until the next try
    case spent                      // 10 wrong tries: only Face ID or Touch ID opens the vault until then; the Recovery Key opens it and resets the count only on the changed-face path
    var isOn: Bool { self != .off }
}

// Why the PIN did not open the vault. A wrong PIN has been counted already.
enum PinProblem: Error, Equatable, Sendable {
    case wrong(Int)                 // wrong tries so far
    case waits(TimeInterval)
    case spent, off
}

// What the Keychain holds: the handle of the chip's key, and the vault key sealed to it. The handle is useless
// to every other chip. `vault` names the vault it belongs to, so a PIN of a vault that was set aside is known as such.
struct PinSeal: Codable, Equatable, Sendable {
    var version = 1
    let chip: Data                  // the handle of the key in the Secure Enclave
    let peer: Data                  // the public half of a key that was used once and forgotten
    let box: Data                   // the vault key, sealed with what the chip and that key agree on
    let vault: Data                 // SHA-256 of the vault's header
    static let name = Data("TouchSafe/pin/1".utf8)
    static func vault(_ header: Data) -> Data { Data(SHA256.hash(data:header)) }

    static func make(_ key: SymmetricKey,chip: Data,to half: P256.KeyAgreement.PublicKey,header: Data) throws -> PinSeal {
        let once = P256.KeyAgreement.PrivateKey(), peer = once.publicKey.x963Representation, vault = vault(header)
        let wrap = try once.sharedSecretFromKeyAgreement(with:half).hkdfDerivedSymmetricKey(using:SHA256.self,salt:peer,sharedInfo:name,outputByteCount:32)
        var clear = key.withUnsafeBytes { Data($0) }
        defer { clear.resetBytes(in:0..<clear.count) }
        guard let box = try AES.GCM.seal(clear,using:wrap,authenticating:name+vault).combined else { throw Problem("The Access PIN could not be set. Nothing was changed.") }
        return PinSeal(chip:chip,peer:peer,box:box,vault:vault)
    }
    func open(_ shared: SharedSecret) throws -> SymmetricKey {
        let wrap = shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:peer,sharedInfo:Self.name,outputByteCount:32)
        var clear = try AES.GCM.open(AES.GCM.SealedBox(combined:box),using:wrap,authenticating:Self.name+vault)
        defer { clear.resetBytes(in:0..<clear.count) }
        guard clear.count == 32 else { throw Problem("This is no Access PIN of TouchSafe.") }
        return SymmetricKey(data:clear)
    }
    var peerKey: P256.KeyAgreement.PublicKey { get throws { try P256.KeyAgreement.PublicKey(x963Representation:peer) } }
}

// The wrong tries. `at`: when the last one was counted, on a clock that starts again with the device.
struct PinTries: Codable, Equatable, Sendable {
    var wrong = 0
    var at: TimeInterval? = nil
    // What cannot be read counts as all tries used. After 10 wrong PINs only Face ID or Touch ID opens; the Recovery Key opens, and starts the count again, only on the changed-face path.
    static func read(_ saved: Data) -> PinTries { (try? JSONDecoder().decode(PinTries.self,from:saved)) ?? PinTries(wrong:PinGuard.limit) }
}

// The chip. Tests and the simulator bring a stand-in, so nothing here asks anybody or touches the Secure Enclave.
struct PinChip: Sendable {
    // A new key that works only with this PIN. Its handle and its public half.
    var make: @Sendable (_ pin: String) throws -> (chip: Data,half: P256.KeyAgreement.PublicKey)
    // What the key and `peer` agree on. Only with the right PIN.
    var agree: @Sendable (_ chip: Data,_ pin: String,_ peer: P256.KeyAgreement.PublicKey) throws -> SharedSecret
}

// Where the seal and the tries are kept: this device's own Keychain, not iCloud and not a backup of the vault.
// It outlives deleting the app, as far as is known, so a reinstall does not give new tries.
struct PinStore: Sendable {
    var load: @Sendable () throws -> PinSeal?
    var save: @Sendable (PinSeal) throws -> Void
    var erase: @Sendable () throws -> Void
    var tries: @Sendable () throws -> PinTries
    var keep: @Sendable (PinTries) throws -> Void
    // Seconds, also while the device sleeps. Starts again with it, and no setting moves it.
    var clock: @Sendable () -> TimeInterval = { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))/1e9 }
}

// The rules. One lock, so two tries never pass the count together.
final class PinGuard: @unchecked Sendable {
    static let least = 6, most = 32, limit = 10, firstWait = 5
    // After so many wrong tries, so long a wait, as on an iPhone.
    static func wait(after wrong: Int) -> TimeInterval {
        switch wrong { case ..<firstWait: return 0; case 5: return 60; case 6: return 300; case 7: return 900; default: return 3600 }
    }
    private let chip: PinChip, store: PinStore, lock = NSLock()
    init(chip: PinChip,store: PinStore) { self.chip = chip; self.store = store }

    // Digits only, at least 6. A row such as 123456 or 000000 is the first thing anybody tries.
    static func digits(_ pin: String) -> Bool { pin.count >= least && pin.count <= most && pin.allSatisfy { $0.isASCII && $0.isNumber } }
    static func problem(_ pin: String) -> String? {
        guard digits(pin) else { return "An Access PIN has \(least) to \(most) digits." }
        let digits = pin.compactMap(\.wholeNumberValue), steps = Set(zip(digits,digits.dropFirst()).map { ($1-$0+10)%10 })
        if steps.count == 1, [0,1,9].contains(steps.first) { return "This Access PIN is too easy to guess. Choose another one." }
        return nil
    }

    // `header`: of the vault file on the disk. nil: there is none, or it cannot be read now.
    func state(_ header: Data?) -> PinState {
        lock.withLock {
            guard let header, let seal = try? store.load() else { return .off }
            // The PIN of a vault that was set aside or deleted opens nothing anymore.
            guard seal.vault == PinSeal.vault(header) else { try? store.erase(); return .off }
            guard var tries = try? store.tries() else { return .spent }
            if tries.wrong >= Self.limit { return .spent }
            if let left = left(&tries) { return .waits(left) }
            return .ready(wrong:tries.wrong)
        }
    }
    // Counts the try first: an app that ends in the middle has used it.
    func open(_ pin: String,header: Data) throws -> SymmetricKey {
        try lock.withLock {
            guard let seal = try store.load(), seal.vault == PinSeal.vault(header) else { throw PinProblem.off }
            var tries = try store.tries()
            if tries.wrong >= Self.limit { throw PinProblem.spent }
            if let left = left(&tries) { throw PinProblem.waits(left) }
            // Not a PIN at all: the chip never sees it, so it is no try.
            guard Self.digits(pin) else { throw PinProblem.wrong(tries.wrong) }
            tries = PinTries(wrong:tries.wrong+1,at:store.clock())
            try store.keep(tries)
            let key: SymmetricKey
            // Whatever the chip says no with is a wrong PIN. Nothing else may give a try back.
            do { key = try seal.open(chip.agree(seal.chip,pin,seal.peerKey)) } catch {
                if tries.wrong >= Self.limit { throw PinProblem.spent }
                if Self.wait(after:tries.wrong) > 0 { throw PinProblem.waits(Self.wait(after:tries.wrong)) }
                throw PinProblem.wrong(tries.wrong)
            }
            try? store.keep(PinTries())      // if this is not written, the count stays: the safe side
            return key
        }
    }
    // A new PIN for the vault with this key and header. Replaces the one before, and its key in the chip with it.
    func set(_ pin: String,key: SymmetricKey,header: Data) throws {
        if let problem = Self.problem(pin) { throw Problem(problem) }
        try lock.withLock {
            let made = try chip.make(pin)
            try store.save(PinSeal.make(key,chip:made.chip,to:made.half,header:header))
            try store.keep(PinTries())
        }
    }
    func turnOff() throws { try lock.withLock { try store.erase() } }
    // The vault was opened by any way. Only then the wrong tries start again from nothing.
    func opened() {
        lock.withLock { if let tries = try? store.tries(), tries.wrong > 0 { try? store.keep(PinTries()) } }
    }

    // Seconds until the next try, nil when it may be now. A clock behind the last try means a restart: the wait begins again.
    private func left(_ tries: inout PinTries) -> TimeInterval? {
        let wait = Self.wait(after:tries.wrong), now = store.clock()
        guard wait > 0 else { return nil }
        guard let at = tries.at, at <= now else {
            tries.at = now
            try? store.keep(tries)
            return wait
        }
        let left = at+wait-now
        return left > 0 ? left : nil
    }
}

extension PinProblem {
    // What to tell the person.
    func words(_ unlockName: String) -> String {
        switch self {
        case .wrong(let n):
            let left = PinGuard.firstWait-n
            return left > 0 && left <= 2 ? "That is not your Access PIN. After \(left == 1 ? "one more wrong try" : "two more wrong tries") you have to wait." : "That is not your Access PIN. Try again."
        case .waits(let seconds): return PinState.waits(seconds).words(unlockName) ?? ""
        case .spent: return PinState.spent.words(unlockName) ?? ""
        case .off: return "The Access PIN is turned off. Open with \(unlockName)."
        }
    }
}
extension PinState {
    // Said on the door before anybody types. nil: nothing to say.
    func words(_ unlockName: String) -> String? {
        switch self {
        case .off, .ready: return nil
        case .waits(let seconds):
            let minutes = max(1,Int((seconds/60).rounded(.up)))
            return "Too many wrong tries. Try again in \(minutes == 1 ? "1 minute" : "\(minutes) minutes")."
        case .spent: return "After \(PinGuard.limit) wrong tries the Access PIN is turned off. Open TouchSafe with \(unlockName) once, and it works again."
        }
    }
}
