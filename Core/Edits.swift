import CryptoKit
import Foundation

// What a person does with the vault, see "How changes combine" and "The Trash and the end of a
// photo" in Design/PHOTOS.md. Every function returns the vault after it and writes nothing.

// All that one save changes gets the same new mark. What did not change keeps its own.
struct Pen {
    let mark: Mark, seen: Seen
    // `after`: a count that this mark has to be higher than, beside those that the vault knows
    init(_ body: VaultBody,after: Int = 0) {
        mark = Mark(count:max(body.seen.values.max() ?? 0,after)+1,device:body.device)
        seen = body.seen.merging([body.device:mark.count]) { $1 }
    }
    // `over`: the versions that this one takes the place of. It knows all that those knew. The vault knows that already, except
    // of an item that came with Get My Items, of which only the item itself says it.
    func change(_ value: [String:JSON],over old: [Change] = [],leaving left: some Sequence<Mark> = []) -> Change {
        Change(mark:mark,seen:old.reduce(seen) { $0.merging($1.seen,uniquingKeysWith:max) },left:Set(left),value:value)
    }
    // `beside`: the photos that are in the item already
    func added(_ order: Int = 0,beside photos: [PhotoEntry] = []) -> Added {
        Added(mark:mark,seen:photos.reduce(seen) { $0.merging($1.added.known,uniquingKeysWith:max) },order:order)
    }
}
extension Added { var known: Seen { seen.merging([mark.device:mark.count],uniquingKeysWith:max) } }

private extension [Change] {
    // The versions that were decided about go. The others stay, and so does the question.
    mutating func replace(_ value: [String:JSON],with pen: Pen,where decided: (Change) -> Bool) {
        let others = filter { !decided($0) }
        self = (others+[pen.change(value,over:filter(decided),leaving:others.map(\.mark))]).ordered
    }
}
private extension [String:JSON] {
    static let list: Self = ["place":.text("list")]
    static let good: Self = ["place":.text("good")]
    static func trash(_ now: Int) -> Self { ["place":.text("trash"),"deleted":.int(now)] }
    func at(_ place: Self) -> Self {
        var next = self
        for name in ["place","deleted","wanted"] { next[name] = place[name] }
        return next
    }
}

extension VaultBody {
    typealias Adding = (photo: SealedPhoto,picture: CleanPicture,side: Side)

    // The vault after one save. The result equals this one when there is nothing to save.
    // `holding`: what each new one is, by the ID of its sealed file. Without one it is a picture.
    func saving(_ item: Item,adding photos: [Adding],holding: [UUID:PhotoFile.Holds] = [:],now: Int) throws -> VaultBody {
        var next = self
        let pen = Pen(self)
        let there = record(item.id)?.photos ?? []
        let added = photos.enumerated().map { order,new in Self.entry(new.photo,new.picture.width,new.picture.height,new.side,holding[new.photo.id] ?? .picture,pen,order,beside:there) }
        let gone = Problem("A photo of this item is not in the vault. Nothing was saved. Open the item again.")
        guard let i = items.firstIndex(where:{ $0.id == item.id }) else {
            guard item.photos.isEmpty else { throw gone }
            next.items.append(Record(id:item.id,text:[pen.change(Record.words(item))],place:[pen.change(.list)],photos:added))
            return next.signed(pen,new:added)
        }
        var record = items[i]
        guard !record.isNewer else { throw Problem.newer }
        // Without `shown` the person has seen what is here now.
        let shown = item.shown ?? record.item.shown!
        guard record.standing == .list || !record.place.allSatisfy({ shown.marks.contains($0.mark) }) else { throw Problem("This item is in the Trash. Nothing was saved.") }
        let kept = Dictionary(item.photos.map { ($0.id,$0.side) },uniquingKeysWith:{ a,_ in a })
        guard Set(kept.keys).isSubset(of:shown.sides.keys) else { throw gone }

        // An edit replaces the version the person was looking at, and nothing that came after it.
        let words = Record.words(item,over:shown.text)
        func before(_ version: Change) -> Bool { shown.same.contains(version.mark) }
        // The same form saved twice says nothing new the second time.
        let again = !record.text.contains(where:before) && record.text.contains { $0.value == words }
        if words != shown.text, !again { record.text.replace(words,with:pen,where:before) }
        for p in record.photos.indices where record.photos[p].standing == .list {
            guard let was = shown.sides[record.photos[p].id] else { continue }
            // Of a kind that only a newer version knows: nothing here removes it or gives it a side.
            if case .newer = record.photos[p].file?.holds { continue }
            if let side = kept[record.photos[p].id] {
                guard side != was else { continue }
                var value = record.photos[p].state.filter { shown.marks.contains($0.mark) }.newest?.value ?? record.photos[p].shown.value
                value["side"] = .text(side.rawValue)
                record.photos[p].state.replace(value.at(value.filter { $0.key == "wanted" }.merging(.list) { $1 }),with:pen) {
                    shown.marks.contains($0.mark) && $0.place == .list && $0.side == was
                }
            } else {
                // Whoever removes a photo has seen all there was about it, so all of that goes.
                record.photos[p].state.replace(record.photos[p].shown.value.at(.trash(now)),with:pen) { shown.marks.contains($0.mark) }
            }
        }
        record.photos = (record.photos+added).sorted(by:PhotoEntry.earlier)
        guard record != items[i] else { return self }
        // The item was deleted for good while the form was open, so its words are only in the form.
        if record.words.isEmpty { record.text.replace(words,with:pen,where:before) }
        next.items[i] = record
        return next.signed(pen,new:added).settled(now:now,before:self)
    }

