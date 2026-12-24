import CryptoKit
import Foundation

// A Start Over that did not finish and could not go back whole. `renamed`: what is left is in a folder that stops no device.
struct HalfAside: LocalizedError {
    let renamed: Bool
    var errorDescription: String? { renamed ? CloudWords.notBack : CloudWords.halfAside }
}

// A typed Recovery Key that was replaced, or that probably was (not `certain`), and that opens a device file at the top. It
// connects nothing, and gives the items it opens when the person says so, see VaultVisit.oldItems. Kept no longer than that.
// `others`: the device files at the top that it does not open, and when the newest of them was changed. `unread`: those of
// which nobody knows what they hold. `connects`: iCloud Keychain has the newer key, and one touch connects.
struct OldKey: Error, Equatable, Sendable { let password: String, certain: Bool, others: Int, newest: Date?; var unread = Unread(), connects = false }

// The app's folder in iCloud: what is there, reading, writing and erasing. All file work, making keys and looking for the
// folder run on one queue of their own. It carries bytes and knows nothing of what is in them, so nothing that was
// decrypted stays in here after a lock. Only while connecting it tries a password.
final class CloudBox: CloudService, @unchecked Sendable {
    struct Stamp: Equatable, Sendable { var date: Date?, size: Int? }
    // What is there at one moment. `complete`: iCloud says that this is everything.
    struct Shelf: Sendable { var account: Data, complete: Bool, names: Set<String> }
    enum Got: Sendable { case missing, unreadable, data(Data,Stamp) }

    private let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.icloud",qos:.userInitiated)
    let keys: CloudKeys, faces: FaceGuard, pace: TimeInterval
    private let sight: CloudSight, clock: @Sendable () -> TimeInterval, patience: TimeInterval
    // On the queue only
    private var readers = 0, stays = false, round = 0, stop: (() -> Void)?
    private var listed: Set<String> = [], gathered = false, looked: TimeInterval = 0, last: TimeInterval?
    private var tried: [Data:Bool] = [:]            // a password and a file that were tried, as a fingerprint, so that a wrong one costs its second only once
    // Device files in the folders of a Start Over, and their salts. Empty: no salt. One can still change: a device that wrote its
    // file while iCloud moved it changes the moved one.
    private var movedSalts: [String:(stamp: Stamp,salt: Data)] = [:]
    private var startedOver: String?                // the folder of this device's own Start Over, until its new key is kept
    private var nexts: [Data:Data] = [:]            // a Recovery Key that the person changed, by its salt, and the salt of the one after it
    private var heard: [Data:Data] = [:]            // the same, from a note in a folder of a Start Over
    private var idle: Set<Data> = []                // keys whose note names the key itself, and so says nothing, see noteNext
    // For how long this app has looked, also over a lock, and since when each of these keys is waited for, see overdue
    private var total: TimeInterval = 0, since: [Data:TimeInterval] = [:]
    private var ownWait: TimeInterval?             // the same for a file of this device that holds its sending up, see waitsLong
    private var leads: [Data:Data] = [:]            // this device's own key and the one that won over it, see follows
    private var opened: [Data:Data] = [:]           // a password and a note that were tried, as a fingerprint, and the salt in it. Empty: it does not open

