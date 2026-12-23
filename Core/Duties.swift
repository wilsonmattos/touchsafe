import Foundation

// What is to be done with the files on this device and in iCloud, see "Sending again", "Guards" and
// "The Trash and the end of a photo" in Design/PHOTOS.md. Nothing here reads or writes a file: the
// code that talks to iCloud asks, carries out, and asks again at the next unlock.
//
// The order of one visit: open the vault, take a new name if the Keychain asks for it, before anything
// writes the vault and with it the Keychain, ask about another Apple Account, take a new name if iCloud
// asks for it, bring the Keychain up to date, read the files of all devices, combine, save, seal photos again, look at
// the copies, fetch and send photos, write this device's file, remove the files of earlier names, erase
// here, erase in iCloud. It can end after any of them.

// What one device tells the others: its file in iCloud, without what only it knows.
struct News: Equatable, Sendable {
    var body: VaultBody
    var needed: Set<UUID> = []          // photos that its daily copies name
    var missing: Set<UUID> = []         // photos in its vault whose picture it does not have. This tells, and decides nothing:
                                        // the file can be old, and a picture that was there then can be gone by now
    var damaged: Set<UUID> = []         // photos that it found damaged in iCloud
    var last = 0                        // the day it was last used, in days since 1970. Only for the list in Settings
    var off = false                     // its last word before iCloud was turned off there. Only for Delete the iCloud Copy
    var sharing: SharingBook? = nil     // its People, SharingBook.sent, see Core/ShareVault.swift. Versions before sharing keep it as a key they do not know

    // Whether the days are over on this device. It must know everything that `marks` names, so that this is its
    // answer to that deletion and not to an earlier one. That it has the picture itself is no answer.
    func isOver(_ photo: UUID,_ marks: Set<Mark>) -> Bool {
        guard let entry = body.photo(photo), entry.file == nil else { return false }
        return marks.allSatisfy(body.seen.covers) && !body.strangeIDs.contains(photo)
    }
}

// What this visit saw in iCloud.
struct Sight: Sendable {
    enum File: Sendable {
        case read(News)
        case earlier(News)              // locked with an earlier Recovery Key that is over, see Own.readOnly. It has no say
        case waiting                    // not here yet, or not readable just now
        case broken                     // complete, and it does not open
        case newer                      // from a newer version. Left alone
    }
    let account: Data                   // the Apple Account that this iCloud belongs to
    var complete = false                // iCloud says that this is everything there is
    var devices: [UUID:File] = [:]      // every device that was not removed, this one included
    var photos: Set<UUID> = []
    var waited = false                  // what iCloud names and does not bring had all the time that it gets, see CloudBox.overdue

    // The devices whose files could still say something: those that are on their way, and all others when none of them could be
    // read. Then what is here can be older than what iCloud is about to bring.
    func awaited(_ mine: Set<UUID>) -> [UUID] {
        let others = devices.keys.filter { !mine.contains($0) }, silent = !others.contains { said($0) != nil }
        return devices.filter { device,file in if case .waiting = file { true } else { silent && !mine.contains(device) } }.map(\.key)
    }
    // Whether nothing that is still on its way could change something here
    func isHere(_ mine: Set<UUID>) -> Bool { waited || complete && awaited(mine).isEmpty }
    var news: [News] { devices.values.compactMap { if case .read(let news) = $0 { news } else { nil } } }
    var readAll: Bool { complete && news.count == devices.count }
    // Whether every file was read or has no say. Enough to send a picture again, and not to erase one: that device did not answer.
    var knownAll: Bool { complete && devices.values.allSatisfy { switch $0 { case .read, .earlier: true; default: false } } }
    func news(_ device: UUID) -> News? { if case .read(let news)? = devices[device] { news } else { nil } }
    // Its last word about itself, also in a file of a key that is over
    func said(_ device: UUID) -> News? { switch devices[device] { case .read(let news)?, .earlier(let news)?: news; default: nil } }
}

