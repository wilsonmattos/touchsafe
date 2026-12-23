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
        let (sky,a,_,_) = try await left(); sky.late = [try a.name]; try await seen(sky)
        let clock = Ticks(), box = CloudBox(sight:sky.sight(),keys:Chain().keys,faces:Faces().guarded,clock:{ clock.next() },pace:0.001), page = Task { for await _ in box.search(nil) {} }
        var early = "nothing"; do { _ = try await box.join(password:k0.password,nil) } catch { early = error is OldKey ? "offered" : error.localizedDescription }
        try expect(clock.now < 110 && early.hasPrefix("iCloud has not brought 1 of the files"),"early: \(early)"); page.cancel()
        let x = try await apart(sky); guard let offer = await offered(x,k0.password) else { throw Failed(message:"never offered") }
        try expect(offer.others == 0 && offer.text(Date()).contains("iCloud has not brought the file of 1 other device"),offer.text(Date()))
        let said = try await x.visit.oldItems(offer,without:true,while:StepPass()); try expect(said.words.contains("The file of 1 device in iCloud could not be read"),said.words)
        // The file came meanwhile: nothing is missing, and the result says nothing of it.
        sky.late = []; try await seen(sky); let y = try await apart(sky), all = try await y.visit.oldItems(offer,without:true,while:StepPass()); try expect(!all.words.contains("could not be read"),all.words)
        // One that is here and is damaged cannot be read either.
        try Data("TouchSafe/backup/1\ndamaged".utf8).write(to:sky.url.appendingPathComponent(CloudName.device(UUID()))); try await seen(sky)
        let odd = try await y.visit.oldItems(offer,without:true,while:StepPass()); try expect(odd.words.contains("could not be read"),odd.words)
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
        try expect(offer.others == 1 && offer.text(Date()).contains("The file of 1 device in iCloud could not be read") && offer.text(Date()).contains("Start Over sets it aside unread"),"\(offer.others) others: \(offer.text(Date()))")
        var said = try await x.visit.oldItems(offer,without:false,while:StepPass()); try expect(said.items.count == 2 && said.words.contains("The file of 1 device in iCloud could not be read") && said.words.contains("Start Over sets it aside unread"),said.words)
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
