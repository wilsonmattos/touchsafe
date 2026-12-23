import Foundation

// Get My Items: what a Recovery Key that was replaced still opens. It connects nothing (CloudBox.joined), but a person who
// types one on a device that is not connected, and that opens a device file at the top of iCloud, can always read what it
// opens. See "Get My Items" in Design/PHOTOS.md. iCloud is not written, no note is changed, and nothing keeps the key.

// What came, for the page. Each picture and file by its name, such as "Front picture of Harbor Bank".
struct OldItems: Equatable, Sendable {
    var items: [String] = [], pictures = 0
    var missing: [String] = []          // did not arrive, and the person went on without them
    var removed: [String] = []          // did not arrive either, and lay in the Trash of their items. Nobody is asked about them
    var left: [String] = []             // of items that are here already. Those stay as they are
    var unread = Unread()               // device files at the top that may hold more
    var aside: [String] = []            // items here of which words that this device never saw went to the Trash
    var connects = false                // see OldKey.connects
    // In plain words
    var title: String { items.isEmpty && aside.isEmpty ? "No items are missing here" : "Your items are here" }
    var words: String {
        func some(_ names: [String]) -> String { names.prefix(5).joined(separator:", ")+(names.count > 5 ? " and \(names.count-5) more" : "") }
        var said: [String] = []
        if items.isEmpty { said.append("This key opens no items that are missing here.") }
        else { said.append((items.count == 1 ? "1 item came" : "\(items.count) items came")+(pictures == 0 ? "." : pictures == 1 ? ", with 1 picture or file." : ", with \(pictures) pictures and files.")) }
        if !aside.isEmpty { said.append("Other words of \(some(aside)) are in the Trash for 30 days.") }
        if !left.isEmpty { said.append("Not brought, because the item is here already: \(some(left)).") }
        if !missing.isEmpty { said.append("Not in iCloud: \(some(missing)).") }
        if !removed.isEmpty { said.append("Not brought, and removed from the item before: \(some(removed)).") }
        if let words = unread.words(waiting:true,startOver:!connects) { said.append(words) }
        said.append("Daily backups and People were not read.")
        return said.joined(separator:"\n\n")
    }
}
// Some of their pictures and files did not come. Nothing was written, and the person says whether to go on without them.
// The same for an item from a daily backup, which also tells those that are here and damaged, by name, and says which they are.
struct PicturesAway: Error, Equatable, Sendable { let names: [String]; var damaged: [String] = [], ids: Set<UUID> = [] }

// Device files at the top of which nobody here knows what they hold: `away`, that iCloud named and has not brought; `broken`,
// here and damaged; `newer`, written by a newer version. One whose contents are damaged shows it only when it has the key of a
// file that opens; with another key it looks like any file that this key does not open.
struct Unread: Equatable, Sendable {
    var away = 0, broken = 0, newer = 0
    var count: Int { away+broken+newer }
    // `waiting`: those that are away are named here too. The question has words of its own for them.
    // `startOver`: the page offers Start Over, which it does not when iCloud Keychain has the newer key.
    func words(waiting: Bool,startOver: Bool) -> String? {
        func over(_ n: Int) -> String { startOver ? " Start Over sets \(n == 1 ? "it" : "them") aside unread." : "" }
        var said: [String] = []
        if broken > 0 {
            said.append("The file\(broken == 1 ? "" : "s") of \(broken == 1 ? "1 device" : "\(broken) devices") in iCloud \(broken == 1 ? "is" : "are") damaged and could not be read. \(broken == 1 ? "It" : "They") may hold more items."+over(broken))
        }
        if waiting, away > 0 {
            said.append("iCloud has not brought the file\(away == 1 ? "" : "s") of \(away == 1 ? "1 device" : "\(away) devices"). \(away == 1 ? "It" : "They") may hold more items. Try again later."+over(away))
        }
        if newer > 0 {
            said.append("The file\(newer == 1 ? "" : "s") of \(newer == 1 ? "1 device" : "\(newer) devices") in iCloud \(newer == 1 ? "is" : "are") from a newer version of TouchSafe. Update the app on this \(Device.name) to get what \(newer == 1 ? "it holds" : "they hold")."+over(newer))
        }
        return said.isEmpty ? nil : said.joined(separator:"\n\n")
    }
}