// What this device keeps in its own Keychain. It never goes down, so it shows that a vault is older. It is
// written after the vault, and at every opening when it is behind: the app can have ended in between, and
// then `mayWrite` would leave a damaged file of this device as it is.
struct KeychainNote: Equatable, Sendable {
    var device: UUID, count: Int
    var earlier: Set<UUID> = []
}

extension VaultBody {
    // Whether the person chose the iCloud that is there now. After a change of the Apple Account it is
    // another one, and until the person has decided nothing is read from it, sent, shared or erased. The
    // Recovery Key too is shared only when this is true.
    func belongs(to account: Data) -> Bool { own.account == account }
    // The answer "Use iCloud of this account". As far as this vault knows, nothing was sent there so far.
    // `here` are the photos whose files are on this device.
    func connected(to account: Data,here: Set<UUID>) -> VaultBody {
        if belongs(to:account) { return self }
        return noting { $0.account = account; $0.unsent.formUnion(held.subtracting(good).intersection(here)); $0.damaged = [] }
    }
    func combined(with sight: Sight,now: Int) -> VaultBody {
        guard belongs(to:sight.account) else { return self }
        // A copy gives way to a file that is still on its way too, see Change.copies.
        let met = combined(with:sight.news.map(\.body),now:now)
        // Nor while its own file could not be written yet, see mayWrite.
        return (sight.isHere(mine) && (sight.complete || sight.devices[device] != nil) ? met.settledIn : met).sharingCombined(with:sight.news,now:now)
    }

    // This device's file
    func news(needed: Set<UUID>,here: Set<UUID>) -> News {
        var sent = settledIn
        (sent.own,sent.rest) = (Own(),[:])
        sent.seen[device] = count           // also without a change of its own, so that everybody knows of this device
        sent.sharing = SharingBook()        // it goes as its own field
        return News(body:sent,needed:needed.subtracting(good),missing:held.subtracting(good).subtracting(here),damaged:own.damaged,sharing:sharing.sent)
    }
    // Whether everything in that file is in this vault.
    func knows(_ news: News) -> Bool {
        seen.covers(news.body.seen) && good.isSuperset(of:news.body.good) && away.isSuperset(of:news.body.away) && Set(strange).isSuperset(of:news.body.strange)
            && Set(removals).isSuperset(of:news.body.removals) && news.body.labels.allSatisfy { id,label in labels[id].map { $0.newer(label) == $0 } ?? false }
    }
    // Whether this device's own file may be written over. A file that nobody can read does not know
    // more, as long as this vault is not an older one. What is still a copy, see Change.copies, waits for the files that it
    // could have to give way to: once it was sent it is a change like any other.
    func mayWrite(_ sight: Sight,_ remembered: KeychainNote?) -> Bool {
        guard belongs(to:sight.account), !needsNewName(sight,remembered) else { return false }
        guard sight.isHere(mine) || !hasCopies else { return false }
        switch sight.devices[device] {
        case nil: return sight.complete
        case .read(let news): return knows(news)
        case .broken, .earlier: return remembered?.device == device && remembered?.count == count
        case .waiting, .newer: return false
        }
    }

