import CoreGraphics
import CryptoKit
import Foundation

// iCloud as a folder in the scratch home, with every way in which the real one is late or wrong. The rules are proven in
// CombineTests and in the random runs. Here it is about carrying the files, with the code of the app.
final class Sky: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    var account: Data? = Data("home".utf8)
    var complete = true
    var late: Set<String> = []          // listed, and not here yet
    var ghosts: Set<String> = []        // listed, and erased already: an old list
    var asked: Set<String> = []
    var full = false                    // the storage is full: nothing leaves
    var writesLeft: Int?                // the app ends before the write after these. nil: it never does
    var older: Set<String> = []         // here, and iCloud has a newer one, see T-482
    var unsent: Set<String> = []        // here, and not in iCloud yet, see T-482
    var quiet: Set<String> = []         // here, and iCloud says nothing of whether it is the newest, see T-484
    var mute: Set<String> = []          // here, and iCloud says nothing of whether it has left, see T-484
    var moves: ((_ from: String,_ to: String) -> Bool)?         // false: this move fails, see T-653. nil: none does
    var looks: (() -> Void)?            // what happens while a device looks which account it is, see T-659
    var reads: ((String) -> Void)?      // what happens while a device looks whether this file is here, see T-802
    init() throws { url = try scratchFolder() }
    func names() -> Set<String> { Set((try? FileManager.default.subpathsOfDirectory(atPath:url.path))?.filter { ($0.contains("-") || $0.hasPrefix("Keys/")) && !$0.hasPrefix(".") } ?? []) }
    func photos() -> Set<UUID> { Set(names().compactMap(CloudName.photo(in:))) }
    func name(_ file: URL) -> String { String(file.path.dropFirst(url.path.count+1)) }
    // Until the list that the devices get has been made again since now
    func listed() async throws { let before = lock.withLock { reports }; while lock.withLock({ reports }) < before+4 { try await Task.sleep(for:.milliseconds(2)) } }
    private var reports = 0
    func sight() -> CloudSight {
        var made = CloudSight(account:{ self.who() },folder:{ self.account == nil ? nil : self.url },watch:{ queue,report in
            let timer = DispatchSource.makeTimerSource(queue:queue)
            timer.schedule(deadline:.now(),repeating:.milliseconds(5)); timer.setEventHandler { report(self.names().union(self.ghosts),self.complete); self.lock.withLock { self.reports += 1 } }; timer.resume()
            return { timer.cancel() }
        },copy:{ file in
            self.reads?(self.name(file))
            guard FileManager.default.fileExists(atPath:file.path) else { return .missing }
            return self.lock.withLock { self.late.contains(self.name(file)) ? .missing : self.older.contains(self.name(file)) ? .older : self.quiet.contains(self.name(file)) ? .unknown : .newest }
        },
        fetch:{ file in _ = self.lock.withLock { self.asked.insert(self.name(file)) } },
        stuck:{ _ in self.full ? CloudWords.full : nil },left:{ file in self.lock.withLock { self.mute.contains(self.name(file)) ? nil : !self.full && !self.unsent.contains(self.name(file)) } },writes:{ _ in self.lock.withLock {
            guard let left = self.writesLeft else { return true }
            self.writesLeft = max(0,left-1); return left > 0
        } })
        let real = made.move
        made.move = { from,to in
            if let moves = self.moves, !moves(self.name(from),self.name(to)) { throw CocoaError(.fileWriteNoPermission) }
            try real(from,to)
        }
        return made
    }
    private func who() -> Data? { looks?(); return account }
}
final class Switch: @unchecked Sendable { var on = false }
final class Questions: @unchecked Sendable {        // what Face ID was asked, and what it says no to
    var asked: [String] = [], refused: Set<Ask> = []
    var around: (@Sendable () async -> Void)?               // what the sheet of the question does to the app, see sheet(_:_:late:)
}
final class Chain: @unchecked Sendable {       // iCloud Keychain, the same for all devices
    var all: [CloudKeys.Shared] = []
    var sharing: (() -> Void)?              // what happens on the device while a key is put in, see T-475
    var refuses = false                     // nothing can be removed, see T-479
    var shared: CloudKeys.Shared? { all.first }
    var keys: CloudKeys { CloudKeys(load:{ self.all.sorted { CloudFile.isOlder($0.salt,than:$1.salt) } },share:{ secret in
        self.sharing?()
        if !self.all.contains(where:{ $0.password == secret.password }) { self.all.append(.init(password:secret.password,salt:secret.salt)) }
        return true
    },forget:{
        if self.refuses { return (0,max(1,self.all.count)) }
        let removed = self.all.count; self.all = []; return (removed,0)
    }) }
}
final class Faces: @unchecked Sendable {
    var now = Data("one".utf8), record: FaceRecord?, clock: TimeInterval = 1000
    var looks: (() -> Void)?        // what happens while the faces are looked at, see T-657
    var unreadable = false          // the Keychain gives no answer about the record, see T-476
    var hidden = false              // Face ID is locked out, so the faces cannot be read either
    var guarded: FaceGuard {
        FaceGuard(FaceStore(enrolled:{ if self.hidden { throw LockProblem.lockedOut }; return self.now },load:{
            self.looks?()
            if self.unreadable { throw NSError(domain:NSOSStatusErrorDomain,code:-26275) }
            return self.record
        },save:{ self.record = $0; return true },clock:{ self.clock }))
    }
}
// One device with a real vault folder
final class Gear: @unchecked Sendable {
    let device: DemoDevice, box: CloudBox, faces: Faces
    let service: DeviceVaultService
    let pins = DemoPinStore()               // the Access PIN, with a chip in memory
    let refuses = Switch()                  // Face ID says no to a Start Over or a change of the Recovery Key
    let questions = Questions()
    var visit: (any VaultSession)!
    // `before`: the same device after a new start of the app, which remembers nothing of iCloud.
    init(_ sky: Sky,_ chain: Chain = Chain(),patience: TimeInterval = 0,before: Gear? = nil,clock: (@Sendable () -> TimeInterval)? = nil) throws {
        device = try before?.device ?? DemoDevice(); faces = before?.faces ?? Faces()
        let sight = sky.sight(), guarded = faces.guarded
        box = clock.map { CloudBox(sight:sight,keys:chain.keys,faces:guarded,clock:$0,pace:0.01,patience:patience) } ?? CloudBox(sight:sight,keys:chain.keys,faces:guarded,pace:0.01,patience:patience)
        let (device,refuses,questions) = (device,refuses,questions)
        service = DeviceVaultService(folder:device.folder,check:DeviceCheck(name:{ "Face ID" },person:{ reason in
            questions.asked.append(reason); await questions.around?()
            if questions.refused.map(\.text).contains(reason) { throw LockProblem.failed }
            if refuses.on, [Ask.startOver,Ask.changeKey,Ask.eraseCloud].map(\.text).contains(reason) { throw LockProblem.failed }; return { file in
            guard FileManager.default.fileExists(atPath:file.path) else { return (nil,DemoDevice.blank,device.key) }
            let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),device.key)
        } },passcode:{ _ in }),clock:{ device.now },note:NoteKeeper(read:{ device.note },write:{ device.note = $0 },remove:{ device.note = nil }),cloud:box,pins:PinGuard(chip:DemoChip().chip,store:pins.store))
    }
    @discardableResult func open() async throws -> [Item] { visit = try await service.open("test"); return await visit.items() }
    @discardableResult func sync() async -> [Item] { await visit.sync() }
    var ids: Set<UUID> { device.folder.photoIDs() }
    var name: String { get throws { CloudName.device(try device.saved().device) } }
}
// One password for the whole run: making a key takes a moment, on purpose.
private let secret = try! CloudFile.new()
private func pair(_ count: Int = 2) async throws -> (Sky,[Gear]) {
    let sky = try Sky(), chain = Chain(), all = try (0..<count).map { _ in try Gear(sky,chain) }
    for each in all { try await each.open(); _ = try await each.visit.connect(secret); await each.sync() }
    return (sky,all)
}
private func settle(_ all: [Gear],_ rounds: Int = 3) async { for _ in 0..<rounds { for each in all { await each.sync() } } }

// Holds back the second part of one look, so that something can be saved in the middle of it.
private actor LateGate {
    private var closed = false, waiting: CheckedContinuation<Void,Never>?
    var isWaiting: Bool { waiting != nil }
    func close() { closed = true }
    func pass() async { if closed { closed = false; await withCheckedContinuation { waiting = $0 } } }
    func open() { waiting?.resume(); waiting = nil }
}
private struct LateVault: VaultService {
    let inner = DemoVault(), gate: LateGate
    init(_ gate: LateGate) { self.gate = gate }
    var exists: Bool { inner.exists }
    var unlockName: String { inner.unlockName }
    func open(_ reason: String) async throws -> any VaultSession { LateSession(inner:try await inner.open(reason),gate:gate) }
    func clearLockout() async throws {}
    func setAside() async throws {}
}
private struct LateSession: VaultSession {
    let inner: any VaultSession, gate: LateGate
    func items() async -> [Item] { await inner.items() }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] { try await inner.save(item,adding:adding) }
    func photo(_ id: UUID) async throws -> Data { try await inner.photo(id) }
    func trash() async -> Trash { let now = await inner.trash(); await gate.pass(); return now }
    func change(_ change: TrashChange) async throws -> [Item] { try await inner.change(change) }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] { try await inner.choose(question,answer) }
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport { try await inner.export(to:file,password:password,progress) }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported { try await inner.importing(file,progress) }
}

// The iCloud of a device, with something that happens right after everything was set aside and before the new key is kept.
private final class OverCloud: CloudService, @unchecked Sendable {
    let inner: CloudBox
    var over: (@MainActor () async -> Void)?
    init(_ inner: CloudBox) { self.inner = inner }
    var isThere: Bool { inner.isThere }
    func search(_ own: Data?) -> AsyncStream<CloudFinding> { inner.search(own) }
    func join(password: String?,_ own: Data?) async throws -> CloudSecret { try await inner.join(password:password,own) }
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)? { try await inner.turnOn() }
    func newKey() async throws -> CloudSecret { try await inner.newKey() }
    func startOver(while pass: StepPass) async throws -> CloudSecret { let made = try await inner.startOver(while:pass); await over?(); return made }
    func undoStartOver() async throws { try await inner.undoStartOver() }
}
// Every file in the made-up iCloud, with its bytes.
private func files(_ sky: Sky) throws -> [String:Data] {
    var all: [String:Data] = [:]
    for name in sky.names() {
        var folder: ObjCBool = false
        let url = sky.url.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath:url.path,isDirectory:&folder), !folder.boolValue { all[name] = try Data(contentsOf:url) }
    }
    return all
}
// Two devices that each have their own copy of iCloud: the newer of a file reaches the other, except key notes. With those
// the test says itself what iCloud does, see T-482.
private func carry(_ from: Sky,_ to: Sky) throws {
    let manager = FileManager.default
    func changed(_ url: URL) -> Date? { (try? manager.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date }
    for (name,data) in try files(from) where !name.hasPrefix("Keys/") {
        let (source,url) = (from.url.appendingPathComponent(name),to.url.appendingPathComponent(name))
        if (try? Data(contentsOf:url)) == data { continue }
        guard let date = changed(source) else { throw Failed(message:"\(name) has no date") }
        if let there = changed(url), there >= date { continue }
        try manager.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try data.write(to:url)
        try manager.setAttributes([.modificationDate:date],ofItemAtPath:url.path)
    }
}
// Two devices with the old Recovery Key in their iCloud Keychain and a picture each, and a new device with an item of its own
// and no Recovery Key, which starts over.
private struct Lost {
    let sky: Sky, chain: Chain, old: [Gear], new: Gear, made: CloudSecret
    let aside: String, before: [String:Data]         // the folder, and what was in iCloud before
    static func make() async throws -> Lost {
        let sky = try Sky(), chain = Chain(), old = try (0..<2).map { _ in try Gear(sky,chain) }
        for each in old { try await each.open(); _ = try await each.visit.connect(secret) }
        _ = try await old[0].visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); _ = try await old[1].visit.save(demoCard("Birch"),adding:[demoPhoto("birch",.back)]); await settle(old)
        let before = try files(sky), new = try Gear(sky)
        try await new.open(); _ = try await new.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")])
        for await each in new.box.search(nil) where each != .looking { guard each == .needsPassword(2) else { throw Failed(message:"before: \(each)") }; break }
        let made = try await new.box.startOver(); _ = try await new.visit.startedOver(made); await new.sync()
        let folders = try FileManager.default.contentsOfDirectory(atPath:sky.url.path).filter { $0.hasPrefix(CloudName.asidePrefix) }
        guard folders.count == 1 else { throw Failed(message:"\(folders.count) folders were set aside") }
        return Lost(sky:sky,chain:chain,old:old,new:new,made:made,aside:folders[0],before:before)
    }
    // Everything that was set aside is there, byte for byte, and nothing else is in that folder.
    func untouched(_ when: String) throws {
        let now = try files(sky).filter { $0.key.hasPrefix(aside+"/") }
        try expect(now == Dictionary(uniqueKeysWithValues:before.map { (aside+"/"+$0.key,$0.value) }),"\(when): what was set aside changed")
    }
}

// Three devices with the same Recovery Key, an item with a picture each, and two daily copies on the first one, which changes
// the key. `offline`: the third one has an iCloud Keychain of its own, so the new key never reaches it.
private struct Three {
    let sky: Sky, chain: Chain, all: [Gear]
    static func make(offline: Bool = false) async throws -> Three {
        let sky = try Sky(), chain = Chain(), alone = Chain(), all = try (0..<3).map { try Gear(sky,offline && $0 == 2 ? alone : chain) }
        for (n,each) in all.enumerated() { try await each.open(); _ = try await each.visit.connect(secret); _ = try await each.visit.save(demoCard(["Alder","Birch","Cedar"][n]),adding:[demoPhoto("p\(n)")]) }
        await settle(all)
        all[0].device.now += 86_400; _ = try await all[0].visit.save(demoCard("Dogwood"),adding:[]); await settle(all)
        return Three(sky:sky,chain:chain,all:all)
    }
    // The device files and daily copies in iCloud, and the salt of the key that locks each.
    func locked() throws -> [String:Data] { try files(sky).filter { CloudName.device(in:$0.key) != nil || CloudName.copy(in:$0.key) != nil }.compactMapValues(CloudFile.salt) }
    var pictures: [String:Data] { get throws { try files(sky).filter { CloudName.photo(in:$0.key) != nil } } }
}

