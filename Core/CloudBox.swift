import CryptoKit
import Foundation

// A Start Over that did not finish and could not go back whole. `renamed`: what is left is in a folder that stops no device.
struct HalfAside: LocalizedError {
    let renamed: Bool
    var errorDescription: String? { renamed ? CloudWords.notBack : CloudWords.halfAside }
}

// The app's folder in iCloud: what is there, reading, writing and erasing. All file work, making keys and looking for the
// folder run on one queue of their own. It carries bytes and knows nothing of what is in them, so nothing that was
// decrypted stays in here after a lock. Only while connecting it tries a password.
final class CloudBox: CloudService, @unchecked Sendable {
    struct Stamp: Equatable, Sendable { var date: Date?, size: Int? }
    // What is there at one moment. `complete`: iCloud says that this is everything.
    struct Shelf: Sendable { var account: Data, complete: Bool, names: Set<String> }
    enum Got: Sendable { case missing, unreadable, data(Data,Stamp) }

    private let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.icloud",qos:.userInitiated)
    let keys: CloudKeys, faces: FaceGuard
    private let sight: CloudSight, clock: @Sendable () -> TimeInterval, pace: TimeInterval, patience: TimeInterval
    // On the queue only
    private var readers = 0, stays = false, round = 0, stop: (() -> Void)?
    private var listed: Set<String> = [], gathered = false, looked: TimeInterval = 0, last: TimeInterval?
    private var tried: [Data:Bool] = [:]            // a password and a file that were tried, as a fingerprint, so that a wrong one costs its second only once
    private var asideSalts: [String:Data] = [:]     // device files that a Start Over set aside, and their salts. Empty: no salt. They never change
    private var startedOver: String?                // the folder of this device's own Start Over, until its new key is kept
    private var nexts: [Data:Data] = [:]            // a Recovery Key that the person changed, by its salt, and the salt of the one after it

