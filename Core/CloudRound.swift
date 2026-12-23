import CryptoKit
import Foundation

// What one unlocked visit knows of iCloud. It goes with the visit, and with it everything that was decrypted.
struct CloudMemory {
    var files: [String:(stamp: CloudBox.Stamp,file: Sight.File,salt: Data?)] = [:]      // device files, read once for each change
    var older: Set<Data> = []               // the salts of files with an older Recovery Key than this one
    var copies: [String:(stamp: CloudBox.Stamp,body: VaultBody)] = [:]          // this device's own daily copies
    var sight: Sight?                       // as the last round saw it. nil: not reachable
    var running: Task<Void,Never>?, again = false, first = true
    // The vault locks, or iCloud is being turned off. What waits for iCloud then ends, see CloudBox.look.
    var closing = false { didSet { if closing { open.end() } else if oldValue { open = StepPass() } } }
    private(set) var open = StepPass()
    var needed: Set<UUID> = []              // the photos that this device's daily copies name, as its file says
    var otherAccount = false, unsent = false, problem: String?
    var behind = false                      // a Start Over on another device set this device's Recovery Key aside
    var foreign = false                     // this device's file is gone, and the files there have keys that it never had
    var leftPhotos: Set<UUID> = []          // pictures that are only in a folder of a Start Over
    var next: Data?                         // the salt of the Recovery Key that another device changed this one to, when it is not here
    var sentNames: Set<String> = []         // what was written last. It may still be on its way
    var leaving = false                     // Turn Off: this device's file says that iCloud is off here, see News.off
    var removed = false                     // a person removed this device on another one, and it erases itself, see VaultBody.erasesItself
}

// The rules are in Duties.swift and the order is the one that is written there. Every await lets other calls in: a save,
// a deletion, the next unlock. So nothing that was decided before one is carried out after it without asking the vault again.
extension VaultVisit {
    static let received = "cloudReceived"
    private var day: Int { clock()/86_400 }
    private var here: Set<UUID> { folder.photoIDs() }
    private var goes: Bool { !retired && !memory.removed && body.own.secret != nil }

    func sync() async -> [Item] {
        guard cloudBox != nil, body.own.secret != nil else { return body.list }
        memory.again = true
        if memory.running == nil {
            memory.running = Task { [weak self] in
                while await self?.next() == true { await self?.round() }
            }
        }
        await memory.running?.value
        return body.list
    }
    private func next() -> Bool {
        if memory.again, goes { memory.again = false; return true }
        memory.running = nil
        return false
    }
    // A lock: what is under way is finished, and only what was changed here still goes out. A round that runs is waited for, and
    // another one begins only when something was changed after this one had written it.
    func finish() async {
        memory.closing = true
        if let running = memory.running {
            await running.value
            if let sight = memory.sight, !isSaid(sight) { _ = await sync() }
        } else if memory.unsent { _ = await sync() }
        await cloudBox?.leave()
    }
    // What this device's file in iCloud has to say now.
    private func ownNews(_ sight: Sight) -> News {
        var file = body.news(needed:memory.needed,here:here)
        // Keys that a newer version on this device wrote at the top of its file stay there.
        file.body.rest = sight.news(body.device)?.body.rest ?? [:]
        file.last = day
        file.off = memory.leaving
        return file
    }
    // Whether its file says all of it and is sealed with the Recovery Key it has now, and every picture that was never sent has
    // been handed to iCloud.
    private func isSaid(_ sight: Sight) -> Bool {
        sight.news(body.device) == ownNews(sight) && memory.files[CloudName.device(body.device)]?.salt == body.own.secret?.salt && body.own.unsent.isDisjoint(with:here)
    }
    private func save(_ next: VaultBody,adding photos: [SealedPhoto] = [],keepPrevious: Bool = false) throws {
        guard !retired else { throw LockProblem.canceled }
        try upkeep.save(next,adding:photos,keepPrevious:keepPrevious,into:&kept)
    }

