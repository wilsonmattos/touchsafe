import Foundation

// Several devices and an iCloud, all in memory, that do random things. Core decides, this file
// carries out, and Reference.swift says what should have come out. A run follows from its seed alone,
// so nothing here goes through a Set or a Dictionary without sorting it first.

struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 ^ 0x5851_F42D_4C95_7F2D }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
    mutating func pick<T>(_ all: [T]) -> T? { all.isEmpty ? nil : all[below(all.count)] }
    mutating func uuid() -> UUID {
        let a = next(), b = next()
        func byte(_ word: UInt64,_ n: UInt64) -> UInt8 { UInt8(truncatingIfNeeded:word >> (n*8)) }
        return UUID(uuid:(byte(a,0),byte(a,1),byte(a,2),byte(a,3),byte(a,4),byte(a,5),byte(a,6),byte(a,7),byte(b,0),byte(b,1),byte(b,2),byte(b,3),byte(b,4),byte(b,5),byte(b,6),byte(b,7)))
    }
}
extension Collection where Element == UUID { var inOrder: [UUID] { sorted { $0.uuidString < $1.uuidString } } }

struct Wrong: Error { let check: String, message: String }
private struct Ended: Error {}              // the app ended in the middle

struct Counts {
    var all: [String:Int] = [:]
    mutating func add(_ name: String,_ n: Int = 1) { all[name,default:0] += n }
    mutating func add(_ other: Counts) { all.merge(other.all,uniquingKeysWith:+) }
}

final class Simulation {
    private struct Bytes: Equatable { let id: UUID, key: Data, content: Int; var ok = true }
    // A vault, and what its owner knows according to the reference. They are saved and restored together.
    private struct Learned { var act: Int, at: Int, reading: Int, had: Bool, done = false }
    private struct Saved { var body: VaultBody, known = Acts(), learned: [UUID:Learned] = [:], account: Int }  // the iCloud the person chose
    private struct Opened { let item: Item, known: Acts }
    private struct Listed { var news: News?, known: Acts }          // nil: listed, not readable yet
    private final class Device {
        let number: Int
        var alive = true, skew = 0
        var account = 0                 // the Apple Account this device is signed in with
        // On the disk
        var vault: Saved?, previous: Saved?, files: [UUID:Bytes] = [:], waiting: [UUID:Bytes] = [:]
        var remembered: KeychainNote?
        // What an older vault that was restored on it did: the actions it forgot, and the photos whose key it brought
        // back although the key was gone here and so was the picture.
        var forgotten: Set<Int> = [], returned: Set<UUID> = []
        var aside: Set<Int> = [], asideNames: Set<UUID> = []    // what a vault that was set aside knew, and its names. Its photos are in its folder, not in the app
        var had: Set<UUID> = []         // every photo whose picture was ever here
        var unreadable = false          // vault.previous is damaged
        // What iCloud has shown it so far
        var news: [UUID:Listed] = [:], broken: Set<UUID> = [], photos: Set<UUID> = [], listed = false
        // In memory
        var form: Opened?, question: (question: Question,known: Acts)?
        var backups: [(saved: Saved,files: [UUID:Bytes],remembered: KeychainNote?)] = []
        init(_ number: Int) { self.number = number }
    }
    private struct Copy { var body: VaultBody, day: Int }
    private struct Cloud {
        var news: [UUID:Listed] = [:], broken: Set<UUID> = [], photos: [UUID:Bytes] = [:], copies: [UUID:[Copy]] = [:]
    }

    private var dice: Dice, devices: [Device] = [], time = VaultBody.born+60*86_400
    // Two Apple Accounts, each with an iCloud of its own. `cloud` is the one of the device whose turn it is.
    // Changes of the account have dice of their own, so a run without any is the same run as before.
    private var clouds = [Cloud(),Cloud()], at = 0, turns: Dice, moving = false
    private var hand: Dice, byHand = false  // somebody works in the vault's folder: vault.previous stays at a restore, or is damaged
    private var apart = false               // a run that begins with one photo treated apart on three devices, see treatedApart
    private var cloud: Cloud { get { clouds[at] } _modify { yield &clouds[at] } }
    private let truth = Reference()
    private var lost: Set<UUID> = []        // photos of which the last copy or key went with a device, never through the app
    private var exports: [(record: Record,bytes: [UUID:Bytes])] = []
    private var content = 0, words = 0, ending: Int?, writes = 0
    private(set) var counts = Counts(), steps = 0
    private let speak: Bool
    private(set) var log: [String] = []
    private init(_ seed: UInt64,speak: Bool) { dice = Dice(seed); turns = Dice(seed ^ 0xA99_1E1D); hand = Dice(seed ^ 0x9E3_0115); self.speak = speak; var own = Dice(seed ^ 0xF07_0B4C); apart = own.chance(8) }

    // One run. `limit` cuts it short, which helps to find what matters in a failing one.
    static func run(_ seed: UInt64,limit: Int = .max,speak: Bool = false) -> (wrong: Wrong?,counts: Counts,steps: Int,log: [String]) {
        let run = Simulation(seed,speak:speak)
        do { try run.all(limit); return (nil,run.counts,run.steps,run.log) }
        catch let wrong as Wrong { return (wrong,run.counts,run.steps,run.log) }
        catch { return (Wrong(check:"refused",message:error.localizedDescription),run.counts,run.steps,run.log) }
    }
    private func say(_ text: @autoclosure () -> String) { if speak { log.append(text()) } }
    private func check(_ ok: Bool,_ name: String,_ message: @autoclosure () -> String) throws { if !ok { throw Wrong(check:name,message:message()) } }
    private func short(_ id: UUID) -> String { String(id.uuidString.prefix(4)) }
    private func now(_ d: Device) -> Int { time+d.skew }

    // MARK: The run

