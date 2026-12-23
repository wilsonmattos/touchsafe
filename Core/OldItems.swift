import Foundation

// Get My Items: what a Recovery Key that was replaced still opens. It connects nothing (CloudBox.joined), but a person who
// types one on a device that is not connected, and that opens a device file at the top of iCloud, can always read what it
// opens. See "Get My Items" in Design/PHOTOS.md. iCloud is not written, no note is changed, and nothing keeps the key.

// What came, for the page. Each picture and file by its name, such as "Front picture of Harbor Bank".
struct OldItems: Equatable, Sendable {
    var items: [String] = [], pictures = 0
    var missing: [String] = []          // did not arrive, and the person went on without them
    var left: [String] = []             // of items that are here already. Those stay as they are
    var unread = Unread()               // device files at the top that may hold more
    var aside: [String] = []            // items here of which words that this device never saw went to the Trash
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
        if let words = unread.words(waiting:true) { said.append(words) }
        said.append("Daily backups and People were not read.")
        return said.joined(separator:"\n\n")
    }
}
// Some of their pictures and files did not come. Nothing was written, and the person says whether to go on without them.
struct PicturesAway: Error, Equatable, Sendable { let names: [String] }

// Device files at the top of which nobody here knows what they hold: `away`, that iCloud named and has not brought; `broken`,
// here and damaged; `newer`, written by a newer version. One whose contents are damaged shows it only when it has the key of a
// file that opens; with another key it looks like any file that this key does not open.
struct Unread: Equatable, Sendable {
    var away = 0, broken = 0, newer = 0
    var count: Int { away+broken+newer }
    // `waiting`: those that are away are named here too. The question has words of its own for them.
    func words(waiting: Bool) -> String? {
        var said: [String] = []
        let n = broken+(waiting ? away : 0)
        if n > 0 {
            said.append("The file\(n == 1 ? "" : "s") of \(n == 1 ? "1 device" : "\(n) devices") in iCloud could not be read, and may hold more items."+(waiting && away > 0 ? " Try again when iCloud has brought \(n == 1 ? "it" : "them")." : "")+" Start Over sets \(n == 1 ? "it" : "them") aside unread.")
        }
        if newer > 0 {
            said.append("The file\(newer == 1 ? "" : "s") of \(newer == 1 ? "1 device" : "\(newer) devices") in iCloud \(newer == 1 ? "is" : "are") from a newer version of TouchSafe. Update the app on this \(Device.name) to get what \(newer == 1 ? "it holds" : "they hold"). Start Over sets \(newer == 1 ? "it" : "them") aside unread.")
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
        if away > 0 { said += "\n\niCloud has not brought the file\(away == 1 ? "" : "s") of \(away == 1 ? "1 other device" : "\(away) other devices"). This key may open \(away == 1 ? "it" : "them") too. Check that this \(Device.name) is online and try again later, or go on without \(away == 1 ? "it" : "them").\n\n" }
        if others > 0 {
            said += (said.hasSuffix("\n") ? "" : " ")+"This key does not open the file\(others == 1 ? "" : "s") of \(others == 1 ? "1 other device" : "\(others) other devices")."
            let days = newest.map { max(0,Calendar.current.dateComponents([.day],from:Calendar.current.startOfDay(for:$0),to:Calendar.current.startOfDay(for:now)).day ?? 0) }
            if let days { said += " The newest was changed \(days == 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago")." }
        }
        if let words = unread.words(waiting:false) { said = said.trimmingCharacters(in:.newlines)+"\n\n"+words }
        return said.trimmingCharacters(in:.newlines)+"\n\nYou can still get the items that this one opens. It will not connect this \(Device.name), and items you deleted since may come back. People are not brought."
    }
}

extension VaultBody {
    // The list items of `old` that this device has no record of: not in the list, not in the Trash, not deleted for good here.
    // Everything else of `old` is left out, also its deletions and removed devices. An item keeps its ID, so a later connection
    // with the newer key meets the same item. It keeps its marks too when nothing of `old` stays behind (bringsAll), and then
    // what was changed there since wins without a question. Otherwise it gets marks of this device, as from an import, and
    // a question may come: to keep the old ones this device would have to say that it knows what they had seen, which includes
    // what it did not get, and a later deletion or edit here would then take that along in silence.
    // `here`: the pictures and files that this device can have now. One that is not there is named and stays out.
    func gaining(_ old: VaultBody,here: Set<UUID>,now: Int) -> (body: VaultBody,said: OldItems,pictures: [PhotoEntry]) {
        var next = self, said = OldItems(), pictures: [PhotoEntry] = []
        let whole = bringsAll(old,here:here)
        // Other words of an item, in the Trash for 30 days
        func setAside(_ words: Change,of found: Record) {
            let id = Self.own(found.id,words.mark), pen = Pen(next)
            guard next.record(id) == nil else { return }
            next.items.append(Record(id:id,text:[pen.change(words.value)],place:[pen.change(["place":.text("trash"),"deleted":.int(now)])]))
            next.seen = pen.seen
            if !said.aside.contains(found.title) { said.aside.append(found.title) }
        }
        for found in old.items where found.standing == .list && !found.words.isEmpty {
            if let mine = record(found.id) {
                guard mine.standing == .list else { continue }
                // Words that this device never saw were written on a device that may be lost. Its own stay, and those wait in the Trash.
                for words in found.words where !seen.covers(words.mark) && !mine.words.contains(where:{ $0.value == words.value }) { setAside(words,of:found) }
                said.left += found.here.filter { photo in !mine.photos.contains { $0.id == photo.id } }.map { found.name(of:$0.info) }
                continue
            }
            var new = found
            said.missing += found.here.filter { !here.contains($0.id) || good.contains($0.id) }.map { found.name(of:$0.info) }
            new.photos = found.here.filter { here.contains($0.id) && !good.contains($0.id) }
            new.strange = []
            pictures += new.photos
            said.items.append(found.title)
            guard whole else {
                next = next.bringing(new,now:now).body
                let shown = new.words.newest!
                for words in new.words where words.value != shown.value { setAside(words,of:found) }
                continue
            }
            next.items.append(new)
            // What a later change here is made over: these versions, and what they had been made over themselves. Or an edit would
            // ask a question beside words that were replaced long before. The devices that wrote them are known from now on, by
            // their names, as after any connection.
            for change in new.text+new.place+new.photos.flatMap(\.state) { next.seen.merge(change.seen.merging([change.mark.device:change.mark.count],uniquingKeysWith:max),uniquingKeysWith:max) }
            for photo in new.photos { next.seen.merge(photo.added.seen.merging([photo.added.mark.device:photo.added.mark.count],uniquingKeysWith:max),uniquingKeysWith:max) }
            for device in next.seen.keys where next.names[device] == nil { next.names[device] = old.deviceName(device) }
        }
        said.pictures = pictures.count
        guard next != self else { return (self,said,[]) }
        next.items.sort { $0.id.uuidString < $1.id.uuidString }
        next.reader = max(reader,old.reader)
        next.own.unsent.formUnion(pictures.map(\.id))       // nobody knows whether the iCloud of a later connection has them
        return (next.settled(now:now,before:self),said,pictures)
    }
    // Whether nothing of `old` stays behind that this device has not seen: each item is new here and comes with all its pictures,
    // or was seen here in every version, or has nothing left in it.
    private func bringsAll(_ old: VaultBody,here: Set<UUID>) -> Bool {
        old.strange.isEmpty && old.items.allSatisfy { item in
            guard item.strange.isEmpty else { return false }
            if record(item.id) != nil { return item.marks.union(item.photos.map(\.added.mark)).allSatisfy(seen.covers) }
            let kept = item.photos.filter { $0.file != nil }
            guard item.standing == .list, !item.words.isEmpty else { return item.words.isEmpty && kept.isEmpty }
            return kept.allSatisfy { $0.standing == .list && here.contains($0.id) && !good.contains($0.id) }
        }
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
        for round in 0..<30 {
            let left = await cloud.leftPhotos()
            for photo in wanted where !here.contains(photo.id) {
                guard let secret = photo.key else { continue }
                if folder.has(folder.photo(photo.id)) { if (try? PhotoStore.check(folder.photo(photo.id),id:photo.id,key:secret)) != nil { here.insert(photo.id) }; continue }
                for name in [CloudName.photo(photo.id)]+(left[photo.id] ?? []) {
                    guard case .data(let data,_) = await cloud.read(name,limit:PhotoStore.largest) else { continue }
                    guard pass.holds, !retired, !Task.isCancelled else { throw LockProblem.canceled }
                    guard (try? PhotoStore.check(data,id:photo.id,key:secret)) != nil else { continue }
                    try folder.locked { try folder.keepWaiting(SealedPhoto(id:photo.id,key:secret,file:data)) }
                    waiting.insert(photo.id); here.insert(photo.id)
                    break
                }
            }
            guard here.count < wanted.count, !without, round < 29 else { break }
            try await Task.sleep(for:.seconds(cloud.pace))
            guard pass.holds, !retired else { throw LockProblem.canceled }
        }
        guard without || here.count == wanted.count else { throw PicturesAway(names:body.gaining(old,here:here,now:clock()).said.missing) }
        // On the vault as it is now: something may have been saved meanwhile.
        return try pass.run {
            guard !retired, !Task.isCancelled else { throw LockProblem.canceled }
            var (next,said,pictures) = body.gaining(old,here:here,now:clock())
            said.unread = unread
            guard next != body else { return said }
            let disk = try folder.locked { () -> Data in
                let disk = try DeviceVault.writeLocked(next,in:folder,envelope:upkeep.envelope,key:upkeep.key,expecting:kept.disk)
                used = Set(pictures.map(\.id)).intersection(waiting)
                used.forEach(folder.finish)
                return disk
            }
            upkeep.written(next,disk,&kept)
            return said
        }
    }
}