    private func round() async {
        do { try await visitCloud() }
        catch is LockProblem {}                     // the next unlock goes on from here
        catch { memory.problem = error.localizedDescription; memory.unsent = true }
    }
    private func visitCloud() async throws {
        guard let cloud = cloudBox, let secret = body.own.secret else { return }
        let shelf = await cloud.look(wait:memory.first && !memory.closing ? 5 : 0,while:memory.open)
        guard goes else { return }
        guard let shelf else { (memory.sight,memory.problem) = (nil,CloudWords.off); return }
        memory.first = false
        // Another Apple Account than the one that was chosen: nothing is read, sent or erased before the person decided.
        memory.otherAccount = !body.belongs(to:shelf.account)
        guard !memory.otherAccount else { memory.sight = nil; return }
        // A Start Over set this device's Recovery Key aside: what is in iCloud now belongs to a new one. Nothing is read, written,
        // sent or erased there until the person connects with it, so the two never mix. While this device's own file in the
        // folder that was set aside is still on its way, it cannot tell yet, and waits.
        // The same for a device that was away while its key was changed and the new one was set aside: the notes lead there.
        let fate = await cloud.fate(of:secret,body.mine,before:Set(body.own.earlierSecrets.map(\.salt)))
        guard goes else { return }
        (memory.behind,memory.foreign) = (fate.behind,false)
        if fate.behind || fate.waits {
            (memory.sight,memory.next,memory.problem,memory.unsent) = (nil,nil,fate.behind ? CloudWords.behind : CloudWords.asideWaits,true)
            return
        }
        // The iCloud copy was deleted, with Delete the iCloud Copy on another device or in the iCloud settings: this device had
        // its file there, and iCloud's whole list names no file of any device and nothing set aside. That deletes nothing here.
        // Every item, picture and Trash stays, nothing is written, sent or shared there, and iCloud is turned off on this device,
        // so that the person decides whether a new iCloud copy begins. The same during an erase, which takes the device files first.
        // Except when a Start Over that did not finish could not put this device's file back: then nothing was deleted, and it
        // writes its file again.
        var again = false
        if body.own.inCloud, shelf.complete, !shelf.names.contains(where:{ CloudName.device(in:$0) != nil }), !fate.aside {
            switch await ownLeft(cloud,secret) {
            case .again: again = true
            case .unsure:
                guard goes else { return }
                (memory.sight,memory.problem,memory.unsent) = (nil,CloudWords.leftUnsure,true)
                return
            case .no: break
            }
            guard goes else { return }
        }
        if !again, body.own.inCloud, shelf.complete, !shelf.names.contains(where:{ CloudName.device(in:$0) != nil }), !fate.aside {
            try save(body.keeping(nil).noting { $0.gone = true })
            (memory.sight,memory.files,memory.copies,memory.older,memory.next,memory.sentNames,memory.problem,memory.unsent) = (nil,[:],[:],[],nil,[],nil,false)
            await cloud.leave()
            return
        }
        // The Recovery Key was changed here. A note sealed with each one before it says which came after it, so a device that
        // has the one before knows that the new one replaces it and is no second key made apart, where the older one stays.
        // A note is never replaced, and the one that iCloud keeps in its place wins. When another device changed the same key
        // at the same time and iCloud kept its note, this device lost: it follows that key below, as it follows a change made elsewhere.
        // The keys before stay until every note names a key of this device, so that it can still read them (`noted`), and is
        // sure of itself: iCloud's newest, sent, and without a double. Until then iCloud may still put another device's note
        // in its place, see CloudBox.note(after:).
        let ours = Set([secret.salt]+body.own.earlierSecrets.map(\.salt))
        var noted = true, lost: (old: CloudSecret,next: Data)?
        for old in body.own.earlierSecrets where body.own.changedFrom.contains(old.salt) {
            var note = await cloud.note(after:old)
            if note.next == nil { note = try await cloud.noteNext(old,secret.salt) }
            guard goes else { return }
            guard let named = note.next else { noted = false; continue }       // iCloud has one that is not here yet
            let what = await cloud.named(named)
            guard goes else { return }
            // Both keys of a change that two devices made can be over: a Start Over set the one that won aside, and this
            // device was connected with another one since. Such a note asks for nothing, and holds nothing up.
            if !ours.contains(named), what.aside { continue }
            if !note.sure || named != secret.salt && !body.own.changedFrom.contains(named) { noted = false }
            // Only once that key is known to exist. The device that made it may be lost, and with it the only copy.
            if !ours.contains(named), lost == nil, what.exists { lost = (old,named) }
        }
        // It was changed on another device. With the new one in iCloud Keychain this device takes it, and this round seals its
        // own files again with it. Without it the person is asked, and until then this device goes on with the one it has: the
        // device that changed it keeps the old one until every file that it locks was sealed again. A key that won over this
        // device's own is taken for the faces that were trusted for the key that both replaced.
        memory.next = nil
        await cloud.follows(secret.salt,lost?.next)
        _ = await cloud.note(after:secret)          // it takes the doubles of that note away
        guard goes else { return }
        if let next = lost?.next ?? fate.next {
            if let taken = try await cloud.taking(after:lost?.old ?? secret,next) {
                guard goes else { return }
                try save(body.keeping(taken))
                memory.copies = [:]             // read again, so that each is sealed again with the new one
                memory.files = [:]              // and the files of the devices, which did not open with the one before
                memory.again = true
                return
            }
            memory.next = next
        }

        // Read the files of all devices
        var sight = Sight(account:shelf.account,complete:shelf.complete,photos:Set(shelf.names.compactMap(CloudName.photo(in:))))
        for name in shelf.names.sorted() { if let device = CloudName.device(in:name) { sight.devices[device] = await file(name,cloud,secret) } }
        guard goes else { return }
        memory.files = memory.files.filter { shelf.names.contains($0.key) }
        // Its own file is gone, and no file of another device could be read: iCloud's list may still name files that were just
        // erased with the iCloud copy. Nothing is written or sent before the list or a file says which, so a deleted copy does
        // not come back with this device's file. A removed device joins again as soon as it has read one.
        // When every file there is here, and is locked with keys that this device never had, it asks for that key: the copy was
        // deleted and begun again, or this device was removed on another one and the key was changed since.
        if body.own.inCloud, !again, sight.devices[body.device] == nil, sight.news.isEmpty {
            let closed = sight.complete && !sight.devices.isEmpty && sight.devices.allSatisfy { if case .broken = $0.value { return memory.files[CloudName.device($0.key)]?.salt.map { $0 != secret.salt } ?? false } else { return false } }
            memory.foreign = closed
            (memory.sight,memory.problem,memory.unsent) = (nil,memory.next != nil ? CloudWords.older : closed ? CloudWords.foreign : CloudWords.gathering,true)
            return
        }
        memory.sight = sight
        // A file with another salt is locked with another password. One with this salt that does not open is damaged.
        let closed = sight.devices.filter { if case .broken = $0.value { return !body.mine.contains($0.key) } else { return false } }.map { memory.files[CloudName.device($0.key)]?.salt ?? secret.salt }
        // A file with a Recovery Key that was replaced is never one to connect to: its device has to take the new one. While
        // something that would tell is still on its way, nobody is asked.
        // The same for a file that opens with a key this device had before, when no note says that it was replaced: a person gave
        // this device another key while the others went on with that one. Not a device that turned iCloud off.
        let before = Set(body.own.earlierSecrets.map(\.salt)).subtracting(body.own.changedFrom)
        let apart = Set(sight.devices.compactMap { device,file -> Data? in
            guard case .read(let news) = file, !news.off, !body.mine.contains(device), let salt = memory.files[CloudName.device(device)]?.salt, before.contains(salt), CloudFile.isOlder(salt,than:secret.salt) else { return nil }
            return salt
        })
        let (replaced,late) = await cloud.replaced(among:Set(closed).union(apart))
        guard goes else { return }
        memory.older = Set((closed+apart).filter { CloudFile.isOlder($0,than:secret.salt) && !replaced.contains($0) && !late })
        memory.problem = sight.devices.contains { if case .newer = $0.value { return true } else { return false } } ? CloudWords.newer
            : !memory.older.isEmpty ? CloudWords.older : closed.contains(secret.salt) ? CloudWords.stranger
            : closed.contains(where:replaced.contains) ? CloudWords.stillOld : closed.isEmpty ? nil : late ? CloudWords.gathering : CloudWords.split
        if memory.next != nil, memory.problem != CloudWords.newer { memory.problem = CloudWords.older }

        // A person removed this device on another one. When nothing is lost by it, it writes, sends and erases nothing more in
        // iCloud, and the app erases everything TouchSafe keeps on it, so that it starts as new. See VaultBody.erasesItself.
        let note = try? upkeep.note.read()
        if body.erasesItself(sight,note,here:here) {
            (memory.removed,memory.sight,memory.problem,memory.unsent) = (true,nil,nil,false)
            return
        }
        if !sight.complete, body.removedHere(sight,note) { (memory.sight,memory.problem,memory.unsent) = (nil,CloudWords.slow,true); return }
        // A name of its own, then everything the others know. One step, so it is written once.
        var next = body
        if next.needsNewName(sight,note) { next = next.renamed(UUID(),note) }
        if next.names[next.device] == nil { next.names[next.device] = Device.label ?? Device.name }
        let alone = next
        next = next.combined(with:sight,now:clock())
        let news = next.seen != alone.seen || next.items != alone.items
        try save(next,keepPrevious:news)
        if news { UserDefaults.standard.set(Date(),forKey:Self.received) }

        // Photos that somebody put back while they were deleted for good
        for old in body.toSealAgain {
            guard let file = try? PhotoStore.sealedBytes(old,in:folder), let key = old.key, (try? PhotoStore.check(file,id:old.id,key:key)) != nil else { continue }
            let sealed = try PhotoStore.sealAgain(file,id:old.id,key:key)
            try save(body.sealedAgain(old.id,as:sealed,now:clock()),adding:[sealed])
        }
        for id in body.photosToGiveUp(here:here,sight) { try save(body.givingUp(id,now:clock())) }

        // The daily copies of this device, all of them, before anything is erased
        let copiesRead = try await cleanCopies(shelf,cloud,secret,noted:noted)
        guard goes else { return }

        // Photos
        if !memory.closing { try await fetch(sight,cloud) }
        try await send(sight,cloud)
        guard goes else { return }

        // This device's file. First the daily copy, because the file says which photos that needs.
        let mayWrite = body.mayWrite(sight,try? upkeep.note.read())
        if mayWrite { try await keepDaily(cloud,secret) }
        guard goes else { return }
        var needed = memory.copies.values.reduce(into:Set<UUID>()) { $0.formUnion($1.body.held) }
        // A copy that is not here yet may need more than the others. What was said before still holds then.
        if !copiesRead { needed.formUnion(sight.news(body.device)?.needed ?? []) }
        memory.needed = needed
        let file = ownNews(sight)
        // Also when only the password is another one. The file can be open here and still be locked with the one before it.
        if mayWrite, sight.news(body.device) != file || memory.files[CloudName.device(body.device)]?.salt != secret.salt {
            let name = CloudName.device(body.device), device = body.device
            let data = try CloudFile.seal(file.json,secret)
            guard !retired else { return }
            let stamp = try await cloud.write(data,to:name)
            memory.files[name] = (stamp,.read(file),secret.salt); memory.sentNames.insert(name)
            sight.devices[device] = .read(file)
        } else if case .waiting? = sight.devices[body.device] { memory.problem = CloudWords.waits }
        guard goes else { return }
        if !body.own.inCloud, case .read? = sight.devices[body.device] { try save(body.noting { $0.inCloud = true }) }
        // Files of earlier names
        for name in body.earlierToRemove(sight) {
            for each in shelf.names { if let copy = CloudName.copy(in:each), copy.device == name { await cloud.move(each,to:CloudName.copy(body.device,copy.day)); memory.copies[each] = nil } }
            await cloud.remove(CloudName.device(name))
            memory.files[CloudName.device(name)] = nil; sight.devices[name] = nil
        }
        memory.sight = sight
        // Erase, here and there. Not while a copy has not been looked at, and not on the way out.
        if goes, !memory.closing, copiesRead {
            let gone = body.photosToErase(here:here,sight)
            upkeep.erase(gone,by:kept)
            for id in body.photosToEraseInCloud(here:here,needed:needed,sight) { await cloud.remove(CloudName.photo(id)); guard goes else { return }; memory.sight?.photos.remove(id) }
        }
        let (left,stuck) = await cloud.sent(memory.sentNames)
        if left { memory.sentNames = [] }
        // Also what was changed while this round was at its end.
        memory.unsent = !left || !mayWrite || !isSaid(memory.sight ?? sight) || memory.again
        if let stuck { memory.problem = stuck }
        _ = cloud.keys.share(secret)
    }