    private func all(_ limit: Int) throws {
        for n in 0..<3 { devices.append(Device(n)) }
        // Most runs begin with devices that have met, so that there is something to change apart.
        if dice.chance(80) {
            for _ in 0..<2 { try visit(devices[0]) { try self.addItem($0) } }
            for d in devices { show(d,everything:true); try visit(d) }
        }
        moving = turns.chance(30); byHand = hand.chance(25)
        if apart { try treatedApart() }
        for _ in 0..<min(limit,25+dice.below(45)) {
            if byHand, hand.chance(5), let d = hand.pick(devices.filter { $0.alive && $0.previous != nil }) { d.unreadable = true; say("device \(d.number): vault.previous is damaged"); counts.add("vault.previous damaged") }
            if moving, turns.chance(10) { let d = turns.pick(devices.filter(\.alive))!; signIn(d,1-d.account); counts.add("another Apple Account") }
            try step()
            if steps % 5 == 0 { try law() }
        }
        try meet()
    }
    // The same vaults lead to the same result in any order, in any grouping and however often. Asked about everything
    // there is in this run: the vaults of lost devices, old ones and the files in iCloud too. And about what can come
    // of them next: some have emptied their Trash, as each device does in its own time, and some, each under a name of
    // its own, changed a text and then deleted the item for good. This has dice of its own, so it changes no run.
    private func law() throws {
        var own = Dice(UInt64(writes) ^ 0x1A_37_0F)
        var all = (devices.flatMap { [$0.vault?.body,$0.previous?.body]+$0.backups.map(\.saved.body) }.compactMap { $0 }+clouds.flatMap { c in c.news.keys.inOrder.map { c.news[$0]!.news!.body } }).map { $0.news(needed:[],here:[]).body }
        guard all.count > 2 else { return }
        for n in all.indices {
            for i in all[n].items.indices where all[n].items[i].standing != .list && own.chance(30) { all[n].items[i].text = all[n].items[i].text.standing.map(\.bare) }
            guard own.chance(40), var item = own.pick(all[n].list) else { continue }
            all[n].device = own.uuid(); item.title = "text of \(n)"
            all[n] = try all[n].saving(item,adding:[],now:time)
            if own.chance(70), let item = all[n].list.first(where:{ $0.id == item.id }) { all[n] = try all[n].deletingForGood(item,now:time) }
            all[n] = all[n].news(needed:[],here:[]).body
        }
        func joined(_ some: ArraySlice<VaultBody>) -> VaultBody {
            if some.count == 1 { return some.first! }
            let cut = some.startIndex+1+own.below(some.count-1), one = joined(some[..<cut]), two = joined(some[cut...])
            return own.chance(20) ? one.joined(two).joined(one) : one.joined(two)
        }
        // Which device still has a key differs, and nothing but that.
        func line(_ body: VaultBody) -> String { JSON.list(body.items.map { item in var item = item; for p in item.photos.indices { item.photos[p].file = nil }; return item.json }).line }
        let want = joined(all[...])
        for _ in 0..<2 {
            for i in all.indices { all.swapAt(i,own.below(all.count)) }
            let got = joined(all[...])
            try check(line(got) == line(want) && got.seen == want.seen && got.good == want.good,"the order matters",Self.difference(.list(want.items.map(\.json)),.list(got.items.map(\.json))))
        }
    }
    // One device puts a photo back, another one that knows of it turns the photo, and a third that does not know
    // deletes it for good. Then the first removes it again, or it never had the picture. Left to chance that comes
    // together once in thousands of runs. What happens next is left to chance here too.
    private func treatedApart() throws {
        func meet(_ d: Device) throws { show(d,everything:true); try visit(d) }
        func change(_ d: Device,online: Bool = true,_ photo: UUID,_ work: @escaping (inout Item,Int) -> Void) throws {
            try visit(d,online:online) { d in
                guard let item = d.vault!.body.list.first(where:{ $0.photos.contains { $0.id == photo } }) else { return }
                try self.save(d,Opened(item:item,known:d.vault!.known)) { item in work(&item,item.photos.firstIndex { $0.id == photo }!) }
            }
        }
        for _ in 0..<5 where devices[0].vault?.body.list.contains(where:{ !$0.photos.isEmpty }) != true { try visit(devices[0]) { try self.addItem($0) } }
        guard let photo = devices[0].vault!.body.list.flatMap(\.photos).map(\.id).inOrder.first else { return }
        for d in devices { try meet(d) }
        try change(devices[0],photo) { $0.photos.remove(at:$1) }
        for d in devices { try meet(d) }
        // A new device that iCloud has not shown the photo yet
        let empty = dice.chance(40), put: Device
        if empty { put = Device(devices.count); devices.append(put); show(put,everything:true); put.photos = []; try visit(put) } else { put = devices[0] }
        guard put.vault!.body.photo(photo)?.standing == .trash, put.vault!.body.photo(photo)?.file != nil else { return }
        try visit(put) { try self.putBack($0,photo:photo) }
        let (good,kept) = (devices[1],devices[2])
        try meet(kept)
        let side = dice.pick(Side.allCases.filter { $0 != kept.vault!.body.photo(photo)?.shown.side })!
        try change(kept,online:dice.chance(50),photo) { $0.photos[$1].side = side }
        try visit(good,online:dice.chance(70)) { d in
            guard d.vault!.body.photo(photo)?.standing == .trash, d.vault!.body.photo(photo)?.file != nil else { return }
            try self.deletePhoto(d,photo)
        }
        if !empty, dice.chance(70) { try change(put,online:dice.chance(50),photo) { $0.photos.remove(at:$1) } }
        counts.add("one photo treated apart on three devices")
    }
    // In the settings of the system, without the app. What the old iCloud had shown is not there anymore.
    private func signIn(_ d: Device,_ account: Int) {
        d.account = account
        (d.news,d.broken,d.photos,d.listed) = ([:],[],[],false)
        say("device \(d.number): is signed in with Apple Account \(account)")
    }
    private func token(_ account: Int) -> Data { Data([UInt8(account)]) }
    // Nothing in iCloud is touched, and no photo file erased, before the person chose this account.
    private func chosen(_ d: Device,_ what: String) throws { try check(d.vault!.account == d.account,"before the person decided about the Apple Account","device \(d.number) \(what)") }
    private func step() throws {
        steps += 1
        let living = devices.filter(\.alive), d = dice.pick(living)!
        at = d.account
        // Wherever the app ends, the next visit goes on from there.
        func maybeEnding(_ work: () throws -> Void) throws {
            ending = dice.chance(18) ? dice.below(14) : nil
            defer { ending = nil }
            do { try work() } catch is Ended { counts.add("the app ended halfway"); say("  … and the app ended"); d.form = nil; d.question = nil }
        }
        switch dice.below(100) {
        case 0..<50: try maybeEnding { try self.visit(d,online:self.dice.chance(55),self.act) }
        case 50..<68: show(d); try maybeEnding { try self.visit(d) }
        case 68..<76: show(d)
        case 76..<86:
            let hours = dice.chance(50) ? 1+dice.below(30) : 24*(1+dice.below(20))
            time += hours*3600; say("\(hours) hours pass"); counts.add("time passes")
        case 86..<89:
            let days = dice.pick([0,0,0,-13,-400,1,33,400])!
            d.skew = days*86_400; say("device \(d.number): the clock is \(days) days off"); counts.add("a wrong or corrected clock")
        case 89..<92:
            if let vault = d.vault { d.backups.append((vault,d.files,d.remembered)); if d.backups.count > 3 { d.backups.removeFirst() }; say("device \(d.number): a backup is made") }
        case 92..<95: try restore(d)
        case 95: if let vault = d.vault, vault.body.count > 0, dice.chance(50) { setAside(d) }
        case 96:
            if living.count > 2 { d.alive = false; say("device \(d.number) is lost"); counts.add("a device is lost"); destroyed() }
        case 97: if living.count < 5, devices.count < 7 { devices.append(Device(devices.count)); say("device \(devices.count-1) is new"); counts.add("a new device") }
        case 98:
            // In iCloud or on its way there. Every device keeps its own copy, so this must heal.
            if let id = dice.pick(cloud.photos.keys.inOrder) { cloud.photos[id]!.ok = false; say("photo \(short(id)) is damaged in iCloud"); counts.add("a photo damaged in iCloud"); destroyed() }
        default:
            if dice.chance(15) {
                cloud = Cloud(); say("all data in iCloud is deleted"); counts.add("all of iCloud deleted"); destroyed()
            } else if let id = dice.pick(cloud.news.keys.inOrder) { 
                // It can have held the last key to a photo, after an older vault was restored on that device.
                cloud.broken.insert(id); let before = lost
                say("the file of \(short(id)) is damaged in iCloud"); counts.add("a device file damaged in iCloud"); destroyed()
                say("  … with the last key or picture of \(lost.subtracting(before).inOrder.map(short))")
            }
        }
    }
    private func restore(_ d: Device) throws {
        guard let backup = dice.pick(d.backups), d.vault != nil else { return }
        // Only the vault, or the whole folder.
        let whole = dice.chance(40)
        let previous = d.previous != nil && !d.unreadable && dice.chance(25), before = d.vault!, stays = byHand && !previous ? d.previous : nil
        if stays != nil { counts.add("an older vault restored beside a vault.previous that stays") } else { d.unreadable = false }
        if previous { d.vault = d.previous; counts.add("vault.previous restored\(d.previous!.body.good.isEmpty ? "" : ", after a Delete for Good")") }
        else { d.vault = backup.saved; if whole { d.files = backup.files } }
        d.waiting = [:]; d.form = nil; d.question = nil; d.previous = stays
        d.forgotten.formUnion(truth.acts.indices.filter { before.known.contains($0) && !d.vault!.known.contains($0) })
        d.returned.formUnion(d.vault!.body.held.subtracting(before.body.held).subtracting(d.files.keys))
        if dice.chance(40) { (d.news,d.broken,d.photos,d.listed) = ([:],[],[],false) }
        say("device \(d.number): an older vault is restored\(previous ? ", the one from before" : whole ? " with its photos" : "")"); counts.add("an older vault restored")
        // It can bring the key of a photo back that was over everywhere, and whose picture went rightly.
        for id in d.vault!.body.held.intersection(over).inOrder { over.remove(id); limit("an older vault brought an entry back whose picture was already erased",id) }
        destroyed()
        // A whole Mac from a backup: the Keychain is as old as the vault, so only iCloud can tell. Then the app is
        // opened with iCloud there. A change made before that cannot be told from an old one, see the known limits.
        let name = d.vault!.body.device, known = devices.compactMap { $0.vault?.body.seen[name] }.max() ?? 0
        let told = cloud.news.filter { !cloud.broken.contains($0.key) }.compactMap { $0.value.news!.body.seen[name] }.max() ?? 0
        if !previous, d.vault!.account == d.account, told >= known, told > d.vault!.body.count, dice.chance(40) {
            d.remembered = backup.remembered; say("device \(d.number): and an older Keychain"); counts.add("an older Keychain restored with the vault")
            show(d,everything:true); try visit(d) { try self.act($0) }       // the change comes before the news is combined
        }
    }
    // The accepted limits, each counted once for each photo.
    // Seeds 2588696, 3122564 and 3273562 fail, and the cause is known: in each the eraser had never heard of a device that
    // still had the key, which is a known limit. But the key came back to the eraser itself, so `accepted` is asked
    // about the wrong device. Seed 2356665 fails because the app ended between the vault and the Keychain, and an older
    // vault was restored then. In seed 3209827 a device with a restored older vault no longer knew that it had kept a photo.
    // See "Known limits" in Design/PHOTOS.md. No exemption was made wider for any of them.
    private func limit(_ what: String,_ id: UUID) { if limits.insert(what+id.uuidString).inserted { counts.add("exempt, known limit: "+what); say("photo \(short(id)): known limit, \(what)") } }
    private var limits: Set<String> = []
    private func setAside(_ d: Device) {
        d.aside.formUnion(truth.acts.indices.filter(d.vault!.known.contains)); d.asideNames.formUnion(d.vault!.body.mine)
        (d.vault,d.previous,d.files,d.waiting,d.form,d.question,d.backups) = (nil,nil,[:],[:],nil,nil,[]); d.unreadable = false
        say("device \(d.number): the vault is set aside"); counts.add("a vault set aside"); destroyed()
    }
    // A removed device erases everything TouchSafe keeps on it: the vault, vault.previous, its photos, the Keychain note.
    // Unlike everything outside the app, this is the app's own doing, so it must not take the last picture or key of anything.
    private func erase(_ d: Device) throws {
        destroyed(); let before = lost        // what was gone already, for example a save that the app did not finish
        d.aside.formUnion(truth.acts.indices.filter(d.vault!.known.contains)); d.asideNames.formUnion(d.vault!.body.mine)
        (d.vault,d.previous,d.files,d.waiting,d.form,d.question,d.backups,d.remembered) = (nil,nil,[:],[:],nil,nil,[],nil); d.unreadable = false
        say("device \(d.number): was removed, and erases itself"); counts.add("a removed device erases itself")
        destroyed()
        // A photo that a person deleted for good, or whose 30 days were over somewhere, may go with it: it was the last copy of nothing anybody keeps.
        let ended = lost.subtracting(before).filter { id in truth.expired.contains(id) || devices.contains { $0.vault?.body.good.contains(id) == true } || clouds.contains { $0.news.values.contains { $0.news?.body.good.contains(id) == true } } }
        if !ended.isEmpty { counts.add("exempt: a removed device erased a photo that was deleted elsewhere",ended.count) }
        // Damaged in iCloud while nobody downloaded it, so no file says so: no device can know. A known limit.
        let unseen = lost.subtracting(before).subtracting(ended).filter { id in clouds.contains { $0.photos[id]?.ok == false } }
        if !unseen.isEmpty { counts.add("exempt, known limit: a removed device erased the only good copy of a picture damaged unseen in iCloud",unseen.count) }
        let gone = lost.subtracting(before).subtracting(ended).subtracting(unseen)
        try check(gone.isEmpty,"a removed device erased the last copy","of \(gone.inOrder.map(short)), on device \(d.number)")
        try wrote()
    }
    // After something outside the app took files away: whatever nobody can open anymore is not the app's loss.
    // A waiting picture that the vault does not name is of a save that never happened. The next visit erases it.
    private func destroyed(only: UUID? = nil) {
        let living = devices.filter(\.alive)
        for id in only.map({ [$0] }) ?? Array(truth.photos.keys) where !lost.contains(id) && !over.contains(id) {
            let copy = reach.contains { clouds[$0].photos[id]?.ok == true } || living.contains { $0.files[id]?.ok == true || $0.waiting[id]?.ok == true && $0.vault?.body.held.contains(id) == true }
            let key = living.contains { $0.vault?.body.held.contains(id) == true } || reach.contains { n in clouds[n].news.contains { !clouds[n].broken.contains($0.key) && $0.value.news!.body.held.contains(id) } }
            if !copy || !key { lost.insert(id) }
        }
    }
    private var reach = [0,1]               // the accounts that somebody can still sign in with

