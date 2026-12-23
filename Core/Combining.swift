import Foundation

// How the changes of several devices come together, see "How changes combine" in Design/PHOTOS.md.
//
// A version goes only when another one decided about it. Being absent on the other side says nothing:
// that device may never have had it, or may have emptied its own Trash. So the same vaults lead to
// the same result in any order and however often, and no new mark is ever made here.

extension VaultBody {
    // This vault with everything the others know. What only this device knows stays its own.
    func combined(with others: [VaultBody],now: Int) -> VaultBody {
        others.reduce(self) { $0.joined($1) }.settled(now:now,before:self)
    }
    func joined(_ other: VaultBody) -> VaultBody {
        var next = self
        next.seen.merge(other.seen,uniquingKeysWith:max)
        next.good.formUnion(other.good)
        next.away.formUnion(other.away)
        next.names.merge(other.names) { max($0,$1) }
        next.labels.merge(other.labels) { $0.newer($1) }
        for (id,label) in next.labels { next.names[id] = label.name }      // what older versions read
        next.removals = Self.joined(removals,other.removals)
        next.reader = max(reader,other.reader)          // what came in may need it
        next.strange = Self.joined(strange,other.strange)
        var all = Dictionary(uniqueKeysWithValues:items.map { ($0.id,$0) })
        for item in other.items { all[item.id] = all[item.id].map { $0.joined(item) } ?? item }
        next.items = all.values.sorted { $0.id.uuidString < $1.id.uuidString }
        return next
    }
    fileprivate static func joined(_ a: [JSON],_ b: [JSON]) -> [JSON] { Set(a+b).sorted { $0.line < $1.line } }
    static func joined(_ a: [Removal],_ b: [Removal]) -> [Removal] {
        a == b ? a : Set(a+b).sorted { ($0.mark,$0.device.uuidString,Change.json($0.seen).line) < ($1.mark,$1.device.uuidString,Change.json($1.seen).line) }
    }
    fileprivate static func joined(_ a: [String:JSON],_ b: [String:JSON]) -> [String:JSON] { a.merging(b) { $0.line > $1.line ? $0 : $1 } }

    // What time and the deletions known by now do to the vault of this device. `old` is the vault
    // before, because a deletion that is news here starts its 30 days now. This makes no mark either:
    // every device empties its own Trash only.
    static let born = 1_797_552_000         // 2026-12-18. No deletion is older than the app
    static let days30 = 30*86_400
    func settled(now: Int,before old: VaultBody) -> VaultBody { apart.timed(now:now,before:old) }
    // A picture that waited in the Trash in an item of its own, see gaining, and that came into the item it belongs to: it stays
    // there, and goes from the one in the Trash. So Delete for Good of that one takes nothing from the other. Only when that item
    // still has it: one whose days are over there has nothing left of it.
    private var apart: VaultBody {
        var records: [UUID:Int] = [:]
        for item in items { for photo in item.photos { records[photo.id,default:0] += 1 } }
        guard records.values.contains(where:{ $0 > 1 }) else { return self }
        var next = self
        let listed = Set(items.filter { $0.standing == .list }.flatMap(\.photos).filter { $0.file != nil }.map(\.id))
        for i in items.indices where items[i].standing == .trash { next.items[i].photos.removeAll { records[$0.id]! > 1 && listed.contains($0.id) } }
        return next
    }
    private func timed(now: Int,before old: VaultBody) -> VaultBody {
        var next = self
        let hadItems = Set(old.items.filter { !$0.words.isEmpty }.map(\.id)), hadPhotos = old.held
        func over(_ id: UUID,_ versions: [Change],_ had: Bool) -> Bool {
            let last = versions.filter { $0.place != .list }.newest!
            // Once over, it stays over, also when the clock was ahead and is corrected: the picture may be gone.
            // A deletion that knew of this one is another matter. In between somebody had brought it back.
            if let since = own.since[id], since.over, !last.decided(since.mark) { return true }
            func believed(_ time: Int?) -> Int? { time.flatMap { $0 >= Self.born && $0 <= now+2*86_400 ? $0 : nil } }
            let start: Int
            if let since = own.since[id], since.mark == last.mark { start = believed(since.start) ?? now }
            else { let date = believed(last.value["deleted"]?.number) ?? now; start = had ? max(date,now) : date }
            let over = now-start >= Self.days30
            next.own.since[id] = Own.Since(mark:last.mark,start:start,over:over)
            return over
        }
        for i in items.indices {
            let standing = items[i].standing
            if standing != .trash { next.own.since[items[i].id] = nil }
            if standing == .gone || standing == .trash && over(items[i].id,items[i].place,hadItems.contains(items[i].id)) {
                next.items[i].text = items[i].text.standing.map(\.bare)
                next.items[i].strange = []
                for p in items[i].photos.indices { next.items[i].photos[p].file = nil }
            }
            for photo in items[i].photos.enumerated() {
                let (p,entry) = (photo.offset,photo.element)
                if entry.standing != .trash { next.own.since[entry.id] = nil }
                if (entry.standing == .gone || good.contains(entry.id)) && !entry.awaitsSealing(by:mine) || entry.standing == .trash && over(entry.id,entry.state,hadPhotos.contains(entry.id)) {
                    next.items[i].photos[p].file = nil
                }
            }
        }
        let held = next.held.subtracting(next.good)
        next.own.unsent.formIntersection(held)
        next.own.damaged.formIntersection(held)
        // The copies of the vault were made before this was deleted for good.
        func gone(_ body: VaultBody) -> Set<UUID> { Set(body.items.filter { $0.standing == .gone }.map(\.id)) }
        if next.good != old.good || !gone(next).isSubset(of:gone(old)) || !hadPhotos.intersection(good).isSubset(of:next.held) { next.own.unclean = true }
        return next
    }
    // Days until an item or a photo leaves the Trash of this device.
    func daysLeft(_ id: UUID,now: Int) -> Int? { own.since[id].map { $0.over ? 0 : max(0,(($0.start+Self.days30-now)+86_399)/86_400) } }
}

