import Foundation

// Settings, Devices: the name a device gives itself, and a device that a person removed. The rules, on vaults in memory.
// With iCloud and the app they are in CloudTests, and in the random runs.
private final class Pad {
    var body: VaultBody
    let now = 1_800_000_000
    init() { body = VaultBody().connected(to:home,here:[]) }
    var name: UUID { body.device }
    var file: News { body.news(needed:[],here:body.held) }
    func save(_ title: String,_ photos: [SealedPhoto] = []) throws {
        body = try body.saving(demoCard(title),adding:photos.map { ($0,CleanPicture(jpeg:Data(),width:3,height:2),.front) },now:now)
    }
    func meet(_ others: Pad...) { body = body.combined(with:others.map(\.file.body),now:now) }
}
private let home = Data("an Apple Account".utf8)
private func sight(_ all: [Pad],photos: Set<UUID> = [],complete: Bool = true) -> Sight {
    Sight(account:home,complete:complete,devices:Dictionary(uniqueKeysWithValues:all.map { ($0.name,.read($0.file)) }),photos:photos)
}
// Devices that have met, each after a change of its own.
private func met(_ count: Int) throws -> [Pad] {
    let all = (0..<count).map { _ in Pad() }
    for (n,pad) in all.enumerated() { try pad.save("Card \(n)") }
    for _ in 0..<2 { for a in all { for b in all where a !== b { a.meet(b) } } }
    return all
}