    // MARK: iCloud, as one device sees it

    // Some of what is new arrives, in any order, and a file can be there without being readable.
    private func show(_ d: Device,everything: Bool = false) {
        at = d.account
        let me = d.vault?.body.device
        for id in Set(cloud.news.keys).union(d.news.keys).inOrder where everything || id == me || dice.chance(60) {
            if let file = cloud.news[id] {
                let late = !everything && dice.chance(12)
                d.news[id] = Listed(news:late ? nil : file.news,known:file.known)
                if cloud.broken.contains(id) && !late { d.broken.insert(id) } else { d.broken.remove(id) }
            } else { d.news[id] = nil; d.broken.remove(id) }
        }
        for id in Set(cloud.photos.keys).union(d.photos).inOrder where everything || dice.chance(60) {
            if cloud.photos[id] != nil { d.photos.insert(id) } else { d.photos.remove(id) }
        }
        if everything || dice.chance(60) {
            // Now the list is complete. It can be an old one the next time, and still say so.
            for id in cloud.news.keys.inOrder where d.news[id] == nil { d.news[id] = Listed(news:nil,known:Acts()) }
            d.listed = true
        }
        say("device \(d.number): iCloud brings news\(everything ? ", all of it" : "")")
    }
    private func sight(_ d: Device) -> Sight {
        var seen = Sight(account:token(d.account),complete:d.listed && sure,photos:d.photos)
        for (id,file) in d.news { seen.devices[id] = d.broken.contains(id) ? .broken : file.news.map(Sight.File.read) ?? .waiting }
        return seen
    }
    private var sure = true, meeting = false

    // MARK: One visit, as later code will do it. Every line that writes can be the last one.