enum CloudTests { @MainActor static func run() async {
    await test("T-611 People reach the owner's other device through iCloud, and a share added on the phone is refused on the iPad") {
        let (_,all) = try await pair()
        let phone = shareChip("cloud-phone"), pad = shareChip("cloud-pad")
        try await all[0].visit.setName("Demo Owner")
        try await all[0].visit.adoptKeys(phone); try await all[1].visit.adoptKeys(pad)
        await settle(all)
        // The iPad has the owner's name and knows the phone, and the phone's card lists both devices.
        let onPad = await all[1].visit.people()
        try expect(onPad.me?.name == "Demo Owner" && onPad.siblings == [try shareKeys(phone)] && onPad.own == (try shareKeys(pad)),"the iPad has \(onPad)")
        let card = try await all[0].visit.myCard(phone)
        try expect(Set(card.devices) == Set([try shareKeys(phone),try shareKeys(pad)]),"the card lists \(card.devices.count) devices")
        // A sender adds the owner from that card, and shares an item with the owner.
        let sender = shareChip("cloud-sender")
        var book = try shareOwner("Demo Sender",sender)
        let (withOwner,owner) = try PersonShare.add(PersonCard(file:card.file),proven:true,in:book,device:UUID(),now:shareMade)
        book = withOwner
        let file = try PersonShare.seal(ShareItem(words:Record.words(demoCard("Alder"))),for:owner,in:book,me:sender,now:all[0].device.now).file
        let received = try await all[0].visit.openShare(file,me:phone)
        try expect(!received.known && received.cardCheck == .new,"the sender is known: \(received.sender)")
        _ = try await all[0].visit.take(received,as:UUID(),adding:[])
        await settle(all)
        let titles = await all[1].visit.items().map(\.title), taken = await all[1].visit.people().taken
        try expect(titles == ["Alder"] && taken[received.id] == received.until,"the iPad did not learn of it: \(titles), \(taken)")
        do { _ = try await all[1].visit.openShare(file,me:pad); throw Failed(message:"the iPad opened it again") } catch let refusal as ShareRefusal { try expect(refusal == .taken,"\(refusal)") }
        do { _ = try await all[1].visit.take(received,as:UUID(),adding:[]); throw Failed(message:"the iPad added it again") } catch let refusal as ShareRefusal { try expect(refusal == .taken,"\(refusal)") }
        await settle(all); let count = await all[0].visit.items().count; try expect(count == 1,"it came in twice")
        // The sender never joined People by sharing.
        let (phoneList,padList) = (await all[0].visit.people().list,await all[1].visit.people().list)
        try expect(phoneList.isEmpty && padList.isEmpty,"a share added its sender")
    }
    await test("T-91 an item with its picture appears on the other device, and the list is there before") {
        let (sky,all) = try await pair()
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])
        try expect(await all[0].visit.cloud().unsent,"it does not say that something waits to be sent")
        await all[0].sync(); try expect(await !all[0].visit.cloud().unsent && sky.photos().count == 2,"not sent")
        let (none,news) = (await all[1].visit.items(),await all[1].visit.cloudHasNews()); try expect(none.isEmpty && news,"no news")
        let list = await all[1].sync()
        try expect(list.map(\.title) == ["Alder"] && list[0].photos.map(\.side) == [.front,.back],"it did not arrive")
        for photo in list[0].photos { try expect(try await all[1].visit.photo(photo.id).count > 4000,"a picture did not arrive") }
        let status = await all[1].visit.cloud()
        try expect(status.on && status.received != nil && status.problem == nil && status.away.isEmpty && !status.unsent,"\(status)")
        // Nothing readable is there.
        for name in sky.names() { if let data = try? Data(contentsOf:sky.url.appendingPathComponent(name)) { for word in ["Alder","4000 0000","demo photo",secret.password] { try expect(data.range(of:Data(word.utf8)) == nil,"\(word) can be read in \(name)") } } }
        let quiet = await all[1].visit.cloudHasNews(); try expect(!quiet,"it never rests")
    }
    await test("T-94 each picture is sent once, whatever text changes follow") {
        let (sky,all) = try await pair()
        var item = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("front")])[0]; await settle(all)
        let photo = sky.url.appendingPathComponent(CloudName.photo(item.photos[0].id)), before = try FileManager.default.attributesOfItem(atPath:photo.path)[.modificationDate] as? Date
        for n in 0..<3 { item.title = "Alder \(n)"; item = try await all[0].visit.save(item,adding:[])[0]; await settle(all,1) }
        let after = try FileManager.default.attributesOfItem(atPath:photo.path)[.modificationDate] as? Date
        try expect(before == after && before != nil,"it was sent again"); try expect(await all[1].visit.items()[0].title == "Alder 2","the text did not arrive")
    }
    await test("T-95 T-96 T-97 a picture that is not here says where it is, and never that it is missing") {
        let (sky,all) = try await pair()
        let item = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("front")])[0], id = item.photos[0].id, name = CloudName.photo(id)
        await all[0].sync(); sky.late = [name]
        await all[1].sync(); var away = await all[1].visit.cloud().away
        try expect(away == [id:.downloading] && sky.asked.contains(name),"\(away)")
        sky.late = []; try expect(await all[1].visit.cloudHasNews(),"its arrival is no news"); await all[1].sync(); away = await all[1].visit.cloud().away; try expect(away.isEmpty,"it did not come")
        let (other,two) = try await pair()
        let late = try await two[0].visit.save(demoCard("Birch"),adding:[demoPhoto("b")])[0].photos[0].id; await two[0].sync()
        try FileManager.default.removeItem(at:other.url.appendingPathComponent(CloudName.photo(late))); try await other.listed(); await two[1].sync(); away = await two[1].visit.cloud().away
        try expect(away == [late:.notYet],"\(away)"); other.account = nil; await two[1].sync(); away = await two[1].visit.cloud().away
        try expect(away == [late:.offline],"\(away)")
        for place in [PhotoPlace.downloading,.notYet,.offline] { try expect(!place.words.lowercased().contains("missing") && !place.words.lowercased().contains("delet"),place.words) }
        // T-99: the device that has it sends it again.
        other.account = Data("home".utf8); await settle(two); try expect(other.photos() == [late] && two[1].ids == [late],"nobody sent it again")
    }
    await test("T-98 a damaged picture in iCloud is written again by the device that has a good one") {
        let (sky,all) = try await pair()
        let id = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("front")])[0].photos[0].id; await all[0].sync()
        let file = sky.url.appendingPathComponent(CloudName.photo(id)), good = try Data(contentsOf:file)
        var bad = good; bad[bad.count-5] ^= 1; try bad.write(to:file)
        await all[1].sync(); try expect(all[1].ids.isEmpty,"a damaged picture was kept")
        await settle(all); try expect(try Data(contentsOf:file) == good && all[1].ids == [id],"it was not repaired")
    }
    await test("T-102 T-104 trouble with iCloud keeps nothing from opening, saving or being sent") {
        let (sky,all) = try await pair(), stranger = CloudName.device(UUID())
        try Data("no file of ours".utf8).write(to:sky.url.appendingPathComponent(stranger))
        let id = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("front")])[0].photos[0].id; await all[0].sync()
        try expect(sky.photos() == [id],"a picture that was never sent waits for a file that cannot be read"); try expect(await all[0].visit.cloud().problem == CloudWords.stranger,"it says nothing")
        sky.account = nil; let list = try await all[0].visit.save(demoCard("Birch"),adding:[]); await all[0].sync()
        let off = await all[0].visit.cloud(); try expect(list.count == 2 && off.problem == CloudWords.off && off.unsent,"\(off)")
        try await all[0].open(); try expect(await all[0].visit.items().count == 2,"it does not open without iCloud")
        sky.account = Data("home".utf8); sky.full = true; await all[0].sync(); let full = await all[0].visit.cloud(); try expect(full.unsent && full.problem == CloudWords.full,"\(full)")
        sky.full = false; try FileManager.default.removeItem(at:sky.url.appendingPathComponent(stranger)); await settle(all); let well = await all[0].visit.cloud(); try expect(!well.unsent && well.problem == nil,"\(well)")
        try expect(await all[1].visit.items().count == 2,"it never arrived")
    }
    await test("T-103 a device never writes over its own file while that is late or knows more") {
        let (sky,all) = try await pair(), own = try all[0].name, file = sky.url.appendingPathComponent(own), before = try Data(contentsOf:file)
        sky.late = [own]; _ = try await all[0].visit.save(demoCard("Alder"),adding:[]); await all[0].sync()
        try expect(try Data(contentsOf:file) == before,"it wrote over a file that is not here"); let status = await all[0].visit.cloud(); try expect(status.unsent && status.problem == CloudWords.waits,"\(status)")
        sky.late = []; await all[0].sync(); try expect(try Data(contentsOf:file) != before,"it never writes")
    }
    await test("T-105 turning iCloud off and on again loses no item and no picture") {
        let (_,all) = try await pair()
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await settle(all)
        try await all[1].visit.disconnect(); var status = await all[1].visit.cloud(); try expect(!status.on,"still on")
        _ = try await all[1].visit.save(demoCard("Birch"),adding:[demoPhoto("b")]); _ = try await all[0].visit.save(demoCard("Cedar"),adding:[demoPhoto("c")]); await all[0].sync()
        try expect(await all[1].sync().count == 2,"it reads while it is off")
        _ = try await all[1].visit.connect(secret); await settle(all); status = await all[1].visit.cloud()
        for each in all { let list = await each.visit.items(); try expect(Set(list.map(\.title)) == ["Alder","Birch","Cedar"] && each.ids.count == 3 && list.allSatisfy { $0.photos.count == 1 },"\(list.map(\.title)), \(each.ids.count) pictures") }
        // A device that had cards before it ever used iCloud brings them along.
        let sky = try Sky(), chain = Chain(), one = try Gear(sky,chain), two = try Gear(sky,chain)
        for (each,title) in [(one,"Mine"),(two,"Yours")] { try await each.open(); _ = try await each.visit.save(demoCard(title),adding:[demoPhoto(title)]) }
        for each in [one,two] { _ = try await each.visit.connect(secret); await each.sync() }; await settle([one,two])
        for each in [one,two] { try expect(await Set(each.visit.items().map(\.title)) == ["Mine","Yours"] && each.ids.count == 2,"a card from before iCloud is gone") }
    }
    await test("T-106 after a change of the Apple Account nothing is read, sent or erased before the person decides") {
        let (sky,all) = try await pair()
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await settle(all)
        sky.account = Data("another".utf8); let before = sky.names(), file = try Data(contentsOf:sky.url.appendingPathComponent(all[0].name))
        _ = try await all[0].visit.save(demoCard("Birch"),adding:[demoPhoto("b")]); await all[0].sync()
        let status = await all[0].visit.cloud()
        try expect(status.otherAccount && sky.names() == before && (try Data(contentsOf:sky.url.appendingPathComponent(all[0].name))) == file && all[0].ids.count == 2,"something happened before the answer")
        _ = try await all[0].visit.connect(secret); await all[0].sync(); let after = await all[0].visit.cloud(); try expect(!after.otherAccount && sky.photos().count == 2,"the answer does nothing")
    }
    await test("T-108 a file of a newer version is left alone and asks for an update") {
        let (sky,all) = try await pair(), name = try all[1].name, file = sky.url.appendingPathComponent(name)
        let newer = Data("TouchSafe/backup/2\n".utf8)+Data(repeating:7,count:500); try newer.write(to:file)
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[]); await all[0].sync(); let status = await all[0].visit.cloud()
        try expect(status.needsUpdate && status.problem == CloudWords.newer && (try Data(contentsOf:file)) == newer,"\(status)")
    }
    await test("T-109 a device is listed with its name and can be removed with its file and its copies") {
        let (sky,all) = try await pair(3); _ = try await all[2].visit.save(demoCard("Alder"),adding:[]); await settle(all)
        var list = await all[0].visit.devices(); let gone = try all[2].device.saved().device
        try expect(list.count == 3 && list[0].isThis && list.allSatisfy { $0.name == Device.name && $0.lastSeen != nil } && list[1].wasUsedLately(Date(timeIntervalSince1970:1_800_000_000)),"\(list)")
        try await all[0].visit.remove(device:gone); list = await all[0].visit.devices()
        try expect(list.count == 2 && !sky.names().contains { $0.contains(gone.uuidString) },"its files are still there")
        // It is used all the same: a new name, and nothing is lost.
        _ = try await all[2].visit.save(demoCard("Late"),adding:[demoPhoto("late")]); await settle(all)
        try expect(try all[2].device.saved().device != gone,"it goes on under its old name"); try expect(await Set(all[0].visit.items().map(\.title)) == ["Alder","Late"] && all[0].ids.count == 1,"what it had is gone")
    }
    await test("T-136 Delete for Good erases the pictures on both devices and in iCloud") {
        let (sky,all) = try await pair()
        let item = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("a")])[0]; await settle(all)
        _ = try await all[1].visit.change(.delete(await all[1].visit.items()[0])); await settle(all); try expect(sky.photos().count == 1 && all[0].ids.count == 1,"deleting erased a picture")
        let thing = await all[0].visit.trash().things[0]; try expect(thing.id == item.id,"it is not in the Trash of the other device")
        _ = try await all[0].visit.change(.forGood(thing)); await settle(all)
        try expect(sky.photos().isEmpty && all.allSatisfy { $0.ids.isEmpty },"a picture is left: \(sky.photos().count) in iCloud"); try expect(await all[1].visit.trash().isEmpty,"it is still in the other Trash")
        // T-137: and the daily copies know nothing of it.
        for each in all { for copy in await each.visit.copies() { try expect(try await each.visit.items(in:copy).isEmpty,"it is still in a daily copy") } }
    }
    await test("T-152 T-153 T-156 one small copy for each day, the newest 30, and another password opens them too") {
        let (sky,all) = try await pair(), one = all[0]
        for n in 0..<33 { one.device.now += 86_400; _ = try await one.visit.save(demoCard("Card \(n)"),adding:n == 0 ? [demoPhoto("big",size:200_000)] : []); await one.sync() }
        let copies = await one.visit.copies(), mine = sky.names().filter { CloudName.copy(in:$0)?.device == (try? one.device.saved().device) }
        try expect(copies.count == 30 && mine.count == 30 && copies[0].day > copies[29].day,"\(copies.count) copies, \(mine.count) files")
        for name in mine { try expect(try Data(contentsOf:sky.url.appendingPathComponent(name)).count < 100_000,"a copy holds a picture") }
        let (old,new) = (try await one.visit.items(in:copies[29]),try await one.visit.items(in:copies[0])); try expect(old.count < 33 && new.count == 33,"not the list of that day")
        let other = try CloudFile.new(); _ = try await one.visit.connect(other); await one.sync(); let after = await one.visit.copies()
        let own = try Data(contentsOf:sky.url.appendingPathComponent(try one.name)); try expect(CloudFile.salt(of:own) == other.salt,"its own file kept the old password")
        try expect(after.count == 30,"with another password \(after.count) are left"); for name in mine { try expect(CloudFile.salt(of:try Data(contentsOf:sky.url.appendingPathComponent(name))) == other.salt,"a copy kept the old password") }
    }
    await test("T-154 T-155 an item comes back from a daily copy with its pictures, and those deleted for good are named") {
        let (_,all) = try await pair(), one = all[0]
        let item = try await one.visit.save(demoCard("Alder"),adding:[demoPhoto("a")])[0]; await settle(all)
        let copy = await one.visit.copies()[0]; one.device.now += 86_400
        _ = try await one.visit.change(.delete(item)); await settle(all)
        let back = try await one.visit.bring(item.id,from:copy); try expect(back.missing.isEmpty && back.items.map(\.title) == ["Alder"] && back.items[0].photos.count == 1,"\(back)")
        try await refuses("an item that is here was changed") { _ = try await one.visit.bring(item.id,from:copy) }
        // Its 30 days are over here, and the picture is fetched before the vault names it.
        _ = try await one.visit.change(.delete(await one.visit.items()[0])); await one.sync(); try FileManager.default.removeItem(at:one.device.folder.photo(item.photos[0].id))
        let again = try await one.visit.bring(item.id,from:copy); _ = try await one.visit.photo(again.items[0].photos[0].id)
    }
    await test("T-92 T-93 a new password only for a first device, and the next one connects by itself or with the typed one") {
        let sky = try Sky(), chain = Chain(), first = try Gear(sky,chain)
        func finding(_ gear: Gear) async -> CloudFinding { for await each in gear.box.search(nil) where each != .looking { return each }; return .looking }
        try expect(await finding(first) == .nothing,"\(await finding(first))")
        let turned = try await first.box.turnOn(); guard let (made,isNew) = turned, isNew else { throw Failed(message:"no new password") }; try expect(madePassword(made.password.lowercased().replacingOccurrences(of:"-",with:" ")) == made.password,"typed in small letters it is another one")
        try await first.open(); _ = try await first.visit.connect(made); _ = try await first.visit.save(demoCard("Alder"),adding:[]); await first.sync()
        var status = await first.visit.cloud(); let kept = await first.visit.backupPassword(); try expect(!status.passwordSaved && kept == made.password,"T-39: it does not say Not saved yet"); try await first.visit.notePasswordSaved(); status = await first.visit.cloud(); try expect(status.passwordSaved,"it is asked again")
        let second = try Gear(sky,chain); try expect(await finding(second) == .ready(1),"\(await finding(second))")
        let again = try await second.box.turnOn(); try expect(again.map { $0.secret == made && !$0.made } ?? false,"a second password was made beside the first")
        try await second.open(); _ = try await second.visit.connect(try await second.box.join(password:nil,nil)); try expect(await second.sync().map(\.title) == ["Alder"],"T-92: it does not connect by itself")
        // T-40: an empty Keychain
        let third = try Gear(sky,Chain()); try expect(await finding(third) == .needsPassword(2),"\(await finding(third))")
        do { _ = try await third.box.join(password:"wrong password",nil); throw Failed(message:"a wrong password connects") } catch let error as Problem { try expect(error.localizedDescription == CloudWords.wrong,"\(error.localizedDescription)") }
        try await third.open(); _ = try await third.visit.connect(try await third.box.join(password:" "+made.password.lowercased()+"\n",nil)); try expect(await third.sync().map(\.title) == ["Alder"],"T-40: the typed password opens nothing")
        let (right,wrong) = (try await third.visit.isBackupPassword(made.password),try await third.visit.isBackupPassword("another")); try expect(right && !wrong,"it does not know its own password")
        // Late files never look like a new person.
        sky.late = sky.names().filter { $0.hasPrefix("TouchSafe-") }; let fourth = try Gear(sky,Chain()); try expect(await finding(fourth) == .downloading(3),"\(await finding(fourth))")
        sky.late = []; sky.complete = false; let empty = try Sky(); empty.complete = false; let fifth = try Gear(empty,Chain(),patience:5)
        for await each in fifth.box.search(nil) { try expect(each == .looking,"an unfinished list counts as empty"); break }
    }
    await test("T-35 after the enrolled faces changed the vault opens only with the Recovery Key") {
        let (_,all) = try await pair(), one = all[0]; _ = try await one.visit.save(demoCard("Alder"),adding:[])
        one.faces.now = Data("two".utf8)
        for n in 0..<2 {
            do { try await one.open(); throw Failed(message:"a new face opened it") } catch let changed as FaceChanged {
                try await refuses("a wrong password opened it") { _ = try await changed.gate.enter("wrong") }
                if n == 1 { one.visit = try await changed.gate.enter(secret.password.lowercased()) }
            }

        }
        try expect(await one.visit.items().count == 1,"the right password does not open it"); try await one.open()
        // Without iCloud there is no password: it waits an hour.
        let alone = try Gear(Sky()); try await alone.open(); _ = try await alone.visit.save(demoCard("Birch"),adding:[]); alone.faces.now = Data("two".utf8)
        do { try await alone.open(); throw Failed(message:"a new face opened it") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        alone.faces.clock += 3601; try await alone.open(); try expect(await alone.visit.items().count == 1,"it stays closed")
    }
    await test("T-185 after the enrolled faces changed the Access PIN opens as the Recovery Key does, and trusts the new face") {
        let (_,all) = try await pair(), one = all[0], two = all[1]; _ = try await one.visit.save(demoCard("Alder"),adding:[])
        try await one.service.setPin(pinRight,for:one.visit!); one.visit = nil
        let trusted = one.faces.record!
        one.faces.now = Data("two".utf8)
        do { try await one.open(); throw Failed(message:"a new face opened it") } catch is FaceChanged {}
        do { _ = try await one.service.open(pin:pinWrong); throw Failed(message:"a wrong PIN opened it") } catch PinProblem.wrong(1) {}
        try expect(one.faces.record == trusted,"a wrong PIN moved the trust")
        let opened = try await one.service.open(pin:pinRight)
        try expect(await opened.items().count == 1 && one.pins.tries.wrong == 0,"the right PIN did not open it")
        try expect(one.faces.record?.vault == Data("two".utf8) && one.faces.record?.shared == trusted.shared,"the PIN did not trust the new face for this vault, or did for the Recovery Key in iCloud Keychain")
        try await one.open(); try expect(await one.visit.items().count == 1,"the new face is still not trusted")
        // Without a PIN, or with one that ten wrong tries turned off, the Recovery Key stays the way, as before.
        two.faces.now = Data("two".utf8)
        do { _ = try await two.service.open(pin:pinRight); throw Failed(message:"it opened without a PIN") } catch PinProblem.off {}
        two.faces.now = Data("one".utf8); try await two.open(); try await two.service.setPin(pinRight,for:two.visit!); two.visit = nil
        for _ in 0..<10 { two.pins.now += 3601; _ = try? await two.service.open(pin:pinWrong) }
        two.faces.now = Data("two".utf8)
        do { _ = try await two.service.open(pin:pinRight); throw Failed(message:"a spent PIN opened it") } catch PinProblem.spent {}
        do { try await two.open(); throw Failed(message:"a new face opened it") } catch let changed as FaceChanged { two.visit = try await changed.gate.enter(secret.password) }
        try expect(two.pins.tries.wrong == 0,"the Recovery Key did not make the PIN work again")
        // While Face ID is locked the faces may not be readable: then nothing is known to have changed, and the PIN opens.
        let unread = FaceGuard(FaceStore(enrolled:{ throw LockProblem.lockedOut },load:{ trusted },save:{ _ in true },glimpse:{ nil }))
        try expect(try unread.openedByPin(syncs:true) == .known && unread.openedByPin(syncs:false) == .known,"the PIN does not help when Face ID is locked")
        let seen = FaceGuard(FaceStore(enrolled:{ throw LockProblem.lockedOut },load:{ trusted },save:{ _ in true },glimpse:{ Data("three".utf8) }))
        try expect(try seen.openedByPin(syncs:true) == .known && seen.openedByPin(syncs:false) == .waits(FaceGuard.delay),"a changed face seen while Face ID is locked")
        // Without iCloud there is no Recovery Key: the PIN waits the same hour as a face, and moves nothing.
        let alone = try Gear(Sky()); try await alone.open(); _ = try await alone.visit.save(demoCard("Birch"),adding:[])
        try await alone.service.setPin(pinRight,for:alone.visit!); alone.visit = nil
        let before = alone.faces.record; alone.faces.now = Data("two".utf8)
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"a new face opened it") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        alone.faces.clock += 3601; _ = try await alone.service.open(pin:pinRight)
        try expect(alone.faces.record?.vault == before?.vault,"the PIN moved the trust")
    }
    await test("T-476 a face record that cannot be read stops the Access PIN as it stops Face ID, also while the faces cannot be read; with no record at all the PIN opens as before") {
        let trusted = FaceRecord(vault:Data("one".utf8),shared:.init(face:Data("one".utf8)))
        let keychain = NSError(domain:NSOSStatusErrorDomain,code:-26275)
        for syncs in [true,false] {
            // Whatever the faces say, also nothing (Face ID locked) or the same as before: a record that cannot be read opens nothing.
            for seen: Data? in [nil,Data(),Data("one".utf8),Data("two".utf8)] {
                let unread = FaceGuard(FaceStore(enrolled:{ if let seen, !seen.isEmpty { return seen }; throw LockProblem.lockedOut },load:{ throw keychain },save:{ _ in true },glimpse:{ seen }))
                var verdict: FaceGuard.Verdict?
                do { verdict = try unread.openedByPin(syncs:syncs) } catch {}
                try expect(verdict == nil,"iCloud \(syncs), faces \(seen.map { String(decoding:$0,as:UTF8.self) } ?? "unreadable"): an unreadable record gave \(String(describing:verdict))")
            }
            // Both readable and unchanged, or no record at all (the first use): it opens, as before.
            let same = FaceGuard(FaceStore(enrolled:{ Data("one".utf8) },load:{ trusted },save:{ _ in true },glimpse:{ Data("one".utf8) }))
            let first = FaceGuard(FaceStore(enrolled:{ Data("two".utf8) },load:{ nil },save:{ _ in true }))
            try expect(try same.openedByPin(syncs:syncs) == .known && first.openedByPin(syncs:syncs) == .known,"iCloud \(syncs): a readable record or the first use does not open")
        }
        // Through the vault, without iCloud: a face added after the PIN was set, and a Keychain that does not answer about the
        // record. The PIN says what Face ID says and hands out nothing, also while Face ID is locked out and hides the faces;
        // once the record can be read, the hour as before.
        let alone = try Gear(Sky()); try await alone.open(); _ = try await alone.visit.save(demoCard("Birch"),adding:[])
        try await alone.service.setPin(pinRight,for:alone.visit!); alone.visit = nil
        alone.faces.now = Data("two".utf8); alone.faces.unreadable = true
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"the PIN opened with an unreadable record") } catch LockProblem.faceUnread {}
        do { try await alone.open(); throw Failed(message:"Face ID opened with an unreadable record") } catch LockProblem.faceUnread {}
        alone.faces.hidden = true
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"the PIN opened with an unreadable record while the faces were hidden") } catch LockProblem.faceUnread {}
        (alone.faces.unreadable,alone.faces.hidden) = (false,false)
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"a new face opened it at once") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        // With iCloud, with the faces readable and with them hidden: still nothing. Both readable and unchanged: the PIN opens.
        let (_,all) = try await pair(), one = all[0]; _ = try await one.visit.save(demoCard("Alder"),adding:[])
        try await one.service.setPin(pinRight,for:one.visit!); one.visit = nil
        for hidden in [false,true] {
            (one.faces.unreadable,one.faces.hidden) = (true,hidden)
            do { _ = try await one.service.open(pin:pinRight); throw Failed(message:"the PIN opened with an unreadable record, with iCloud, faces hidden \(hidden)") } catch LockProblem.faceUnread {}
        }
        (one.faces.unreadable,one.faces.hidden) = (false,false)
        let opened = try await one.service.open(pin:pinRight); try expect(await opened.items().count == 1,"the PIN does not open once the record can be read")
    }
    await test("T-477 without iCloud the hour that a new face began holds for the Access PIN also while Face ID is locked out and hides the faces") {
        let alone = try Gear(Sky()); try await alone.open(); _ = try await alone.visit.save(demoCard("Birch"),adding:[])
        try await alone.service.setPin(pinRight,for:alone.visit!); alone.visit = nil
        let trusted = alone.faces.record?.vault
        alone.faces.now = Data("two".utf8)
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"a new face opened it at once") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        alone.faces.hidden = true
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"the PIN opened while the faces were hidden, before the hour") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        alone.faces.clock += 1800
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"the PIN opened after half the hour") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 30,"\(minutes) minutes") }
        // A clock behind the start means a restart: the hour begins again.
        alone.faces.clock = 10
        do { _ = try await alone.service.open(pin:pinRight); throw Failed(message:"the PIN opened after a restart") } catch LockProblem.newFaceWaits(let minutes) { try expect(minutes == 60,"\(minutes) minutes") }
        alone.faces.clock += 3601
        let opened = try await alone.service.open(pin:pinRight)
        try expect(await opened.items().count == 1 && alone.faces.record?.vault == trusted,"it does not open after the hour, or the PIN moved the trust")
        // Faces that are the trusted ones again end the wait, so a later lockout does not start one that nothing began.
        let back = try Gear(Sky()); try await back.open(); try await back.service.setPin(pinRight,for:back.visit!); back.visit = nil
        back.faces.now = Data("two".utf8); _ = try? await back.service.open(pin:pinRight)
        back.faces.now = Data("one".utf8); _ = try await back.service.open(pin:pinRight)
        back.faces.hidden = true; _ = try await back.service.open(pin:pinRight)
        try expect(back.faces.record?.wait == nil,"a wait stays after the trusted faces came back")
    }
    await test("T-139 a lock in the middle of a round loses nothing, and what was changed still goes out") {
        let (sky,all) = try await pair()
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("a"),demoPhoto("b",.back)])
        async let round = all[0].visit.sync(); await all[0].visit.finish(); _ = await round; try expect(sky.photos().count == 2,"what was changed was not sent")
        async let late = all[1].visit.sync(); try await all[1].open(); _ = await late; await settle(all)
        try expect(await all[1].visit.items().count == 1 && all[1].ids.count == 2,"the next unlock does not go on")
    }

    // What the screens do with it: the same model on iPhone, iPad and Mac.
    func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
    func app(_ gear: Gear) async -> AppModel {
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); await model.takeStep(); return model
    }
    await test("T-85 the Recovery Key is copied to nearby devices through the clipboard, and the words say it is gone after 30 seconds") {
        let sky = try Sky(), gear = try Gear(sky), copies = Copies()
        var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box),phone:phone)
        await model.start(); model.moved(to:.active); await model.takeStep(); await model.startCloud()
        guard let password = await model.backupPassword() else { throw Failed(message:"no Recovery Key") }
        await model.copyRecoveryKey()
        try expect(copies.texts == [password] && copies.reach == [.nearbyDevices],"\(copies.texts.count) copies, reach \(copies.reach)")
        try expect(model.banner?.text == "Copied. Gone from the clipboard in 30 seconds.","the words: \(model.banner?.text ?? "none")")
    }
    // A share or a card that opens the app is read while Face ID runs; the page comes the moment the unlock is done.
    await test("T-635 a share that opens the app appears the moment the unlock is done, never after iCloud answers, and not before") {
        let (sky,all) = try await pair(), gear = all[0], me = shareChip("t635-owner")
        // A share from Riley for this device, made now (the vault's clock).
        let riley = shareChip("t635-riley"), card = try PersonShare.myCard(shareOwner("Riley Chen",riley),me:riley,now:shareMade).card
        let file = try ShareFile.seal(ShareItem(words:Record.words(demoCard("Maple"))),to:[shareKeys(me)],from:"Riley Chen",card:card,made:shareMade,me:riley)
        @MainActor func app() -> AppModel { AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box,share:me)) }
        // iCloud takes its time, as it does on a phone: every device file is late, so the first look of a visit waits 5 seconds.
        sky.late = sky.names().filter { $0.hasPrefix("TouchSafe-") }
        sky.asked = []
        let model = app()
        model.people.inbox = [file]             // read while Face ID ran
        await model.start()
        try await Task.sleep(for:.milliseconds(300))
        try expect(!model.isOpen && model.people.page == nil && model.people.received == nil && !model.opensFile,"something of the share showed before the unlock")
        model.moved(to:.active)
        try await until("the unlock") { model.isOpen }
        let unlocked = Date()
        // From the unlock on, either the plain screen or the page is in front: the list never sits there waiting.
        for _ in 0..<2500 where model.people.page != .received {
            if model.people.page == nil && !model.opensFile { throw Failed(message:"the list showed between the unlock and the share page") }
            try await Task.sleep(for:.milliseconds(1))
        }
        let took = Date().timeIntervalSince(unlocked)
        try expect(!model.opensFile,"the plain screen stayed in front of the page")
        print("NOTE T-635 unlock to share page: \(Int(took*1000)) ms")
        try expect(model.people.page == .received && model.people.received?.item.title == "Maple","no share page: \(String(describing:model.people.page)) \(model.notice?.title ?? "")")
        try expect(took < 0.5,"the share page took \(Int(took*1000)) ms after the unlock")
        try await until("iCloud asked while it is held") { !sky.asked.isEmpty }       // else the test proves nothing
        sky.late = []

        // A file that is still being read when the unlock is done: the plain screen, then the page when the bytes are in.
        let late = app()
        late.people.reading = 1
        await late.start(); try await Task.sleep(for:.milliseconds(100))
        try expect(!late.opensFile && !late.isOpen,"the plain screen showed before the unlock")
        late.moved(to:.active)
        try await until("the unlock") { late.isOpen }
        try expect(late.opensFile && late.people.page == nil,"no plain screen while the file is still being read")
        late.people.reading = 0; late.people.inbox = [file]
        await late.takeIncoming()
        try expect(late.people.page == .received && !late.opensFile,"the page did not follow the plain screen: \(late.notice?.title ?? "")")

        // The scene is still inactive after the yes (a Dynamic Island iPhone for a while): the cover hides everything, the page is
        // made behind it at once and is the first thing there when the cover clears, never the list.
        let cov = app()
        cov.people.inbox = [file]
        await cov.start()
        cov.moved(to:.active); cov.moved(to:.inactive)
        try await until("the unlock") { cov.isOpen }
        try expect(cov.covered,"not unlocked under the cover")
        for _ in 0..<2500 where cov.people.page != .received {
            if cov.people.page == nil && !cov.opensFile { throw Failed(message:"the list was in front under the cover") }
            try await Task.sleep(for:.milliseconds(1))
        }
        try expect(cov.people.page == .received && cov.covered,"the page waited for the cover: \(String(describing:cov.people.page))")
        cov.moved(to:.active)
        try await Task.sleep(for:.milliseconds(100))
        try expect(!cov.covered && cov.people.page == .received && !cov.opensFile,"the cover clearing changed the page")
        cov.takeWaitingFile()           // nothing waits and a page is up: no effect
        try await Task.sleep(for:.milliseconds(50))
        try expect(cov.people.page == .received && cov.notice == nil,"takeWaitingFile disturbed a page")

        // A file that waited under the cover (taken by nobody yet) is taken when the cover clears.
        let held = app()
        await held.start()
        held.moved(to:.active)
        try await until("the unlock") { held.isOpen }
        held.moved(to:.inactive)
        held.people.inbox = [file]
        held.settleOpening()
        try expect(held.opensFile && held.people.page == nil,"no reading screen for the file that waits under the cover")
        held.moved(to:.active)
        try await until("the waiting file") { held.people.page == .received }
        try expect(!held.opensFile,"the plain screen stayed after the page")
        // Nothing waits and nothing is up: no effect either.
        held.closeReceived()
        held.takeWaitingFile()
        try await Task.sleep(for:.milliseconds(50))
        try expect(held.people.page == nil && held.notice == nil && !held.opensFile,"takeWaitingFile did something with nothing waiting")
    }
    // Opened, connected, and on the page of the Recovery Key in Settings, as somebody who finds the app open would be.
    func keyPage(_ gear: Gear,_ phone: PhoneActions = PhoneActions()) async throws -> AppModel {
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box),phone:phone)
        await model.start(); model.moved(to:.active); await model.takeStep(); await model.startCloud()
        try expect(model.desk.page == .password && model.isOpen,"not on the page of the Recovery Key: \(model.desk.problem ?? "")")
        model.desk.page = nil; model.settings = true; model.desk.page = .password
        return model
    }
    await test("T-461 Show Recovery Key asks Face ID or Touch ID every time, also while the app is open, and a refusal shows nothing and changes nothing") {
        let gear = try Gear(try Sky()), model = try await keyPage(gear), key = await model.backupPassword()
        try expect(model.desk.key == nil,"the page shows the key by itself")
        gear.questions.refused = [.showKey]; let before = gear.questions.asked.count
        await model.showRecoveryKey(); let refused = model.desk.key
        try expect(refused == nil && gear.questions.asked.dropFirst(before) == [Ask.showKey.text],"shown without a yes, or asked \(gear.questions.asked.dropFirst(before))")
        try expect(model.desk.page == .password && model.isOpen && model.banner?.text == "Face ID did not confirm it. Nothing was shown." && model.desk.problem == nil,"the refusal changed something: \(model.banner?.text ?? "no words")")
        try expect(await model.backupPassword() == key,"the key changed")
        gear.questions.refused = []
        await model.showRecoveryKey(); let first = model.desk.key; model.hideRecoveryKey(); await model.showRecoveryKey(); let second = model.desk.key
        try expect(first == key && second == key && Array(gear.questions.asked.dropFirst(before)) == Array(repeating:Ask.showKey.text,count:3),"not shown after a yes, or the question of a moment ago was reused: \(gear.questions.asked.dropFirst(before))")
    }
    await test("T-462 Copy of the Recovery Key asks Face ID or Touch ID every time, and a refusal copies nothing") {
        let gear = try Gear(try Sky()), copies = Copies()
        var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
        let model = try await keyPage(gear,phone), key = await model.backupPassword(), before = gear.questions.asked.count
        gear.questions.refused = [.copyKey]
        await model.copyRecoveryKey()
        try expect(copies.texts.isEmpty && gear.questions.asked.dropFirst(before) == [Ask.copyKey.text],"copied without a yes: \(copies.texts.count), asked \(gear.questions.asked.dropFirst(before))")
        try expect(model.banner?.text == "Face ID did not confirm it. Nothing was copied." && model.desk.page == .password,"the words: \(model.banner?.text ?? "none")")
        gear.questions.refused = []
        await model.copyRecoveryKey(); await model.copyRecoveryKey()
        try expect(copies.texts == [key!,key!] && copies.reach == [.nearbyDevices,.nearbyDevices] && gear.questions.asked.dropFirst(before).filter { $0 == Ask.copyKey.text }.count == 3,"\(copies.texts.count) copies after \(gear.questions.asked.dropFirst(before))")
        // Not from another page
        model.desk.page = .devices; await model.copyRecoveryKey()
        try expect(copies.texts.count == 2,"copied from another page")
    }
    await test("T-463 a Recovery Key is shown at once only right after it was made or changed; opening the page later, Not saved yet, shows it only after a yes") {
        let gear = try Gear(try Sky()), model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); let before = gear.questions.asked.count
        await model.startCloud(); let made = await model.backupPassword()
        try expect(model.desk.page == .password && !model.desk.status.passwordSaved && made != nil,"the new key is not offered")
        try expect(model.desk.key == made && gear.questions.asked.count == before,"the new key is not shown at once")
        model.desk.page = nil; model.desk.page = .password       // Later, and back from Settings: still Not saved yet
        try expect(!model.desk.status.passwordSaved && model.desk.key == nil,"shown again by itself while Not saved yet")
        model.desk.question = .changeKey; await model.answerCloud()
        let changed = await model.backupPassword(), shown = model.desk.key
        try expect(changed != nil && changed != made && shown == changed,"the changed key is not shown at once")
        try expect(gear.questions.asked.dropFirst(before) == [Ask.changeKey.text],"asked \(gear.questions.asked.dropFirst(before))")
        model.desk.question = .changeKey; await model.answerCloud()        // made, and the app locks before the page is looked at
        model.lock(); await model.unlock(); try await until("open again") { model.isOpen }; model.desk.page = .password
        try expect(model.desk.key == nil,"a key made before the lock is shown by itself after it")
    }
    await test("T-465 a face added while the app is open passes Face ID but shows, copies, exports and sets nothing until the next opening") {
        let gear = try Gear(try Sky()), copies = Copies()
        var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }; phone.scratch = { FileManager.default.temporaryDirectory }
        let model = try await keyPage(gear,phone)
        model.add(); let form = model.form!; form.item.title = "Alder"; await model.save(form)
        let face = gear.faces.record?.vault
        gear.faces.now = Data("another face".utf8)
        await model.showRecoveryKey(); try expect(model.desk.key == nil,"shown to the new face")
        try expect(model.banner?.text == "Face ID was changed on this \(Device.name). Nothing was shown. Lock TouchSafe and open it again.","the words: \(model.banner?.text ?? "none")")
        await model.copyRecoveryKey(); try expect(copies.texts.isEmpty,"copied for the new face")
        model.desk.page = nil; model.openExport(); (model.backup.password,model.backup.again) = ("a made-up password 1","a made-up password 1"); await model.makeExport()
        try expect(model.backup.stage == .asking && model.backup.file == nil && model.backup.password == "a made-up password 1","exported for the new face")
        model.closeBackup()
        do { try await gear.service.setPin("246810",for:model.session!); throw Failed(message:"the new face set an Access PIN") } catch let problem as LockProblem { try expect(problem == .newFace,"\(problem)") }
        try expect(await gear.service.pinState() == .off && gear.faces.record?.vault == face,"something was set or trusted")
        // The same face as when it opened: everything as before
        gear.faces.now = face!; model.desk.page = .password
        await model.showRecoveryKey(); try expect(model.desk.key != nil,"the trusted face is refused")
    }
    // Face ID's sheet as on a real iPhone or iPad: the app goes inactive while it asks, so the cover comes and goes. late: the
    // answer arrives while the app is still inactive, and it comes to the front a moment after. Otherwise it is in front again
    // just before the answer. `seen` counts the questions during which the app was covered.
    final class Seen: @unchecked Sendable { var covered = 0 }
    func sheet(_ gear: Gear,_ model: AppModel,late: Bool) -> Seen {
        let seen = Seen()
        gear.questions.around = {
            await MainActor.run { model.moved(to:.inactive); if model.showsCover { seen.covered += 1 } }
            try? await Task.sleep(for:.milliseconds(120))
            if late { Task { try? await Task.sleep(for:.milliseconds(150)); await MainActor.run { model.moved(to:.active) } } }
            else { await MainActor.run { model.moved(to:.active) } }
        }
        return seen
    }
    await test("T-474 a face added while the app is open makes no Recovery Key with Turn On and sees none, without a question; the face of the opening still can") {
        let gear = try Gear(try Sky()), model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        let face = gear.faces.record?.vault, before = gear.questions.asked.count
        gear.faces.now = Data("another face".utf8)
        await model.startCloud()
        try expect(model.desk.problem == "Face ID was changed on this \(Device.name). Nothing was changed. Lock TouchSafe and open it again.","the words: \(model.desk.problem ?? "none")")
        try expect(await model.backupPassword() == nil && !model.desk.status.on && model.desk.key == nil && !model.desk.working,"a key was made or shown for the new face")
        try expect(gear.questions.asked.count == before && gear.faces.record?.vault == face,"asked, or the new face was trusted")
        gear.faces.now = face!; model.desk.problem = nil
        await model.startCloud(); let made = await model.backupPassword()
        try expect(made != nil && model.desk.key == made && model.desk.page == .password && gear.questions.asked.count == before,"the face of the opening is refused: \(model.desk.problem ?? "")")
    }
    await test("T-475 a face added while Turn On or Change Key waits on iCloud, after the first look at the faces, is shown no new Recovery Key; the key is kept") {
        let words = "Face ID was changed on this \(Device.name). Nothing was shown. Lock TouchSafe and open it again."
        let chain = Chain(), gear = try Gear(try Sky(),chain), model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        let face = gear.faces.record?.vault, before = gear.questions.asked.count
        chain.sharing = { gear.faces.now = Data("another face".utf8) }
        await model.startCloud(); chain.sharing = nil
        try expect(chain.shared != nil && model.desk.status.on && model.desk.page == .password,"Turn On did not get as far as the key: \(model.desk.problem ?? "")")
        try expect(model.desk.key == nil && model.desk.problem == words && !model.desk.working,"shown to the new face, or the words: \(model.desk.problem ?? "none")")
        try expect(await model.backupPassword() != nil && gear.questions.asked.count == before && gear.faces.record?.vault == face,"the key was lost, asked, or the new face was trusted")
        // Change Key: its question is answered before the face is added, so only the look right before the key sees it.
        let otherChain = Chain(), other = try Gear(try Sky(),otherChain), changing = try await keyPage(other), old = await changing.backupPassword(), asked = other.questions.asked.count
        otherChain.sharing = { other.faces.now = Data("another face".utf8) }
        changing.desk.question = .changeKey; await changing.answerCloud(); otherChain.sharing = nil
        let made = await changing.backupPassword()
        try expect(changing.desk.key == nil && changing.desk.problem == words,"Change Key showed the new key to the new face: \(changing.desk.problem ?? "none")")
        try expect(made != nil && made != old && other.questions.asked.dropFirst(asked) == [Ask.changeKey.text],"the new key was not kept, or asked \(other.questions.asked.dropFirst(asked))")
    }
    await test("T-466 with Face ID's sheet as on a device, Show Recovery Key keeps the key in view after the yes, whichever comes first, the answer or the app") {
        for late in [false,true] {
            let gear = try Gear(try Sky()), model = try await keyPage(gear), key = await model.backupPassword(), seen = sheet(gear,model,late:late)
            await model.showRecoveryKey()
            try expect(seen.covered == 1 && model.desk.key == key && key != nil && !model.showsCover,"late \(late): not shown after the yes, covered \(seen.covered)")
            try await Task.sleep(for:.milliseconds(400))       // the app comes and goes no more
            try expect(model.desk.key == key && model.desk.page == .password,"late \(late): the key went away by itself")
        }
    }
    await test("T-467 with Face ID's sheet as on a device, Copy puts the shown Recovery Key on the clipboard for nearby devices and leaves it shown") {
        for late in [false,true] {
            let gear = try Gear(try Sky()), copies = Copies()
            var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
            let model = try await keyPage(gear,phone), key = await model.backupPassword(), before = gear.questions.asked.count, seen = sheet(gear,model,late:late)
            await model.showRecoveryKey(); await model.copyRecoveryKey()
            try expect(seen.covered == 2 && gear.questions.asked.dropFirst(before) == [Ask.showKey.text,Ask.copyKey.text],"late \(late): asked \(gear.questions.asked.dropFirst(before)), covered \(seen.covered)")
            try expect(copies.texts == [key!] && copies.reach == [.nearbyDevices],"late \(late): \(copies.texts.count) copies, reach \(copies.reach)")
            try expect(model.banner?.text == "Copied. Gone from the clipboard in 30 seconds.","late \(late): the words \(model.banner?.text ?? "none")")
            try expect(model.desk.key == key,"late \(late): Copy hid the key")
        }
    }
    await test("T-468 with Face ID's sheet as on a device, a Recovery Key made a moment ago is shown at once and copies the same way, and stays shown") {
        for late in [false,true] {
            let gear = try Gear(try Sky()), copies = Copies()
            var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
            let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box),phone:phone)
            await model.start(); model.moved(to:.active); await model.takeStep(); let seen = sheet(gear,model,late:late), before = gear.questions.asked.count
            await model.startCloud(); let made = await model.backupPassword()
            try expect(made != nil && model.desk.page == .password && model.desk.key == made && gear.questions.asked.count == before,"late \(late): the new key is not shown at once")
            await model.copyRecoveryKey()
            try expect(seen.covered == 1 && gear.questions.asked.dropFirst(before) == [Ask.copyKey.text],"late \(late): asked \(gear.questions.asked.dropFirst(before))")
            try expect(copies.texts == [made!] && copies.reach == [.nearbyDevices] && model.desk.key == made,"late \(late): \(copies.texts.count) copies, or Copy hid the new key")
        }
    }
    await test("T-469 with Face ID's sheet as on a device, a refusal shows, copies and hides nothing; the key goes when it is touched, when the page closes and at a lock") {
        let gear = try Gear(try Sky()), copies = Copies()
        var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
        let model = try await keyPage(gear,phone), key = await model.backupPassword(); _ = sheet(gear,model,late:true)
        gear.questions.refused = [.showKey]; await model.showRecoveryKey()
        try expect(model.desk.key == nil && model.banner?.text == "Face ID did not confirm it. Nothing was shown.","shown after a no: \(model.banner?.text ?? "no words")")
        gear.questions.refused = [.copyKey]; await model.copyRecoveryKey()
        try expect(copies.texts.isEmpty && model.banner?.text == "Face ID did not confirm it. Nothing was copied.","copied after a no")
        gear.questions.refused = []; await model.showRecoveryKey(); gear.questions.refused = [.copyKey]; await model.copyRecoveryKey()
        try expect(copies.texts.isEmpty && model.desk.key == key && model.desk.page == .password,"a refused Copy hid the key or copied it")
        model.hideRecoveryKey(); try expect(model.desk.key == nil,"touched, and still shown")
        gear.questions.refused = []; await model.showRecoveryKey(); model.desk.page = nil; model.desk.page = .password
        try expect(model.desk.key == nil,"still shown after the page closed")
        // Covered by something else, it stays under the cover; the cover hides it. Leaving the app locks, and that takes it away.
        await model.showRecoveryKey(); model.moved(to:.inactive)
        try expect(model.showsCover && model.desk.key == key,"the cover alone took it away")
        model.moved(to:.background); try expect(!model.isOpen && model.desk.key == nil,"still there after the lock")
    }
    // The sheet in each order a device may use, played step by step, see DemoFaceSheet. slow and longer bring the app back
    // seconds after the answer, as iPhones with the Dynamic Island do since iOS 18.4; after brings the sheet after the answer.
    let orders: [(String,[DemoFaceSheet.Step])] = ["first","late","slow","after"].map { ($0,DemoFaceSheet.steps($0)!) }
        + [("longer",[.scene(.inactive),.wait(0.3),.answer,.wait(4.5),.scene(.active)])]
    // `left`: how often the app still comes or goes for the questions asked so far. 0: all of the sheet has played.
    @MainActor final class Played { var left = 0 }
    @discardableResult func play(_ steps: [DemoFaceSheet.Step],_ gear: Gear,_ model: AppModel) -> Played {
        let played = Played(), scenes = steps.filter { if case .scene = $0 { return true } else { return false } }.count
        gear.questions.around = { await MainActor.run { played.left += scenes }; await DemoFaceSheet.play(steps) { model.moved(to:$0); played.left -= 1 } }
        return played
    }
    await test("T-505 with Face ID's sheet in every order a device may use, Show Recovery Key shows the key after the yes, and it stays") {
        DemoFaceSheet.pace = 0.2; defer { DemoFaceSheet.pace = 1 }     // the order counts here, T-502 plays the time as on a device
        for (name,steps) in orders {
            let gear = try Gear(try Sky()), model = try await keyPage(gear), key = await model.backupPassword()
            let played = play(steps,gear,model); await model.showRecoveryKey()
            // A sheet that comes only after the answer covers the app for a moment, and no other does.
            try expect(key != nil && model.desk.key == key && (!model.showsCover || name == "after" && played.left > 0),"\(name): not shown after the yes: \(model.banner?.text ?? "no words")")
            try await until("\(name): the rest of the sheet") { played.left == 0 }
            try expect(model.desk.key == key && !model.showsCover && model.desk.page == .password,"\(name): the key went away")
        }
    }
    await test("T-506 with Face ID's sheet in every order, after Change Recovery Key the new key is shown, and Copy puts it on the clipboard for nearby devices") {
        DemoFaceSheet.pace = 0.2; defer { DemoFaceSheet.pace = 1 }     // the order counts here, T-502 plays the time as on a device
        for (name,steps) in orders {
            let gear = try Gear(try Sky()), copies = Copies()
            var phone = PhoneActions(); phone.copy = { copies.texts.append($0); copies.reach.append($1) }
            let model = try await keyPage(gear,phone), old = await model.backupPassword(), before = gear.questions.asked.count
            let played = play(steps,gear,model)
            model.desk.question = .changeKey; await model.answerCloud()
            let made = await model.backupPassword()
            try expect(made != nil && made != old && model.desk.key == made,"\(name): the new key is not shown: \(model.desk.problem ?? "")")
            try await until("\(name): in front again after the sheet of the change") { played.left == 0 && !model.showsCover }
            await model.copyRecoveryKey()
            try expect(copies.texts == [made!] && copies.reach == [.nearbyDevices],"\(name): \(copies.texts.count) copies, reach \(copies.reach): \(model.banner?.text ?? "no words")")
            try expect(model.banner?.text == "Copied. Gone from the clipboard in 30 seconds." && model.desk.key == made,"\(name): the words \(model.banner?.text ?? "none"), or Copy hid the key")
            try expect(gear.questions.asked.dropFirst(before) == [Ask.changeKey.text,Ask.copyKey.text],"\(name): asked \(gear.questions.asked.dropFirst(before))")
        }
    }
    await test("T-39 T-91iCloud is offered once, shows its password, and says Not saved yet until it is kept elsewhere") {
        UserDefaults.standard.removeObject(forKey:"cloudOffered")
        let sky = try Sky(), chain = Chain(), model = await app(try Gear(sky,chain)), desk = model.desk
        // A new vault offers the Access PIN first, and iCloud when that closes.
        try await until("the offer of the Access PIN") { desk.page == .pin }; model.closePin()
        try await until("the offer") { desk.page == .connect }; try expect(!desk.status.on && sky.names().isEmpty,"it began by itself")
        desk.page = nil; model.lock(); await model.takeStep(); try await Task.sleep(for:.milliseconds(60)); try expect(model.isOpen,"it does not open: \(model.phase)"); if desk.page == .pin { model.closePin(); try await Task.sleep(for:.milliseconds(60)) }; try expect(desk.page == nil,"it is offered at every start")      // a vault that has nothing yet is new at every start, so the Access PIN is offered again
        desk.page = .connect; await model.startCloud(); try expect(desk.page == .password && desk.status.on && !desk.status.passwordSaved && desk.problem == nil,"the password is not shown: \(desk.problem ?? "")")
        try await until("the first visit") { desk.status.on && !desk.status.unsent }; try expect(!desk.status.passwordSaved,"it says saved")
        let password = await model.backupPassword(); try expect(password == chain.shared?.password,"another password")
        model.lock(); try expect(desk.page == nil && !desk.status.on && desk.devices.isEmpty,"something of it stays after the lock"); await model.unlock()
        try await until("its state again") { desk.status.on }; try expect(!desk.status.passwordSaved,"it was never confirmed")
        await model.passwordIsSaved(); try await until("saved") { desk.status.passwordSaved }
    }
    await test("T-40 T-91 a new device without the Keychain opens everything with the typed password, and changes appear on both") {
        let sky = try Sky(), first = try Gear(sky), model = await app(first); await model.startCloud()
        let password = try await { () async throws -> String in guard let it = await model.backupPassword() else { throw Failed(message:"no password") }; return it }()
        model.add(); let form = model.form!; form.item.title = "Alder"; await model.save(form)
        try await until("the card in iCloud") { !model.desk.status.unsent && sky.names().count >= 1 }
        let other = await app(try Gear(sky)); await other.connect(password:"wrong"); try expect(other.desk.problem != nil && !other.desk.status.on,"a wrong password connects")
        await other.connect(password:" "+password.lowercased()+" "); try expect(other.desk.problem == nil,other.desk.problem ?? ""); try await until("the card here") { other.items.map(\.title) == ["Alder"] }
        try await until("its state") { other.desk.status.on && other.desk.status.passwordSaved }
        other.add(); let second = other.form!; second.item.title = "Birch"; await other.save(second)
        try await until("the new card on the first one") { if model.items.count < 2 { model.watchCloud() }; return model.items.count == 2 }
        other.desk.question = .off; await other.answerCloud(); try expect(!other.desk.status.on && other.items.count == 2,"turning it off loses something")
    }
    await test("T-91 a look at iCloud that began before a save does not put the old list back") {
        let gate = LateGate(), gear = try Gear(try Sky()), model = AppModel(Services(vault:LateVault(gate),pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); await model.unlock(); try await until("open") { model.isOpen }; try await Task.sleep(for:.milliseconds(50)); model.desk.page = nil
        let count = model.items.count
        await gate.close(); model.watchCloud(); for _ in 0..<400 where await !gate.isWaiting { try await Task.sleep(for:.milliseconds(5)) }
        try expect(await gate.isWaiting,"it does not look")
        model.add(); let form = model.form!; form.item.title = "Birch"; await model.save(form); let id = model.path.last
        try expect(model.items.count == count+1 && model.item(id!) != nil,"not saved")
        await gate.open(); try await Task.sleep(for:.milliseconds(100))
        try expect(model.items.count == count+1 && model.item(id!)?.title == "Birch","the old list came back, and the new card is out of sight")
    }
    await test("T-91 T-175 what the camera saves reaches the other device with its pictures, and what is deleted there is in the Trash here") {
        let (_,all) = try await pair(), one = await app(all[0]), two = await app(all[1])
        try await until("both open") { one.isOpen && two.isOpen && one.desk.status.on && two.desk.status.on }
        // Both sides as the camera hands them over, read and compared.
        @MainActor func save(_ kind: Kind,in model: AppModel) async throws -> Item {
            let pages = try DemoPictures.pages(kind), before = Set(model.items.map(\.id)); model.add(kind); let form = model.form!
            for (i,page) in pages.enumerated() { let done = await model.take(Scanned(jpeg:page,side:i == 0 ? .front : .back),into:form); try expect(done,form.problem ?? "not taken") }
            for _ in 0..<3000 where form.isLooking { try await Task.sleep(for:.milliseconds(10)) }
            await model.save(form); await model.confirm(form.unchecked,in:form)
            guard model.form == nil, let item = model.items.first(where:{ !before.contains($0.id) }) else { throw Failed(message:"\(kind) not saved: \(form.problem ?? "") \(form.unchecked)") }
            return item
        }
        let card = try await save(.card,in:one)
        try await until("the card on the other device") { two.watchCloud(); return two.items.contains { $0.id == card.id } }
        guard let there = two.item(card.id) else { return }
        try expect(there.fields == card.fields && there.photos.map(\.side) == [.front,.back],"\(there)")
        for photo in there.photos {
            var small: CGImage?
            for _ in 0..<400 where small == nil { two.watchCloud(); small = await two.loadPreview(photo.id,Previews.row); if small == nil { try await Task.sleep(for:.milliseconds(10)) } }
            try expect(small != nil,"the \(photo.side) picture cannot be seen there")
        }
        // Locked at once after saving: it still goes out. The other one is locked while it arrives.
        let passport = try await save(.passport,in:two); two.lock(); one.watchCloud(); one.lock(); await one.unlock(); await two.unlock()
        try await until("the passport after both locks") { one.watchCloud(); two.watchCloud(); return one.items.contains { $0.id == passport.id } && two.items.contains { $0.id == passport.id } }
        one.askDelete(one.item(passport.id)!); await one.answerTrash()
        try await until("in the Trash of the other one") { two.watchCloud(); return two.bin.trash[passport.id] != nil && !two.items.contains { $0.id == passport.id } }
        let picture = await two.loadPreview(passport.photos[0].id,Previews.row); try expect(picture != nil,"no picture in its Trash")
        await two.putBack(two.bin.trash[passport.id]!)
        try await until("back on the first one") { one.watchCloud(); return one.items.contains { $0.id == passport.id } && one.bin.trash.isEmpty }
        try expect(one.item(passport.id)?.fields == passport.fields && one.item(passport.id)?.photos.count == 1,"it came back with less")
    }
    await test("T-118 T-142 a choice and an import are sent at once, and not only at the next visit") {
        let (_,all) = try await pair()
        _ = try await all[0].visit.save(demoCard("Alder"),adding:[]); await settle(all)
        // Changed apart
        for (gear,title) in zip(all,["One","Two"]) { var item = await gear.visit.items()[0]; item.title = title; _ = try await gear.visit.save(item,adding:[]) }
        let one = await app(all[0]), two = await app(all[1])
        try await until("the question on both") { one.watchCloud(); two.watchCloud(); return one.items.first?.question != nil && two.items.first?.question != nil }
        // From here on the first device never looks by itself, so whatever arrives on the second one was sent at once.
        try await Task.sleep(for:.seconds(1.5))
        let question = one.items[0].question!; one.openChoice(question.item); one.choice.picks.text = question.texts[0].mark; await one.finishChoice(question)
        try expect(one.items.first?.question == nil,"it was not decided")
        try await until("the choice on the other device") { two.watchCloud(); return two.items.count == 1 && two.items[0].question == nil && two.items[0].title == one.items[0].title }
        // A file from somewhere else
        let source = try DemoDevice(), visit = try await source.visit(), file = try scratchFolder().appendingPathComponent("other.touchsafe"), password = "a file for the test 7"
        _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("front")]); _ = try await visit.export(to:file,password:password) { _ in true }
        try await Task.sleep(for:.seconds(1.5))
        one.openImport(); await one.chooseImport(.success(file)); one.backup.password = password; await one.runImport()
        try expect(one.items.contains { $0.title == "Birch" },one.backup.problem ?? "it did not come in")
        try await until("the import on the other device") { two.watchCloud(); return two.items.contains { $0.title == "Birch" } }
    }
    await test("T-35 the door asks for the Recovery Key, takes a second try, and forgets it at a lock") {
        let (_,all) = try await pair(1), one = all[0]; _ = try await one.visit.save(demoCard("Alder"),adding:[]); one.faces.now = Data("two".utf8)
        let model = AppModel(Services(vault:one.service,pictures:ImagePictureCleaner(),cloud:one.box)); await model.start(); await model.unlock()
        try expect(model.asksBackupPassword && model.showsLock && model.items.isEmpty,"it is open"); try await refuses("a wrong password") { try await model.prove("wrong") }
        model.lock(); try expect(!model.asksBackupPassword,"the vault waits behind the lock"); try await refuses("after the lock") { try await model.prove(secret.password) }
        await model.unlock(); try await model.prove(secret.password); try expect(model.isOpen && model.items.count == 1,"it stays closed")
    }
    await test("T-93 T-91 what turns up between the page and the touch is connected, and nobody is asked about other devices") {
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let sky = try Sky(), chain = Chain(), page = await app(try Gear(sky,chain)), typed = await app(try Gear(sky)); page.desk.page = .connect; typed.desk.page = .connect
        // Both pages say that there is nothing. Then another device begins.
        for model in [page,typed] { for await each in model.searchCloud() where each != .looking { try expect(each == .nothing,"\(each)"); break } }
        let first = try Gear(sky,chain); try await first.open(); _ = try await first.visit.connect(secret); _ = try await first.visit.save(demoCard("Alder"),adding:[]); await first.sync()
        await page.startCloud(); try expect(page.desk.page == nil && page.desk.problem == nil && chain.all.count == 1,"it made a password of its own"); try await until("the card") { page.items.map(\.title) == ["Alder"] }
        // Without the Keychain the page goes on to the password. Nothing was made and nothing was turned on.
        await typed.startCloud(); try expect(typed.desk.page == .connect && typed.desk.problem == nil && !typed.desk.status.on,"it did something without the password")
        // The card is there before that device has written its own file.
        for await each in typed.searchCloud() where each != .needsPassword(1) { try expect(each == .needsPassword(2),"\(each)"); break }
        await typed.connect(password:secret.password); try await until("the card there") { typed.items.map(\.title) == ["Alder"] }
        let files = sky.names().filter { CloudName.device(in:$0) != nil }; try expect(files.count == 3,"\(files.count) devices")
        // Only the password is there, and the files are late.
        let empty = try Sky(), early = Chain(); _ = early.keys.share(secret); let third = try Gear(empty,early); let found = try await third.box.turnOn(); try expect(found.map { $0.secret == secret && !$0.made } ?? false,"it did not take the password that is there")
    }
    await test("T-93 T-156 two devices that each made a password end with the older one, with everything of both, in both orders") {
        for olderFirst in [true,false] { for types in [true,false] {
            let what = "older first: \(olderFirst), typed: \(types)", sky = try Sky(), chains = [Chain(),Chain(),Chain()], gears = try chains.map { try Gear(sky,$0) }
            // Both look before the other has sent anything.
            var made: [CloudSecret] = []
            for gear in gears.prefix(2) { try await gear.open(); let turned = try await gear.box.turnOn(); guard let turned, turned.made else { throw Failed(message:"\(what): not a new one") }; made.append(turned.secret); try await Task.sleep(for:.milliseconds(3)) }
            let (old,new) = (gears[0],gears[1]); try expect(CloudFile.isOlder(made[0].salt,than:made[1].salt),"\(what): the time is not in it")
            for (n,gear) in gears.prefix(2).enumerated() { _ = try await gear.visit.connect(made[n]); _ = try await gear.visit.save(demoCard(n == 0 ? "Alder" : "Birch"),adding:[demoPhoto("p\(n)")]) }
            // A third one belongs to the newer password.
            let third = gears[2]; let order = olderFirst ? [old,new] : [new,old]
            await order[0].sync(); if !olderFirst { try await third.open(); _ = try await third.visit.connect(made[1]); await third.sync() }; await order[1].sync(); await order[0].sync()
            let before = sky.names(), (one,two) = (await old.visit.cloud(),await new.visit.cloud())
            try expect(one.older == nil && one.problem == CloudWords.split,"\(what): the older side: \(one)"); try expect(two.older == OlderPassword(own:made[1].salt) && two.problem == CloudWords.older,"\(what): the newer side: \(two)")
            for gear in order { for _ in 0..<2 { await gear.sync() } }
            try expect(sky.names() == before && sky.photos().count == 2,"\(what): something was erased or added"); var lists = (await old.visit.items().count,await new.visit.items().count); try expect(lists == (1,1),"\(what): \(lists)")
            let own = two.older!.own; try await refuses("\(what): its own password counts as the other one") { _ = try await new.box.join(password:made[1].password,own) }; try await refuses("\(what): it takes its own from the Keychain") { _ = try await new.box.join(password:nil,own) }
            if !types { for chain in chains { _ = chain.keys.share(made[0]); _ = chain.keys.share(made[1]) }; let here = await new.visit.cloud(); try expect(here.older?.isHere == true,"\(what): the password came and nothing is offered") }
            for gear in olderFirst ? [new] : [new,third] { if gear === third { await gear.sync() }; _ = try await gear.visit.connect(try await gear.box.join(password:types ? made[0].password : nil,own)); await gear.sync() }
            let all = olderFirst ? [old,new] : [old,new,third]; await settle(all)
            for gear in all {
                let (password,titles,status) = (await gear.visit.backupPassword(),await gear.visit.items().map(\.title).sorted(),await gear.visit.cloud())
                try expect(password == made[0].password && titles == ["Alder","Birch"] && gear.ids.count == 2,"\(what): \(titles), \(gear.ids.count) pictures"); try expect(status.older == nil && status.problem == nil,"\(what): \(status)")
                try expect(try gear.device.saved().own.counting.isEmpty,"\(what): it keeps a password that nothing needs")
            }
            for name in sky.names() where CloudName.photo(in:name) == nil { let data = try Data(contentsOf:sky.url.appendingPathComponent(name)); try expect(CloudFile.salt(of:data) == made[0].salt,"\(what): \(name) still has the newer password") }
            lists = (await old.visit.copies().count,await new.visit.copies().count); try expect(lists == (1,1),"\(what): daily copies \(lists)")
        } }
    }
    await test("T-93 the app offers to connect when the older password has arrived, and the older side offers nothing") {
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let sky = try Sky(), chain = Chain(), old = try Gear(sky), model = await app(try Gear(sky,chain)); try await old.open()
        let turned = try await old.box.turnOn(), first = turned!.secret; await model.startCloud(); try expect(model.desk.page == .password,"no password of its own"); model.desk.page = nil
        _ = try await old.visit.connect(first); _ = try await old.visit.save(demoCard("Alder"),adding:[]); await old.sync()
        try await until("the line about the other device") { model.watchCloud(); return model.desk.status.older != nil }; try expect(model.desk.page == nil && model.desk.status.problem == CloudWords.older,"it asks before it can connect")
        _ = chain.keys.share(first); try await until("the offer") { model.watchCloud(); return model.desk.page == .connect }
        for await each in model.searchCloud() { try expect(each == .ready(1),"\(each)"); break }
        await model.connect(password:nil); try expect(model.desk.page == nil && model.desk.problem == nil,model.desk.problem ?? "the page stays"); try await until("the card") { model.items.map(\.title) == ["Alder"] && model.desk.status.older == nil }
        let password = await model.backupPassword(); try expect(password == first.password && !model.desk.status.passwordSaved,"it does not ask to keep the older one")
    }

    // What a newer version wrote, see Design/FORMAT.md
    await test("T-194 an item of a newer kind and a field of a newer version go through iCloud, a combination, a choice, the Trash, a daily copy, an export and an import unchanged") {
        let (sky,all) = try await pair(), (a,b) = (all[0],all[1]), id = UUID()
        let strange = JSON.object(["deep":.list([.int(Int.max),.real(0.5),.bool(true),.null,.text("é\u{1F4B3}")])])
        let voucher: [String:JSON] = ["kind":.text("voucher"),"title":.text("Spa Day"),"fields":.object(["barcode":.text("0000 1111")]),"later":strange]
        _ = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("front")]); await settle(all)
        // As a newer version on the first device saves it: new marks that have seen everything before them
        var json = try a.device.json()
        func stamp(_ change: JSON) -> JSON {
            let device = json[["device"]]!, count = (json[["seen"]]!.fields!.values.compactMap(\.number).max() ?? 0)+1
            json[["seen",device.string!]] = .int(count)
            var next = change; next[["device"]] = device; next[["count"]] = .int(count); next[["seen"]] = json[["seen"]]!; next[["left"]] = nil
            return next
        }
        var card = json[["items",0]]!, text = card[["text",0]]!, state = card[["photos",0,"state",0]]!
        text[["value","fields","badge"]] = .text("Gold"); text[["value","later"]] = strange; card[["text"]] = .list([stamp(text)])
        state[["value","later"]] = strange; card[["photos",0,"state"]] = .list([stamp(state)])
        var other = card; other[["id"]] = .id(id); other[["photos"]] = .list([])
        text[["value"]] = .object(voucher); other[["text"]] = .list([stamp(text)]); other[["place"]] = .list([stamp(card[["place",0]]!)])
        json[["items"]] = .list([card,other])
        try a.device.put(json); try await a.open(); await settle(all)

        // Whether the parts that this version does not know are there, as they were written
        let badge = JSON.text("Gold")
        func kept(_ body: JSON,_ what: String) throws {
            let items = body[["items"]]!.items!, cards = items.filter { $0[["id"]] == card[["id"]] }, newer = items.filter { $0[["id"]] == .id(id) }
            try expect(newer.count == 1 && newer[0][["text"]]!.items!.allSatisfy { $0[["value"]] == .object(voucher) },"\(what): the item of a newer kind")
            try expect(cards.count == 1 && cards[0][["text"]]!.items!.allSatisfy { $0[["value","fields","badge"]] == badge && $0[["value","later"]] == strange },"\(what): the field of a newer version")
            try expect(cards[0][["photos",0,"state"]]!.items!.allSatisfy { $0[["value","later"]] == strange },"\(what): the photo")
        }
        func cloudFile(_ name: String) throws -> JSON {
            guard case .json(let json) = CloudFile.open(try Data(contentsOf:sky.url.appendingPathComponent(name)),key:secret.key) else { throw Failed(message:"\(name) does not open") }
            return json
        }
        try kept(a.device.json(),"the first vault"); try kept(b.device.json(),"the second vault"); try kept(cloudFile(a.name),"the iCloud file"); try kept(cloudFile(b.name),"the other iCloud file")
        let copies = sky.names().filter { CloudName.copy(in:$0) != nil }
        try expect(!copies.isEmpty,"no daily copy"); for copy in copies { try kept(cloudFile(copy),copy) }
        let shownCopy = try await b.visit.items(in:b.visit.copies()[0])
        try expect(shownCopy.contains { $0.id == id && $0.newer },"the daily copy does not show it as newer")

        // Changed apart on both, chosen on one: every version and the choice keep the field.
        var first = await a.visit.items().first { !$0.newer }!, second = await b.visit.items().first { !$0.newer }!
        first.title = "Alder Gold"; second.fields[.phone] = "555 0100"
        _ = try await a.visit.save(first,adding:[]); _ = try await b.visit.save(second,adding:[]); await settle(all)
        let question = await b.visit.items().first { !$0.newer }!.question
        try expect(question?.texts.count == 2,"no question: \(String(describing:question))")
        try kept(a.device.json(),"apart"); try kept(b.device.json(),"apart, there")
        _ = try await b.visit.choose(question!,.keep(text:question!.texts.first { $0.item.title == "Alder" }!.mark,photos:Set(question!.photos.map(\.info.id))))
        await settle(all)
        try kept(a.device.json(),"after the choice")
        let aside = try a.device.saved().items.filter { $0.id != id && $0.id.uuidString != card[["id"]]!.string && !$0.words.isEmpty }
        try expect(aside.count == 1 && aside[0].words.allSatisfy { $0.value["fields"]?.fields?["badge"] == badge && $0.value["later"] == strange },"the text that was not chosen lost the field")

        // The Trash, and the top of this device's own file in iCloud
        let listed = await a.visit.items().first { !$0.newer }!
        _ = try await a.visit.change(.delete(listed))
        let thing = await a.visit.trash().items.first { $0.id == listed.id }!
        _ = try await a.visit.change(.putBack(thing)); await settle(all)
        try kept(a.device.json(),"after the Trash"); try kept(b.device.json(),"after the Trash, there")
        var own = try cloudFile(a.name); own[["laterTop"]] = strange
        try CloudFile.seal(own,secret).write(to:sky.url.appendingPathComponent(a.name))
        var renamed = await a.visit.items().first { !$0.newer }!; renamed.title = "Alder Again"
        _ = try await a.visit.save(renamed,adding:[]); await settle(all)
        let after = try cloudFile(a.name)
        try expect(after[["laterTop"]] == strange && after[["items"]]!.items!.contains { $0[["text",0,"value","title"]] == .text("Alder Again") },"the top of the file lost a key, or it was not written")
        try expect(after[["format"]] == .int(1) && after[["reader"]] == .int(1),"the file has no numbers")

        // An export, into a new device
        let file = try scratchFolder().appendingPathComponent("all.touchsafe")
        _ = try await a.visit.export(to:file,password:exportPassword) { _ in true }
        let fresh = try DemoDevice(), visit = try await fresh.visit()
        let contents = try await Task.detached { try ExportSource(file).open(exportPassword) { _ in true } }.value
        _ = try await visit.importing(contents) { _ in true }
        let brought = try fresh.saved()
        try expect(brought.record(id)?.words.map(\.value) == [voucher] && brought.items.contains { $0.words.first?.value["fields"]?.fields?["badge"] == badge && $0.words.first?.value["later"] == strange },"the import lost something")
    }
    await test("T-195 an iCloud file that needs a newer reader is left alone, and nothing of it is combined") {
        let (sky,all) = try await pair(), (a,b) = (all[0],all[1])
        _ = try await b.visit.save(demoCard("Birch"),adding:[demoPhoto("birch")]); await settle(all)
        let url = sky.url.appendingPathComponent(try b.name)
        guard case .json(var json) = CloudFile.open(try Data(contentsOf:url),key:secret.key) else { throw Failed(message:"the file does not open") }
        json[["reader"]] = .int(2); json[["items",0,"text",0,"value","title"]] = .text("Only for a newer version")
        let newer = try CloudFile.seal(json,secret); try newer.write(to:url)
        let photos = sky.photos(), ids = a.ids
        _ = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); await settle([a])
        let status = await a.visit.cloud(), titles = await a.visit.items().map(\.title)
        try expect(status.needsUpdate && status.problem == CloudWords.newer,"\(status)")
        try expect(try Data(contentsOf:url) == newer,"the file was written")
        try expect(sky.photos().isSuperset(of:photos) && a.ids.isSuperset(of:ids) && titles.sorted() == ["Alder","Birch"],"something was erased or combined: \(titles)")
    }

    // Start Over, see "Starting over" in Design/PHOTOS.md
    await test("T-400 a Start Over without the Recovery Key sets aside the files of two other devices byte for byte, and the items here go into a new iCloud with a new Recovery Key") {
        let s = try await Lost.make(), (sky,new,made) = (s.sky,s.new,s.made)
        try s.untouched("right after")
        let top = try files(sky).filter { !$0.key.hasPrefix(CloudName.asidePrefix) }, own = try new.name
        try expect(Set(top.keys.filter { CloudName.device(in:$0) != nil }) == [own],"device files in the new iCloud: \(top.keys.sorted())")
        guard case .json(let json) = CloudFile.open(top[own]!,key:made.key) else { throw Failed(message:"its file does not open with the new Recovery Key") }
        try expect(try News(json).body.list.map(\.title) == ["Cedar"],"its items are not in its file")
        try expect(sky.photos() == new.ids && new.ids.count == 1,"its picture is not in the new iCloud")
        try expect(top.filter { CloudName.copy(in:$0.key) != nil }.allSatisfy { CloudFile.salt(of:$0.value) == made.salt },"a daily copy has another Recovery Key")
        try expect(CloudFile.isOlder(secret.salt,than:made.salt),"not a new Recovery Key")
        let (password,status) = (await new.visit.backupPassword(),await new.visit.cloud())
        try expect(password == made.password && status.on && !status.passwordSaved && status.problem == nil && !status.unsent && !status.leftBehind,"\(status)")
        // Nothing was erased anywhere.
        for each in s.old { let count = await each.visit.items().count; try expect(each.ids.count == 2 && count == 2,"a device of the old Recovery Key lost something") }
        // A device that comes later sees only the new iCloud.
        let third = try Gear(sky); try await third.open()
        for await each in third.box.search(nil) where each != .looking { try expect(each == .needsPassword(1),"\(each)"); break }
        _ = try await third.visit.connect(try await third.box.join(password:made.password,nil)); await settle([third,new])
        let titles = await third.visit.items().map(\.title); try expect(titles == ["Cedar"] && third.ids == new.ids,"the third device: \(titles)")
        try s.untouched("after a third device came")
    }
    await test("T-401 a device whose Recovery Key was set aside notices the new one, asks, and writes and erases nothing until it connects with it") {
        let s = try await Lost.make(), (sky,old,new,made) = (s.sky,s.old,s.new,s.made)
        _ = try await old[0].visit.save(demoCard("Dogwood"),adding:[demoPhoto("dogwood")])
        let (before,ids) = (try files(sky),old[0].ids)
        await old[0].sync(); await old[0].sync()
        var status = await old[0].visit.cloud()
        try expect(status.leftBehind && status.older == OlderPassword(own:secret.salt) && status.problem == CloudWords.behind && status.unsent,"\(status)")
        let after = try files(sky); try expect(after == before && old[0].ids == ids && ids.count == 3,"it wrote or erased something")
        let news = await old[0].visit.cloudHasNews(); try expect(!news,"it keeps looking")
        // Its page counts only the new Recovery Key. The old one is refused, typed or from iCloud Keychain.
        for await each in old[0].box.search(secret.salt) where each != .looking { try expect(each == .needsPassword(1),"\(each)"); break }
        try await refuses("the old Recovery Key, typed") { _ = try await old[0].box.join(password:secret.password,secret.salt) }
        try await refuses("the old Recovery Key, from iCloud Keychain") { _ = try await old[0].box.join(password:nil,secret.salt) }
        // Once the new one is in iCloud Keychain, one touch is enough.
        _ = s.chain.keys.share(made); await old[1].sync(); status = await old[1].visit.cloud()
        try expect(status.leftBehind && status.older?.isHere == true,"\(status)")
        for await each in old[1].box.search(secret.salt) where each != .looking { try expect(each == .ready(1),"\(each)"); break }
        _ = try await old[0].visit.connect(try await old[0].box.join(password:made.password,secret.salt))
        _ = try await old[1].visit.connect(try await old[1].box.join(password:nil,secret.salt))
        let all = [new]+old; await settle(all,4)
        for each in all {
            let (titles,status,password) = (await each.visit.items().map(\.title).sorted(),await each.visit.cloud(),await each.visit.backupPassword())
            try expect(titles == ["Alder","Birch","Cedar","Dogwood"] && each.ids.count == 4,"\(titles), \(each.ids.count) pictures")
            try expect(!status.leftBehind && status.older == nil && status.problem == nil && password == made.password,"\(status)")
        }
        for (name,data) in try files(sky) where !name.hasPrefix(CloudName.asidePrefix) && CloudName.photo(in:name) == nil { try expect(CloudFile.salt(of:data) == made.salt,"\(name) has the old Recovery Key") }
        try s.untouched("after both connected")
    }
    await test("T-402 a picture that was set aside survives Delete for Good on every device, before and after they connect again") {
        let s = try await Lost.make(), (sky,old,new,made) = (s.sky,s.old,s.new,s.made)
        // While it is behind, Delete for Good works on that device only. Nothing in iCloud changes.
        let birch = await old[1].visit.items().first { $0.title == "Birch" }!
        _ = try await old[1].visit.change(.delete(birch)); _ = try await old[1].visit.change(.forGood(await old[1].visit.trash().things[0]))
        let before = try files(sky); await old[1].sync(); await old[1].sync()
        let after = try files(sky); try expect(after == before,"Delete for Good reached iCloud while it was behind")
        // The pictures of the old iCloud come into the new one with a device that connects. Delete for Good there, and on
        // the device that comes last, leaves the ones that were set aside alone.
        _ = try await old[0].visit.connect(try await old[0].box.join(password:made.password,secret.salt)); await settle([old[0],new],4)
        let alder = await new.visit.items().first { $0.title == "Alder" }!, picture = alder.photos[0].id
        try expect(sky.photos().contains(picture),"the picture did not come into the new iCloud")
        _ = try await new.visit.change(.delete(alder)); _ = try await new.visit.change(.forGood(await new.visit.trash().things.first { $0.id == alder.id }!)); await settle([new,old[0]],4)
        try expect(!sky.photos().contains(picture) && !new.ids.contains(picture) && !old[0].ids.contains(picture),"Delete for Good did not erase it in the new iCloud")
        _ = try await old[1].visit.connect(try await old[1].box.join(password:made.password,secret.salt)); await settle([old[1],old[0],new],4)
        try expect(!sky.photos().contains(birch.photos[0].id) && old.allSatisfy { !$0.ids.contains(birch.photos[0].id) },"the Delete for Good of the device that came last did not arrive")
        try s.untouched("after Delete for Good on every device")
    }
    await test("T-403 Start Over asks Face ID or Touch ID first, and without it nothing is set aside or made") {
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let sky = try Sky(), old = try Gear(sky); try await old.open(); _ = try await old.visit.connect(secret); _ = try await old.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); await old.sync()
        let gear = try Gear(sky); gear.refuses.on = true
        let model = await app(gear), before = try files(sky); model.moved(to:.active)      // in front, as when somebody touches Start Over
        model.desk.page = .connect; model.desk.question = .startOver; await model.answerCloud()
        let (after,none) = (try files(sky),await model.backupPassword())
        try expect(model.desk.problem != nil && !model.desk.status.on && model.desk.page != .password && after == before && none == nil,"it went on without Face ID: \(model.desk.problem ?? "nothing said")")
        gear.refuses.on = false; model.desk.question = .startOver; await model.answerCloud()
        let made = await model.backupPassword()
        try expect(model.desk.problem == nil && model.desk.page == .password && model.desk.status.on && !model.desk.status.passwordSaved && made != nil && made != secret.password,model.desk.problem ?? "no new Recovery Key")
        try expect(try FileManager.default.contentsOfDirectory(atPath:sky.url.path).contains { $0.hasPrefix(CloudName.asidePrefix) },"nothing was set aside")
    }
    // Two devices with the old Recovery Key, a picture and a daily copy each, and a new one with an item of its own and no key.
    @MainActor func before(_ count: Int = 2) async throws -> (sky: Sky,old: [Gear],new: Gear,tops: [String]) {
        let sky = try Sky(), chain = Chain(), old = try (0..<count).map { _ in try Gear(sky,chain) }
        for (n,each) in old.enumerated() { try await each.open(); _ = try await each.visit.connect(secret); _ = try await each.visit.save(demoCard(["Alder","Birch"][n]),adding:[demoPhoto("half\(n)")]) }
        await settle(old)
        let new = try Gear(sky); try await new.open(); _ = try await new.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")])
        return (sky,old,new,try FileManager.default.contentsOfDirectory(atPath:sky.url.path).sorted { ($0.hasPrefix("TouchSafe-") ? 0 : 1,$0) < ($1.hasPrefix("TouchSafe-") ? 0 : 1,$1) })
    }
    // Start Over again, and every device comes together with the new key. Nothing of what was there before is lost.
    @MainActor func finishes(_ when: String,_ sky: Sky,_ old: [Gear],_ new: Gear,_ was: [String:Data],_ made: CloudSecret,_ titles: [String] = ["Alder","Birch","Cedar"]) async throws {
        _ = try await new.visit.startedOver(made); await new.sync()
        let kept = Set(try files(sky).values)
        try expect(was.values.allSatisfy(kept.contains),"\(when): a file of before is gone")
        for each in old {
            await each.sync(); let status = await each.visit.cloud(); try expect(status.leftBehind,"\(when): a device of the old key did not notice: \(status)")
            _ = try await each.visit.connect(try await each.box.join(password:made.password,secret.salt))
        }
        let all = [new]+old; await settle(all,4)
        for each in all {
            let (list,status) = (await each.visit.items().map(\.title).sorted(),await each.visit.cloud())
            try expect(list == titles && status.problem == nil && !status.leftBehind && each.ids.count == titles.count,"\(when): \(list), \(status), \(each.ids.count) pictures")
        }
    }
    await test("T-653 a Start Over that cannot set everything aside puts it all back: the folder is byte for byte as before, the other devices go on with the old Recovery Key, no new one is made, and Start Over again works") {
        for at in ["the first","a middle","the last"] {
            let (sky,old,new,tops) = try await before(); try expect(tops.count == 4,"at the top: \(tops)")         // two devices, History, Photos
            let fails = tops[at == "the first" ? 0 : at == "a middle" ? 2 : 3], was = try files(sky), names = sky.names()
            nonisolated(unsafe) var order: [String] = []
            sky.moves = { from,_ in order.append(from); return from != fails }
            do { _ = try await new.box.startOver(); throw Failed(message:"\(at): it went on") } catch let problem as Problem { try expect(problem.localizedDescription == CloudWords.notAside,"\(at): \(problem.localizedDescription)") }
            let there = try FileManager.default.contentsOfDirectory(atPath:sky.url.path), now = try files(sky)
            try expect(now == was && sky.names() == names && there.count == tops.count && !there.contains { $0.hasPrefix(CloudName.asidePrefix) },"\(at): not as before: \(there)")
            // Nothing more was tried after the failure, and the last one moved came back first.
            let forward = Array(tops.prefix(while:{ $0 != fails }))+[fails]
            try expect(Array(order.prefix(forward.count)) == forward && order.dropFirst(forward.count).map { String($0.split(separator:"/")[1]) } == forward.dropLast().reversed(),"\(at): moved \(order)")
            // The devices of the old key notice nothing and go on together. This one still finds what it cannot open.
            sky.moves = nil; try await sky.listed()
            _ = try await old[0].visit.save(demoCard("Dogwood"),adding:[]); await settle(old)
            for each in old {
                let (titles,status) = (await each.visit.items().map(\.title).sorted(),await each.visit.cloud())
                try expect(titles == ["Alder","Birch","Dogwood"] && status.problem == nil && !status.leftBehind,"\(at): \(titles), \(status)")
            }
            for await each in new.box.search(nil) where each != .looking { try expect(each == .needsPassword(2),"\(at): \(each)"); break }
            // Start Over again finishes: one folder, everything in it.
            let ready = try files(sky), made = try await new.box.startOver()
            let folders = try FileManager.default.contentsOfDirectory(atPath:sky.url.path); try expect(folders.count == 1 && folders[0].hasPrefix(CloudName.asidePrefix),"\(at): \(folders)")
            try expect(try files(sky) == Dictionary(uniqueKeysWithValues:ready.map { (folders[0]+"/"+$0.key,$0.value) }),"\(at): what was set aside changed")
            _ = try await old[0].visit.items(); try await { _ = try await new.visit.startedOver(made); await new.sync() }()
            let status = await new.visit.cloud(); try expect(status.on && status.problem == nil && made.password != secret.password,"\(at): \(status)")
        }
    }
    await test("T-654 what cannot go back stays in a folder named Not Put Back, which stops no device; when that name fails too the page says so; nothing is lost or written over, and Start Over is offered again and finishes") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        // What stays in the folder: a device file, every one that was moved, and the History. And whether the folder can be renamed.
        for what in ["a device","all","the history"] { for renames in [true,false] {
            let when = "\(what), \(renames ? "renamed" : "not renamed")"
            let (sky,old,new,tops) = try await before(), was = try files(sky), last = tops[3]
            let stays: Set<String> = what == "a device" ? [tops[0]] : what == "all" ? Set(tops.dropLast()) : [tops[2]]
            sky.moves = { (from: String,to: String) -> Bool in
                if to.hasPrefix(CloudName.notBackPrefix) { return renames }
                if from.hasPrefix(CloudName.asidePrefix) { return !stays.contains(to) }
                return from != last
            }
            let words: String = renames ? CloudWords.notBack : CloudWords.halfAside, prefix: String = renames ? CloudName.notBackPrefix : CloudName.asidePrefix
            let model = await app(new); model.moved(to:.active); model.settings = true
            model.desk.page = .connect; model.desk.question = .startOver; await model.answerCloud()
            try expect(model.desk.problem == words && model.desk.halfAside && !model.desk.status.on && model.desk.page == .connect,"\(when): \(model.desk.problem ?? "nothing said")")
            let half = try files(sky), folders = try FileManager.default.contentsOfDirectory(atPath:sky.url.path).filter { $0.hasPrefix(CloudName.asidePrefix) || $0.hasPrefix(CloudName.notBackPrefix) }
            try expect(folders.count == 1 && folders[0].hasPrefix(prefix) && half.count == was.count && Set(half.values) == Set(was.values),"\(when): a file is gone, or \(folders)")
            try expect(Set(try FileManager.default.contentsOfDirectory(atPath:sky.url.appendingPathComponent(folders[0]).path)) == stays,"\(when): in the folder")
            // A failure once more, and what is there stays there.
            sky.moves = { _,_ in false }; model.desk.question = .startOver; await model.answerCloud()
            try expect(try files(sky) == half && model.desk.problem == CloudWords.notAside && model.desk.halfAside,"\(when): the second failure: \(model.desk.problem ?? "")")
            sky.moves = nil; try await sky.listed()
            // Under the new name no device of the old key asks for a new one, and none loses an item.
            for each in old {
                await each.sync(); let (status,titles) = (await each.visit.cloud(),await each.visit.items().map(\.title).sorted()), stops: Bool = !renames && what != "the history"
                try expect(titles == ["Alder","Birch"] && status.leftBehind == stops,"\(when): \(titles), \(status)")
            }
            if renames, what != "all" { _ = try await old[0].visit.save(demoCard("Dogwood"),adding:[]); await settle(old); let titles = await old[1].visit.items().map(\.title); try expect(titles.contains("Dogwood"),"\(when): the old key does not go on: \(titles)") }
            let now = try files(sky)
            model.desk.question = .startOver; await model.answerCloud()
            let made = await model.backupPassword()
            try expect(model.desk.problem == nil && model.desk.status.on && !model.desk.halfAside && model.desk.page == .password && made != nil && made != secret.password,"\(when): \(model.desk.problem ?? "not finished")")
            let after = Set(try files(sky).values); try expect(now.values.allSatisfy(after.contains),"\(when): a file of before is gone")
        } }
        // A file that turned up in its place meanwhile is never written over, with the real move.
        let (sky,old,new,tops) = try await before(), mine = Data("another device wrote this".utf8), first = sky.url.appendingPathComponent(tops[0]), was = try files(sky)
        sky.moves = { from,_ in if from == tops[1] { try? mine.write(to:first); return false }; return true }
        do { _ = try await new.box.startOver(); throw Failed(message:"it went on") } catch let half as HalfAside { try expect(half.renamed,"not renamed") }
        let now = try files(sky)
        try expect(now[tops[0]] == mine && now.contains { $0.key.hasPrefix(CloudName.notBackPrefix) && $0.value == was[tops[0]] } && now.count == was.count+1,"a file was written over")
        sky.moves = nil; await settle(old); for each in old { let status = await each.visit.cloud(); try expect(!status.leftBehind,"a device stopped: \(status)") }
    }
    await test("T-655 the app ended in the middle of a Start Over: nothing is lost, and the device that began it finishes it, with Start Over while files of devices are left at the top, and with Turn On when none is") {
        for count in 1...4 {
            let (sky,old,new,tops) = try await before(), was = try files(sky)
            // As the end leaves it: the first ones are in the folder.
            let folder = sky.url.appendingPathComponent(CloudName.aside(Date()),isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            for top in tops.prefix(count) { try FileManager.default.moveItem(at:sky.url.appendingPathComponent(top),to:folder.appendingPathComponent(top)) }
            try await sky.listed()
            // The devices of the old key stop and lose nothing.
            let half = try files(sky); await settle(old); try expect(try files(sky) == half,"\(count): a device of the old key wrote")
            var found = CloudFinding.looking
            for await each in new.box.search(nil) where each != .looking { found = each; break }
            let right: CloudFinding = count < 2 ? .needsPassword(2-count) : .nothing
            try expect(found == right,"\(count): it finds \(found)")
            let made: CloudSecret
            if count < 2 { made = try await new.box.startOver() } else { guard let turned = try await new.box.turnOn(), turned.made else { throw Failed(message:"\(count): Turn On made no key") }; made = turned.secret }
            try await finishes("\(count) moved",sky,old,new,was,made)
        }
    }
    await test("T-658 a lock, or a vault that cannot be written, after everything was set aside and before the new Recovery Key is kept puts everything back; a lock while it is kept keeps it; the system is asked for time") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        for what in ["a lock","a vault that cannot be written","a lock while it goes back","iCloud turned off","a lock while it is kept","a lock while it waits to be in front"] {
            let (sky,old,new,_) = try await before(), cloud = OverCloud(new.box), was = try files(sky)
            nonisolated(unsafe) var runs: [String] = []
            var phone = PhoneActions(); phone.keepRunning = { name in runs.append("began \(name)"); return { runs.append("ended \(name)") } }
            let model = AppModel(Services(vault:new.service,pictures:ImagePictureCleaner(),cloud:cloud),phone:phone)
            await model.start(); model.moved(to:.active); try await until("open") { model.isOpen }; model.settings = true
            let vault = new.device.folder.vault.deletingLastPathComponent(), manager = FileManager.default
            var aside = 0
            cloud.over = {
                aside = ((try? manager.contentsOfDirectory(atPath:sky.url.path)) ?? []).filter { $0.hasPrefix(CloudName.asidePrefix) }.count
                switch what {
                case "a lock": model.lock()
                case "a vault that cannot be written": try? manager.setAttributes([.posixPermissions:0o500],ofItemAtPath:vault.path)
                case "a lock while it goes back":
                    try? manager.setAttributes([.posixPermissions:0o500],ofItemAtPath:vault.path)
                    sky.moves = { _,_ in sky.moves = nil; DispatchQueue.main.sync { MainActor.assumeIsolated { model.lock() } }; return true }
                case "iCloud turned off": sky.account = nil
                // The question still covers the app. The key is kept, and the lock comes before it could be shown.
                case "a lock while it waits to be in front":
                    model.moved(to:.inactive)
                    Task { @MainActor in try? await until("the key kept") { model.desk.status.on }; model.lock() }
                // The new key is about to be kept: the visit looks which account it is, and the vault locks right then.
                default: sky.looks = { sky.looks = nil; DispatchQueue.main.sync { MainActor.assumeIsolated { model.lock() } } }
                }
            }
            model.desk.page = .connect; model.desk.question = .startOver; await model.answerCloud()
            try manager.setAttributes([.posixPermissions:0o700],ofItemAtPath:vault.path); sky.account = Data("home".utf8)
            try expect(aside == 1,"\(what): nothing was set aside, so this proves nothing"); try expect(runs.filter { $0.hasSuffix("Start Over") } == ["began Start Over","ended Start Over"],"\(what): the time to finish: \(runs)")
            let now = try files(sky), folders = try manager.contentsOfDirectory(atPath:sky.url.path).filter { $0.hasPrefix(CloudName.asidePrefix) }
            cloud.over = nil; try await sky.listed()
            if what == "a lock while it is kept" || what == "a lock while it waits to be in front" {
                // The key is in the vault, and nothing of this visit is on the screens. The next one goes on with it.
                try expect(folders.count == 1 && !model.isOpen && model.items.isEmpty && model.desk.page == nil && model.desk.key == nil,"\(what): \(folders), page \(String(describing:model.desk.page))")
                model.moved(to:.active); if !model.isOpen { await model.unlock() }; try await until("open again") { model.isOpen }
                let made = await model.backupPassword(); try expect(made != nil && made != secret.password,"\(what): the key was dropped")
                try await until("iCloud") { model.desk.status.on && !model.desk.status.unsent }
                let files = try files(sky).filter { CloudName.device(in:$0.key) != nil }; try expect(files.count == 1 && !model.desk.status.passwordSaved,"\(what): \(files.count) files, saved \(model.desk.status.passwordSaved)")
                continue
            }
            if what == "iCloud turned off" {
                // Nothing can go back without iCloud. The page says so, and Start Over finishes it once iCloud is there.
                try expect(folders.count == 1 && model.desk.halfAside && model.desk.problem == CloudWords.halfAside,"\(what): \(model.desk.problem ?? "nothing said")")
            } else {
                try expect(now == was && folders.isEmpty,"\(what): not everything went back: \(folders)")
                await settle(old); for each in old { let status = await each.visit.cloud(); try expect(!status.leftBehind && status.problem == nil,"\(what): a device of the old key stopped: \(status)") }
            }
            if !model.isOpen { await model.unlock(); try await until("open again") { model.isOpen } }
            let none = await model.backupPassword(); try expect(none == nil && !model.desk.status.on,"\(what): a new key was kept")
            model.desk.page = .connect; model.desk.question = .startOver; await model.answerCloud()
            let made = await model.backupPassword()
            try expect(model.desk.problem == nil && model.desk.status.on && made != nil && made != secret.password,"\(what): the next Start Over: \(model.desk.problem ?? "nothing")")
        }
        // A lock, or Settings closed, while it still waits for iCloud's list: nothing is begun once the list is there.
        for closes in [false,true] {
            let (sky,_,new,_) = try await before(), was = try files(sky), model = await app(new); model.moved(to:.active); model.settings = true
            sky.complete = false
            model.desk.page = .connect; model.desk.question = .startOver
            let step = Task { await model.answerCloud() }
            try await Task.sleep(for:.milliseconds(80))
            if closes { model.settings = false } else { model.lock() }
            sky.complete = true; await step.value
            let folders = try FileManager.default.contentsOfDirectory(atPath:sky.url.path).filter { $0.hasPrefix(CloudName.asidePrefix) }
            try expect(try files(sky) == was && folders.isEmpty,"something moved after \(closes ? "Settings closed" : "the lock")")
            // The same without a race: the list is whole, and the step ended before the moves.
            let pass = StepPass(); pass.end()
            do { _ = try await new.box.startOver(while:pass); throw Failed(message:"it began after the end") } catch LockProblem.canceled {}
            try expect(try files(sky) == was,"something moved after the end")
        }
    }
    await test("T-659 a device that saw the folder of a Start Over that was put back goes on by itself with the old Recovery Key, and its page that asked for the new one closes") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let (sky,old,new,_) = try await before(), other = await app(old[1]); other.moved(to:.active)
        try await until("iCloud there") { other.desk.status.on && !other.desk.status.unsent }
        _ = try await new.box.startOver(); try await sky.listed()
        other.syncNow(); try await until("the page that asks for the new key") { other.desk.status.leftBehind && other.desk.page == .connect }
        await old[0].sync(); let stopped = await old[0].visit.cloud(), quiet = await old[0].visit.cloudHasNews()
        try expect(stopped.leftBehind && !quiet,"it did not see the folder, or keeps looking: \(stopped)")
        try await new.box.undoStartOver(); try await sky.listed()
        // Every few seconds the app looks. That alone is enough.
        let news = await old[0].visit.cloudHasNews(); try expect(news,"it never looks again")
        try await until("the other device") { other.watchCloud(); return !other.desk.status.leftBehind && other.desk.page == nil }
        await old[0].sync(); let status = await old[0].visit.cloud(); try expect(!status.leftBehind && status.problem == nil && status.older == nil,"\(status)")
        _ = try await old[0].visit.save(demoCard("Dogwood"),adding:[]); await old[0].sync()
        try await until("the new item there") { other.watchCloud(); return other.items.contains { $0.title == "Dogwood" } }
        try expect(other.desk.status.problem == nil,"\(other.desk.status.problem ?? "")")
    }
    await test("T-404 a file that a device of the old Recovery Key wrote after the Start Over is never one to connect to, and that device stops at its next visit") {
        let s = try await Lost.make(), (sky,old,new) = (s.sky,s.old,s.new)
        // As if it was in the middle of a visit when the files were set aside: its file is at the top once more.
        let name = try old[1].name; try s.before[name]!.write(to:sky.url.appendingPathComponent(name)); try await sky.listed()
        await new.sync(); let status = await new.visit.cloud()
        try expect(status.problem == CloudWords.stillOld && status.older == nil && !status.leftBehind,"\(status)")
        let before = try files(sky); await old[1].sync(); let after = try files(sky)
        let behind = await old[1].visit.cloud().leftBehind; try expect(behind && after == before,"it went on writing")
        try s.untouched("after the late file")
    }
    await test("T-405 while its own file that was set aside is still on its way, a device of the old Recovery Key waits and writes nothing") {
        let s = try await Lost.make(), (sky,old) = (s.sky,s.old)
        let late = Set(s.before.keys.filter { CloudName.device(in:$0) != nil }.map { s.aside+"/"+$0 }), own = s.aside+"/"+(try old[0].name)
        sky.late = late; let before = try files(sky)
        _ = try await old[0].visit.save(demoCard("Dogwood"),adding:[]); await old[0].sync()
        var status = await old[0].visit.cloud(); var after = try files(sky)
        try expect(status.problem == CloudWords.asideWaits && status.unsent && !status.leftBehind && after == before && sky.asked.contains(own),"\(status)")
        sky.late = []; await old[0].sync(); status = await old[0].visit.cloud(); after = try files(sky)
        try expect(status.leftBehind && after == before,"\(status)")
    }

    // Change Recovery Key, see "Changing the Recovery Key" in Design/PHOTOS.md
    await test("T-420 T-421 Change Recovery Key seals every device file and daily copy again with the new key only, and the pictures, an export and the Access PIN stay as they were") {
        let t = try await Three.make(), (sky,all) = (t.sky,t.all), one = all[0], pictures = try t.pictures
        let exported = try scratchFolder().appendingPathComponent("before.touchsafe")
        _ = try await one.visit.export(to:exported,password:exportPassword) { _ in true }
        try await one.service.setPin(pinRight,for:one.visit!); try await one.open()
        let made = try await one.box.newKey(); try await one.visit.changeKey(made); await settle(all,4)
        let locked = try t.locked()
        try expect(locked.count >= 5 && locked.values.allSatisfy { $0 == made.salt },"still locked with the old key: \(locked.filter { $0.value != made.salt }.keys.sorted())")
        for (name,data) in try files(sky) where locked[name] != nil {
            guard case .json = CloudFile.open(data,key:made.key) else { throw Failed(message:"\(name) does not open with the new key") }
            if case .json = CloudFile.open(data,key:secret.key) { throw Failed(message:"\(name) opens with the old key") }
        }
        // The old key opens one note, which says only which salt came after it.
        guard let note = try files(sky)[CloudName.keyNote(secret.salt)], case .json(let said) = CloudFile.open(note,key:secret.key) else { throw Failed(message:"no note for the old key") }
        try expect(said == .object(["next":.data(made.salt)]) && note.range(of:Data(made.password.utf8)) == nil,"the note says more than the salt")
        try expect(try t.pictures == pictures,"a picture was written again or moved")
        for each in all {
            let (password,own,titles) = (await each.visit.backupPassword(),try each.device.saved().own,await each.visit.items().map(\.title).sorted())
            try expect(password == made.password && own.counting.isEmpty && own.changedFrom.isEmpty && titles == ["Alder","Birch","Cedar","Dogwood"],"\(titles), \(own.counting.count) old keys kept")
        }
        let status = await one.visit.cloud(); try expect(!status.passwordSaved && status.problem == nil && !status.keyChanged,"\(status)")
        // An export keeps its own File Password, and the Access PIN opens as before.
        let contents = try await Task.detached { try ExportSource(exported).open(exportPassword) { _ in true } }.value; _ = contents
        one.visit = nil; let opened = try await one.service.open(pin:pinRight); try expect(await opened.items().count == 4,"the Access PIN does not open it")
        // T-421: the keys of the pictures are only inside the files sealed with the Recovery Key, never readable in iCloud.
        let keys = try one.device.saved().items.flatMap(\.photos).compactMap(\.key)
        try expect(keys.count == 3,"\(keys.count) keys")
        for (name,data) in try files(sky) { for key in keys { try expect(data.range(of:key) == nil && data.range(of:Data(key.base64EncodedString().utf8)) == nil,"a key of a picture can be read in \(name)") } }
        guard case .json(let file) = CloudFile.open(try files(sky)[try one.name]!,key:made.key) else { throw Failed(message:"its file does not open") }
        try expect(Set(try News(file).body.items.flatMap(\.photos).compactMap(\.key)) == Set(keys),"the keys of the pictures are not in the file that was sealed again")
    }
    await test("T-422 an end at any step of the change leaves every file readable, and the next start finishes it") {
        // Before the vault took the new key: nothing changed.
        let first = try await Three.make(); _ = try await first.all[0].box.newKey(); try await first.all[0].open()
        try expect(await first.all[0].visit.backupPassword() == secret.password,"a key that was only made counts")
        for writes in 0...5 {
            let t = try await Three.make(), (sky,all) = (t.sky,t.all), one = all[0]
            let made = try await one.box.newKey(); try await one.visit.changeKey(made)
            sky.writesLeft = writes; await one.sync()
            // Every file in iCloud opens with a key that its device holds: the device that changed it holds both.
            try await one.open(); let own = try one.device.saved().own
            let held = Set([own.secret?.salt].compactMap { $0 }+own.earlierSecrets.map(\.salt))
            try expect(own.secret == made && held.contains(secret.salt),"after \(writes) writes: the old key was forgotten too early")
            let bytes = try files(sky)
            for (name,salt) in try t.locked() {
                guard held.contains(salt), let key = [made,secret].first(where:{ $0.salt == salt })?.key, case .json = CloudFile.open(bytes[name]!,key:key) else { throw Failed(message:"after \(writes) writes: \(name) cannot be opened") }
            }
            sky.writesLeft = nil
            for other in all.dropFirst() { let count = await other.sync().count; try expect(count == 4,"after \(writes) writes: another device lost something") }
            await settle(all,4)
            let locked = try t.locked(); try expect(locked.values.allSatisfy { $0 == made.salt },"after \(writes) writes: not finished: \(locked.filter { $0.value != made.salt }.keys.sorted())")
            for each in all { let (titles,own) = (await each.visit.items().count,try each.device.saved().own); try expect(titles == 4 && own.counting.isEmpty && each.ids.count == 3,"after \(writes) writes: \(titles) items") }
        }
    }
    await test("T-423 another device takes the new key from iCloud Keychain and seals its own files again, and the device that changed it keeps the old one until then") {
        let t = try await Three.make(), (sky,all) = (t.sky,t.all), one = all[0]
        let made = try await one.box.newKey(); try await one.visit.changeKey(made); await one.sync(); await one.sync()
        let mine = Set(try t.locked().filter { $0.key.contains(try one.device.saved().device.uuidString) }.values)
        try expect(mine == [made.salt] && (try one.device.saved().own.earlierSecrets.map(\.salt)) == [secret.salt],"before the others: \(mine.count) keys")
        await all[1].sync(); await all[1].sync()
        let id = try all[1].device.saved().device, theirs = try t.locked().filter { $0.key.contains(id.uuidString) }
        let password = await all[1].visit.backupPassword()
        try expect(password == made.password && theirs.count >= 2 && theirs.values.allSatisfy { $0 == made.salt },"it did not take the new key by itself")
        await one.sync(); try expect(!(try one.device.saved().own.counting.isEmpty),"the old key was forgotten while a third device still uses it")
        await all[2].sync(); await one.sync(); await one.sync()
        try expect(try one.device.saved().own.counting.isEmpty,"the old key is kept for good")
        try expect(await all[2].visit.cloud().problem == nil && sky.photos().count == 3,"something is wrong afterward")
    }
    await test("T-424 a device without the new key is asked for it, erases and mixes nothing, refuses the old one and takes the typed new one") {
        let t = try await Three.make(offline:true), (sky,all) = (t.sky,t.all), (one,away) = (all[0],all[2])
        let made = try await one.box.newKey(); try await one.visit.changeKey(made); await settle(Array(all.prefix(2)),3)
        let (pictures,ids) = (try t.pictures,away.ids)
        let others = try files(sky).filter { name,_ in CloudName.device(in:name) != nil && !name.contains((try? away.device.saved().device.uuidString) ?? "-") }
        await away.sync(); await away.sync()
        let status = await away.visit.cloud()
        try expect(status.keyChanged && status.older == OlderPassword(own:secret.salt) && status.problem == CloudWords.older,"\(status)")
        let after = try files(sky).filter { others[$0.key] != nil }
        try expect(after == others && (try t.pictures) == pictures && away.ids == ids,"it wrote over another device or erased something")
        try expect(try one.device.saved().own.earlierSecrets.map(\.salt) == [secret.salt],"the device that changed it forgot the old key while this one uses it")
        for await each in away.box.search(secret.salt) where each != .looking { try expect(each == .needsPassword(2),"\(each)"); break }
        try await refuses("the old key, typed") { _ = try await away.box.join(password:secret.password,secret.salt) }
        _ = try await away.visit.connect(try await away.box.join(password:made.password,secret.salt)); await settle(all,4)
        try expect(try t.locked().values.allSatisfy { $0 == made.salt },"not all sealed again")
        for each in all { let (count,own,status) = (await each.visit.items().count,try each.device.saved().own,await each.visit.cloud()); try expect(count == 4 && own.counting.isEmpty && status.problem == nil && !status.keyChanged,"\(status)") }
    }
    await test("T-478 a key note is never replaced: the note that another device put in iCloud first stays, also when it lands between the look and the write") {
        // Another device changed the same key and its note is there first.
        let (sky,all) = try await pair(), one = all[0], theirs = try CloudFile.new(), made = try await one.box.newKey()
        let url = sky.url.appendingPathComponent(CloudName.keyNote(secret.salt))
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        let first = try CloudFile.seal(.object(["next":.data(theirs.salt)]),secret); try first.write(to:url)
        try await one.visit.changeKey(made); await one.sync(); await one.sync()
        try expect(try Data(contentsOf:url) == first,"the note of the other device was replaced")
        try expect(try one.device.saved().own.earlierSecrets.map(\.salt) == [secret.salt],"the old key was forgotten while the note names another one")
        // No note at the look, and the other device's note lands before the write: it stays all the same.
        let (sky2,all2) = try await pair(), two = all2[0], late = try CloudFile.new(), made2 = try await two.box.newKey()
        let url2 = sky2.url.appendingPathComponent(CloudName.keyNote(secret.salt)), second = try CloudFile.seal(.object(["next":.data(late.salt)]),secret)
        two.box.beforeNote = { at in try? second.write(to:at) }
        // Its own file is there too, sealed with that key. A note alone does not count, see T-703.
        var other = VaultBody(device:UUID()); other.seen[other.device] = 1
        try CloudFile.seal(News(body:other).json,late).write(to:sky2.url.appendingPathComponent(CloudName.device(other.device)))
        try await two.visit.changeKey(made2); await two.sync(); two.box.beforeNote = nil
        try expect(try Data(contentsOf:url2) == second,"a note that landed between the look and the write was replaced")
        let asks = await two.visit.cloud().keyChanged
        try expect(try two.device.saved().own.earlierSecrets.map(\.salt) == [secret.salt] && asks,"it did not keep the old key and ask for the one that came first")
    }
    await test("T-481 two devices that change the Recovery Key at the same time end with one: the first note wins, the other device follows, and none forgets the old key before the note names its own") {
        // Both have the other's key in iCloud Keychain: the one whose note came second takes the first one's by itself.
        let (sky,all) = try await pair(), (a,b) = (all[0],all[1])
        _ = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); _ = try await b.visit.save(demoCard("Birch"),adding:[]); await settle(all)
        let (ka,kb) = (try await a.box.newKey(),try await b.box.newKey())
        try await a.visit.changeKey(ka); try await b.visit.changeKey(kb)
        await a.sync(); await b.sync(); await settle(all,4)
        guard let note = try files(sky)[CloudName.keyNote(secret.salt)], case .json(let said) = CloudFile.open(note,key:secret.key) else { throw Failed(message:"no note") }
        try expect(said == .object(["next":.data(ka.salt)]),"the first note was replaced")
        for each in all {
            let (password,own,titles,status) = (await each.visit.backupPassword(),try each.device.saved().own,await each.visit.items().map(\.title).sorted(),await each.visit.cloud())
            try expect(password == ka.password && own.counting.isEmpty && own.changedFrom.isEmpty && titles == ["Alder","Birch"] && status.problem == nil,"\(titles), \(own.counting.count) old keys, \(status)")
        }
        let locked = try files(sky).filter { CloudName.device(in:$0.key) != nil || CloudName.copy(in:$0.key) != nil }.compactMapValues(CloudFile.salt)
        try expect(!locked.isEmpty && locked.values.allSatisfy { $0 == ka.salt },"not all sealed with the key that won: \(locked.filter { $0.value != ka.salt }.keys.sorted())")
        try expect(!(await b.visit.cloud().passwordSaved),"the device that followed says its key is saved")
        // Without the first one's key in its iCloud Keychain the second one keeps the old key, asks for the new one, and follows when it is typed.
        let sky2 = try Sky(), c = try Gear(sky2,Chain()), d = try Gear(sky2,Chain())
        for each in [c,d] { try await each.open(); _ = try await each.visit.connect(secret); _ = try await each.visit.save(demoCard("Cedar"),adding:[]); await each.sync() }
        await settle([c,d])
        let (kc,kd) = (try await c.box.newKey(),try await d.box.newKey())
        try await c.visit.changeKey(kc); try await d.visit.changeKey(kd)
        await c.sync(); await d.sync(); await settle([c,d],3)
        let waiting = await d.visit.cloud()
        try expect(waiting.keyChanged && (try d.device.saved().own.earlierSecrets.map(\.salt)).contains(secret.salt),"it forgot the old key or does not ask: \(waiting)")
        for await each in d.box.search(waiting.older?.own) where each != .looking { try expect(each == .needsPassword(1),"\(each)"); break }
        _ = try await d.visit.connect(try await d.box.join(password:kc.password,waiting.older?.own)); await settle([c,d],4)
        for each in [c,d] {
            let (password,own,status) = (await each.visit.backupPassword(),try each.device.saved().own,await each.visit.cloud())
            try expect(password == kc.password && own.counting.isEmpty && status.problem == nil && !status.keyChanged,"\(status)")
        }
    }
    await test("T-482 two devices that each wrote a key note before iCloud had either one: none forgets the old key while the note it reads is not iCloud's newest, has not left the device or has a double; the one in its place wins, and both end on it") {
        // Each device sees its own copy of iCloud, and iCloud carries the files between them later.
        let (skyA,skyB,chain) = (try Sky(),try Sky(),Chain()), (a,b) = (try Gear(skyA,chain),try Gear(skyB,chain))
        func carried() throws { try carry(skyA,skyB); try carry(skyB,skyA) }
        func rounds(_ count: Int) async throws { for _ in 0..<count { await a.sync(); try carried(); await b.sync(); try carried() } }
        func keepsOld(_ gear: Gear) throws -> Bool { let own = try gear.device.saved().own; return own.secret?.salt == secret.salt || own.counting.contains { $0.salt == secret.salt } }
        func named(_ sky: Sky,_ name: String) -> Data? {
            guard let data = try? Data(contentsOf:sky.url.appendingPathComponent(name)), case .json(let json) = CloudFile.open(data,key:secret.key) else { return nil }
            return json.fields?["next"]?.data
        }
        try await a.open(); _ = try await a.visit.connect(secret); _ = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); await a.sync(); try carried()
        try await b.open(); _ = try await b.visit.connect(secret); _ = try await b.visit.save(demoCard("Birch"),adding:[]); try await rounds(3)
        let (countA,countB) = (await a.visit.items().count,await b.visit.items().count); try expect(countA == 2 && countB == 2,"the two devices did not come together: \(countA), \(countB)")
        // Both change the key at once, and neither note has reached iCloud: each finds no note there and writes its own.
        let note = CloudName.keyNote(secret.salt), double = note+" 2"
        skyA.unsent = [note]; skyB.unsent = [note]
        let (ka,kb) = (try await a.box.newKey(),try await b.box.newKey())
        try await a.visit.changeKey(ka); try await b.visit.changeKey(kb)
        // Each seals its files again before iCloud brings it the other one's, so no file of a device is locked with the old key.
        await a.sync(); await b.sync(); try await rounds(4)
        try expect(named(skyA,note) == ka.salt && named(skyB,note) == kb.salt,"each device did not write its own note")
        try expect(try keepsOld(a) && keepsOld(b),"a device forgot the old key while its own note had not left it")
        // iCloud has the other device's note and has not brought it yet: the one here is not the newest, so it is fetched and not trusted.
        skyA.unsent = []; skyA.older = [note]; try await rounds(3)
        try expect(try keepsOld(a) && skyA.asked.contains(note),"a note that is not iCloud's newest was trusted, or not fetched")
        // iCloud kept b's note in its place and made a double of a's. a sees both, and iCloud's list still names the double after
        // a removed it. b sees the double while its own note in its place has not left it, so it must not remove it.
        let (mineA,mineB) = (try Data(contentsOf:skyA.url.appendingPathComponent(note)),try Data(contentsOf:skyB.url.appendingPathComponent(note)))
        try mineB.write(to:skyA.url.appendingPathComponent(note)); try mineA.write(to:skyA.url.appendingPathComponent(double)); try mineA.write(to:skyB.url.appendingPathComponent(double))
        skyA.older = []; skyA.ghosts = [double]
        try await rounds(3)
        let followed = await a.visit.backupPassword()
        try expect(followed == kb.password && named(skyA,note) == kb.salt,"the device whose note became the double did not follow the one in its place")
        // a took the other key, so nothing it changed can be lost anymore. The old one only reads there. b still has its own change.
        try expect(try a.device.saved().own.earlierSecrets.contains(secret) && keepsOld(b),"a device forgot the old key while its note had a double")
        try expect(!FileManager.default.fileExists(atPath:skyA.url.appendingPathComponent(double).path) && FileManager.default.fileExists(atPath:skyB.url.appendingPathComponent(double).path),
                   "a double was kept where its note is iCloud's newest, or removed where the note in its place had not left the device")
        // iCloud is done: one note on both sides, naming b's key.
        skyA.ghosts = []; skyB.unsent = []; try await rounds(5)
        for (sky,name) in [(skyA,"a"),(skyB,"b")] {
            let keys = try files(sky).keys.filter { $0.hasPrefix("Keys/") }
            try expect(keys == [note] && named(sky,note) == kb.salt,"\(name) sees \(keys.sorted()), naming \(named(sky,note) == kb.salt ? "b's key" : "another key")")
            let locked = try files(sky).filter { CloudName.device(in:$0.key) != nil || CloudName.copy(in:$0.key) != nil }.compactMapValues(CloudFile.salt)
            try expect(!locked.isEmpty && locked.values.allSatisfy { $0 == kb.salt },"in \(name)'s iCloud, not all sealed with the key that won: \(locked.filter { $0.value != kb.salt }.keys.sorted())")
        }
        for each in [a,b] {
            let (password,own,titles,status) = (await each.visit.backupPassword(),try each.device.saved().own,await each.visit.items().map(\.title).sorted(),await each.visit.cloud())
            try expect(password == kb.password && own.counting.isEmpty && own.changedFrom.isEmpty && titles == ["Alder","Birch"] && status.problem == nil,"\(titles), \(own.counting.count) old keys, \(status)")
        }
    }
    await test("T-483 a device whose own key note says it has left and has no double, before iCloud's rename reaches it, keeps the old key while another device's file is sealed with a key not its own, and ends on the key that won") {
        let (skyA,skyB,chain) = (try Sky(),try Sky(),Chain()), (a,b) = (try Gear(skyA,chain),try Gear(skyB,chain))
        func carried() throws { try carry(skyA,skyB); try carry(skyB,skyA) }
        func rounds(_ count: Int) async throws { for _ in 0..<count { await a.sync(); try carried(); await b.sync(); try carried() } }
        func keepsOld(_ gear: Gear) throws -> Bool { let own = try gear.device.saved().own; return own.secret?.salt == secret.salt || own.counting.contains { $0.salt == secret.salt } }
        try await a.open(); _ = try await a.visit.connect(secret); _ = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); await a.sync(); try carried()
        try await b.open(); _ = try await b.visit.connect(secret); _ = try await b.visit.save(demoCard("Birch"),adding:[]); try await rounds(3)
        let (countA,countB) = (await a.visit.items().count,await b.visit.items().count); try expect(countA == 2 && countB == 2,"the two devices did not come together: \(countA), \(countB)")
        // Both change the key at once. Each note says at once that it has left the device and is iCloud's newest, with no double:
        // iCloud has not told a yet that it kept b's note in the place and made a double of a's.
        let note = CloudName.keyNote(secret.salt), double = note+" 2"
        let (ka,kb) = (try await a.box.newKey(),try await b.box.newKey())
        try await a.visit.changeKey(ka); try await b.visit.changeKey(kb)
        try await rounds(5)
        let named = try b.name, theirs = try files(skyA)[named].flatMap(CloudFile.salt)
        try expect(theirs == kb.salt,"b's file in a's iCloud is not sealed with b's key yet")
        try expect(try keepsOld(a),"a forgot the old key while b's file is sealed with a key that a does not have")
        // The rename reaches a: b's note is in the place, a's is the double.
        let (mineA,mineB) = (try Data(contentsOf:skyA.url.appendingPathComponent(note)),try Data(contentsOf:skyB.url.appendingPathComponent(note)))
        try mineB.write(to:skyA.url.appendingPathComponent(note)); try mineA.write(to:skyA.url.appendingPathComponent(double)); try mineA.write(to:skyB.url.appendingPathComponent(double))
        try await rounds(6)
        for (sky,name) in [(skyA,"a"),(skyB,"b")] {
            let locked = try files(sky).filter { CloudName.device(in:$0.key) != nil || CloudName.copy(in:$0.key) != nil }.compactMapValues(CloudFile.salt)
            try expect(!locked.isEmpty && locked.values.allSatisfy { $0 == kb.salt },"in \(name)'s iCloud, not all sealed with the key that won: \(locked.filter { $0.value != kb.salt }.keys.sorted())")
        }
        for each in [a,b] {
            let (password,own,titles,status) = (await each.visit.backupPassword(),try each.device.saved().own,await each.visit.items().map(\.title).sorted(),await each.visit.cloud())
            try expect(password == kb.password && own.counting.isEmpty && own.changedFrom.isEmpty && titles == ["Alder","Birch"] && status.problem == nil,"\(titles), \(own.counting.count) old keys, \(status)")
        }
    }
    await test("T-484 a key note of which iCloud does not say whether it is the newest, or whether it has left, is never sure: the old key stays until iCloud says both") {
        let (sky,all) = try await pair(), (a,b) = (all[0],all[1]), note = CloudName.keyNote(secret.salt), made = try await a.box.newKey()
        func keepsOld() throws -> Bool { try a.device.saved().own.counting.contains { $0.salt == secret.salt } }
        func sealed() throws -> Bool {
            let locked = try files(sky).filter { CloudName.device(in:$0.key) != nil || CloudName.copy(in:$0.key) != nil }.compactMapValues(CloudFile.salt)
            return !locked.isEmpty && locked.values.allSatisfy { $0 == made.salt }
        }
        // No download status: the note is still read, so the other device follows the new key, and every file is sealed with it.
        sky.quiet = [note]
        try await a.visit.changeKey(made); await settle(all,4)
        let followed = await b.visit.backupPassword()
        try expect(followed == made.password && (try sealed()),"the other device did not follow, or a file is not sealed with the new key")
        try expect(try keepsOld(),"the old key was forgotten while iCloud did not say that its note is the newest")
        // No upload state.
        sky.quiet = []; sky.mute = [note]; await settle(all,3)
        try expect(try keepsOld(),"the old key was forgotten while iCloud did not say that its note has left")
        // iCloud says both.
        sky.mute = []; await settle(all,3)
        try expect(!(try keepsOld()) && (try a.device.saved().own.changedFrom.isEmpty),"the old key is kept for good once iCloud says the note is the newest and has left")
        let (shownA,shownB) = (await a.visit.cloud().problem,await b.visit.cloud().problem)
        try expect(shownA == nil && shownB == nil,"something is wrong afterward: \(shownA ?? ""), \(shownB ?? "")")
    }
    await test("T-425 Change Recovery Key asks Face ID or Touch ID first, and without it nothing changes") {
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let sky = try Sky(), gear = try Gear(sky); try await gear.open(); _ = try await gear.visit.connect(secret); _ = try await gear.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); await gear.sync()
        gear.refuses.on = true
        let model = await app(gear); model.moved(to:.active)        // in front, as when somebody touches Change
        try await until("iCloud") { model.desk.status.on && !model.desk.status.unsent }
        let before = try files(sky)
        model.desk.page = .password; model.desk.question = .changeKey; await model.answerCloud(); try await Task.sleep(for:.milliseconds(100))
        let (after,password) = (try files(sky),await model.backupPassword())
        try expect(model.desk.problem != nil && password == secret.password && after == before,"it changed without Face ID: \(model.desk.problem ?? "nothing said")")
        gear.refuses.on = false; model.desk.question = .changeKey; await model.answerCloud()
        let made = await model.backupPassword()
        try expect(model.desk.problem == nil && model.desk.page == .password && !model.desk.status.passwordSaved && made != nil && made != secret.password,model.desk.problem ?? "no new key")
        try await until("its file sealed again") { (try? files(sky)[gear.name].flatMap(CloudFile.salt)) != secret.salt }
    }
    // Delete the iCloud Copy, see "Deleting the iCloud copy" in Design/PHOTOS.md
    func joined(_ count: Int) async throws -> (Sky,Chain,[Gear]) {
        let sky = try Sky(), chain = Chain(), all = try (0..<count).map { _ in try Gear(sky,chain) }
        for each in all { try await each.open(); _ = try await each.visit.connect(secret); await each.sync() }
        return (sky,chain,all)
    }
    func empty(_ sky: Sky) -> Bool { ((try? FileManager.default.contentsOfDirectory(atPath:sky.url.path)) ?? ["?"]).isEmpty }
    func here(_ gear: Gear) async throws -> ([Item],Trash,Set<UUID>,Int) {
        let (items,trash) = (await gear.visit.items(),await gear.visit.trash())
        var bytes = 0
        for photo in items.flatMap(\.photos) { bytes += try await gear.visit.photo(photo.id).count }
        return (items,trash,gear.ids,bytes)
    }
    await test("T-440 T-441 on the only device Delete the iCloud Copy erases everything in iCloud, also what was set aside, then the Recovery Keys, and keeps everything here") {
        let (sky,chain,all) = try await joined(1), one = all[0]
        _ = try await one.visit.save(demoCard("Alder"),adding:[demoPhoto("alder"),demoPhoto("alder back",.back)])
        let birch = try await one.visit.save(demoCard("Birch"),adding:[demoPhoto("birch")]).first { $0.title == "Birch" }!
        _ = try await one.visit.change(.delete(birch)); await one.sync()
        // A note of a changed Recovery Key, and a folder that a Start Over set aside, as other devices leave them
        try await one.visit.changeKey(try CloudFile.new()); await one.sync(); await one.sync()
        let aside = sky.url.appendingPathComponent(CloudName.aside(Date(timeIntervalSince1970:1_800_000_000)))
        try FileManager.default.createDirectory(at:aside.appendingPathComponent("Photos"),withIntermediateDirectories:true)
        try Data(repeating:1,count:200).write(to:aside.appendingPathComponent(CloudName.device(UUID()))); try Data(repeating:2,count:200).write(to:aside.appendingPathComponent(CloudName.photo(UUID())))
        let setup = try files(sky).keys
        try expect(setup.contains { $0.hasPrefix("Keys/") } && setup.contains { $0.hasPrefix("History/") } && chain.all.count == 2,"the setup: \(setup.sorted())")
        let before = try await here(one)
        let check = await one.visit.eraseCheck(); try expect(check.mayErase,"\(check)")
        let erased = try await one.visit.eraseCloud()
        try expect(empty(sky) && erased.left == 0 && erased.devices == 1 && erased.copies >= 1 && erased.pictures == 3 && erased.folders == 1 && erased.keys == 2 && chain.all.isEmpty,"\(erased), left \(sky.names())")
        let after = try await here(one)
        try expect(after.0 == before.0 && after.1 == before.1 && after.2 == before.2 && after.3 == before.3 && after.2.count == 3 && after.1.things.count == 1,"something here changed")
        let status = await one.visit.cloud(); try expect(!status.on && !status.gone && !status.unfinished,"\(status)")
        try expect(erased.words.hasPrefix("Erased from iCloud: 1 device file, ") && erased.words.contains("3 pictures and files") && erased.words.hasSuffix("2 Recovery Keys were removed from iCloud Keychain."),erased.words)
        // It stays so: nothing is written there again, also not after a new unlock.
        await one.sync(); try await one.open(); await one.sync(); let back = await one.visit.cloud()
        try expect(empty(sky) && chain.all.isEmpty && !back.on && !back.unfinished,"it came back")
    }
    await test("T-442 while another device still uses iCloud Delete is refused and lists it, and nothing is erased; once it turned iCloud off there, its last word lets it go on") {
        let (sky,chain,all) = try await joined(2); _ = try await all[1].visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await settle(all)
        let before = try files(sky), other = try all[1].device.saved().device
        let check = await all[0].visit.eraseCheck()
        try expect(!check.mayErase && check.devices.map(\.id) == [other] && check.devices[0].lastSeen != nil && check.problem == nil,"\(check)")
        do { _ = try await all[0].visit.eraseCloud(); throw Failed(message:"it erased") } catch let problem as Problem { try expect(problem.message == CloudWords.stillUsed,problem.message) }
        let (after,on) = (try files(sky),await all[0].visit.cloud().on)
        try expect(after == before && chain.all.count == 1 && on,"something changed")
        // Turned off there, with Keep the iCloud Copy: its file stays and says so, and nothing else changes.
        try await all[1].visit.disconnect()
        let word = try files(sky).filter { CloudName.device(in:$0.key) == other }.values.first.flatMap { data -> News? in if case .json(let json) = CloudFile.open(data,key:secret.key) { return try? News(json) } else { return nil } }
        try expect(word?.off == true && sky.photos().count == 1,"its last word: \(String(describing:word?.off))")
        try expect(await all[0].visit.eraseCheck().mayErase,"the device that turned iCloud off still counts")
        // Turned on again, it counts again.
        _ = try await all[1].visit.connect(secret); await settle(all)
        let again = await all[0].visit.eraseCheck(); try expect(again.devices.map(\.id) == [other],"\(again)")
    }
    await test("T-443 a device removed in Settings does not count, a picture that is only in iCloud stops it, and so does another Apple Account") {
        let (sky,_,all) = try await joined(3); let photo = try await all[2].visit.save(demoCard("Alder"),adding:[demoPhoto("a")])[0].photos[0].id; await all[2].sync()
        sky.late = [CloudName.photo(photo)]; await settle(Array(all.prefix(2)))
        try await all[0].visit.remove(device:try all[2].device.saved().device); try await all[1].visit.disconnect()
        var check = await all[0].visit.eraseCheck()
        try expect(check.devices.isEmpty && check.notHere == 1 && !check.mayErase,"\(check)")
        do { _ = try await all[0].visit.eraseCloud(); throw Failed(message:"it erased") } catch let problem as Problem { try expect(problem.message == CloudWords.notHereYet,problem.message) }
        sky.late = []; check = await all[0].visit.eraseCheck(); try expect(check.mayErase,"\(check)")
        sky.account = Data("another".utf8); check = await all[0].visit.eraseCheck(); try expect(check.problem == CloudWords.anotherAccount,"\(check)")
    }
    await test("T-444 a device that comes back to an emptied iCloud keeps every item, picture and Trash, writes, sends and erases nothing, and may begin anew") {
        let (sky,chain,all) = try await joined(2), (one,back) = (all[0],all[1])
        _ = try await one.visit.save(demoCard("Alder"),adding:[demoPhoto("a")])
        let birch = try await back.visit.save(demoCard("Birch"),adding:[demoPhoto("b"),demoPhoto("c",.back)]).first { $0.title == "Birch" }!
        _ = try await back.visit.change(.delete(birch)); await settle(all)
        let before = try await here(back)
        // Removed in Settings while it is somewhere in a drawer, and then the copy is deleted.
        let first = try one.name
        try await one.visit.remove(device:try back.device.saved().device); _ = try await one.visit.eraseCloud(); try expect(empty(sky) && chain.all.isEmpty,"not erased")
        // An old list that still names the erased file of the other device: it waits, and writes nothing.
        sky.ghosts = [first]; try await sky.listed(); await back.sync()
        let waiting = await back.visit.cloud(); try expect(waiting.on && waiting.problem == CloudWords.gathering && empty(sky) && chain.all.isEmpty,"\(waiting), \(sky.names())")
        sky.ghosts = []; try await sky.listed(); await back.sync(); try await back.open(); await back.sync()
        let (after,status) = (try await here(back),await back.visit.cloud())
        try expect(after.0 == before.0 && after.1 == before.1 && after.2 == before.2 && after.3 == before.3 && after.2.count == 3,"something went on the device that came back")
        try expect(empty(sky) && chain.all.isEmpty,"it wrote there again: \(sky.names())")
        try expect(!status.on && status.gone && !status.unfinished,"\(status)")
        // Turn On begins a new iCloud copy with a new Recovery Key, and everything here goes into it.
        guard let made = try await back.box.turnOn(), made.made, made.secret.password != secret.password else { throw Failed(message:"no new Recovery Key") }
        _ = try await back.visit.connect(made.secret); await back.sync()
        let new = await back.visit.cloud(); try expect(new.on && !new.gone && sky.photos().count == 3 && chain.all.count == 1,"\(new), \(sky.photos().count) pictures")
        // Deleted in the iCloud settings while both were on: the same on each.
        let (other,_,two) = try await joined(2); _ = try await two[0].visit.save(demoCard("Cedar"),adding:[demoPhoto("c")]); await settle(two)
        for name in try FileManager.default.contentsOfDirectory(atPath:other.url.path) { try FileManager.default.removeItem(at:other.url.appendingPathComponent(name)) }
        try await other.listed()
        for each in two {
            await each.sync(); let (seen,titles) = (await each.visit.cloud(),await each.visit.items().map(\.title))
            try expect(!seen.on && seen.gone && each.ids.count == 1 && titles == ["Cedar"],"\(seen)")
        }
        try expect(empty(other),"a device sent its files again: \(other.names())")
    }
    await test("T-445 Delete the iCloud Copy is the second choice of Turn Off, asks Face ID or Touch ID first, and without it nothing changes") {
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let (sky,chain,all) = try await joined(1), gear = all[0]; _ = try await gear.visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await gear.sync()
        gear.refuses.on = true
        let model = await app(gear); try await until("iCloud") { model.desk.status.on && !model.desk.status.unsent }
        try expect(CloudDesk.Question.off.go == "Keep the iCloud Copy" && CloudDesk.Question.off.other == "Delete the iCloud Copy" && CloudDesk.Question.off.stay == "Leave It On","the choices")
        model.desk.question = .off; model.openErase(); try expect(model.desk.question == nil && model.desk.page == .erase,"the page does not open")
        try await until("the check") { model.desk.erase != nil }; try expect(model.desk.erase?.mayErase == true,"\(String(describing:model.desk.erase))")
        let before = try files(sky)
        await model.eraseCloud()
        let after = try files(sky)
        try expect(model.desk.problem != nil && model.desk.status.on && model.desk.erased == nil && after == before && chain.all.count == 1,"it went on without Face ID")
        gear.refuses.on = false; await model.eraseCloud()
        try expect(model.desk.problem == nil && model.desk.erased?.left == 0 && !model.desk.status.on && model.desk.page == .erase && empty(sky) && chain.all.isEmpty,model.desk.problem ?? "not erased")
        try expect(model.items.map(\.title) == ["Alder"] && gear.ids.count == 1,"the items here")
    }
    await test("T-447 an erase that fails midway keeps everything here and the Recovery Key, says so after a new unlock too, and Delete the Rest finishes it") {
        let (sky,chain,all) = try await joined(2), (one,back) = (all[0],all[1])
        _ = try await one.visit.save(demoCard("Alder"),adding:[demoPhoto("a"),demoPhoto("b",.back)]); await settle(all)
        let before = try await here(one)
        try await one.visit.remove(device:try back.device.saved().device); await one.sync()
        // One picture in iCloud cannot be erased.
        let stuck = sky.url.appendingPathComponent(CloudName.photo(before.0[0].photos[0].id))
        try FileManager.default.setAttributes([.immutable:true],ofItemAtPath:stuck.path)
        defer { try? FileManager.default.setAttributes([.immutable:false],ofItemAtPath:stuck.path) }
        let erased = try await one.visit.eraseCloud()
        var status = await one.visit.cloud()
        try expect(erased.left == 1 && erased.pictures <= 1 && erased.keys == 0 && chain.all.count == 1 && !status.on && status.unfinished,"\(erased) \(status)")
        try expect(sky.names().allSatisfy { CloudName.device(in:$0) == nil },"a device file is still there")
        try await one.open(); status = await one.visit.cloud(); let kept = try await here(one)
        try expect(status.unfinished && kept.0 == before.0 && kept.2 == before.2 && kept.3 == before.3,"\(status)")
        // The removed device comes back now: no file of any device, so it stops and writes nothing.
        let middle = try files(sky); try await sky.listed(); await back.sync(); let (late,lateFiles) = (await back.visit.cloud(),try files(sky))
        try expect(late.gone && !late.on && lateFiles == middle && chain.all.count == 1,"\(late)")
        try FileManager.default.setAttributes([.immutable:false],ofItemAtPath:stuck.path)
        let rest = try await one.visit.eraseRest(); status = await one.visit.cloud(); let end = try await here(one)
        try expect(rest.left == 0 && erased.pictures+rest.pictures == 2 && rest.keys == 1 && chain.all.isEmpty && empty(sky) && !status.unfinished,"\(rest) \(status)")
        try expect(end.0 == before.0 && end.2 == before.2 && end.3 == before.3,"something here changed")
        try expect(Erased(left:1).files == 0 && AppModel.partly(erased).hasPrefix("1 entry could not be erased from iCloud. Nothing on this"),AppModel.partly(erased))
    }
    await test("T-479 while iCloud Keychain keeps a Recovery Key, Delete the iCloud Copy stays unfinished and Delete the Rest stays offered, also after a new unlock, until it is gone") {
        let (sky,chain,all) = try await joined(1), one = all[0]
        _ = try await one.visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await one.sync()
        chain.refuses = true
        let erased = try await one.visit.eraseCloud(); var status = await one.visit.cloud()
        try expect(erased.left == 0 && erased.keysLeft == 1 && !erased.finished && empty(sky) && chain.all.count == 1,"\(erased)")
        try expect(!status.on && status.unfinished,"the erase counts as finished while the Recovery Key is still in iCloud Keychain: \(status)")
        try await one.open(); status = await one.visit.cloud(); try expect(status.unfinished,"not said after a new unlock")
        let again = try await one.visit.eraseRest(); status = await one.visit.cloud()
        try expect(again.keysLeft == 1 && status.unfinished,"\(again) \(status)")
        chain.refuses = false
        let rest = try await one.visit.eraseRest(); status = await one.visit.cloud()
        try expect(rest.keys == 1 && rest.keysLeft == 0 && rest.finished && chain.all.isEmpty && !status.unfinished,"\(rest) \(status)")
        try expect(await one.visit.items().map(\.title) == ["Alder"] && one.ids.count == 1,"something here changed")
    }
    await test("T-448 who still uses iCloud: a removed device and one whose last word says off do not; one without a file, a late one and one of another key do") {
        let (me,off,late,locked,silent,removed) = (UUID(),UUID(),UUID(),UUID(),UUID(),UUID())
        var body = VaultBody(); body.device = me; body.seen = [me:3,off:1,late:1,locked:1,silent:1,removed:1]; body.away = [removed]
        var word = News(body:VaultBody(),off:true); word.body.device = off
        let sight = Sight(account:Data(),complete:true,devices:[me:.waiting,off:.read(word),late:.waiting,locked:.broken,removed:.read(News(body:VaultBody()))])
        try expect(body.stillUsing(sight) == [late,locked,silent],"\(body.stillUsing(sight))")
        // The word goes into the file and comes back, and a file without it is not off.
        let read = try News(word.json), plain = try News(News(body:VaultBody()).json)
        try expect(read.off && !plain.off && plain.json.fields?["off"] == nil,"the word does not go through the file")
    }

    // Settings, Devices. The rules are in DeviceTests.
    await test("T-530 a device renamed in Settings is shown by that name on the other devices once its file arrives, and a later name replaces it") {
        let (_,all) = try await pair(2)
        try await all[0].visit.rename("  Kitchen iPad ")
        var list = await all[0].visit.devices()
        try expect(list[0].isThis && list[0].name == "Kitchen iPad","here: \(list.map(\.name))")
        await settle(all); list = await all[1].visit.devices()
        try expect(list.first { !$0.isThis }?.name == "Kitchen iPad","there: \(list.map(\.name))")
        try await refuses("an empty name is taken") { try await all[0].visit.rename("   ") }
        try await all[0].visit.rename("Hall iPad"); await settle(all); list = await all[1].visit.devices()
        try expect(list.first { !$0.isThis }?.name == "Hall iPad","the later name did not arrive: \(list.map(\.name))")
    }
    await test("T-531 a device removed on another one erases everything TouchSafe keeps there when it is opened next, writes nothing more in iCloud, and starts as new; connected again it has every item") {
        let (sky,all) = try await pair(2), (keeper,gone) = (all[0],all[1])
        _ = try await gone.visit.save(demoCard("Birch"),adding:[demoPhoto("b")]); await settle(all)
        _ = try await keeper.visit.save(demoCard("Alder"),adding:[demoPhoto("a")]); await settle(all)
        try await gone.service.setPin("482916",for:gone.visit)
        let name = try gone.device.saved().device
        try expect(gone.device.note != nil && gone.pins.seal != nil && gone.ids.count == 2,"nothing to erase")
        try await keeper.visit.remove(device:name); await keeper.sync()
        let before = sky.names()
        let model = AppModel(Services(vault:gone.service,pictures:ImagePictureCleaner(),cloud:gone.box))
        await model.start(); model.moved(to:.active); await model.takeStep()
        try await until("erased") { !gone.service.exists && !model.isOpen && model.problemWords != nil }
        try expect(model.isFirst && model.problemWords?.title == "This \(Device.name) was removed","the door says \(model.problemWords?.title ?? "nothing")")
        try expect(gone.device.note == nil && gone.pins.seal == nil && !FileManager.default.fileExists(atPath:gone.device.folder.url.path),"something is left here")
        try expect(sky.names() == before,"it wrote in iCloud: \(sky.names().symmetricDifference(before))")
        try expect(gone.faces.record != nil,"the record of the trusted faces went, so any face could take the Recovery Key untyped")
        // As new: a new vault, and iCloud is offered again. Connected, it has everything again under a new name.
        await model.takeStep(); try await until("a new vault") { model.isOpen }
        try expect(!UserDefaults.standard.bool(forKey:AppModel.offered),"iCloud is not offered again")
        try expect(model.problemWords == nil && !Remembered.removedHere && model.items.isEmpty,"the words stay, or something came back by itself")
        try await gone.open(); _ = try await gone.visit.connect(secret); await settle([keeper,gone])
        try expect(Set(await gone.visit.items().map(\.title)) == ["Alder","Birch"] && gone.ids.count == 2,"an item or a picture is missing")
        try expect(try gone.device.saved().device != name,"it came back under the removed name")
    }
    await test("T-532 devices that removed each other before either heard of it, or in a ring, erase nothing and keep every item and picture") {
        for count in [2,3] {
            let (_,all) = try await pair(count)
            for (n,each) in all.enumerated() { _ = try await each.visit.save(demoCard("Card \(n)"),adding:[demoPhoto("\(n)")]) }
            await settle(all)
            let names = try all.map { try $0.device.saved().device }
            for n in all.indices { try await all[n].visit.remove(device:names[(n+1)%count]) }
            await settle(all,4)
            for (n,each) in all.enumerated() {
                let status = await each.visit.cloud(), titles = Set(await each.visit.items().map(\.title))
                try expect(!status.removed && each.service.exists && titles.count == count && each.ids.count == count,"\(count) devices, device \(n): \(titles), \(each.ids.count) pictures, removed \(status.removed)")
                if count == 2 { try expect(!status.on && status.gone,"device \(n): no device file is left, and iCloud stays on: \(status)") }
            }
        }
    }
    await test("T-533 erasing a removed device takes the vault folder away in one step with the vaults set aside beside it, and an end in the middle is finished at the next start") {
        let gear = try Gear(try Sky()); try await gear.open(); _ = try await gear.visit.save(demoCard("Alder"),adding:[demoPhoto("a")])
        try await gear.service.setAside(); try await gear.open(); _ = try await gear.visit.save(demoCard("Birch"),adding:[])
        let parent = gear.device.folder.url.deletingLastPathComponent(), files = FileManager.default
        try expect(try files.contentsOfDirectory(atPath:parent.path).count == 2,"no vault was set aside")
        try await gear.service.eraseHere()
        try expect(try files.contentsOfDirectory(atPath:parent.path).isEmpty && !gear.service.exists,"left: \(try files.contentsOfDirectory(atPath:parent.path))")
        try await refuses("the visit before goes on") { _ = try await gear.visit.save(demoCard("Late"),adding:[]) }
        try files.createDirectory(at:parent.appendingPathComponent("TouchSafe.erasing-1-abc"),withIntermediateDirectories:true)
        try await gear.open()
        try expect(try files.contentsOfDirectory(atPath:parent.path) == ["TouchSafe"],"left: \(try files.contentsOfDirectory(atPath:parent.path))")
    }
    await test("T-535 Remove asks Face ID or Touch ID first and then the warning that says what happens; a refusal shows nothing; this device is never offered; the name is changed without a question") {
        let (_,all) = try await pair(2), gear = all[0]; await settle(all)
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.settings = true; model.openDevices(); try await until("the devices") { model.desk.page == .devices && model.desk.devices.count == 2 }
        let other = model.desk.devices.first { !$0.isThis }!, this = model.desk.devices.first(where:\.isThis)!
        gear.questions.refused = [.removeDevice]; var before = gear.questions.asked.count
        await model.askRemove(other)
        try expect(model.desk.question == nil && gear.questions.asked.dropFirst(before) == [Ask.removeDevice.text],"asked \(gear.questions.asked.dropFirst(before)), question \(String(describing:model.desk.question))")
        gear.questions.refused = []; model.desk.problem = nil
        for late in [false,true] {
            model.desk.question = nil; let seen = sheet(gear,model,late:late)
            await model.askRemove(other)
            try expect(model.desk.question == .remove(other) && seen.covered == 1 && !model.showsCover,"late \(late): \(String(describing:model.desk.question)), covered \(seen.covered)")
        }
        gear.questions.around = nil
        // The warning, word for word, for a device seen 3 days ago, 90 days ago, today, and never.
        let now = Date(timeIntervalSince1970:1_900_000_000), rest = "If you still use it, keep it.\n\nIf TouchSafe opens on it again, it erases its items, pictures, files and Access PIN, unless something there never reached your other devices."
        for (seen,start) in [(3.0,"It was used 3 days ago. "),(90,"It was used 90 days ago. "),(0.2,"It was used today. "),(1.5,"It was used yesterday. ")] {
            let device = KnownDevice(id:other.id,name:"iPad",isThis:false,lastSeen:now.addingTimeInterval(-seen*86_400))
            try expect(CloudDesk.Question.remove(device).text(now) == start+rest,CloudDesk.Question.remove(device).text(now))
        }
        let never = KnownDevice(id:other.id,name:"iPad",isThis:false,lastSeen:nil)
        try expect(CloudDesk.Question.remove(never).text(now) == rest && CloudDesk.Question.remove(never).title == "Remove iPad?","never seen: \(CloudDesk.Question.remove(never).text(now))")
        try expect(CloudDesk.Question.remove(never).go == "Remove" && CloudDesk.Question.remove(never).stay == "Keep It","the buttons")
        model.desk.question = nil; before = gear.questions.asked.count
        await model.askRemove(this)
        try expect(model.desk.question == nil && gear.questions.asked.count == before,"this device can be removed")
        before = gear.questions.asked.count
        try expect(await model.renameDevice("Den iPhone") && model.desk.devices.first(where:\.isThis)?.name == "Den iPhone" && gear.questions.asked.count == before,"renamed: \(model.desk.devices.map(\.name))")
        try expect(await !model.renameDevice("") && model.desk.problem == DeviceLabel.problem,"an empty name: \(model.desk.problem ?? "none")")
        model.desk.question = .remove(other); await model.answerCloud()
        try await until("removed") { model.desk.devices.count == 1 }
    }
    await test("T-536 with Face ID's sheet in every order, also the app back 2.5 seconds after the yes, the warning of Remove comes once the app is in front and stays; a sheet that never goes shows none and says so") {
        let (_,all) = try await pair(2), gear = all[0]; await settle(all)
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.settings = true; model.openDevices(); try await until("the devices") { model.desk.page == .devices && model.desk.devices.count == 2 }
        let other = model.desk.devices.first { !$0.isThis }!
        for order in ["first","late","slow","after"] {
            (model.desk.question,model.desk.problem) = (nil,nil)
            let played = play(DemoFaceSheet.steps(order)!,gear,model)
            await model.askRemove(other)
            try expect(model.desk.question == .remove(other) && !model.showsCover && model.desk.problem == nil,
                       "\(order): question \(String(describing:model.desk.question)), covered \(model.showsCover), \(model.desk.problem ?? "no words")")
            try await until("\(order): the rest of the sheet") { played.left == 0 }
            try expect(model.desk.question == .remove(other) && !model.showsCover,"\(order): the warning went with the sheet")
        }
        // Still inactive long after the answer, as after a pull at Control Center: no warning, and the words say so.
        (model.desk.question,model.desk.problem) = (nil,nil); model.sheetPatience = .seconds(0.5)
        play([.scene(.inactive),.wait(0.2),.answer,.wait(3),.scene(.active)],gear,model)
        await model.askRemove(other)
        try expect(model.desk.question == nil && model.desk.problem == "Nothing was changed. Try again.","a warning under the cover, or no words: \(String(describing:model.desk.question)), \(model.desk.problem ?? "none")")
        try await Task.sleep(for:.seconds(3.2))
        try expect(model.desk.question == nil && !model.showsCover,"the warning came later by itself")
        gear.questions.around = nil
    }

    // Settings since 1.6.0: the Recovery Key covers itself, says what it waits for, Devices and Daily
    // Backups say that they look.
    await test("T-614 the Recovery Key covers itself after five minutes while it is not saved and after two once it is, and a key shown again gets its whole time") {
        try expect(CloudDesk().keyLife.saved == .seconds(120) && CloudDesk().keyLife.unsaved == .seconds(300),"the times")
        try expect(CloudDesk.keyNote(saved:false) == "It covers itself when you touch it, and after five minutes." && CloudDesk.keyNote(saved:true) == "It covers itself when you touch it, and after two minutes.","the words")
        // A key that was just made is shown at once, and covers itself too.
        let gear = try Gear(try Sky()), made = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        made.desk.keyLife = (.milliseconds(300),.milliseconds(900))
        await made.start(); made.moved(to:.active); await made.takeStep(); await made.startCloud()
        try expect(made.desk.key != nil && made.desk.page == .password,"the new key is not shown")
        try await Task.sleep(for:.milliseconds(500)); try expect(made.desk.key != nil,"a key not saved yet went after the time of a saved one")
        try await until("the new key covers itself") { made.desk.key == nil }
        // Shown after a yes, not saved yet.
        let model = try await keyPage(try Gear(try Sky())); model.desk.keyLife = (.milliseconds(300),.milliseconds(900))
        try expect(!model.desk.status.passwordSaved,"saved already")
        await model.showRecoveryKey(); try expect(model.desk.key != nil,"not shown")
        try await until("covers itself") { model.desk.key == nil }
        // Shown, covered by a touch and shown again: the time of the first never covers the second early.
        await model.showRecoveryKey(); try await Task.sleep(for:.milliseconds(600)); model.hideRecoveryKey(); await model.showRecoveryKey()
        try await Task.sleep(for:.milliseconds(500)); try expect(model.desk.key != nil,"the time of the first showing covered the second")
        model.hideRecoveryKey()
        // Saved: the shorter time.
        await model.passwordIsSaved(); try await until("saved") { model.desk.status.passwordSaved }
        model.desk.page = .password; await model.showRecoveryKey(); try expect(model.desk.key != nil && model.desk.status.passwordSaved,"not shown once saved")
        try await Task.sleep(for:.milliseconds(700)); try expect(model.desk.key == nil,"a saved key stayed for the longer time")
    }
    await test("T-615 a recording or mirroring covers the Recovery Key and a shown File Password, and both stay covered after it; a lock takes the key away") {
        let gear = try Gear(try Sky()), model = try await keyPage(gear)
        await model.showRecoveryKey(); try expect(model.desk.key != nil,"not shown")
        model.recorded(true); try expect(model.desk.key == nil && model.showsCover,"the key is in view in a recording")
        model.recorded(false); try expect(model.desk.key == nil,"the key came back by itself after the recording")
        model.openExport(); model.backup.password = "alder-birch-cedar"; model.backup.shown = true
        model.recorded(true); try expect(!model.backup.shown && model.backup.password == "alder-birch-cedar","the File Password is shown in a recording, or what was typed went")
        model.recorded(false); try expect(!model.backup.shown,"the File Password came back by itself")
        model.closeBackup()
        await model.showRecoveryKey(); try expect(model.desk.key != nil,"not shown after the recording")
        model.lock(); try expect(model.desk.key == nil && !model.desk.waiting,"something of the key stays after the lock")
    }
    await test("T-616 while Show Recovery Key waits for Face ID or Touch ID the page says so, a second touch asks nothing more, and after a yes or a no it is gone") {
        let gear = try Gear(try Sky()), model = try await keyPage(gear)
        let seen = Copies()
        // While the question is open: what the page shows, and a second touch of Show Recovery Key.
        gear.questions.around = { await MainActor.run { seen.texts.append(model.desk.waiting ? "waiting" : "not") }; if await MainActor.run(body:{ seen.texts.count }) == 1 { await model.showRecoveryKey() } }
        let before = gear.questions.asked.count
        await model.showRecoveryKey()
        try expect(seen.texts == ["waiting"] && gear.questions.asked.count == before+1,"\(seen.texts), asked \(gear.questions.asked.count-before) times")
        try expect(!model.desk.waiting && model.desk.key != nil,"still waiting after the yes, or nothing shown")
        model.hideRecoveryKey(); gear.questions.refused = [.showKey]
        await model.showRecoveryKey(); try expect(!model.desk.waiting && model.desk.key == nil,"still waiting after the no")
        gear.questions.around = nil
    }
    await test("T-617 Devices and Daily Backups open at once and say that they look in iCloud until they have read it; another device that turned iCloud off says so") {
        let (_,all) = try await pair(2), gear = all[0]; await settle(all)
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.settings = true; model.openDevices()
        try expect(model.desk.page == .devices && model.desk.loading,"Devices does not open at once")
        try await until("the devices") { !model.desk.loading && model.desk.devices.count == 2 }
        var other = model.desk.devices.first { !$0.isThis }!
        try expect(!other.off,other.seen)
        model.desk.page = nil; model.openCopies()
        try expect(model.desk.page == .copies && model.desk.loading,"Daily Backups does not open at once")
        try await until("the backups") { !model.desk.loading }
        // Turned off there, with Keep the iCloud Copy.
        model.desk.page = nil
        try await all[1].visit.disconnect()
        var tries = 0
        while model.desk.devices.first(where:{ !$0.isThis })?.off != true, tries < 200 {
            tries += 1
            model.syncNow(); try await Task.sleep(for:.milliseconds(50)); model.openDevices(); try await until("the devices") { !model.desk.loading }
        }
        other = model.desk.devices.first { !$0.isThis }!
        try expect(other.seen == "iCloud is off there","\(other.seen)")
        try expect(KnownDevice(id:UUID(),name:"iPad",isThis:false,lastSeen:nil).seen == "Not in iCloud right now","never seen")
        // A lock while it reads.
        model.desk.page = nil; model.openDevices(); model.lock()
        try expect(model.desk.page == nil && !model.desk.loading,"the page or its waiting stays after the lock")
    }
    await test("T-618 the Recovery Key page, not saved yet, says to keep it in a password manager with its own password and not in Apple Passwords") {
        let was = Device.now; defer { Device.now = was }
        Device.now = .phone
        try expect(CloudWords.keyNotSaved == "Not saved yet. Save it now in a password manager that has its own password, not in Apple Passwords on this iPhone. Anyone who knows your iPhone passcode can open that. Without the Recovery Key nobody can open your items when all your devices are lost, not even you.",CloudWords.keyNotSaved)
        Device.now = .mac
        try expect(CloudWords.keyNotSaved.contains("not in Apple Passwords on this Mac. Anyone who knows your Mac password can open that."),CloudWords.keyNotSaved)
    }

    // Settings and Face ID or Touch ID: when it asks, and what closes it. Every question is counted.
    @MainActor func settingsOpen(_ gear: Gear,_ phone: PhoneActions = PhoneActions()) async throws -> AppModel {
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box,share:shareChip("settings-\(UUID().uuidString)")),phone:phone)
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.desk.page = nil           // an offer of the Access PIN or of iCloud
        try await model.session!.setName("Demo Owner")
        model.settings = true
        return model
    }
    // Every page of Settings, opened and closed, with what each reads first.
    @MainActor func everyPage(_ model: AppModel) async throws {
        model.settings = true
        model.openDevices(); try await until("the devices") { !model.desk.loading }
        model.desk.page = nil; model.openCopies(); try await until("the backups") { !model.desk.loading }
        model.desk.page = .password
        model.desk.page = nil; model.openPin(); await model.refreshPin(); model.closePin()
        model.openErase(); try await until("the check") { model.desk.erase != nil || !model.desk.status.on }
        model.desk.page = nil
        model.openExport(); model.closeBackup(); model.openImport(); model.closeBackup()
        model.openPeople(); try await until("People") { model.people.book.me != nil }
        model.go(.add); model.go(.list); model.closePeople()
    }
    await test("T-637 Settings and every page in it ask no Face ID or Touch ID while the vault is open, also when the Access PIN opened it; only the steps of Settings still ask, never taking the Access PIN") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let (_,all) = try await pair(2), gear = all[0]; await settle(all)
        let model = try await settingsOpen(gear)
        var before = gear.questions.asked.count
        try await everyPage(model)
        try expect(gear.questions.asked.count == before,"a page asked: \(gear.questions.asked.dropFirst(before))")
        // Closed and opened again while the vault is open: nothing asks.
        model.settings = false; try await everyPage(model)
        try expect(gear.questions.asked.count == before,"opening Settings again asked: \(gear.questions.asked.dropFirst(before))")
        // A lock closes Settings. Only the vault's own unlock asks, once; Settings and its pages ask nothing after it.
        model.lock()
        try expect(!model.settings && model.desk.page == nil && model.backup.page == nil && model.people.page == nil,"Settings stayed open through the lock")
        await model.unlock(); try await until("open again") { model.isOpen }
        try expect(Array(gear.questions.asked.dropFirst(before)) == [Ask.open.text],"the unlock: \(gear.questions.asked.dropFirst(before))")
        before = gear.questions.asked.count
        try await everyPage(model)
        try expect(gear.questions.asked.count == before,"a page asked after the unlock: \(gear.questions.asked.dropFirst(before))")
        // Face ID says no and the Access PIN opens the vault: Settings and its pages open, and ask nothing.
        try expect(await model.setPin(pinRight,pinRight),"no Access PIN: \(model.pin.problem ?? "")")
        model.lock(); gear.questions.refused = [.open]
        await model.unlock(); try await until("the PIN offered") { model.offersPin }
        model.usePin(); await model.open(pin:pinRight); try expect(model.isOpen,"the Access PIN did not open the vault")
        before = gear.questions.asked.count
        try await everyPage(model)
        try expect(gear.questions.asked.count == before,"a page asked after the Access PIN: \(gear.questions.asked.dropFirst(before))")
        // A step of Settings still asks Face ID or Touch ID, and a no shows nothing: the Access PIN is never asked in its place.
        model.desk.page = .password; gear.questions.refused = [.open,.showKey]
        await model.showRecoveryKey()
        try expect(Array(gear.questions.asked.dropFirst(before)) == [Ask.showKey.text] && model.desk.key == nil && !model.pin.entry && model.isOpen && model.settings,"a refused step: \(gear.questions.asked.dropFirst(before)), shown \(model.desk.key != nil), PIN \(model.pin.entry)")
        gear.questions.refused = []
        await model.showRecoveryKey()
        try expect(model.desk.key != nil && gear.questions.asked.count == before+2,"the yes showed nothing")
    }
    await test("T-638 exactly the steps of Settings ask Face ID or Touch ID, once each time, in their own words; Delete the iCloud Copy asks once in all, at the delete; a no changes nothing and keeps Settings open") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let wanted: [Ask] = [.showKey,.copyKey,.changeKey,.setAccessPIN,.changeAccessPIN,.turnOffPIN,.export,.removeDevice,.startOver,.eraseCloud,.deleteRest,.turnOffCloud]
        try expect(Ask.settingsSteps == wanted,"the steps: \(Ask.settingsSteps)")
        let phrases = Ask.settingsSteps.map(\.phrase)
        try expect(Set(phrases).count == phrases.count && phrases.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") },"\(phrases)")
        try expect(Ask.changeAccessPIN.phrase == "change your Access PIN" && Ask.deleteRest.phrase == "delete the rest of the iCloud copy" && Ask.turnOffCloud.phrase == "turn off iCloud","the new words")
        let (_,all) = try await pair(2), gear = all[0]
        _ = try await gear.visit.save(demoCard("Alder"),adding:[]); await settle(all)
        let scratch = try scratchFolder(); var phone = PhoneActions(); phone.scratch = { scratch }
        let model = try await settingsOpen(gear,phone)
        // One step, done by `run`: exactly one question, with its own words. A page after it asks nothing.
        @MainActor func once(_ ask: Ask,_ run: @MainActor () async throws -> Void) async throws {
            let before = gear.questions.asked.count
            try await run()
            try expect(Array(gear.questions.asked.dropFirst(before)) == [ask.text],"\(ask): asked \(gear.questions.asked.dropFirst(before))")
            let page = model.desk.page
            model.openDevices(); try await until("the devices") { !model.desk.loading }
            model.desk.page = page
            try expect(gear.questions.asked.count == before+1,"a page after \(ask) asked")
        }
        for _ in 0..<2 {
            try await once(.showKey) { model.desk.page = .password; model.hideRecoveryKey(); await model.showRecoveryKey(); try expect(model.desk.key != nil,"not shown") }
            try await once(.copyKey) { model.desk.page = .password; await model.copyRecoveryKey() }
            try await once(.changeKey) { model.desk.page = .password; model.desk.question = .changeKey; await model.answerCloud(); try expect(model.desk.problem == nil,model.desk.problem ?? "") }
        }
        await model.refreshPin()
        try await once(.setAccessPIN) { try expect(await model.setPin(pinRight,pinRight),model.pin.problem ?? "") }
        try await once(.changeAccessPIN) { try expect(await model.setPin(pinWrong,pinWrong),model.pin.problem ?? "") }
        try await once(.changeAccessPIN) { try expect(await model.setPin(pinRight,pinRight),model.pin.problem ?? "") }
        try await once(.turnOffPIN) { await model.turnOffPin(); try expect(model.pin.state == .off,"\(model.pin.state)") }
        try await once(.setAccessPIN) { try expect(await model.setPin(pinRight,pinRight),model.pin.problem ?? "") }
        for _ in 0..<2 {
            try await once(.export) {
                model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword); await model.makeExport()
                guard case .ready = model.backup.stage else { throw Failed(message:"no export: \(model.backup.problem ?? "")") }
                model.closeBackup()
            }
        }
        model.openDevices(); try await until("the devices") { model.desk.devices.count == 2 && !model.desk.loading }
        let other = model.desk.devices.first { !$0.isThis }!
        try await once(.removeDevice) { await model.askRemove(other); try expect(model.desk.question == .remove(other),"no warning") }
        model.desk.question = nil
        try await once(.removeDevice) {
            await model.askRemove(other)
            await model.answerCloud()               // Remove on the warning asks nothing more
            try await until("removed") { model.desk.devices.count == 1 }
        }
        // A no to Turn Off iCloud leaves it on and Settings open; a yes turns it off.
        gear.questions.refused = [.turnOffCloud]
        try await once(.turnOffCloud) { model.desk.question = .off; await model.answerCloud() }
        try expect(model.desk.status.on && model.settings && model.isOpen,"a no turned iCloud off")
        gear.questions.refused = []
        try await once(.turnOffCloud) { model.desk.question = .off; await model.answerCloud(); try expect(!model.desk.status.on,"still on") }

        // Start Over, Delete the iCloud Copy and Delete the Rest, on a device whose iCloud does not open with what it has.
        let sky = try Sky(), old = try Gear(sky); try await old.open(); _ = try await old.visit.connect(secret); await old.sync()
        let fresh = try Gear(sky), start = try await settingsOpen(fresh)
        @MainActor func asks(_ ask: Ask,_ run: @MainActor () async -> Void) async throws {
            let before = fresh.questions.asked.count
            await run()
            try expect(Array(fresh.questions.asked.dropFirst(before)) == [ask.text],"\(ask): asked \(fresh.questions.asked.dropFirst(before))")
        }
        for _ in 0..<2 { try await asks(.startOver) { start.desk.page = .connect; start.desk.question = .startOver; await start.answerCloud() } }
        try expect(start.desk.status.on,"Start Over did not turn iCloud on: \(start.desk.problem ?? "")")
        // Opening Delete the iCloud Copy only reads; the Delete on it asks, once in all.
        let before = fresh.questions.asked.count
        start.desk.page = nil; start.desk.question = .off; start.openErase(); try await until("the check") { start.desk.erase != nil }
        try expect(fresh.questions.asked.count == before && start.desk.page == .erase,"opening its page asked")
        try await asks(.eraseCloud) { await start.eraseCloud() }
        try expect(!start.desk.status.on && start.desk.erased != nil,"not deleted: \(start.desk.problem ?? "")")
        try await asks(.deleteRest) { await start.eraseCloud(rest:true) }
        try expect(start.settings && start.isOpen,"Settings closed")
    }
    await test("T-656 a yes from Face ID or Touch ID that arrives after a lock, or after Settings or the page closed, changes nothing, for every step of Settings") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        var tried: Set<Ask> = []
        for ask in Ask.settingsSteps { for late in ["in time","a lock","Settings closed","its page closed"] {
            // Start Over needs a device that is not connected, Delete the iCloud Copy one that is alone, and Delete the Rest an
            // erase that did not finish. "in time": the same step with nothing in between does change something.
            let sky = try Sky(), chain = Chain(), alone = [.eraseCloud,.deleteRest].contains(ask), all = try (0..<(alone ? 1 : 2)).map { _ in try Gear(sky,chain) }
            for each in all { try await each.open(); _ = try await each.visit.connect(secret); await each.sync() }
            let gear = ask == .startOver ? try Gear(sky) : all[0]
            _ = try await all[0].visit.save(demoCard("Alder"),adding:[demoPhoto("late")]); await settle(all)
            nonisolated(unsafe) var copied: [String] = []
            let scratch = try scratchFolder(); var phone = PhoneActions(); phone.scratch = { scratch }; phone.copy = { text,_ in copied.append(text) }
            let model = try await settingsOpen(gear,phone)
            if ask != .startOver { try await until("iCloud") { model.desk.status.on } }
            if [.changeAccessPIN,.turnOffPIN].contains(ask) { try expect(await model.setPin(pinWrong,pinWrong),model.pin.problem ?? "") }
            if ask == .deleteRest { chain.refuses = true; model.desk.page = .erase; await model.eraseCloud(); chain.refuses = false; try expect(model.desk.status.unfinished,"the erase finished: \(model.desk.problem ?? "")") }
            // The page that the step is on.
            switch ask {
            case .showKey, .copyKey, .changeKey: model.desk.page = .password
            case .setAccessPIN, .changeAccessPIN, .turnOffPIN: model.openPin(); await model.refreshPin()
            case .export: model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword)
            case .removeDevice: model.openDevices(); try await until("the devices") { model.desk.devices.count == 2 && !model.desk.loading }
            case .startOver: model.desk.page = .connect
            case .eraseCloud, .deleteRest: model.desk.page = .erase
            default: break
            }
            _ = await model.session!.sync()
            // What must stay: iCloud, the PIN, the key, the vault and the clipboard.
            let on = model.desk.status.on, keys = chain.all.count, before = try files(sky), pin = gear.pins.seal, key = await model.backupPassword(), vault = try Data(contentsOf:gear.device.folder.vault), asked = gear.questions.asked.count
            nonisolated(unsafe) let app = model
            if late != "in time" { gear.questions.around = {
                await MainActor.run {
                    if late == "a lock" { app.lock() } else if late == "Settings closed" { app.settings = false } else if ask == .export { app.closeBackup() } else { app.desk.page = app.desk.page == nil ? .copies : nil }
                }
            } }
            let other = model.desk.devices.first { !$0.isThis }
            switch ask {
            case .showKey: await model.showRecoveryKey()
            case .copyKey: await model.copyRecoveryKey()
            case .changeKey: model.desk.question = .changeKey; await model.answerCloud()
            case .setAccessPIN, .changeAccessPIN: let done = await model.setPin(pinRight,pinRight); try expect(done == (late == "in time"),"\(ask), \(late): set is \(done)")
            case .turnOffPIN: await model.turnOffPin()
            case .export: await model.makeExport()
            case .removeDevice: await model.askRemove(other!)
            case .startOver: model.desk.question = .startOver; await model.answerCloud()
            case .eraseCloud: await model.eraseCloud()
            case .deleteRest: await model.eraseCloud(rest:true)
            case .turnOffCloud: model.desk.question = .off; await model.answerCloud()
            default: throw Failed(message:"\(ask) has no test here")
            }
            gear.questions.around = nil; tried.insert(ask)
            try expect(gear.questions.asked.count == asked+1 && gear.questions.asked.last == ask.text,"\(ask) after \(late): asked \(gear.questions.asked.dropFirst(asked))")
            if late == "in time" {
                let now = await model.backupPassword(), shown = !copied.isEmpty || model.desk.key != nil || model.desk.question != nil || model.backup.file != nil
                let changed = try files(sky) != before || gear.pins.seal != pin || now != key || model.desk.status.on != on || chain.all.count != keys
                try expect(shown || changed,"\(ask) in time changed nothing: \(model.desk.problem ?? model.pin.problem ?? model.backup.problem ?? "")")
                continue
            }
            try await Task.sleep(for:.milliseconds(60))
            let name = "\(ask) after \(late)"
            try expect(chain.all.count == keys,"\(name): iCloud Keychain changed")
            try expect(try files(sky) == before,"\(name): iCloud changed"); try expect(gear.pins.seal == pin,"\(name): the Access PIN changed")
            try expect(try Data(contentsOf:gear.device.folder.vault) == vault,"\(name): the vault changed"); try expect(copied.isEmpty && model.desk.key == nil && model.desk.question == nil,"\(name): something was copied, shown or asked")
            try expect(try FileManager.default.contentsOfDirectory(atPath:scratch.path).isEmpty && model.backup.file == nil,"\(name): an export was written")
            if late == "a lock" { try expect(!model.isOpen,"\(name): not locked") } else { let now = await model.backupPassword(); try expect(model.isOpen && now == key && model.desk.status.on == on,"\(name): the key or iCloud changed") }
        } }
        try expect(tried == Set(Ask.settingsSteps),"not every step: \(tried)")
    }
    await test("T-657 a lock between the yes and the write of the Access PIN writes nothing, and one that comes during the write waits for the whole of it") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        for off in [false,true] {
            let gear = try Gear(try Sky()), model = try await settingsOpen(gear)
            if off { try expect(await model.setPin(pinWrong,pinWrong),model.pin.problem ?? "") }
            let before = gear.pins.seal; model.openPin(); await model.refreshPin()
            // After the answer the service looks whether the faces are still the same. The lock comes right then.
            nonisolated(unsafe) let app = model
            gear.faces.looks = { gear.faces.looks = nil; DispatchQueue.main.sync { MainActor.assumeIsolated { app.lock() } } }
            if off { await model.turnOffPin() } else { let done = await model.setPin(pinRight,pinRight); try expect(!done,"it says the PIN is set") }
            try expect(!model.isOpen && gear.pins.seal == before,"\(off ? "turned off" : "set") after the lock")
        }
        // The write has begun: ending waits until it is whole.
        let pass = StepPass(); nonisolated(unsafe) var steps: [String] = []
        let inside = DispatchSemaphore(value:0), done = DispatchSemaphore(value:0)
        Thread.detachNewThread { try? pass.run { inside.signal(); Thread.sleep(forTimeInterval:0.2); steps.append("written") }; done.signal() }
        inside.wait(); pass.end(); steps.append("ended"); done.wait()
        try expect(steps == ["written","ended"] && !pass.holds,"\(steps)")
        do { try pass.run { steps.append("late") }; throw Failed(message:"it ran after the end") } catch LockProblem.canceled {}
    }
    await test("T-639 Settings closes at the lock and forgets its secrets; closing it forgets them too; another app in front closes its page, not while a step runs; a card being sent stays until it is sent; an export is never written after the lock") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let (_,all) = try await pair(2), gear = all[0]
        _ = try await gear.visit.save(demoCard("Alder"),adding:[]); await settle(all)
        let scratch = try scratchFolder(); var phone = PhoneActions(); phone.scratch = { scratch }
        let model = try await settingsOpen(gear,phone)
        @MainActor func again() async throws { await model.unlock(); try await until("open again") { model.isOpen }; model.desk.page = nil; model.settings = true }
        // A typed File Password and a finished export.
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword)
        model.lock()
        try expect(!model.settings && model.backup.page == nil && model.backup.password.isEmpty && model.backup.again.isEmpty,"the File Password stayed through the lock")
        try await again()
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword); await model.makeExport()
        guard case .ready = model.backup.stage, let file = model.backup.file else { throw Failed(message:"no export: \(model.backup.problem ?? "")") }
        model.lock()
        let place = try scratchFolder().appendingPathComponent("kept.touchsafe")
        model.exportMoved(.success(place))          // the save panel answers after the lock
        try expect(!FileManager.default.fileExists(atPath:file.path) && !FileManager.default.fileExists(atPath:place.path) && model.backup.stage == .asking && model.backup.page == nil,"the export outlived the lock")
        // A shown Recovery Key, People, the PIN page with its words.
        try await again()
        model.desk.page = .password; await model.showRecoveryKey(); try expect(model.desk.key != nil,"no key")
        model.lock()
        try expect(model.desk.key == nil && model.desk.page == nil && !model.settings,"the key stayed through the lock")
        try await again()
        model.openPeople(); try await until("People") { model.people.book.me != nil }
        model.lock(); try expect(model.people.page == nil && !model.settings,"People stayed through the lock")
        // Done: Settings closes and forgets what a page held.
        try await again()
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword)
        model.settings = false
        try expect(model.backup.page == nil && model.backup.password.isEmpty,"closing Settings kept the File Password")

        // Another app in front (the Mac's click-away): the page closes with what it held, and the Settings list stays.
        model.settings = true
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword)
        model.backup.picking = true                 // the save panel is open: a step at work
        model.clickedAway()
        try expect(model.backup.page == .export && model.backup.password == exportPassword,"a click-away closed the page under a file panel")
        model.backup.picking = false
        model.clickedAway()
        try expect(model.settings && model.backup.page == nil && model.backup.password.isEmpty && model.isOpen,"a click-away: page \(String(describing:model.backup.page)), Settings \(model.settings)")
        model.desk.page = .password; await model.showRecoveryKey()
        model.clickedAway()
        try expect(model.settings && model.desk.page == nil && model.desk.key == nil,"the key stayed after a click-away")
        // Touch ID's dialog in front of the app is a step at work: a click-away then changes nothing.
        model.desk.page = .password
        gear.questions.around = { await MainActor.run { model.clickedAway() } }
        await model.showRecoveryKey()
        gear.questions.around = nil
        try expect(model.desk.page == .password && model.desk.key != nil,"a click-away during Touch ID closed the page")
        model.clickedAway()
        // A card that the share menu is still sending stays until the sending is over, Settings closes or the vault locks.
        @MainActor func sending() async throws -> URL {
            model.settings = true; model.openPeople(); try await until("People") { model.people.book.me != nil }
            model.go(.sendCard); try await until("the card") { model.people.cardFile != nil && !model.people.working }
            let card = model.people.cardFile!
            model.clickedAway()
            try expect(model.people.page == nil && model.settings && model.keptUntilSent == [card] && FileManager.default.fileExists(atPath:card.path),"the card being sent was erased by a click-away")
            return card
        }
        var card = try await sending()
        try expect(model.sendingOver(card) && !FileManager.default.fileExists(atPath:card.path) && model.keptUntilSent.isEmpty,"the card stayed after it was sent")
        try expect(!model.sendingOver(card),"a second report did something")
        card = try await sending(); model.settings = false
        try expect(!FileManager.default.fileExists(atPath:card.path) && model.keptUntilSent.isEmpty,"the card stayed after Settings closed")
        card = try await sending(); model.lock()
        try expect(!FileManager.default.fileExists(atPath:card.path) && model.keptUntilSent.isEmpty,"the card stayed after the lock")

        // Three minutes without use close Settings with the vault; a step at work is use.
        try await again()
        var clock = Date(timeIntervalSince1970:1_900_000_000)
        model.now = { clock }; model.touched()
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword); model.backup.picking = true
        clock += 170; model.tick(); clock += 170; model.tick()
        try expect(model.isOpen && model.settings,"locked while a file panel was open")
        model.backup.picking = false
        clock += 179; model.tick(); try expect(model.isOpen,"too early")
        clock += 2; model.tick()
        try expect(!model.isOpen && !model.settings && model.backup.password.isEmpty,"three minutes without use left Settings open")
    }
} }