enum DeviceTests { @MainActor static func run() async {
    await test("T-520 a device renames itself, and the newest name wins on every device in any order, also over an older version's names") {
        let all = try met(3), (a,b,c) = (all[0],all[1],all[2])
        a.body = a.body.labeled("Kitchen iPad"); b.meet(a); c.meet(b)
        try expect([b,c].allSatisfy { $0.body.deviceName(a.name) == "Kitchen iPad" },"the name did not travel")
        a.body = a.body.labeled("Hall iPad")
        // In any order: the old name from c and the new one from a.
        let one = b.body.combined(with:[c.file.body,a.file.body],now:a.now), two = b.body.combined(with:[a.file.body,c.file.body],now:a.now)
        try expect(one.deviceName(a.name) == "Hall iPad" && two.deviceName(a.name) == "Hall iPad" && one.labels == two.labels,"the older name won: \(one.deviceName(a.name) ?? "none")")
        // An older version only knows `names`, and keeps the larger one of two. Its file never takes a name back.
        var older = c.file.body; older.labels = [:]; older.names[a.name] = "Zebra"
        let joined = a.body.combined(with:[older],now:a.now)
        try expect(joined.deviceName(a.name) == "Hall iPad" && joined.names[a.name] == "Hall iPad","an older file took the name: \(joined.deviceName(a.name) ?? "none")")
        // Saved and read again, in the vault and in the file.
        let read = try VaultBody(a.body.json), file = try News(a.file.json)
        try expect(read.labels == a.body.labels && file.body.labels == a.body.labels && read.names[a.name] == "Hall iPad","the name was not kept")
        try expect(a.body.labels[a.name]?.count == 2,"each rename counts once")
    }
    await test("T-521 a device that takes a new name after an older vault was restored keeps the name the person gave it") {
        let a = Pad(); a.body = a.body.labeled("Desk Mac")
        let old = a.name, next = a.body.renamed(UUID(),nil)
        try expect(next.deviceName(next.device) == "Desk Mac" && next.device != old,"the name was lost: \(next.deviceName(next.device) ?? "none")")
    }
    await test("T-522 a name is one line of 1 to 40 characters, without spaces at the ends") {
        try expect(DeviceLabel.tidy("  Wil's iPhone \n") == "Wil's iPhone" && DeviceLabel.tidy("a\nb") == "a b","not tidied")
        try expect(DeviceLabel.tidy("   ") == nil && DeviceLabel.tidy(String(repeating:"x",count:41)) == nil && DeviceLabel.tidy(String(repeating:"x",count:40)) != nil,"a wrong length is taken")
    }
    await test("T-523 a removal is a change of the device that made it, and removals combine in any order") {
        let all = try met(3), (a,b,c) = (all[0],all[1],all[2]), before = a.body.count
        a.body = a.body.removing(c.name)
        let removal = a.body.removals.first
        try expect(a.body.count == before+1 && removal?.mark == Mark(count:before+1,device:a.name) && removal?.device == c.name && removal?.seen == a.body.seen,"\(String(describing:removal))")
        try expect(a.body.away.contains(c.name),"somebody still waits for it")
        b.body = b.body.removing(c.name)
        let one = a.body.combined(with:[b.file.body],now:a.now), two = b.body.combined(with:[a.file.body],now:a.now)
        try expect(one.removals == two.removals && one.removals.count == 2,"in another order another list")
        let read = try VaultBody(one.json); try expect(read.removals == one.removals,"not kept")
        // The guard of the own file: a file that knows a removal that the vault does not is not written over.
        try expect(!b.body.knows(a.file) && one.knows(a.file),"a removal that the vault does not know is no news")
    }
    await test("T-524 a removed device that changed nothing since erases itself; one that changed something keeps it and takes a new name") {
        let all = try met(2), (a,b) = (all[0],all[1])
        a.body = a.body.removing(b.name)
        try expect(b.body.erasesItself(sight([a]),nil,here:[]),"the removed device stays")
        try expect(!a.body.erasesItself(sight([b]),nil,here:[]),"the one that removed it erases itself")
        try b.save("Made after it was removed")
        try expect(!b.body.erasesItself(sight([a]),nil,here:[]) && b.body.needsNewName(sight([a]),nil),"a change only it has is lost")
    }
    await test("T-525 devices that removed each other, or one another in a ring, keep everything") {
        let two = try met(2)
        two[0].body = two[0].body.removing(two[1].name); two[1].body = two[1].body.removing(two[0].name)
        try expect(!two[0].body.erasesItself(sight([two[1]]),nil,here:[]) && !two[1].body.erasesItself(sight([two[0]]),nil,here:[]),"one of the two erased itself")
        let ring = try met(3)
        for n in 0..<3 { ring[n].body = ring[n].body.removing(ring[(n+1)%3].name) }
        try expect(ring.indices.allSatisfy { n in !ring[n].body.erasesItself(sight(ring.filter { $0 !== ring[n] }),nil,here:[]) },"a device of the ring erased itself")
        // After it, one that knew of the other removal removes the one that made it: that one erases itself.
        let line = try met(3)
        line[1].body = line[1].body.removing(line[2].name); line[0].meet(line[1]); line[0].body = line[0].body.removing(line[1].name)
        try expect(line[1].body.erasesItself(sight([line[0]]),nil,here:[]),"a removal that knew of the earlier one counts for nothing")
    }
    await test("T-526 a removed earlier name is no removal of the device; a removed name that the Keychain remembers is") {
        let all = try met(2), (a,b) = (all[0],all[1]), first = b.name
        b.body = b.body.renamed(UUID(),nil); a.meet(b)
        a.body = a.body.removing(first)
        try expect(!b.body.erasesItself(sight([a]),nil,here:[]),"an old name of it was removed, and it erased itself")
        // An older vault was restored: it has the name before, and the Keychain knows the one the person removed.
        let restored = Pad(); restored.body.device = first; restored.body.seen = [first:0]
        let note = KeychainNote(device:b.name,count:b.body.count,earlier:[first])
        a.body = a.body.removing(b.name)
        try expect(restored.body.erasesItself(sight([a]),note,here:[]),"the restored vault of a removed device stays")
    }
    await test("T-527 a removed device whose picture is not in iCloud, or was found damaged there, keeps everything; one whose list is not complete waits") {
        let all = try met(2), (a,b) = (all[0],all[1]), photo = try PhotoStore.seal(Data("only here".utf8))
        try b.save("With a picture",[photo]); b.body.own.unsent = []; a.meet(b); a.body = a.body.removing(b.name)       // sent
        let mine: Set<UUID> = [photo.id]
        try expect(b.body.erasesItself(sight([a],photos:mine),nil,here:mine),"a picture that is in iCloud keeps it")
        try expect(!b.body.erasesItself(sight([a],photos:[]),nil,here:mine),"the last picture went with it")
        var unsent = b.body; unsent.own.unsent = mine
        try expect(!unsent.erasesItself(sight([a],photos:mine),nil,here:mine),"a picture that was never sent went with it")
        var seen = sight([a],photos:mine); var file = a.file; file.damaged = mine; seen.devices[a.name] = .read(file)
        try expect(!b.body.erasesItself(seen,nil,here:mine),"a picture found damaged in iCloud went with it")
        let late = sight([a],photos:mine,complete:false)
        try expect(!b.body.erasesItself(late,nil,here:mine) && b.body.removedHere(late,nil),"it does not wait for the whole list")
        var other = sight([a],photos:mine); other = Sight(account:Data("another".utf8),complete:true,devices:other.devices,photos:mine)
        try expect(!b.body.removedHere(other,nil),"the iCloud of another Apple Account decides")
    }
} }
