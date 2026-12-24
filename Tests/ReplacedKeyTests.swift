import CryptoKit
import Foundation

// A Recovery Key that was replaced never connects a device again: after Change Recovery Key, after a Start Over, and after
// one that ended early. In the names of the keys, K0 was changed to K1, and a Start Over made K2.

// Every file in a made-up iCloud, with its bytes.
private func files(_ sky: Sky) throws -> [String:Data] {
    var all: [String:Data] = [:]
    for name in sky.names() {
        var folder: ObjCBool = false
        let url = sky.url.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath:url.path,isDirectory:&folder), !folder.boolValue { all[name] = try Data(contentsOf:url) }
    }
    return all
}
private func tops(_ sky: Sky) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath:sky.url.path).sorted { ($0.hasPrefix("TouchSafe-") ? 0 : 1,$0) < ($1.hasPrefix("TouchSafe-") ? 0 : 1,$1) }
}
private func deviceFiles(_ sky: Sky) throws -> [String] { try tops(sky).filter { CloudName.device(in:$0) != nil } }
private final class Count: @unchecked Sendable { private let lock = NSLock(); private var n = 0; func next() -> Int { lock.withLock { n += 1; return n } }; var now: Int { lock.withLock { n } } }
// Until every device that looks has the list of now. Nobody may be looking, so this only gives it time.
private func seen(_ skies: Sky...) async throws { for _ in skies { try await Task.sleep(for:.milliseconds(60)) } }
private func settle(_ all: [Gear],_ rounds: Int = 4) async { for _ in 0..<rounds { for each in all { await each.sync() } } }
// A clock on which every look is three seconds later, so that minutes pass at once.
private final class Ticks: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> TimeInterval { lock.withLock { n += 1; return TimeInterval(n*3) } }
    var now: TimeInterval { lock.withLock { TimeInterval(n*3) } }
}
// What the page that connects says over the time, each answer with the second it came, until \(until) seconds have passed.
private func answers(_ sky: Sky,_ chain: Chain,_ own: Data? = nil,faces: Faces = Faces(),until: TimeInterval = 390) async -> [(finding: CloudFinding,at: TimeInterval)] {
    let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:chain.keys,faces:faces.guarded,clock:{ clock.next() },pace:0.001)
    let reader = Task { () -> [(finding: CloudFinding,at: TimeInterval)] in
        var all: [(finding: CloudFinding,at: TimeInterval)] = []
        for await each in box.search(own) { all.append((each,clock.now)) }
        return all
    }
    for _ in 0..<20_000 where clock.now < until { try? await Task.sleep(for:.milliseconds(1)) }
    reader.cancel()
    return await reader.value
}
private func says(_ sky: Sky,_ chain: Chain,_ own: Data? = nil,faces: Faces = Faces()) async -> CloudFinding { await answers(sky,chain,own,faces:faces).last?.finding ?? .off }
private func finding(_ gear: Gear,_ own: Data? = nil) async -> CloudFinding { for await each in gear.box.search(own) where each != .looking { return each }; return .looking }
// The words that a typed key is refused with, or "connected".
private func typed(_ gear: Gear,_ password: String,_ own: Data? = nil) async -> String {
    do { _ = try await gear.box.join(password:password,own); return "connected" } catch { return error.localizedDescription }
}
private func taken(_ gear: Gear) async -> CloudSecret? { try? await gear.box.join(password:nil,nil) }
// A connected device with an item and a picture. `sends`: it has been in iCloud.
private func device(_ sky: Sky,_ chain: Chain,_ key: CloudSecret,_ title: String,sends: Bool = true) async throws -> Gear {
    let gear = try Gear(sky,chain); try await gear.open()
    _ = try await gear.visit.connect(key); _ = try await gear.visit.save(demoCard(title),adding:[demoPhoto(title.lowercased())])
    if sends { await gear.sync(); await gear.sync() }
    return gear
}
private func changed(_ gear: Gear) async throws -> CloudSecret {
    let made = try await gear.box.newKey(); try await gear.visit.changeKey(made); await settle([gear],3); return made
}
// As the end of the app leaves a Start Over: the first ones are in the folder.
@discardableResult private func aside(_ sky: Sky,_ count: Int = .max,_ prefix: String = CloudName.asidePrefix) async throws -> String {
    let name = prefix+CloudName.aside(Date()).dropFirst(CloudName.asidePrefix.count), folder = sky.url.appendingPathComponent(name,isDirectory:true), all = try tops(sky)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
    for top in all.filter({ !$0.hasPrefix(CloudName.asidePrefix) && !$0.hasPrefix(CloudName.notBackPrefix) }).prefix(count) { try FileManager.default.moveItem(at:sky.url.appendingPathComponent(top),to:folder.appendingPathComponent(top)) }
    try await seen(sky)
    return name
}
// A device without the Recovery Key that starts over, whole.
private func starts(_ sky: Sky,_ title: String,_ chain: Chain = Chain()) async throws -> (gear: Gear,made: CloudSecret) {
    let gear = try Gear(sky,chain); try await gear.open(); _ = try await gear.visit.save(demoCard(title),adding:[demoPhoto(title.lowercased())])
    let made = try await gear.box.startOver(); _ = try await gear.visit.startedOver(made); await gear.sync(); await gear.sync()
    return (gear,made)
}
private func share(_ chain: Chain,_ keys: CloudSecret...) { for key in keys { _ = chain.keys.share(key) } }
private func together(_ all: [Gear],_ key: CloudSecret,_ titles: [String],_ when: String) async throws {
    for (n,each) in all.enumerated() {
        let (list,password,status) = (await each.visit.items().map(\.title).sorted(),await each.visit.backupPassword(),await each.visit.cloud())
        try expect(list == titles && each.ids.count == titles.count,"\(when), device \(n): \(list), \(each.ids.count) pictures")
        try expect(password == key.password && status.problem == nil && status.older == nil && !status.leftBehind,"\(when), device \(n): another key, or \(status)")
    }
}
private func opens(_ data: Data?,_ key: CloudSecret) -> Bool { if let data, case .json = CloudFile.open(data,key:key.key) { return true }; return false }

// A typed key that connects nothing and gives the items it opens. nil: anything else happened.
private func offered(_ gear: Gear,_ password: String) async -> OldKey? { do { _ = try await gear.box.join(password:password,nil); return nil } catch { return error as? OldKey } }
private func apart(_ sky: Sky,_ title: String? = nil) async throws -> Gear {
    let gear = try Gear(sky); try await gear.open()
    if let title { _ = try await gear.visit.save(demoCard(title),adding:[demoPhoto(title.lowercased())]) }
    return gear
}
private func titles(_ gear: Gear) async -> [String] { await gear.visit.items().map(\.title).sorted() }
// B turned iCloud off, on again with the same key, and edited Alder. A and C have B's file from before that, which says off.
private struct Back {
    let sky: Sky, a: Gear, b: Gear, c: Gear, ring: Chain       // B's iCloud Keychain is its own
    let name: String, old: Data, newer: Data
    static func make(_ key: CloudSecret) async throws -> Back {
        let sky = try Sky(), chain = Chain(), ring = Chain(), a = try await device(sky,chain,key,"Alder"), b = try await device(sky,ring,key,"Birch"), c = try await device(sky,chain,key,"Cedar"); await settle([a,b,c])
        try await b.visit.disconnect(); await settle([a,c],2); let name = try b.name, place = sky.url.appendingPathComponent(name), old = try Data(contentsOf:place), date = try FileManager.default.attributesOfItem(atPath:place.path)[.modificationDate]!
        _ = try await b.visit.connect(key); var alder = await b.visit.items().first { $0.title == "Alder" }!; alder.fields[.notes] = "words of B"; _ = try await b.visit.save(alder,adding:[]); await b.sync()
        let newer = try Data(contentsOf:place), same = try b.name; try expect(same == name && newer != old && CloudFile.salt(of:newer) == key.salt,"B sent no newer file, so this proves nothing")
        try old.write(to:place); try FileManager.default.setAttributes([.modificationDate:date],ofItemAtPath:place.path); try await seen(sky)
        return Back(sky:sky,a:a,b:b,c:c,ring:ring,name:name,old:old,newer:newer)
    }
    func arrives() throws { try newer.write(to:sky.url.appendingPathComponent(name)) }
    func goesBack() throws { try old.write(to:sky.url.appendingPathComponent(name)) }
    func edited(_ gear: Gear) async -> Bool { await gear.visit.items().first { $0.title == "Alder" }?.fields[.notes] == "words of B" }
    func isSettled(_ gear: Gear) throws -> Bool { let own = try gear.device.saved().own; return own.counting.isEmpty && own.changedFrom.isEmpty }
}
private func jot(_ gear: Gear,_ title: String,_ words: String) async throws { var item = await gear.visit.items().first { $0.title == title }!; item.fields[.notes] = words; _ = try await gear.visit.save(item,adding:[]) }
// B was restored from a backup: its vault and its file in iCloud are from before Dogwood and an edit of Birch. iCloud has the newer
// file, and nobody has read that one. `forgets`: its Keychain was not restored, so B takes a new name.
private struct Restored {
    let sky: Sky, a: Gear, b: Gear, name: String, old: Data, newer: Data
    static func make(_ key: CloudSecret,forgets: Bool = false,clock: (@Sendable () -> TimeInterval)? = nil) async throws -> Restored {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,key,"Alder"), b = try await device(sky,chain,key,"Birch"); await settle([a,b])
        let name = try b.name, place = sky.url.appendingPathComponent(name), old = try Data(contentsOf:place), date = try FileManager.default.attributesOfItem(atPath:place.path)[.modificationDate]!, (vault,note) = (try b.device.json(),b.device.note)
        _ = try await b.visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")]); try await jot(b,"Birch","before the restore"); await b.sync(); let newer = try Data(contentsOf:place); try expect(newer != old,"B sent nothing, so this proves nothing"); await b.box.leave()
        try b.device.put(vault); if !forgets { b.device.note = note }; try old.write(to:place); try FileManager.default.setAttributes([.modificationDate:date],ofItemAtPath:place.path); try await seen(sky)
        let again = try Gear(sky,chain,patience:10,before:b,clock:clock); try await again.open(); let list = await titles(again); try expect(list == ["Alder","Birch"],"not restored: \(list)")
        return Restored(sky:sky,a:a,b:again,name:name,old:old,newer:newer)
    }
    var place: URL { sky.url.appendingPathComponent(name) }
    func arrives() throws { try newer.write(to:place) }
}

enum ReplacedKeyTests { @MainActor static func run() async {
    let k0 = try! CloudFile.new()