    private func file(_ name: String,_ cloud: CloudBox,_ secret: CloudSecret) async -> Sight.File {
        if let known = memory.files[name], await cloud.stamps([name])[name] == known.stamp { return known.file }
        switch await cloud.read(name) {
        case .missing, .unreadable: return .waiting
        case .data(let data,let stamp):
            let file = opened(data,secret)
            memory.files[name] = (stamp,file,CloudFile.salt(of:data))
            return file
        }
    }
    private func opened(_ data: Data,_ secret: CloudSecret) -> Sight.File {
        // Right after taking another password the files of this device, and of those that had the same one, still have the one before it.
        let salt = CloudFile.salt(of:data)
        let key = ([secret]+body.own.earlierSecrets).first { $0.salt == salt }?.key ?? salt.flatMap { try? CloudFile.derive(secret.password,salt:$0) } ?? secret.key
        switch CloudFile.open(data,key:key) {
        case .json(let json): return (try? News(json)).map(Sight.File.read) ?? .newer
        case .newer: return .newer
        case .stranger, .broken: return .broken
        }
    }

    // No file of any device is at the top. Whether this device's own is in a folder that a Start Over could not put back, locked
    // with its own key: then the iCloud copy was not deleted, and it writes its file again. Never when it was removed on
    // another device, and not when that cannot be known: every other device that this vault knows must have a file there that
    // opens, and none may say so. Delete the iCloud Copy takes that folder away first, so it is looked for right here.
    private enum Left { case no, unsure, again }
    private func ownLeft(_ cloud: CloudBox,_ secret: CloudSecret) async -> Left {
        let left = await cloud.leftFiles(), mine = body.mine
        guard !mine.isDisjoint(with:left.keys) else { return .no }
        var files: [UUID:[Sight.File]] = [:]
        for (device,names) in left { for name in names {
            if case .data(let data,_) = await cloud.read(name) { files[device,default:[]].append(opened(data,secret)) } else { files[device,default:[]].append(.waiting) }
        } }
        func read(_ device: UUID) -> [News] { (files[device] ?? []).compactMap { if case .read(let news) = $0 { return news } else { return nil } } }
        let own = mine.flatMap { files[$0] ?? [] }
        guard own.contains(where:{ if case .read = $0 { return true } else { return false } }) else { return own.contains { if case .waiting = $0 { return true } else { return false } } ? .unsure : .no }
        let others = Set(left.keys).union(body.seen.keys).subtracting(body.away).subtracting(mine)
        if others.flatMap(read).contains(where:{ news in !news.body.away.isDisjoint(with:mine) || news.body.removals.contains { mine.contains($0.device) && !mine.contains($0.mark.device) } }) { return .no }
        guard others.allSatisfy({ !read($0).isEmpty && read($0).count == files[$0]?.count }), await cloud.hasLooked() else { return .unsure }
        return .again
    }

