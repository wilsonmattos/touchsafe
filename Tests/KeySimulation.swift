import CryptoKit
import Foundation

// Random runs about the Recovery Key: several devices with real vault folders and the code of the app, and between them an
// iCloud that brings files late, one by one and in any order, also those that a Start Over moved together. Devices change
// the key, start over, turn iCloud off, get lost, and the app ends in the middle. In the end everything arrives, a person
// does on each device what its page says, and then every device must be together on one key that was never replaced.
// After every step no device may have connected with a key that was certainly replaced, and no person may be refused a key that
// opens a file at the top: it connects, or it gives the items that it opens. Some runs have wrong clocks, and some wait as the
// app does. Tests/Simulation.swift is about the items themselves. A run follows from its seed, except for the timing of threads.
//
// It never does, so it cannot see: Delete the iCloud Copy, Remove of a device that is still in use, an app that is killed
// between two moves of files (a move that fails and is not put back stands for it), another Apple Account, and full storage.

final class KeySimulation {
    // iCloud itself. A file keeps its identity when it is moved or changed, as there.
    private struct File { var path: String, data: Data }
    private var files: [Int:File] = [:], made = 0
    private var ring: [CloudKeys.Shared] = []           // iCloud Keychain of the account

    private final class Device {
        let number: Int, sky: Sky, chain = Chain(), faces = Faces(), keychain: Bool
        let vault: DemoDevice, waits: Bool, ahead: TimeInterval
        let used: Used, trail: Trail
        // The keys that this vault ever had, in their order: also one that it had for a moment only.
        final class Trail: @unchecked Sendable {
            private let lock = NSLock()
            weak var vault: DemoDevice?
            private var all: [Data] = []
            func written() { if let salt = (try? vault?.saved())?.own.secret?.salt { lock.withLock { if all.last != salt { all.append(salt) } } } }
            func take() -> [Data] { lock.withLock { defer { all = all.suffix(1) }; return all } }
        }
        final class Used { var last: Data? }
        var known: [Int:File] = [:], alive = true
        var box: CloudBox!, visit: (any VaultSession)!
        // `waits`: it waits as the app does, on a clock on which each look is three seconds later. `ahead`: its clock is wrong.
        init(_ number: Int,keychain: Bool,waits: Bool,ahead: TimeInterval) throws { (self.number,self.keychain,self.waits,self.ahead) = (number,keychain,waits,ahead); sky = try Sky()
            let trail = Trail(); self.trail = trail; used = Used()
            vault = try DemoDevice(reached:{ if $0 == .vaultWritten { trail.written() } }); trail.vault = vault
        }
        private let ticks = Ticks()
        private final class Ticks: @unchecked Sendable {
            private let lock = NSLock()
            private var n = 0
            func next() -> TimeInterval { lock.withLock { n += 1; return TimeInterval(n*3) } }
        }
        // A start of the app: nothing that was only in memory is left.
        func start() async throws {
            await box?.leave()
            sky.writesLeft = nil; sky.moves = nil
            // A changed face: the person opened the vault with the Access PIN. That trusts the face for this vault, not for the key.
            if let record = faces.record { faces.record!.vault = record.vault == faces.now ? record.vault : faces.now }
            box = CloudBox(sight:sky.sight(),keys:chain.keys,faces:faces.guarded,clock:{ [ticks] in ticks.next() },pace:0.001,patience:waits ? 10 : 0)
            let vault = vault
            let service = DeviceVaultService(folder:vault.folder,check:DeviceCheck(name:{ "Face ID" },person:{ _ in { file in
                guard FileManager.default.fileExists(atPath:file.path) else { return (nil,DemoDevice.blank,vault.key) }
                let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),vault.key)
            } },passcode:{ _ in }),clock:{ vault.now },note:NoteKeeper(read:{ vault.note },write:{ vault.note = $0 },remove:{ vault.note = nil }),cloud:box)
            visit = try await service.open("test")
        }
    }
    private var dice: Dice, devices: [Device] = [], secrets: [CloudSecret] = [], words = 0
    private var gone: Set<String> = []          // the titles of what a person deleted somewhere
    private var saved: [CloudSecret] = []       // the keys that some device kept, so a person can have written them down
    private var waits = false, clocks = false, writesDown = false, twice = false, missed = false
    private(set) var log: [String] = [], counts: [String:Int] = [:]
    private init(_ seed: UInt64) { dice = Dice(seed) }

    static func run(_ seed: UInt64) async -> (wrong: Wrong?,log: [String],counts: [String:Int]) {
        let run = KeySimulation(seed)
        var wrong: Wrong?
        do { try await run.all() } catch let found as Wrong { wrong = found } catch { wrong = Wrong(check:"refused",message:error.localizedDescription) }
        if wrong != nil { await run.tell() }
        for each in run.devices { await each.box?.leave(); try? FileManager.default.removeItem(at:each.sky.url); try? FileManager.default.removeItem(at:each.vault.folder.url) }
        return (wrong,run.log,run.counts)
    }
    private func say(_ d: Device?,_ text: String) { log.append((d.map { "device \($0.number): " } ?? "")+text) }
    private func count(_ what: String) { counts[what,default:0] += 1 }
    private func name(_ salt: Data?) -> String { salt.flatMap { salt in secrets.firstIndex { $0.salt == salt } }.map { "K\($0)" } ?? "no key" }

    // For whoever reads a failing run: what iCloud holds, with the key of each file, and which key each device has.
    private func tell() async {
        for file in files.values.sorted(by:{ $0.path < $1.path }) where !file.path.contains("Photos/") && !file.path.contains("History/") {
            var next = ""
            if file.path.contains("Keys/") { for key in secrets { if case .json(let json) = CloudFile.open(file.data,key:key.key) { next = name(key.salt)+" -> "+name(json.fields?["next"]?.data) } } }
            say(nil,"  iCloud: \(file.path.prefix(60)) \(next.isEmpty ? name(CloudFile.salt(of:file.data)) : next)")
        }
        say(nil,"  Keychain: \(ring.map { name($0.salt) }), by age: \(secrets.sorted { CloudFile.isOlder($0.salt,than:$1.salt) }.map { name($0.salt) })")
        for d in devices { guard let own = try? d.vault.saved() else { continue }; say(d,"  \(d.alive ? "" : "lost, ")\(own.device.uuidString.prefix(8)) has \(name(own.own.secret?.salt)), before \(own.own.earlierSecrets.map { name($0.salt) }), changed \(own.own.changedFrom.map { name($0) }), in iCloud \(own.own.inCloud)") }
    }

    // MARK: iCloud

    private func local(_ d: Device) throws -> [String:Data] {
        var all: [String:Data] = [:]
        for name in (try FileManager.default.subpathsOfDirectory(atPath:d.sky.url.path)).sorted() {
            var folder: ObjCBool = false
            let url = d.sky.url.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:url.path,isDirectory:&folder), !folder.boolValue { all[name] = try Data(contentsOf:url) }
        }
        return all
    }
    private func add(_ path: String,_ data: Data) -> Int {
        if let there = files.sorted(by:{ $0.key < $1.key }).first(where:{ $0.value.path == path }) {
            // The first note stays, and the other one becomes its double. Every other file has one writer, and its last word counts.
            if there.value.data == data { return there.key }
            guard path.contains("Keys/") else { files[there.key]!.data = data; return there.key }
            made += 1; files[made] = File(path:free(path),data:data); return made
        }
        made += 1; files[made] = File(path:path,data:data); return made
    }
    private func free(_ path: String) -> String { var n = 2; while files.values.contains(where:{ $0.path == path+" \(n)" }) { n += 1 }; return path+" \(n)" }
    private func send(_ d: Device) throws {
        var now = try local(d), next: [Int:File] = [:]
        let taken = Set(d.known.values.map(\.path))
        for (id,old) in d.known.sorted(by:{ $0.key < $1.key }) {
            if let data = now[old.path] {
                now[old.path] = nil
                if data != old.data {
                    if files[id]?.path == old.path || files[id] != nil && dice.chance(50) { files[id]!.data = data }     // it was moved elsewhere meanwhile: the change goes with it, or stays at the old place
                    else { let new = add(old.path,data); next[new] = files[new]; continue }
                }
                next[id] = File(path:old.path,data:data)
            } else if let to = now.keys.sorted().first(where:{ !taken.contains($0) && now[$0] == old.data && ($0 as NSString).lastPathComponent == (old.path as NSString).lastPathComponent }) {
                now[to] = nil
                if files[id] == nil { let new = add(to,old.data); next[new] = files[new]; continue }
                if let there = files.first(where:{ $0.key != id && $0.value.path == to }) {
                    if there.value.data == files[id]!.data { files[id] = nil; next[there.key] = there.value; continue }
                    files[id]!.path = free(to)
                } else { files[id]!.path = to }
                next[id] = File(path:to,data:old.data)
            } else { files[id] = nil }
        }
        for path in now.keys.sorted() { let id = add(path,now[path]!); if next[id] == nil { next[id] = File(path:path,data:now[path]!) } }
        d.known = next
    }
    // Some of what is new arrives, each file for itself, or all of it.
    private func bring(_ d: Device,all: Bool = false) throws {
        let manager = FileManager.default
        func url(_ path: String) -> URL { d.sky.url.appendingPathComponent(path) }
        func clear(_ path: String) {
            try? manager.removeItem(at:url(path)); d.sky.late.remove(path)
            let folder = url(path).deletingLastPathComponent()
            if folder.path.count > d.sky.url.path.count { rmdir(folder.path); if folder.deletingLastPathComponent().path.count > d.sky.url.path.count { rmdir(folder.deletingLastPathComponent().path) } }
        }
        if all { d.sky.late = [] } else { d.sky.late = d.sky.late.filter { _ in dice.chance(50) } }
        var changes: [(Int,File)] = []
        for id in Set(files.keys).union(d.known.keys).sorted() {
            let (now,old) = (files[id],d.known[id])
            guard now?.path != old?.path || now?.data != old?.data, all || dice.chance(60) else { continue }
            if let old { clear(old.path); d.known[id] = nil }
            if let now { changes.append((id,now)) }
        }
        for (id,now) in changes {
            // The place can still be taken by one that is to be moved away, and that has not arrived.
            if let other = d.known.first(where:{ $0.value.path == now.path }) { clear(now.path); d.known[other.key] = nil }
            try manager.createDirectory(at:url(now.path).deletingLastPathComponent(),withIntermediateDirectories:true)
            try now.data.write(to:url(now.path)); d.known[id] = now
            if !all, dice.chance(15) { d.sky.late.insert(now.path) }
        }
    }
    private func carry(_ d: Device,all: Bool = false) async throws {
        try send(d); try bring(d,all:all)
        if d.keychain {
            for key in d.chain.all where !ring.contains(key) { ring.append(key) }
            for key in ring where !d.chain.all.contains(key) && (all || dice.chance(50)) { d.chain.all.append(key) }
        }
        try await Task.sleep(for:.milliseconds(12))             // until the list that the app gets is made again
    }

    // MARK: What happens on one device

    private func finding(_ d: Device,_ own: Data?) async -> CloudFinding {
        // With waits the page is read when it says nothing new for a while: two minutes pass in 40 looks.
        let waits = d.waits
        let reader = Task { () -> CloudFinding in
            var last = CloudFinding.looking
            for await each in d.box.search(own) { last = each; if !waits, each != .looking { break } }
            return last
        }
        let end = Task { try? await Task.sleep(for:.milliseconds(waits ? 400 : 250)); reader.cancel() }
        defer { end.cancel() }
        return await reader.value
    }
    private func save(_ d: Device) async throws {
        words += 1
        _ = try await d.visit.save(demoCard("Item \(words)"),adding:[demoPhoto("item \(words)",size:300)])
        say(d,"saves item \(words)"); count("an item saved")
    }
    private func key(_ d: Device) async -> CloudSecret? { let password = await d.visit.backupPassword(); return secrets.first { $0.password == password } }
    private func note(_ made: CloudSecret) { if !secrets.contains(made) { secrets.append(made) } }
    private func kept(_ key: CloudSecret) { note(key); if !saved.contains(key) { saved.append(key) } }
    private func made(on d: Device) { CloudFile.clock = { Date().addingTimeInterval(d.ahead) } }
    // What this device can see of a key, worked out here once more and apart from the app: whether it opens a device file at
    // the top, and whether it was replaced: for certain, by every note there is, or probably, by the notes this device can read.
    // Files that are listed and not here count for neither.
    private func judged(_ key: CloudSecret,_ d: Device) throws -> (opens: Bool,replaced: Bool,probably: Bool,late: Bool) {
        let seen = try local(d).filter { !d.sky.late.contains($0.key) }
        func file(_ path: String) -> (folder: String,name: String) { let parts = path.split(separator:"/").map(String.init); return parts.count > 1 && (parts[0].hasPrefix(CloudName.asidePrefix) || parts[0].hasPrefix(CloudName.notBackPrefix)) ? (parts[0],parts.dropFirst().joined(separator:"/")) : ("",path) }
        var aside: Set<Data> = [], exist = Set(d.chain.all.map(\.salt)), after: [Data:[Data]] = [:], opens = false, tops: Set<Data> = []
        let reads = exist.union([key.salt]).union(try d.vault.saved().own.earlierSecrets.map(\.salt))
        for (path,data) in seen {
            let (folder,name) = file(path)
            if CloudName.device(in:name) != nil, let salt = CloudFile.salt(of:data) {
                exist.insert(salt); if folder.hasPrefix(CloudName.asidePrefix) { aside.insert(salt) }
                if folder.isEmpty { tops.insert(salt); if salt == key.salt { opens = true } }
            } else if let salt = CloudName.keyNote(in:name), let old = secrets.first(where:{ $0.salt == salt }), case .json(let json) = CloudFile.open(data,key:old.key), let next = json.fields?["next"]?.data { after[salt,default:[]].append(next) }
        }
        var been: Set = [key.salt], open = after[key.salt] ?? [], replaced = aside.contains(key.salt)
        while let next = open.popLast() { if been.insert(next).inserted { if exist.contains(next) { replaced = true }; open += after[next] ?? [] } }
        var line = [key.salt]
        while let next = reads.contains(line.last!) ? after[line.last!]?.first : nil, !line.contains(next) { line.append(next) }
        let end = line.last!, noted = seen.keys.contains { CloudName.keyNote(in:file($0).name) == end }
        let probably = line.count > 1 && !exist.contains(end) && noted && !tops.subtracting(line).subtracting(aside).isEmpty
        return (opens,replaced,probably,!d.sky.late.isEmpty)
    }
    // After every step: each key that the vault took since the last look, also one that it left again.
    private func judgeUse(_ d: Device,_ what: String) throws {
        for salt in d.trail.take() where salt != d.used.last {
            d.used.last = salt
            guard let key = secrets.first(where:{ $0.salt == salt }) else { throw Wrong(check:"a key from nowhere",message:"device \(d.number), \(what)") }
            let now = try judged(key,d)
            if now.replaced || now.probably { throw Wrong(check:"a replaced key is taken",message:"device \(d.number), \(what): \(name(salt)), \(now.replaced ? "for certain" : "probably")") }
        }
    }
    private func sync(_ d: Device) async throws { _ = await d.visit.sync(); try judgeUse(d,"a visit to iCloud") }
    // What Get My Items has to bring, worked out here once more: the list of all files at the top that this key opens, without
    // what this device has any record of.
    private func missing(_ key: CloudSecret,_ d: Device) throws -> [String] {
        var all: VaultBody?
        for (path,data) in try local(d).sorted(by:{ $0.key < $1.key }) where CloudName.device(in:path) != nil && !d.sky.late.contains(path) {
            if case .json(let json) = CloudFile.open(data,key:key.key) { let body = try News(json).body; all = all?.joined(body) ?? body }
        }
        let mine = try d.vault.saved()
        return (all?.list ?? []).filter { mine.record($0.id) == nil }.map(\.title).sorted()
    }
    private func delete(_ d: Device) async throws {
        guard let item = dice.pick(await d.visit.items().sorted { $0.title < $1.title }) else { return }
        _ = try await d.visit.change(.delete(item)); gone.insert(item.title); say(d,"deletes \(item.title)"); count("an item deleted")
        if dice.chance(40), let thing = await d.visit.trash().things.first(where:{ $0.title == item.title }) { _ = try await d.visit.change(.forGood(thing)); count("an item deleted for good") }
    }
    private func change(_ d: Device) async throws {
        let status = await d.visit.cloud()
        guard status.on, !status.leftBehind, status.older == nil else { return }
        made(on:d); let new = try await d.box.newKey(); kept(new)
        try await d.visit.changeKey(new); say(d,"changes the key to \(name(new.salt))"); count("a key changed")
        if dice.chance(40) {
            let n = dice.below(5); d.sky.writesLeft = n; try await sync(d); say(d,"  … and the app ends after \(n) writes"); count("the app ended while the key changed")
            try await d.start()
        }
    }
    // The page that connects, as a person reads it. `wise`: this person takes the newest key that a connected device shows.
    // `typing`: this person types that one first.
    private func answer(_ d: Device,wise: Bool,typing: CloudSecret? = nil) async throws {
        let status = await d.visit.cloud(), own = status.older?.own
        if status.on, own == nil { return }
        let page = await finding(d,own)
        // What the person types may be refused only for a reason.
        func fair(_ typed: CloudSecret?,_ said: String) async throws {
            guard let typed, page != .looking, !said.hasPrefix("iCloud") else { return }
            let mine = await key(d), now = try judged(typed,d)
            if now.opens, !now.late, own == nil || typed != mine && !now.replaced { throw Wrong(check:"a key that works was refused",message:"device \(d.number), \(name(typed.salt)): \(said)") }
        }
        func connect(_ typed: CloudSecret?) async throws -> Bool {
            do {
                let secret = try await d.box.join(password:typed?.password,own), now = try judged(secret,d); kept(secret)
                if now.replaced || now.probably { throw Wrong(check:"a replaced key connects",message:"device \(d.number) with \(name(secret.salt)), \(typed == nil ? "by itself" : "typed")") }
                _ = try await d.visit.connect(secret)
                say(d,"connects with \(name(secret.salt)), \(typed == nil ? "one touch" : "typed")"); count(typed == nil ? "connected with one touch" : "connected with a typed key"); return true
            } catch let wrong as Wrong { throw wrong } catch let old as OldKey {
                let want = try missing(typed!,d), before = await d.visit.items().map(\.title), said = try? await d.visit.oldItems(old,without:true,while:StepPass())
                let after = await d.visit.items().map(\.title).sorted(), on = await d.visit.cloud().on
                if said == nil || on || after != (before+want).sorted() || said!.items.sorted() != want { throw Wrong(check:"Get My Items",message:"device \(d.number): on \(on), had \(before.sorted()), has \(after), should have brought \(want), says \(said?.items ?? ["nothing"])") }
                say(d,"gets \(said!.items.count) items with \(name(typed?.salt)), which was \(old.certain ? "" : "probably ")replaced"); count("Get My Items"); return false
            } catch { try await fair(typed,error.localizedDescription); say(d,"  \(typed.map { name($0.salt) } ?? "one touch"): \(error.localizedDescription.prefix(50))"); return false }
        }
        // What the connected devices show, those first that wait for nothing.
        var shown: [CloudSecret] = []
        for other in devices where other !== d && other.alive {
            let theirs = await other.visit.cloud()
            if theirs.on, !theirs.otherAccount, let key = await key(other), !shown.contains(key) { if theirs.leftBehind || theirs.keyChanged || theirs.older != nil { shown.append(key) } else { shown.insert(key,at:0) } }
        }
        // Some type a key that they wrote down long ago, also where one touch would do.
        let old = typing ?? (!wise && dice.chance(own == nil ? 60 : 30) ? dice.pick(saved) : nil)
        if let old { shown.insert(old,at:0) }
        say(d,"page says \(page)\(status.leftBehind ? ", left behind" : status.foreign ? ", another iCloud" : status.keyChanged ? ", key changed" : own != nil ? ", older" : "")")
        switch page {
        case .ready:
            if own == nil, let old, try await connect(old) { return }
            if try await connect(nil) { return }
        case .needsPassword, .asksPassword, .unproven, .missing:
            if own == nil, wise, writesDown { shown += saved.reversed().filter { !shown.contains($0) } }
            for key in shown { if try await connect(key) { return } }
            if own == nil, wise || dice.chance(40) { try await startOver(d); return }
        case .nothing:
            made(on:d)
            guard own == nil, wise || dice.chance(50), let turned = try await d.box.turnOn() else { return }
            kept(turned.secret); _ = try await d.visit.connect(turned.secret); say(d,"turns iCloud on with \(turned.made ? "the new " : "")\(name(turned.secret.salt))"); count("a new copy begun")
            return
        case .looking, .downloading, .off: return
        }
        // Nobody has it: the ways out that the page names.
        if wise, own != nil, !status.leftBehind { try await removeLost(d) }
        if status.leftBehind || status.keyChanged || status.foreign, wise || dice.chance(20) { try await d.visit.disconnect(); say(d,"turns iCloud off, as the page says"); count("the way out of a device left behind") }
    }
    private func removeLost(_ d: Device) async throws {
        var here = Set<UUID>(); for each in devices where each.alive { here.insert(try each.vault.saved().device) }
        for other in await d.visit.devices() where !other.isThis && !here.contains(other.id) { try await d.visit.remove(device:other.id); say(d,"removes a lost device"); count("a lost device removed") }
    }
    private func startOver(_ d: Device) async throws {
        let how = dice.below(10), at = dice.below(5)
        if how < 3 { nonisolated(unsafe) var left = at; d.sky.moves = { _,_ in left -= 1; return left >= 0 } }
        if how == 3 || how == 4 {
            let stays = Set((0..<6).filter { _ in dice.chance(50) }), renames = dice.chance(80)
            nonisolated(unsafe) var n = 0
            d.sky.moves = { from,to in n += 1; if to.hasPrefix(CloudName.notBackPrefix) { return renames }; return from.hasPrefix(CloudName.asidePrefix) ? !stays.contains(n%6) : n <= at }
        }
        defer { d.sky.moves = nil }
        made(on:d)
        do {
            let made = try await d.box.startOver(); note(made)
            if how == 5 { say(d,"starts over, and the app ends before \(name(made.salt)) is kept"); count("the app ended in a Start Over"); try await d.start(); return }
            _ = try await d.visit.startedOver(made); kept(made); say(d,"starts over with \(name(made.salt))"); count("a Start Over")
        } catch {
            say(d,"a Start Over fails: \(error is HalfAside ? "half" : "whole"), now \((try? FileManager.default.contentsOfDirectory(atPath:d.sky.url.path).filter { !$0.hasPrefix("TouchSafe-") }.sorted()) ?? [])"); count("a Start Over that did not finish")
            if (try? FileManager.default.contentsOfDirectory(atPath:d.sky.url.path).contains { $0.hasPrefix(CloudName.notBackPrefix) }) == true { count("a Not Put Back folder") }
            try await d.start()
        }
    }
    // Left to chance this comes together once in hundreds of runs: no iCloud Keychain, one device turns iCloud off, another one
    // changes the key two times, or once, and the first one's old key is typed there or on a new device.
    private func changedTwice(_ first: CloudSecret) async throws {
        let (a,b) = (devices[0],devices[1]); try await b.visit.disconnect(); try send(b); say(b,"turns iCloud off")
        for _ in 0..<(dice.chance(75) ? 2 : 1) {
            made(on:a); let new = try await a.box.newKey(); kept(new); try await a.visit.changeKey(new); say(a,"changes the key to \(name(new.salt))")
            for _ in 0..<2 { try await carry(a,all:true); try await sync(a); try send(a) }
        }
        if dice.chance(30) { try await delete(b) }
        var who = b
        if dice.chance(40) { who = try device(devices.count); devices.append(who); try await who.start(); try await save(who); say(who,"is new") }
        try await carry(who,all:true); try await answer(who,wise:false,typing:first); try judgeUse(who,"an old key"); try send(who); count("a key changed twice while a device was off")
    }
    // The same with iCloud Keychain, on a device that stays connected and is not opened meanwhile.
    private func missedTwo() async throws {
        let (a,b) = (devices[0],devices[1])
        for _ in 0..<2 {
            made(on:a); let new = try await a.box.newKey(); kept(new); try await a.visit.changeKey(new); say(a,"changes the key to \(name(new.salt))")
            for _ in 0..<2 { try await carry(a,all:true); try await sync(a); try send(a) }
        }
        try await carry(b,all:dice.chance(60)); try await sync(b); try send(b); count("a connected device missed two changes")
    }
    private func visit(_ d: Device) async throws {
        try await carry(d); try await sync(d); try send(d)
        let status = await d.visit.cloud(); say(d,"visit: \(name(await key(d)?.salt))\(status.problem.map { ", "+$0.prefix(60) } ?? "")")
    }

    // MARK: The run

    private func device(_ n: Int) throws -> Device { try Device(n,keychain:(dice.chance(60) || missed) && !twice,waits:waits,ahead:clocks ? TimeInterval(dice.pick([-400,-1,0,0,30])!)*86_400 : 0) }
    private func all() async throws {
        waits = dice.chance(25); clocks = dice.chance(30); writesDown = dice.chance(50); twice = dice.chance(20); missed = !twice && dice.chance(15)
        defer { CloudFile.clock = { Date() } }
        let first = try CloudFile.new(); kept(first)
        for n in 0..<(2+dice.below(2)) {
            let d = try device(n); devices.append(d); try await d.start()
            _ = try await d.visit.connect(first); try await save(d)
        }
        for _ in 0..<3 { for d in devices { try await carry(d,all:true); try await sync(d); try send(d) } }
        if twice { try await changedTwice(first) }
        if missed { try await missedTwo() }
        for _ in 0..<(12+dice.below(16)) {
            let living = devices.filter(\.alive), d = dice.pick(living)!
            switch dice.below(100) {
            case 0..<34: try await visit(d)
            case 34..<54: try await carry(d); try await answer(d,wise:false); try await sync(d); try send(d)
            case 54..<60: try await save(d)
            case 60..<62: try await delete(d)
            case 62..<74: try await change(d)
            case 74..<80: if await d.visit.cloud().on { try await d.visit.disconnect(); say(d,"turns iCloud off"); count("iCloud turned off") }
            case 80..<88:
                // Somebody who lost the key, on a device that is not connected.
                try await carry(d)
                if await d.visit.cloud().on { try await d.visit.disconnect(); say(d,"turns iCloud off") }
                switch await finding(d,nil) { case .needsPassword, .unproven, .missing, .asksPassword, .ready: try await startOver(d); default: break }
                try send(d)
            case 88..<92: if living.count < 4 { let new = try device(devices.count); devices.append(new); try await new.start(); try await save(new); say(new,"is new"); count("a new device") }
            case 92..<95: if living.count > 2 { d.alive = false; say(d,"is lost"); count("a device lost") }
            case 95..<97: d.faces.record = FaceRecord(vault:d.faces.now,shared:.init(face:d.faces.now)); d.faces.now = Data("face \(dice.next())".utf8); say(d,"has another face"); count("a changed face")
            default: try await d.start(); say(d,"starts again")
            }
            try judgeUse(d,"a step")
        }
        try await meet()
        if dice.chance(30) { for d in devices where d.alive { try await delete(d) }; try await meet() }
    }
    // Everything arrives, and a person does what each page says.
    private func meet() async throws {
        say(nil,"everything arrives")
        let living = devices.filter(\.alive)
        var items: Set<String> = [], pictures: Set<UUID> = []
        for d in living {
            let list = await d.visit.items(); items.formUnion(list.map(\.title))
            pictures.formUnion(d.vault.folder.photoIDs().intersection(list.filter { !gone.contains($0.title) }.flatMap(\.photos).map(\.id)))
        }
        func round() async throws { for d in living { try await carry(d,all:true); try await sync(d); try send(d) } }
        var reached = false
        for n in 0..<24 where !reached {
            for _ in 0..<3 { try await round() }
            reached = true
            for d in living {
                let status = await d.visit.cloud()
                if !status.on || status.older != nil {
                    reached = false
                    // One device after the other, as a person does it.
                    try await answer(d,wise:true); try await sync(d); try send(d); try await round()
                } else if let problem = status.problem {
                    reached = false
                    // What the words say about a device that is not used anymore.
                    if problem.contains("remove it in Settings") { try await removeLost(d); try await sync(d); try send(d) }
                }
            }
            if n == 23, !reached { let d = living.count; throw Wrong(check:"they never come together",message:"\(d) devices") }
        }
        for _ in 0..<3 { try await round() }
        for d in living { let titles = await d.visit.items().map(\.title); if Set(titles).count != titles.count { throw Wrong(check:"an item came twice",message:"device \(d.number): \(titles.sorted())") } }
        // What a person deleted may come back with an old key, and need not.
        items.subtract(gone)
        // Together, on one key.
        let one = await key(living[0])
        for d in living {
            let (mine,status) = (await key(d),await d.visit.cloud())
            if mine == nil || mine != one { throw Wrong(check:"not on one key",message:"device \(d.number) has \(name(mine?.salt)), device \(living[0].number) \(name(one?.salt))") }
            if status.problem != nil || status.older != nil { throw Wrong(check:"something is asked in the end",message:"device \(d.number): \(status.problem ?? "")") }
            let titles = Set(await d.visit.items().map(\.title))
            if !titles.isSuperset(of:items) { throw Wrong(check:"an item is lost",message:"device \(d.number): \(items.subtracting(titles).sorted())") }
            let lost = pictures.subtracting(d.vault.folder.photoIDs())
            if !lost.isEmpty { throw Wrong(check:"a picture is lost",message:"\(lost.count) on device \(d.number)") }
        }
        // Never one that was replaced, by what iCloud itself holds: a set-aside file has it, or a note names one after it that exists.
        let salts = Set(files.values.filter { CloudName.device(in:($0.path as NSString).lastPathComponent) != nil }.compactMap { CloudFile.salt(of:$0.data) }).union(ring.map(\.salt))
        for file in files.values {
            if file.path.hasPrefix(CloudName.asidePrefix), CloudName.inFolder(file.path).flatMap({ CloudName.device(in:$0.rest) }) != nil, CloudFile.salt(of:file.data) == one?.salt { throw Wrong(check:"a replaced key is in use",message:"\(name(one?.salt)) was set aside") }
            if file.path.contains("Keys/"), let one, case .json(let json) = CloudFile.open(file.data,key:one.key), let next = json.fields?["next"]?.data, next != one.salt, salts.contains(next) { throw Wrong(check:"a replaced key is in use",message:"\(name(one.salt)) was changed to \(name(next))") }
        }
        count("runs that ended on one key")
    }
}

enum KeyRuns {
    @MainActor static func run(_ seeds: [UInt64],enough: Int = 1) async -> (wrong: [(UInt64,Wrong,[String])],counts: [String:Int]) {
        // Making a key takes a moment on purpose, and here it proves nothing.
        let rounds = CloudFile.rounds; CloudFile.rounds = 1; defer { CloudFile.rounds = rounds }
        var wrong: [(UInt64,Wrong,[String])] = [], counts: [String:Int] = [:]
        for seed in seeds {
            let one = await KeySimulation.run(seed)
            counts.merge(one.counts,uniquingKeysWith:+)
            if let found = one.wrong { wrong.append((seed,found,one.log)); print("seed \(seed): \(found.check): \(found.message)"); fflush(stdout); if wrong.count >= enough { break } }
        }
        return (wrong,counts)
    }
}