private func versions(_ a: [Change],_ b: [Change]) -> [Change] {
    if a == b { return a }
    return (a+b.filter { !a.contains($0) }).standing.ordered
}
// The same for a text. Where one side has only the mark of a version, the other side has its words. A version
// without words takes the place of none: older words that no other words replaced are better than nothing, and
// they stay also while something else stands. Otherwise it would depend on the order whether they are still
// there when that one loses its words.
private func texts(_ a: [Change],_ b: [Change]) -> [Change] {
    if a == b { return a }
    var all: [Change] = []
    for one in a+b where !all.contains(one) {
        if one.value.isEmpty, (a+b).contains(where:{ $0.mark == one.mark && !$0.value.isEmpty }) { continue }
        all.append(one)
    }
    let standing = all.standing, words = all.filter { !$0.value.isEmpty }.standing
    return (standing+words.filter { !standing.contains($0) }).ordered
}

extension Record {
    fileprivate func joined(_ other: Record) -> Record {
        var next = self
        next.text = texts(text,other.text)
        next.place = versions(place,other.place)
        var all = Dictionary(uniqueKeysWithValues:photos.map { ($0.id,$0) })
        for photo in other.photos { all[photo.id] = all[photo.id].map { $0.joined(photo) } ?? photo }
        next.photos = all.values.sorted(by:PhotoEntry.earlier)
        next.answered = Self.largest(answered+other.answered)
        next.strange = VaultBody.joined(strange,other.strange)
        next.rest = VaultBody.joined(rest,other.rest)
        return next
    }
}
extension PhotoEntry {
    fileprivate func joined(_ other: PhotoEntry) -> PhotoEntry {
        var next = self
        next.state = versions(state,other.state)
        next.file = [file,other.file].compactMap { $0 }.max { $0.key.lexicographicallyPrecedes($1.key) }
        // Two devices can bring the same photo in again from a copy.
        next.added = added.mark < other.added.mark ? other.added : added
        next.was = was.union(other.was)
        next.rest = VaultBody.joined(rest,other.rest)
        return next
    }
}

// The warning on an item: "Changed on two devices. Choose what to keep." It is worked out from the
// marks every time. Nothing is saved about it except which photos a choice decided about together.
struct Question: Hashable, Sendable {
    struct Text: Hashable, Sendable {
        let mark: Mark                  // names this version in a choice
        let item: Item                  // its words, without photos
        let devices: [UUID]             // where it was made
        let value: [String:JSON]
    }
    struct Photo: Hashable, Sendable {
        let info: PhotoInfo
        let devices: [UUID]             // where it was added, kept or changed
        let removedOn: [UUID]           // where it was removed
    }
    let item: UUID
    let texts: [Text]                   // the newest first. With only one there is nothing to choose
    let photos: [Photo]                 // only those that there is a question about
    let deletedOn: [UUID]               // where the item was deleted. A choice keeps it; `deleting` deletes it
    let goneForGood: [UUID]             // photos of this item that were deleted for good in that deletion
    let shown: Shown
    var names: [UUID:String] = [:]      // of the devices, and which of them is this one, see named
    var here: Set<UUID> = []
}

extension Record {
    var question: Question? {
        guard standing == .list else { return nil }
        func devices(_ all: [Change]) -> [UUID] { Set(all.map(\.mark.device)).sorted { $0.uuidString < $1.uuidString } }

        var texts: [Question.Text] = []
        for version in words.reversed() where !texts.contains(where:{ $0.value == version.value }) {
            texts.append(.init(mark:version.mark,item:Self.item(id,version.value),devices:devices(words.filter { $0.value == version.value }),value:version.value))
        }
        // A photo that two devices changed in different ways, or that only one of them removed.
        let here = here
        var asked = Set(here.filter { photo in
            let first = photo.state[0]
            return photo.state.contains { $0.place != first.place || $0.place == .list && $0.side != first.side }
        }.map(\.id))
        // Photos that were added without knowing of each other, and no choice was about both. The same for one
        // photo that two devices sealed again apart. A choice from before that was about neither of the two.
        for (n,a) in here.enumerated() {
            for b in here[(n+1)...] {
                let both = a.was.intersection(b.was)
                guard a.added.apart(b.added) || !both.isEmpty else { continue }
                let one = a.was.union([a.id]).subtracting(both), two = b.was.union([b.id]).subtracting(both)
                if !answered.contains(where:{ !$0.isDisjoint(with:one) && !$0.isDisjoint(with:two) }) { asked.formUnion([a.id,b.id]) }
            }
        }
        let removals = place.filter { $0.place != .list }
        guard texts.count > 1 || !asked.isEmpty || !removals.isEmpty else { return nil }
        let ended = Set(place.filter { $0.place == .gone }.map(\.mark)), renewed = photos.reduce(into:Set<UUID>()) { $0.formUnion($1.was) }
        return Question(item:id,texts:texts,photos:here.filter { asked.contains($0.id) }.map { photo in
            let kept = photo.state.filter { $0.place == .list }
            return .init(info:photo.info,devices:devices(kept),removedOn:devices(photo.state.filter { $0.place != .list }))
        },deletedOn:devices(removals),goneForGood:photos.filter { photo in
            !renewed.contains(photo.id) && photo.state.contains { ended.contains($0.mark) }
        }.map(\.id),shown:item.shown!)
    }
}
