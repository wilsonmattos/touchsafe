import Foundation

// What the random test compares the vaults with. It is written from the design notes and shares no
// rule with Core: there are no counters and no marks to combine here, only a list of everything that
// persons did, each with the complete set of what their device knew at that moment.

// A set of actions by number.
struct Acts: Equatable {
    private var words: [UInt64] = []
    func contains(_ n: Int) -> Bool { n >> 6 < words.count && words[n >> 6] & (1 << UInt64(n & 63)) != 0 }
    mutating func insert(_ n: Int) { while words.count <= n >> 6 { words.append(0) }; words[n >> 6] |= 1 << UInt64(n & 63) }
    mutating func remove(_ n: Int) { if contains(n) { words[n >> 6] &= ~(1 << UInt64(n & 63)) } }
    mutating func formUnion(_ other: Acts) {
        while words.count < other.words.count { words.append(0) }
        for i in other.words.indices { words[i] |= other.words[i] }
    }
    func with(_ n: Int) -> Acts { var next = self; next.insert(n); return next }
    static func == (a: Acts,b: Acts) -> Bool { (0..<max(a.words.count,b.words.count)).allSatisfy { ($0 < a.words.count ? a.words[$0] : 0) == ($0 < b.words.count ? b.words[$0] : 0) } }
}

final class Reference {
    enum Key: Hashable { case text(UUID), place(UUID), photo(UUID) }
    enum Value: Equatable { case text(String), list(Side), trash, good
        var isOut: Bool { self == .trash || self == .good }
    }
    // One value after one action, and exactly which earlier ones it takes the place of.
    struct Fact { let id: Int, act: Int, key: Key, value: Value, replaces: [Int], wanted: Int? }
    struct Act {
        let device: UUID, count: Int
        let known: Acts             // itself included
        var aware: Acts             // without what arrived while the person was looking at something older
        var answered: Set<UUID> = []
    }
    // `adds`: when it came in. A photo that was sealed again came in when the old one did, which only those know
    // who have heard of the sealing. `by` is the action that says so.
    struct Photo { let item: UUID; var adds: [(add: Int,by: Int)]; let content: Int; let was: Set<UUID> }
    private(set) var acts: [Act] = [], facts: [Fact] = []
    private var byKey: [Key:[Int]] = [:]
    private(set) var items: [UUID] = [], photos: [UUID:Photo] = [:], photosOf: [UUID:[UUID]] = [:]
    var emptied: Set<UUID> = []     // items whose words were dropped somewhere after a deletion
    var expired: Set<UUID> = []     // photos whose 30 days were over somewhere
    var gaveUp: Set<Int> = []       // actions of a device that had no picture to seal again. They decide about nothing

    // What an action adds. The sequence of calls is begin, then any of the others.
    func begin(_ device: UUID,_ known: Acts) -> Int {
        let n = acts.count
        let count = 1+(acts.indices.filter(known.contains).map { acts[$0].count }.max() ?? 0)
        acts.append(Act(device:device,count:count,known:known.with(n),aware:known.with(n)))
        return n
    }
    func set(_ key: Key,_ value: Value,by act: Int,replacing: [Fact],wanted: Int? = nil) {
        if case .text(let item) = key, !items.contains(item) { items.append(item) }
        byKey[key,default:[]].append(facts.count)
        facts.append(Fact(id:facts.count,act:act,key:key,value:value,replaces:replacing.map(\.id),wanted:wanted))
    }
    func add(_ photo: UUID,to item: UUID,_ side: Side,content: Int,by act: Int,adds: [Int]? = nil,was: Set<UUID> = [],wanted: Int? = nil) {
        if photos[photo] == nil { photos[photo] = Photo(item:item,adds:(adds ?? [act]).map { ($0,act) },content:content,was:was); photosOf[item,default:[]].append(photo) }
        else { photos[photo]!.adds.append((act,act)) }
        set(.photo(photo),.list(side),by:act,replacing:[],wanted:wanted)
    }
    func adds(_ photo: UUID,_ known: Acts) -> [Int] { photos[photo]!.adds.filter { known.contains($0.add) && known.contains($0.by) }.map(\.add) }
    func answer(_ photos: Set<UUID>,by act: Int) { acts[act].answered = photos }
    func unaware(_ act: Int,of late: [Int]) { for n in late { acts[act].aware.remove(n) } }