    // To the Trash, with its photos. What the person did not see yet keeps the item in the list.
    func deleting(_ item: Item,now: Int) throws -> VaultBody {
        try changing(item.id,now:now) { record,pen in
            guard record.standing == .list else { throw Problem("This item is in the Trash already.") }
            record.place = Self.removal(.trash(now),of:record,item.shown,pen)
        }
    }
    func puttingBack(_ item: UUID,now: Int) throws -> VaultBody {
        try changing(item,now:now) { record,pen in
            guard record.standing == .trash, !record.words.isEmpty else { throw Problem("This item is not in the Trash anymore.") }
            record.place = [pen.change(.list,over:record.place)]
            record.want(pen)
        }
    }
    func puttingBack(photo: UUID,now: Int) throws -> VaultBody {
        try changing(holder(photo)?.id,now:now) { record,pen in
            guard let p = record.photos.firstIndex(where:{ $0.id == photo }), record.photos[p].standing == .trash, record.photos[p].file != nil else {
                throw Problem("This photo is not in the Trash anymore.")
            }
            guard record.standing == .list else { throw Problem("Put the item back first.") }
            record.photos[p].state = [pen.change(record.photos[p].shown.value.at(.wanted(pen.mark)),over:record.photos[p].state)]
        }
    }

    // The first step of Delete for Good. The copies, the file in iCloud and the photo files follow,
    // see Duties.swift. The item and the keys of its photos are not in the result anymore. A photo that another item still has,
    // see VaultBody.apart, ends in this one only.
    func deletingForGood(_ item: Item,now: Int) throws -> VaultBody {
        var ended: Set<UUID> = []
        var next = try changing(item.id,now:now) { record,pen in
            guard !record.words.isEmpty else { throw Problem("This item is not in the vault anymore.") }
            guard !record.isNewer else { throw Problem.newer }
            let known = item.shown?.marks ?? record.marks
            record.place = Self.removal(.good,of:record,item.shown,pen)
            for p in record.photos.indices where record.photos[p].state.allSatisfy({ known.contains($0.mark) }) {
                record.photos[p].state = [pen.change(.good,over:record.photos[p].state)]
                ended.insert(record.photos[p].id)
            }
            ended.formUnion(record.strange.compactMap { $0.fields?["id"]?.uuid })
        }
        next.good.formUnion(ended.subtracting(items.filter { $0.id != item.id }.flatMap(\.photos).filter { $0.file != nil }.map(\.id)))
        return next.settled(now:now,before:self)
    }
    func deletingForGood(photo: UUID,now: Int) throws -> VaultBody {
        var next = try changing(holder(photo)?.id,now:now) { record,pen in
            guard let p = record.photos.firstIndex(where:{ $0.id == photo }), record.photos[p].file != nil else { throw Problem("This photo is not in the vault anymore.") }
            guard !record.isNewer else { throw Problem.newer }
            record.photos[p].state = [pen.change(.good,over:record.photos[p].state)]
        }
        next.good.insert(photo)
        return next.settled(now:now,before:self)
    }

