import CryptoKit
import Foundation
import LocalAuthentication

// The questions only the device can ask. Tests put their own answers here, so no
// Face ID or Touch ID prompt ever appears on somebody's screen.
struct DeviceCheck: Sendable {
    // Opens the vault file with the answer that was just given, without asking again.
    typealias Opener = @Sendable (URL) throws -> (bytes: Data?,envelope: DeviceFile,key: SymmetricKey)
    var name: @Sendable () -> String
    var person: @Sendable (_ reason: String) async throws -> Opener
    var passcode: @Sendable (_ reason: String) async throws -> Void

    #if TESTING
    // A test that forgets to bring its own answers gets none. The real questions are not even compiled.
    static let live = DeviceCheck(name:{ "Face ID" },person:{ _ in throw LockProblem.turnedOff },passcode:{ _ in throw LockProblem.turnedOff })
    #else
    static let live = DeviceCheck(name:{
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil)     // biometryType is empty before this
        return unlockName(ctx.biometryType)
    },person:{ reason in
        let ctx = LAContext()
        ctx.localizedFallbackTitle = ""         // the key does not open with a passcode, so do not offer it
        ctx.touchIDAuthenticationAllowableReuseDuration = 0
        try await ask(ctx,.deviceOwnerAuthenticationWithBiometrics,reason)
        return { file in
            defer { ctx.invalidate() }
            return try DeviceVault.open(file,context:ctx)
        }
    },passcode:{ reason in
        let ctx = LAContext()
        defer { ctx.invalidate() }
        try await ask(ctx,.deviceOwnerAuthentication,reason)
    })
    private static func ask(_ ctx: LAContext,_ policy: LAPolicy,_ reason: String) async throws {
        var problem: NSError?
        guard ctx.canEvaluatePolicy(policy,error:&problem) else { throw problem ?? Problem("This device cannot check who is using it.") }
        // Canceled by a lock (AppModel.untilLock): the question leaves the screen, and what waits for it goes on at once.
        nonisolated(unsafe) let open = ctx
        guard try await withTaskCancellationHandler(operation:{ try await ctx.evaluatePolicy(policy,localizedReason:reason) },onCancel:{ open.invalidate() }) else { throw LockProblem.failed }
        if Task.isCancelled { throw LockProblem.canceled }
    }
    #endif

    // Without an answer from the system, what most of these devices have.
    static func unlockName(_ kind: LABiometryType) -> String {
        switch kind {
        case .touchID: return "Touch ID"
        case .faceID: return "Face ID"
        default:
            #if os(iOS)
            var system = utsname()
            uname(&system)
            let model = withUnsafeBytes(of:system.machine) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) }
            return model.hasPrefix("iPad") ? "Touch ID" : "Face ID"
            #else
            return "Touch ID"
            #endif
        }
    }
}

// The person pressed Cancel. LocalAuthentication reports it directly or
// wrapped inside a CryptoTokenKit or CryptoKit error.
func isCancellation(_ error: Error) -> Bool {
    let e = error as NSError
    if e.domain == LAError.errorDomain, [LAError.Code.userCancel.rawValue,LAError.Code.appCancel.rawValue,LAError.Code.systemCancel.rawValue].contains(e.code) { return true }
    if e.domain == "CryptoTokenKit" && e.code == -4 { return true }
    return (e.userInfo[NSUnderlyingErrorKey] as? Error).map(isCancellation) ?? false
}

extension LockProblem {
    // What the system said, in our words. nil when it is about something else. The answer
    // can be wrapped inside an error of the key.
    init?(_ error: Error) {
        if let known = error as? LockProblem { self = known; return }
        if isCancellation(error) { self = .canceled; return }
        let e = error as NSError
        if e.domain == LAError.errorDomain, let code = LAError.Code(rawValue:e.code) {
            switch code {
            case .authenticationFailed: self = .failed; return
            case .biometryLockout: self = .lockedOut; return
            case .biometryNotEnrolled: self = .notEnrolled; return
            case .biometryNotAvailable: self = .turnedOff; return
            case .passcodeNotSet: self = .noPasscode; return
            // The system could not ask, for example because the app was just leaving.
            case .userFallback, .notInteractive, .invalidContext: self = .canceled; return
            default: break
            }
        }
        // The device was locked in that moment, so its keys were out of reach.
        if e.domain == NSOSStatusErrorDomain, e.code == Int(errSecInteractionNotAllowed) { self = .canceled; return }
        guard let inner = e.userInfo[NSUnderlyingErrorKey] as? Error else { return nil }
        self.init(inner)
    }
}