    // MARK: Daily copies

    // Reads every copy of this device, under its earlier names too, and takes out what was deleted for good.
    // False when one of them is not here yet or cannot be read. Then nothing is erased.
    private func cleanCopies(_ shelf: CloudBox.Shelf,_ cloud: CloudBox,_ secret: CloudSecret,noted: Bool) async throws -> Bool {
        let mine = body.mine, names = shelf.names.filter { CloudName.copy(in:$0).map { mine.contains($0.device) } ?? false }
        let stamps = await cloud.stamps(names)
        var whole = true
        memory.copies = memory.copies.filter { names.contains($0.key) }
        for name in names.sorted() where memory.copies[name] == nil || memory.copies[name]!.stamp != stamps[name] {
            guard case .data(let data,let stamp) = await cloud.read(name), let salt = CloudFile.salt(of:data),
                  let key = ([secret]+body.own.earlierSecrets).first(where:{ $0.salt == salt })?.key ?? (try? CloudFile.derive(secret.password,salt:salt)),
                  case .json(let json) = CloudFile.open(data,key:key), let copy = try? VaultBody(json) else { whole = false; memory.copies[name] = nil; continue }
            memory.copies[name] = (stamp,copy)
            // Another password was taken since. The copies go with it.
            if CloudFile.salt(of:data) != secret.salt { memory.copies[name]!.stamp = try await cloud.write(CloudFile.seal(json,secret),to:name) }
        }
        guard goes else { return false }
        for (name,clean) in body.copiesToClean(memory.copies.mapValues(\.body)) {
            let stamp = try await cloud.write(CloudFile.seal(clean.json,secret),to:name)
            memory.copies[name] = (stamp,clean)
        }
        guard goes, whole, body.copiesToClean(memory.copies.mapValues(\.body)).isEmpty, upkeep.previousIsClean(kept) else { return false }
        // The passwords before this one are needed until every device file that iCloud lists, this device's own included, was read
        // here and is sealed with this one. A device that has not taken the new one yet still writes with the old one, and its file
        // has to stay readable here until it did. A file sealed with a key that is not this device's shows that another device
        // changed the same key and may have won, whatever this device's note says: iCloud can say that the note has left and has
        // no double before its rename reaches this device. Only the files themselves prove that the split is over. And only when
        // every note of a key changed here names a key of this device and is sure of itself, see visitCloud.
        let settled = noted && memory.sight.map { sight in
            sight.devices.allSatisfy { device,file in
                guard case .read = file else { return false }
                return memory.files[CloudName.device(device)]?.salt == secret.salt
            }
        } ?? false
        if body.own.unclean || settled && !body.own.earlierSecrets.isEmpty { try save(body.noting { $0.unclean = false; if settled { $0.earlierSecrets = []; $0.changedFrom = [] } }) }
        return true
    }
    private func keepDaily(_ cloud: CloudBox,_ secret: CloudSecret) async throws {
        let mine = memory.copies.keys.compactMap { name in CloudName.copy(in:name).map { (name:name,day:$0.day) } }.sorted { ($0.day,$0.name) < ($1.day,$1.name) }
        let copy = body.dailyCopy
        if let last = mine.last, memory.copies[last.name]?.body == copy { return }
        let name = CloudName.copy(body.device,CloudName.day(clock()))
        let stamp = try await cloud.write(CloudFile.seal(copy.json,secret),to:name)
        memory.copies[name] = (stamp,copy)
        for old in mine.filter({ $0.name != name }).dropLast(29) { await cloud.remove(old.name); memory.copies[old.name] = nil }
    }
    func copies() async -> [DailyCopy] {
        memory.copies.keys.compactMap { name in CloudName.copy(in:name).flatMap { found in CloudName.date(found.day).map { DailyCopy(id:name,day:$0) } } }.sorted { ($0.day,$0.id) > ($1.day,$1.id) }
    }
    func items(in copy: DailyCopy) async throws -> [Item] {
        guard let body = memory.copies[copy.id]?.body else { throw Problem("This backup is not on this \(Device.name) yet. Try again in a minute.") }
        return body.list
    }
    // Its photos are here and open before the vault names them.
    func bring(_ item: UUID,from copy: DailyCopy) async throws -> Brought {
        guard let cloud = cloudBox, let record = memory.copies[copy.id]?.body.record(item) else { throw Problem("This backup is not on this \(Device.name) yet. Try again in a minute.") }
        let left = await cloud.leftPhotos()
        guard body.record(item)?.standing != .list else { throw Problem("This item is in your list already. Nothing was changed.") }
        var got: [SealedPhoto] = []
        for photo in record.photos where photo.standing == .list && !body.good.contains(photo.id) && !folder.has(folder.photo(photo.id)) {
            guard let key = photo.key else { continue }
            // Each place it can be in, until one is the picture. Only while one of them is not here is there anything to wait for.
            var data: Data?
            for _ in 0..<30 {
                var waits = false
                for name in [CloudName.photo(photo.id)]+(left[photo.id] ?? []) {
                    guard case .data(let found,_) = await cloud.read(name,limit:PhotoStore.largest) else { waits = true; continue }
                    if (try? PhotoStore.check(found,id:photo.id,key:key)) != nil { data = found; break }
                }
                if data != nil || !waits { break }
                try await Task.sleep(for:.seconds(1))
            }
            guard let data else { throw Problem("A picture of this item has not arrived from iCloud yet. Nothing was changed. Try again in a minute.") }
            got.append(SealedPhoto(id:photo.id,key:key,file:data))
        }
        var (next,missing) = body.bringing(record,now:clock())
        next.reader = max(next.reader,memory.copies[copy.id]?.body.reader ?? next.reader)
        try save(next,adding:got.filter { !folder.has(folder.photo($0.id)) })
        return Brought(items:body.list,missing:missing)
    }