    init(sight: CloudSight,keys: CloudKeys,faces: FaceGuard,clock: @escaping @Sendable () -> TimeInterval = { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))/1e9 },pace: TimeInterval = 1,patience: TimeInterval = 10) {
        self.sight = sight; self.keys = keys; self.faces = faces; self.clock = clock; self.pace = pace; self.patience = patience
    }
    // An empty list is believed after `patience`. After a Start Over, or while nothing proves the one Recovery Key there is, the
    // file that would tell may still be on its way from another device: then a minute. A file of an earlier start that is
    // listed and never comes: two minutes, then the person is asked. No key is ever taken because the time is up.
    private var longer: TimeInterval { patience*6 }
    private var longest: TimeInterval { patience*12 }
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
        if let last = last { let time = min(max(now-last,0),3); looked += time; total += time }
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
    // Gives late device files a few seconds, and none after `open` ended: then the vault has locked. nil: iCloud cannot be reached.
    func look(wait: TimeInterval,while open: StepPass = StepPass()) async -> Shelf? {
        let end = clock()+wait
        await run { self.stays = true }
        while true {
            let (shelf,ready) = await run { () -> (Shelf?,Bool) in
                guard let shelf = self.shelf(), let folder = self.sight.folder() else { return (nil,true) }
                return (shelf,shelf.complete && self.late(folder,shelf.names.filter { CloudName.device(in:$0) != nil }).isEmpty)
            }
            if ready || clock() >= end || !open.holds { return shelf }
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
    // The device files at the top that are not what was read: another one is here by now, iCloud names a newer one, or nobody has
    // looked at it yet, because iCloud named it just now. One that is not here is asked for.
    func changed(since read: [String:Stamp]) async -> Set<String> {
        await run { [self] in
            guard let folder = sight.folder() else { return Set(read.keys) }
            return names(folder).filter { CloudName.device(in:$0) != nil }.union(read.keys).filter { name in
                let url = folder.appendingPathComponent(name), copy = sight.copy(url)
                if copy == .missing || copy == .older { sight.fetch(url); return true }
                return stamp(url) != read[name]
            }
        }
    }
    // Whether iCloud names a file that it has not brought, or a newer one than the one that is here. It is asked for.
    private func isAway(_ folder: URL,_ name: String) -> Bool {
        let url = folder.appendingPathComponent(name), copy = sight.copy(url)
        guard copy == .older || copy == .missing && names(folder).contains(name) else { return false }
        sight.fetch(url)
        return true
    }
    // The same for a device that turns iCloud on. Its list gets a moment, as in join.
    func isAway(_ name: String) async -> Bool {
        for _ in 0..<10 where await !run({ self.gathered || self.sight.folder() == nil }) { try? await Task.sleep(for:.seconds(min(pace,0.2))) }
        return await run { [self] in sight.folder().map { isAway($0,name) } ?? false }
    }
    // Whether a file of this device may be written over or removed: not one that came since it was read, and never while iCloud names
    // a newer one or has not brought it, as on a device that was restored. That one may be the only place that has an item.
    func mayReplace(_ name: String,_ read: Stamp?) async -> Bool {
        await run { [self] in
            guard let folder = sight.folder() else { return true }       // the write says why
            let url = folder.appendingPathComponent(name)
            return !isAway(folder,name) && (sight.copy(url) == .missing || stamp(url) == read)       // another one is read by the next visit
        }
    }
    // Whether this device has waited for a newer file of its own for two minutes of looking, also over locks. Only for the words on the page: the
    // wait itself has no end, and nothing else is decided by this.
    func waitsLong(_ waits: Bool) async -> Bool {
        await run { [self] in
            ownWait = waits ? ownWait ?? total : nil
            return ownWait.map { total-$0 >= longest } ?? false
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
    // Only the beginning is read. nil: it is not here, or no file of ours.
    private func salt(_ folder: URL,_ name: String) -> Data? { start(folder,name).flatMap(CloudFile.salt) }
    private func start(_ folder: URL,_ name: String) -> Data? {
        let url = folder.appendingPathComponent(name)
        guard sight.copy(url) != .missing, let file = try? FileHandle(forReadingFrom:url) else { return nil }
        defer { try? file.close() }
        return try? file.read(upToCount:CloudFile.magic.count+60) ?? Data()
    }
    // Whether it does, without making the key once more.
    private func opens(_ folder: URL,_ names: [String],_ password: String) -> Bool {
        names.contains { name in
            if let data = try? readLimited(folder.appendingPathComponent(name)), let known = tried[mark(password,data)] { return known }
            return open(folder,[name],password) != nil
        }
    }

    // Which Recovery Key counts. iCloud Keychain keeps every one that was ever made, so what iCloud Drive holds decides: the
    // device files, and the notes of Change Recovery Key. A key that was replaced never connects a device: not from iCloud
    // Keychain, not typed, and not because an old file at the top opens with it. Typed on a device that is not connected, it
    // still gives the items that it opens, see OldKey and VaultVisit.oldItems.

    // What iCloud shows of earlier Recovery Keys, from one look.
    private struct Past {
        var aside: Set<Data> = []           // these lock a device file that a Start Over set aside: replaced
        var late: Set<UUID> = []            // devices whose file that was set aside is not here yet, so its key is not known
        var left: [UUID:[String]] = [:]     // device files that could not go back after a Start Over
        var notes: [Data:[String]] = [:]    // the notes about each key, the one at the top first
        var noted: Set<Data> = []           // keys with a note in a folder that was set aside: they are from before that Start Over
        var tops: Set<Data> = []            // the keys of the device files at the top
        var topsAway = false                // a device file at the top is not here, so nobody knows its key
        var seen: Set<Data> = []            // keys that are known to exist: they lock a device file, or iCloud Keychain has them
        var any = false                     // a note, or a folder of a Start Over: this iCloud had another key before
    }
    private func past(_ folder: URL,_ tops: Set<Data>,_ shared: [CloudKeys.Shared]) -> Past {
        let manager = FileManager.default
        func inside(_ path: String) -> [String] { (try? manager.contentsOfDirectory(atPath:folder.appendingPathComponent(path).path)) ?? [] }
        var names = listed.filter { $0.hasPrefix("Keys/") || CloudName.inFolder($0) != nil }, past = Past(tops:tops,seen:tops.union(shared.map(\.salt)))
        past.topsAway = self.names(folder).contains { CloudName.device(in:$0) != nil && sight.copy(folder.appendingPathComponent($0)) == .missing }
        for name in inside("Keys") { names.insert(CloudName.plain("Keys/"+name)) }
        for top in inside("") where top.hasPrefix(CloudName.asidePrefix) || top.hasPrefix(CloudName.notBackPrefix) {
            past.any = true
            for part in [top+"/",top+"/Keys/"] { for name in inside(part) { names.insert(CloudName.plain(part+name)) } }
        }
        if !names.isEmpty { past.any = true }
        movedSalts = movedSalts.filter { names.contains($0.key) }       // a folder that was put back says nothing anymore
        for name in names.sorted(by:{ ($0.hasPrefix("Keys/") ? 0 : 1,$0) < ($1.hasPrefix("Keys/") ? 0 : 1,$1) }) {
            let place = CloudName.inFolder(name), rest = place?.rest ?? name, wasSetAside = name.hasPrefix(CloudName.asidePrefix)
            if let salt = CloudName.keyNote(in:rest) {
                past.notes[salt,default:[]].append(name)
                if wasSetAside { past.noted.insert(salt) }
            } else if place != nil, let device = CloudName.device(in:rest) {
                if !wasSetAside { past.left[device,default:[]].append(name) }
                guard let salt = movedSalt(folder,name) else { if wasSetAside { past.late.insert(device) }; continue }
                guard !salt.isEmpty else { continue }
                past.seen.insert(salt)
                if wasSetAside { past.aside.insert(salt) }
            }
        }
        return past
    }
    // The salt of a device file in a folder of a Start Over. Empty: it is no file of ours, and never will be. nil: it is not here yet.
    private func movedSalt(_ folder: URL,_ name: String) -> Data? {
        let url = folder.appendingPathComponent(name)
        if sight.copy(url) == .missing { sight.fetch(url); return movedSalts[name]?.salt }
        let stamp = stamp(url)
        if let known = movedSalts[name], known.stamp == stamp { return known.salt }
        guard let data = start(folder,name) else { return nil }
        let salt = CloudFile.salt(of:data) ?? Data()
        movedSalts[name] = (stamp,salt)
        return salt
    }

    private enum NoteText { case away, closed, next(Data) }
    // One note, opened with this password. Making a key takes a moment and the pages look often, so each is opened once.
    private func text(_ folder: URL,_ name: String,_ password: String,_ key: () throws -> Data) -> NoteText {
        let url = folder.appendingPathComponent(name)
        switch sight.copy(url) { case .missing, .older: sight.fetch(url); return .away; case .newest, .unknown: break }
        guard let data = try? readLimited(url) else { return .away }
        let pair = mark(password,data)
        if opened[pair] == nil {
            guard let key = try? key() else { return .away }
            if case .json(let json) = CloudFile.open(data,key:key), let next = json.fields?["next"]?.data, next.count == 32 { opened[pair] = next } else { opened[pair] = Data() }
        }
        return opened[pair]!.isEmpty ? .closed : .next(opened[pair]!)
    }
    // Whether another key took the place of one.
    // `certain`: a Start Over set a file of it aside, or the notes lead from it to a key that is known to exist.
    // `inferred`: its note names a key that is nowhere and was changed again, which only that key could read, and a device file
    // at the top has a key that none of these notes names. That one is probably the newest, and can be a stranger's.
    // `late`: a note about it is not here yet, or the key that it names may lock a file at the top that is not here. That file is
    // waited for up to `longest`: if it comes later with that key, the note leads on. A note alone says nothing: the device that
    // wrote it may be lost, and with it the only copy of the new key. Only `no` connects a device, or is offered to one.
    private enum Replaced { case no, late, inferred, certain }
    // `key` is asked for only when there is a note.
    private func replaced(_ salt: Data,_ password: String,_ folder: URL,_ past: Past,key: () throws -> Data) -> Replaced {
        if past.aside.contains(salt) { return .certain }
        var late = false, inferred = false
        for name in past.notes[salt] ?? [] {
            switch text(folder,name,password,key) {
            case .away: late = true
            case .closed: break
            case .next(let next):
                guard next != salt else { idle.insert(salt); continue }
                if name.hasPrefix("Keys/") { nexts[salt] = next } else if heard[salt] == nil { heard[salt] = next }
                switch followed(next,past,after:salt) { case .certain: return .certain; case .inferred: inferred = true; case .no, .late: if past.topsAway, looked < longest { late = true } }
            }
        }
        return late ? .late : inferred ? .inferred : .no
    }
    private func followed(_ salt: Data,_ past: Past,after first: Data) -> Replaced {
        var at = salt, been: Set = [first]
        while been.insert(at).inserted {
            if past.seen.contains(at) { return .certain }
            guard let next = nexts[at] ?? heard[at] else { return unread(at,past) && !past.tops.subtracting(been).subtracting(past.aside).isEmpty ? .inferred : .no }
            at = next
        }
        return .no
    }

    // Whether a key was changed to one that is not known here: there is a note about it, and nothing here could read it.
    private func unread(_ salt: Data,_ past: Past) -> Bool { past.notes[salt] != nil && nexts[salt] == nil && heard[salt] == nil && !idle.contains(salt) }

    private enum KeyChoice {
        case none                       // iCloud Keychain has no key that fits the files at the top, or none at all
        case replaced                   // no device file at the top, and only keys that were replaced: a new copy may begin
        case wait                       // a set-aside file or a note is still on its way
        case ask                        // a key is there that no file proves, and this iCloud had another one before
        case take(CloudKeys.Shared)
    }
    private struct Choice {
        var key: KeyChoice, files: [String]     // the device files at the top that count, and how many there are in all
        var all: Int, good: [CloudKeys.Shared], past: Past, late: Int
        var lost = false                        // connected, and its own key was set aside or changed
    }
    // Which Recovery Key from iCloud Keychain connects this device: one that opens a device file at the top, or, with no such
    // file, the only one there is in an iCloud that shows no trace of an earlier one. Everything else waits for a file or
    // for the person. The age of a key says nothing here, because the clocks of devices differ.
    // `own`: this device is connected, and only the keys that can take the place of its own count: when its own was set aside,
    // every one that was not; when another device changed it, those that came after it; otherwise the older ones.
    private func choose(_ own: Data?,_ shelf: Shelf,_ folder: URL) -> Choice {
        let tops = shelf.names.filter { CloudName.device(in:$0) != nil }.sorted(), shared = keys.load()
        let salts = tops.reduce(into:[String:Data]()) { $0[$1] = salt(folder,$1) }
        let past = past(folder,Set(salts.values),shared)
        var good: [CloudKeys.Shared] = [], bad = past.aside.union(past.noted), unsure: Set<Data> = [], lost = false, touched: (CloudKeys.Shared) -> Bool = { _ in true }
        for each in shared {
            switch replaced(each.salt,each.password,folder,past,key:{ try CloudFile.derive(each.password,salt:each.salt) }) {
            case .certain, .inferred: bad.insert(each.salt); continue
            case .late: unsure.insert(each.salt); continue
            case .no: break
            }
            good.append(each)
        }
        var files = tops.filter { name in salts[name].map { !bad.contains($0) } ?? true }
        if let own {
            files = files.filter { name in salts[name].map { $0 != own } ?? false }
            good.removeAll { $0.salt == own }
            // A note to a key that nobody has seen counts only beside a file with a newer key than this device's, see fate.
            let next = nexts[own] ?? heard[own], leads = self.leads[own].map { chain($0).union([$0]) } ?? []
            let led = next.map { followed($0,past,after:own) != .no } == true || salts.values.contains { CloudFile.isOlder(own,than:$0) && !past.aside.contains($0) }
            let after = (led ? chain(own) : []).union(leads).subtracting([own])
            lost = isBehind(own,past) || !after.isEmpty
            if !isBehind(own,past) {
                // When the notes break off at a key that is not here, a newer one of iCloud Keychain can be the last of them. So can one
                // that looks older, because clocks differ: that one counts when it is typed.
                let open = after.contains { unread($0,past) }
                let counts: (Data) -> Bool = after.isEmpty ? { CloudFile.isOlder($0,than:own) } : { after.contains($0) || open && CloudFile.isOlder(own,than:$0) }
                let some = files.filter { counts(salts[$0]!) }
                // None of those: this device missed more than one change, or no file with its own key is left. The person
                // types what the other devices use.
                if !some.isEmpty || after.isEmpty && salts.values.contains(own) { files = some }
                touched = { counts($0.salt) }
                if !open { good.removeAll { !counts($0.salt) } }
            }
        }
        func answer(_ key: KeyChoice) -> Choice { Choice(key:key,files:files,all:tops.count,good:good,past:past,late:past.late.count+unsure.count,lost:lost) }
        // A key whose own note never comes is never taken, and holds up another one that a file proves only for a while.
        if !past.late.isEmpty || !unsure.isEmpty && looked < longest { return answer(.wait) }
        for each in good where touched(each) {
            let its = files.filter { salts[$0] == each.salt }
            if !its.isEmpty, opens(folder,its,each.password) { return answer(.take(each)) }
        }
        if !unsure.isEmpty { return answer(.wait) }
        if !files.isEmpty { return answer(.none) }
        if tops.isEmpty, !past.left.isEmpty { return answer(.ask) }        // Start Over is offered again, as its message says
        if good.isEmpty { return answer(tops.isEmpty && !shared.isEmpty ? .replaced : .none) }
        return answer(own == nil && tops.isEmpty && shared.count == 1 && !past.any ? .take(good[0]) : .ask)
    }
    private func finding(_ own: Data?) -> CloudFinding {
        guard let shelf = shelf(), let folder = sight.folder() else { return .off }
        let waiting = late(folder,shelf.names.filter { CloudName.device(in:$0) != nil }).count
        if waiting > 0, own == nil, !gathered || looked < longest { return .downloading(waiting) }
        // When Face ID cannot be asked, opening says why. That is another problem.
        func may(_ password: String) -> Bool { (try? faces.mayTake(password)) ?? true }
        let found = choose(own,shelf,folder), files = found.files.count, asks = CloudFinding.needsPassword(own == nil ? found.all : files)
        // No key is taken before iCloud's whole list: it may name a file, or show that this key was replaced.
        guard gathered else { if case .none = found.key, files > 0 { return asks }; return .looking }
        if case .wait = found.key, looked < longest { return .downloading(found.late) }
        if case .wait = found.key { return .missing(own == nil ? found.all : files) }
        if waiting > 0, own == nil { return .missing(found.all) }
        if files == 0 {
            guard looked >= (own != nil || found.past.any || found.good.count > 1 ? longer : patience) else { return .looking }
            // The file of the new key has not come. The page says what the person can do.
            if own != nil { return found.lost ? .needsPassword(0) : .looking }
        }
        switch found.key {
        case .take(let key): return may(key.password) ? .ready(files) : .asksPassword(files)
        case .ask: return found.all == 0 ? .unproven : asks
        // Only files whose key was replaced: the app ended in the middle of a Start Over. Start Over is offered, and finishes it.
        case .none, .replaced, .wait: return found.all == 0 ? .nothing : asks
        }
    }
    // Whether one touch connects a device that is connected with another key.
    func offers(_ own: Data) async -> Bool {
        await run { [self] in
            guard gathered, let shelf = shelf(), let folder = sight.folder(), case .take = choose(own,shelf,folder).key else { return false }
            return true
        }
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
    // The page has looked for a while before the touch. Anybody else waits a moment for iCloud's list here.
    func join(password: String?,_ own: Data?) async throws -> CloudSecret {
        await run { self.readers += 1; _ = self.shelf() }
        defer { queue.async { self.readers -= 1; self.rest() } }
        for _ in 0..<10 where await !run({ self.gathered || self.sight.folder() == nil }) { try await Task.sleep(for:.seconds(min(pace,0.2))) }
        return try await run { try self.joined(password,own) }
    }
    private func joined(_ password: String?,_ own: Data?) throws -> CloudSecret {
        guard let shelf = shelf(), let folder = sight.folder() else { throw Problem(CloudWords.off) }
        let tops = shelf.names.filter { CloudName.device(in:$0) != nil }.sorted(), waiting = late(folder,tops).count
        guard gathered else { throw Problem(waiting > 0 ? CloudWords.downloading : CloudWords.slow) }
        let found = choose(own,shelf,folder)
        func made(_ key: CloudKeys.Shared) throws -> CloudSecret { CloudSecret(password:key.password,salt:key.salt,key:try CloudFile.derive(key.password,salt:key.salt)) }
        let waits = { () -> Bool in if case .wait = found.key { return true }; return own == nil && waiting > 0 }() && looked < longest
        guard let typed = password.map(CardWords.edges) else {
            if waiting > 0, own == nil { throw Problem(CloudWords.downloading) }
            guard case .take(let key) = found.key else {
                if case .wait = found.key { throw Problem(CloudWords.downloading) }
                throw Problem(waiting > 0 ? CloudWords.downloading : CloudWords.late)
            }
            // Nobody typed it. That is only for the faces that were enrolled when it was trusted.
            guard try faces.mayTake(key.password) else { throw LockProblem.newFace }
            return try made(key)
        }
        if waits { throw Problem(waiting > 0 && own == nil ? CloudWords.notBrought(waiting) : CloudWords.downloading) }
        let words = [typed]+(madePassword(typed).flatMap { $0 == typed ? nil : [$0] } ?? [])
        // A key that a file proves, whichever it is, unless it was replaced since: that is the only reason to refuse one. iCloud
        // Keychain may not have it, so only its note tells. A note that never came may say so too.
        let files = tops.filter { own == nil || salt(folder,$0) != own }
        if let opens = words.lazy.compactMap({ self.open(folder,files,$0) }).first {
            let gone = replaced(opens.salt,opens.password,folder,found.past,key:{ opens.key })
            if gone == .no { faces.typed(opens.password); return opens }
            if gone == .late, looked < longest { throw Problem(CloudWords.downloading) }
            guard own == nil else { throw Problem(gone == .certain ? CloudWords.replaced : CloudWords.maybeReplaced) }
            let (_,unread,others) = opened(folder,tops,opens.password)
            var connects = false
            if case .take(let newer) = found.key { connects = (try? faces.mayTake(newer.password)) == true }
            throw OldKey(password:opens.password,certain:gone == .certain,others:others.count,newest:others.compactMap { stamp(folder.appendingPathComponent($0)).date }.max(),unread:unread,connects:connects)
        }
        if waiting > 0, looked < longest { throw Problem(CloudWords.downloading) }
        // Before the file that would prove it, only a key that iCloud Keychain has and that was not replaced is safe, on the person's
        // word. A file that is listed and did not come in all that time says no more than none, nor does one with a key that was
        // changed, whether or not this device could read the note about it.
        func changed(_ salt: Data) -> Bool { unread(salt,found.past) || (nexts[salt] ?? heard[salt]).map { followed($0,found.past,after:salt) != .no } == true }
        if found.files.allSatisfy({ salt(folder,$0).map(changed) ?? true }), let same = found.good.first(where:{ samePassword(typed,$0.password) }) {
            faces.typed(same.password)
            return try made(same)
        }
        if words.contains(where:{ wasReplaced($0,folder,found.past) }) { throw Problem(CloudWords.replaced) }
        if !found.files.isEmpty { throw Problem(CloudWords.wrong) }
        if found.past.any || own != nil { throw Problem(CloudWords.notProven) }
        throw Problem(found.good.isEmpty ? CloudWords.nothing : CloudWords.wrong)
    }
    // What the device files at the top hold that this key opens, for VaultVisit.oldItems, and those that could not be read. The
    // key goes with this call.
    func files(openedBy password: String) async -> (read: [News],unread: Unread) {
        await run { [self] in
            guard let folder = sight.folder() else { return ([],Unread()) }
            let (read,unread,_) = opened(folder,names(folder).filter { CloudName.device(in:$0) != nil }.sorted(),password)
            return (read,unread)
        }
    }
    // `others`: those that another key locks. A file that does not open and has the salt of one that does is damaged.
    private func opened(_ folder: URL,_ names: [String],_ password: String) -> (read: [News],unread: Unread,others: [String]) {
        var read: [News] = [], unread = Unread(), closed: [(name: String,salt: Data)] = [], salts: Set<Data> = []
        for name in names {
            guard late(folder,[name]).isEmpty else { unread.away += 1; continue }
            guard let data = try? readLimited(folder.appendingPathComponent(name)) else { unread.broken += 1; continue }
            guard let salt = CloudFile.salt(of:data) else {
                if data.starts(with:CloudFile.family), !data.starts(with:CloudFile.magic) { unread.newer += 1 } else { unread.broken += 1 }
                continue
            }
            guard let secret = open(folder,[name],password) else { closed.append((name,salt)); continue }
            salts.insert(salt)
            if case .json(let json) = CloudFile.open(data,key:secret.key), let news = try? News(json) { read.append(news) } else { unread.newer += 1 }
        }
        unread.broken += closed.filter { salts.contains($0.salt) }.count
        return (read,unread,closed.filter { !salts.contains($0.salt) }.map(\.name))
    }
    // A typed key that opens nothing that counts: whether it is one that was replaced, to say so.
    private func wasReplaced(_ password: String,_ folder: URL,_ past: Past) -> Bool {
        var tested: Set<Data> = []
        for (name,moved) in movedSalts.sorted(by:{ $0.key < $1.key }) where past.aside.contains(moved.salt) && tested.insert(moved.salt).inserted {
            if opens(folder,[name],password) { return true }
        }
        return past.notes.keys.contains { salt in replaced(salt,password,folder,past,key:{ try CloudFile.derive(password,salt:salt) }) == .certain && !past.aside.contains(salt) }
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
                case .downloading, .needsPassword, .asksPassword, .unproven, .missing: return (true,nil)
                }
            }
            if done { return answer }
            try await Task.sleep(for:.seconds(pace))
        }
        throw Problem(CloudWords.slow)
    }

    // MARK: Starting over

    // What became of the Recovery Key of a connected device, in a Start Over or in Change Recovery Key elsewhere.
    // `behind`: a Start Over set it aside, or a key that came after it. `waits`: something that was set aside is not here yet, so it
    // cannot tell. `next`: the salt of the key that another device changed it to, once that key is known to exist.
    // `named`: that salt also while nothing shows that the key exists.
    // `aside`: a Start Over set device files aside, here or on another device. `over`: the keys that it set aside, by a file or a note.
    struct Fate: Equatable, Sendable { var behind = false, waits = false, next: Data?, named: Data?, aside = false, over: Set<Data> = [] }
    // `before`: the keys this device had, by their salts
    func fate(of secret: CloudSecret,_ mine: Set<UUID>,before: Set<Data>) async -> Fate {
        await run { [self] in
            guard let folder = sight.folder() else { return Fate() }
            let past = pastNow(folder)
            // Its own note first, then the notes of those after it, as far as iCloud Keychain has their keys.
            var at: (salt: Data,password: String,key: Data?)? = (secret.salt,secret.password,secret.key), been: Set<Data> = [], late = false
            let shared = keys.load()
            while let now = at, been.insert(now.salt).inserted {
                at = nil
                if replaced(now.salt,now.password,folder,past,key:{ try now.key ?? CloudFile.derive(now.password,salt:now.salt) }) == .late,
                   past.notes[now.salt]?.contains(where:{ !$0.hasPrefix("Keys/") && sight.copy(folder.appendingPathComponent($0)) == .missing }) == true { late = true }
                if let next = nexts[now.salt] ?? heard[now.salt], let has = shared.first(where:{ $0.salt == next }) { at = (next,has.password,nil) }
            }
            // Its key was changed to one that is nowhere, and a device file here has a newer key that this device never had: it
            // may be a later one, and the person types it. A device with that key takes this one for an old one, see below.
            let foreign = past.tops.subtracting(before).subtracting(past.aside).contains { CloudFile.isOlder(secret.salt,than:$0) }
            let named = (nexts[secret.salt] ?? heard[secret.salt]).flatMap { $0 != secret.salt ? $0 : nil }, next = named.flatMap { followed($0,past,after:secret.salt) != .no || foreign ? $0 : nil }
            let behind = isBehind(secret.salt,past)
            // Its own file there says it for certain, so that one is waited for as long as it takes. The others for a while.
            let waits = !behind && (!past.late.isDisjoint(with:mine) || (late || !past.late.isEmpty && !chain(secret.salt).isEmpty) && looked < longest)
            return Fate(behind:behind,waits:waits,next:next,named:named,aside:!past.aside.isEmpty || !past.late.isEmpty,over:past.aside.union(past.noted))
        }
    }
    private func pastNow(_ folder: URL) -> Past {
        past(folder,Set(names(folder).filter { CloudName.device(in:$0) != nil }.compactMap { salt(folder,$0) }),keys.load())
    }
    private func isBehind(_ own: Data,_ past: Past) -> Bool { past.aside.contains(own) || !chain(own).isDisjoint(with:past.aside) }
    // Which of these keys, that lock files this device cannot open, were replaced: their devices have to take the new one, and
    // nobody is asked to take theirs. `late`: something that would tell is not here yet, see overdue. `earlier`: the keys that this
    // device had, which open notes too.
    func replaced(among salts: Set<Data>,_ earlier: [CloudSecret]) async -> (salts: Set<Data>,late: Bool) {
        await run { [self] in
            guard !salts.isEmpty, let folder = sight.folder() else { return ([],false) }
            let past = pastNow(folder), shared = keys.load()
            var late = !past.late.isEmpty, gone: Set<Data> = []
            for salt in salts {
                if past.aside.contains(salt) || past.noted.contains(salt) { gone.insert(salt); continue }
                // Without the key the note cannot be read. That there is one says that a person changed this key.
                let had = earlier.first { $0.salt == salt }
                guard let password = had?.password ?? shared.first(where:{ $0.salt == salt })?.password else { if past.notes[salt] != nil { gone.insert(salt) }; continue }
                switch replaced(salt,password,folder,past,key:{ try had?.key ?? CloudFile.derive(password,salt:salt) }) {
                case .certain, .inferred: gone.insert(salt)
                case .late: late = true
                case .no: break
                }
            }
            return (gone,late)
        }
    }
    // The device files that could not go back after a Start Over that did not finish, see putBack.
    func leftFiles() async -> [UUID:[String]] { await run { [self] in sight.folder().map { pastNow($0).left } ?? [:] } }
    // The pictures in the folders of a Start Over, also in those that were set aside, by their IDs, each with its place. Only one
    // that an item still names, and that is not at the top, is ever read from there: its device may be gone.
    // The same one can lie in several: each place is tried, since iCloud may never bring one of them.
    func leftPhotos() async -> [UUID:[String]] { await run { [self] in sight.folder().map(leftPhotos) ?? [:] } }
    private func leftPhotos(_ folder: URL) -> [UUID:[String]] {
        var names = listed.filter { CloudName.inFolder($0) != nil }
        for top in (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [] where top.hasPrefix(CloudName.notBackPrefix) || top.hasPrefix(CloudName.asidePrefix) {
            for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent(top+"/Photos").path)) ?? [] { names.insert(CloudName.plain(top+"/Photos/"+name)) }
        }
        return names.sorted().reduce(into:[:]) { all,name in
            if let id = CloudName.inFolder(name).flatMap({ CloudName.photo(in:$0.rest) }) { all[id,default:[]].append(name) }
        }
    }
    // Every place where iCloud has a picture or file, by its ID, in the order in which they are tried: its own at the top, the
    // doubles beside it that iCloud made of a second file with that name, such as "<ID> 2", and the folders of a Start Over.
    func photoPlaces() async -> [UUID:[String]] {
        await run { [self] in
            guard let folder = sight.folder() else { return [:] }
            let tops = names(folder).sorted().reduce(into:[UUID:[String]]()) { if let id = CloudName.photo(in:$1) { $0[id,default:[]].append($1) } }
            return tops.merging(leftPhotos(folder)) { $0+$1 }
        }
    }
    // Whether what would tell of these keys, or these files themselves, had all the time that it gets. A lock does not begin it anew: many visits are shorter.
    func overdue(_ awaited: Set<Data>) async -> Bool {
        await run { [self] in
            since = awaited.reduce(into:[:]) { $0[$1] = since[$1] ?? total }
            return since.values.allSatisfy { total-$0 >= longest }
        }
    }
    // Whether iCloud gave its whole list and had a moment to change it.
    func hasLooked() async -> Bool { await run { self.gathered && self.looked >= self.patience } }
    // Only after iCloud gave its whole list, and while a device file is not here only after `longest`: it may never come, and this
    // is the way out then. What becomes of that one, see settingAside.
    // The device files go first, so that a device of the old Recovery Key misses its own file before it misses a photo.
    // The new Recovery Key is made before anything moves, so nothing can fail after it. Whoever asked for it keeps the key in the
    // vault, or calls undoStartOver: never neither, or every device waits for a key that nobody has. `pass`: once it ended,
    // nothing is begun, and nothing is waited for.
    func startOver(while pass: StepPass) async throws -> CloudSecret {
        await run { self.readers += 1 }
        defer { queue.async { self.readers -= 1; self.rest() } }
        for _ in 0..<30 {
            let made = try await run { [self] () -> CloudSecret? in
                guard pass.holds else { throw LockProblem.canceled }
                guard let shelf = shelf(), let folder = sight.folder() else { throw Problem(CloudWords.off) }
                guard shelf.complete, late(folder,shelf.names.filter { CloudName.device(in:$0) != nil }).isEmpty || looked >= longest else { return nil }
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
            guard let data = try? readLimited(url), case .json(let json) = CloudFile.open(data,key:secret.key), let next = json.fields?["next"]?.data, next.count == 32, next != secret.salt else { return known }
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
    // The one exception: a note that names its own key, which up to version 1.6.3 could write when the key was changed during a
    // visit. Nobody can follow it, and it would hide the change for good. The true one changes places with it in one step, and
    // back when another device's was there after all.
    func noteNext(_ old: CloudSecret,_ next: Data) async throws -> KeyNote {
        guard next != old.salt else { return await note(after:old) }
        let data = try CloudFile.seal(.object(["next":.data(next)]),old), name = CloudName.keyNote(old.salt)
        try await run { [self] in
            guard let folder = sight.folder() else { throw Problem(CloudWords.off) }
            let url = folder.appendingPathComponent(name), manager = FileManager.default
            if sight.copy(url) == .missing, listed.contains(name) { sight.fetch(url); return }
            func names(itself file: URL) -> Bool { if let data = try? readLimited(file), case .json(let json) = CloudFile.open(data,key:old.key) { return json.fields?["next"]?.data == old.salt } else { return false } }
            let doubles = doubles(folder,name)
            if !doubles.isEmpty, sight.copy(url) == .older || !names(itself:url) { for double in doubles { sight.fetch(folder.appendingPathComponent(double)) }; return }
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
                guard errno == EEXIST else { throw Problem("The note for your other devices could not be written.") }
                guard sight.copy(url) != .older, names(itself:url), renamex_np(new.path,url.path,UInt32(RENAME_SWAP)) == 0 else { return }
                if !names(itself:new) { _ = renamex_np(new.path,url.path,UInt32(RENAME_SWAP)) }
                return
            }
        }
        return await note(after:old)
    }
    #if TESTING
    var beforeNote: (@Sendable (URL) -> Void)?      // another device writes its note between the look and the write, see T-478
    #endif
    // This device's own key was replaced by one that another device changed the same key to first, see CloudRound.visitCloud.
    // Remembered like a note, so the page that asks for that key counts the files that it locks.
    // It is no note, so it never says that this device was left behind. nil: nothing won over it, or not anymore.
    func follows(_ own: Data,_ next: Data?) async { await run { self.leads = next.map { [own:$0] } ?? [:] } }
    // A Recovery Key that came after this one through iCloud Keychain, and may be taken without typing: only when the one
    // before it could be, so the faces that were trusted for that one are trusted for this one too. The last one that the notes
    // lead to, in one step. One that was replaced itself, by a key that is not here, is not taken: the person is asked.
    func taking(after old: CloudSecret,_ next: Data,_ earlier: [CloudSecret]) async throws -> CloudSecret? {
        try await run { [self] in
            guard let folder = sight.folder(), (try? faces.mayTake(old.password)) == true else { return nil }
            guard let found = last(next,after:old.salt,folder,pastNow(folder),earlier) else { return nil }
            let secret = CloudSecret(password:found.password,salt:found.salt,key:try CloudFile.derive(found.password,salt:found.salt))
            faces.typed(secret.password)
            return secret
        }
    }
    // The last key that the notes lead to from this one, as far as iCloud Keychain has them. nil: that one is not here.
    // `earlier`: the keys that this device had. They open notes on the way, and none of them is the last one.
    private func last(_ next: Data,after old: Data,_ folder: URL,_ past: Past,_ earlier: [CloudSecret]) -> CloudKeys.Shared? {
        let shared = keys.load()
        var at = next, been: Set = [old], last: CloudKeys.Shared?
        while been.insert(at).inserted {
            let key = shared.first { $0.salt == at }, had = earlier.first { $0.salt == at }
            guard let password = had?.password ?? key?.password else { last = nil; break }
            let gone = replaced(at,password,folder,past,key:{ try had?.key ?? CloudFile.derive(password,salt:at) })
            last = gone == .no && had == nil ? key : nil
            guard gone != .no, let after = nexts[at] ?? heard[at] else { break }
            at = after
        }
        return last
    }
    // The Recovery Keys that came after this one, as far as the notes that this device could open say.
    private func chain(_ own: Data) -> Set<Data> {
        var all: Set<Data> = [], at = own
        while let next = nexts[at] ?? heard[at], next != own, all.insert(next).inserted { at = next }
        return all
    }
    // What the note about `old` names, a key of another device. `over`: a Start Over set it or one after it aside since, or it leads
    // to one of `made`, the keys of this device, so that it takes the place of nothing anymore. `used`: a device file that is here has it or
    // one after it, and no other device goes on with `own`, the key of this one. Not while the notes break off at a key whose note
    // cannot be read: that one was changed, and nobody is asked for a key that was, or that this device can have gone past.
    // One that turned iCloud off there does not, as its file says. A file that cannot be read counts as one that does, and so does
    // one of which iCloud has a newer one: the device may be on again.
    // `others` are not such a device: this one by all its names, and those that were removed.
    func named(_ salt: Data,after old: Data,_ own: CloudSecret,_ made: Set<Data>,_ others: Set<UUID>,_ earlier: [CloudSecret]) async -> (over: Bool,used: Bool) {
        await run { [self] in
            guard let folder = sight.folder() else { return (false,false) }
            let past = pastNow(folder); _ = last(salt,after:old,folder,past,earlier)       // it reads the notes on the way
            let followed = names(folder).contains { name in
                guard let device = CloudName.device(in:name), !others.contains(device), self.salt(folder,name) == own.salt else { return false }
                let url = folder.appendingPathComponent(name)
                guard sight.copy(url) != .older, let data = try? readLimited(url), case .json(let json) = CloudFile.open(data,key:own.key) else { return true }
                return json.fields?["off"] != .bool(true)
            }
            let line = chain(salt).union([salt])
            return (isBehind(salt,past) || !line.isDisjoint(with:made),!followed && !line.isDisjoint(with:past.tops) && !line.contains { unread($0,past) })
        }
    }
    // The notes about changed keys that are here, each as it is now: the same that `past` reads, also in the folders of a Start Over.
    func notes() async -> [String:Stamp] {
        await run { [self] in
            guard let folder = sight.folder() else { return [:] }
            func inside(_ path: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent(path).path)) ?? [] }
            var all = listed.filter { (CloudName.inFolder($0)?.rest ?? $0).hasPrefix("Keys/") }
            for part in ["Keys/"]+inside("").filter({ $0.hasPrefix(CloudName.asidePrefix) || $0.hasPrefix(CloudName.notBackPrefix) }).map({ $0+"/Keys/" }) {
                for name in inside(part) { all.insert(CloudName.plain(part+name)) }
            }
            return all.reduce(into:[:]) { found,name in
                let url = folder.appendingPathComponent(name), copy = sight.copy(url)
                if copy == .missing || copy == .older { sight.fetch(url) }          // nothing else may ask for one that is named later
                if copy != .missing { found[name] = stamp(url) }
            }
        }
    }

    // MARK: Deleting the iCloud copy

    // Everything in the app's folder in iCloud, also what a Start Over set aside and what this version does not know. Only
    // for Delete the iCloud Copy, after this device turned iCloud off. What a Start Over could not put back goes first, so that
    // no device finds its own file there and writes it again. Then the device files, so that a device that comes back while
    // this runs finds no file of any device and stops, see CloudRound.visitCloud. Then the daily copies and notes, the
    // folders set aside, and the pictures and files last. When the first of these cannot go, nothing after it is erased
    // (Erased.stopped). Throws only when the folder cannot be reached, before anything.
    func eraseAll() async throws -> Erased {
        try await run { [self] in
            guard let folder = sight.folder() else { throw Problem(CloudWords.unreachable) }
            let manager = FileManager.default
            var tops = Set((try? manager.contentsOfDirectory(atPath:folder.path)) ?? [])
            // A name that iCloud lists and that is not in the folder yet is tried too.
            for name in listed { if let top = name.split(separator:"/").first { tops.insert(String(top)) } }
            func rank(_ top: String) -> Int {
                let plain = CloudName.plain(top)
                return plain.hasPrefix(CloudName.notBackPrefix) ? -1 : CloudName.device(in:plain) != nil ? 0 : ["History","Keys"].contains(plain) ? 1 : plain.hasPrefix(CloudName.asidePrefix) ? 2 : plain == "Photos" ? 4 : 3
            }
            var erased = Erased()
            for top in tops.sorted(by:{ (rank($0),$0) < (rank($1),$1) }) where !erased.stopped {
                let url = folder.appendingPathComponent(top), plain = CloudName.plain(top)
                guard manager.fileExists(atPath:url.path) else { continue }
                #if TESTING
                erasing?(plain)
                #endif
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
                if !whole, rank(top) < 0 { erased.stopped = true }
            }
            listed = []
            erased.left = ((try? manager.contentsOfDirectory(atPath:folder.path)) ?? []).count
            return erased
        }
    }
    #if TESTING
    var erasing: (@Sendable (String) -> Void)?      // told what is erased next, see T-713
    #endif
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
    // there was nothing to set aside. Except for a device file that iCloud has not brought: it goes along when the system can move
    // it, and stays otherwise. When it comes later its key was set aside with the other files, so it has no say, see replaced.
    private func settingAside(_ folder: URL) throws -> String? {
        let manager = FileManager.default
        let tops = ((try? manager.contentsOfDirectory(atPath:folder.path)) ?? []).filter { CloudName.device(in:CloudName.plain($0)) != nil }.sorted()+["History","Keys","Photos"].filter { manager.fileExists(atPath:folder.appendingPathComponent($0).path) }
        guard !tops.isEmpty else { return nil }
        var name = CloudName.aside(Date()), n = 2
        while manager.fileExists(atPath:folder.appendingPathComponent(name).path) { name = CloudName.aside(Date())+" \(n)"; n += 1 }
        let aside = folder.appendingPathComponent(name,isDirectory:true)
        try manager.createDirectory(at:aside,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let away = Set(tops.filter { CloudName.device(in:CloudName.plain($0)) != nil && sight.copy(folder.appendingPathComponent($0)) == .missing })
        do {
            for top in tops { do { try sight.move(folder.appendingPathComponent(top),aside.appendingPathComponent(top)) } catch { if !away.contains(top) { throw error } } }
        } catch {
            throw putBack(folder,name) ?? Problem(CloudWords.notAside) as Error
        }
        // What iCloud listed there a moment ago is in the folder now.
        listed = listed.filter { CloudName.device(in:$0) == nil && CloudName.photo(in:$0) == nil && CloudName.copy(in:$0) == nil && !$0.hasPrefix("Keys/") }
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