    // An item from a daily copy or an export. Its photos must be on this device before this is saved.
    // `renewed` holds, for photos that were deleted for good, the same picture sealed again. Those
    // without one do not come back, and `missing` names them.
    func bringing(_ old: Record,renewed: [UUID:SealedPhoto],now: Int) -> (body: VaultBody,missing: [PhotoInfo]) {
        bringing(old,renewed:renewed.mapValues { Renewed(id:$0.id,key:$0.key,size:$0.file.count) },now:now)
    }
    // `away`: photos of which only damaged pictures are there. Nothing is said about them: what this vault or another device
    // knows of one stays as it is, so it is deleted nowhere by this.
    func bringing(_ old: Record,renewed: [UUID:Renewed] = [:],without away: Set<UUID> = [],now: Int) -> (body: VaultBody,missing: [PhotoInfo]) {
        if let here = record(old.id), here.standing == .list { return (self,[]) }
        guard let words = old.words.newest else { return (self,[]) }
        var next = self, missing: [PhotoInfo] = [], new: [PhotoEntry] = []
        let pen = Pen(self)
        var record = self.record(old.id) ?? Record(id:old.id,text:[],place:[],rest:old.rest)
        let there = record.photos
        record.text = [pen.change(words.value,over:record.text)]
        record.place = [pen.change(.list,over:record.place)]
        for (order,photo) in old.photos.filter({ $0.standing == .list }).enumerated() where !away.contains(photo.id) {
            guard let file = photo.file else { missing.append(photo.info); continue }
            let state = [pen.change(photo.shown.value.at(.wanted(pen.mark)),over:there.first { $0.id == photo.id }?.state ?? [])]
            if good.contains(photo.id) || renewed[photo.id] != nil {
                guard let sealed = renewed[photo.id] else { missing.append(photo.info); continue }
                new.append(PhotoEntry(id:sealed.id,file:file.resealed(key:sealed.key,size:sealed.size),added:pen.added(order,beside:there),state:state))
            } else if let p = record.photos.firstIndex(where:{ $0.id == photo.id }) {
                record.photos[p].file = file
                record.photos[p].state = state
            } else {
                record.photos.append(PhotoEntry(id:photo.id,file:file,added:pen.added(order,beside:there),was:photo.was,state:state,rest:photo.rest))
            }
        }
        record.photos = (record.photos+new).sorted(by:PhotoEntry.earlier)
        next.items.removeAll { $0.id == old.id }
        next.items.append(record)
        return (next.signed(pen,new:new).settled(now:now,before:self),missing)
    }

    // Photos that were deleted for good on another device, which did not know that somebody had put them
    // back. Their pictures stay on the device that did that, and on each that kept or changed the photo
    // after it. One of them seals it again under a new ID and key, saved like a new photo, and it takes the
    // old one's place: the device that put it back, or whoever kept it when that one does not do it anymore.
    // In an item that is in the Trash by now they wait too: a change would bring the item back.
    var awaiting: Set<UUID> { Set(items.flatMap(\.photos).filter { $0.file != nil && $0.awaitsSealing(by:mine) }.map(\.id)) }
    var toSealAgain: [PhotoEntry] {
        let waiting = awaiting
        return items.filter { $0.standing == .list }.flatMap(\.photos).filter { waiting.contains($0.id) && $0.isSealed(by:mine,away:away) }
    }
    func sealedAgain(_ old: UUID,as new: SealedPhoto,now: Int) throws -> VaultBody {
        var made: [PhotoEntry] = []
        let next = try changing(holder(old)?.id,now:now) { record,pen in
            guard let p = record.photos.firstIndex(where:{ $0.id == old }), let file = record.photos[p].file else { throw Problem("This photo is not in the vault anymore.") }
            let photo = record.photos[p]
            // It came in when the old one did. Nobody has to choose again because of this.
            made = [PhotoEntry(id:new.id,file:file.resealed(key:new.key,size:new.file.count),added:photo.added,
                               was:photo.was.union([old]),state:[pen.change(photo.shown.value.at(.list))],rest:photo.rest)]
            record.photos[p].state = [pen.change(.good,over:photo.state)]
            record.photos = (record.photos+made).sorted(by:PhotoEntry.earlier)
        }
        return next.noting { $0.unsent.insert(new.id); $0.unclean = true }.settled(now:now,before:self)
    }
    // The same without a picture: it never came to this device, and iCloud does not have it anymore. This
    // decides about nothing that anybody did with the photo, so another device that kept it can still seal it.
    func givingUp(_ old: UUID,now: Int) throws -> VaultBody {
        try changing(holder(old)?.id,now:now) { record,pen in
            for p in record.photos.indices where record.photos[p].id == old {
                let state = record.photos[p].state
                record.photos[p].state = (state+[pen.change(.good,leaving:state.map(\.mark))]).ordered
            }
        }.noting { $0.unclean = true }
    }