    // An older vault was restored when anybody knows more about this device than it does itself. Its next
    // change would get a mark that was used before, and others would take it for an old one.
    // The same for a device that was removed in Settings and is used all the same. Nobody waits for its old
    // name anymore, so under that one its answers would count for nothing.
    func needsNewName(_ sight: Sight?,_ remembered: KeychainNote?) -> Bool {
        if away.contains(device) { return true }
        if let remembered {
            // A name that this vault gave up already only means that the Keychain is behind.
            if remembered.device == device ? remembered.count > count : !own.earlier.contains(remembered.device) { return true }
        }
        guard let sight, belongs(to:sight.account) else { return false }
        return sight.news.contains { ($0.body.seen[device] ?? 0) > count || $0.body.away.contains(device) }
    }
    func renamed(_ name: UUID,_ remembered: KeychainNote?) -> VaultBody {
        var next = self
        next.own.earlier.formUnion([device])
        if let remembered { next.own.earlier.formUnion(remembered.earlier.union([remembered.device])) }
        next.own.earlier.remove(name)
        next.away.formUnion(next.own.earlier)
        // The name the person gave this device goes with it.
        if name != device, let label = labels[device] { next.labels[name] = GivenName(name:label.name,count:1); next.names[name] = label.name }
        next.device = name
        return next
    }
    // A person removed that device in Settings. Its file and its daily copies go with it, and nobody waits for it from then on.
    // It is a change of this device, with a mark of its own, so that it says what this device knew at that moment.
    func removing(_ name: UUID) -> VaultBody {
        var next = self
        next.away.insert(name)
        let pen = Pen(self)         // a new mark, as for any change
        next.seen = pen.seen
        next.removals = Self.joined(removals,[Removal(device:name,mark:pen.mark,seen:pen.seen)])
        return next
    }
    // Whether this device was removed in Settings and erases everything it keeps, to start as new. Only when nothing is lost
    // by it: the device that removed it knew every change that this vault knows, made here or anywhere, and every picture
    // and file that this device has is in iCloud's complete list, sent and not found damaged by anybody, so the last
    // picture stays there until every known device can spare it. Otherwise it takes a new name and joins again, as a
    // device that was never removed, and sends what only it has. A device that removed another one, which the removal of
    // this one did not know of, made a change that the remover did not know, so two devices that removed each other keep
    // everything. This is asked on this vault before it combines with the files that the visit read, and `removals` are
    // those that the visit knows of. A removed earlier name of this device is no removal of this device.
    func erasesItself(_ sight: Sight,_ remembered: KeychainNote?,here: Set<UUID>) -> Bool {
        guard sight.complete, removedHere(sight,remembered) else { return false }
        let pictures = held.subtracting(good).intersection(here)
        let damaged = sight.news.reduce(into:own.damaged) { $0.formUnion($1.damaged) }
        return own.unsent.isDisjoint(with:pictures) && pictures.isSubset(of:sight.photos) && damaged.isDisjoint(with:pictures)
    }
    // The first half of that: a removal of this device by another one that knew everything this vault knows. Until iCloud's
    // list is complete, such a device writes nothing, so that it neither erases itself nor takes a new name too early.
    func removedHere(_ sight: Sight,_ remembered: KeychainNote?) -> Bool {
        guard belongs(to:sight.account) else { return false }
        let names = Set([device]+(remembered.map { [$0.device] } ?? []))
        let ours = mine.union(remembered.map { $0.earlier.union([$0.device]) } ?? [])
        let removals = sight.news.reduce(self.removals) { Self.joined($0,$1.body.removals) }
        return removals.contains { names.contains($0.device) && !ours.contains($0.mark.device) && $0.seen.covers(seen) }
    }
    // The name this device gives itself in Settings, Devices. It reaches the others with its file.
    func labeled(_ name: String) -> VaultBody {
        var next = self
        next.labels[device] = GivenName(name:name,count:(labels[device]?.count ?? 0)+1)
        next.names[device] = name
        return next
    }
    // Delete the iCloud Copy: the other devices that may still use this iCloud, as Settings lists them. A device does not
    // when it was removed, or when its own file, read just now, says that it turned iCloud off. A device without a file
    // here, or whose file is late, locked with another Recovery Key or from a newer version, still counts.
    func stillUsing(_ sight: Sight) -> Set<UUID> {
        Set(seen.keys).union(sight.devices.keys).subtracting(away).subtracting(mine).filter { sight.said($0)?.off != true }
    }
    var remembered: KeychainNote { KeychainNote(device:device,count:count,earlier:own.earlier) }
    // Files of earlier names whose contents are in this device's own file by now. They are removed, and
    // their daily copies are this device's from then on.
    func earlierToRemove(_ sight: Sight) -> Set<UUID> {
        guard belongs(to:sight.account), let mine = sight.news(device) else { return [] }
        return own.earlier.filter { name in sight.news(name).map { mine.body.knows($0) } ?? false }
    }

    private func needed(_ sight: Sight) -> Set<UUID> { sight.news.reduce(into:[]) { $0.formUnion($1.body.held) } }