    // MARK: Photos

    private func fetch(_ sight: Sight,_ cloud: CloudBox) async throws {
        var damaged = body.own.damaged
        for id in body.photosToFetch(here:here).intersection(sight.photos).sorted(by:{ $0.uuidString < $1.uuidString }) {
            guard case .data(let data,_) = await cloud.read(CloudName.photo(id),limit:PhotoStore.largest) else { continue }       // it was asked for, and comes later
            guard goes, !memory.closing else { return }
            guard let key = body.photo(id)?.key else { continue }
            if (try? PhotoStore.check(data,id:id,key:key)) == nil { if !body.good.contains(id) { damaged.insert(id) }; continue }
            try upkeep.receive(SealedPhoto(id:id,key:key,file:data))
            damaged.remove(id)
        }
        if damaged != body.own.damaged { try save(body.noting { $0.damaged = damaged }) }
        // One that is not at the top can be in a folder of a Start Over, set aside or not put back. Its own key proves it, and it
        // is only read: from here it goes to the top as any picture that is missing there. Only what an item still names is
        // looked for, so nothing that was deleted for good comes back.
        let missing = body.photosToFetch(here:here).subtracting(sight.photos)
        memory.leftPhotos = []
        guard !missing.isEmpty else { return }
        let left = await cloud.leftPhotos()
        memory.leftPhotos = missing.intersection(left.keys)
        for id in memory.leftPhotos.sorted(by:{ $0.uuidString < $1.uuidString }) {
            var waits = false
            for name in left[id]! {
                guard case .data(let data,_) = await cloud.read(name,limit:PhotoStore.largest) else { waits = true; continue }
                guard goes, !memory.closing else { return }
                guard let key = body.photo(id)?.key, (try? PhotoStore.check(data,id:id,key:key)) != nil else { continue }
                try upkeep.receive(SealedPhoto(id:id,key:key,file:data))
                waits = true
                break
            }
            if !waits { memory.leftPhotos.remove(id) }          // each is here, and none is this picture
        }
    }
    private func send(_ sight: Sight,_ cloud: CloudBox) async throws {
        var done: Set<UUID> = []
        defer { if !done.isEmpty, goes { try? save(body.noting { $0.unsent.subtract(done) }) } }
        for id in body.photosToSend(here:here,sight).sorted(by:{ $0.uuidString < $1.uuidString }) {
            guard !body.good.contains(id), let data = try? readLimited(folder.photo(id),limit:PhotoStore.largest) else { continue }
            try await cloud.write(data,to:CloudName.photo(id))
            guard goes else { return }
            done.insert(id); memory.sentNames.insert(CloudName.photo(id))
        }
        for id in body.photosToCompare(here:here,sight) {
            guard let mine = try? readLimited(folder.photo(id),limit:PhotoStore.largest), case .data(let there,_) = await cloud.read(CloudName.photo(id),limit:PhotoStore.largest), there != mine else { continue }
            guard goes, !body.good.contains(id) else { return }
            try await cloud.write(mine,to:CloudName.photo(id))
        }
    }