    // The choice of a person, see Question. It decides about what was offered and nothing else.
    // Exactly one text stays in the item. Each of the others waits in the Trash as an item of its own,
    // without photos, where it can be read and put back. `text` is nil only when there is one text anyway.
    // `photos` are those to keep, of one side or of all. The others go to the Trash of the item.
    func choosing(_ question: Question,text: Mark?,photos: Set<UUID>,now: Int) throws -> VaultBody {
        let known = question.shown.marks
        let kept = question.texts.first { $0.mark == text }
        if question.texts.count > 1 || text != nil, kept == nil { throw Problem("Choose one version of the text.") }
        var others: [Record] = []
        var next = try changing(question.item,now:now) { record,pen in
            guard record.standing == .list else { throw Problem("This item is not in the list anymore.") }
            guard !record.isNewer else { throw Problem.newer }
            if question.texts.count > 1, let kept {
                record.text.replace(kept.value,with:pen) { known.contains($0.mark) }
                for other in question.texts where other.mark != kept.mark {
                    others.append(Record(id:Self.own(question.item,other.mark),text:[pen.change(other.value)],place:[pen.change(.trash(now))]))
                }
            }
            let offered = Set(question.photos.map(\.info.id))
            for p in record.photos.indices where offered.contains(record.photos[p].id) && record.photos[p].standing == .list {
                let photo = record.photos[p], seen = photo.state.filter { known.contains($0.mark) }
                let value = (seen.filter { $0.place == .list }.newest ?? photo.shown).value
                let back = !question.deletedOn.isEmpty || seen.contains { $0.place != .list }
                let keep = back ? .wanted(pen.mark) : value.filter { $0.key == "wanted" }.merging(.list) { $1 }
                record.photos[p].state.replace(value.at(photos.contains(photo.id) ? keep : .trash(now)),with:pen) { known.contains($0.mark) }
            }
            if offered.count > 1 { record.answered = Record.largest(record.answered+[offered]) }
            if !question.deletedOn.isEmpty {
                record.place.replace(.list,with:pen) { known.contains($0.mark) }
                record.want(pen,except:offered)
            }
        }
        for record in others where !next.items.contains(where:{ $0.id == record.id }) { next.items.append(record) }
        return next.settled(now:now,before:self)
    }
    // The ID of the item that another version of a text becomes in the Trash. The same on every device, so
    // the same choice made on two of them leaves one item there and not two.
    static func own(_ item: UUID,_ mark: Mark) -> UUID {
        let bytes = Array(SHA256.hash(data:Data("\(item.uuidString) \(mark.count) \(mark.device.uuidString)".utf8)))
        return bytes.withUnsafeBytes { NSUUID(uuidBytes:$0.baseAddress!.assumingMemoryBound(to:UInt8.self)) as UUID }
    }