extension OldKey {
    var title: String { certain ? "A newer Recovery Key replaced this one" : "A newer Recovery Key may have replaced this one" }
    func text(_ now: Date) -> String {
        var said = connects ? "The newer one is in iCloud Keychain on this \(Device.name). To connect, choose Cancel and then Connect."
            : "If another device has it, type that one: it is in Settings, under Recovery Key."
        let away = unread.away
        if away > 0 { said += "\n\niCloud has not brought the file\(away == 1 ? "" : "s") of \(away == 1 ? "1 other device" : "\(away) other devices"). This key may open \(away == 1 ? "it" : "them") too. Check that this \(Device.name) is online and try again later.\n\n" }
        if others > 0 {
            said += (said.hasSuffix("\n") ? "" : " ")+"This key does not open the file\(others == 1 ? "" : "s") of \(others == 1 ? "1 other device" : "\(others) other devices")."
            let days = newest.map { max(0,Calendar.current.dateComponents([.day],from:Calendar.current.startOfDay(for:$0),to:Calendar.current.startOfDay(for:now)).day ?? 0) }
            if let days { said += " The newest was changed \(days == 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago")." }
        }
        if let words = unread.words(waiting:false,startOver:!connects) { said = said.trimmingCharacters(in:.newlines)+"\n\n"+words }
        return said.trimmingCharacters(in:.newlines)+"\n\nYou can still get the items that this one opens. It will not connect this \(Device.name), and items you deleted since may come back. People are not brought."
    }
}