    // Photos from here to iCloud
    func photosToSend(here: Set<UUID>,_ sight: Sight) -> Set<UUID> {
        guard belongs(to:sight.account) else { return [] }
        let have = held.subtracting(good).intersection(here)
        // Sending again is only safe when nobody can have erased the photo unnoticed. It counts for a
        // photo that only another device still has in its vault too: this may be the last picture.
        let wanted = held.union(needed(sight)).subtracting(good).intersection(here)
        let again = sight.knownAll && sight.news.allSatisfy(knows) ? wanted.subtracting(sight.photos) : []
        return have.intersection(own.unsent).union(again)
    }
    // Somebody found these damaged. Each is written again if the file in iCloud differs from the one here.
    // This counts also when the 30 days are over here: it may be the last good copy, and it goes after this.
    func photosToCompare(here: Set<UUID>,_ sight: Sight) -> Set<UUID> {
        guard belongs(to:sight.account) else { return [] }
        return sight.news.reduce(into:Set<UUID>()) { $0.formUnion($1.damaged) }.intersection(sight.photos).intersection(here).subtracting(good)
    }
    // Photos that this device has to seal again, see toSealAgain, and whose picture never came. Nothing can
    // be sealed again here, see givingUp.
    func photosToGiveUp(here: Set<UUID>,_ sight: Sight) -> Set<UUID> {
        sight.complete && belongs(to:sight.account) ? Set(toSealAgain.map(\.id)).subtracting(here).subtracting(sight.photos) : []
    }
    // Photos from iCloud to here. What arrives is kept only if it opens with its key.
    func photosToFetch(here: Set<UUID>) -> Set<UUID> { held.subtracting(here) }

    // The end of photos. Only ever because of a deletion, never because nothing names a file: an entry
    // without its key is what a deletion leaves behind.
    private var ended: Set<UUID> {
        Set(items.flatMap(\.photos).filter { $0.file == nil }.map(\.id)).subtracting(held).subtracting(strangeIDs)
    }
    // Everything that is known here about where this photo and its item are.
    private func marks(_ photo: UUID) -> Set<Mark> {
        guard let item = items.first(where:{ $0.photos.contains { $0.id == photo } }) else { return [] }
        return Set((item.place+item.photos.first { $0.id == photo }!.state).map(\.mark))
    }
    // Whether every device that this vault knows of says yes. One without a file in the list has not answered:
    // all data in iCloud can have been deleted, or the device is in the iCloud of another Apple Account.
    private func everybody(_ sight: Sight,_ yes: (News) -> Bool) -> Bool {
        sight.readAll && Set(seen.keys).subtracting(away).subtracting(mine).allSatisfy { sight.news($0) != nil } && sight.news.allSatisfy(yes)
    }
    // `sight` is nil with iCloud off.
    func photosToErase(here: Set<UUID>,_ sight: Sight?) -> Set<UUID> {
        // The copies of the vault go first, so that none of them names what is gone.
        guard !own.unclean, sight.map({ belongs(to:$0.account) }) ?? true else { return [] }
        var over = ended.intersection(here)
        // The days are over here. The picture stays, without its key, until they are over on every device. That
        // iCloud lists it is not enough: the list can be an old one, and the file there can be damaged. Nor is it
        // that another device has the picture: two devices that each rely on the other would both erase it.
        if let sight {
            over = over.filter { photo in let marks = marks(photo); return everybody(sight) { $0.isOver(photo,marks) } }
        }
        return good.union(over).subtracting(awaiting).intersection(here)
    }
    func photosToEraseInCloud(here: Set<UUID>,needed: Set<UUID>,_ sight: Sight) -> Set<UUID> {
        guard belongs(to:sight.account) else { return [] }
        // Deleted for good, and said so in iCloud. This does not wait for anybody, except on a device
        // that put the photo back or kept it and still has to fetch the picture.
        let said = sight.news.reduce(into:Set<UUID>()) { $0.formUnion($1.body.good) }
        var erase = own.unclean ? [] : said.intersection(good).subtracting(awaiting.subtracting(here))
        // After 30 days: only when every device was read, the days are over on all of them, and no copy needs it.
        if sight.news(device) != nil {
            let used = sight.news.reduce(into:needed) { $0.formUnion($1.needed) }
            erase.formUnion(ended.subtracting(used).subtracting(good).intersection(sight.photos).filter { photo in
                let marks = marks(photo)
                return everybody(sight) { $0.isOver(photo,marks) }
            })
        }
        return erase.intersection(sight.photos)
    }