    private func wrote() throws {
        writes += 1
        if let n = ending { ending = n-1; if n == 0 { throw Ended() } }
    }
    private func write(_ d: Device,_ next: Saved,keepPrevious: Bool = false) throws {
        var next = next
        let before = d.vault
        if meeting, let before { say("device \(d.number): writes its vault, new: \(Self.difference(before.body.json,next.body.json))") }
        try judge(d,before,&next)
        // The key of a photo comes back after the last picture went. Whoever read it first, from an old file, decides why.
        defer { for id in (d.vault?.body.held ?? []).subtracting(before?.body.held ?? []).intersection(over) where revived[id] == nil { revived[id] = .some(accepted(d,id,heard[id]!.known,heard[id]!.away)) } }
        if keepPrevious, let before { d.previous = before; d.unreadable = false; try wrote() }
        d.vault = next
        try wrote()
        try remember(d)
    }
    // The Keychain never goes down.
    private func remember(_ d: Device) throws {
        let body = d.vault!.body
        guard body.remembered != d.remembered else { return }
        if let old = d.remembered, old.device == body.device { d.remembered = KeychainNote(device:old.device,count:max(old.count,body.count),earlier:body.own.earlier) }
        else { d.remembered = body.remembered }
        try wrote()
    }
    // The first place where two vaults differ, for whoever reads a failing run.
    private static func difference(_ a: JSON,_ b: JSON) -> String {
        if let one = a.fields, let two = b.fields {
            for name in Set(one.keys).union(two.keys).sorted() where one[name] != two[name] { return name+" "+(one[name].flatMap { x in two[name].map { difference(x,$0) } } ?? (one[name] == nil ? "is new" : "is gone")) }
        }
        if let one = a.items, let two = b.items, one.count == two.count, let n = one.indices.first(where:{ one[$0] != two[$0] }) { return "\(n) "+difference(one[n],two[n]) }
        return "\(a.line.prefix(60)) became \(b.line.prefix(60))"
    }
    private func write(_ d: Device,_ next: Saved,adding new: [Bytes]) throws {
        for photo in new { d.waiting[photo.id] = photo; try wrote() }
        try write(d,next)
        for photo in new { d.waiting[photo.id] = nil; d.files[photo.id] = photo; d.had.insert(photo.id); try wrote() }
    }
    private func visit(_ d: Device,online: Bool = true,_ person: ((Device) throws -> Void)? = nil) throws {
        sure = meeting || dice.chance(80); at = d.account
        // Open. A new vault asks for its iCloud at once. After one was set aside it remembers the earlier names,
        // before it is written and the Keychain with it.
        if d.vault == nil {
            var body = VaultBody(device:dice.uuid())
            if body.needsNewName(nil,d.remembered) { body = body.renamed(body.device,d.remembered) }
            try write(d,Saved(body:body.connected(to:token(d.account),here:[]),account:d.account))
        }
        if d.vault!.body.seen.isEmpty { say("device \(d.number): has an empty vault, its name is \(short(d.vault!.body.device))") }
        for id in d.waiting.keys.inOrder {
            if d.vault!.body.held.contains(id) { d.files[id] = d.files[id] ?? d.waiting[id]; d.had.insert(id) }
            d.waiting[id] = nil
        }
        // An older vault takes a new name before anything else writes it, and the Keychain with it.
        try rename(d,online:false)
        // Another Apple Account than the one this vault was connected with. The person uses it, signs in with the
        // old one again, or decides later. Then the visit goes on, and nothing in iCloud may be touched.
        if online, d.vault!.account != d.account {
            if meeting || turns.chance(35) {
                var next = d.vault!
                next.body = next.body.connected(to:token(d.account),here:Set(d.files.keys)); next.account = d.account
                say("device \(d.number): the person chose the iCloud of account \(d.account)"); counts.add("the iCloud of another Apple Account chosen")
                try write(d,next)
            } else if turns.chance(40) { signIn(d,d.vault!.account); at = d.account; counts.add("back to the old Apple Account") }
            else { counts.add("a visit before the person decided about the Apple Account") }
        }
        // A person removed this device on another one. When nothing is lost by it, everything here goes and it starts as new.
        // Until the list is complete it writes nothing, so that it neither erases itself nor takes a new name too early.
        if online {
            let seen = sight(d)
            if d.vault!.body.erasesItself(seen,d.remembered,here:Set(d.files.keys)) { try erase(d); return }
            if !seen.complete, d.vault!.body.removedHere(seen,d.remembered) { counts.add("a removed device waits for the whole list"); return }
        }
        // iCloud can tell too, when the Keychain is as old as the vault
        if online { try rename(d,online:true) }
        // The app may have ended between the vault and the Keychain. Behind its vault, the Keychain would keep a
        // damaged file of this device in iCloud from being written again.
        try remember(d)
        try settle(d)
        if let person { try person(d) }
        guard online else { try lookAtPrevious(d); return }

        // Read the files of all devices and combine
        var seen = sight(d)
        if !seen.news.isEmpty {
            var next = d.vault!
            next.body = next.body.combined(with:seen,now:now(d))
            if next.account == d.account { for id in seen.devices.keys where seen.news(id) != nil { next.known.formUnion(d.news[id]!.known) } }
            else { try check(next.body == d.vault!.body,"before the person decided about the Apple Account","device \(d.number) reads") }
            if next.body != d.vault!.body { try write(d,next,keepPrevious:true); counts.add("combined with news") } else { d.vault = next }
        }
        // Photos that were put back while somebody deleted them for good, and whose turn it is
        let turn = Set(d.vault!.body.toSealAgain.map(\.id))
        for id in d.vault!.body.awaiting.inOrder where truth.view(truth.photos[id]!.item,d.vault!.known)?.standing == .list {
            try check(turn.contains(id) == truth.seals(id,d.vault!.known,d.vault!.body.mine,away:d.vault!.body.away),turn.contains(id) ? "sealed again out of turn" : "nobody seals it again","photo \(short(id)) on device \(d.number)")
            if !turn.contains(id) { counts.add("a photo waits for the device that put it back") }
        }
        for old in d.vault!.body.toSealAgain {
            guard let picture = d.files[old.id] else { continue }
            try sealAgain(d,old,picture)
        }
        for id in d.vault!.body.photosToGiveUp(here:Set(d.files.keys),seen).inOrder {
            try chosen(d,"gives up a photo")
            var next = d.vault!
            next.body = try next.body.givingUp(id,now:now(d))
            let act = truth.begin(next.body.device,next.known)
            // It takes the place of nothing. Whoever else kept the photo can still seal it again.
            truth.set(.photo(id),.good,by:act,replacing:[])
            truth.gaveUp.insert(act)
            next.known.insert(act)
            say("device \(d.number): gives up photo \(short(id))"); counts.add("exempt: put back without its picture on that device")
            try write(d,next)
        }
        // The copies
        // It can be restored as a whole later, so it must know of the deletion: a copy of the vault as it is now.
        try lookAtPrevious(d)
        let mayRead = d.vault!.body.belongs(to:token(d.account))
        for name in d.vault!.body.mine.inOrder where mayRead {
            try chosen(d,"reads its copies")
            let copies = cloud.copies[name] ?? []
            for (n,clean) in d.vault!.body.copiesToClean(Dictionary(uniqueKeysWithValues:copies.enumerated().map { ($0.offset,$0.element.body) })).sorted(by:{ $0.key < $1.key }) {
                // Only what was deleted for good goes. What is in the list or in the Trash stays in the copy.
                for item in copies[n].body.items where clean.record(item.id) == nil { try check(truth.view(item.id,d.vault!.known)?.standing == .gone,"a copy loses an item that was not deleted for good","\(short(item.id)) on device \(d.number)") }
                for id in copies[n].body.held.subtracting(clean.held).inOrder {
                    try check(truth.isGood(id,d.vault!.known) || truth.view(truth.photos[id]!.item,d.vault!.known)?.standing == .gone,"a copy loses a photo that was not deleted for good","\(short(id)) on device \(d.number)")
                }
                if !d.vault!.body.own.unclean { counts.add("a daily copy cleaned that an older vault took for clean") }
                cloud.copies[name]![n].body = clean; try wrote()
            }
            for copy in cloud.copies[name] ?? [] { for item in copy.body.items where !item.words.isEmpty {
                try check(truth.view(item.id,d.vault!.known)?.standing != .gone,"deleted for good and still in a copy after a visit","\(short(item.id)) on device \(d.number)")
            } }
        }
        if mayRead, d.vault!.body.own.unclean {
            var next = d.vault!
            next.body = next.body.noting { $0.unclean = false }
            try write(d,next)
        }
        // Photos from and to iCloud
        var body = d.vault!.body
        for id in body.photosToFetch(here:Set(d.files.keys)).inOrder where mayRead && d.photos.contains(id) {
            guard let file = cloud.photos[id], sure || dice.chance(50) else { continue }      // gone by now, or still on its way
            if file.ok, file.key == body.photo(id)?.key { d.files[id] = file; d.had.insert(id); body = body.noting { $0.damaged.remove(id) }; try wrote() }
            else if body.photo(id)?.file != nil, !body.good.contains(id) { body = body.noting { $0.damaged.insert(id) } }
        }
        func send(_ id: UUID) throws { try chosen(d,"sends a photo"); cloud.photos[id] = d.files[id]; d.photos.insert(id); try wrote() }
        for id in body.photosToSend(here:Set(d.files.keys),seen).inOrder {
            if !body.own.unsent.contains(id) { counts.add("a photo sent again") }
            say("device \(d.number): sends photo \(short(id))")
            try send(id)
            body = body.noting { $0.unsent.remove(id) }
        }
        // The only picture may be the one here, so this waits for nobody, whatever of the others can be read.
        for id in body.own.unsent.inOrder where mayRead { try check(d.files[id] == nil,"a photo that was never sent has to wait","\(short(id)) on device \(d.number)") }
        for id in body.photosToCompare(here:Set(d.files.keys),seen).inOrder where cloud.photos[id] != d.files[id] { counts.add("a damaged photo written again"); try send(id) }
        if body != d.vault!.body { var next = d.vault!; next.body = body; try write(d,next) }
        // One small copy for each day with changes
        let copy = body.dailyCopy, day = now(d)/86_400
        if !body.needsNewName(seen,d.remembered), cloud.copies[body.device]?.last?.body != copy, body.mayWrite(seen,d.remembered) {
            try chosen(d,"makes a daily copy")
            var all = (cloud.copies[body.device] ?? []).filter { $0.day != day }
            all.append(Copy(body:copy,day:day))
            cloud.copies[body.device] = all.suffix(30)
            try wrote()
        }
        // This device's file
        let needed = body.mine.reduce(into:Set<UUID>()) { for copy in cloud.copies[$1] ?? [] { $0.formUnion(copy.body.held) } }
        let news = body.news(needed:needed,here:Set(d.files.keys))
        if body.mayWrite(seen,d.remembered), seen.news(body.device) != news {
            try chosen(d,"sends its file")
            for id in body.held.inOrder where d.files[id] == nil && !body.good.contains(id) { try check(news.missing.contains(id),"a device does not say which picture it misses","device \(d.number): \(short(id))") }
            try check(!body.away.contains(body.device) && !seen.news.contains { $0.body.away.contains(body.device) },"a removed device goes on under its old name","device \(d.number)")
            try check(cloud.news[body.device].map { old in cloud.broken.contains(body.device) || body.knows(old.news!) } ?? true,"writes over what it does not know","device \(d.number)")
            cloud.news[body.device] = Listed(news:news,known:d.vault!.known); cloud.broken.remove(body.device)
            d.news[body.device] = cloud.news[body.device]; d.broken.remove(body.device)
            try wrote()
        }
        // Files of earlier names
        seen = sight(d)
        for name in body.earlierToRemove(seen).inOrder {
            try chosen(d,"removes an earlier file")
            if let old = cloud.copies[name] { cloud.copies[body.device] = Array((old+(cloud.copies[body.device] ?? [])).suffix(30)); cloud.copies[name] = nil; try wrote() }
            cloud.news[name] = nil; cloud.broken.remove(name); d.news[name] = nil
            counts.add("the file of an earlier name removed")
            try wrote()
        }
        // Erase
        for id in body.photosToErase(here:Set(d.files.keys),sight(d)).inOrder { try erasing(d,id,"here"); d.files[id] = nil; try last(d,id); try wrote() }
        seen = sight(d)
        for id in body.photosToEraseInCloud(here:Set(d.files.keys),needed:needed,seen).inOrder { try erasing(d,id,"in iCloud"); cloud.photos[id] = nil; d.photos.remove(id); try last(d,id); try wrote() }
    }
    // The last picture went after 30 days. That is as it should be when nobody has its key anymore. When another
    // device still has it, that is a loss: this one went by old files, or iCloud had a damaged picture.
    private func last(_ d: Device,_ id: UUID) throws {
        guard !lost.contains(id), !truth.isGood(id,d.vault!.known) else { return }
        destroyed(only:id)
        guard lost.contains(id) else { return }
        let holders = devices.filter { $0.alive && $0.vault?.body.held.contains(id) == true }
        // If the key ever came back after this, `together` finds a photo without its picture.
        // A removed device whose file is in the list all the same has an answer, and that one counts.
        let known = Set(d.vault!.body.seen.keys).union(d.news.keys), away = d.vault!.body.away.subtracting(d.news.keys)
        if holders.isEmpty { lost.remove(id); over.insert(id); revived[id] = nil; heard[id] = (known,away); counts.add("the last picture went, and nobody had it anymore"); return }
        // Deleted for good by somebody, and the others have not heard of it yet.
        if devices.contains(where:{ $0.vault?.body.good.contains(id) == true }) || clouds.contains(where:{ $0.news.values.contains { $0.news!.body.good.contains(id) } }) { counts.add("the last picture went, and it was deleted for good elsewhere"); return }
        // When all devices meet with one account, the picture can still be in the iCloud of the other one.
        if clouds.contains(where:{ $0.photos[id]?.ok == true }) { counts.add("exempt: a photo that stayed behind in another Apple Account"); return }
        let live = holders.contains { $0.vault!.body.items.contains { item in item.standing == .list && item.here.contains { $0.id == id } } }
        say("photo \(short(id)) is LOST: device \(d.number) erased the last picture, and \(holders.map(\.number)) still need it")
        // Every device that still needs it must be one of the accepted cases. One that is not makes it a failure.
        let reasons = holders.map { $0.returned.contains(id) ? Accepted.returned : accepted($0,id,known,away) }
        try check(!reasons.contains(nil),"the last picture is gone","\(short(id)), in the \(live ? "list" : "Trash") of \(holders.map(\.number)), erased by device \(d.number)")
        for reason in Set(reasons.compactMap { $0 }).sorted(by:{ $0.rawValue < $1.rawValue }) { limit(reason.rawValue,id) }
    }
    private enum Accepted: String {
        case returned = "an older vault brought an entry back whose picture was already erased"
        case unheard = "a device that the eraser had never heard of"
        case removed = "a device removed in Settings while it was used, that never had the picture"
    }
    // Why the one who erased a photo could not wait for this device. `known` and `away` are what it knew then.
    private func accepted(_ d: Device,_ id: UUID,_ known: Set<UUID>,_ away: Set<UUID>) -> Accepted? {
        // The name of a vault that was set aside says nothing about the one that came after it.
        let names = d.vault!.body.mine.subtracting(d.asideNames)
        if names.isDisjoint(with:known) { return .unheard }
        // All its names that the eraser knew were removed ones, without a file in the list.
        return names.intersection(known).isSubset(of:away) && !d.had.contains(id) ? .removed : nil
    }
    private var over: Set<UUID> = []        // the last picture went when nobody had the key
    private var heard: [UUID:(known: Set<UUID>,away: Set<UUID>)] = [:]      // what the eraser knew then
    private var revived: [UUID:Accepted?] = [:]     // why the first device that had the key again after that was not waited for
    // The vault from before, on this device. This needs no iCloud and no decision about the Apple Account.
    private func lookAtPrevious(_ d: Device) throws {
        guard let previous = d.previous else { return }
        let body = d.vault!.body
        if body.replacesPrevious(d.unreadable ? nil : previous.body) {
            if !body.own.unclean { counts.add("vault.previous replaced that an older vault took for clean") }
            if d.unreadable { counts.add("an unreadable vault.previous replaced") }
            d.previous = d.vault; d.unreadable = false; try wrote()
        }
        let now = d.previous!, name = "device \(d.number)"
        if d.unreadable { try check(body.good.isEmpty && !truth.items.contains { truth.view($0,d.vault!.known)?.standing == .gone },"an unreadable vault.previous stays after a Delete for Good",name); return }
        for item in now.body.items where !item.words.isEmpty { try check(truth.view(item.id,d.vault!.known)?.standing != .gone,"deleted for good and still in vault.previous","\(name): \(short(item.id))") }
        for id in now.body.held.inOrder where !body.awaiting.contains(id) { try check(!truth.isGood(id,d.vault!.known),"deleted for good and its key still in vault.previous","\(name): \(short(id))") }
        // It is the way back after a combination that went wrong, so it is not replaced without a reason.
        if now.known == d.vault!.known, previous.known != now.known { try check(!truth.good(d.vault!.known).isEmpty,"vault.previous replaced without a reason",name) }
    }
    private func rename(_ d: Device,online: Bool) throws {
        guard d.vault!.body.needsNewName(online ? sight(d) : nil,d.remembered) else { return }
        var next = d.vault!
        if next.body.away.contains(next.body.device) || sight(d).news.contains(where:{ $0.body.away.contains(next.body.device) }) { counts.add("a removed device came back under a new name") }
        next.body = next.body.renamed(dice.uuid(),d.remembered)
        say("device \(d.number): takes the new name \(short(next.body.device))"); counts.add("a new name after an older vault")
        try write(d,next)
    }
    private func settle(_ d: Device) throws {
        var next = d.vault!
        next.body = next.body.settled(now:now(d),before:next.body)
        if next.body != d.vault!.body { try write(d,next) }
    }
    private func sealAgain(_ d: Device,_ old: PhotoEntry,_ picture: Bytes) throws {
        var next = d.vault!
        try check(!truth.keeps(old.id,next.known,next.body.mine).isEmpty,"deleted for good and back","photo \(short(old.id)) is sealed again, and device \(d.number) neither put it back nor kept it")
        let new = Bytes(id:dice.uuid(),key:key(),content:picture.content)
        next.body = try next.body.sealedAgain(old.id,as:SealedPhoto(id:new.id,key:new.key,file:Data(count:1)),now:now(d))
        try check(truth.view(truth.photos[old.id]!.item,next.known)!.standing == .list,"the app brings an item back","device \(d.number)")
        let act = truth.begin(next.body.device,next.known), was = truth.photos[old.id]!, facts = truth.photo(old.id,next.known)!
        guard case .list(let side) = facts.shown.value else { throw Wrong(check:"deleted for good and back",message:"a photo in the Trash is sealed again") }
        truth.set(.photo(old.id),.good,by:act,replacing:facts.all)
        truth.add(new.id,to:was.item,side,content:was.content,by:act,adds:truth.adds(old.id,next.known),was:was.was.union([old.id]))
        next.known.insert(act)
        say("device \(d.number): seals photo \(short(old.id)) again as \(short(new.id))"); counts.add("a photo sealed again after Delete for Good met a Put Back")
        if !next.body.mine.contains(where:{ name in old.state.contains { $0.wanted?.device == name } }) { counts.add("a photo sealed again by a device that had only kept it") }
        try write(d,next,adding:[new])
    }