    private static func removal(_ value: [String:JSON],of record: Record,_ shown: Shown?,_ pen: Pen) -> [Change] {
        let late = shown.map { record.marks.subtracting($0.marks) } ?? []
        return (record.place.filter { late.contains($0.mark) }+[pen.change(value,over:record.place.filter { !late.contains($0.mark) },leaving:late)]).ordered
    }
    private static func entry(_ photo: SealedPhoto,_ width: Int,_ height: Int,_ side: Side,_ holds: PhotoFile.Holds,_ pen: Pen,_ order: Int,beside there: [PhotoEntry]) -> PhotoEntry {
        PhotoEntry(id:photo.id,file:PhotoFile(key:photo.key,size:photo.file.count,width:width,height:height,holds:holds),added:pen.added(order,beside:there),
                   state:[pen.change(["side":.text(side.rawValue),"place":.text("list")])])
    }
    private func changing(_ id: UUID?,now: Int,_ work: (inout Record,Pen) throws -> Void) throws -> VaultBody {
        guard let i = items.firstIndex(where:{ $0.id == id }) else { throw Problem("This item is not in the vault anymore.") }
        var next = self
        let pen = Pen(self)
        try work(&next.items[i],pen)
        return next.signed(pen).settled(now:now,before:self)
    }
    private func signed(_ pen: Pen,new: [PhotoEntry] = []) -> VaultBody {
        var next = self
        next.seen = pen.seen
        next.own.unsent.formUnion(new.map(\.id))
        return next
    }
    func noting(_ work: (inout Own) -> Void) -> VaultBody { var next = self; work(&next.own); return next }
}

private extension [String:JSON] {
    static func wanted(_ mark: Mark) -> Self { ["place":.text("list"),"wanted":mark.json] }
}
private extension Change {
    // A device had no picture to seal again, see givingUp. Only this leaves the other versions of a photo that
    // is deleted for good. It is no Delete for Good that could know of a Put Back, however old that one is.
    var gaveUp: Bool { place == .gone && !left.isEmpty }
}
extension PhotoEntry {
    static func earlier(_ a: PhotoEntry,_ b: PhotoEntry) -> Bool {
        if a.added.mark != b.added.mark { return a.added.mark < b.added.mark }
        return a.added.order != b.added.order ? a.added.order < b.added.order : a.id.uuidString < b.id.uuidString
    }
    // Versions that keep a photo somebody had put back, and no Delete for Good knew of that.
    private var open: [(version: Change,wanted: Mark)] {
        guard standing == .gone else { return [] }
        let ended = state.filter { $0.place == .gone && !$0.gaveUp }
        return state.compactMap { version in
            guard version.place == .list, let wanted = version.wanted, !ended.contains(where:{ $0.decided(wanted) }) else { return nil }
            return (version,wanted)
        }
    }
    // One of `devices` did this, and did not give the photo up afterwards, see givingUp.
    private func stands(_ mark: Mark,by devices: Set<UUID>) -> Bool {
        devices.contains(mark.device) && !state.contains { $0.gaveUp && devices.contains($0.mark.device) && $0.seen.covers(mark) }
    }
    // One of `devices` put it back, or kept or changed it after that. Its picture stays there.
    func awaitsSealing(by devices: Set<UUID>) -> Bool {
        open.contains { stands($0.wanted,by:devices) || stands($0.version.mark,by:devices) }
    }
    // Whether it is for `devices` to seal it. Whoever put it back does that. Whoever only kept or changed it
    // waits until that device removed the photo again, gave it up, or is one that nobody waits for.
    func isSealed(by devices: Set<UUID>,away: Set<UUID>) -> Bool {
        open.contains { version,wanted in
            if stands(wanted,by:devices) { return true }
            guard stands(version.mark,by:devices) else { return false }
            return away.contains(wanted.device) || devices.contains(wanted.device)
                || state.contains { $0.mark.device == wanted.device && $0.place != .list && $0.seen.covers(wanted) }
        }
    }
}
extension Record {
    // Putting an item back, or keeping it against a deletion, is also said about each of its photos.
    // Only so a Delete for Good that did not know of it can tell that somebody wanted the photo.
    mutating func want(_ pen: Pen,except: Set<UUID> = []) {
        for p in photos.indices where photos[p].standing == .list && photos[p].file != nil && !except.contains(photos[p].id) {
            let shown = photos[p].shown
            photos[p].state.replace(shown.value.at(.wanted(pen.mark)),with:pen) { $0 == shown }
        }
    }
    // Sets that another one contains say nothing new.
    static func largest(_ all: [Set<UUID>]) -> [Set<UUID>] {
        let unique = Set(all)
        return unique.filter { one in !unique.contains { $0.isStrictSuperset(of:one) } }.sorted { JSON.ids($0).line < JSON.ids($1).line }
    }
}