    await test("T-700 with no device file at the top a Recovery Key that was replaced is never chosen: a Start Over that ended early, its new file on the way, files removed by hand") {
        for how in ["ended early","the new file is on its way","removed by hand"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), k1 = try await changed(a)
            var k2: CloudSecret?
            switch how {
            case "ended early": try await aside(sky)
            case "removed by hand": try FileManager.default.removeItem(at:sky.url.appendingPathComponent(try a.name))
            default:
                let x = try await starts(sky,"Maple",chain); k2 = x.made
                try FileManager.default.removeItem(at:sky.url.appendingPathComponent(try x.gear.name))
            }
            try await seen(sky)
            try expect(chain.shared?.password == k0.password && chain.all.contains { $0.password == k1.password },"this proves nothing: \(chain.all.count) keys")
            try expect(try deviceFiles(sky).isEmpty,"a device file is at the top, so this proves nothing")
            let new = try Gear(sky,chain), got = await taken(new)
            try expect(got == nil,"\(how): Connect took \(got?.password == k0.password ? "K0, which was changed" : got?.password == k1.password ? "K1" : "K2, which no file proves")")
            let page = await says(sky,chain)
            try expect(page == (how == "ended early" ? .nothing : .unproven),"\(how): the page says \(page)")
            // Typed, a replaced key is refused with plain words, and the newest one connects.
            for (name,old) in how == "removed by hand" ? [("K0",k0)] : [("K0",k0),("K1",k1)] {
                let said = await typed(new,old.password.lowercased()); try expect(said == CloudWords.replaced,"\(how): \(name), typed: \(said)")
            }
            if let good = k2 ?? (how == "removed by hand" ? k1 : nil) {
                let said = await typed(new,good.password); try expect(said == "connected","\(how): the newest key is refused: \(said)")
            } else {
                // Turn On begins a new copy with a new key, and the next device connects to that one by itself.
                guard let turned = try await new.box.turnOn(), turned.made, ![k0,k1].contains(turned.secret) else { throw Failed(message:"\(how): Turn On made no new key") }
                try await new.open(); _ = try await new.visit.connect(turned.secret); _ = try await new.visit.save(demoCard("Willow"),adding:[]); await new.sync()
                let next = await taken(try Gear(sky,chain)); try expect(next == turned.secret,"\(how): the next device does not connect to the new copy")
            }
        }
    }
    await test("T-701 a device file at the top that only a replaced key opens connects nobody, typed or not, and Start Over is offered and finishes") {
        for how in ["set aside","changed, then set aside"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), late = try await device(sky,Chain(),k0,"Cedar"), old = try files(sky)[late.name]!
            if how != "set aside" { _ = try await changed(a); try await seen(sky) }
            try await aside(sky)
            // A device that was offline since before writes its file once more with K0.
            try old.write(to:sky.url.appendingPathComponent(try late.name)); try await seen(sky)
            if how != "set aside" { let own = try late.name; for name in try files(sky).keys where name.hasPrefix(CloudName.asidePrefix) && name.hasSuffix(own) { try FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)) } }
            let new = try Gear(sky,chain), got = await taken(new)
            try expect(got == nil,"\(how): Connect took \(got == k0 ? "K0" : "another key")")
            let page = await says(sky,chain); try expect(page == .needsPassword(1),"\(how): the page says \(page)")
            // Typed, it still gives what it opens, and nothing more.
            let offer = await offered(new,k0.password); try expect(offer?.certain == true,"\(how): K0, typed: \(String(describing:offer))")
            let x = try await starts(sky,"Maple",chain), own = try x.gear.name; try expect(try deviceFiles(sky) == [own] && x.made != k0,"\(how): Start Over did not finish")
        }
    }
    await test("T-702 a connected device that still has K0 after a Start Over stops and asks, and no other device is asked to take K0") {
        for keychain in [false,true] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), alone = Chain()
            // C is connected with K0 and was offline since then, so nothing of it is set aside.
            let c = try await device(sky,alone,k0,"Juniper",sends:false); _ = try await changed(a)
            let xs = Chain(); if keychain { share(xs,k0) }
            let x = try await starts(sky,"Maple",xs), before = try files(sky)
            try await seen(sky); await c.sync(); await c.sync()
            var status = await c.visit.cloud()
            try expect(try files(sky) == before,"C went on with K0 and wrote a file with it")
            try expect(status.leftBehind && status.problem == CloudWords.behind && !status.keyChanged,"C is not told: \(status)")
            // An earlier version writes that file all the same. X must not be led to K0.
            let file = try CloudFile.seal(c.device.saved().news(needed:[],here:[]).json,k0)
            try file.write(to:sky.url.appendingPathComponent(try c.name)); try await seen(sky); await x.gear.sync()
            status = await x.gear.visit.cloud()
            try expect(status.older == nil && status.problem == CloudWords.stillOld,"X is asked to take K0: \(status)")
            try await refuses("X took K0") { _ = try await x.gear.box.join(password:nil,x.made.salt) }
            let said = await typed(x.gear,k0.password,x.made.salt); try expect(said != "connected","X took K0, typed")
            // C takes the new key, and both come together.
            let page = await says(sky,alone,k0.salt); try expect(page == .looking || page == .needsPassword(1),"the page of C says \(page)")
            _ = try await c.visit.connect(try await c.box.join(password:x.made.password,k0.salt)); await settle([c,x.gear])
            try await together([c,x.gear],x.made,["Juniper","Maple"],"after C has K2")
        }
    }
    await test("T-703 a changed key whose successor nobody has seen still connects and asks nobody for it, and stops once the new one is known") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        // A wrote its note and was lost before anything else: K1 is nowhere.
        let k1 = try CloudFile.new(), note = sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))
        try FileManager.default.createDirectory(at:note.deletingLastPathComponent(),withIntermediateDirectories:true)
        try CloudFile.seal(.object(["next":.data(k1.salt)]),k0).write(to:note); try await seen(sky)
        let new = try Gear(sky,chain), page = await says(sky,chain), (got,said) = (await taken(new),await typed(new,k0.password))
        try expect(page == .ready(2) && got == k0 && said == "connected","the good key is refused: \(page), typed: \(said)")
        await b.sync(); await b.sync(); var status = await b.visit.cloud()
        try expect(!status.keyChanged && status.older == nil && status.problem == nil,"a connected device is asked for a key that nobody has: \(status)")
        // K1 arrives after all: first in iCloud Keychain, then with a file.
        share(chain,k1)
        let early = await taken(new); try expect(early == nil,"connected with \(early == k0 ? "K0" : "K1") before K1 has a file")
        let then = await says(sky,chain), given = await typed(new,k1.password)
        try expect(then == .needsPassword(2) && given == "connected","the page says \(then), and K1, typed: \(given)")
        try await new.open(); _ = try await new.visit.connect(k1); await new.sync(); try await seen(sky)
        let last = await taken(try Gear(sky,chain)); try expect(last == k1,"K1 does not connect once a file has it")
        await b.sync(); status = await b.visit.cloud(); try expect(status.keyChanged,"B is not told once K1 is there: \(status)")
        _ = try await b.visit.connect(try await b.box.join(password:k1.password,k0.salt)); try await new.visit.remove(device:try a.device.saved().device); await settle([b,new])
        try await together([b,new],k1,["Alder","Birch"],"after K1 arrived")
    }
    await test("T-704 nothing is chosen from iCloud Keychain before iCloud's list is complete, or while a set-aside file or a note is on its way, and a time that is up chooses nothing") {
        // A file at the top that K0 opens, and iCloud has not named the folder of the Start Over yet.
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); sky.complete = false; try await seen(sky)
        let new = try Gear(sky,chain); var got = await taken(new)
        try expect(got == nil,"connected before the list was complete"); var page = await says(sky,chain); try expect(page == .looking,"the page says \(page) before the list was complete")
        let empty = try Sky(); empty.complete = false; got = await taken(try Gear(empty,chain)); try expect(got == nil,"connected to an empty list that is not complete")
        // A device file that was set aside is not here.
        sky.complete = true; let k1 = try await changed(a), folder = try await aside(sky,1)
        _ = k1; let own = folder+"/"+(try a.name); sky.late = [own]; try await seen(sky)
        got = await taken(new); try expect(got == nil,"chose a key while a set-aside file was on its way")
        try expect(sky.asked.contains(own),"it was not asked for")
        let all = await answers(sky,chain); page = all.last!.finding
        try expect(all.contains { $0.finding == .downloading(1) } && page == .missing(0),"the page says \(all.map(\.finding))")
        // It arrives, and says that K1 was set aside. K0 was changed before, so none is left, and a new copy may begin.
        sky.late = []; try await seen(sky); page = await says(sky,chain); try expect(page == .nothing,"after it arrived: \(page)")
        // The same for a note about a key that iCloud Keychain has.
        let sky2 = try Sky(), chain2 = Chain(), c = try await device(sky2,chain2,k0,"Cedar"), d = try await device(sky2,Chain(),k0,"Dogwood"); _ = d
        let k3 = try await changed(c); chain2.all.removeAll { $0.password == k3.password }
        sky2.late = [CloudName.keyNote(k0.salt)]; try await seen(sky2)
        got = await taken(try Gear(sky2,chain2)); try expect(got == nil,"chose K0 while the note about it was on its way")
        page = await says(sky2,chain2); try expect("\(page)".hasPrefix("missing("),"the page says \(page)")
        // The person's word counts once the time is up.
        let said = await typed(try Gear(sky2,chain2),k3.password); try expect(said == "connected","the newest key, typed: \(said)")
    }
    await test("T-705 the age of a key decides nothing: a key of a slow clock that looks older than one that was set aside is asked for and never passed over for Turn On, and connects as soon as its file is there") {
        func aged(_ time: TimeInterval) throws -> CloudSecret { let password = CloudFile.newPassword(), salt = CloudFile.newSalt(Date(timeIntervalSince1970:time)); return CloudSecret(password:password,salt:salt,key:try CloudFile.derive(password,salt:salt)) }
        let slow = try aged(1_000_000_000), sky = try Sky(), chain = Chain(); _ = try await device(sky,Chain(),k0,"Alder"); try await aside(sky); share(chain,slow)
        let page = await says(sky,chain); try expect(page == .unproven,"a key that looks old, without a file: the page says \(page)")
        try expect(CloudWords.unproven.contains("started over") && CloudWords.unproven.contains("you can begin a new iCloud copy"),"the words")
        let turned = try await Gear(sky,chain).box.turnOn(); try expect(turned == nil,"Turn On passed over it")
        _ = try await device(sky,Chain(),slow,"Birch"); try await seen(sky)
        let ready = await says(sky,chain), new = try Gear(sky,chain), got = await taken(new), said = await typed(new,slow.password)
        try expect(ready == .ready(1) && got == slow && said == "connected","the key of a slow clock: \(ready), \(said)")
        // Two that are newer: none is picked by its age.
        let sky2 = try Sky(), chain2 = Chain(), (one,two) = (try CloudFile.new(),try CloudFile.new()); share(chain2,one,two)
        let two2 = await taken(try Gear(sky2,chain2)); try expect(two2 == nil,"one of two keys was picked")
        let asks = await says(sky2,chain2); try expect(asks == .unproven,"two keys and no file: the page says \(asks)")
    }
    await test("T-706 two devices that changed the key at the same moment, and then a Start Over that ended early: the key that lost is taken when it is typed, and they end on one key") {
        let sky = try Sky(), chain = Chain(), all = [try await device(sky,chain,k0,"Alder"),try await device(sky,chain,k0,"Birch")]; await settle(all)
        let (ka,kb) = (try await all[0].box.newKey(),try await all[1].box.newKey())
        try await all[0].visit.changeKey(ka); try await all[1].visit.changeKey(kb); await settle(all)
        let won = await all[0].visit.backupPassword(), other = await all[1].visit.backupPassword(), lost = won == ka.password ? kb : ka
        try expect(won == other && [ka.password,kb.password].contains(won),"two keys before the Start Over, so this proves nothing")
        try await aside(sky); await settle(all,1)
        for each in all { let status = await each.visit.cloud(); try expect(status.leftBehind,"it does not stop: \(status)") }
        let new = try Gear(sky,chain), got = await taken(new); try expect(got == nil,"chose \(got == lost ? "the key that lost" : "a replaced key")")
        try await new.open(); _ = try await new.visit.save(demoCard("Maple"),adding:[demoPhoto("maple")])
        _ = try await new.visit.connect(try await new.box.join(password:lost.password,nil)); await new.sync()
        for each in all { let own = try each.device.saved().own.secret!.salt; _ = try await each.visit.connect(try await each.box.join(password:lost.password,own)) }
        await settle([new]+all); try await together([new]+all,lost,["Alder","Birch","Maple"],"with the key that lost")
    }
    await test("T-707 the app ended after the first, a middle and the last move of a Start Over: the device that began it finishes, also with the old key in its iCloud Keychain and with a changed face, and when it is lost for good the others get on by turning iCloud off and on") {
        for count in [1,3,4] { for how in ["the old key in its Keychain","a changed face","lost for good"] {
            let when = "\(count) moved, \(how)", sky = try Sky(), chain = Chain(), old = [try await device(sky,Chain(),k0,"Alder"),try await device(sky,Chain(),k0,"Birch")]; await settle(old)
            try expect(try tops(sky).count == 4,"at the top: \(try tops(sky))"); share(chain,k0)
            let new = try Gear(sky,chain); try await new.open(); _ = try await new.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")])
            if how == "a changed face" { new.faces.record = FaceRecord(vault:new.faces.now,shared:.init(face:new.faces.now)); new.faces.now = Data("two".utf8) }
            try await aside(sky,count); await settle(old,1)
            for each in old { let status = await each.visit.cloud(); try expect(status.leftBehind && status.problem == CloudWords.behind,"\(when): \(status)") }
            // Whoever goes on finds files of the old key at the top, or none.
            func goesOn(_ gear: Gear) async throws -> CloudSecret {
                let page = await finding(gear); try expect(page == (count < 2 ? .needsPassword(1) : .nothing),"\(when): the page says \(page)")
                if count < 2 { let made = try await gear.box.startOver(); _ = try await gear.visit.startedOver(made); return made }
                guard let turned = try await gear.box.turnOn(), turned.made else { throw Failed(message:"\(when): Turn On made no new key") }
                _ = try await gear.visit.connect(turned.secret); return turned.secret
            }
            var first = new, rest = old
            if how == "lost for good" { first = old[0]; rest = [old[1]]; try await first.visit.disconnect() }
            let made = try await goesOn(first); await first.sync(); try expect(made != k0,"\(when): the old key again")
            for each in rest { await each.sync(); _ = try await each.visit.connect(try await each.box.join(password:made.password,k0.salt)) }
            await settle([first]+rest); try await together([first]+rest,made,how == "lost for good" ? ["Alder","Birch"] : ["Alder","Birch","Cedar"],when)
        } }
        try expect(CloudWords.behind.contains("turn iCloud off") && CloudWords.behind.contains("on again"),"a device that was left behind is not told the way out")
    }
    // Everything of a Start Over that could not go back: the device files too. The pictures stayed at the top.
    @MainActor func stuck() async throws -> (sky: Sky,all: [Gear],folder: String) {
        let sky = try Sky(), chain = Chain(), all = [try await device(sky,chain,k0,"Alder"),try await device(sky,chain,k0,"Birch")]; await settle(all)
        return (sky,all,"")
    }
    await test("T-708 devices whose own files stayed in a Not Put Back folder write them again and go on together; one that was removed does not, nor one that cannot know, nor one after which another iCloud was begun") {
        var (sky,all,_) = try await stuck(); let folder = try await aside(sky,3,CloudName.notBackPrefix), kept = try files(sky)
        await settle(all)
        for each in all { let status = await each.visit.cloud(); try expect(status.on && !status.gone && status.problem == nil,"it turned iCloud off, or waits: \(status)") }
        _ = try await all[0].visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")]); await settle(all)
        try await together(all,k0,["Alder","Birch","Cedar"],"after a Start Over that could not go back")
        let after = try files(sky); try expect(kept.filter { $0.key.hasPrefix(folder) }.allSatisfy { after[$0.key] == $0.value },"something in the folder changed")
        // Removed on another device, and its file says so.
        (sky,all,_) = try await stuck(); let gone = try all[1].device.saved().device, mine = try files(sky)[all[1].name]!
        try await all[0].visit.remove(device:gone); await settle([all[0]]); try mine.write(to:sky.url.appendingPathComponent(try all[1].name)); try await seen(sky)
        try await aside(sky,3,CloudName.notBackPrefix); let was = try files(sky); await settle([all[1]])
        try expect(try files(sky) == was,"a removed device wrote its file again")
        // The file of the other device is nowhere, so it cannot know, and says what to do.
        (sky,all,_) = try await stuck(); let there = try await aside(sky,3,CloudName.notBackPrefix)
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(there+"/"+(try all[0].name))); try await seen(sky)
        let before = try files(sky); await settle([all[1]]); let unsure = await all[1].visit.cloud()
        try expect(try files(sky) == before,"it wrote although it cannot know"); try expect(unsure.on && unsure.problem?.contains("turn iCloud off here and on again") == true,"it is not told what to do: \(unsure)")
        // Somebody began another iCloud beside that folder: it asks for that key.
        (sky,all,_) = try await stuck(); try await aside(sky,4,CloudName.notBackPrefix); let k2 = try CloudFile.new(), x = try await device(sky,Chain(),k2,"Maple"); try await seen(sky)
        let ready = try files(sky); await settle(all,2)
        try expect(try files(sky) == ready,"it wrote beside another iCloud")
        for each in all { let status = await each.visit.cloud(); try expect(status.on && status.foreign && !status.leftBehind && status.problem == CloudWords.foreign,"it waits without a way out: \(status)") }
        for each in all { let page = await finding(each,k0.salt); try expect(page == .needsPassword(1),"\(page)"); _ = try await each.visit.connect(try await each.box.join(password:k2.password,k0.salt)) }
        await settle([x]+all); try await together([x]+all,k2,["Alder","Birch","Maple"],"after both have the key of the other iCloud")
    }
    await test("T-709 a picture that is only in a Not Put Back folder arrives, goes to the top again, and nothing in that folder changes") {
        for how in ["its device is gone","from a daily backup"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), picture = try files(sky).keys.first { CloudName.photo(in:$0) != nil }!, id = CloudName.photo(in:picture)!
            sky.late = [picture]; let b = try await device(sky,chain,k0,"Birch"); await settle([b]); try expect(!b.ids.contains(id),"it has the picture, so this proves nothing")
            let folder = sky.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-22 10.00.00"); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            try FileManager.default.moveItem(at:sky.url.appendingPathComponent("Photos"),to:folder.appendingPathComponent("Photos")); sky.late = []; try await seen(sky)
            let before = try files(sky).filter { $0.key.hasPrefix(CloudName.notBackPrefix) }; _ = a
            if how == "from a daily backup" {
                // The item is in a daily backup of this device and was deleted here. The picture comes with it.
                sky.late = Set(before.keys); try await seen(sky); await settle([b]); try expect(!b.ids.contains(id),"it has the picture already")
                b.device.now += 86_400; let item = await b.visit.items().first { $0.title == "Alder" }!; _ = try await b.visit.change(.delete(item)); await b.sync()
                guard let copy = await b.visit.copies().last else { throw Failed(message:"no daily backup") }
                sky.late = []; let brought = try await b.visit.bring(item.id,from:copy); try expect(brought.missing.isEmpty && b.ids.contains(id),"\(how): the picture did not come with it")
            }
            await settle([b]); let news = await b.visit.cloudHasNews(); try expect(!news,"it goes on looking")
            try expect(b.ids.contains(id),"\(how): the picture did not arrive"); try expect(sky.photos().contains(id),"\(how): it is not at the top again")
            try expect(try files(sky).filter { $0.key.hasPrefix(CloudName.notBackPrefix) } == before,"\(how): something in the folder changed")
        }
    }
    await test("T-713 Delete the iCloud Copy takes a Not Put Back folder away before any device file, so a device whose file is there never writes it again during an erase") {
        let (sky,all,_) = try await stuck(), one = all[0], other = all[1]
        try await other.visit.disconnect(); await settle([one])
        // Its own file in such a folder too, as an earlier Start Over left it.
        let left = sky.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-22 10.00.00"); try FileManager.default.createDirectory(at:left,withIntermediateDirectories:false)
        for name in try deviceFiles(sky) { try FileManager.default.copyItem(at:sky.url.appendingPathComponent(name),to:left.appendingPathComponent(name)) }
        nonisolated(unsafe) var order: [String] = []
        one.box.erasing = { order.append($0) }
        let erased = try await one.visit.eraseCloud(), last = order.firstIndex { CloudName.device(in:$0) != nil }
        try expect(order.first?.hasPrefix(CloudName.notBackPrefix) == true && last == 1 && erased.left == 0,"erased in this order: \(order)")
        // A device that was removed, and comes back in the middle of an erase: its file is still in the folder, and the rest is gone already.
        let (sky2,all2,_) = try await stuck(); let back = try all2[1].device.saved().device
        let mine = sky2.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-22 10.00.00/"+CloudName.device(back)); try FileManager.default.createDirectory(at:mine.deletingLastPathComponent(),withIntermediateDirectories:false)
        try FileManager.default.moveItem(at:sky2.url.appendingPathComponent(CloudName.device(back)),to:mine)
        for name in try tops(sky2) where !name.hasPrefix(CloudName.notBackPrefix) { try FileManager.default.removeItem(at:sky2.url.appendingPathComponent(name)) }
        try await seen(sky2); let was = try files(sky2); await settle([all2[1]]); try expect(try files(sky2) == was,"it wrote its file again in the middle of an erase")
    }
    await test("T-710 two Start Overs, each from its own view of iCloud, come together with one tap, and nothing is lost") {
        let one = try Sky(), two = try Sky(), chain = Chain(), old = try await device(one,chain,k0,"Alder"), manager = FileManager.default
        func copied(_ from: Sky,_ to: Sky) throws { for (name,data) in try files(from) { let url = to.url.appendingPathComponent(name); if !manager.fileExists(atPath:url.path) { try manager.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:url) } } }
        try copied(one,two); let was = try files(one)
        let x = try await starts(one,"Maple"); try await Task.sleep(for:.milliseconds(1100)); let y = try await starts(two,"Willow")
        try copied(one,two); try copied(two,one); try await seen(one); try await seen(two)
        await x.gear.sync(); await y.gear.sync(); var status = await y.gear.visit.cloud(); try expect(status.older != nil && !status.leftBehind,"the newer one offers nothing: \(status)")
        _ = try await y.gear.visit.connect(try await y.gear.box.join(password:x.made.password,y.made.salt)); await y.gear.sync()
        func carried() throws { for (from,to) in [(one,two),(two,one)] { let mine = try from === one ? x.gear.name : y.gear.name; try files(from)[mine]!.write(to:to.url.appendingPathComponent(mine)); try copied(from,to) } }
        for _ in 0..<5 { try carried(); await x.gear.sync(); await y.gear.sync() }
        try await together([x.gear,y.gear],x.made,["Maple","Willow"],"after one tap")
        try expect(Set(try files(one).values).isSuperset(of:was.values),"a file of before is gone")
        await old.sync(); status = await old.visit.cloud(); try expect(status.leftBehind,"the old device goes on: \(status)")
    }
    await test("T-711 a connected device that missed two changes of the Recovery Key gets a field to type the newest one") {
        let sky = try Sky(), chain = Chain(), alone = Chain(), a = try await device(sky,chain,k0,"Alder"), away = try await device(sky,alone,k0,"Birch"); await settle([a,away])
        _ = try await changed(a); let k2 = try await changed(a); await away.sync()
        let status = await away.visit.cloud(); try expect(status.keyChanged && status.older?.own == k0.salt,"it is not told: \(status)")
        let offer = await offered(try Gear(sky),k0.password); try expect(offer?.certain == false,"K0, typed on a new device: \(String(describing:offer))")
        let page = await says(sky,alone,k0.salt); try expect(page == .needsPassword(1),"the page says \(page)")
        _ = try await away.visit.connect(try await away.box.join(password:k2.password,k0.salt)); await settle([a,away],5)
        try await together([a,away],k2,["Alder","Birch"],"after the newest key was typed")
    }
    await test("T-714 a device that never had the old key is not asked to take it from a device that missed the change") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), away = try await device(sky,Chain(),k0,"Birch"); await settle([a,away])
        let k1 = try await changed(a), new = try await device(sky,Chain(),k1,"Cedar")
        let status = await new.visit.cloud(); try expect(status.older == nil && status.problem == CloudWords.stillOld,"it is asked to take K0: \(status)")
        await away.sync(); _ = try await away.visit.connect(try await away.box.join(password:k1.password,k0.salt)); await settle([a,away,new])
        try await together([a,away,new],k1,["Alder","Birch","Cedar"],"after the change reached it")
    }
    await test("T-716 a device that a person connected with another key follows no earlier change of its own") {
        // C changed the key to one of its own, after another device had changed it first. Then the person connects C with an older key.
        let sky2 = try Sky(), chain2 = Chain(), older = try CloudFile.new(); try await Task.sleep(for:.milliseconds(5))
        let mid = try CloudFile.new(), one = try await device(sky2,chain2,mid,"Dogwood"), c = try await device(sky2,chain2,mid,"Elm"); await settle([one,c])
        let (first,second) = (try await one.box.newKey(),try await c.box.newKey()); try await one.visit.changeKey(first); await one.sync(); chain2.all.removeAll { $0.password == first.password }; try await c.visit.changeKey(second); await c.sync()
        let late = try await device(sky2,Chain(),older,"Fir"); _ = try await c.visit.connect(older); share(chain2,first); await settle([c,late],3)
        let password = await c.visit.backupPassword(); try expect(password == older.password,"it left the key that the person chose for an earlier change")
    }
    // After the review
    await test("T-721 a connected device that missed two changes takes the newest key, typed, while a third device's file with the key in between is at the top") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c])
        let k1 = try await changed(a); await settle([b]); let bs = try files(sky)[b.name].flatMap(CloudFile.salt); try expect(bs == k1.salt,"B has no K1 file, so this proves nothing")
        let k2 = try await changed(a); await c.sync()
        let said = await typed(c,k2.password,k0.salt); try expect(said == "connected","K2, typed: \(said)")
        let old = await typed(c,k1.password,k0.salt); try expect(old != "connected","K1, typed, connects although it was changed")
        _ = try await c.visit.connect(try await c.box.join(password:k2.password,k0.salt)); await settle([c,b,a,c,b])
        try await together([a,b,c],k2,["Alder","Birch","Cedar"],"after K2 was typed")
    }
    await test("T-724 a change of the key that has not reached iCloud is not forgotten when iCloud is turned off and on with the same key: its note is still written, and the other device follows") {
        // T-583 of the review: this device's own file was still on its way when the key was changed.
        for late in [false,true] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
            if late { sky.late = [try a.name]; try await seen(sky) }
            let k1 = try await a.box.newKey(); try await a.visit.changeKey(k1)
            if late { await a.sync() } else { sky.writesLeft = 0; await a.sync() }
            try await a.visit.disconnect(); sky.writesLeft = nil; sky.late = []; try await seen(sky)
            let back = try? await a.box.join(password:nil,nil); if late { try expect(back == nil || back == k1,"off and on goes back to K0") }
            _ = try await a.visit.connect(k1); await settle([a],3)
            try expect(try files(sky)[CloudName.keyNote(k0.salt)] != nil,"late: \(late): nobody hears of the change")
            await b.sync(); let status = await b.visit.cloud(); try expect(status.keyChanged,"late: \(late): B is not told: \(status)")
            _ = try await b.visit.connect(try await b.box.join(password:k1.password,k0.salt)); await settle([a,b])
            try await together([a,b],k1,["Alder","Birch"],"late: \(late)")
        }
    }
    await test("T-725 a device whose file is gone, beside files with a key that it never had, is asked for that key in words that are true, and begins no round without news: removed while it is used, then a changed key, or the copy deleted and begun again") {
        for how in ["changed","deleted and begun again"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
            try await a.visit.remove(device:try b.device.saved().device); await a.sync()
            let new: CloudSecret
            if how == "changed" { new = try await changed(a) } else {
                let erased = try await a.visit.eraseCloud(); try expect(erased.finished,"not erased: \(erased)"); try await seen(sky)
                new = try CloudFile.new(); _ = try await a.visit.connect(new); await a.sync(); await a.sync()
            }
            try await seen(sky); await b.sync(); await b.sync()
            let status = await b.visit.cloud()
            try expect(status.on && status.older != nil && status.problem != CloudWords.gathering,"\(how): B waits for files that never come: \(status)")
            try expect(status.problem?.contains("started over") != true && status.problem?.contains("Nothing was erased") != true,"\(how): not true: \(status.problem ?? "")")
            for _ in 0..<3 { let news = await b.visit.cloudHasNews(); try expect(!news,"\(how): a round without news") }
            let page = await finding(b,k0.salt); try expect(page == .needsPassword(1),"\(how): \(page)")
            // Its item never reached the others in the second case, so it joins again with everything.
            _ = try await b.visit.save(demoCard("Cedar"),adding:[]); _ = try await b.visit.connect(try await b.box.join(password:new.password,k0.salt)); await settle([b,a])
            for each in [a,b] { let list = await each.visit.items().map(\.title).sorted(); try expect(list == ["Alder","Birch","Cedar"],"\(how): \(list)") }
        }
    }
    await test("T-728 two devices that changed the key at the same time and were each given the other one's key by a person find out, and end on one") {
        let sky = try Sky(), all = [try await device(sky,Chain(),k0,"Alder"),try await device(sky,Chain(),k0,"Birch")]; await settle(all); let (a,b) = (all[0],all[1])
        let ka = try await a.box.newKey(); try await Task.sleep(for:.milliseconds(5)); let kb = try await b.box.newKey()
        // B's note comes first, so A is asked for B's key. A's key is older, so B is asked for A's.
        try await a.visit.changeKey(ka); try await b.visit.changeKey(kb); await b.sync(); await a.sync(); await b.sync()
        let (asksA,asksB) = (await a.visit.cloud().older,await b.visit.cloud().older); try expect(asksA != nil && asksB != nil,"they are not both asked, so this proves nothing")
        let (one,two) = (try await a.box.join(password:kb.password,ka.salt),try await b.box.join(password:ka.password,kb.salt)); _ = try await a.visit.connect(one); _ = try await b.visit.connect(two); await settle(all)
        let states = [await a.visit.cloud(),await b.visit.cloud()]; try expect(states[0].older != nil || states[1].older != nil,"they stay apart, and nobody is asked: \(states.map { $0.problem ?? "nothing said" })")
        for _ in 0..<3 { for each in all { if let own = await each.visit.cloud().older?.own { let key = await (each === a ? b : a).visit.backupPassword()!; if let found = try? await each.box.join(password:key,own) { _ = try await each.visit.connect(found) } }; await settle(all,2) } }
        try await together(all,ka,["Alder","Birch"],"in the end")
    }
    await test("T-726 a set-aside file that never comes offers Start Over only while a device file is at the top, and a file at the top that never comes ends in words that say what to do") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); _ = try await device(sky,chain,k0,"Birch"); let folder = try await aside(sky,1)
        let name = try FileManager.default.contentsOfDirectory(atPath:sky.url.appendingPathComponent(folder).path)[0]; _ = a
        sky.late = [folder+"/"+name]; try await seen(sky)
        var page = await says(sky,chain); try expect("\(page)" == "missing(1)","with a file at the top: \(page)")
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(try deviceFiles(sky)[0])); try await seen(sky)
        page = await says(sky,chain); try expect("\(page)" == "missing(0)","with none: \(page)")
        let sky2 = try Sky(), c = try await device(sky2,Chain(),k0,"Cedar"); sky2.late = [try c.name]; try await seen(sky2)
        page = await says(sky2,Chain()); try expect("\(page)" == "missing(1)","a file at the top that never comes: \(page)")
    }
    await test("T-727 when a Not Put Back folder cannot be erased, Delete the iCloud Copy stops there, erases nothing more, says so, and Delete the Rest goes on") {
        let (sky,all,_) = try await stuck(), one = all[0]; try await all[1].visit.disconnect(); await settle([one])
        let left = sky.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-22 10.00.00"), stays = left.appendingPathComponent("TouchSafe-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:left,withIntermediateDirectories:false); try Data("stays".utf8).write(to:stays)
        try FileManager.default.setAttributes([.immutable:true],ofItemAtPath:stays.path); defer { try? FileManager.default.setAttributes([.immutable:false],ofItemAtPath:stays.path) }
        let before = try files(sky), erased = try await one.visit.eraseCloud(); try expect(try files(sky) == before && !erased.finished && erased.left > 0,"it went on: \(erased)")
        let status = await one.visit.cloud(); try expect(!status.on && status.unfinished,"\(status)")
        try FileManager.default.setAttributes([.immutable:false],ofItemAtPath:stays.path)
        let rest = try await one.visit.eraseRest(); try expect(rest.finished && (try tops(sky)).isEmpty,"\(rest)")
    }
    await test("T-729 a picture that an item still names and that is only in a folder that was set aside arrives, and Delete for Good neither brings one back nor shows it") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), picture = try files(sky).keys.first { CloudName.photo(in:$0) != nil }!, id = CloudName.photo(in:picture)!; _ = a
        sky.late = [picture]; let b = try await device(sky,chain,k0,"Birch"), d = try await device(sky,chain,k0,"Dogwood"); await settle([b,d]); try expect(!b.ids.contains(id) && !d.ids.contains(id),"a device has the picture, so this proves nothing")
        // D deletes it for good while it is apart. Then somebody starts over, and both take the new key.
        try await aside(sky); sky.late = []; try await seen(sky)
        let alder = await d.visit.items().first { $0.title == "Alder" }!; _ = try await d.visit.change(.delete(alder)); _ = try await d.visit.change(.forGood(await d.visit.trash().things[0]))
        let k2 = try CloudFile.new()
        _ = try await d.visit.connect(k2); await d.sync(); await d.sync(); try expect(!d.ids.contains(id) && !sky.photos().contains(id),"Delete for Good brought it back")
        _ = try await b.visit.connect(k2); await b.sync()
        try expect(!sky.photos().contains(id),"deleted for good and in iCloud again")
        // One that an item still names comes, and goes to the top again.
        let sky3 = try Sky(), chain3 = Chain(), one = try await device(sky3,chain3,k0,"Elm"), its = try files(sky3).keys.first { CloudName.photo(in:$0) != nil }!; sky3.late = [its]; _ = one
        let two = try await device(sky3,chain3,k0,"Fir"); await settle([two]); let there = try await aside(sky3); sky3.late = []; try await seen(sky3); let was = try files(sky3).filter { $0.key.hasPrefix(there) }
        _ = try await two.visit.connect(k2); await settle([two]); try expect(two.ids.contains(CloudName.photo(in:its)!) && sky3.photos().contains(CloudName.photo(in:its)!),"a picture that an item names did not arrive")
        try expect(try files(sky3).filter { $0.key.hasPrefix(there) } == was,"something in the folder changed")
    }
    // Get My Items, see Core/OldItems.swift. A and B have K0. B is off, so its K0 file stays, and A changes the key to K1.
    @MainActor func left() async throws -> (sky: Sky,a: Gear,b: Gear,k1: CloudSecret) {
        let sky = try Sky(), a = try await device(sky,Chain(),k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        let k1 = try await changed(a); try await seen(sky); return (sky,a,b,k1)
    }
    await test("T-722 a key that was probably replaced, beside a stranger's file, is never taken by itself; typed it connects nothing and gives the items it opens, also when that file has an older key, and a key between two others that are gone counts the same") {
        for stranger in ["newer","older","K2 of three changes"] {
            let old = try CloudFile.new(); try await Task.sleep(for:.milliseconds(5))
            let first = try CloudFile.new(), sky = try Sky(), chain = Chain(), b = try await device(sky,chain,first,"Birch")
            func note(_ from: CloudSecret,_ to: CloudSecret) throws { let url = sky.url.appendingPathComponent(CloudName.keyNote(from.salt)); try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try CloudFile.seal(.object(["next":.data(to.salt)]),from).write(to:url) }
            let (k1,k2,k3) = (try CloudFile.new(),try CloudFile.new(),try CloudFile.new()); try note(first,k1); try note(k1,k2); if stranger.hasPrefix("K2") { try note(k2,k3) }
            _ = try await device(sky,Chain(),stranger == "newer" ? try CloudFile.new() : stranger == "older" ? old : k2,"Maple"); try await seen(sky); _ = b
            let x = try Gear(sky,chain), got = await taken(x); try expect(got == nil,"\(stranger): K0 connects by itself")
            let page = await says(sky,chain); try expect(page == .needsPassword(2),"\(stranger): \(page)")
            guard let offer = await offered(x,first.password) else { throw Failed(message:"\(stranger): the only key that opens this person's files is refused") }
            try expect(!offer.certain && offer.others == 1 && offer.title.contains("may have"),"\(stranger): \(offer.others) others")
            try await x.open(); let said = try await x.visit.oldItems(offer,without:false,while:StepPass()), list = await titles(x)
            try expect(said.items == ["Birch"] && said.pictures == 1 && list == ["Birch"] && x.ids.count == 1,"\(stranger): \(said)")
        }
    }
    await test("T-723 while the note about a typed key is on its way it connects nothing and gives nothing; once the time is up it gives its items and still connects nothing") {
        let (sky,_,_,_) = try await left(); sky.late = [CloudName.keyNote(k0.salt)]; try await seen(sky)
        let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:Chain().keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001), page = Task { for await _ in box.search(nil) {} }
        var early: (any Error)?; do { _ = try await box.join(password:k0.password,nil) } catch { early = error }
        try expect(clock.now < 110 && (early as? Problem)?.message == CloudWords.downloading,"early: \(String(describing:early)) at \(clock.now)")
        for _ in 0..<20_000 where clock.now < 200 { try? await Task.sleep(for:.milliseconds(1)) }
        var late: (any Error)?; do { _ = try await box.join(password:k0.password,nil) } catch { late = error }; page.cancel()
        try expect((late as? OldKey)?.certain == false,"late: \(String(describing:late))")
    }
    await test("T-730 every device with the newer key is lost: the old key, typed, gives the items that it opens, on an empty and on a full vault, writes nothing in iCloud, is kept nowhere, and Start Over then takes them along") {
        for full in [false,true] {
            let (sky,_,b,k1) = try await left(), x = try await apart(sky,full ? "Cedar" : nil), before = try files(sky)
            guard let offer = await offered(x,k0.password) else { throw Failed(message:"the key is refused") }
            try expect(offer.certain && offer.others == 1,"\(offer.others)"); let words = offer.text(Date())
            try expect(words.contains("This key does not open the file of 1 other device. The newest was changed today.") && words.contains("It will not connect this") && words.contains("items you deleted since may come back") && words.contains("People are not brought"),words)
            let said = try await x.visit.oldItems(offer,without:false,while:StepPass()), list = await titles(x)
            try expect(said.items.sorted() == ["Alder","Birch"] && said.pictures == 2 && said.missing.isEmpty && list == (full ? ["Alder","Birch","Cedar"] : ["Alder","Birch"]) && x.ids.count == list.count,"\(said), \(list)")
            let own = try x.device.saved().own, kept = await x.visit.backupPassword(), on = await x.visit.cloud().on
            try expect(try files(sky) == before && !on && kept == nil && own.secret == nil && own.earlierSecrets.isEmpty,"iCloud was written, or the key was kept")
            try expect(try x.device.json().line.contains(k0.password) == false,"the key is in the vault")
            let again = try await x.visit.oldItems(offer,without:false,while:StepPass()); try expect(again.items.isEmpty && again.words.hasPrefix("This key opens no items that are missing here."),"\(again)")
            let made = try await x.box.startOver(); _ = try await x.visit.startedOver(made); await settle([x],3)
            guard case .json(let json)? = try files(sky)[x.name].map({ CloudFile.open($0,key:made.key) }) else { throw Failed(message:"no new iCloud") }
            try expect(try News(json).body.list.map(\.title).sorted() == list && sky.photos() == x.ids,"the items did not go along"); _ = b; _ = k1
        }
    }
    await test("T-731 a person who was wrong: the device with the newer key is not disturbed, and once connected the same items meet by their IDs; what changed there wins without a question, an edit here keeps its words, and nothing is deleted") {
        let (sky,a,b,k1) = try await left()
        // Since then A changed one item and added another. B never heard of either.
        var alder = await a.visit.items().first { $0.title == "Alder" }!; alder.fields[.notes] = "changed on A"; _ = try await a.visit.save(alder,adding:[]); _ = try await a.visit.save(demoCard("Dogwood"),adding:[]); await settle([a],2)
        let x = try await apart(sky,"Cedar"); guard let offer = await offered(x,k0.password) else { throw Failed(message:"refused") }
        _ = try await x.visit.oldItems(offer,without:false,while:StepPass())
        var birch = await x.visit.items().first { $0.title == "Birch" }!; birch.fields[.notes] = "changed on X"; _ = try await x.visit.save(birch,adding:[])
        let quiet = try files(sky)[a.name]; await a.sync(); let status = await a.visit.cloud(); try expect(try files(sky)[a.name] == quiet && status.problem == nil,"A was disturbed: \(status)")
        _ = try await x.visit.connect(try await x.box.join(password:k1.password,nil)); await settle([x,a],4)
        for (n,each) in [x,a].enumerated() {
            let items = await each.visit.items(), trash = await each.visit.trash().things.count
            try expect(items.map(\.title).sorted() == ["Alder","Birch","Cedar","Dogwood"] && trash == 0 && items.allSatisfy { $0.question == nil },"device \(n): \(items.map { "\($0.title)\($0.question == nil ? "" : " asks")" }), \(trash) in the Trash")
            try expect(items.first { $0.title == "Alder" }!.fields[.notes] == "changed on A" && items.first { $0.title == "Birch" }!.fields[.notes] == "changed on X","device \(n): other words"); try expect(each.ids.count == 3,"device \(n): \(each.ids.count) pictures")
        }
        _ = b
    }
    await test("T-732 nothing that is here is touched: an item edited here keeps its words, one in the Trash or deleted for good here stays there, deletions and a removal of this device in the old file do nothing; words that this device never saw wait in the Trash, and their pictures are named") {
        let sky = try Sky(), all = [try await device(sky,Chain(),k0,"Alder"),try await device(sky,Chain(),k0,"Birch"),try await device(sky,Chain(),k0,"Elm")]; await settle(all)
        let (a,b,x) = (all[0],all[1],all[2]); _ = try await x.visit.save(demoCard("Fir"),adding:[]); _ = try await x.visit.save(demoCard("Gum"),adding:[]); await settle(all)
        // X leaves. B writes other words and a picture into one item, deletes another, removes X, and is lost.
        try await x.visit.disconnect(); func item(_ gear: Gear,_ title: String) async -> Item { await gear.visit.items().first { $0.title == title }! }
        var there = await item(b,"Alder"); there.fields[.notes] = "written on B"; _ = try await b.visit.save(there,adding:[demoPhoto("new on B",.back)])
        _ = try await b.visit.change(.delete(await item(b,"Elm"))); _ = try await b.visit.save(demoCard("Holly"),adding:[]); try await b.visit.remove(device:try x.device.saved().device); await b.sync(); await b.sync()
        _ = try await changed(a); try await seen(sky)
        var mine = await item(x,"Alder"); mine.fields[.notes] = "written on X"; _ = try await x.visit.save(mine,adding:[])
        _ = try await x.visit.change(.delete(await item(x,"Fir"))); _ = try await x.visit.change(.delete(await item(x,"Gum"))); _ = try await x.visit.change(.forGood(await x.visit.trash().things.first { $0.title == "Gum" }!))
        let device = try x.device.saved().device; guard let offer = await offered(x,k0.password) else { throw Failed(message:"refused") }
        let said = try await x.visit.oldItems(offer,without:false,while:StepPass()), body = try x.device.saved(), list = await titles(x), trash = await x.visit.trash().things.map(\.title).sorted()
        try expect(list == ["Alder","Birch","Elm","Holly"] && said.items == ["Holly"],"\(list), came \(said.items)")
        let kept = await item(x,"Alder"); try expect(kept.fields[.notes] == "written on X" && kept.question == nil && trash == ["Alder","Fir"] && said.aside == ["Alder"],"\(kept.fields[.notes] ?? ""), Trash \(trash)")
        try expect(said.left.count == 1 && said.left[0].contains("Alder") && said.words.contains("Not brought"),"\(said.left)"); try expect(body.device == device && body.away.isEmpty && body.removals.isEmpty,"the removal came along")
        // Again: the same words do not come a second time.
        _ = try await x.visit.oldItems(offer,without:false,while:StepPass()); let count = await x.visit.trash().things.count; try expect(count == 2,"\(count) in the Trash")
    }
    await test("T-733 a picture that is only in a folder that was set aside comes along; one that is nowhere is named and nothing is written until the person goes on without it; a lock or an end of the app in between brings nothing and leaves nothing") {
        let (sky,_,_,_) = try await left(), manager = FileManager.default, names = try files(sky).keys.filter { CloudName.photo(in:$0) != nil }.sorted()
        let folder = sky.url.appendingPathComponent(CloudName.asidePrefix+"2026-12-22 10.00.00/Photos"); try manager.createDirectory(at:folder,withIntermediateDirectories:true)
        try manager.moveItem(at:sky.url.appendingPathComponent(names[0]),to:folder.appendingPathComponent(String(names[0].dropFirst(7))))
        let nowhere = try Data(contentsOf:sky.url.appendingPathComponent(names[1])); try manager.removeItem(at:sky.url.appendingPathComponent(names[1])); try await seen(sky)
        let x = try await apart(sky,"Cedar"); guard let offer = await offered(x,k0.password) else { throw Failed(message:"refused") }
        let vault = try Data(contentsOf:x.device.folder.vault), pictures = try x.device.photoFiles()
        do { _ = try await x.visit.oldItems(offer,without:false,while:StepPass()); throw Failed(message:"it went on without asking") } catch let away as PicturesAway { try expect(away.names.count == 1,"\(away.names)") }
        func untouched(_ when: String) throws { try expect(try Data(contentsOf:x.device.folder.vault) == vault && x.device.photoFiles() == pictures,"\(when): something was written") }
        try untouched("one is nowhere")
        // A lock while it waits.
        let pass = StepPass(), step = Task { try await x.visit.oldItems(offer,without:false,while:pass) }; try await Task.sleep(for:.milliseconds(60)); pass.end()
        do { _ = try await step.value; throw Failed(message:"it went on after the lock") } catch LockProblem.canceled {}
        try nowhere.write(to:sky.url.appendingPathComponent(names[1])); try await seen(sky); try untouched("a lock")
        // As the end of the app leaves it: a picture under its waiting name. The next opening takes it away.
        let photo = CloudName.photo(in:names[1])!; try nowhere.write(to:x.device.folder.waiting(photo)); try await x.open(); try untouched("the end of the app")
        try manager.removeItem(at:sky.url.appendingPathComponent(names[1])); try await seen(sky)
        let said = try await x.visit.oldItems(offer,without:true,while:StepPass()); try expect(said.items.count == 2 && said.pictures == 1 && said.missing.count == 1 && said.words.contains("Not in iCloud"),"\(said)")
        for each in await x.visit.items() { for photo in each.photos { _ = try await x.visit.photo(photo.id) } }
    }
    await test("T-734 on the page: a typed old key asks before anything, Cancel and a lock forget it and bring nothing, Get My Items brings them and says what came; a connected device is not offered it, nor a key that opens nothing at the top, nor one from iCloud Keychain, and a newer key in iCloud Keychain comes first") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let (sky,_,b,k1) = try await left(), x = try await apart(sky,"Cedar"), model = AppModel(Services(vault:x.service,pictures:ImagePictureCleaner(),cloud:x.box))
        func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.desk.page = .connect; await model.connect(password:k0.password)
        guard case .oldItems(let offer)? = model.desk.question else { throw Failed(message:"no question: \(model.desk.problem ?? "nothing")") }
        try expect(!model.desk.status.on && model.items.map(\.title) == ["Cedar"] && model.desk.question?.go == "Get My Items" && model.desk.question?.stay == "Cancel","\(offer.title)")
        model.lock(); try expect(model.desk.question == nil,"the key stays after a lock"); model.moved(to:.active); if !model.isOpen { await model.unlock() }; try await until("open again") { model.isOpen }
        model.desk.page = .connect; await model.connect(password:k0.password); await model.answerCloud()
        try expect(model.items.map(\.title).sorted() == ["Alder","Birch","Cedar"] && !model.desk.status.on && model.desk.question == nil && model.notice?.text.contains("2 items came") == true,"\(model.items.map(\.title)), \(model.notice?.text ?? model.desk.problem ?? "nothing said")")
        // A connected device, and a key that opens nothing at the top.
        await b.sync(); let said = await typed(b,k0.password,k0.salt); try expect(said != "connected","B takes its own key")
        let y = try Gear(sky), mid = await offered(y,k1.password); try expect(mid == nil,"K1 is offered as an old key")
        let folder = try await aside(sky); _ = folder; let none = await offered(y,k0.password), words = await typed(y,k0.password); try expect(none == nil && words == CloudWords.replaced,"a set-aside key: \(words)")
        let (sky2,_,_,k3) = try await left(), chain = Chain(); share(chain,k0); let z = try Gear(sky2,chain), got = await taken(z); try expect(got == nil,"K0 from iCloud Keychain connects")
        share(chain,k3); let first = await offered(z,k0.password), page = await finding(z); try expect(first?.connects == true && page == .ready(1),"the newer key does not come first: \(page)")
    }
    // After the second review
    await test("T-735 while a device file at the top is missing, Get My Items is not offered but the number of files that iCloud has not brought is said; once the time is up the person may go on, and the question and the result name how many could not be read") {
        // The note about the key never came either, or the key would connect, see T-755.
        let (sky,a,_,k1) = try await left(); sky.late = [try a.name,CloudName.keyNote(k0.salt)]; try await seen(sky)
        let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:Chain().keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001), page = Task { for await _ in box.search(nil) {} }
        var early = "nothing"; do { _ = try await box.join(password:k0.password,nil) } catch { early = error is OldKey ? "offered" : error.localizedDescription }
        try expect(clock.now < 110 && early.hasPrefix("iCloud has not brought 1 of the files"),"early: \(early)"); page.cancel()
        let x = try await apart(sky); guard let offer = await offered(x,k0.password) else { throw Failed(message:"never offered") }
        try expect(offer.others == 0 && offer.text(Date()).contains("iCloud has not brought the file of 1 other device"),offer.text(Date()))
        let said = try await x.visit.oldItems(offer,without:true,while:StepPass()); try expect(said.words.contains("iCloud has not brought the file of 1 device. It may hold more items. Try again later."),said.words)
        // The file came meanwhile: nothing is missing, and the result says nothing of it.
        sky.late = []; try await seen(sky); let y = try await apart(sky), all = try await y.visit.oldItems(offer,without:true,while:StepPass()); try expect(!all.words.contains("could not be read") && !all.words.contains("has not brought"),all.words)
        // One that is here and is damaged cannot be read either.
        try Data("TouchSafe/backup/1\ndamaged".utf8).write(to:sky.url.appendingPathComponent(CloudName.device(UUID()))); try await seen(sky)
        let odd = try await y.visit.oldItems(offer,without:true,while:StepPass()); try expect(odd.words.contains("could not be read"),odd.words)
        // One away and one damaged are two sentences, and only the one away says to try again. Start Over is named only where
        // the page offers it, which it does not when iCloud Keychain has the newer key.
        let third = CloudName.device(UUID()); try Data(contentsOf:sky.url.appendingPathComponent(try a.name)).write(to:sky.url.appendingPathComponent(third)); sky.late = [third]; try await seen(sky)
        let keyed = Chain(); share(keyed,k1)
        for chain in [Chain(),keyed] {
            let z = try Gear(sky,chain); try await z.open()
            guard let ask = await offered(z,k0.password) else { throw Failed(message:"not offered: \(await typed(z,k0.password))") }
            let connects = chain === keyed, question = ask.text(Date()), result = try await z.visit.oldItems(ask,without:true,while:StepPass()).words
            let damaged = "The file of 1 device in iCloud is damaged and could not be read. It may hold more items.", over = connects ? "" : " Start Over sets it aside unread."
            let parts = result.components(separatedBy:"\n\n"), asked = question.components(separatedBy:"\n\n")
            try expect(ask.connects == connects && parts.contains(damaged+over) && parts.contains("iCloud has not brought the file of 1 device. It may hold more items. Try again later."+over),"\(connects): \(result)")
            try expect(asked.contains(damaged+over) && asked.contains("iCloud has not brought the file of 1 other device. This key may open it too. Check that this \(Device.name) is online and try again later."),"\(connects): \(question)")
            try expect(question.contains("Start Over") != connects && result.contains("Start Over") != connects,"\(connects): \(question) / \(result)")
        }
    }
    await test("T-736 with the newer key in iCloud Keychain a typed old key is not refused: the question says that connecting comes first, and still gives the items that only the old key opens") {
        let (sky,_,_,k1) = try await left(), chain = Chain(); share(chain,k1); let x = try Gear(sky,chain), page = await finding(x); try expect(page == .ready(2),"\(page)")
        guard let offer = await offered(x,k0.password) else { throw Failed(message:"refused: \(await typed(x,k0.password))") }
        try expect(offer.text(Date()).contains("is in iCloud Keychain") && offer.text(Date()).contains("Connect"),offer.text(Date()))
        try await x.open(); let said = try await x.visit.oldItems(offer,without:false,while:StepPass()); try expect(said.items.count == 2,"\(said)")
        let good = await typed(x,k1.password); try expect(good == "connected","the newer one, typed: \(good)")
    }
    await test("T-738 a device that missed two changes, with both new keys in iCloud Keychain, goes to the last one in one step and never has the one in between") {
        let sky = try Sky(), chain = Chain(), late = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,late,k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c])
        let k1 = try await changed(a), k2 = try await changed(a); share(late,k1,k2); try await seen(sky); await b.sync()
        let own = try b.device.saved().own; try expect(own.secret == k2 && !own.earlierSecrets.contains(k1),"it has \(own.secret == k2 ? "K2" : "another key"), and had K1: \(own.earlierSecrets.contains(k1))")
        // With only the one in between it is asked, and does not take it.
        let one = Chain(); share(one,k1); let d = try await device(sky,one,k0,"Dogwood",sends:false); await d.sync(); let status = await d.visit.cloud(), has = await d.visit.backupPassword()
        try expect(has == k0.password && status.keyChanged,"it took a key that was replaced: \(status)"); _ = c
    }
    await test("T-739 an item that came with an old key and is edited here raises no question beside words that were replaced before") {
        var a = VaultBody(device:UUID()), b = VaultBody(device:UUID()), item = demoCard("Alder")
        a = try a.saving(item,adding:[],now:1); item = a.list[0]; item.fields[.notes] = "first"; a = try a.saving(item,adding:[],now:1); b = b.combined(with:[a],now:1); let first = a
        item = b.list[0]; item.fields[.notes] = "second"; b = try b.saving(item,adding:[],now:2)
        // Only B's file is left. A device that never heard of B still has the first words.
        var x = VaultBody(device:UUID()).gaining(b,here:[],now:3).body; item = x.list[0]; try expect(item.fields[.notes] == "second","it did not come"); item.fields[.notes] = "third"; x = try x.saving(item,adding:[],now:4)
        let met = x.combined(with:[first],now:5).list; try expect(met.count == 1 && met[0].question == nil && met[0].fields[.notes] == "third","\(met.map { "\($0.fields[.notes] ?? ""), asks \($0.question != nil)" })")
    }
    await test("T-741 after Get My Items this device never claims to know a picture or words that it did not get: an item deleted or edited here asks and keeps them, and where everything came nothing is asked") {
        func photo() -> VaultBody.Adding { (SealedPhoto(id:UUID(),key:Data(repeating:7,count:32),file:Data(count:100)),CleanPicture(jpeg:Data(),width:3,height:2),.front) }
        func item(_ body: VaultBody,_ title: String) -> Item { body.list.first { $0.title == title }! }
        for what in ["a picture","words","words replaced since","nothing"] {
            // C has X. A changes it, or adds a picture to it, and B sees that and makes Y. C never heard of either.
            let start = try VaultBody(device:UUID()).saving(demoCard("X"),adding:[],now:1), p = photo()
            var a = VaultBody(device:UUID()).combined(with:[start],now:1), c = VaultBody(device:UUID()).combined(with:[start],now:1), between = a, x = item(a,"X")
            switch what {
            case "a picture": a = try a.saving(x,adding:[p],now:2); between = a
            case "nothing": break
            default:
                x.fields[.notes] = "changed on A"; a = try a.saving(x,adding:[],now:2); between = a
                if what != "words" { x = item(a,"X"); x.fields[.notes] = "again"; a = try a.saving(x,adding:[],now:2) }
            }
            var b = VaultBody(device:UUID()).combined(with:[a],now:2); b = try b.saving(demoCard("Y"),adding:[],now:3)
            let (got,said,_) = c.gaining(b,here:[],now:4); try expect(said.items == ["Y"],"\(what): came \(said.items)")
            for other in [a,b,between] {
                // Deleted here, then together with a device that has what this one did not get.
                let met = try got.deleting(item(got,"X"),now:5).combined(with:[other],now:6), there = met.record(x.id)!
                try expect((there.standing == .list) == (what != "nothing") && (what != "a picture" || met.held.contains(p.photo.id)),"\(what): X went to the Trash without a question, or stayed for nothing: \(there.standing)")
                if what.hasPrefix("words") {
                    var mine = item(got,"X"); mine.fields[.notes] = "changed on C"; let edited = try got.saving(mine,adding:[],now:5).combined(with:[other],now:6), texts = item(edited,"X").question?.texts.count ?? 1
                    try expect(texts == 2,"\(what): words were dropped without a question: \(texts)")
                }
            }
            // The item that came can be deleted and edited here, and the same one there is no second one and no question.
            let gone = try got.deleting(item(got,"Y"),now:5); try expect(!gone.list.contains { $0.title == "Y" } && gone.trash.contains { $0.title == "Y" },"\(what): Y cannot be deleted")
            let same = got.combined(with:[b],now:6).list.filter { $0.title == "Y" }; try expect(same.count == 1 && same[0].question == nil,"\(what): Y asks, or came twice")
            c = got
        }
        // A picture of an item that came, and that this device did not get: it is named, and a deletion here does not take it along.
        let p = photo(), a = try VaultBody(device:UUID()).saving(demoCard("Z"),adding:[p],now:1), (got,said,_) = VaultBody(device:UUID()).gaining(a,here:[],now:2)
        try expect(said.missing.count == 1,"\(said)"); let met = try got.deleting(item(got,"Z"),now:3).combined(with:[a],now:4)
        try expect(met.list.map(\.title) == ["Z"] && met.held.contains(p.photo.id),"a picture that never came went to the Trash without a question")
        // Both versions of an open question come, one in the list and one in the Trash, when the marks cannot stay.
        var one = a, two = VaultBody(device:UUID()).combined(with:[a],now:1), z = item(one,"Z"); z.fields[.notes] = "one"; one = try one.saving(z,adding:[],now:2); z = item(two,"Z"); z.fields[.notes] = "two"; two = try two.saving(z,adding:[],now:2)
        let asks = VaultBody(device:UUID()).gaining(one.joined(two),here:[],now:3).body, notes = Set((asks.list+asks.trash).compactMap { $0.fields[.notes] }).union(item(asks,"Z").question?.texts.compactMap { $0.item.fields[.notes] } ?? [])
        try expect(notes == ["one","two"],"\(notes)")
    }
    await test("T-742 a device file whose contents are damaged is counted in the question and named in the result with what Start Over does to it, and one of a newer version says to update") {
        let (sky,_,b,_) = try await left(), name = try b.name, good = try Data(contentsOf:sky.url.appendingPathComponent(name)), extra = sky.url.appendingPathComponent(CloudName.device(UUID()))
        var damaged = good; damaged[damaged.count-20] ^= 1; try damaged.write(to:extra); try await seen(sky)
        var x = try await apart(sky); guard let offer = await offered(x,k0.password) else { throw Failed(message:"not offered") }
        try expect(offer.others == 1 && offer.text(Date()).contains("The file of 1 device in iCloud is damaged and could not be read. It may hold more items.") && offer.text(Date()).contains("Start Over sets it aside unread"),"\(offer.others) others: \(offer.text(Date()))")
        var said = try await x.visit.oldItems(offer,without:false,while:StepPass()); try expect(said.items.count == 2 && said.words.contains("The file of 1 device in iCloud is damaged and could not be read. It may hold more items.") && said.words.contains("Start Over sets it aside unread"),said.words)
        // The same with a beginning that is no whole one.
        try Data("noise".utf8).write(to:extra); try await seen(sky); x = try await apart(sky); let odd = await offered(x,k0.password); try expect(odd?.others == 1 && odd!.text(Date()).contains("could not be read"),odd?.text(Date()) ?? "not offered")
        // From a newer version: its head, or what is in it.
        for newer in [Data("TouchSafe/backup/2\n".utf8)+Data(count:200),try CloudFile.seal(.object(["format":.int(99)]),k0)] {
            try newer.write(to:extra); try await seen(sky); x = try await apart(sky); guard let ask = await offered(x,k0.password) else { throw Failed(message:"not offered") }
            try expect(ask.others == 1 && ask.text(Date()).contains("newer version of TouchSafe") && !ask.text(Date()).contains("has not brought"),ask.text(Date()))
            said = try await x.visit.oldItems(ask,without:false,while:StepPass()); try expect(said.items.count == 2 && said.words.contains("newer version of TouchSafe"),said.words)
        }
    }
    await test("T-743 an item comes back from a daily backup with the good copy of its picture when the first one is damaged") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), picture = try files(sky).keys.first { CloudName.photo(in:$0) != nil }!, id = CloudName.photo(in:picture)!, data = try files(sky)[picture]!
        a.device.now += 86_400; let item = await a.visit.items()[0]; _ = try await a.visit.change(.delete(item)); await a.sync(); guard let copy = await a.visit.copies().last else { throw Failed(message:"no daily backup") }
        let folder = sky.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-21 10.00.00/Photos"); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true); try data.write(to:folder.appendingPathComponent(id.uuidString))
        var damaged = data; damaged[damaged.count-5] ^= 1; try damaged.write(to:sky.url.appendingPathComponent(picture)); a.device.folder.erase(id); try await seen(sky)
        let back = try await a.visit.bring(item.id,from:copy); try expect(back.missing.isEmpty && a.ids.contains(id),"it came back without its picture"); _ = try await a.visit.photo(id)
    }
    await test("T-744 the page that asks for the Recovery Key of another iCloud opens by itself, and waits for a form in front") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let sky = try Sky(), a = try await device(sky,Chain(),k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        let model = AppModel(Services(vault:b.service,pictures:ImagePictureCleaner(),cloud:b.box))
        func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("iCloud") { model.isOpen && model.desk.status.on && !model.desk.running }
        model.add(.card); try await a.visit.remove(device:try b.device.saved().device); await a.sync(); _ = try await changed(a); try await seen(sky)
        model.syncNow(); try await until("the other iCloud") { model.desk.status.foreign && !model.desk.running }; try expect(model.desk.page == nil,"it lies over the form")
        model.form = nil; try await until("the page") { model.watchCloud(); return model.desk.page == .connect }
    }
    await test("T-745 a device whose change of the key lost against one that was changed again takes the last key and ends its visit, sends what it has, and the keys before count no more") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        // A changes the key two times. B, which has not heard of it, changes the same one.
        let k1 = try await changed(a), k2 = try await changed(a), mine = try await b.box.newKey(); try await b.visit.changeKey(mine); try await seen(sky)
        func ends(_ when: String) async throws {
            let visit = b.visit!, done = Switch(); Task { _ = await visit.sync(); done.on = true }
            for _ in 0..<1000 where !done.on { try await Task.sleep(for:.milliseconds(5)) }
            try expect(done.on,"\(when): the visit to iCloud never ends")
        }
        try await ends("the first time"); let has = await b.visit.backupPassword(); try expect(has == k2.password,"it has \(has == k1.password ? "the key in between" : "another key")")
        // The same after a new start, when nothing is remembered of the notes.
        try await b.open(); try await ends("after a new start"); await settle([a,b],4)
        try await together([a,b],k2,["Alder","Birch"],"in the end")
        for (n,each) in [a,b].enumerated() { let own = try each.device.saved().own; try expect(own.counting.isEmpty && own.changedFrom.isEmpty && own.earlierSecrets.contains(k0),"device \(n): \(own.counting.count) keys before still count, or K0 is not kept to read with") }
    }
    // B changes K0 to M and M to M2. A changes K0 to K1 and K2, and C, which had taken M, changes that to N and N2. The notes of
    // A and C are the ones that iCloud keeps. No note leads from K2 to N2 or back. B has not looked yet. `ahead`: the clock of C is.
    func split(_ first: String,ahead: Bool = false) async throws -> (sky: Sky,chain: Chain,a: Gear,b: Gear,c: Gear,m: CloudSecret,m2: CloudSecret,k2: CloudSecret,n2: CloudSecret) {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
        let m = try await changed(b); await settle([c]); let has = await c.visit.backupPassword(); try expect(has == m.password,"C did not take M")
        let m2 = try await b.box.newKey(); try await b.visit.changeKey(m2)                 // not in iCloud yet
        // A has seen nothing of M: its own note is the one in the place.
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky)
        var k2 = k0, n2 = k0; defer { CloudFile.clock = { Date() } }
        for each in first == "A" ? ["A","C"] : ["C","A"] {
            CloudFile.clock = { Date().addingTimeInterval(each == "C" && ahead ? 86_400 : 0) }
            if each == "A" { _ = try await changed(a); k2 = try await changed(a) } else { _ = try await changed(c); n2 = try await changed(c) }
            try await Task.sleep(for:.milliseconds(5))
        }
        return (sky,chain,a,b,c,m,m2,k2,n2)
    }
    // The app of this device starts again. Nothing is left of what it read in iCloud.
    func started(_ gear: Gear,_ sky: Sky,_ chain: Chain) async throws -> Gear { await gear.box.leave(); let new = try Gear(sky,chain,before:gear); try await new.open(); return new }
    // A visit or a lock that has to end
    func ended(_ what: @escaping @Sendable () async -> Void) async throws -> Bool {
        let done = Switch(); Task { await what(); done.on = true }
        for _ in 0..<1000 where !done.on { try await Task.sleep(for:.milliseconds(5)) }
        return done.on
    }
    await test("T-746 a device whose two changes of the key both lost, against two others that were changed again, ends its visit on the key that won over the first of them, also after a new start; the two keys come together with one touch on the older one, nothing is lost, and then nothing is sent anymore; a late file that an earlier key locks is still read") {
        // B takes K2, whichever is older: M and all after it were made on K0, which A had replaced.
        for first in ["A","C"] {
            let (sky,chain,a,one,c,m,m2,k2,n2) = try await split(first), takes = k2, stays = first == "A" ? k2 : n2; try expect(CloudFile.isOlder(stays.salt,than:(first == "A" ? n2 : k2).salt),"not the older one"); var b = one
            func name(_ password: String?) -> String { [("K2",k2),("N2",n2),("M2",m2),("M",m),("K0",k0)].first { $0.1.password == password }?.0 ?? "another key" }
            func ends(_ when: String) async throws {
                let visit = b.visit!, over = try await ended { _ = await visit.sync() }
                try expect(over,"\(first) first, \(when): the visit to iCloud never ends")
                let has = await b.visit.backupPassword(); try expect(has == takes.password,"\(first) first, \(when): B has \(name(has))")
            }
            // The first look is one of a lock: with the change not sent, or while a visit after a new start is under way.
            if first == "C" { b = try await started(b,sky,chain); let visit = b.visit!; Task { _ = await visit.sync() }; try await Task.sleep(for:.milliseconds(5)) }
            let locks = b.visit!, over = try await ended { await locks.finish() }; try expect(over,"\(first) first: the lock waits for good"); try await b.open()
            try await ends("the first time"); try await ends("again")
            let salt = try b.device.saved().own.secret!.salt; b = try await started(b,sky,chain); try await ends("after a new start"); b = try await started(b,sky,chain); try await ends("after another one")
            try expect(try b.device.saved().own.secret!.salt == salt,"another key after a new start")
            // Those with the newer key are asked for the older one, and it is one touch on each.
            await settle([a,b,c],2)
            for other in first == "A" ? [c] : [a,b] {
                let own = try other.device.saved().own.secret!, status = await other.visit.cloud(); try expect(status.older?.isHere == true && !status.keyChanged,"it is not asked: \(status.problem ?? "nothing")")
                _ = try await other.visit.connect(try await other.box.join(password:nil,own.salt)); await other.sync()
            }
            await settle([a,b,c],4)
            try await together([a,b,c],stays,["Alder","Birch","Cedar"],"\(first) first, in the end")
            for (n,each) in [a,b,c].enumerated() { let own = try each.device.saved().own; try expect(own.changedFrom.isEmpty,"device \(n) keeps \(own.changedFrom.count) changes for good") }
            let before = try files(sky); await settle([a,b,c],2); b = try await started(b,sky,chain); await settle([b],2)
            try expect(try files(sky) == before,"a visit that finds nothing new sends something"); let has = await b.visit.backupPassword(); try expect(has == stays.password,"it changed again")
            // B keeps the keys before, to read with: the file of a lost device that still had M comes late.
            var lost = VaultBody(device:UUID()); lost = try lost.saving(demoCard("Dogwood"),adding:[],now:1)
            try CloudFile.seal(News(body:lost).json,m).write(to:sky.url.appendingPathComponent(CloudName.device(lost.device))); try await seen(sky); await settle([b],2)
            let there = await titles(b), status2 = await b.visit.cloud(); try expect(there.contains("Dogwood"),"\(first) first: a late file with M is not read: \(there)")
            try expect(status2.older == nil && !status2.keyChanged,"\(first) first: asked for a key by that file: \(status2.problem ?? "")")
        }
    }
    await test("T-747 a device that took a key after its own change lost never leaves it for another one that won, nor goes back to one that it changed itself, also while the note about that cannot be written") {
        func syncs(_ gear: Gear,_ when: String) async throws -> String? {
            let visit = gear.visit!, done = Switch(); Task { _ = await visit.sync(); done.on = true }
            for _ in 0..<1000 where !done.on { try await Task.sleep(for:.milliseconds(5)) }
            try expect(done.on,"\(when): the visit to iCloud never ends"); return await gear.visit.backupPassword()
        }
        // B has K2. Then N2 comes, which is older, and C changes it to N3. Neither is a reason to leave K2, in this visit or later.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
            let m = try await changed(b); await settle([c]); let m2 = try await b.box.newKey(); try await b.visit.changeKey(m2)
            try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky)
            let n2 = try await c.box.newKey(); try await Task.sleep(for:.milliseconds(5))          // made first, and kept later
            _ = try await changed(a); let k2 = try await changed(a), note = sky.url.appendingPathComponent(CloudName.keyNote(m.salt))
            try expect(!FileManager.default.fileExists(atPath:note.path),"M has a note already")
            // B hears of A's change alone.
            try CloudFile.seal(.object(["next":.data(m2.salt)]),m).write(to:note)
            var has = try await syncs(b,"A's change"); try expect(has == k2.password,"it did not take K2")
            try FileManager.default.removeItem(at:note); try await c.visit.changeKey(n2); await settle([c],3); try await seen(sky)
            has = try await syncs(b,"the older one comes"); try expect(has == k2.password,"it left K2 for N2"); var asked = await b.visit.cloud(); try expect(asked.older?.isHere == true,"nobody is asked for the older one")
            try await Task.sleep(for:.milliseconds(5)); let n3 = try await changed(c); try await seen(sky)
            has = try await syncs(b,"the older one is newer now"); try expect(has == k2.password,has == n3.password ? "it left K2 for N3" : "it has another key"); asked = await b.visit.cloud(); try expect(asked.older == nil && !asked.keyChanged,"asked for a newer key")
            try await b.open(); has = try await syncs(b,"after a new start"); try expect(has == k2.password,"it left K2 after a new start"); has = try await syncs(b,"again"); try expect(has == k2.password,"it changed again")
        }
        // Only the first of B's two changes lost. The other one asks for nothing, and no key before counts anymore.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
            _ = try await changed(b); _ = try await changed(b); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky)
            let k1 = try await changed(a); try await seen(sky)
            let has = try await syncs(b,"the first of two lost"); try expect(has == k1.password,"it did not take K1"); await settle([a,b],4); try await together([a,b],k1,["Alder","Birch"],"the first of two lost")
            let own = try b.device.saved().own; try expect(own.counting.isEmpty && own.changedFrom.isEmpty,"\(own.counting.count) keys before still count")
        }
        // B lost its change to A's K1, took that, and changes it to K3. A double of the note about K1 is in the way.
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        let k1 = try await changed(a); try await b.visit.changeKey(try await b.box.newKey()); try await seen(sky)
        var has = try await syncs(b,"A's change won"); try expect(has == k1.password,"it did not take K1")
        let double = sky.url.appendingPathComponent(CloudName.keyNote(k1.salt)+" 2"); try Data("a double".utf8).write(to:double); try await seen(sky)
        let k3 = try await b.box.newKey(); try await b.visit.changeKey(k3)
        for n in 0..<2 { has = try await syncs(b,"visit \(n) without a note"); try expect(has == k3.password,"it went back to the key that it changed") }
        try await b.open(); has = try await syncs(b,"after a new start"); try expect(has == k3.password,"it went back after a new start")
        try FileManager.default.removeItem(at:double); try await seen(sky); await settle([b,a],4); try await together([a,b],k3,["Alder","Birch"],"with the note")
    }
    await test("T-748 a device whose change of the key lost is not asked for the key that won, and does not take it, once no device has that one: it stays with the key of all the others and sends, and its lost change holds nothing up; when such a device comes back one touch joins the two keys; while a device has it, iCloud off and on with the same key does not forget the change") {
        for how in ["cannot take it","could take it"] {
            // B and A changed the same key, A's note won, and A is lost. Everybody left is on B's key.
            let sky = try Sky(), chain = Chain(), late = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,late,k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c])
            let won = try await changed(a), mine = try await b.box.newKey()
            if how == "cannot take it" { share(late,won,mine); b.faces.record = FaceRecord(vault:b.faces.now,shared:.init(face:Data("another".utf8))) }
            try await b.visit.changeKey(mine); try await seen(sky); await b.sync()
            var status = await b.visit.cloud(); try expect(status.keyChanged,"\(how): not asked while A has the key, so this proves nothing: \(status)")
            // Off and on again with its own key, while A is there: the note is still the one that counts.
            try await b.visit.disconnect(); _ = try await b.visit.connect(mine); await b.sync()
            status = await b.visit.cloud(); try expect(status.keyChanged,"\(how): off and on forgot a change that lost: \(status)")
            _ = try await c.visit.connect(try await c.box.join(password:mine.password,k0.salt)); try await b.visit.remove(device:try a.device.saved().device); await settle([c,b])
            // A file of some other device is listed and never arrives. It says nothing.
            let stray = CloudName.device(UUID()); try Data(contentsOf:sky.url.appendingPathComponent(try c.name)).write(to:sky.url.appendingPathComponent(stray)); sky.late = [stray]
            share(late,won); try await seen(sky); await settle([b,c],2)
            for when in ["at once","after a new start","after off and on"] {
                if when == "after a new start" { try await b.open() }
                if when == "after off and on" { try await b.visit.disconnect(); _ = try await b.visit.connect(mine) }
                await settle([b,c],2); status = await b.visit.cloud()
                let has = await b.visit.backupPassword(); try expect(has == mine.password,"\(how), \(when): B left the key that every device has")
                try expect(!status.keyChanged && status.older == nil && status.problem == nil,"\(how), \(when): asked for a key that no device has: \(status.problem ?? "")")
            }
            _ = try await b.visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")]); await settle([b,c]); try await together([b,c],mine,["Alder","Birch","Cedar","Dogwood"],how)
            let before = try files(sky); await settle([b,c],2); try expect(try files(sky) == before,"\(how): a visit that finds nothing new sends something")
        }
        // A was only away, and meanwhile all files had B's key. Its key and B's are two keys in use, and one touch joins them.
        let sky = try Sky(), chain = Chain(), late = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,late,k0,"Birch"); await settle([a,b])
        let won = try await changed(a), name = try a.name, file = try files(sky)[name]!; try FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)); try await seen(sky)
        let mine = try await b.box.newKey(); try await b.visit.changeKey(mine); share(late,won); await settle([b],2)
        var has = await b.visit.backupPassword(); try expect(has == mine.password,"it took a key that no device has")
        try file.write(to:sky.url.appendingPathComponent(name)); try await seen(sky); await settle([b],2)
        has = await b.visit.backupPassword(); let asked = await b.visit.cloud(); try expect(has == mine.password && asked.older?.isHere == true && !asked.keyChanged,"B does not say that there are two keys: \(asked.problem ?? "nothing")")
        _ = try await b.visit.connect(try await b.box.join(password:nil,mine.salt)); await settle([a,b],3); try await together([a,b],won,["Alder","Birch"],"with A again")
    }
    await test("T-749 a change of the Recovery Key on a device that took a key after its own changes lost: it keeps the new key while others still have theirs, at once and after a new start, whichever key is older, and in the end all are on one with nothing lost") {
        for (first,ahead) in [("A",false),("C",false),("A",true)] { for again in [false,true] {
            let (sky,chain,a,one,c,_,_,k2,n2) = try await split(first,ahead:ahead); var b = one; let when = "\(first) first\(ahead ? ", C ahead" : "")\(again ? ", after a new start" : "")"; await settle([b],1)
            var has = await b.visit.backupPassword(); try expect(has == k2.password,"\(when): B did not take K2, so this proves nothing")
            if again { b = try await started(b,sky,chain) }
            let b3 = try await changed(b); has = await b.visit.backupPassword(); try expect(has == b3.password,"\(when): B left the key that the person made\(has == n2.password ? " for N2" : has == k2.password ? " for K2" : "")")
            b = try await started(b,sky,chain); await settle([b],2); await settle([a,b,c],3); has = await b.visit.backupPassword(); try expect(has == b3.password,"\(when): B left it later")
            // The one that B had follows its note. The third one and these two have keys that were made apart, and the older one stays, by one touch.
            let stays = ahead ? b3 : n2
            for _ in 0..<3 { for each in [a,b,c] { if let own = await each.visit.cloud().older?.own { _ = try await each.visit.connect(try await each.box.join(password:nil,own)); await settle([a,b,c],2) } } }
            try await together([a,b,c],stays,["Alder","Birch","Cedar"],when)
            let before = try files(sky); await settle([a,b,c],2); try expect(try files(sky) == before,"\(when): a visit that finds nothing new sends something")
        } }
        // The notes about what was lost were away when the person changed the key, after a new start, and come later.
        do {
            let (sky,chain,_,one,_,m,_,k2,_) = try await split("A"); var b = one; await settle([b],1); var has = await b.visit.backupPassword(); try expect(has == k2.password,"B did not take K2")
            sky.late = Set([k0,m].map { CloudName.keyNote($0.salt) }); try await seen(sky); b = try await started(b,sky,chain); let b3 = try await b.box.newKey(); try await b.visit.changeKey(b3); await b.sync()
            sky.late = []; try await seen(sky); await settle([b],2); has = await b.visit.backupPassword(); try expect(has == b3.password,"B left the key that the person made when the notes came")
        }
        // B changed the key two times on its own. The key that won over the first one was on no device, so that was settled. Its device
        // comes back: B keeps what the person made last, one touch joins the two, and the key it takes is not saved yet.
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        let won = try await changed(a), name = try a.name, file = try files(sky)[name]!; try FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)); try await seen(sky)
        try await b.visit.changeKey(try await b.box.newKey()); await settle([b],2); let b3 = try await changed(b); try await b.visit.notePasswordSaved()
        try file.write(to:sky.url.appendingPathComponent(name)); try await seen(sky); await settle([b],2)
        let has = await b.visit.backupPassword(), asked = await b.visit.cloud(); try expect(has == b3.password && asked.older?.isHere == true && asked.passwordSaved,"B left the key that the person made last, or says nothing: \(asked.problem ?? "nothing")")
        _ = try await b.visit.connect(try await b.box.join(password:nil,b3.salt)); let status = await b.visit.cloud(); try expect(!status.passwordSaved,"the page says that the key it took is saved"); await settle([a,b],3); try await together([a,b],won,["Alder","Birch"],"with the device that came back")
    }
    await test("T-750 a device whose change lost never takes a key that was replaced since, and is never told that it is the newer one, while the note that says so is away after a new start; once the time for that note is up the key counts as one made apart, and no touch connects with it while the note is only listed") {
        for steps in ["through K1","in one step"] { for away in ["on its way","nowhere"] {
            // C has K1 and not K2, so a device file has the key that B went past.
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Cedar"), when = "\(steps), \(away)"; var b = try await device(sky,chain,k0,"Birch"); await settle([a,b,c])
            let k1 = try await changed(a); try await b.visit.changeKey(try await b.box.newKey())
            if steps == "through K1" { await settle([b],2); let has = await b.visit.backupPassword(); try expect(has == k1.password,"\(when): B did not take K1") }
            _ = try await c.visit.connect(try await c.box.join(password:k1.password,k0.salt)); await settle([c],2)
            let k2 = try await changed(a); await settle([b],2); var has = await b.visit.backupPassword(); try expect(has == k2.password,"\(when): B did not take K2")
            let name = CloudName.keyNote(k1.salt), note = try files(sky)[name]!
            if away == "nowhere" { try FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)) } else { sky.late = [name] }
            try await seen(sky); b = try await started(b,sky,chain)
            for n in 0..<2 {
                await b.sync(); has = await b.visit.backupPassword(); let status = await b.visit.cloud()
                try expect(has == k2.password,"\(when), visit \(n): B went to \(has == k1.password ? "K1, which was replaced" : "another key")"); try expect(!status.keyChanged,"\(when), visit \(n): asked for a key that was replaced")
                // No time passes for a note in these tests. C does have K1, so nothing is said in silence.
                try expect(status.older?.isHere == (away == "nowhere"),"\(when), visit \(n): asked \(status.older != nil), one touch \(status.older?.isHere == true)")
            }
            if steps == "through K1", away == "on its way" { let news = await b.visit.cloudHasNews(); try expect(!news,"\(when): every look begins a visit") }
            sky.late = []; try note.write(to:sky.url.appendingPathComponent(name)); try await seen(sky); await settle([b,c],2)
            _ = try await c.visit.connect(try await c.box.join(password:k2.password,k1.salt)); await settle([c,b,a],4); try await together([a,b,c],k2,["Alder","Birch","Cedar"],when)
            for (n,each) in [a,b,c].enumerated() { let own = try each.device.saved().own; try expect(own.counting.isEmpty && own.changedFrom.isEmpty,"\(when): device \(n): \(own.counting.count) keys before still count") }
        } }
    }
    await test("T-751 a device that took a key three changes later never goes back to one in between while a note is away after a new start, though a device file still has that one") {
        // A: K0 to K1, K2 and K3. C stays with K1. B changed K0 too and lost.
        for away in ["on its way","nowhere"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Cedar"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b,c])
            let k1 = try await changed(a); _ = try await c.visit.connect(try await c.box.join(password:k1.password,k0.salt)); await settle([c],2)
            let k2 = try await changed(a); try await b.visit.changeKey(try await b.box.newKey()); await settle([b],2); var has = await b.visit.backupPassword(); try expect(has == k2.password,"\(away): B did not take K2")
            let k3 = try await changed(a), name = CloudName.keyNote(k1.salt); await settle([b],2); has = await b.visit.backupPassword(); try expect(has == k3.password,"\(away): B did not take K3")
            if away == "nowhere" { try FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)) } else { sky.late = [name] }
            // Nor is A's file here, so nobody else shows B's key.
            sky.late.insert(try a.name); try await seen(sky)
            for n in 0..<3 {
                b = try await started(b,sky,chain); await b.sync(); has = await b.visit.backupPassword(); let status = await b.visit.cloud()
                try expect(has == k3.password && !status.keyChanged,"\(away), start \(n): \(has == k1.password ? "B went back to K1" : status.keyChanged ? "B is asked for a key it went past" : "another key")")
            }
        }
    }
    await test("T-752 a device that was in a drawer and changed the key months ago takes nobody back by itself: the one whose change lost to it stays with those that followed it, and a person joins them by one touch") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
        let k1 = try await a.box.newKey(); try await Task.sleep(for:.milliseconds(5))            // made first, and nobody hears of it
        var m3 = k0; for _ in 0..<3 { m3 = try await changed(b); await settle([c],2) }
        var has = await c.visit.backupPassword(); try expect(has == m3.password,"C did not follow, so this proves nothing")
        // The drawer opens: iCloud keeps A's note about K0 in place of B's.
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky); try await a.visit.changeKey(k1); await settle([a],2)
        for n in 0..<3 { await settle([b,c],1); has = await b.visit.backupPassword(); try expect(has == m3.password,"visit \(n): B left the key that everybody moved on to\(has == k1.password ? " for the one from the drawer" : "")") }
        let asks = [await b.visit.cloud(),await c.visit.cloud(),await a.visit.cloud()]; try expect(asks[0].older?.isHere == true && asks[1].older?.isHere == true && asks[2].older == nil && asks[2].problem == CloudWords.split,"not both sides know: \(asks.map { $0.problem ?? "nothing" })")
        for each in [b,c] { _ = try await each.visit.connect(try await each.box.join(password:nil,m3.salt)); await each.sync() }
        await settle([a,b,c],4); try await together([a,b,c],k1,["Alder","Birch","Cedar"],"after one touch on each")
    }
    await test("T-753 two devices on two keys, each with the other one's key among those it had before, both say so, and one touch joins them") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,chain,k0,"Cedar"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b,c])
        let m = try await changed(b); await settle([c],2); try await b.visit.changeKey(try await b.box.newKey())
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky); let k1 = try await changed(a)
        await settle([b],2); var has = await b.visit.backupPassword(); try expect(has == k1.password,"B did not take K1")
        // The note about M never came, and A takes M by one touch, as its page asks.
        try? FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(m.salt))); try await seen(sky); b = try await started(b,sky,chain)
        _ = try await a.visit.connect(m); await settle([a],2); has = await a.visit.backupPassword(); try expect(has == m.password,"A has another key"); try await c.visit.disconnect(); await settle([a,b],1)
        let (one,two) = (await a.visit.cloud(),await b.visit.cloud())
        try expect(one.problem == CloudWords.split && two.older?.isHere == true,"apart, and A says \(one.problem ?? "nothing"), B \(two.problem ?? "nothing")")
        _ = try await b.visit.connect(try await b.box.join(password:nil,k1.salt)); await settle([a,b],4); try await together([a,b],m,["Alder","Birch","Cedar"],"after one touch")
        // The same when that key only reads on the device that is asked, because everything was settled before A took it.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
            let m = try await b.box.newKey(); try await b.visit.changeKey(m); let k1 = try await changed(a)
            try? FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(m.salt))); try await seen(sky); await settle([b,a],3); b = try await started(b,sky,chain); await settle([b],1)
            let own = try b.device.saved().own; try expect(own.secret == k1 && own.readOnly.contains(m.salt),"M still counts, so this proves nothing")
            _ = try await a.visit.connect(m); await settle([a,b],2); let one = await a.visit.cloud(), two = await b.visit.cloud()
            try expect(one.problem == CloudWords.split && two.older?.isHere == true,"settled: A says \(one.problem ?? "nothing"), B \(two.problem ?? "nothing"), one touch \(two.older?.isHere == true)")
            _ = try await b.visit.connect(try await b.box.join(password:nil,k1.salt)); await settle([a,b],4); try await together([a,b],m,["Alder","Birch"],"settled, after one touch")
        }
    }
    await test("T-754 a file of a key that is over, which comes late, brings what is missing here and has no other say: no deletion, no edit, no removal of a device; its words and pictures of an item that is here wait in the Trash; nobody is asked, and nothing comes from a device that was removed") {
        for removed in [false,true] {
            let sky = try Sky(), other = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); var d = try await device(sky,chain,k0,"Cedar"); await settle([a,b,d])
            // D is in a place without iCloud, with everything as it was.
            for (name,data) in try files(sky) { let to = other.url.appendingPathComponent(name); try FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:to) }
            let place = sky.url.appendingPathComponent(try d.name), mine = try b.device.saved().device
            try FileManager.default.removeItem(at:place); try await seen(sky); let k1 = try await changed(a); await settle([b,a],3)
            let own = try b.device.saved().own; try expect(own.secret == k1 && own.counting.isEmpty,"it is not settled, so this proves nothing"); if removed { try await a.visit.remove(device:try d.device.saved().device); await settle([a,b],2) }
            d = try await started(d,other,Chain())
            var list = await d.visit.items(); _ = try await d.visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")])
            var alder = list.first { $0.title == "Alder" }!; alder.fields[.notes] = "words of D"; _ = try await d.visit.save(alder,adding:[demoPhoto("more of alder",.back)])
            // It deletes Birch for good, with its picture.
            let picture = try b.device.saved().record(list.first { $0.title == "Birch" }!.id)!.photos[0].id
            _ = try await d.visit.change(.delete(list.first { $0.title == "Birch" }!)); let thing = await d.visit.trash().things.first { $0.title == "Birch" }!; _ = try await d.visit.change(.forGood(thing)); try await d.visit.remove(device:mine); await d.sync(); await d.sync()
            for (name,data) in try files(other) where name == place.lastPathComponent || CloudName.photo(in:name) != nil { try data.write(to:sky.url.appendingPathComponent(name)) }
            // What came is a change of B like any other: from the first visit on, neither its vault nor the file it sends speaks of copies.
            try await seen(sky); await b.sync()
            guard let sent = try files(sky)[b.name], case .json(let json) = CloudFile.open(sent,key:k1.key) else { throw Failed(message:"B's file cannot be read") }
            for (what,one) in [("its vault",try b.device.saved()),("its file in iCloud",try News(json).body)] {
                try expect(removed || one.items.contains { $0.words.contains { $0.value["title"]?.string == "Dogwood" } },"nothing came into \(what), so this proves nothing")
                try expect(!one.items.contains { ($0.text+$0.place+$0.photos.flatMap(\.state)).contains { !$0.copies.isEmpty } },"\(what) speaks of copies")
            }
            await settle([b],2)
            list = await b.visit.items(); let things = await b.visit.trash().things.map(\.title), status = await b.visit.cloud(), body = try b.device.saved()
            try expect(list.map(\.title).sorted() == ["Alder","Birch","Cedar"]+(removed ? [] : ["Dogwood"]),"removed \(removed): \(list.map(\.title).sorted())")
            try expect(list.first { $0.title == "Alder" }!.fields[.notes] != "words of D" && list.first { $0.title == "Alder" }!.photos.count == 1,"an edit came through")
            try expect(status.on && !status.removed && status.older == nil && status.problem == nil && body.device == mine && !body.away.contains(mine),"it asks or was removed: \(status)")
            if removed { try expect(things.isEmpty,"from a removed device: \(things)"); continue }
            // The picture that D erased goes to iCloud again: its deletion counts for nothing, and nobody else can do it.
            let place2 = sky.url.appendingPathComponent(CloudName.photo(picture)); try? FileManager.default.removeItem(at:place2); try await seen(sky); await settle([b,a],2)
            try expect(FileManager.default.fileExists(atPath:place2.path),"the picture is not sent again")
            // The other words are an item in the Trash, with the picture that B never saw.
            let back = body.items.filter { $0.standing == .trash && $0.words.newest?.value["title"]?.string == "Alder" }.flatMap(\.photos)
            try expect(things == ["Alder"] && back.count == 1 && b.ids.contains(back[0].id) && body.record(alder.id)!.photos.count == 1,"gone in silence: \(things), \(back.count) pictures")
            let before = try files(sky); await settle([b,a],3); let again = try b.device.saved(); try expect(again.items == body.items,"every visit brings it again"); _ = before
            // D takes the new key, and its file counts in full again.
            share(chain,k1); d = try await started(d,sky,chain); _ = try await d.visit.items(); await settle([d,b,a],4)
            let has = await d.visit.backupPassword(), there = await titles(d); try expect(has == k1.password && there.contains("Dogwood"),"D did not follow: \(there)")
        }
    }
    await test("T-755 a typed key that opens a file here connects when its note names a key that nobody has, although a listed file never arrives; once that file comes with the newer key, the note leads on") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        let k1 = try await a.box.newKey(); try await a.visit.changeKey(k1); await settle([a],2); chain.all.removeAll { $0.password == k1.password }
        sky.late = [try a.name]; try await seen(sky); let new = try Gear(sky,Chain()); try await new.open()
        let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:Chain().keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001), page = Task { for await _ in box.search(nil) {} }
        var early = "connected"; do { _ = try await box.join(password:k0.password,nil) } catch { early = error is OldKey ? "offered its items" : error.localizedDescription }
        try expect(clock.now < 110 && early.hasPrefix("iCloud has not brought 1 of the files"),"before the time was up: \(early)")
        for _ in 0..<20_000 where clock.now < 130 { try await Task.sleep(for:.milliseconds(1)) }
        var after = "connected"; do { _ = try await box.join(password:k0.password,nil) } catch { after = error is OldKey ? "offered its items" : error.localizedDescription }
        page.cancel(); try expect(after == "connected","once the time was up: \(after)")
        let said = await typed(new,k0.password); try expect(said == "connected","K0, the only key that anybody here can use: \(said)")
        _ = try await new.visit.connect(try await new.box.join(password:k0.password,nil)); await new.sync(); var status = await new.visit.cloud(); try expect(!status.keyChanged,"asked for a key that nobody has")
        sky.late = []; try await seen(sky); await new.sync(); status = await new.visit.cloud(); try expect(status.keyChanged,"the note does not lead on once its key has a file: \(status.problem ?? "nothing")")
        // A note that itself never came: nobody knows what it says, and the key gives its items only.
        let sky2 = try Sky(), c = try await device(sky2,Chain(),k0,"Cedar"), d = try await device(sky2,Chain(),k0,"Dogwood"); _ = try await changed(c); _ = d; sky2.late = [CloudName.keyNote(k0.salt)]; try await seen(sky2)
        let old = await offered(try Gear(sky2),k0.password); try expect(old != nil && old?.certain == false,"a key whose note never came connects")
    }
    await test("T-756 a key in iCloud Keychain whose note never comes does not hold up the touch for another one that a file proves, and is never taken itself; a set-aside file that is missing still holds it up") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        let k1 = try await changed(a); sky.late = [CloudName.keyNote(k0.salt)]; try await seen(sky)
        let all = await answers(sky,chain); try expect(all.contains { $0.finding == .downloading(1) } && "\(all.last!.finding)".hasPrefix("ready("),"the page says \(all.map(\.finding))")
        let got = await taken(try Gear(sky,chain)); try expect(got == k1,got == k0 ? "it took the key that cannot be judged" : "one touch does not connect")
        // A folder of a Start Over with a file that is not here.
        let folder = sky.url.appendingPathComponent(CloudName.asidePrefix+"2026-12-22 10.00.00"), name = CloudName.device(UUID()); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        try Data(contentsOf:sky.url.appendingPathComponent(try b.name)).write(to:folder.appendingPathComponent(name)); sky.late.insert(folder.lastPathComponent+"/"+name); try await seen(sky)
        let none = await taken(try Gear(sky,chain)), page = await says(sky,chain); try expect(none == nil && "\(page)".hasPrefix("missing("),"with a set-aside file away: \(page)")
    }
    await test("T-757 a note about a changed key that arrives alone, after all the files, begins a visit, and nothing does when nothing is new") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        let name = CloudName.keyNote(k0.salt), k1 = try await a.box.newKey(); try await a.visit.changeKey(k1); await settle([a],2); sky.late = [name]; try await seen(sky); await settle([b],2)
        var has = await b.visit.backupPassword(), news = await b.visit.cloudHasNews(); try expect(has == k0.password && !news,"B knows of the change already, or looks without news")
        sky.late = []; try await seen(sky); news = await b.visit.cloudHasNews(); try expect(news,"the note came, and nothing happens")
        await settle([b,a],3); has = await b.visit.backupPassword(); news = await b.visit.cloudHasNews(); try expect(has == k1.password && !news,"B did not follow, or every look begins a visit")
        // One that iCloud names only after the last visit is asked for by the look itself.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b]); _ = try await changed(a)
            let place = sky.url.appendingPathComponent(name), data = try Data(contentsOf:place); try FileManager.default.removeItem(at:place); try await seen(sky); await settle([b],2)
            sky.asked = []; sky.late = [name]; try data.write(to:place); try await seen(sky); let news = await b.visit.cloudHasNews(); try expect(!news && sky.asked.contains(name),"named later: news \(news), asked for \(sky.asked.contains(name))")
            sky.late = []; try await seen(sky); let now = await b.visit.cloudHasNews(); try expect(now,"named later: it came, and nothing happens")
        }
        // Also on a device that waits beside files with a key that it never had: it was removed, and the key was changed.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
            try await a.visit.remove(device:try b.device.saved().device); let k1 = try await changed(a), place = sky.url.appendingPathComponent(name), data = try Data(contentsOf:place)
            try FileManager.default.removeItem(at:place); try await seen(sky); await settle([b],2); let status = await b.visit.cloud(), before = await b.visit.cloudHasNews(); try expect(status.foreign && !before,"it does not wait, so this proves nothing: \(status)")
            try data.write(to:place); try await seen(sky); let now = await b.visit.cloudHasNews(); try expect(now,"beside another iCloud: the note came, and nothing happens"); await settle([b],2); let has = await b.visit.backupPassword(); try expect(has == k1.password,"B did not follow")
        }
        // The same in the folder of a Start Over that did not finish.
        let sky2 = try Sky(), chain2 = Chain(), c = try await device(sky2,chain2,k0,"Cedar"), d = try await device(sky2,chain2,k0,"Dogwood"); await settle([c,d]); let k2 = try await changed(c)
        let folder = CloudName.notBackPrefix+"2026-12-22 10.00.00", to = folder+"/"+name; try FileManager.default.createDirectory(at:sky2.url.appendingPathComponent(folder+"/Keys"),withIntermediateDirectories:true)
        try FileManager.default.moveItem(at:sky2.url.appendingPathComponent(name),to:sky2.url.appendingPathComponent(to)); sky2.late = [to]; try await seen(sky2); await settle([d],2)
        has = await d.visit.backupPassword(); news = await d.visit.cloudHasNews(); try expect(has == k0.password && !news,"in a folder: D knows of the change already, or looks without news")
        sky2.late = []; try await seen(sky2); news = await d.visit.cloudHasNews(); try expect(news,"in a folder: the note came, and nothing happens")
        await settle([d],2); has = await d.visit.backupPassword(); try expect(has == k2.password,"in a folder: D did not follow")
    }
    await test("T-758 a device that turned iCloud off with this one's key does not keep it from following the change that won, and one that is still connected does") {
        for off in [true,false] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
            let mine = try await changed(b); await settle([c],2); var has = await c.visit.backupPassword(); try expect(has == mine.password,"C did not follow, so this proves nothing"); if off { try await c.visit.disconnect() }
            try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky); let won = try await changed(a); await settle([b],2)
            has = await b.visit.backupPassword(); try expect(has == (off ? won : mine).password,"C off \(off): B has \(has == won.password ? "the key that won" : has == mine.password ? "its own key" : "another key")")
        }
    }
    await test("T-759 a device that a person removed does not keep this one from following the change that won, though its file is still there, and a key whose line was set aside asks for nothing") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
        let mine = try await changed(b); await settle([c],2); let place = sky.url.appendingPathComponent(try c.name), file = try Data(contentsOf:place)
        try await b.visit.remove(device:try c.device.saved().device); try file.write(to:place)
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky); let won = try await changed(a); try file.write(to:place); try await seen(sky); await settle([b],2)
        let has = await b.visit.backupPassword(); try expect(has == won.password,has == mine.password ? "the removed device keeps B on its own key" : "another key")
        // A changed K0 to K1 and K2, and a Start Over that ended early set only A's file aside. C's file still has K1.
        let sky2 = try Sky(), chain2 = Chain(), d = try await device(sky2,chain2,k0,"Dogwood"), e = try await device(sky2,chain2,k0,"Elm"), f = try await device(sky2,Chain(),k0,"Fir"); await settle([d,e,f])
        let k1 = try await changed(d); _ = try await f.visit.connect(try await f.box.join(password:k1.password,k0.salt)); await settle([f],2); _ = try await changed(d); let own = try await e.box.newKey(); try await e.visit.changeKey(own)
        let folder = sky2.url.appendingPathComponent(CloudName.asidePrefix+"2026-12-22 10.00.00"); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        try FileManager.default.moveItem(at:sky2.url.appendingPathComponent(try d.name),to:folder.appendingPathComponent(try d.name)); try await seen(sky2); await settle([e],2)
        let status = await e.visit.cloud(), stays = await e.visit.backupPassword(); try expect(stays == own.password && !status.keyChanged,"asked for a key whose line was set aside, or it took one: \(status.problem ?? "nothing")")
    }
    await test("T-790 the key that a person makes or types while a visit to iCloud is under way stays, no note leads to its own key or in a circle, and the others follow; a note to its own key that an earlier version wrote is put right") {
        for how in ["changed","connected and changed"] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
            var k1 = k0; if how != "changed" { k1 = try await changed(a) }
            let last = try await b.box.newKey(), first = k1, visit = b.visit!, during = Switch()
            // The person acts while the visit looks for iCloud.
            let act: @Sendable () async -> Void = { if how != "changed" { _ = try? await visit.connect(first) }; try? await visit.changeKey(last) }
            sky.looks = { if !during.on { during.on = true; Task { await act() }; usleep(60_000) } }
            await b.sync(); sky.looks = nil; await settle([b],2); let has = await b.visit.backupPassword(); try expect(has == last.password,"\(how): the person's key is gone")
            var leads: [Data:Data] = [:]; for key in [k0,k1,last] { if let data = try files(sky)[CloudName.keyNote(key.salt)], case .json(let json) = CloudFile.open(data,key:key.key) { leads[key.salt] = json.fields?["next"]?.data } }
            try expect(leads[k0.salt] == (how == "changed" ? last : k1).salt && leads[last.salt] == nil && (how == "changed" || leads[k1.salt] == last.salt),"\(how): a note leads to the wrong key")
            await settle([a,b],3); try await together([a,b],last,["Alder","Birch"],how)
        }
        // As 1.6.3 leaves it: A changed the key, and the note about K0 names K0.
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        let place = sky.url.appendingPathComponent(CloudName.keyNote(k0.salt)); try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true)
        try CloudFile.seal(.object(["next":.data(k0.salt)]),k0).write(to:place); try await seen(sky)
        let k1 = try await changed(a); await settle([b,a],3); let status = await a.visit.cloud(); try expect(!status.keyChanged,"A is asked for the key that it changed"); try await together([a,b],k1,["Alder","Birch"],"after a note to its own key")
    }
    await test("T-791 the key before counts until iCloud's whole list is there, and no longer than the visit that seals the last file again; a device that turned iCloud off holds nothing up, and its last word still counts for Delete the iCloud Copy") {
        // B edited and deleted, and its file is not named yet.
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
            var alder = await b.visit.items().first { $0.title == "Alder" }!; alder.fields[.notes] = "words of B"; _ = try await b.visit.save(alder,adding:[]); _ = try await b.visit.change(.delete(await b.visit.items().first { $0.title == "Birch" }!)); await b.sync()
            let place = sky.url.appendingPathComponent(try b.name), file = try Data(contentsOf:place); try FileManager.default.removeItem(at:place); sky.complete = false; try await seen(sky)
            _ = try await changed(a); await settle([a],2); let own = try a.device.saved().own; try expect(own.readOnly.isEmpty,"settled on a list that is not complete")
            try file.write(to:place); sky.complete = true; try await seen(sky); await settle([a],2)
            let list = await a.visit.items(); try expect(list.map(\.title) == ["Alder"] && list[0].fields[.notes] == "words of B","B's words and deletion do not count: \(list.map(\.title))")
        }
        do {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
            try await c.visit.disconnect(); let k1 = try await changed(a); await b.sync()
            let own = try b.device.saved().own; try expect(own.secret == k1 && own.counting.isEmpty,"after one visit K0 still counts on B"); await a.sync()
            try expect(try a.device.saved().own.counting.isEmpty,"C, which turned iCloud off, holds A up")
            try await b.visit.disconnect(); await settle([a],2); a.visit = nil; try await a.open(); await settle([a],2)
            let check = await a.visit.eraseCheck(); try expect(check.mayErase,"Delete the iCloud Copy is refused: \(check)")
        }
    }
    await test("T-792 after a Start Over, and on a device that connects anew with another key, a file of a key before has no say, though that device had the key") {
        for how in ["started over elsewhere","off and on with the newer key"] {
            let sky = try Sky(), other = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); var d = try await device(sky,chain,k0,"Cedar"); await settle([a,b,d])
            for (name,data) in try files(sky) { let to = other.url.appendingPathComponent(name); try FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:to) }
            let place = sky.url.appendingPathComponent(try d.name), mine = try a.device.saved().device; d = try await started(d,other,Chain())
            _ = try await d.visit.change(.delete(await d.visit.items().first { $0.title == "Birch" }!)); try await d.visit.remove(device:mine); await settle([d],2); let late = try files(other)[place.lastPathComponent]!
            var newer: CloudSecret
            if how == "started over elsewhere" { let (_,made) = try await starts(sky,"Maple"); newer = made; try late.write(to:place) }
            else { try await a.visit.disconnect(); try FileManager.default.removeItem(at:place); try await seen(sky); newer = try await changed(b); await settle([b],2); try late.write(to:place) }
            try await seen(sky); if how == "started over elsewhere" { await settle([a],1) }
            let own = how == "started over elsewhere" ? k0.salt : nil; _ = try await a.visit.connect(try await a.box.join(password:newer.password,own)); await settle([a],3)
            let list = await a.visit.items().map(\.title), status = await a.visit.cloud(), body = try a.device.saved()
            try expect(list.contains("Birch") && list.contains("Alder") && status.on && !status.removed && body.device == mine && !body.away.contains(mine),"\(how): the old file decided something: \(list.sorted()), \(status)")
        }
    }
    await test("T-793 the old file of a device that took another name since brings its items also when its key is over, on that device and on the others") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b])
        // B's vault was restored from an older copy, and what it had written before arrives when everything is settled.
        let before = try b.device.saved(), old = before.device, name = CloudName.device(old), late = try before.saving(demoCard("Dogwood"),adding:[],now:1)
        let file = try CloudFile.seal(late.news(needed:[],here:[]).json,k0); b.device.note = KeychainNote(device:old,count:before.seen.values.max()!+50); await settle([b,a],2)
        try expect(try b.device.saved().device != old,"B kept its name, so this proves nothing"); let k1 = try await changed(a); await settle([b,a],3)
        try expect(try [a,b].allSatisfy { try $0.device.saved().own.counting.isEmpty },"not settled, so this proves nothing")
        try file.write(to:sky.url.appendingPathComponent(name)); try await seen(sky)
        await b.sync(); let mine = await titles(b); try expect(mine.contains("Dogwood"),"B leaves its own item behind: \(mine)"); await settle([a,b],3)
        for each in [a,b] { let list = await titles(each), has = await each.visit.backupPassword(), status = await each.visit.cloud(); try expect(list == ["Alder","Birch","Dogwood"] && has == k1.password && status.problem == nil,"in the end: \(list), \(status.problem ?? "nothing")") }
    }
    await test("T-794 a device that only was away: what its late file brought asks nothing when it comes back with the new key, the item gets its picture, and Delete for Good of what waited in the Trash takes nothing from it; a file of a key that is over is not believed about what anybody has seen") {
        let sky = try Sky(), other = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); var d = try await device(sky,chain,k0,"Cedar"); await settle([a,b,d])
        for (name,data) in try files(sky) { let to = other.url.appendingPathComponent(name); try FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:to) }
        let place = sky.url.appendingPathComponent(try d.name); try FileManager.default.removeItem(at:place); try await seen(sky); let k1 = try await changed(a); await settle([b,a],3)
        try expect(try b.device.saved().own.counting.isEmpty,"not settled, so this proves nothing"); d = try await started(d,other,Chain())
        let alder = await d.visit.items().first { $0.title == "Alder" }!; _ = try await d.visit.save(alder,adding:[demoPhoto("more of alder",.back)]); _ = try await d.visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")]); await settle([d],2)
        // Its file comes first, without the pictures.
        try files(other)[place.lastPathComponent]!.write(to:place); try await seen(sky); await b.sync()
        let picture = try d.device.saved().record(alder.id)!.photos.map(\.id).first { id in !alder.photos.contains { $0.id == id } }!
        try expect(try b.device.saved().own.unsent.isEmpty,"pictures that are not here count as unsent")
        for (name,data) in try files(other) where CloudName.photo(in:name) != nil { try data.write(to:sky.url.appendingPathComponent(name)) }; try await seen(sky); await settle([b],3)
        try expect(b.ids.contains(picture),"the picture did not come")
        share(chain,k1); d = try await started(d,sky,chain); await settle([d,b,a],4)
        for (n,each) in [a,b,d].enumerated() {
            let body = try each.device.saved(), list = await each.visit.items(); try expect(list.map(\.title).sorted() == ["Alder","Birch","Cedar","Dogwood"],"device \(n): \(list.map(\.title))")
            try expect(list.allSatisfy { $0.question == nil },"device \(n) is asked: \(list.filter { $0.question != nil }.map(\.title))")
            try expect(list.first { $0.title == "Alder" }!.photos.count == 2 && body.items.filter { $0.photos.contains { $0.id == picture } }.count == 1,"device \(n): the picture is not in its item alone")
        }
        for thing in await b.visit.trash().things { _ = try await b.visit.change(.forGood(thing)) }; await settle([b,a,d],3)
        for (n,each) in [a,b,d].enumerated() { let list = await each.visit.items(); try expect(list.first { $0.title == "Alder" }!.photos.count == 2 && each.ids.contains(picture),"device \(n) lost the picture with the one in the Trash") }
        // Somebody who saw K0 writes that everybody has seen everything.
        let (one,two) = (try a.device.saved().device,try b.device.saved().device); var false1 = VaultBody(device:UUID()); false1 = try false1.saving(demoCard("Elm"),adding:[],now:1)
        for i in false1.items.indices { false1.items[i].text = false1.items[i].text.map { var c = $0; c.seen[one] = 999_999; c.seen[two] = .max; return c } }; false1.seen[two] = .max
        try CloudFile.seal(News(body:false1).json,k0).write(to:sky.url.appendingPathComponent(CloudName.device(false1.device))); try await seen(sky); await settle([a,b],3)
        for (each,name) in [(a,one),(b,two)] { let body = try each.device.saved(); try expect(body.device == name && body.seen.values.max()! < 1000 && body.list.contains { $0.title == "Elm" },"it was believed: \(body.seen.values.max()!), another name \(body.device != name)") }
    }
    await test("T-795 the newest key, typed, connects once the time for the only file that has it is up, on a new device and on a connected one, and not before; an older one does not") {
        for connected in [false,true] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b]); let k1 = try await changed(a); sky.late = [try a.name]; try await seen(sky); _ = b
            let own = connected ? k0.salt : nil, clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:chain.keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001), page = Task { for await _ in box.search(own) {} }
            func types(_ key: CloudSecret) async -> String { do { _ = try await box.join(password:key.password,own); return "connected" } catch { return error is OldKey ? "offered its items" : error.localizedDescription } }
            var said = await types(k1); if clock.now < 110 { try expect(said != "connected","connected \(connected): before the time was up") }
            for _ in 0..<20_000 where clock.now < 130 { try await Task.sleep(for:.milliseconds(1)) }
            said = await types(k1); try expect(said == "connected","connected \(connected): the newest key is refused: \(said)"); said = await types(k0); page.cancel(); try expect(said != "connected","connected \(connected): the older one connects")
        }
    }
    await test("T-796 a note to a key that nobody has does not hide another key that is here: one touch still joins the older one") {
        let older = try CloudFile.new(); try await Task.sleep(for:.milliseconds(5)); let mine = try CloudFile.new(), sky = try Sky(), chain = Chain(), c = try await device(sky,chain,older,"Cedar"), b = try await device(sky,chain,mine,"Birch"); await settle([c,b])
        let place = sky.url.appendingPathComponent(CloudName.keyNote(mine.salt)); try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true)
        try CloudFile.seal(.object(["next":.data(try CloudFile.new().salt)]),mine).write(to:place); try await seen(sky); await settle([b],2)
        let status = await b.visit.cloud(); try expect(status.older?.isHere == true && !status.keyChanged,"one touch does not join: \(status.problem ?? "nothing")")
        _ = try await b.visit.connect(try await b.box.join(password:nil,mine.salt)); await settle([b,c],3); try await together([b,c],older,["Birch","Cedar"],"after one touch")
    }
    await test("T-797 a changed key whose note never comes is not kept quiet for good: once its time is up both devices say that there are two keys") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b])
        let place = sky.url.appendingPathComponent(CloudName.keyNote(k0.salt)); try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true); try Data("damaged".utf8).write(to:place); try await seen(sky)
        _ = try await changed(a); await settle([b,a],2); let (one,two) = (await a.visit.cloud(),await b.visit.cloud()); try expect(one.older != nil && two.problem == CloudWords.split,"A says \(one.problem ?? "nothing"), B \(two.problem ?? "nothing")")
    }
    await test("T-798 a typed key whose own note never came connects nothing while no device file is there to open") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); let k1 = try await changed(a); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(try a.name)); sky.late = [CloudName.keyNote(k0.salt)]; try await seen(sky)
        let said = await typed(try Gear(sky,chain),k0.password); try expect(said != "connected","K0, which was changed, connects"); let newest = await typed(try Gear(sky,chain),k1.password); try expect(newest == "connected","the newest one does not: \(newest)")
    }
    await test("T-799 on a vault of an earlier version that still names a change from before the key it has, a change of the key stays: what the notes lead to is a key that this device had since") {
        // A: K0, K1, K2 and K3, and C stays with K2. B had K1, changed it, and has K3 now; its vault still says that it changed K1.
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Cedar"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b,c])
        let zero = try b.device.json()[["own","secret"]]!, k1 = try await changed(a); await settle([b],2); let one = try b.device.json()[["own","secret"]]!
        let k2 = try await changed(a); _ = try await c.visit.connect(try await c.box.join(password:k2.password,k0.salt)); await settle([c],2); let k3 = try await changed(a); await settle([b],3)
        var has = await b.visit.backupPassword(); try expect(has == k3.password,"B did not take K3"); await b.box.leave()
        var json = try b.device.json(); json[["own","earlierSecrets"]] = .list([zero,one]); json[["own","changedFrom"]] = .list([.data(k1.salt)]); json[["own","readOnly"]] = nil; try b.device.put(json)
        try expect(try b.device.saved().own.branch == [k1],"the vault is not as an earlier version left it"); b = try await started(b,sky,chain)
        let b3 = try await b.box.newKey(); try await b.visit.changeKey(b3)
        for n in 0..<3 { await b.sync(); has = await b.visit.backupPassword(); let status = await b.visit.cloud(); try expect(has == b3.password && !status.keyChanged,"visit \(n): B went to \(has == k3.password ? "K3" : has == k2.password ? "K2" : "another key"), or is asked: \(status.keyChanged)") }
        // And the old change holds nothing up once all have the new key.
        _ = try await c.visit.connect(try await c.box.join(password:b3.password,k2.salt)); await settle([a,c,b],4); try expect(try b.device.saved().own.counting.isEmpty,"the keys before count for good")
    }
    await test("T-800 Start Over finishes although a listed device file never arrives, once its time is up and not before; when that file comes later or in the middle, under a key that was set aside, it asks nobody, connects nobody and has no say, and what is missing comes from it where that key was; the question says that it is set aside unread") {
        for how in ["never arrives","never arrives, and can be moved","comes later","comes in the middle"] {
            // C deleted Birch and has an item of its own. X had the key once.
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), x = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,x,c]); try await x.visit.disconnect()
            _ = try await c.visit.save(demoCard("Dogwood"),adding:[]); _ = try await c.visit.change(.delete(await c.visit.items().first { $0.title == "Birch" }!)); await c.sync()
            let name = try c.name, place = sky.url.appendingPathComponent(name), file = try Data(contentsOf:place), movable = how.hasSuffix("moved")
            if movable { sky.late = [name] } else { try FileManager.default.removeItem(at:place); sky.ghosts = [name] }        // only named, or with a place in the folder
            try await seen(sky); let before = try files(sky)
            // Before the time is up it waits, and moves nothing.
            if how == "never arrives" {
                let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:chain.keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001); var said = "started over"
                do { _ = try await box.startOver() } catch { said = error.localizedDescription }
                try expect(clock.now < 115 && said == CloudWords.downloading,"after \(clock.now) s: \(said)"); try expect(try files(sky) == before,"it moved something before the time was up")
            }
            if how == "comes in the middle" { let came = Switch(); sky.moves = { _,_ in if !came.on { came.on = true; try? file.write(to:place) }; return true } }
            let made = try await x.box.startOver(); sky.moves = nil; _ = try await x.visit.startedOver(made); await settle([x],2)
            var status = await x.visit.cloud(), list = await titles(x); try expect(status.on && status.older == nil && list.contains("Birch"),"\(how): \(status), \(list)")
            let aside = try tops(sky).filter { $0.hasPrefix(CloudName.asidePrefix) }; try expect(aside.count == 1 && opens(try files(sky)[aside[0]+"/"+(try a.name)],k0) && (try files(sky)[aside[0]+"/"+name] != nil) == movable,"\(how): not set aside as it should be")
            await settle([a],1); let left = await a.visit.cloud(); try expect(left.leftBehind,"\(how): the device of the old key goes on: \(left)")
            if how == "comes later" { sky.ghosts = []; try file.write(to:place) }; if how == "comes in the middle" { sky.ghosts = [] }
            guard how.hasPrefix("comes") else { continue }
            try await seen(sky); await settle([x],3); status = await x.visit.cloud(); list = await titles(x)
            try expect(status.older == nil && !status.keyChanged && !status.leftBehind,"\(how): it asks: \(status)"); try expect(list == ["Alder","Birch","Cedar","Dogwood"],"\(how): \(list)")
            let said = await typed(try Gear(sky,chain),k0.password), touch = await taken(try Gear(sky,chain)); try expect(said != "connected" && touch != k0,"\(how): the old key connects")
        }
        let words = CloudDesk.Question.startOverWithout.text(Date()); try expect(words.contains("sets them aside unread") && words.contains("not erased"),words)
    }
    await test("T-801 a note to its own key that an earlier version wrote is put right also when this device read it before the person changed the key, and when a double of it is there") {
        for double in [false,true] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), name = CloudName.keyNote(k0.salt), place = sky.url.appendingPathComponent(name)
            try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true); let odd = try CloudFile.seal(.object(["next":.data(k0.salt)]),k0); try odd.write(to:place)
            if double { try odd.write(to:sky.url.appendingPathComponent(name+" 2")) }
            try await seen(sky); await settle([a,b]); let k1 = try await changed(a), status = await a.visit.cloud(); try expect(!status.keyChanged,"double \(double): A is asked for the key that it changed"); await settle([b,a],3); try await together([a,b],k1,["Alder","Birch"],"double \(double)")
        }
    }
    await test("T-802 the key is changed while a visit reads the daily backups: each of them is sealed with the new key all the same") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); await settle([a]); let copies = try files(sky).keys.filter { CloudName.copy(in:$0) != nil }; try expect(!copies.isEmpty,"no backups, so this proves nothing")
        let b = try await started(a,sky,chain), last = try await b.box.newKey(), visit = b.visit!, on = Switch()
        sky.reads = { name in if CloudName.copy(in:name) != nil, !on.on { on.on = true; Task { try? await visit.changeKey(last) }; usleep(60_000) } }
        await b.sync(); sky.reads = nil; await settle([b],3); try expect(on.on,"nothing was read, so this proves nothing")
        let left = try files(sky).filter { CloudName.copy(in:$0.key) != nil && CloudFile.salt(of:$0.value) != last.salt }; try expect(left.isEmpty,"\(left.count) backups still have the key before")
    }
    await test("T-803 a device that starts over while it is connected, and one that was left behind and types the new key, give a file of a key before no say, also when no folder has that key") {
        for how in ["left behind","starts over"] {
            let sky = try Sky(), other = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Birch"); var d = try await device(sky,chain,k0,"Cedar"); await settle([a,c,d])
            for (name,data) in try files(sky) { let to = other.url.appendingPathComponent(name); try FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:to) }
            let place = sky.url.appendingPathComponent(try d.name), own = sky.url.appendingPathComponent(try c.name); d = try await started(d,other,Chain())
            _ = try await d.visit.change(.delete(await d.visit.items().first { $0.title == "Birch" }!)); await settle([d],2); let late = try files(other)[place.lastPathComponent]!
            // No file and no note about K0 is in the folder: only A's file with K1 was there.
            for each in [place,own] { try FileManager.default.removeItem(at:each) }; let k1 = try await changed(a), note = sky.url.appendingPathComponent(CloudName.keyNote(k0.salt)), data = try Data(contentsOf:note); try FileManager.default.removeItem(at:note); _ = k1; try await seen(sky)
            if how == "left behind" {
                let (_,made) = try await starts(sky,"Maple"); try FileManager.default.createDirectory(at:note.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:note); try late.write(to:place); try await seen(sky); await c.sync()
                let status = await c.visit.cloud(); try expect(status.leftBehind,"it is not left behind, so this proves nothing: \(status)"); _ = try await c.visit.connect(try await c.box.join(password:made.password,k0.salt))
            } else { let made = try await c.box.startOver(); _ = try await c.visit.startedOver(made); try late.write(to:place); try await seen(sky) }
            await settle([c],3); let list = await titles(c); try expect(list.contains("Birch"),"\(how): the old file deleted Birch: \(list)")
        }
    }
    await test("T-804 a vault that was restored and connects with the newer key brings what its own old file in iCloud holds, before that file is written over") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b]); try await b.visit.disconnect(); let backup = try b.device.json(), count = try b.device.saved().count
        _ = try await b.visit.connect(k0); _ = try await b.visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")]); await b.sync(); let own = sky.url.appendingPathComponent(try b.name), file = try Data(contentsOf:own); try FileManager.default.removeItem(at:own); try await seen(sky)
        let k1 = try await changed(a); await b.box.leave(); try b.device.put(backup); b.device.note = KeychainNote(device:try b.device.saved().device,count:count)
        try file.write(to:own); try await seen(sky); let c = try await started(b,sky,chain); _ = try await c.visit.connect(k1); await settle([c],2)
        let list = await titles(c); try expect(list == ["Alder","Birch","Dogwood"],"what only its old file held is gone: \(list)"); await settle([a,c],3); let there = await titles(a); try expect(there == list,"A has \(there)")
    }
    await test("T-805 the newest key, typed and in iCloud Keychain, connects while its only file never comes, also beside a file with a changed key that iCloud Keychain does not have, after one change and after two") {
        for (hops,connected) in [(1,false),(2,false),(2,true)] {
            let sky = try Sky(), a = try await device(sky,Chain(),k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c]); let k1 = try await changed(a); var last = k1
            if hops == 2 { _ = try await c.visit.connect(try await c.box.join(password:k1.password,k0.salt)); await settle([c],2); last = try await changed(a) }
            sky.late = [try a.name]; try await seen(sky); let ring = Chain(); if hops == 2 { share(ring,k0) }; share(ring,last)
            let new = try Gear(sky,ring), own = connected ? k0.salt : nil, said = await typed(new,last.password,own); try expect(said == "connected","\(hops) changes, connected \(connected): \(said)")
            for old in hops == 2 ? [k0,k1] : [k0] { let said = await typed(try Gear(sky,ring),old.password,own); try expect(said != "connected","\(hops) changes, connected \(connected): an older one connects") }
        }
    }
    await test("T-806 without iCloud Keychain two devices on two keys both say so also when a note about the older key names one that nobody has: a key that this device had opens that note") {
        let sky = try Sky(), m = try CloudFile.new(); try await Task.sleep(for:.milliseconds(5)); let k1 = try CloudFile.new(), ring = Chain(), a = try await device(sky,Chain(),m,"Alder"), b = try await device(sky,ring,m,"Birch"); await settle([a,b])
        _ = try await a.visit.connect(k1); await a.sync(); _ = try await a.visit.connect(m); _ = try await b.visit.connect(k1); await settle([a,b],2)
        let note = sky.url.appendingPathComponent(CloudName.keyNote(m.salt)); try FileManager.default.createDirectory(at:note.deletingLastPathComponent(),withIntermediateDirectories:true); try CloudFile.seal(.object(["next":.data(try CloudFile.new().salt)]),m).write(to:note); ring.all.removeAll { $0.salt == m.salt }; try await seen(sky); await settle([a,b],2)
        let (one,two) = (await a.visit.cloud(),await b.visit.cloud()); try expect(one.keyChanged && one.older != nil && two.older != nil,"A says \(one.problem ?? "nothing"), B \(two.problem ?? "nothing")")
    }
    await test("T-807 with the waits of the app, two devices whose note never comes say that there are two keys once two minutes of looking are over: a visit begins for that by itself, and a lock in between does not begin the wait anew") {
        for locks in [false,true] {
            let sky = try Sky(), chain = Chain(), place = sky.url.appendingPathComponent(CloudName.keyNote(k0.salt)), clock = Ticks()
            func gear(_ before: Gear? = nil) async throws -> Gear { let g = try Gear(sky,chain,patience:10,before:before,clock:{ clock.next() }); try await g.open(); return g }
            let a = try await gear(), b = try await device(sky,Chain(),k0,"Birch"); _ = try await a.visit.connect(k0); _ = try await a.visit.save(demoCard("Alder"),adding:[]); await settle([a,b],3)
            try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true); try Data("damaged".utf8).write(to:place); try await seen(sky)
            try await a.visit.changeKey(try await a.box.newKey()); let from = clock.now; await a.sync(); var status = await a.visit.cloud(); try expect(status.older == nil && clock.now-from < 115,"locks \(locks): asked at once")
            var began = false
            for n in 0..<200 where !began {
                if locks, n%10 == 9 { await a.visit.finish(); try await a.open(); await a.sync(); began = await a.visit.cloud().older != nil } else { began = await a.visit.cloudHasNews() }
                try await Task.sleep(for:.milliseconds(1))
            }
            try expect(began,"locks \(locks): silent for good, after \(Int(clock.now-from)) s of looking"); if !locks { try expect(clock.now-from > 100,"locks \(locks): too early") }
            await a.sync(); status = await a.visit.cloud(); try expect(status.older != nil,"locks \(locks): A says \(status.problem ?? "nothing")"); await b.sync(); let other = await b.visit.cloud(); try expect(other.problem == CloudWords.split,"locks \(locks): B says \(other.problem ?? "nothing")")
        }
    }
    await test("T-808 a device beside files of a key that it never had goes on by itself when iCloud Keychain brings that key after all the files") {
        let sky = try Sky(), chain = Chain(), late = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,late,k0,"Birch"); await settle([a,b])
        try await a.visit.remove(device:try b.device.saved().device); let k1 = try await changed(a); await settle([b],2); let status = await b.visit.cloud(), before = await b.visit.cloudHasNews(); try expect(status.foreign && !before,"it does not wait, so this proves nothing: \(status)")
        share(late,k1); let news = await b.visit.cloudHasNews(); try expect(news,"the key came, and nothing happens"); await settle([b],2); let has = await b.visit.backupPassword(); try expect(has == k1.password,"B did not take it")
    }
    await test("T-809 a vault of an earlier version that still names a change from before the key it has is not asked for a key in between that iCloud Keychain does not have") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Cedar"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b,c])
        let zero = try b.device.json()[["own","secret"]]!, k1 = try await changed(a); await settle([b],2); let one = try b.device.json()[["own","secret"]]!, k2 = try await changed(a); _ = try await c.visit.connect(try await c.box.join(password:k2.password,k0.salt)); await settle([c],2)
        _ = try await changed(a); await settle([b],3); await b.box.leave(); chain.all.removeAll { $0.salt == k2.salt }
        var json = try b.device.json(); json[["own","earlierSecrets"]] = .list([zero,one]); json[["own","changedFrom"]] = .list([.data(k1.salt)]); json[["own","readOnly"]] = nil; try b.device.put(json); b = try await started(b,sky,chain)
        let b3 = try await b.box.newKey(); try await b.visit.changeKey(b3); await settle([b],3); let status = await b.visit.cloud(), has = await b.visit.backupPassword(); try expect(has == b3.password && !status.keyChanged,"asked for a key from before: \(status.keyChanged)")
    }
    await test("T-810 the newest key, typed and in iCloud Keychain, connects while its only file never comes, also when an old one was typed before it and its note is known since") {
        for connected in [false,true] {
            let sky = try Sky(), a = try await device(sky,Chain(),k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c]); let k1 = try await changed(a); var last = k1
            if connected { _ = try await c.visit.connect(try await c.box.join(password:k1.password,k0.salt)); await settle([c],2); last = try await changed(a) }
            sky.late = [try a.name]; try await seen(sky); let ring = Chain(); if connected { share(ring,k0) }; share(ring,last); let new = try Gear(sky,ring), own = connected ? k0.salt : nil
            for old in connected ? [k1,k0] : [k0] { let said = await typed(new,old.password,own); try expect(said != "connected","connected \(connected): an older one connects") }
            for n in 0..<2 { let said = await typed(new,last.password,own); try expect(said == "connected","connected \(connected), time \(n): \(said)") }
        }
    }
    await test("T-811 a change that lost to a key that no device here uses holds nothing up: once all files have this device's key the keys before only read, also after a later change") {
        let sky = try Sky(), other = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); var d = try await device(sky,chain,k0,"Cedar"); await settle([a,b,d])
        for (name,data) in try files(sky) { let to = other.url.appendingPathComponent(name); try FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:to) }
        let place = sky.url.appendingPathComponent(try d.name); try FileManager.default.removeItem(at:place); d = try await started(d,other,Chain()); _ = try await d.visit.change(.delete(await d.visit.items().first { $0.title == "Birch" }!)); await settle([d],2)
        // A changed the key first and is gone. B's change lost, and B goes on alone.
        _ = try await changed(a); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(try a.name)); try await seen(sky); _ = try await changed(b); await settle([b],2)
        try expect(try b.device.saved().own.counting.isEmpty,"K0 counts for good"); _ = try await changed(b); await settle([b],2); try expect(try b.device.saved().own.counting.isEmpty,"after a later change the keys before count for good")
        try files(other)[place.lastPathComponent]!.write(to:place); try await seen(sky); await settle([b],2); let list = await titles(b); try expect(list.contains("Birch"),"a file with K0 deleted Birch: \(list)")
    }
    await test("T-814 a key that comes while a visit reads the files of the devices leaves nothing behind that was read with the one before") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"); await settle([a,b]); let k1 = try await changed(a), name = try a.name; await b.sync(); var hits = 0
        // The person connects at each of the moments when a visit looks at A's file.
        for n in 1...40 {
            await b.visit.finish(); try await b.visit.disconnect(); _ = try await b.visit.connect(k0); let visit = b.visit!, count = Count()
            sky.reads = { each in if each == name, count.next() == n { Task { _ = try? await visit.connect(k1) }; usleep(30_000) } }
            await b.sync(); sky.reads = nil; if count.now < n { break }; hits += 1
            let status = await b.visit.cloud(), has = await b.visit.backupPassword(); try expect(has == k1.password && status.problem != CloudWords.stranger && status.problem != CloudWords.stillOld,"moment \(n): \(status.problem ?? "nothing")")
        }
        try expect(hits > 3,"only \(hits) moments, so this proves little")
    }
    await test("T-815 a daily backup that could not be sealed with the new key is tried again in the next round") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); await settle([a]); let k1 = try await a.box.newKey(); try await a.visit.changeKey(k1)
        sky.writesLeft = 1; await a.sync(); sky.writesLeft = nil                 // the note goes, and the backup does not
        let before = try files(sky).filter { CloudName.copy(in:$0.key) != nil && CloudFile.salt(of:$0.value) == k0.salt }; try expect(!before.isEmpty,"it was written, so this proves nothing"); await settle([a],3)
        let left = try files(sky).filter { CloudName.copy(in:$0.key) != nil && CloudFile.salt(of:$0.value) != k1.salt }; try expect(left.isEmpty,"\(left.count) backups still have the key before")
    }
    await test("T-817 a key further along the notes is not refused because the clock of the device that made it was slow") {
        defer { CloudFile.clock = { Date() } }
        let sky = try Sky(), a = try await device(sky,Chain(),k0,"Alder"), b = try await device(sky,Chain(),k0,"Birch"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,b,c]); let k1 = try await changed(a); _ = b
        _ = try await c.visit.connect(try await c.box.join(password:k1.password,k0.salt)); await settle([c],2); CloudFile.clock = { Date().addingTimeInterval(-400*86_400) }; let k2 = try await changed(a); try expect(CloudFile.isOlder(k2.salt,than:k0.salt),"its clock is not slow")
        sky.late = [try a.name]; try await seen(sky); let ring = Chain(); share(ring,k0,k2); let said = await typed(try Gear(sky,ring),k2.password,k0.salt); try expect(said == "connected","the newest key is refused: \(said)")
    }
    await test("T-827 a change of the key is not settled over a file that iCloud has a newer one of, also when the old one says that iCloud is off there: what that device edited since counts in full, and once it has the new key the change is settled") {
        let it = try await Back.make(k0), (sky,a,b,c) = (it.sky,it.a,it.b,it.c); sky.older = [it.name]; let k1 = try await changed(a); await settle([c,a],2)
        let has = await c.visit.backupPassword(), (ownA,ownC) = (try a.device.saved().own,try c.device.saved().own); try expect(has == k1.password,"C did not follow, so this proves nothing")
        try expect(ownC.readOnly.isEmpty && ownC.counting.map(\.salt) == [k0.salt],"C settled it over the old file: \(ownC.readOnly.count) keys only read"); try expect(ownA.readOnly.isEmpty && ownA.changedFrom == [k0.salt],"A settled it over the old file: \(ownA.readOnly.count) keys only read")
        try expect(sky.asked.contains(it.name),"nobody asks for the newer file"); try it.arrives(); sky.older = []; try await seen(sky)
        for (what,each) in [("C",c),("A",a)] { let begins = await each.visit.cloudHasNews(); try expect(begins,"\(what): no visit begins for the newer file") }; await settle([c,a],2)
        for (what,each) in [("C",c),("A",a)] { let (edited,trash) = (await it.edited(each),await each.visit.trash().things.map(\.title)); try expect(edited && trash.isEmpty,"\(what): B's edit has no say, in the Trash: \(trash)"); try expect(try !it.isSettled(each),"\(what) settled it before B has the new key") }
        share(it.ring,k1); await settle([b,c,a],3); try await together([a,b,c],k1,["Alder","Birch","Cedar"],"in the end")
        for (what,each) in [("A",a),("B",b),("C",c)] { let edited = await it.edited(each); try expect(edited,"\(what) lost B's edit"); try expect(try it.isSettled(each),"\(what): the key before counts for good") }
    }
    await test("T-828 a change of the key is settled beside a device that turned iCloud off also while iCloud says nothing of whether its file is the newest") {
        let it = try await Back.make(k0); it.sky.quiet = [it.name]; _ = try await changed(it.a); await settle([it.c,it.a],2)
        for (what,each) in [("A",it.a),("C",it.c)] { try expect(try it.isSettled(each),"\(what): the key before counts for good") }
    }
    await test("T-829 a newer device file that comes, or that iCloud names, after a visit read the one before and before it settles a change of the key, is waited for: nothing is settled in that visit, and the next one reads it in full") {
        for comes in [true,false] {
            let it = try await Back.make(k0), (sky,c) = (it.sky,it.c), when = comes ? "it comes" : "iCloud names it"; let k1 = try await changed(it.a), on = Switch(); sky.asked = []
            // The daily backups are looked at after the device files, and before the end of the visit.
            sky.reads = { name in if CloudName.copy(in:name) != nil, !on.on { on.on = true; if comes { try? it.arrives() } else { sky.older = [it.name] } } }
            await c.sync(); sky.reads = nil; let has = await c.visit.backupPassword(), early = await it.edited(c); try expect(on.on && has == k1.password && !early,"\(when): not in the middle of the visit, so this proves nothing")
            let own = try c.device.saved().own; try expect(own.readOnly.isEmpty && own.counting.map(\.salt) == [k0.salt],"\(when): C settled it over the file from before"); try expect(comes || sky.asked.contains(it.name),"nobody asks for the newer file")
            if !comes { try it.arrives(); sky.older = [] }; try await seen(sky); let begins = await c.visit.cloudHasNews(); try expect(begins,"\(when): no visit begins for it"); await c.sync()
            let (edited,trash) = (await it.edited(c),await c.visit.trash().things.map(\.title)); try expect(edited && trash.isEmpty,"\(when): B's edit has no say, in the Trash: \(trash)")
            share(it.ring,k1); await settle([it.b,c,it.a],3); for each in [it.a,it.b,c] { try expect(try it.isSettled(each),"\(when): the key before counts for good") }
        }
    }
    await test("T-830 Delete the iCloud Copy does not believe a device file that says iCloud is off there while iCloud has a newer one, or when a newer one came after the visit read it: that device counts, and nothing is erased; when iCloud says nothing of it, the word counts") {
        for when in ["iCloud names it","it comes in between","iCloud says nothing"] {
            let it = try await Back.make(k0), (sky,a) = (it.sky,it.a), came = Switch(), b = try it.b.device.saved().device; try await it.c.visit.disconnect(); await a.sync()
            func ready() async throws {
                came.on = false; if when == "iCloud names it" { sky.older = [it.name] }; if when == "iCloud says nothing" { sky.quiet = [it.name] }
                // The daily backups are looked at after the device files, and before the end of the visit.
                if when == "it comes in between" { try it.goesBack(); try await seen(sky); sky.reads = { name in if CloudName.copy(in:name) != nil, !came.on { came.on = true; try? it.arrives() } } }
            }
            try await ready(); let check = await a.visit.eraseCheck(); sky.reads = nil
            if when == "iCloud says nothing" { try expect(check.mayErase,"\(when): \(check)"); continue }
            try expect(!check.mayErase && check.devices.map(\.id) == [b] && check.problem == nil,"\(when): the old word counts: \(check)")
            try await ready(); do { _ = try await a.visit.eraseCloud(); throw Failed(message:"\(when): it erased") } catch let problem as Problem { try expect(problem.message == CloudWords.stillUsed,problem.message) }; sky.reads = nil
            let on = await a.visit.cloud().on, left = try deviceFiles(sky); try expect(on && left.count == 3,"\(when): something was erased, or iCloud is off: \(left.count) device files")
        }
    }
    await test("T-831 a change that lost does not leave a device that goes on with its key because an older copy of that device's file says that iCloud is off there") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,b,c])
        let mine = try await changed(b); await settle([c],2); try await c.visit.disconnect(); let name = try c.name, place = sky.url.appendingPathComponent(name), old = try Data(contentsOf:place); try expect(CloudFile.salt(of:old) == mine.salt,"C did not follow, so this proves nothing")
        _ = try await c.visit.connect(mine); await c.sync(); let newer = try Data(contentsOf:place); try old.write(to:place); sky.older = [name]
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt))); try await seen(sky); let won = try await changed(a); await settle([b],2)
        var has = await b.visit.backupPassword(); try expect(has == mine.password,"B left C behind with \(has == won.password ? "the key that won" : "another key")")
        try newer.write(to:place); sky.older = []; try await seen(sky); await settle([b,c],2); has = await b.visit.backupPassword(); let (one,two) = (await b.visit.cloud(),await a.visit.cloud())
        try expect(has == mine.password && (one.older != nil || two.older != nil),"nobody can join them: B says \(one.problem ?? "nothing"), A \(two.problem ?? "nothing")")
    }
    await test("T-832 a restored device does not write over its own file in iCloud while iCloud has a newer one, nor over one that came after the visit read the old one, and removes none of an earlier name: what only the newer one has comes back, beside what was made here meanwhile, and Delete the iCloud Copy waits for it") {
        for (when,forgets) in [("iCloud names it",false),("it comes in between",false),("iCloud names it",true)] {
            let it = try await Restored.make(k0,forgets:forgets), (sky,b) = (it.sky,it.b), what = "\(when)\(forgets ? ", under an earlier name" : "")", came = Switch()
            _ = try await b.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")]); sky.asked = []
            if when == "iCloud names it" { sky.older = [it.name] } else { sky.reads = { name in if CloudName.copy(in:name) != nil, !came.on { came.on = true; try? it.arrives() } } }
            await b.sync(); sky.reads = nil; let there = try? Data(contentsOf:it.place), status = await b.visit.cloud()
            try expect(there == (came.on ? it.newer : it.old),"\(what): the file was \(there == nil ? "removed" : "written over") unread")
            if when == "iCloud names it" { try expect(sky.asked.contains(it.name),"\(what): nobody asks for the newer one"); if !forgets { try expect(status.problem == CloudWords.waits && status.unsent,"\(what): the page says \(status.problem ?? "nothing")") }; let check = await b.visit.eraseCheck(); try expect(!check.mayErase && check.problem == CloudWords.ownAway,"\(what): Delete the iCloud Copy would erase it unread: \(check)") }
            try it.arrives(); sky.older = []; try await seen(sky); let begins = await b.visit.cloudHasNews(); try expect(begins,"\(what): no visit begins for it"); await settle([b,it.a],3)
            for each in [b,it.a] { let (list,problem) = (await titles(each),await each.visit.cloud().problem); try expect(list == ["Alder","Birch","Cedar","Dogwood"] && problem == nil,"\(what), in the end: \(list), \(problem ?? "nothing")") }
            try expect(!forgets || !FileManager.default.fileExists(atPath:it.place.path),"\(what): the file of the earlier name stays")
        }
    }
    await test("T-833 a device whose own file in iCloud is not the newest sends nothing and writes over nothing for hours, over locks and new starts, keeps its name, and says so, after two minutes with the way out; once that ends, with the same file or a newer one, it goes on by itself and nothing is lost; when iCloud says nothing of the file there is no wait") {
        for how in ["the same file","a newer file","iCloud says nothing"] {
            let clock = Ticks(), it = try await Restored.make(k0,clock:{ clock.next() }), (sky,a) = (it.sky,it.a); var b = it.b; if how == "iCloud says nothing" { sky.quiet = [it.name] } else { sky.older = [it.name] }
            _ = try await b.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")]); let first = try b.device.saved().device; await b.sync(); func isOld() throws -> Bool { try Data(contentsOf:it.place) == it.old }
            if how == "iCloud says nothing" { try expect(try !isOld() && b.device.saved().device == first,"\(how): it waits, or has another name"); continue }
            var status = await b.visit.cloud(); try expect(status.problem == CloudWords.waits && status.unsent,"\(how): at first the page says \(status.problem ?? "nothing")")
            for n in 1...400 {
                if n%50 == 0 { await b.visit.finish(); if n%100 == 0 { await b.box.leave(); b = try Gear(sky,Chain(),patience:10,before:b,clock:{ clock.next() }) }; b.device.now += 3600; try await b.open(); await b.sync() } else if await b.visit.cloudHasNews() { await b.sync() }
                if n == 45 || n == 95 { status = await b.visit.cloud(); try expect(status.problem == CloudWords.waitsLong && status.unsent,"\(how), look \(n): the page says \(status.problem ?? "nothing")") }
            }
            let own = try b.device.saved(); try expect(try isOld(),"\(how): written over unread"); try expect(own.device == first && own.own.earlier.isEmpty && own.list.count == 3,"\(how): another name, or a change is gone: \(own.list.map(\.title))")
            if how == "a newer file" { try it.arrives() }; sky.older = []; try await seen(sky); let begins = await b.visit.cloudHasNews(); try expect(begins,"\(how): no visit begins"); await settle([b,a],3); let all = ["Alder","Birch","Cedar"]+(how == "a newer file" ? ["Dogwood"] : [])
            for each in [b,a] { let (list,now) = (await titles(each),await each.visit.cloud()); try expect(list == all && now.problem == nil && !now.unsent,"\(how), in the end: \(list), \(now.problem ?? "nothing")") }
            if how == "the same file" { try expect(try b.device.saved().device == first,"\(how): another name for nothing") }
        }
    }
    await test("T-837 turning iCloud off and on again is the way out for a device whose own file does not come, or not the newest: Turn Off touches that file no more than before, the device sends under a new name, once, and is one device in the list of the others; when the file comes late, what only it has comes in, and then it goes; the page advises it only beside an older file, which proves a typed key") {
        for missing in [false,true] {
            let clock = Ticks(), it = try await Restored.make(k0,clock:{ clock.next() }), (sky,a) = (it.sky,it.a), what = missing ? "not here" : "older"; var b = it.b; if missing { sky.late = [it.name] } else { sky.older = [it.name] }
            _ = try await b.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")]); let first = try b.device.saved().device; await b.sync(); var status = await b.visit.cloud(); try expect(status.problem == CloudWords.waits,"\(what): at first the page says \(status.problem ?? "nothing")")
            for _ in 0..<60 { if await b.visit.cloudHasNews() { await b.sync() } }; status = await b.visit.cloud(); try expect(status.problem == (missing ? CloudWords.waits : CloudWords.waitsLong) && CloudWords.waitsLong.hasSuffix("or turn iCloud off here and on again."),"\(what): the page says \(status.problem ?? "nothing")")
            func isOld() throws -> Bool { try Data(contentsOf:it.place) == it.old }
            try await b.visit.disconnect(); try expect(try isOld(),"\(what): Turn Off wrote over it"); _ = try await b.visit.connect(k0); let second = try b.device.saved().device; try expect(second != first,"\(what): it has the same name and waits on")
            await settle([b,a],3); status = await b.visit.cloud(); var (list,rows) = (await titles(a),await a.visit.devices()); try expect(list == ["Alder","Birch","Cedar"] && status.problem == nil && !status.unsent && rows.count == 2,"\(what): A has \(list) and \(rows.count) devices, B says \(status.problem ?? "nothing")")
            await b.visit.finish(); await b.box.leave(); b = try Gear(sky,Chain(),patience:10,before:b,clock:{ clock.next() }); try await b.open(); try await jot(b,"Cedar","more"); for _ in 0..<60 { if await b.visit.cloudHasNews() { await b.sync() } }; await settle([b,a],2)
            var own = try b.device.saved(); let there = await a.visit.items().first { $0.title == "Cedar" }?.fields[.notes]; try expect(try isOld() && own.device == second && own.own.earlier == [first] && there == "more","\(what): the old file was touched, another name, or the next change was not sent")
            try it.arrives(); (sky.late,sky.older) = ([],[]); try await seen(sky); let begins = await b.visit.cloudHasNews(); try expect(begins,"\(what): no visit begins for it"); await settle([b,a],3); own = try b.device.saved(); rows = await a.visit.devices()
            for each in [b,a] { let items = await each.visit.items(); list = items.map(\.title).sorted(); try expect(list == ["Alder","Birch","Cedar","Dogwood"] && items.allSatisfy { $0.question == nil } && items.first { $0.title == "Birch" }?.fields[.notes] == "before the restore","\(what), once it came: \(list)") }
            try expect(own.device == second && rows.count == 2 && !FileManager.default.fileExists(atPath:it.place.path) && b.ids.count == 4,"\(what), once it came: another name, \(rows.count) devices, \(b.ids.count) pictures, or the old file stays")
        }
    }
    await test("T-840 iCloud may say for a moment around every save that a device's own file is not the newest: many times over the device keeps its name, every change is sent, nothing asks, and turning iCloud off and on in between takes no new name once the file is the newest") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), b = try await device(sky,chain,k0,"Birch"); await settle([a,b]); let name = try b.name, first = try b.device.saved().device
        for n in 1...20 {
            if n%2 == 0 { sky.older = [name] }; try await jot(b,"Birch","words \(n)"); await b.sync(); if n%2 == 1 { sky.older = [name] }
            await b.sync(); if n%3 == 0 { try await jot(a,"Alder","words \(n)"); await a.sync() }; await b.sync(); sky.older = []; if n%7 == 0 { try await b.visit.disconnect(); _ = try await b.visit.connect(k0) }
            await settle([b,a],2); let (items,own,rows) = (await a.visit.items(),try b.device.saved(),await a.visit.devices()), status = await b.visit.cloud()
            try expect(own.device == first && own.own.earlier.isEmpty && rows.count == 2,"save \(n): another name"); try expect(items.first { $0.title == "Birch" }?.fields[.notes] == "words \(n)" && items.allSatisfy { $0.question == nil } && status.problem == nil && !status.unsent,"save \(n): not sent, or it asks: \(status.problem ?? "nothing")")
        }
    }
    await test("T-841 while nothing is to be sent, a device whose own file is not the newest says nothing and begins no visit again and again; the next change waits") {
        let clock = Ticks(), it = try await Restored.make(k0,clock:{ clock.next() }), (sky,b) = (it.sky,it.b); sky.older = [it.name]; await b.sync(); let from = clock.now; var visits = 0
        for _ in 0..<80 { if await b.visit.cloudHasNews() { visits += 1; await b.sync() } }; await b.sync()
        var status = await b.visit.cloud(); try expect(clock.now-from > 200 && status.problem == nil && !status.unsent && visits < 3,"it says \(status.problem ?? "nothing"), unsent \(status.unsent), \(visits) visits")
        _ = try await b.visit.save(demoCard("Cedar"),adding:[]); await b.sync(); status = await b.visit.cloud(); let there = try Data(contentsOf:it.place); try expect(status.problem == CloudWords.waits && status.unsent && there == it.old,"after a change it says \(status.problem ?? "nothing")")
    }
    await test("T-843 a daily backup of this device is not written over or removed while iCloud names a newer one: not when the day's backup is made, not when the key changes, and not when it moves with an earlier name; once it is the newest all of it goes on") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"); var b = try await device(sky,chain,k0,"Birch"); await settle([a,b]); let mine = try b.device.saved().device, copy = CloudName.copy(mine,CloudName.day(b.device.now)), place = sky.url.appendingPathComponent(copy), old = try Data(contentsOf:place); func isOld() -> Bool { (try? Data(contentsOf:place)) == old }
        sky.older = [copy]; _ = try await b.visit.save(demoCard("Cedar"),adding:[]); await b.sync(); try expect(isOld(),"the day's backup was written over unread")
        let k1 = try await changed(b); await b.sync(); try expect(isOld(),"sealed again unread"); let there = try Data(contentsOf:sky.url.appendingPathComponent(try b.name)); try expect(CloudFile.salt(of:there) == k1.salt,"its file waits for a daily backup")
        // The Keychain knows more than the vault, so the device takes a new name, and its file goes. The new name has a backup of the day.
        await b.box.leave(); b.device.note = KeychainNote(device:mine,count:try b.device.saved().count+50); b = try Gear(sky,chain,before:b); try await b.open(); _ = try await b.visit.save(demoCard("Dogwood"),adding:[]); await settle([b,a],3)
        let next = try b.device.saved().device; try expect(next != mine && !FileManager.default.fileExists(atPath:sky.url.appendingPathComponent(CloudName.device(mine)).path),"no new name, so this proves nothing"); try expect(isOld(),"removed with the earlier name, unread")
        sky.older = []; try await seen(sky); await settle([b,a],3); let salt = CloudFile.salt(of:try Data(contentsOf:place)), (list,status) = (await titles(a),await b.visit.cloud()); try expect(salt == k1.salt && list == ["Alder","Birch","Cedar","Dogwood"] && status.problem == nil,"in the end: \(list), \(status.problem ?? "nothing"), or not sealed again"); try expect(try b.device.saved().own.counting.isEmpty,"the key before counts for good")
    }
    await test("T-838 Delete the iCloud Copy refuses, however long it takes, while a file of this device, under the name it has or an earlier one, is named by iCloud and not here, or here and not the newest; it asks for the file, and works once that was read") {
        for forgets in [false,true] { for missing in [true,false] {
            let clock = Ticks(), it = try await Restored.make(k0,forgets:forgets,clock:{ clock.next() }), (sky,b) = (it.sky,it.b), what = "\(missing ? "not here" : "older")\(forgets ? ", an earlier name" : "")"
            try await it.a.visit.disconnect(); if missing { sky.late = [it.name] } else { sky.older = [it.name] }; sky.asked = []
            let from = clock.now; for n in 0..<60 { let check = await b.visit.eraseCheck(); try expect(!check.mayErase && (check.problem == CloudWords.ownAway || n == 0 && check.problem != nil),"\(what), look \(n): \(check)") }; try expect(clock.now-from > 130 && sky.asked.contains(it.name),"\(what): too short, or nobody asks for it")
            do { _ = try await b.visit.eraseCloud(); throw Failed(message:"\(what): it erased") } catch let problem as Problem { try expect(problem.message == CloudWords.ownAway,problem.message) }
            let on = await b.visit.cloud().on; try expect(on && FileManager.default.fileExists(atPath:it.place.path),"\(what): something was erased, or iCloud is off")
            try it.arrives(); (sky.late,sky.older) = ([],[]); try await seen(sky); await settle([b],2); let list = await titles(b), check = await b.visit.eraseCheck(); try expect(list == ["Alder","Birch","Dogwood"] && check.mayErase,"\(what), once it came: \(list), \(check)")
            _ = try await b.visit.eraseCloud(); let left = try deviceFiles(sky), kept = await titles(b); try expect(left.isEmpty && kept == list,"\(what): \(left.count) files left, \(kept)")
        } }
    }
    await test("T-834 a device whose change of the key ended after its note, before its own file had the new key, goes on by itself after a Start Over elsewhere that ended before its key was kept: it writes its file with its key and does not wait for good") {
        for early in [true,false] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,Chain(),k0,"Cedar"); await settle([a,c]); let k1 = try await a.box.newKey(), place = sky.url.appendingPathComponent(try a.name)
            var b = a
            if early { try await a.visit.changeKey(k1); sky.writesLeft = 1; await a.sync(); sky.writesLeft = nil } else {
                // Its file may not be written yet: it has a copy from Get My Items, and waits for the file of C.
                var json = try a.device.json(); json[["items",0,"text",0,"copies"]] = .list([Mark(count:1,device:UUID()).json]); await a.box.leave(); try a.device.put(json); b = try Gear(sky,chain,patience:10,before:a); try await b.open()
                sky.late = [try c.name]; try await b.visit.changeKey(k1); await b.sync()
            }
            try expect(FileManager.default.fileExists(atPath:sky.url.appendingPathComponent(CloudName.keyNote(k0.salt)).path) && CloudFile.salt(of:try Data(contentsOf:place)) == k0.salt,"early \(early): it did not end in between, so this proves nothing")
            await b.box.leave(); try await aside(sky); sky.late = []; try await seen(sky); let again = try Gear(sky,chain,before:b); try await again.open(); await settle([again],4)
            let status = await again.visit.cloud(), salt = (try? Data(contentsOf:sky.url.appendingPathComponent(try again.name))).flatMap(CloudFile.salt)
            try expect(status.problem == nil && status.on && salt == k1.salt,"early \(early): it says \(status.problem ?? "nothing"), and its file has \(salt == nil ? "no key" : "another key")")
        }
    }
    await test("T-835 two devices on two keys, where the older key was changed to one that the device with the newer key knows and the other does not: nobody is sent to a device that offers nothing, and typing the newer key joins them; nobody is asked for the key of a device that turned iCloud off") {
        for (had,off) in [(true,false),(false,false),(true,true)] {
            let sky = try Sky(), m = try CloudFile.new(); try await Task.sleep(for:.milliseconds(5)); let k1 = try CloudFile.new(), next = try CloudFile.new(), ring = Chain(), a = try await device(sky,Chain(),m,"Alder"), b = try await device(sky,ring,had ? m : k1,"Birch"); await settle([a,b])
            _ = try await a.visit.connect(k1); await a.sync(); _ = try await a.visit.connect(m); if had { _ = try await b.visit.connect(k1) }; await settle([a,b],2)
            let note = sky.url.appendingPathComponent(CloudName.keyNote(m.salt)); try FileManager.default.createDirectory(at:note.deletingLastPathComponent(),withIntermediateDirectories:true); try CloudFile.seal(.object(["next":.data(next.salt)]),m).write(to:note)
            ring.all.removeAll { $0.salt == m.salt }; if had { share(ring,next) }; try await seen(sky); await settle([a,b],2)
            let (one,two) = (await a.visit.cloud(),await b.visit.cloud()), say = "had \(had): A says \(one.problem ?? "nothing") and \(one.older == nil ? "offers nothing" : "offers to connect"), B \(two.problem ?? "nothing") and \(two.older == nil ? "offers nothing" : "offers to connect")"
            if had { let c = try await device(sky,ring,k1,"Cedar"); await settle([a,b,c],2); try await c.visit.disconnect(); try await b.visit.disconnect(); await a.sync(); let alone = await a.visit.cloud(); try expect(alone.problem == nil && alone.older == nil && !alone.keyChanged,"asked for a key that nobody uses: \(alone.problem ?? "nothing")"); continue }
            func sends(_ status: CloudStatus) -> Bool { [CloudWords.split,CloudWords.stillOld].contains(status.problem) }
            try expect(one.older != nil || two.older != nil,say); try expect((!sends(one) || two.older != nil) && (!sends(two) || one.older != nil),"sent to a device that offers nothing, "+say)
            _ = try await a.visit.connect(try await a.box.join(password:k1.password,m.salt)); await settle([a,b],4); try await together([a,b],k1,["Alder","Birch"],"had \(had), after it was typed")
        }
    }
    await test("T-836 a device file that iCloud names for the first time during a visit, sealed with the key before, holds up the settling of a change of the key: nothing is settled in that visit, the next one reads the file in full, and in the end it is settled") {
        for comes in [true,false] {
            let sky = try Sky(), chain = Chain(), ring = Chain(), when = comes ? "it comes" : "iCloud names it", a = try await device(sky,chain,k0,"Alder"), c = try await device(sky,chain,k0,"Cedar"); await settle([a,c])
            // A and C have never heard of D, which edited Alder.
            let d = try await device(sky,ring,k0,"Dogwood"); var alder = await d.visit.items().first { $0.title == "Alder" }!; alder.fields[.notes] = "words of D"; _ = try await d.visit.save(alder,adding:[]); await d.sync()
            let place = sky.url.appendingPathComponent(try d.name), file = try Data(contentsOf:place), name = try d.name; try FileManager.default.removeItem(at:place); try await seen(sky)
            let k1 = try await changed(a), on = Switch(); func isSettled(_ gear: Gear) throws -> Bool { let own = try gear.device.saved().own; return own.counting.isEmpty && own.changedFrom.isEmpty }
            sky.reads = { each in if CloudName.copy(in:each) != nil, !on.on { on.on = true; if !comes { sky.late = [name] }; try? file.write(to:place) } }
            await c.sync(); sky.reads = nil; let has = await c.visit.backupPassword(), early = await titles(c); try expect(on.on && has == k1.password && !early.contains("Dogwood"),"\(when): not in the middle of the visit, so this proves nothing")
            let own = try c.device.saved().own; try expect(own.readOnly.isEmpty && own.counting.map(\.salt) == [k0.salt],"\(when): C settled it beside a file that it never looked at")
            sky.late = []; try await seen(sky); let begins = await c.visit.cloudHasNews(); try expect(begins,"\(when): no visit begins for it"); await settle([c,a],2)
            for each in [c,a] { let (words,trash) = (await each.visit.items().first { $0.title == "Alder" }?.fields[.notes],await each.visit.trash().things.map(\.title)); try expect(words == "words of D" && trash.isEmpty,"\(when): D's edit has no say, in the Trash: \(trash)") }
            share(ring,k1); await settle([d,a,c],3); try await together([a,c,d],k1,["Alder","Cedar","Dogwood"],"\(when), in the end")
            for each in [a,c,d] { try expect(try isSettled(each),"\(when): the key before counts for good") }
        }
    }
    await test("T-845 a daily backup of an earlier name does not move onto one of the same day that is not here, or not the newest: both stay, also after the file of the earlier name went, and nothing waits for them") {
        for missing in [false,true] {
            let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), what = missing ? "not here" : "older"; var b = try await device(sky,chain,k0,"Birch"); await settle([a,b]); let mine = try b.device.saved().device, day = CloudName.day(b.device.now), from = sky.url.appendingPathComponent(CloudName.copy(mine,day)), old = try Data(contentsOf:from)
            // The Keychain knows more than the vault, so the device takes a new name. Its earlier file stays until the new name has a backup too.
            sky.older = [CloudName.device(mine)]; await b.box.leave(); b.device.note = KeychainNote(device:mine,count:try b.device.saved().count+50); b = try Gear(sky,chain,before:b); try await b.open(); _ = try await b.visit.save(demoCard("Cedar"),adding:[]); await settle([b,a],2)
            let copy = CloudName.copy(try b.device.saved().device,day), to = sky.url.appendingPathComponent(copy), there = try Data(contentsOf:to); try expect(there != old && FileManager.default.fileExists(atPath:from.path),"\(what): no second backup of the day, so this proves nothing")
            if missing { try FileManager.default.removeItem(at:to); (sky.older,sky.ghosts) = ([],[copy]) } else { sky.older = [copy] }; try await seen(sky); await settle([b,a],2)
            try expect(try !deviceFiles(sky).contains(CloudName.device(mine)),"\(what): the file of the earlier name stays"); try expect((try? Data(contentsOf:from)) == old,"\(what): the backup of the earlier name was moved or removed"); try expect(missing ? !FileManager.default.fileExists(atPath:to.path) : (try Data(contentsOf:to)) == there,"\(what): something lies in its place")
            if missing { try there.write(to:to); sky.ghosts = [] }; sky.older = []; try await seen(sky); _ = try await b.visit.save(demoCard("Dogwood"),adding:[]); await settle([b,a],2); let (list,status,copies) = (await titles(a),await b.visit.cloud(),await b.visit.copies()); try expect(list == ["Alder","Birch","Cedar","Dogwood"] && status.problem == nil && !status.unsent && copies.count == 2,"\(what), in the end: \(list), \(status.problem ?? "nothing"), \(copies.count) backups")
        }
    }
    await test("T-846 the oldest daily backup beyond 30 is not removed while iCloud names a newer one of it, and goes on a later day") {
        let sky = try Sky(), b = try await device(sky,Chain(),k0,"Birch"), mine = try b.device.saved().device, first = CloudName.copy(mine,CloudName.day(b.device.now)); func has() -> Bool { FileManager.default.fileExists(atPath:sky.url.appendingPathComponent(first).path) }
        func day(_ n: Int) async throws { b.device.now += 86_400; try await jot(b,"Birch","day \(n)"); await b.sync() }
        for n in 1...29 { try await day(n) }; var count = await b.visit.copies().count; try expect(count == 30 && has(),"\(count) backups after 30 days")
        sky.older = [first]; try await day(30); try expect(has(),"removed while iCloud names a newer one"); sky.older = []; try await day(31); count = await b.visit.copies().count; try expect(!has() && count == 30,"it stays for good: \(count) backups")
    }
    await test("T-740 a picture that lies in two folders of a Start Over comes from the one that iCloud brings") {
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder"), picture = try files(sky).keys.first { CloudName.photo(in:$0) != nil }!, id = CloudName.photo(in:picture)!, data = try files(sky)[picture]!; _ = a
        sky.late = [picture]; let b = try await device(sky,chain,k0,"Birch"); await settle([b]); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(picture))
        var names: [String] = []
        for folder in [CloudName.notBackPrefix+"2026-12-21 10.00.00",CloudName.asidePrefix+"2026-12-22 10.00.00"] {
            let url = sky.url.appendingPathComponent(folder+"/"+picture); try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try data.write(to:url); names.append(folder+"/"+picture)
        }
        for late in names { b.device.folder.erase(id); try? FileManager.default.removeItem(at:sky.url.appendingPathComponent(picture)); sky.late = [late]; try await seen(sky); await settle([b]); try expect(b.ids.contains(id),"it waits for \(late.prefix(12))") }
    }
    await test("T-712 the waits: a first Turn On is offered after 10 seconds and an ordinary Connect at once, as before; a minute after a Start Over or while nothing proves the key; two minutes for a set-aside file that never comes") {
        func first(_ all: [(finding: CloudFinding,at: TimeInterval)],_ wanted: CloudFinding) -> TimeInterval { all.first { $0.finding == wanted }?.at ?? .infinity }
        let new = await answers(try Sky(),Chain(),until:60); try expect(first(new,.nothing) <= 18 && new.map(\.finding) == [.looking,.nothing],"a first Turn On: \(new)")
        let sky = try Sky(), chain = Chain(), a = try await device(sky,chain,k0,"Alder")
        // The clock runs three seconds with each look, so this is one of the first looks.
        let ordinary = await answers(sky,chain,until:60); try expect(first(ordinary,.ready(1)) <= 9 && ordinary.allSatisfy { [.looking,.ready(1)].contains($0.finding) },"an ordinary Connect: \(ordinary)")
        _ = try await changed(a); try await seen(sky)
        let after = await answers(sky,chain,until:60); try expect(first(after,.ready(1)) <= 9,"a Connect after a change of the key: \(after)")
        let asks = await answers(sky,Chain(),until:60); try expect(first(asks,.needsPassword(1)) <= 9,"without the key: \(asks)")
        let one = Chain(); share(one,k0); let early = await answers(try Sky(),one,until:60); try expect((10...21).contains(first(early,.ready(0))),"a key and no file yet: \(early)")
        let folder = try await aside(sky)
        let over = await answers(sky,chain,until:120); try expect((60...72).contains(first(over,.nothing)),"after a Start Over: \(over)")
        sky.late = [folder+"/"+(try a.name)]; try await seen(sky)
        let never = await answers(sky,chain,until:180), at = never.first { "\($0.finding)".hasPrefix("missing") }?.at ?? .infinity
        try expect((120...135).contains(at),"a set-aside file that never comes: \(never)")
    }
} }