    // Copies of the vault
    var dailyCopy: VaultBody {
        var copy = news(needed:[],here:[]).body
        copy.items = copy.items.filter { $0.standing == .list }.map { item in var item = item; item.photos.removeAll { $0.standing != .list }; return item }
        return copy
    }
    // The daily copies that still hold something that was deleted for good, each as it has to be written again.
    // Every visit asks this about all copies of this device, under its earlier names too, before it erases
    // anything. No note says that they are clean: an older vault that was restored would bring an old note.
    func copiesToClean<Name: Hashable>(_ copies: [Name:VaultBody]) -> [Name:VaultBody] {
        let gone = goneItems
        return copies.filter { $0.value.items.contains { item in gone.contains(item.id) || item.photos.contains { $0.file != nil && good.contains($0.id) } } }.mapValues(cleaned)
    }
    private var goneItems: Set<UUID> { Set(items.filter { $0.standing == .gone }.map(\.id)) }
    // Whether `vault.previous` has to become a copy of the vault as it is now, because it still holds words or
    // keys that were deleted for good. Every visit asks this too, after it has combined, and trusts no note.
    // A whole vault keeps the marks of what is gone, and those are no reason. Nor is a photo that waits here
    // to be sealed again, because the new copy would hold it as well.
    // nil is a file that is there and can never be read, not one that is out of reach for a moment. What it
    // holds cannot be told, so it goes as soon as anything was ever deleted for good, and stays before that.
    func replacesPrevious(_ previous: VaultBody?) -> Bool {
        let gone = goneItems
        guard let previous else { return !good.isEmpty || !gone.isEmpty }
        let ended = good.subtracting(awaiting)
        return previous.items.contains { item in
            gone.contains(item.id) && !item.words.isEmpty || item.photos.contains { $0.file != nil && (gone.contains(item.id) || ended.contains($0.id)) && !awaiting.contains($0.id) }
        }
    }
    // A daily copy without what was deleted for good. The item is simply not in there, as if that vault had
    // never had it. A photo alone stays as an entry without its key, so `bringing` can say that it does not
    // come back. This is only for copies that items are taken from. `vault.previous` can be restored as a
    // whole and has to know of the deletion then, see replacesPrevious.
    func cleaned(_ copy: VaultBody) -> VaultBody {
        var copy = copy
        copy.good.formUnion(good)
        copy.items = copy.items.compactMap { old in
            if record(old.id)?.standing == .gone { return nil }
            var item = old
            for p in item.photos.indices where copy.good.contains(item.photos[p].id) { item.photos[p].file = nil }
            return item
        }
        return copy
    }
}

// The file in iCloud, before it is sealed with the Recovery Key.
extension News {
    init(_ json: JSON) throws {
        guard var fields = json.fields, let needed = fields["needed"]?.idSet, let missing = fields["missing"]?.idSet, let damaged = fields["damaged"]?.idSet else { throw Parts.Unreadable() }
        let last = fields["last"]?.number ?? 0, off = fields["off"] == .bool(true), sharing = fields["sharing"].flatMap(SharingBook.init)
        (fields["needed"],fields["missing"],fields["damaged"],fields["last"],fields["off"],fields["sharing"],fields["own"]) = (nil,nil,nil,nil,nil,nil,Own().json)
        try self.init(body:VaultBody(.object(fields)),needed:needed,missing:missing,damaged:damaged,last:last,off:off,sharing:sharing)
    }
    var json: JSON {
        guard case .object(var fields) = body.json else { return .null }
        (fields["own"],fields["needed"],fields["missing"],fields["damaged"]) = (nil,.ids(needed),.ids(missing),.ids(damaged))
        if last > 0 { fields["last"] = .int(last) }
        if off { fields["off"] = .bool(true) }
        if let sharing, let json = sharing.json { fields["sharing"] = json }
        return .object(fields)
    }
}