    // MARK: What a person does

    private func key() -> Data { var data = Data(); for _ in 0..<4 { withUnsafeBytes(of:dice.next()) { data.append(contentsOf:$0) } }; return data }
    private func title() -> String { words += 1; return dice.chance(15) ? "same" : "text \(words)" }
    private func picture() -> (bytes: Bytes,adding: VaultBody.Adding) {
        content += 1
        let bytes = Bytes(id:dice.uuid(),key:key(),content:content), side = dice.pick(Side.allCases)!
        return (bytes,(SealedPhoto(id:bytes.id,key:bytes.key,file:Data(count:1)),CleanPicture(jpeg:Data(),width:3,height:2),side))
    }
    private func done(_ d: Device,_ body: VaultBody,_ act: Int,_ what: String,adding new: [Bytes] = []) throws {
        var next = d.vault!
        next.body = body; next.known.insert(act)
        say("device \(d.number): \(what)")
        counts.add(String(what.prefix { $0 != ":" }))
        try write(d,next,adding:new)
    }
    private func addItem(_ d: Device) throws {
        let new = (0..<dice.below(3)).map { _ in picture() }, item = Item(id:dice.uuid(),kind:.card,title:title()), vault = d.vault!
        let body = try vault.body.saving(item,adding:new.map(\.adding),now:now(d)), act = truth.begin(vault.body.device,vault.known)
        truth.set(.text(item.id),.text(item.title),by:act,replacing:[])
        truth.set(.place(item.id),.list(.front),by:act,replacing:[])
        for photo in new { truth.add(photo.bytes.id,to:item.id,photo.adding.side,content:photo.bytes.content,by:act) }
        try done(d,body,act,"adds an item: \(short(item.id)) \(item.title) with \(new.map { short($0.bytes.id) })",adding:new.map(\.bytes))
    }
    private func act(_ d: Device) throws {
        for _ in 0..<(1+dice.below(2)) { try actOnce(d) }
        try settle(d)
    }
    private func actOnce(_ d: Device) throws {
        let vault = d.vault!, list = vault.body.list, trash = vault.body.trash
        let trashed = vault.body.items.filter { $0.standing == .list }.flatMap(\.photos).filter { $0.standing == .trash && $0.file != nil }.map(\.id).inOrder
        switch dice.below(100) {
        case 0..<7: try addItem(d)
        case 7..<42: if let item = dice.pick(list) { try save(d,Opened(item:item,known:vault.known)) }
        case 42..<48: if let item = dice.pick(list) { d.form = Opened(item:item,known:vault.known); say("device \(d.number): opens a form for \(short(item.id))"); counts.add("a form is opened") }
        case 48..<56: if let form = d.form { d.form = nil; if form.known != vault.known { counts.add("a form saved after news arrived") }; try save(d,form) }
        case 56..<66: if let item = dice.pick(list) { try delete(d,Opened(item:item,known:vault.known),forGood:false) }
        case 66..<73: if let item = dice.pick(trash) { try putBack(d,item.id) } else if let photo = dice.pick(trashed) { try putBack(d,photo:photo) }
        case 73..<75: if let photo = dice.pick(trashed) { try putBack(d,photo:photo) }
        case 75..<80: if let item = dice.pick(trash+(dice.chance(25) ? list : [])) { try delete(d,Opened(item:item,known:vault.known),forGood:true) }
        case 80..<82: if let photo = dice.pick(trashed) { try deletePhoto(d,photo) }
        case 82..<90:
            let asked = vault.body.items.compactMap(\.question)
            if d.question == nil, let question = dice.pick(asked) { d.question = (question,vault.known) }
            if let question = d.question, dice.chance(70) { d.question = nil; try choose(d,question.question,question.known) }
        case 90..<93: if vault.account == d.account, let copy = dice.pick(vault.body.mine.inOrder.flatMap { cloud.copies[$0] ?? [] }), let record = dice.pick(copy.body.items) { try bring(d,record,from:nil) }
        case 93..<95:
            if let record = dice.pick(vault.body.items.filter { $0.standing == .list }), record.here.allSatisfy({ d.files[$0.id] != nil }) {
                exports.append((record,Dictionary(uniqueKeysWithValues:record.here.map { ($0.id,d.files[$0.id]!) }))); say("device \(d.number): exports \(short(record.id))")
            }
        case 95..<97: if let export = dice.pick(exports) { try bring(d,export.record,from:export.bytes) }
        default:
            // Settings can remove a device. One that still lives erases itself when nothing is lost by it, or comes back by itself.
            if vault.account == d.account, let name = dice.pick(d.news.keys.filter { !vault.body.mine.contains($0) }.inOrder), dice.chance(40) {
                cloud.news[name] = nil; cloud.copies[name] = nil; cloud.broken.remove(name); d.news[name] = nil; d.broken.remove(name)
                say("device \(d.number): removes \(short(name))"); counts.add("a device removed in Settings"); destroyed()
                var next = d.vault!
                next.body = next.body.removing(name); next.known.insert(truth.begin(next.body.device,next.known))      // a change of its own, without a value
                try write(d,next)
            } else if dice.chance(30) {
                // And a device gives itself a name, which every device shows once it has its file.
                var next = d.vault!
                next.body = next.body.labeled(dice.pick(["Desk","Hall","Kitchen","Den"])!)
                say("device \(d.number): is called \(next.body.labels[next.body.device]!.name)"); counts.add("a device renamed in Settings")
                try write(d,next)
            }
        }
    }
    private func late(_ item: UUID,_ opened: Acts,_ known: Acts) -> [Reference.Fact] {
        let photos = truth.photosOf[item] ?? []
        return ([.text(item),.place(item)]+photos.map(Reference.Key.photo)).flatMap { truth.standing($0,known) }.filter { !opened.contains($0.act) }
    }
    private func save(_ d: Device,_ form: Opened,_ only: ((inout Item) -> Void)? = nil) throws {
        let vault = d.vault!, id = form.item.id, before = truth.view(id,form.known)!
        var item = form.item, new: [(bytes: Bytes,adding: VaultBody.Adding)] = []
        if let only { only(&item) } else {
            if dice.chance(50) { item.title = title() }
            if dice.chance(35) { new = (0...dice.below(2)).map { _ in picture() } }
            if dice.chance(20), !item.photos.isEmpty { item.photos.remove(at:dice.below(item.photos.count)) }
            if dice.chance(20), !item.photos.isEmpty { item.photos[dice.below(item.photos.count)].side = dice.pick(Side.allCases)! }
        }
        let body = try vault.body.saving(item,adding:new.map(\.adding),now:now(d))
        // Which values this says something about
        let opened = form.known, shown = form.item.title
        let texts = truth.standing(.text(id),opened).filter { $0.value == .text(shown) }, present = truth.standing(.text(id),vault.known)
        var changesText = item.title != shown && !(present.contains { $0.value == .text(item.title) } && !present.contains { fact in texts.contains { $0.id == fact.id } })
        var photos: [(id: UUID,value: Reference.Value,replaces: [Reference.Fact],wanted: Int?)] = []
        for photo in form.item.photos {
            guard let current = truth.photo(photo.id,vault.known), current.standing == .list else { continue }
            let known = truth.standing(.photo(photo.id),opened)
            if let kept = item.photos.first(where:{ $0.id == photo.id }) {
                if kept.side != photo.side {
                    let newest = current.all.first { opened.contains($0.act) } ?? current.shown
                    photos.append((photo.id,.list(kept.side),known.filter { $0.value == .list(photo.side) },newest.wanted))
                }
            } else { photos.append((photo.id,.trash,known,nil)) }
        }
        // Words that a deletion emptied on this device are written again from the form.
        if truth.emptied.contains(id) { changesText = body.record(id)!.text.contains { $0.mark.count == body.count && $0.mark.device == body.device && body.count > vault.body.count } }
        guard changesText || !photos.isEmpty || !new.isEmpty else {
            try check(body == vault.body,"a save of nothing","device \(d.number) changed \(short(id))")
            return
        }
        let act = truth.begin(vault.body.device,vault.known)
        if changesText { truth.set(.text(id),.text(item.title),by:act,replacing:texts) }
        for photo in photos { truth.set(.photo(photo.id),photo.value,by:act,replacing:photo.replaces,wanted:photo.wanted) }
        for photo in new { truth.add(photo.bytes.id,to:id,photo.adding.side,content:photo.bytes.content,by:act) }
        if before.asks { counts.add("an edit while a question is open") }
        try done(d,body,act,"saves an item: \(short(id)) \(changesText ? item.title : "-") photos \(photos.map { "\(short($0.id)) \($0.value)" }) new \(new.map { short($0.bytes.id) })",adding:new.map(\.bytes))
    }
    private func delete(_ d: Device,_ opened: Opened,forGood: Bool) throws {
        let vault = d.vault!, id = opened.item.id
        let body = forGood ? try vault.body.deletingForGood(opened.item,now:now(d)) : try vault.body.deleting(opened.item,now:now(d))
        let act = truth.begin(vault.body.device,vault.known)
        truth.unaware(act,of:late(id,opened.known,vault.known).map(\.act))
        truth.set(.place(id),forGood ? .good : .trash,by:act,replacing:truth.standing(.place(id),vault.known).filter { opened.known.contains($0.act) })
        if forGood { for photo in truth.photosOf[id] ?? [] {
            let all = truth.standing(.photo(photo),vault.known)
            if !all.isEmpty, all.allSatisfy({ opened.known.contains($0.act) }) { truth.set(.photo(photo),.good,by:act,replacing:all) }
        } }
        try done(d,body,act,forGood ? "deletes an item for good: \(short(id))" : "deletes an item: \(short(id))")
    }
    private func deletePhoto(_ d: Device,_ photo: UUID) throws {
        let vault = d.vault!, body = try vault.body.deletingForGood(photo:photo,now:now(d)), act = truth.begin(vault.body.device,vault.known)
        truth.set(.photo(photo),.good,by:act,replacing:truth.standing(.photo(photo),vault.known))
        try done(d,body,act,"deletes a photo for good: \(short(photo))")
    }
    private func want(_ photos: [UUID],_ vault: Saved,by act: Int) {
        for photo in photos {
            guard let now = truth.photo(photo,vault.known), now.standing == .list, vault.body.photo(photo)?.file != nil else { continue }
            truth.set(.photo(photo),now.shown.value,by:act,replacing:[now.shown],wanted:act)
        }
    }
    private func putBack(_ d: Device,_ item: UUID) throws {
        let vault = d.vault!, body = try vault.body.puttingBack(item,now:now(d)), act = truth.begin(vault.body.device,vault.known)
        truth.set(.place(item),.list(.front),by:act,replacing:truth.standing(.place(item),vault.known))
        want(truth.photosOf[item] ?? [],vault,by:act)
        try done(d,body,act,"puts an item back: \(short(item))")
    }
    private func putBack(_ d: Device,photo: UUID) throws {
        let vault = d.vault!, body = try vault.body.puttingBack(photo:photo,now:now(d)), act = truth.begin(vault.body.device,vault.known)
        let side = body.photo(photo)!.shown.side
        truth.set(.photo(photo),.list(side),by:act,replacing:truth.standing(.photo(photo),vault.known),wanted:act)
        try done(d,body,act,"puts a photo back: \(short(photo))")
    }
    private func choose(_ d: Device,_ question: Question,_ opened: Acts) throws {
        let vault = d.vault!, id = question.item
        guard vault.body.record(id)?.standing == .list else { return }
        let picked = dice.pick(question.texts)!, live = vault.body.list.count
        let photos = question.photos.map(\.info).filter { _ in dice.chance(50) }, offered = question.photos.map(\.info.id)
        let body = try vault.body.choosing(question,text:question.texts.count > 1 ? picked.mark : nil,photos:Set(photos.map(\.id)),now:now(d)), act = truth.begin(vault.body.device,vault.known)
        try check(body.list.count <= live,"a choice makes a second item in the list","device \(d.number): \(short(id))")
        if question.texts.count > 1 {
            truth.set(.text(id),.text(picked.item.title),by:act,replacing:truth.standing(.text(id),opened))
            for text in question.texts where text.mark != picked.mark {
                let new = VaultBody.own(id,text.mark)
                guard vault.body.record(new) == nil else { continue }
                truth.set(.text(new),.text(text.item.title),by:act,replacing:[])
                truth.set(.place(new),.trash,by:act,replacing:[])
                counts.add("a text not chosen goes to the Trash")
            }
        }
        for photo in offered {
            guard let now = truth.photo(photo,vault.known), now.standing == .list else { continue }
            let then = truth.standing(.photo(photo),opened), kept = photos.contains { $0.id == photo }
            let seen = now.all.filter { opened.contains($0.act) }, shown = seen.first { !$0.value.isOut } ?? now.shown
            let back = !question.deletedOn.isEmpty || seen.contains { $0.value.isOut }
            truth.set(.photo(photo),kept ? shown.value : .trash,by:act,replacing:then,wanted:kept ? (back ? act : shown.wanted) : nil)
        }
        if offered.count > 1 { truth.answer(Set(offered),by:act) }
        if !question.deletedOn.isEmpty {
            truth.set(.place(id),.list(.front),by:act,replacing:truth.standing(.place(id),opened))
            want((truth.photosOf[id] ?? []).filter { !offered.contains($0) },vault,by:act)
        }
        if opened != vault.known { counts.add("a choice made after news arrived") }
        try done(d,body,act,"answers a question: \(short(id)) keeps \(picked.item.title) \(photos.map { short($0.id) })")
    }
    // From a daily copy, with the photos from iCloud, or from an export, which has them inside.
    private func bring(_ d: Device,_ record: Record,from export: [UUID:Bytes]?) throws {
        let vault = d.vault!, id = record.id
        guard vault.body.record(id)?.standing != .list, !record.words.isEmpty else { return }
        var renewed: [UUID:SealedPhoto] = [:], bytes: [Bytes] = []
        for photo in record.here {
            if vault.body.good.contains(photo.id) {
                guard let old = export?[photo.id] else { continue }
                let new = Bytes(id:dice.uuid(),key:key(),content:old.content)
                renewed[photo.id] = SealedPhoto(id:new.id,key:new.key,file:Data(count:1)); bytes.append(new)
            } else if d.files[photo.id] == nil {
                guard let file = export?[photo.id] ?? (vault.account == d.account ? cloud.photos[photo.id] : nil), file.ok else { return }        // not without its photos
                bytes.append(file)
            }
        }
        let (body,_) = vault.body.bringing(record,renewed:renewed,now:now(d)), act = truth.begin(vault.body.device,vault.known)
        truth.set(.text(id),.text(record.item.title),by:act,replacing:truth.standing(.text(id),vault.known))
        truth.set(.place(id),.list(.front),by:act,replacing:truth.standing(.place(id),vault.known))
        for photo in record.here {
            if let new = renewed[photo.id] { truth.add(new.id,to:id,photo.shown.side,content:truth.photos[photo.id]!.content,by:act,wanted:act) }
            else if vault.body.good.contains(photo.id) { continue }
            else if vault.body.photo(photo.id) != nil { truth.set(.photo(photo.id),.list(photo.shown.side),by:act,replacing:truth.standing(.photo(photo.id),vault.known),wanted:act) }
            else { truth.add(photo.id,to:id,photo.shown.side,content:truth.photos[photo.id]!.content,by:act,wanted:act) }
        }
        // They are back once the vault names them, also when the app ends right after that.
        defer { if d.vault!.known.contains(act) { for photo in record.here where cloud.photos[photo.id]?.ok == true || export != nil { lost.remove(photo.id); over.remove(photo.id) } } }
        try done(d,body,act,"\(export == nil ? "takes an item from a daily copy" : "imports an item"): \(short(id))",adding:bytes)
    }