    // MARK: Turning on and off, and what Settings shows

    func connect(_ secret: CloudSecret) async throws -> [Item] {
        guard let cloud = cloudBox, let shelf = await cloud.look(wait:0) else { throw Problem(CloudWords.off) }
        var next = body.connected(to:shelf.account,here:here)
        // Another key by the person's choice: what this device had changed its own one to before asks for nothing anymore.
        // Off and on again with the same key is no such choice: a note that was not written yet still has to be.
        if (next.own.secret ?? next.own.earlierSecrets.last)?.salt != secret.salt { next.own.changedFrom = [] }
        next = next.keeping(secret)
        // What this vault knew of the other iCloud says nothing about this one.
        memory.files = [:]; memory.copies = [:]; memory.otherAccount = false; memory.older = []; memory.first = true; memory.behind = false; memory.foreign = false; memory.next = nil
        try save(next)
        _ = cloud.keys.share(secret)
        return body.list
    }
    // After a Start Over everything that was in iCloud is set aside, so every picture that is here goes there again.
    func startedOver(_ secret: CloudSecret) async throws -> [Item] {
        guard let cloud = cloudBox, let shelf = await cloud.look(wait:0) else { throw Problem(CloudWords.off) }
        var next = body.connected(to:shelf.account,here:here).keeping(secret)
        let sending = next.held.subtracting(next.good).intersection(here)
        next = next.noting { $0.unsent.formUnion(sending); $0.damaged = []; $0.changedFrom = [] }
        memory = CloudMemory()
        try save(next)
        _ = cloud.keys.share(secret)
        return body.list
    }
    // Change Recovery Key. The vault takes the new one first and keeps the old one, so every file in iCloud stays readable
    // here at any moment. The next round writes the note for the other devices, then seals this device's daily copies and
    // its own file again, each as a new file that replaces the old one. Pictures keep their own keys and are not touched.
    func changeKey(_ secret: CloudSecret) async throws {
        guard let cloud = cloudBox, let old = body.own.secret, !memory.behind, !memory.otherAccount, old.salt != secret.salt else { throw Problem(CloudWords.off) }
        var next = body.keeping(secret)
        next.own.changedFrom.insert(old.salt)
        memory.copies = [:]                     // read again at the next round, so that each is sealed again with the new one
        try save(next)
        _ = cloud.keys.share(secret)
        memory.unsent = true
    }
    func useThisAccount() async throws -> [Item] {
        guard let secret = body.own.secret else { throw Problem(CloudWords.off) }
        return try await connect(secret)
    }
    // Everything stays here, and the file of this device stays there. Its last word says that iCloud is off here, so that
    // another device may delete the iCloud copy. Without that word, for example offline, this device still counts there.
    func disconnect() async throws { try await leave(telling:true) }
    private func leave(telling: Bool,erasing: Bool = false) async throws {
        if telling, cloudBox != nil, body.own.secret != nil, !retired {
            (memory.leaving,memory.closing) = (true,true)
            _ = await sync()
            (memory.leaving,memory.closing) = (false,false)
        }
        try save(body.keeping(nil).noting { $0.erasing = erasing })
        await memory.running?.value
        memory = CloudMemory()
        await cloudBox?.leave()
    }