extension VaultBody {
    // The list items of `old` that this device has no record of: not in the list, not in the Trash, not deleted for good here.
    // Everything else of `old` is left out, also its deletions and removed devices. An item keeps its ID, so a later connection
    // with the newer key meets the same item, and there a question comes only when both sides changed it. It keeps its marks
    // when nothing of `old` stays behind (bringsAll). Otherwise this device would have to say with them that it knows what it
    // did not get, and a later deletion or edit here would take that along in silence. So the item comes as a copy, with marks
    // of this device, that knows about this one item what its versions knew, and gives way to them, see Change.copies.
    // `here`: the pictures and files that this device can have now. One that is not there is named and stays out. One in the
    // Trash of its item comes along into the Trash here when it can, or a deletion of the item would be about a picture that
    // nobody here saw.
    // `quiet`: a visit to iCloud found a file of a key that is over, and nobody reads what this says. Then pictures of an item that
    // is here, which this device never saw, wait in the Trash too, with other words or in an item of their own: when their device
    // only was away and comes back, the item gets them without a question, see VaultBody.apart. And somebody else can have
    // written that file, so it is not believed about what anybody has seen: all of it is a change of this device.
    func gaining(_ old: VaultBody,here: Set<UUID>,now: Int,quiet: Bool = false) -> (body: VaultBody,said: OldItems,pictures: [PhotoEntry]) {
        var next = self, said = OldItems(), pictures: [PhotoEntry] = []
        let whole = !quiet && bringsAll(old,here:here)
        // Never one with another key than the photo of that ID has here: somebody made it up.
        func comes(_ photo: PhotoEntry) -> Bool { here.contains(photo.id) && !good.contains(photo.id) && (self.photo(photo.id)?.key ?? photo.key) == photo.key }
        // Other words of an item, in the Trash for 30 days
        @discardableResult func setAside(_ words: Change,of found: Record,with photos: [PhotoEntry] = [],as other: UUID? = nil) -> Bool {
            let id = other ?? Self.own(found.id,words.mark), pen = Pen(next)
            guard next.record(id) == nil else { return false }
            next.items.append(Record(id:id,text:[pen.change(words.value)],place:[pen.change(["place":.text("trash"),"deleted":.int(now)])],photos:anew(photos,pen)))
            next.seen = pen.seen
            if !said.aside.contains(found.title) { said.aside.append(found.title) }
            return true
        }
        func anew(_ photos: [PhotoEntry],_ pen: Pen) -> [PhotoEntry] {
            photos.enumerated().map { order,photo in
                var value = photo.shown.value; value["wanted"] = nil
                return PhotoEntry(id:photo.id,file:photo.file,added:pen.added(order),state:[pen.change(value)])
            }
        }
        for found in old.items where found.standing == .list && !found.words.isEmpty {
            if let mine = record(found.id) {
                guard mine.standing != .gone else { continue }
                // Words that this device never saw were written on a device that may be lost. Its own stay, and those wait in the
                // Trash, also when the item is in the Trash itself.
                let others = found.here.filter { photo in !mine.photos.contains { $0.id == photo.id } }
                var waiting = quiet ? others.filter { photo in comes(photo) && !seen.covers(photo.added.mark) && !items.contains { $0.photos.contains { $0.id == photo.id } } } : []
                for words in found.words where !seen.covers(words.mark) && !mine.words.contains(where:{ $0.value == words.value || $0.decided(words) }) {
                    if setAside(words,of:found,with:waiting) { waiting = [] }
                }
                // Named after the picture: the words alone can wait there already, from Get My Items.
                if let first = waiting.first, let last = waiting.map(\.added.mark).max() { setAside(found.words.newest!,of:found,with:waiting,as:Self.own(first.id,last)) }
                if !quiet { said.left += others.map { found.name(of:$0.info) } }
                continue
            }
            var new = found
            said.missing += found.here.filter { !comes($0) }.map { found.name(of:$0.info) }
            said.removed += found.held.filter { $0.standing == .trash && !comes($0) && now-($0.shown.value["deleted"]?.number ?? now) < Self.days30 }.map { found.name(of:$0.info) }
            pictures += found.held.filter(comes)
            said.items.append(found.title)
            if quiet {
                let shown = found.words.newest!, pen = Pen(next)
                next.items.append(Record(id:found.id,text:[pen.change(shown.value)],place:[pen.change(["place":.text("list")])],photos:anew(found.held.filter(comes),pen)))
                next.seen = pen.seen
                for words in found.words where words.value != shown.value { setAside(words,of:found) }
                continue
            }
            guard whole else {
                let shown = found.words.newest!, listed = found.place.filter { $0.place == .list }
                let all = found.held.allSatisfy(comes) && found.strange.isEmpty, knew = found.known, pen = Pen(next,after:knew.values.max() ?? 0)
                new.text = [pen.copy(shown.value,of:found.text.filter { $0.value == shown.value },among:found.text)]
                // When something of the item stays behind, its place does not say that it knows of that. So a deletion here asks.
                new.place = [pen.copy(listed.newest?.value ?? ["place":.text("list")],of:listed,among:found.place,knowing:all ? knew : [:])]
                new.photos = found.held.filter(comes)
                for p in new.photos.indices {
                    let state = new.photos[p].state, value = new.photos[p].shown.value
                    new.photos[p].state = [pen.copy(value,of:state.filter { $0.value == value },among:state)]
                }
                new.strange = []
                next.items.append(new)
                next.seen = pen.seen
                for words in found.words where words.value != shown.value { setAside(words,of:found) }
                continue
            }
            new.photos = found.photos.filter { $0.file == nil || $0.standing == .gone || comes($0) }
            next.items.append(new)
            // What a later change here is made over: these versions, and what they had been made over themselves. Or an edit would
            // ask a question beside words that were replaced long before. The devices that wrote them are known from now on, by
            // their names, as after any connection.
            next.seen.merge(new.known,uniquingKeysWith:max)
            for device in next.seen.keys where next.names[device] == nil { next.names[device] = old.deviceName(device) }
        }
        said.pictures = pictures.filter { $0.standing == .list }.count
        guard next != self else { return (self,said,[]) }
        next.items.sort { $0.id.uuidString < $1.id.uuidString }
        next.reader = max(reader,old.reader)
        if !quiet { next.own.unsent.formUnion(pictures.map(\.id)) }      // nobody knows whether the iCloud of a later connection has them
        next = next.settled(now:now,before:self)
        let held = next.held                                // not one whose 30 days in the Trash are over
        return (next,said,pictures.filter { held.contains($0.id) })
    }
    // Whether nothing of `old` stays behind that this device has not seen: each item is new here and comes with all its pictures,
    // or was seen here in every version, or has nothing left in it.
    private func bringsAll(_ old: VaultBody,here: Set<UUID>) -> Bool {
        old.strange.isEmpty && old.items.allSatisfy { item in
            guard item.strange.isEmpty else { return false }
            if record(item.id) != nil { return item.marks.union(item.photos.map(\.added.mark)).allSatisfy(seen.covers) }
            guard item.standing == .list, !item.words.isEmpty else { return item.words.isEmpty && item.held.isEmpty }
            return item.held.allSatisfy { here.contains($0.id) && !good.contains($0.id) }
        }
    }
    // Together with all that the iCloud has which this device uses: what is still a copy now is known to nobody else, and is a
    // change of this device like any other from here on. So nothing about copies ever leaves this device: its file, its daily
    // copies and an export go through here too.
    var hasCopies: Bool { items.contains { ($0.text+$0.place+$0.photos.flatMap(\.state)).contains { !$0.copies.isEmpty } } }
    var settledIn: VaultBody {
        guard hasCopies else { return self }
        func plain(_ all: [Change]) -> [Change] { all.map { var one = $0; one.copies = []; return one } }
        var next = self
        for i in items.indices {
            (next.items[i].text,next.items[i].place) = (plain(items[i].text),plain(items[i].place))
            for p in items[i].photos.indices { next.items[i].photos[p].state = plain(items[i].photos[p].state) }
        }
        return next
    }
}
private extension Record {
    // The photos in the list or in the Trash of the item, with their keys
    var held: [PhotoEntry] { photos.filter { $0.file != nil && $0.standing != .gone } }
    // All that anybody who wrote something in this item knew then
    var known: Seen { photos.reduce((text+place+photos.flatMap(\.state)).known) { $0.merging($1.added.known,uniquingKeysWith:max) } }
}
private extension Pen {
    // A copy of `same`, all of which say this. `all`: every version there is beside them. It decides about none of those.
    func copy(_ value: [String:JSON],of same: [Change],among all: [Change],knowing: Seen? = nil) -> Change {
        let copies = same.reduce(into:Set<Mark>()) { $0.formUnion($1.copies.union([$1.mark])) }
        return Change(mark:mark,seen:(knowing ?? same.known).merging([mark.device:mark.count],uniquingKeysWith:max),
                      left:copies.union(all.map(\.mark)).union(same.flatMap(\.left)),value:value,rest:same.newest?.rest ?? [:],copies:copies)
    }
}