    // MARK: What must hold at every write

    private func judge(_ d: Device,_ before: Saved?,_ next: inout Saved) throws {
        let body = next.body, known = next.known, here = now(d)
        for item in body.items where item.words.isEmpty { truth.emptied.insert(item.id) }
        var left = Set(body.items.map(\.id))
        for id in truth.items {
            // Deleted everywhere it ever was, the 30 days over, and only then the item turned out to have been changed elsewhere.
            let faded = Set(body.record(id)?.photos.filter { $0.file == nil && truth.expired.contains($0.id) }.map(\.id) ?? [])
            guard let want = truth.view(id,known,without:faded) else { continue }
            guard let record = body.record(id) else { throw Wrong(check:"an item is missing",message:"device \(d.number): \(short(id))") }
            left.remove(id)
            let name = "device \(d.number), item \(short(id))"
            try check(record.standing == want.standing,"in the wrong place","\(name) is \(record.standing), should be \(want.standing)")
            for (photo,now) in want.photos.sorted(by:{ $0.key.uuidString < $1.key.uuidString }) {
                guard let entry = record.photos.first(where:{ $0.id == photo }) else { throw Wrong(check:"a photo is missing",message:"\(name): \(short(photo))") }
                try check(entry.standing == now.standing,"a photo in the wrong place","\(name): \(short(photo)) is \(entry.standing), should be \(now.standing)")
                if now.standing == .list { try check(entry.shown.side == now.side,"another side","\(name): \(short(photo))") }
                if now.standing == .list, want.standing == .list { try check(entry.file != nil || faded.contains(photo),"a key is gone","\(name): \(short(photo))") }
                if now.standing == .gone, want.standing == .list, entry.file == nil, !faded.contains(photo), before?.body.held.contains(photo) == true {
                    try check(truth.keeps(photo,known,body.mine).isEmpty,"the key of a photo that this device kept is gone","\(name): \(short(photo))")
                }
            }
            try check(record.photos.count == want.photos.count,"a photo too many",name)
            let question = record.question
            if want.standing == .list {
                let texts = question?.texts.map(\.item.title) ?? record.words.newest.map { [Record.item(id,$0.value).title] } ?? []
                if truth.emptied.contains(id) { try check(!texts.isEmpty && want.safe.isSubset(of:texts),"a text is lost","\(name): \(texts), should have \(want.safe.sorted())") }
                else {
                    try check(Set(texts) == Set(want.texts),"a text is lost or back","\(name): \(texts), should be \(want.texts)")
                    try check(record.item.title == want.texts[0],"another text is shown","\(name): \(record.item.title), should be \(want.texts[0])")
                    try check((question?.texts.count ?? 1 > 1) == want.asksTexts,"a wrong question",name)
                }
                try check(Set(question?.photos.map(\.info.id) ?? []) == want.asked,"a wrong question about photos","\(name): \(question?.photos.map { short($0.info.id) } ?? []), should be \(want.asked.inOrder.map(short))")
                try check((question?.deletedOn.isEmpty ?? true) == !want.deleted,"a wrong question about a deletion",name)
                if question != nil { counts.add("a vault with an open question") }
            } else { try check(question == nil,"a question about a deleted item",name) }
        }
        try check(left.isEmpty,"an item too many","device \(d.number)")
        try check(body.good == Set(truth.photos.keys.filter { truth.isGood($0,known) }),"the list of what was deleted for good","device \(d.number)")

        // The 30 days, counted here by the true time and by what the clock of this device showed
        let held = before?.body.held ?? []
        func learn(_ id: UUID,_ act: Int?,_ had: Bool) {
            guard let act else { next.learned[id] = nil; return }
            if next.learned[id]?.act != act { next.learned[id] = Learned(act:act,at:time,reading:here,had:had) }
            else if let old = next.learned[id], old.reading < VaultBody.born || old.reading > here+2*86_400 { next.learned[id]!.reading = here }
        }
        func over(_ id: UUID,_ what: String) throws {
            guard let since = next.learned[id] else { throw Wrong(check:"gone without a deletion",message:"device \(d.number): \(what) \(short(id))") }
            next.learned[id]!.done = true
            if time-since.at >= VaultBody.days30 { counts.add("30 days are over"); return }
            if !since.had { counts.add("exempt: a device that never had it counts from the date of the deletion"); return }
            if here-since.reading >= VaultBody.days30 { counts.add("exempt: its own clock was ahead"); return }
            throw Wrong(check:"gone before its 30 days were over",message:"device \(d.number): \(what) \(short(id)) after \((time-since.at)/86_400) days")
        }
        for id in truth.items {
            guard let want = truth.view(id,known) else { continue }
            let old = before?.body.record(id), had = old.map { !$0.words.isEmpty } ?? false
            learn(id,want.standing == .trash ? want.deletion : nil,had)
            // The same deletion, and nobody changed anything since: what was over here does not come back.
            try check(next.learned[id]?.done != true || body.record(id)?.words.isEmpty != false,"days that were over began again","device \(d.number), item \(short(id))")
            if had, body.record(id)?.words.isEmpty == true, want.standing != .gone { try over(id,"item") }
            for (photo,now) in want.photos.sorted(by:{ $0.key.uuidString < $1.key.uuidString }) {
                if body.photo(photo)?.file == nil, now.standing == .trash || want.standing == .trash { truth.expired.insert(photo) }
                learn(photo,now.standing == .trash ? truth.photo(photo,known)!.all[0].act : nil,held.contains(photo))
                if held.contains(photo), body.photo(photo)?.file == nil, now.standing != .gone { truth.expired.insert(photo); if next.learned[photo] != nil, (try? over(photo,"photo")) != nil { continue }; try over(want.standing == .trash ? id : photo,"photo") }
            }
        }
    }
    private func erasing(_ d: Device,_ id: UUID,_ place: String) throws {
        let vault = d.vault!
        try chosen(d,"erases a photo \(place)")
        say("device \(d.number): erases photo \(short(id)) \(place)"); counts.add("a photo erased \(place)")
        guard let photo = truth.photos[id] else { throw Wrong(check:"erased without a deletion",message:"an unknown photo \(place)") }
        // Whoever put it back, kept it or changed it keeps the picture until it is sealed again.
        if place == "here", !truth.expired.contains(id), truth.view(photo.item,vault.known)?.standing != .gone {
            let kept = truth.must(id,vault.known,vault.body.mine)
            if !kept.isEmpty { try check(kept.allSatisfy { $0.put == $0.own && d.forgotten.contains($0.put) },"a device erases a photo that it kept","device \(d.number): \(short(id))"); limit("a Put Back forgotten with an older vault",id) }
        }
        guard !truth.isGood(id,vault.known) else { return }
        // An older vault can lie beside newer photos. What it does not name is not deleted.
        guard let now = truth.photo(id,vault.known) else { throw Wrong(check:"erased without a deletion",message:"device \(d.number) does not know \(short(id)) \(place)") }
        let gone = truth.expired.contains(id) || now.standing != .list || truth.view(photo.item,vault.known)?.standing != .list
        try check(gone && !vault.body.held.contains(id),"erased without a deletion","device \(d.number): \(short(id)) \(place)")
        // Every device in the list has answered to this deletion, and not to an earlier one.
        let about = (truth.standing(.photo(id),vault.known)+truth.standing(.place(photo.item),vault.known)).map(\.act)
        for (name,file) in d.news { try check(about.allSatisfy(file.known.contains),"erased although a device has not heard of everything","device \(d.number): \(short(id)) \(place), not known by \(short(name))") }
        for (name,file) in d.news where file.news?.body.held.contains(id) == true { throw Wrong(check:"erased although the days are not over on every device",message:"device \(d.number): \(short(id)) \(place), still held by \(short(name))") }
        if place == "in iCloud" {
            let used = cloud.news.contains { name,file in !cloud.broken.contains(name) && file.news!.body.held.contains(id) }
            if used { counts.add("exempt: erased after an old list, and sent again") }
            try check(d.broken.isEmpty && d.news.values.allSatisfy { $0.news != nil },"erased although a file could not be read","device \(d.number): \(short(id))")
        }
    }