    private func newer(_ a: Int,_ b: Int) -> Bool {
        acts[a].count != acts[b].count ? acts[a].count > acts[b].count : acts[a].device.uuidString > acts[b].device.uuidString
    }
    // What stands when exactly these actions are known, the newest first.
    func standing(_ key: Key,_ known: Acts) -> [Fact] {
        let all = (byKey[key] ?? []).map { facts[$0] }.filter { known.contains($0.act) }
        let replaced = Set(all.flatMap(\.replaces))
        return all.filter { !replaced.contains($0.id) }.sorted { newer($0.act,$1.act) }
    }
    func photo(_ id: UUID,_ known: Acts) -> (standing: Standing,shown: Fact,all: [Fact])? {
        let all = standing(.photo(id),known)
        guard !all.isEmpty else { return nil }
        return (all.contains { $0.value == .good } ? .gone : all.allSatisfy { $0.value == .trash } ? .trash : .list,all.first { !$0.value.isOut } ?? all[0],all)
    }
    struct View {
        var standing: Standing, texts: [String], safe: Set<String>, deletion: Int?
        var photos: [UUID:(standing: Standing,side: Side?)] = [:]
        var asksTexts = false, asked: Set<UUID> = [], deleted = false
        var asks: Bool { asksTexts || !asked.isEmpty || deleted }
    }
    // `without`: photos that nobody can show anymore, so there is no question about them.
    func view(_ item: UUID,_ known: Acts,without: Set<UUID> = []) -> View? {
        let place = standing(.place(item),known), texts = standing(.text(item),known)
        guard !place.isEmpty else { return nil }
        let photos = (photosOf[item] ?? []).compactMap { id in photo(id,known).map { (id:id,now:$0) } }
        // Every change that is in the item now was seen by a deletion. Other deletions are no such change.
        let out = place.filter(\.value.isOut), deletions = Set(out.map(\.act))
        let changes = Set((texts+photos.flatMap(\.now.all)).map(\.act)).subtracting(deletions)
        func seen(by deletions: [Fact]) -> Bool { !deletions.isEmpty && changes.allSatisfy { change in deletions.contains { acts[$0.act].aware.contains(change) } } }
        var view = View(standing:.list,texts:[],safe:[],deletion:out.first?.act)
        if out.count == place.count, seen(by:out) { view.standing = seen(by:out.filter { $0.value == .good }) ? .gone : .trash }
        for text in texts { if case .text(let words) = text.value {
            if !view.texts.contains(words) { view.texts.append(words) }
            // Nobody who deleted the item had seen this, so nobody may have dropped it.
            if !(byKey[.place(item)] ?? []).contains(where:{ facts[$0].value.isOut && acts[facts[$0].act].aware.contains(text.act) }) { view.safe.insert(words) }
        } }
        for (id,now) in photos { if case .list(let side) = now.shown.value { view.photos[id] = (now.standing,side) } else { view.photos[id] = (now.standing,nil) } }
        guard view.standing == .list else { return view }

        view.asksTexts = view.texts.count > 1
        view.deleted = !out.isEmpty
        let here = photos.filter { $0.now.standing == .list && !without.contains($0.id) }
        for (id,now) in here where now.all.contains(where:{ $0.value != now.all[0].value }) { view.asked.insert(id) }
        func names(_ id: UUID) -> Set<UUID> { self.photos[id]!.was.union([id]) }
        func added(_ id: UUID) -> Int { self.adds(id,known).max { newer($1,$0) }! }
        let answers = acts.indices.filter { known.contains($0) && !acts[$0].answered.isEmpty }.map { acts[$0].answered }
        for (n,a) in here.enumerated() { for b in here[(n+1)...] {
            // Two that were the same photo once: it was sealed again on two devices.
            let one = added(a.id), two = added(b.id), once = self.photos[a.id]!.was.intersection(self.photos[b.id]!.was)
            guard !once.isEmpty || !acts[one].known.contains(two) && !acts[two].known.contains(one) else { continue }
            if !answers.contains(where:{ !$0.subtracting(once).isDisjoint(with:names(a.id)) && !$0.subtracting(once).isDisjoint(with:names(b.id)) }) { view.asked.formUnion([a.id,b.id]) }
        } }
        return view
    }
    func isGood(_ photo: UUID,_ known: Acts) -> Bool { (byKey[.photo(photo)] ?? []).contains { facts[$0].value == .good && known.contains(facts[$0].act) } }
    // Every Delete for Good among these actions
    func good(_ known: Acts) -> [Fact] { facts.filter { $0.value == .good && known.contains($0.act) } }

    // Why the device with these names still has to keep the picture of a photo that was deleted for good:
    // somebody put it back, no Delete for Good knew of that, and this device did it or kept or changed the
    // photo after it. `put` is the Put Back, `own` what this device did, and it has not given up since.
    func keeps(_ photo: UUID,_ known: Acts,_ names: Set<UUID>) -> [(put: Int,own: Int)] {
        guard let now = self.photo(photo,known), now.standing == .gone else { return [] }
        let ends = now.all.filter { $0.value == .good && !gaveUp.contains($0.act) }
        return now.all.flatMap { fact -> [(put: Int,own: Int)] in
            guard !fact.value.isOut, let put = fact.wanted, !ends.contains(where:{ acts[$0.act].known.contains(put) }) else { return [] }
            return [put,fact.act].filter { own in
                names.contains(acts[own].device) && !now.all.contains { gaveUp.contains($0.act) && names.contains(acts[$0.act].device) && acts[$0.act].known.contains(own) }
            }.map { (put,$0) }
        }
    }
    // The same without a Put Back that this device took back by removing the photo again. From then on it is for
    // whoever kept the photo to see that it stays. This device may still seal it, and does not have to.
    func must(_ photo: UUID,_ known: Acts,_ names: Set<UUID>) -> [(put: Int,own: Int)] {
        let all = self.photo(photo,known)?.all ?? []
        return keeps(photo,known,names).filter { put,own in
            put != own || !all.contains { $0.value == .trash && names.contains(acts[$0.act].device) && acts[$0.act].known.contains(put) }
        }
    }
    // Whether it is for this device to seal the photo again. The one that put it back comes first. The others
    // wait until that one removed the photo, gave up, or is a device that nobody waits for.
    func seals(_ photo: UUID,_ known: Acts,_ names: Set<UUID>,away: Set<UUID>) -> Bool {
        let all = self.photo(photo,known)?.all ?? []
        return keeps(photo,known,names).contains { put,own in
            let first = acts[put].device
            return names.contains(first) || away.contains(first)
                || all.contains { $0.value.isOut && acts[$0.act].device == first && acts[$0.act].known.contains(put) }
        }
    }
}