    init(sight: CloudSight,keys: CloudKeys,faces: FaceGuard,clock: @escaping @Sendable () -> TimeInterval = { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))/1e9 },pace: TimeInterval = 1,patience: TimeInterval = 10) {
        self.sight = sight; self.keys = keys; self.faces = faces; self.clock = clock; self.pace = pace; self.patience = patience
    }
    #if !TESTING
    static let live = CloudBox(sight:.live,keys:.live,faces:.live)
    #endif
    var isThere: Bool { true }
    private func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with:Result(catching:work)) } }
    }
    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning:work()) } }
    }

    // MARK: What is there

    // Both, or iCloud cannot be used now.
    private func reach() -> (account: Data,folder: URL)? {
        guard let account = sight.account(), let folder = sight.folder() else { return nil }
        return (account,folder)
    }
    private func watch() {
        guard stop == nil else { return }
        round += 1
        let now = round
        stop = sight.watch(queue) { [weak self] names,done in
            guard let self = self, self.round == now else { return }
            (self.listed,self.gathered) = (names,done)
        }
    }
    private func rest() {
        guard readers == 0, !stays, let stop = stop else { return }
        stop()
        self.stop = nil
        round += 1
        (listed,gathered,looked,last) = ([],false,0,nil)
    }
    // iCloud's list and the folder itself: a file that was just written is only in the folder, one that is not here may be only in the list.
    private func names(_ folder: URL) -> Set<String> {
        var all = listed
        for part in ["","Photos/","History/"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent(part).path)) ?? [] { all.insert(CloudName.plain(part+name)) }
        }
        return all.filter { CloudName.device(in:$0) != nil || CloudName.photo(in:$0) != nil || CloudName.copy(in:$0) != nil }
    }
    private func shelf() -> Shelf? {
        guard let (account,folder) = reach() else { return nil }
        watch()
        // Time while the system had paused the app does not count as looking.
        let now = clock()
        if let last = last { looked += min(max(now-last,0),3) }
        last = now
        let names = names(folder)
        // A list can be finished and empty because a new device has not caught up.
        return Shelf(account:account,complete:gathered && (!names.isEmpty || looked >= patience),names:names)
    }
    private func late(_ folder: URL,_ names: some Sequence<String>) -> [String] {
        names.filter { name in
            let url = folder.appendingPathComponent(name), copy = sight.copy(url)
            if copy == .missing || copy == .older { sight.fetch(url) }
            return copy == .missing
        }
    }
    // Gives late device files a few seconds. nil: iCloud cannot be reached.
    func look(wait: TimeInterval) async -> Shelf? {
        let end = clock()+wait
        await run { self.stays = true }
        while true {
            let (shelf,ready) = await run { () -> (Shelf?,Bool) in
                guard let shelf = self.shelf(), let folder = self.sight.folder() else { return (nil,true) }
                return (shelf,shelf.complete && self.late(folder,shelf.names.filter { CloudName.device(in:$0) != nil }).isEmpty)
            }
            if ready || clock() >= end { return shelf }
            try? await Task.sleep(for:.seconds(min(pace,0.2)))
        }
    }
    func leave() async { await run { self.stays = false; self.rest() } }

    // MARK: Files

    private func stamp(_ url: URL) -> Stamp {
        let facts = try? FileManager.default.attributesOfItem(atPath:url.path)
        return Stamp(date:facts?[.modificationDate] as? Date,size:facts?[.size] as? Int)
    }
    // Asks iCloud for it when it is not here.
    func read(_ name: String,limit: Int = sizeLimit) async -> Got {
        await run { [self] in
            guard let folder = sight.folder() else { return .missing }
            let url = folder.appendingPathComponent(name)
            if !late(folder,[name]).isEmpty { return .missing }
            let before = stamp(url)         // before reading: a newer one must show
            return (try? readLimited(url,limit:limit)).map { .data($0,before) } ?? .unreadable
        }
    }
    func stamps(_ names: Set<String>) async -> [String:Stamp] {
        await run { [self] in
            guard let folder = sight.folder() else { return [:] }
            return names.reduce(into:[:]) { if sight.copy(folder.appendingPathComponent($1)) != .missing { $0[$1] = stamp(folder.appendingPathComponent($1)) } }
        }
    }
    // As a new file beside it first, outside the folder that iCloud sends, read back, and then put in its place in one step.
    // So an end at any moment leaves the old file or the new one, never neither. Read back once more in its place.
    @discardableResult func write(_ data: Data,to name: String) async throws -> Stamp {
        try await run { [self] in
            guard let folder = sight.folder() else { throw Problem(CloudWords.off) }
            let url = folder.appendingPathComponent(name), manager = FileManager.default
            guard sight.writes(url) else { throw LockProblem.canceled }
            try manager.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let aside = try manager.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:url,create:true)
            defer { try? manager.removeItem(at:aside) }
            let new = aside.appendingPathComponent(url.lastPathComponent)
            try data.write(to:new)
            guard try VaultFolder.holds(new,data) else { throw Problem("The file for iCloud could not be checked.") }
            if manager.fileExists(atPath:url.path) { _ = try manager.replaceItemAt(url,withItemAt:new) } else { try manager.moveItem(at:new,to:url) }
            guard try VaultFolder.holds(url,data) else { throw Problem("The file in iCloud could not be checked.") }
            return stamp(url)
        }
    }
    // Also the doubles that iCloud made of it. Not there is fine.
    func remove(_ name: String) async {
        await run { [self] in
            guard let folder = sight.folder() else { return }
            for each in names(folder) where each == name || CloudName.photo(in:each) != nil && CloudName.photo(in:each) == CloudName.photo(in:name) {
                try? FileManager.default.removeItem(at:folder.appendingPathComponent(each))
                listed.remove(each)
            }
        }
    }
    // The daily copies of an earlier name go on under the new one.
    func move(_ name: String,to new: String) async {
        await run { [self] in
            guard let folder = sight.folder() else { return }
            let (from,to) = (folder.appendingPathComponent(name),folder.appendingPathComponent(new))
            if FileManager.default.fileExists(atPath:to.path) { try? FileManager.default.removeItem(at:from) } else { try? FileManager.default.moveItem(at:from,to:to) }
            listed.remove(name)
        }
    }
    // Whether these have left this device, and what stops them.
    func sent(_ names: Set<String>) async -> (all: Bool,problem: String?) {
        await run { [self] in
            guard let folder = sight.folder() else { return (false,CloudWords.off) }
            let urls = names.map(folder.appendingPathComponent)
            return (urls.allSatisfy { sight.left($0) ?? true },urls.lazy.compactMap(sight.stuck).first)
        }
    }

    // MARK: Connecting

    private func mark(_ password: String,_ file: Data) -> Data { Data(HMAC<SHA256>.authenticationCode(for:file,using:SymmetricKey(data:Data(password.utf8)))) }
    // The secret that opens one of these files. A key is made once for each salt.
    private func open(_ folder: URL,_ names: [String],_ password: String) -> CloudSecret? {
        var keys: [Data:Data] = [:]
        for name in names where sight.copy(folder.appendingPathComponent(name)) != .missing {
            guard let data = try? readLimited(folder.appendingPathComponent(name)), let salt = CloudFile.salt(of:data) else { continue }
            let pair = mark(password,data)
            if tried[pair] == false { continue }
            guard let key = try? keys[salt] ?? CloudFile.derive(password,salt:salt) else { continue }
            keys[salt] = key
            if case .stranger = CloudFile.open(data,key:key) { tried[pair] = false; continue }
            tried[pair] = true
            return CloudSecret(password:password,salt:salt,key:key)
        }
        return nil
    }
    private func salt(_ folder: URL,_ name: String) -> Data? { (try? readLimited(folder.appendingPathComponent(name))).flatMap(CloudFile.salt) }
    // The oldest password of iCloud Keychain that opens one of these files. Each was made with its own salt, so no other file is tried.
    private func fitting(_ folder: URL,_ names: [String],_ shared: [CloudKeys.Shared]) -> CloudSecret? {
        let salts = names.map { (name:$0,salt:salt(folder,$0)) }
        return shared.lazy.compactMap { key in self.open(folder,salts.filter { $0.salt == key.salt }.map(\.name),key.password) }.first
    }
    // `own`: this device is connected already, and only files with an older password than its own count. When a Start Over
    // set its password aside, only those with a password that was not set aside count: the new one. When another device
    // changed it, only those with a password that came after it.
    private func look(_ own: Data?,_ shelf: Shelf,_ folder: URL) -> (files: [String],late: Int,shared: [CloudKeys.Shared]) {
        let files = shelf.names.filter { CloudName.device(in:$0) != nil }.sorted(), late = late(folder,files).count, shared = keys.load()
        guard let own else { return (files,late,shared) }
        let aside = aside(folder).salts
        let after = chain(own)
        let counts: (Data) -> Bool = aside.contains(own) ? { !aside.contains($0) } : !after.isEmpty ? { after.contains($0) } : { CloudFile.isOlder($0,than:own) }
        return (files.filter { name in salt(folder,name).map(counts) ?? false },late,shared.filter { counts($0.salt) })
    }
    private func finding(_ own: Data?) -> CloudFinding {
        guard let shelf = shelf(), let folder = sight.folder() else { return .off }
        let (files,waiting,shared) = look(own,shelf,folder)
        // When Face ID cannot be asked, opening says why. That is another problem.
        func may(_ password: String) -> Bool { (try? faces.mayTake(password)) ?? true }
        if files.isEmpty {
            if own != nil { return .looking }
            if let first = shared.first { return may(first.password) ? .ready(0) : .asksPassword(0) }       // the same password that the other devices use
            return shelf.complete ? .nothing : .looking
        }
        if waiting > 0, own == nil { return .downloading(waiting) }
        guard let found = fitting(folder,files,shared) else { return .needsPassword(files.count) }
        return may(found.password) ? .ready(files.count) : .asksPassword(files.count)
    }
    func search(_ own: Data?) -> AsyncStream<CloudFinding> {
        AsyncStream(bufferingPolicy:.bufferingNewest(1)) { out in
            let task = Task {
                await run { self.readers += 1 }
                var before: CloudFinding?
                // Nothing announces the Keychain item or a finished download, so ask again.
                while !Task.isCancelled {
                    let now = await run { self.finding(own) }
                    if now != before { out.yield(now); before = now }
                    try? await Task.sleep(for:.seconds(pace))
                }
                await run { self.readers -= 1; self.rest() }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
    func join(password: String?,_ own: Data?) async throws -> CloudSecret { try await run { try self.joined(password,own) } }
    private func joined(_ password: String?,_ own: Data?) throws -> CloudSecret {
        guard let shelf = shelf(), let folder = sight.folder() else { throw Problem(CloudWords.off) }
        let (files,waiting,shared) = look(own,shelf,folder)
        guard let typed = password.map(CardWords.edges) else {
            let found: CloudSecret
            if files.isEmpty, own == nil, let first = shared.first {
                found = CloudSecret(password:first.password,salt:first.salt,key:try CloudFile.derive(first.password,salt:first.salt))
            } else if let fits = fitting(folder,files,shared) { found = fits } else { throw Problem(waiting > 0 ? CloudWords.downloading : CloudWords.late) }
            // Nobody typed it. That is only for the faces that were enrolled when it was trusted.
            guard try faces.mayTake(found.password) else { throw LockProblem.newFace }
            return found
        }
        let found: CloudSecret
        if files.isEmpty {
            // Before the files, only a password that the other devices use is safe.
            guard !shared.isEmpty else { throw Problem(waiting > 0 ? CloudWords.downloading : CloudWords.nothing) }
            guard let same = shared.first(where:{ samePassword(typed,$0.password) }) else { throw Problem(CloudWords.wrong) }
            found = CloudSecret(password:same.password,salt:same.salt,key:try CloudFile.derive(same.password,salt:same.salt))
        } else if let opens = open(folder,files,typed) ?? madePassword(typed).flatMap({ open(folder,files,$0) }) { found = opens }
        else { throw Problem(waiting > 0 ? CloudWords.downloading : CloudWords.wrong) }
        faces.typed(found.password)
        return found
    }
    // The only place that makes a Recovery Key. It looks once more, and looks and makes in one step, so that nothing
    // can arrive in between. What has turned up since is connected. nil: that needs the person, and search() says what.
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)? {
        await run { self.readers += 1 }
        defer { queue.async { self.readers -= 1; self.rest() } }
        for _ in 0..<30 {
            let (done,answer) = try await run { [self] () -> (Bool,(secret: CloudSecret,made: Bool)?) in
                switch finding(nil) {
                case .off: throw Problem(CloudWords.off)
                case .nothing: return (true,(try CloudFile.new(),true))
                case .ready: return (true,(try joined(nil,nil),false))
                case .looking: return (false,nil)
                case .downloading, .needsPassword, .asksPassword: return (true,nil)
                }
            }
            if done { return answer }
            try await Task.sleep(for:.seconds(pace))
        }
        throw Problem(CloudWords.slow)
    }

    // MARK: Starting over

    // What a Start Over set aside, here or on another device. `salts`: the Recovery Keys that lock the device files in there.
    // `waiting`: devices whose file in there is not on this device yet, so its Recovery Key is not known here.
    struct Aside: Equatable, Sendable { var salts: Set<Data> = [], waiting: Set<UUID> = [] }
    func setAside() async -> Aside { await run { self.sight.folder().map(self.aside) ?? Aside() } }
    private func aside(_ folder: URL) -> Aside {
        let manager = FileManager.default
        var names = Set(listed.filter { CloudName.setAside(in:$0) != nil })
        for top in (try? manager.contentsOfDirectory(atPath:folder.path)) ?? [] where top.hasPrefix(CloudName.asidePrefix) {
            for name in (try? manager.contentsOfDirectory(atPath:folder.appendingPathComponent(top).path)) ?? [] { names.insert(CloudName.plain(top+"/"+name)) }
        }
        var found = Aside()
        asideSalts = asideSalts.filter { names.contains($0.key) }       // a folder that was put back says nothing anymore
        for name in names {
            guard let device = CloudName.setAside(in:name) else { continue }
            if let salt = asideSalts[name] { if !salt.isEmpty { found.salts.insert(salt) }; continue }
            let url = folder.appendingPathComponent(name)
            if sight.copy(url) == .missing { sight.fetch(url); found.waiting.insert(device); continue }
            // A file that is here and is no file of ours has no salt, and never will.
            guard let data = try? readLimited(url) else { found.waiting.insert(device); continue }
            let salt = CloudFile.salt(of:data) ?? Data()
            asideSalts[name] = salt
            if !salt.isEmpty { found.salts.insert(salt) }
        }
        return found
    }
    // Only after iCloud gave its whole list and every device file is here: one that came later would stay outside.
    // The device files go first, so that a device of the old Recovery Key misses its own file before it misses a photo.
    // The new Recovery Key is made before anything moves, so nothing can fail after it. Whoever asked for it keeps the key in the
    // vault, or calls undoStartOver: never neither, or every device waits for a key that nobody has. `pass`: once it ended,
    // nothing is begun.
    func startOver(while pass: StepPass) async throws -> CloudSecret {
        await run { self.readers += 1 }
        defer { queue.async { self.readers -= 1; self.rest() } }
        for _ in 0..<30 {
            let made = try await run { [self] () -> CloudSecret? in
                guard let shelf = shelf(), let folder = sight.folder() else { throw Problem(CloudWords.off) }
                guard shelf.complete, late(folder,shelf.names.filter { CloudName.device(in:$0) != nil }).isEmpty else { return nil }
                let made = try CloudFile.new()
                guard pass.holds else { throw LockProblem.canceled }
                startedOver = nil
                startedOver = try settingAside(folder)
                return made
            }
            if let made { return made }
            try await Task.sleep(for:.seconds(pace))
        }
        throw Problem(CloudWords.downloading)
    }
    // The new key was not kept, so everything goes back. Throws HalfAside when a part could not.
    func undoStartOver() async throws {
        try await run { [self] in
            guard let name = startedOver else { return }
            startedOver = nil
            guard let folder = sight.folder() else { throw HalfAside(renamed:false) }       // iCloud was turned off meanwhile
            if let left = putBack(folder,name) { throw left }
        }
    }

    // MARK: Changing the Recovery Key

    // Made here, away from the screens, because that takes a moment. Nothing is kept by this.
    func newKey() async throws -> CloudSecret { try await run { try CloudFile.new() } }
    // What the note of one Recovery Key says. `next`: the salt of the key that came after it, or what this device read there
    // before when the note cannot be read now. `sure`: the note is iCloud's newest, has left this device, and iCloud made no
    // double of it. Only a sure note lets a device forget the key before it, see CloudRound.visitCloud.
    struct KeyNote: Equatable, Sendable { let next: Data?, sure: Bool }
    // The note that says which Recovery Key came after this one when the person changed it. It is sealed with this one, so
    // only who has it learns the salt of the next one, never its password: that comes only through iCloud Keychain or typed.
    // A note that is here and is not iCloud's newest is fetched and not read: it may be this device's own, which iCloud is
    // about to replace with another device's. Two devices that wrote it before iCloud had either one: iCloud keeps one in
    // its place and renames the other, such as "Keys/<salt> 2". The one in its place wins, on every device, because a device
    // that sees no double trusts it. So a double is never read, and is removed once the note in its place is sure of itself.
    // Sure only on iCloud's own word: it says that the note is the newest and that it has left. When iCloud says nothing of
    // either, the note is still read, and is not sure.
    func note(after secret: CloudSecret) async -> KeyNote {
        await run { [self] in
            let known = KeyNote(next:nexts[secret.salt],sure:false)
            guard let folder = sight.folder() else { return known }
            let name = CloudName.keyNote(secret.salt), url = folder.appendingPathComponent(name), doubles = doubles(folder,name), copy = sight.copy(url)
            switch copy {
            case .missing: if listed.contains(name) { sight.fetch(url) }; return known
            case .older: sight.fetch(url); return known
            case .newest, .unknown: break
            }
            guard let data = try? readLimited(url), case .json(let json) = CloudFile.open(data,key:secret.key), let next = json.fields?["next"]?.data, next.count == 32 else { return known }
            nexts[secret.salt] = next
            let left = copy == .newest && sight.left(url) == true
            if left {
                for double in doubles { try? FileManager.default.removeItem(at:folder.appendingPathComponent(double)); listed.remove(double) }
            }
            return KeyNote(next:next,sure:left && doubles.isEmpty)
        }
    }
    // The doubles that iCloud made of a note, here or only in its list.
    private func doubles(_ folder: URL,_ name: String) -> [String] {
        var all = listed
        for each in (try? FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent("Keys").path)) ?? [] { all.insert(CloudName.plain("Keys/"+each)) }
        return all.filter { $0.count > name.count && $0.hasPrefix(name) }.sorted()
    }
    // Written only where there is none: a note that another device put there first is never replaced, the one that iCloud
    // keeps in its place wins, and the other device follows it, see CloudRound.visitCloud. Written beside it first, outside the folder
    // that iCloud sends, read back, and put in its place in one step that fails when the place is taken. One that iCloud
    // lists and that is not here yet is fetched, and nothing is written; so is a double of one. What the note there says now, as note(after:).
    func noteNext(_ old: CloudSecret,_ next: Data) async throws -> KeyNote {
        let data = try CloudFile.seal(.object(["next":.data(next)]),old), name = CloudName.keyNote(old.salt)
        try await run { [self] in
            guard let folder = sight.folder() else { throw Problem(CloudWords.off) }
            let url = folder.appendingPathComponent(name), manager = FileManager.default
            if sight.copy(url) == .missing, listed.contains(name) { sight.fetch(url); return }
            let doubles = doubles(folder,name)
            if !doubles.isEmpty { for double in doubles { sight.fetch(folder.appendingPathComponent(double)) }; return }
            guard sight.writes(url) else { throw LockProblem.canceled }
            try manager.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let aside = try manager.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:url,create:true)
            defer { try? manager.removeItem(at:aside) }
            let new = aside.appendingPathComponent(url.lastPathComponent)
            try data.write(to:new)
            guard try VaultFolder.holds(new,data) else { throw Problem("The note for your other devices could not be checked.") }
            #if TESTING
            beforeNote?(url)
            #endif
            guard renamex_np(new.path,url.path,UInt32(RENAME_EXCL)) == 0 else {
                if errno == EEXIST { return }
                throw Problem("The note for your other devices could not be written.")
            }
        }
        return await note(after:old)
    }
    #if TESTING
    var beforeNote: (@Sendable (URL) -> Void)?      // another device writes its note between the look and the write, see T-478
    #endif
    // This device's own key was replaced by one that another device changed the same key to first, see CloudRound.visitCloud.
    // Remembered like a note, so the page that asks for that key counts the files that it locks.
    func follows(_ own: Data,_ next: Data) async { await run { self.nexts[own] = next } }
    // A Recovery Key that came after this one through iCloud Keychain, and may be taken without typing: only when the one
    // before it could be, so the faces that were trusted for that one are trusted for this one too.
    func taking(after old: CloudSecret,_ next: Data) async throws -> CloudSecret? {
        try await run { [self] in
            guard let found = keys.load().first(where:{ $0.salt == next }), (try? faces.mayTake(old.password)) == true else { return nil }
            let secret = CloudSecret(password:found.password,salt:found.salt,key:try CloudFile.derive(found.password,salt:found.salt))
            faces.typed(secret.password)
            return secret
        }
    }
    // The Recovery Keys that came after this one, as far as the notes that this device could open say.
    private func chain(_ own: Data) -> Set<Data> {
        var all: Set<Data> = [], at = own
        while let next = nexts[at], next != own, all.insert(next).inserted { at = next }
        return all
    }

    // MARK: Deleting the iCloud copy

    // Everything in the app's folder in iCloud, also what a Start Over set aside and what this version does not know. Only
    // for Delete the iCloud Copy, after this device turned iCloud off. The device files go first, so that a device that comes
    // back while this runs finds no file of any device and stops, see CloudRound.visitCloud. Then the daily copies and notes,
    // the folders set aside, and the pictures and files last. Throws only when the folder cannot be reached, before anything.
    func eraseAll() async throws -> Erased {
        try await run { [self] in
            guard let folder = sight.folder() else { throw Problem(CloudWords.unreachable) }
            let manager = FileManager.default
            var tops = Set((try? manager.contentsOfDirectory(atPath:folder.path)) ?? [])
            // A name that iCloud lists and that is not in the folder yet is tried too.
            for name in listed { if let top = name.split(separator:"/").first { tops.insert(String(top)) } }
            func rank(_ top: String) -> Int {
                let plain = CloudName.plain(top)
                return CloudName.device(in:plain) != nil ? 0 : ["History","Keys"].contains(plain) ? 1 : plain.hasPrefix(CloudName.asidePrefix) ? 2 : plain == "Photos" ? 4 : 3
            }
            var erased = Erased()
            for top in tops.sorted(by:{ (rank($0),$0) < (rank($1),$1) }) {
                let url = folder.appendingPathComponent(top), plain = CloudName.plain(top)
                guard manager.fileExists(atPath:url.path) else { continue }
                // A folder that could not be erased whole may have lost some of its files all the same. They count.
                let inside = files(in:url), whole = (try? manager.removeItem(at:url)) != nil
                let gone = whole ? inside : inside-(manager.fileExists(atPath:url.path) ? files(in:url) : 0)
                switch rank(top) {
                case 0: erased.devices += gone
                case 1 where plain == "History": erased.copies += gone
                case 2: erased.folders += whole ? 1 : 0; erased.others += gone
                case 4: erased.pictures += gone
                default: erased.others += gone
                }
            }
            listed = []
            erased.left = ((try? manager.contentsOfDirectory(atPath:folder.path)) ?? []).count
            return erased
        }
    }
    // The files in a folder and below it, or 1 for a file
    private func files(in url: URL) -> Int {
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath:url.path,isDirectory:&folder), folder.boolValue else { return 1 }
        return (FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isDirectoryKey])?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) != true }.count
    }

    // The order in which they are set aside. They go back the other way around.
    private func rank(_ top: String) -> (Int,String) { (CloudName.device(in:CloudName.plain(top)) != nil ? 0 : ["History","Keys","Photos"].firstIndex(of:top).map { $0+1 } ?? 4,top) }
    // Everything or nothing: the first move that fails ends it, and what was moved goes back. The name of the folder, or nil when
    // there was nothing to set aside.
    private func settingAside(_ folder: URL) throws -> String? {
        let manager = FileManager.default
        let tops = ((try? manager.contentsOfDirectory(atPath:folder.path)) ?? []).filter { CloudName.device(in:CloudName.plain($0)) != nil }.sorted()+["History","Keys","Photos"].filter { manager.fileExists(atPath:folder.appendingPathComponent($0).path) }
        guard !tops.isEmpty else { return nil }
        var name = CloudName.aside(Date()), n = 2
        while manager.fileExists(atPath:folder.appendingPathComponent(name).path) { name = CloudName.aside(Date())+" \(n)"; n += 1 }
        let aside = folder.appendingPathComponent(name,isDirectory:true)
        try manager.createDirectory(at:aside,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        do { for top in tops { try sight.move(folder.appendingPathComponent(top),aside.appendingPathComponent(top)) } } catch {
            throw putBack(folder,name) ?? Problem(CloudWords.notAside) as Error
        }
        // What iCloud listed there a moment ago is in the folder now.
        listed = listed.filter { CloudName.device(in:$0) == nil && CloudName.photo(in:$0) == nil && CloudName.copy(in:$0) == nil }
        return name
    }
    // A Start Over that did not finish: what is in its folder goes back to where it was, and the empty folder goes. Nothing is
    // erased, and nothing goes over a file that came there meanwhile. The folder's salts tell every device that a new Recovery
    // Key exists (aside), so what cannot go back stays in it, byte for byte, and the folder gets a name that stops nobody. nil:
    // all of it went back. When even the new name fails, the devices of the old key wait, and only a new Start Over ends that.
    private func putBack(_ folder: URL,_ name: String) -> HalfAside? {
        let aside = folder.appendingPathComponent(name,isDirectory:true)
        func all() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath:aside.path)) ?? [] }
        for top in all().sorted(by:{ rank($0) > rank($1) }) { try? sight.move(aside.appendingPathComponent(top),folder.appendingPathComponent(top)) }
        // What iCloud listed in the folder, and at the top of what is not there anymore, holds nothing up.
        let left = all()
        listed = listed.filter { each in !each.hasPrefix(name+"/") && !left.contains { CloudName.plain($0) == each || each.hasPrefix($0+"/") } }
        if rmdir(aside.path) == 0 { return nil }        // only an empty one
        let renamed: Void? = try? sight.move(aside,folder.appendingPathComponent(CloudName.notBackPrefix+name.dropFirst(CloudName.asidePrefix.count)))
        return HalfAside(renamed:renamed != nil)
    }
}