// The vault on this device, and the question that opens it.
final class DeviceVaultService: VaultService, @unchecked Sendable {
    static var usualFolder: URL { URL.applicationSupportDirectory.appendingPathComponent("TouchSafe",isDirectory:true) }
    let unlockName: String
    private let folder: VaultFolder, check: DeviceCheck, clock: @Sendable () -> Int
    private let note: NoteKeeper, cloud: CloudBox?, faces: FaceGuard?, pins: PinGuard?, share: ShareDevice?
    private let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.open",qos:.userInitiated)
    private let lock = NSLock()
    private weak var latest: VaultVisit?        // weak: dropping a visit has to drop its keys
    init(folder: VaultFolder = VaultFolder(url:DeviceVaultService.usualFolder),check: DeviceCheck = .live,
         clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) },note: NoteKeeper = .live,cloud: CloudBox? = nil,pins: PinGuard? = .live,
         share: ShareDevice? = nil) {
        self.folder = folder; self.check = check; self.clock = clock; self.note = note
        self.cloud = cloud; faces = cloud?.faces; self.pins = pins; self.share = share
        unlockName = check.name()
    }
    var exists: Bool { folder.has(folder.vault) }

    func open(_ reason: String) async throws -> any VaultSession {
        let opener: DeviceCheck.Opener
        do { opener = try await check.person(reason) } catch { throw LockProblem(error) ?? error }
        // The visit before this one must not write after the file has been read here.
        await lock.withLock({ latest })?.retire()
        let existed = exists, visit = try await away { try self.read(opener) }
        lock.withLock { latest = visit }
        // Right after the person was recognized, with the vault open but not handed out.
        guard let faces else { pins?.opened(); return visit }
        let syncs = await visit.backupPassword() != nil
        let verdict: FaceGuard.Verdict
        do { verdict = try await away { try faces.opened(existed:existed,syncs:syncs) } } catch { throw LockProblem(error) ?? .faceUnread }
        return try handOut(visit,verdict)
    }
    private func handOut(_ visit: VaultVisit,_ verdict: FaceGuard.Verdict) throws -> VaultVisit {
        switch verdict {
        case .known: pins?.opened(); return visit
        case .asksPassword: throw FaceChanged(gate:Gate(visit:visit,faces:faces,pins:pins))
        case .waits(let seconds): throw LockProblem.newFaceWaits(max(1,Int((seconds/60).rounded(.up))))
        }
    }
    private struct Gate: VaultGate {
        let visit: VaultVisit, faces: FaceGuard?, pins: PinGuard?
        func enter(_ password: String) async throws -> any VaultSession {
            guard let secret = await visit.backupPassword(), samePassword(password,secret) else { throw Problem(FaceGuard.wrong) }
            faces?.proved(secret)
            pins?.opened()
            return visit
        }
    }

    // The Access PIN. Every guess goes through the chip of this device, and is counted before it does.
    func pinState() async -> PinState {
        guard let pins else { return .off }
        return (try? await away { pins.state(self.header()) }) ?? .off
    }
    func open(pin: String) async throws -> any VaultSession {
        guard let pins else { throw PinProblem.off }
        let (header,key) = try await away {
            guard let header = self.header() else { throw PinProblem.off }
            return (header,try pins.open(pin,header:header))
        }
        await lock.withLock({ latest })?.retire()
        // The file is read again after the visit before was retired. It has to be the same vault.
        let visit: VaultVisit
        do {
            visit = try await away { try self.read { file in
                let raw = try readLimited(file), envelope = try DeviceFile.read(raw)
                guard envelope.header == header else { throw LockProblem.notNow }
                return (raw,envelope,key)
            } }
        } catch LockProblem.unopenable { throw LockProblem.notNow }        // never an offer to start again after a right PIN
        lock.withLock { latest = visit }
        // After the faces changed the PIN opens as the Recovery Key does, see FaceGuard.openedByPin. The hour without iCloud stays.
        guard let faces else { return visit }
        let syncs = await visit.backupPassword() != nil
        let verdict: FaceGuard.Verdict
        do { verdict = try await away { try faces.openedByPin(syncs:syncs) } } catch { throw LockProblem(error) ?? .faceUnread }
        return try handOut(visit,verdict)
    }
    func setPin(_ pin: String,for session: any VaultSession,asking reason: Ask,while pass: StepPass) async throws {
        guard let pins else { throw Problem("An Access PIN is not available here.") }
        if let problem = PinGuard.problem(pin) { throw Problem(problem) }
        guard let visit = session as? VaultVisit, lock.withLock({ latest === visit }) else { throw LockProblem.canceled }
        // An empty vault is written now: the PIN belongs to this vault, and an unwritten one would be made anew.
        try await visit.keepEmpty()
        // The face or finger once more, so that whoever finds the app open cannot give it a PIN of their own.
        let opener: DeviceCheck.Opener
        do { opener = try await check.person(reason.text) } catch { throw LockProblem(error) ?? error }
        // The question can stay open while the vault locks or its page closes. A yes to it then sets nothing.
        guard pass.holds else { throw LockProblem.canceled }
        try await stillKnown()          // with iCloud a right PIN trusts new faces, so a new face must not set one
        try await away {
            guard self.folder.has(self.folder.vault) else { throw LockProblem.notNow }
            let (_,envelope,key) = try opener(self.folder.vault)
            // In one step with the look whether it still may, so a lock comes before the PIN is written or after it.
            try pass.run {
                guard self.lock.withLock({ self.latest === visit }) else { throw LockProblem.canceled }
                try pins.set(pin,key:key,header:envelope.header)
            }
        }
    }
    // Face ID or Touch ID once more, every time: the question of a moment ago is not reused. Nothing is opened with it.
    func confirm(_ reason: String) async throws {
        do { _ = try await check.person(reason) } catch { throw LockProblem(error) ?? error }
        try await stillKnown()
    }
    // A face that was added during the visit passes the question of the system as well. It is trusted only from the
    // next opening, after the Recovery Key, the Access PIN or the hour, see FaceGuard.opened. Until then it shows,
    // copies and changes nothing that needs a question.
    func stillKnown() async throws {
        guard let faces else { return }
        let known: Bool
        do { known = try await away { try faces.stillKnown() } } catch { throw LockProblem(error) ?? .faceUnread }
        if !known { throw LockProblem.newFace }
    }
    func turnOffPin(while pass: StepPass) async throws {
        guard let pins else { return }
        try await away { try pass.run { try pins.turnOff() } }
    }
    // Of the vault file on the disk, read without a key. nil: there is none, or it cannot be read now.
    private func header() -> Data? { (try? readLimited(folder.vault)).flatMap { try? DeviceFile.read($0).header } }
    func clearLockout() async throws {
        do { try await check.passcode("Make \(unlockName) work again") } catch { throw LockProblem(error) ?? error }
    }
    func setAside() async throws {
        await lock.withLock({ latest })?.retire()
        try await away {
            guard self.exists else { return }
            try self.folder.locked { try self.folder.setAside(self.clock()) }
        }
    }

    // The folder leaves its place in one step, so an end in the middle leaves the whole vault or none. What is left of it is
    // erased at the next start, see VaultFolder.prepare. The face record stays: without it any face that was added since
    // could take the Recovery Key from iCloud Keychain untyped and open everything again.
    func eraseHere() async throws {
        await lock.withLock({ latest })?.retire()
        try await away {
            try self.pins?.turnOff()
            try self.note.remove()
            try self.share?.forget()          // the sharing keys go with the vault, see ShareDevice.forget
            try self.folder.erasingAll(self.clock())
        }
    }

    private func read(_ opener: DeviceCheck.Opener) throws -> VaultVisit {
        try folder.prepare()
        let existed = exists
        do {
            let (bytes,envelope,key) = try opener(folder.vault)
            let visit = try VaultVisit(folder:folder,envelope:envelope,key:key,disk:bytes,clock:clock,note:note,cloud:cloud)
            // A new vault never takes the sharing keys that a vault before it left in the Keychain, see ShareDevice.forget.
            if !existed { try share?.forget() }
            return visit
        } catch {
            if let problem = LockProblem(error) { throw problem }
            if error is DeviceVault.Newer {
                throw Problem(Format.update)
            }
            guard existed else { throw error }
            // A file that cannot be read right now is not a file of another device.
            // Offering to start again would put good items out of reach.
            do { _ = try readLimited(folder.vault) } catch let trouble where !(trouble is Problem) {
                throw Problem("The vault could not be read just now. Nothing was changed. Try again.")
            }
            throw Self.provesForeign(error) ? LockProblem.unopenable : .notNow
        }
    }
    // The file or its key is damaged, or belongs to another device. Everything else
    // may be a moment's trouble with the key, and is never called hopeless.
    // Which of these a real iPhone gives is not known, so both offer the same ways out.
    private static func provesForeign(_ error: Error) -> Bool {
        if error is Problem || error is DecodingError { return true }
        if let crypto = error as? CryptoKitError {
            if case .underlyingCoreCryptoError = crypto { return false } else { return true }
        }
        let e = error as NSError
        switch e.domain {
        case "CryptoTokenKit": return [-3,-6,-8,-10].contains(e.code)       // damaged, not found, bad parameter, key invalidated
        case NSOSStatusErrorDomain: return [errSecParam,errSecItemNotFound,errSecDecode].contains(OSStatus(truncatingIfNeeded:e.code))
        default: return (e.userInfo[NSUnderlyingErrorKey] as? Error).map(provesForeign) ?? false
        }
    }
    private func away<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { next in queue.async { next.resume(with:Result(catching:work)) } }
    }
}