    // MARK: Deleting the iCloud copy, see "Deleting the iCloud copy" in Design/PHOTOS.md

    func eraseCheck() async -> EraseCheck {
        guard cloudBox != nil, body.own.secret != nil else { return EraseCheck(problem:CloudWords.off) }
        _ = await sync()
        return judgingErase()
    }
    // On what one whole round has just read. Every other device must have said that iCloud is off there, or been removed, and
    // every picture and file of this vault must be here, since the iCloud copy may be the only other one.
    private func judgingErase() -> EraseCheck {
        guard body.own.secret != nil else { return EraseCheck(problem:CloudWords.off) }
        if memory.otherAccount { return EraseCheck(problem:CloudWords.anotherAccount) }
        if memory.behind || memory.foreign { return EraseCheck(problem:memory.problem ?? CloudWords.behind) }
        guard let sight = memory.sight, sight.complete, body.belongs(to:sight.account) else { return EraseCheck(problem:memory.problem ?? CloudWords.slow) }
        let devices = body.stillUsing(sight).map(known).sorted { ($0.name,$0.id.uuidString) < ($1.name,$1.id.uuidString) }
        return EraseCheck(devices:devices,notHere:body.held.subtracting(body.good).subtracting(here).count)
    }
    // Checks again on a new round, then leaves iCloud in the same step as Turn Off does, and only then erases. A refusal
    // changes nothing. After leaving, an end at any moment leaves the vault as it is and iCloud partly erased, and the vault
    // remembers that, so Settings says so and offers the rest.
    func eraseCloud() async throws -> Erased {
        guard cloudBox != nil, body.own.secret != nil else { throw Problem(CloudWords.off) }
        _ = await sync()
        let check = judgingErase()
        guard check.mayErase else { throw Problem(check.problem ?? (check.devices.isEmpty ? CloudWords.notHereYet : CloudWords.stillUsed)) }
        try await leave(telling:false,erasing:true)
        return try await eraseRest()
    }
    // The Recovery Keys go from iCloud Keychain only when no file is left in iCloud that one of them locks. A key that
    // iCloud Keychain kept, or that it could not say is gone, is not finished either: Delete the Rest stays, also after a restart.
    func eraseRest() async throws -> Erased {
        guard let cloud = cloudBox, body.own.secret == nil, body.own.erasing else { throw Problem("Nothing is left to delete in iCloud.") }
        guard !retired else { throw LockProblem.canceled }
        var erased = try await cloud.eraseAll()
        guard erased.left == 0 else { return erased }
        (erased.keys,erased.keysLeft) = cloud.keys.forget()
        if erased.finished { try save(body.noting { $0.erasing = false }) }
        return erased
    }