    // MARK: In the end all devices meet

    private func rounds(_ why: String) throws {
        for _ in 0..<14 {
            let before = writes
            for d in devices where d.alive { show(d,everything:true); try visit(d) }
            if writes == before { return }
        }
        throw Wrong(check:"never settles",message:why)
    }
    private func meet() throws {
        say("all devices meet"); meeting = true
        let living = devices.filter(\.alive)
        for d in devices { (d.skew,d.form,d.question) = (0,nil,nil) }
        // All with one Apple Account. What is only in the other one is out of reach, and still there.
        if moving {
            let last = turns.below(2), before = lost
            for d in living where d.account != last { signIn(d,last) }
            reach = [last]; destroyed(); at = last
            counts.add("exempt: a photo that stayed behind in another Apple Account",lost.subtracting(before).count)
        }
        try rounds("when all meet")
        // The files of lost devices are removed in Settings, or they would keep everything for good.
        let names = Set(living.map { $0.vault!.body.device })
        for name in cloud.news.keys.inOrder where !names.contains(name) {
            let mine = living.contains { $0.vault!.body.mine.contains(name) }
            try check(!mine || cloud.broken.contains(name),"the file of an earlier name stays",short(name))
            counts.add(mine ? "exempt: a damaged file of an earlier name is removed in Settings" : "a lost device removed in the end")
            cloud.news[name] = nil; cloud.copies[name] = nil; cloud.broken.remove(name)
        }
        for name in cloud.copies.keys where !names.contains(name) { cloud.copies[name] = nil }
        // Settings lists every device that the vault knows of, also one without a file.
        var first = living[0].vault!
        for name in first.body.seen.keys.inOrder where !names.contains(name) { first.body = first.body.removing(name); first.known.insert(truth.begin(first.body.device,first.known)) }
        try write(living[0],first)
        try rounds("after the lost devices were removed")
        try together(living,emptied:false)
        for _ in 0..<2 { time += 31*86_400; try rounds("after 31 days") }
        try together(living,emptied:true)
        // Daily copies age. The last thing that holds a deleted photo goes.
        for name in cloud.copies.keys.inOrder { cloud.copies[name] = [cloud.copies[name]!.last!] }
        writes += 1
        try rounds("after the daily copies aged")
        try together(living,emptied:true)
        let used = living.reduce(into:Set<UUID>()) { $0.formUnion($1.vault!.body.held) }, known = living[0].vault!.known
        for d in living {
            try check(d.vault!.body.trash.isEmpty,"the Trash is never emptied","device \(d.number)")
            for id in d.files.keys.inOrder where !used.contains(id) { try leftOver(id,known,"on device \(d.number)") }
        }
        for id in cloud.photos.keys.inOrder where !used.contains(id) { try leftOver(id,known,"in iCloud") }
    }
    private func leftOver(_ id: UUID,_ known: Acts,_ place: String) throws {
        if let now = truth.photo(id,known) {
            try check(now.standing == .list && truth.view(truth.photos[id]!.item,known)!.standing == .list,"a deleted photo is left for good","\(short(id)) \(place)")
        }
        counts.add("exempt: a file that no vault names and nobody deleted")
    }
    private func together(_ living: [Device],emptied: Bool) throws {
        let first = living[0].vault!
        // Each device empties its own Trash, so what is still in it can differ until all are done.
        func line(_ body: VaultBody) -> String {
            JSON.list(body.items.sorted { $0.id.uuidString < $1.id.uuidString }.map { item in
                var item = item
                if !emptied, item.standing != .list { item.text = item.text.standing.map(\.bare) }
                for p in item.photos.indices where item.photos[p].standing == .gone || !emptied && (item.standing != .list || item.photos[p].standing != .list) { item.photos[p].file = nil }
                return item.json
            }).line
        }
        let want = line(first.body)
        for d in living {
            let vault = d.vault!, body = vault.body
            try check(vault.known == first.known,"a change did not reach everybody","device \(d.number)")
            try check(line(body) == want && body.good == first.body.good,"the devices differ","device \(d.number) and device \(living[0].number)")
            try check(try VaultBody(body.json) == body,"reading gives another vault","device \(d.number)")
            for id in body.held.inOrder where over.contains(id) && d.files[id] == nil {
                guard let reason = revived[id] ?? nil else { continue }
                over.remove(id); lost.insert(id); limit(reason.rawValue,id)
            }
            for id in body.held.inOrder where !lost.contains(id) && !body.good.contains(id) {
                try check(d.files[id]?.ok == true && d.files[id]?.content == truth.photos[id]!.content,"a photo is gone","\(short(id)) on device \(d.number)")
                try check(cloud.photos[id] != nil,"a photo is not in iCloud",short(id))
                // Every device has its own copy, so nobody downloads it and finds out. The next one that does has it repaired.
                if cloud.photos[id]!.ok == false { counts.add("exempt: damaged in iCloud, and no device needs it from there") }
            }
            for id in body.good.inOrder {
                // Put back, and then its item was deleted. If the item comes back, it is sealed again.
                let waits = body.awaiting.contains(id)
                if waits { try check(!emptied,"a photo waits for good","\(short(id)) on device \(d.number)") }
                try check(d.files[id] == nil || waits,"deleted for good and still here","\(short(id)) on device \(d.number)")
                try check(cloud.photos[id] == nil,"deleted for good and still in iCloud",short(id))
                for copy in (cloud.copies[body.device] ?? []).map(\.body)+(d.previous.map { [$0.body] } ?? []) { try check(waits || !copy.held.contains(id),"deleted for good and still in a copy","\(short(id)) on device \(d.number)") }
            }
            // Whoever put a photo back or kept it, while another device deleted it for good, has sealed it again by now.
            for id in truth.photos.keys.inOrder where !truth.expired.contains(id) && !lost.contains(id) && !body.awaiting.contains(id) {
                let kept = truth.must(id,vault.known,body.mine)
                if kept.isEmpty, !truth.keeps(id,vault.known,body.mine).isEmpty { counts.add("exempt: removed again where it was put back, and nobody else could seal it") }
                guard !kept.isEmpty, truth.view(truth.photos[id]!.item,vault.known)?.standing == .list else { continue }
                if kept.allSatisfy({ $0.put == $0.own && d.forgotten.contains($0.put) }) { limit("a Put Back forgotten with an older vault",id); continue }
                if kept.allSatisfy({ d.aside.contains($0.own) }) { counts.add("exempt: put back or kept in a vault that was set aside"); say("photo \(short(id)): device \(d.number) had put it back or kept it in a vault that was set aside"); continue }
                throw Wrong(check:"put back, and gone all the same",message:"\(short(id)) on device \(d.number)")
            }
            for item in body.items where item.standing == .gone {
                for copy in (cloud.copies[body.device] ?? []).map(\.body)+(d.previous.map { [$0.body] } ?? []) { try check(copy.record(item.id)?.words.isEmpty ?? true,"deleted for good and still in a copy","\(short(item.id)) on device \(d.number)") }
            }
            try check(body.own.unsent.allSatisfy(lost.contains) && cloud.news[body.device]?.news == d.news[body.device]?.news,"something was never sent","device \(d.number)")
            try check(body.toSealAgain.isEmpty,"a photo is never sealed again","device \(d.number)")
        }
        // The laws of combining, on what came out of this run
        let news = devices.compactMap { $0.vault?.body.news(needed:[],here:[]).body }
        var mixed = news
        for i in mixed.indices { mixed.swapAt(i,dice.below(mixed.count)) }
        let one = news.dropFirst().reduce(news[0]) { $0.joined($1) }, two = mixed.dropFirst().reversed().reduce(mixed[0].joined(mixed[0])) { $0.joined($1) }
        try check(line(one) == line(two) && one.seen == two.seen && one.labels == two.labels && one.removals == two.removals,"the order matters","")
    }
}