extension VaultVisit {
    // Each picture is fetched, proven with its own key and kept under its waiting name. Then the vault is written in one step.
    // Until then nothing has happened, and an end of the app leaves nothing. `without`: the person goes on without the ones
    // that did not come. `pass`: a lock ends it, before the whole of that step or after it.
    func oldItems(_ key: OldKey,without: Bool,while pass: StepPass) async throws -> OldItems {
        guard let cloud = cloudBox, body.own.secret == nil else { throw Problem(CloudWords.off) }
        let (news,unread) = await cloud.files(openedBy:key.password)
        guard pass.holds, !retired else { throw LockProblem.canceled }
        guard let first = news.first else { throw Problem(unread.newer > 0 ? CloudWords.newer : unread.away > 0 ? CloudWords.notBrought(unread.away) : CloudWords.wrong) }
        let old = news.dropFirst().reduce(first.body) { $0.joined($1.body) }
        let wanted = body.gaining(old,here:Set(old.items.flatMap(\.photos).map(\.id)),now:clock()).pictures
        var waiting: Set<UUID> = [], here: Set<UUID> = [], used: Set<UUID> = []
        defer { let folder = folder; waiting.subtracting(used).forEach { id in try? folder.locked { folder.dropWaiting(id) } } }
        // Those in the Trash of an item are waited for while iCloud names them. Nobody is asked about them, and the result names
        // what did not come.
        let needed = Set(wanted.filter { $0.standing == .list }.map(\.id))
        for round in 0..<30 {
            let places = await cloud.photoPlaces()
            var waits = false
            for photo in wanted where !here.contains(photo.id) {
                guard let secret = photo.key else { continue }
                if folder.opens(photo.id,secret) { here.insert(photo.id); continue }
                let (data,late) = await goodCopy(photo,places,cloud)
                guard pass.holds, !retired, !Task.isCancelled else { throw LockProblem.canceled }
                guard let data else { if late, needed.contains(photo.id) || places[photo.id] != nil { waits = true }; continue }
                // It waits for the vault, also beside a damaged one that lies here and gives way to it then.
                try folder.locked { try folder.keepWaiting(SealedPhoto(id:photo.id,key:secret,file:data),beside:true) }
                waiting.insert(photo.id); here.insert(photo.id)
            }
            guard waits, !without, round < 29 else { break }
            try await Task.sleep(for:.seconds(cloud.pace))
            guard pass.holds, !retired else { throw LockProblem.canceled }
        }
        guard without || needed.isSubset(of:here) else { throw PicturesAway(names:body.gaining(old,here:here,now:clock()).said.missing) }
        // On the vault as it is now: something may have been saved meanwhile.
        return try pass.run {
            guard !retired, !Task.isCancelled else { throw LockProblem.canceled }
            guard body.own.secret == nil else { throw Problem(CloudWords.off) }         // connected meanwhile
            var (next,said,pictures) = body.gaining(old,here:here,now:clock())
            (said.unread,said.connects) = (unread,key.connects)
            guard next != body else { return said }
            let disk = try folder.locked { () -> Data in
                let disk = try DeviceVault.writeLocked(next,in:folder,envelope:upkeep.envelope,key:upkeep.key,expecting:kept.disk)
                used = Set(pictures.map(\.id)).intersection(waiting)
                for photo in pictures where used.contains(photo.id) { folder.finish(photo.id,photo.key!) }
                return disk
            }
            upkeep.written(next,disk,&kept)
            return said
        }
    }
}