    func cloud() async -> CloudStatus {
        guard let box = cloudBox else { return CloudStatus() }
        if memory.removed { return CloudStatus(on:true,removed:true) }
        guard body.own.secret != nil else { return CloudStatus(gone:body.own.gone,unfinished:body.own.erasing) }
        if !memory.sentNames.isEmpty, await box.sent(memory.sentNames).all { memory.sentNames = []; if !memory.again, memory.running == nil, memory.problem == nil { memory.unsent = !(memory.sight.map(isSaid) ?? body.own.unsent.isDisjoint(with:here)) } }
        let missing = body.held.subtracting(body.good).subtracting(here)
        var status = CloudStatus(on:true,otherAccount:memory.otherAccount,unsent:memory.unsent,received:UserDefaults.standard.object(forKey:Self.received) as? Date,
                                 problem:memory.problem,passwordSaved:body.own.told,needsUpdate:memory.problem == CloudWords.newer)
        for id in missing { status.away[id] = memory.behind ? .notYet : memory.sight == nil ? .offline : memory.sight!.photos.contains(id) || memory.leftPhotos.contains(id) ? .downloading : .notYet }
        if memory.otherAccount { status.onlyInOther = missing.count }
        if !memory.otherAccount, !memory.older.isEmpty, let own = body.own.secret?.salt { status.older = OlderPassword(own:own,isHere:await box.offers(own)) }
        // Its own Recovery Key was set aside. The page connects with one that was not, which iCloud Keychain may have brought.
        // One touch is enough only when a file in iCloud proves the key that iCloud Keychain has, see CloudBox.choose.
        // It was changed on another device, and the new one is not here: the page asks for it.
        if memory.next != nil, let own = body.own.secret?.salt {
            status.keyChanged = true
            status.older = OlderPassword(own:own,isHere:await box.offers(own))
        }
        if memory.behind || memory.foreign, let own = body.own.secret?.salt {
            (status.leftBehind,status.foreign) = (memory.behind,memory.foreign)
            status.older = OlderPassword(own:own,isHere:await box.offers(own))
        }
        return status
    }
    // A file of another device is new or changed, a photo arrived, or something waits to be sent.
    func cloudHasNews() async -> Bool {
        guard let box = cloudBox, goes, memory.running == nil else { return false }
        // Behind: only the person can change it, or the device that started over, when it put everything back.
        if memory.behind {
            guard let own = body.own.secret else { return false }
            return await !box.fate(of:own,body.mine,before:Set(body.own.earlierSecrets.map(\.salt))).behind
        }
        guard let shelf = await box.look(wait:0) else { return false }
        // Beside files of a key that it never had: only when those files change. The key itself comes from the person.
        if memory.foreign {
            let names = shelf.names.filter { CloudName.device(in:$0) != nil }, stamps = await box.stamps(names)
            return Set(names) != Set(memory.files.keys) || names.contains { stamps[$0] != memory.files[$0]?.stamp }
        }
        if memory.otherAccount || memory.sight == nil { return body.belongs(to:shelf.account) || !memory.otherAccount }
        let names = shelf.names.filter { CloudName.device(in:$0) != nil }, stamps = await box.stamps(names)
        if Set(names) != Set(memory.files.keys) || names.contains(where:{ stamps[$0] != memory.files[$0]?.stamp }) { return true }
        if let next = memory.next, box.keys.load().contains(where:{ $0.salt == next }) { return true }      // the changed Recovery Key arrived
        if let problem = memory.problem, ![CloudWords.newer,CloudWords.stranger,CloudWords.split,CloudWords.older,CloudWords.stillOld].contains(problem) { return true }
        if body.mine.isDisjoint(with:names.compactMap(CloudName.device(in:))) { return true }       // somebody deleted the data in iCloud
        let wanted = Set(body.photosToFetch(here:here).map(CloudName.photo)).intersection(shelf.names)
        if await !box.stamps(wanted).isEmpty { return true }
        guard !memory.leftPhotos.isEmpty else { return false }
        let left = await box.leftPhotos()
        return await !box.stamps(Set(memory.leftPhotos.subtracting(here).flatMap { left[$0] ?? [] })).isEmpty
    }
    // Each of these is async although it waits for nothing. Otherwise a call from outside would take the default of the protocol.
    func backupPassword() async -> String? { body.own.secret?.password }
    func notePasswordSaved() async throws { try save(body.noting { $0.told = true }) }
    func isBackupPassword(_ password: String) async throws -> Bool { ([body.own.secret?.password].compactMap { $0 }+(cloudBox?.keys.load().map(\.password) ?? [])).contains { samePassword(password,$0) } }

    func devices() async -> [KnownDevice] {
        let mine = body.mine, others = Set(body.seen.keys).union(memory.sight?.devices.keys.map { $0 } ?? []).subtracting(body.away).subtracting(mine)
        return [KnownDevice(id:body.device,name:body.deviceName(body.device) ?? Device.name,isThis:true,lastSeen:Date(timeIntervalSince1970:TimeInterval(clock())))]
            + others.map(known).sorted { ($0.name,$0.id.uuidString) < ($1.name,$1.id.uuidString) }
    }
    private func known(_ id: UUID) -> KnownDevice {
        let news = memory.sight?.news(id)
        return KnownDevice(id:id,name:body.deviceName(id) ?? "Another device",isThis:false,lastSeen:news.flatMap { $0.last > 0 ? Date(timeIntervalSince1970:TimeInterval($0.last*86_400)) : nil },
                           off:news?.off == true)
    }
    // The name of this device, also while iCloud is off. Its next file carries it to the others.
    func rename(_ name: String) async throws {
        guard let name = DeviceLabel.tidy(name) else { throw Problem(DeviceLabel.problem) }
        guard !retired else { throw LockProblem.canceled }
        guard body.deviceName(body.device) != name else { return }
        try save(body.labeled(name))
        if body.own.secret != nil { memory.unsent = true }
    }
    // Another device, never this one: this one turns iCloud off instead.
    func remove(device: UUID) async throws {
        guard let cloud = cloudBox, !body.mine.contains(device) else { return }
        try save(body.removing(device))
        memory.sight?.devices[device] = nil; memory.files[CloudName.device(device)] = nil
        guard !memory.otherAccount, let shelf = await cloud.look(wait:0), body.belongs(to:shelf.account) else { return }
        for name in shelf.names where CloudName.device(in:name) == device || CloudName.copy(in:name)?.device == device { await cloud.remove(name) }
        memory.again = true
    }
}

private extension VaultBody {
    // The new secret, and the one before it as long as daily copies may be locked with it.
    func keeping(_ secret: CloudSecret?) -> VaultBody {
        noting { own in
            if let old = own.secret, old != secret, !own.earlierSecrets.contains(old) { own.earlierSecrets.append(old) }
            own.earlierSecrets.removeAll { $0.salt == secret?.salt }
            if own.secret?.password != secret?.password { own.told = false }
            if own.secret?.salt != secret?.salt { own.inCloud = false }
            if secret != nil { (own.gone,own.erasing) = (false,false) }
            own.secret = secret
        }
    }
}
