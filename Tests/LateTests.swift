import CryptoKit
import Foundation

// What finishes after a lock. Every step that reads the vault can be crossed by one, so each is held here at every answer it
// waits for, and the vault locks right then, or locks and is opened again. Nothing of the old visit may get onto the screens.

// Holds one answer of the vault back, once, until something has happened.
final class Hold: @unchecked Sendable {
    private let lock = NSLock()
    private var name: String?, then: (@MainActor @Sendable () async -> Void)?, count = 0
    var syncs: Int { lock.withLock { count } }
    var isSet: Bool { lock.withLock { name != nil } }
    func set(_ name: String,_ then: @escaping @MainActor @Sendable () async -> Void) { lock.withLock { (self.name,self.then) = (name,then) } }
    func clear() { lock.withLock { (name,then) = (nil,nil) } }
    // An answer that iCloud does not give, as when a picture does not come: it ends only when it is canceled, or after a minute.
    private var never: String?, waits = false
    var isWaiting: Bool { lock.withLock { waits } }
    func stop(_ name: String) { lock.withLock { never = name } }
    func arrive(_ name: String) async throws {
        guard lock.withLock({ waits = waits || never == name; return never == name }) else { return }
        try await Task.sleep(for:.seconds(60))
    }
    func pass(_ name: String) async {
        let act = lock.withLock { () -> (@MainActor @Sendable () async -> Void)? in
            if name == "sync" { count += 1 }
            guard self.name == name else { return nil }
            defer { (self.name,then) = (nil,nil) }
            return then
        }
        if let act { await Task { await act() }.value }           // of its own: the lock may cancel the step that waits here
    }
}
// A real vault, or the one of the demos, whose answers can be held back.
private struct HeldVault: VaultService {
    let inner: any VaultService, hold: Hold
    var exists: Bool { inner.exists }
    var unlockName: String { inner.unlockName }
    func open(_ reason: String) async throws -> any VaultSession { HeldSession(inner:try await inner.open(reason),hold:hold) }
    func clearLockout() async throws { try await inner.clearLockout() }
    func setAside() async throws { try await inner.setAside() }
    func eraseHere() async throws { try await inner.eraseHere() }
    func pinState() async -> PinState { await inner.pinState() }
    func confirm(_ reason: String) async throws { try await inner.confirm(reason) }
    func stillKnown() async throws { try await inner.stillKnown() }
}
private struct HeldSession: VaultSession {
    let inner: any VaultSession, hold: Hold
    private func after<T: Sendable>(_ name: String,_ work: () async throws -> T) async throws -> T {
        do { let done = try await work(); await hold.pass(name); return done } catch { await hold.pass(name); throw error }
    }
    private func after<T: Sendable>(_ name: String,_ work: () async -> T) async -> T { let done = await work(); await hold.pass(name); return done }
    func items() async -> [Item] { await after("items") { await inner.items() } }
    func trash() async -> Trash { await after("trash") { await inner.trash() } }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] { try await after("save") { try await inner.save(item,adding:adding) } }
    func photo(_ id: UUID) async throws -> Data { try await after("photo") { try await inner.photo(id) } }
    func change(_ change: TrashChange) async throws -> [Item] { try await after("change") { try await inner.change(change) } }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] { try await after("choose") { try await inner.choose(question,answer) } }
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport { try await inner.export(to:file,password:password,progress) }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported { try await after("importing") { try await inner.importing(file,progress) } }
    func shareItem(_ id: UUID,pictures: Bool,files: Bool) async throws -> ShareItem { try await inner.shareItem(id,pictures:pictures,files:files) }
    func people() async -> SharingBook { await inner.people() }
    func sharing<T: Sendable>(_ work: @escaping @Sendable (_ book: SharingBook,_ device: UUID,_ now: Int) throws -> (T,SharingBook)) async throws -> T { try await after("sharing") { try await inner.sharing(work) } }
    func take(_ received: ReceivedShare,as id: UUID,adding: [NewPhoto]) async throws -> [Item] { try await after("take") { try await inner.take(received,as:id,adding:adding) } }
    func connect(_ secret: CloudSecret) async throws -> [Item] { try await after("connect") { try await inner.connect(secret) } }
    func useThisAccount() async throws -> [Item] { try await after("useThisAccount") { try await inner.useThisAccount() } }
    func startedOver(_ secret: CloudSecret) async throws -> [Item] { try await after("startedOver") { try await inner.startedOver(secret) } }
    func changeKey(_ secret: CloudSecret) async throws { try await after("changeKey") { try await inner.changeKey(secret) } }
    func disconnect() async throws { try await after("disconnect") { try await inner.disconnect() } }
    func sync() async -> [Item] { await after("sync") { await inner.sync() } }
    func cloud() async -> CloudStatus { await after("cloud") { await inner.cloud() } }
    func cloudHasNews() async -> Bool { await after("cloudHasNews") { await inner.cloudHasNews() } }
    func finish() async { await inner.finish(); await hold.pass("finish") }
    func backupPassword() async -> String? { await after("key") { await inner.backupPassword() } }
    func notePasswordSaved() async throws { try await after("notePasswordSaved") { try await inner.notePasswordSaved() } }
    func isBackupPassword(_ password: String) async throws -> Bool { try await inner.isBackupPassword(password) }
    func devices() async -> [KnownDevice] { await after("devices") { await inner.devices() } }
    func rename(_ name: String) async throws { try await after("rename") { try await inner.rename(name) } }
    func remove(device: UUID) async throws { try await after("remove") { try await inner.remove(device:device) } }
    func copies() async -> [DailyCopy] { await after("copies") { await inner.copies() } }
    func items(in copy: DailyCopy) async throws -> [Item] { try await after("items in a copy") { try await inner.items(in:copy) } }
    func bring(_ item: UUID,from copy: DailyCopy,without: Set<UUID>) async throws -> Brought { try await hold.arrive("bring"); return try await after("bring") { try await inner.bring(item,from:copy,without:without) } }
    func oldItems(_ key: OldKey,without: Bool,while pass: StepPass) async throws -> OldItems { try await hold.arrive("oldItems"); return try await after("oldItems") { try await inner.oldItems(key,without:without,while:pass) } }
    func eraseCheck() async -> EraseCheck { await after("eraseCheck") { await inner.eraseCheck() } }
    func eraseCloud() async throws -> Erased { try await after("eraseCloud") { try await inner.eraseCloud() } }
    func eraseRest() async throws -> Erased { try await after("eraseRest") { try await inner.eraseRest() } }
}
// The cleaning of a picture, which takes a while.
private struct HeldPictures: PictureCleaner {
    let inner = ImagePictureCleaner(), hold: Hold
    func clean(_ data: Data) async throws -> CleanPicture { let done = try await inner.clean(data); await hold.pass("clean"); return done }
    func tidied(_ data: Data) async throws -> CleanPicture? { try await inner.tidied(data) }
}
// iCloud's own answers, before anything is in the vault.
private struct HeldCloud: CloudService {
    let inner: CloudBox, hold: Hold
    var isThere: Bool { true }
    func search(_ own: Data?) -> AsyncStream<CloudFinding> { inner.search(own) }
    func join(password: String?,_ own: Data?) async throws -> CloudSecret { let found = try await inner.join(password:password,own); await hold.pass("join"); return found }
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)? { try await hold.arrive("turnOn"); let found = try await inner.turnOn(); await hold.pass("turnOn"); return found }
    func newKey() async throws -> CloudSecret { let made = try await inner.newKey(); await hold.pass("newKey"); return made }
    func startOver(while pass: StepPass) async throws -> CloudSecret { try await inner.startOver(while:pass) }
    func undoStartOver() async throws { try await inner.undoStartOver() }
}

// What is on the screens, or in memory for them.
private struct OnScreens: Equatable {
    var items: [String], trash: [String], path: [UUID], page: CloudDesk.Page?, question: CloudDesk.Question?, backup: BackupDesk.Page?, people: PeopleDesk.Page?
    var devices: [KnownDevice], copies: [DailyCopy], erase: EraseCheck?, erased: Erased?, status: CloudStatus, key: Bool, problem: String?, working: Bool
    var settings: Bool, banner: String?, notice: String?, viewing: Bool, sharing: Bool, opened: Bool, offer: Bool, pictures: Int
    @MainActor init(_ m: AppModel) {
        (items,trash,path) = (m.items.map(\.title).sorted(),m.bin.trash.things.map(\.title).sorted(),m.path)
        (page,question,backup,people) = (m.desk.page,m.desk.question,m.backup.page,m.people.page)
        (devices,copies,erase,erased,status) = (m.desk.devices,m.desk.copies,m.desk.erase,m.desk.erased,m.desk.status)
        (key,problem,working) = (m.desk.key != nil,m.desk.problem,m.desk.working)
        (settings,banner,notice) = (m.settings,m.banner?.text,m.notice?.title)
        (viewing,sharing,opened,offer,pictures) = (m.viewing != nil,m.sharing != nil,m.opened != nil,m.bin.offer != nil,m.previews.count)
    }
    // What differs, by name.
    func other(than now: OnScreens) -> [String] {
        zip(Mirror(reflecting:self).children,Mirror(reflecting:now).children).compactMap { a,b in String(describing:a.value) == String(describing:b.value) ? nil : "\(a.label ?? "?") \(b.value)" }
    }
}

private let lateSecret = try! CloudFile.new()
@MainActor private func waits(_ what: String,_ ok: @MainActor () -> Bool) async throws {
    for _ in 0..<4000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }
    throw Failed(message:"never: \(what)")
}
// One step that waits: what has to be there before it, the answers it waits for, the step, and what it kept, seen at the next opening.
private struct LateCase {
    // Connected with another device, or alone; alone after an erase that did not finish; not connected, beside devices or before
    // any; and a vault with changes made apart.
    enum World { case two, alone, unfinished, off, fresh, apart }
    let name: String, at: [String], world: World
    var ready: @MainActor (AppModel) async throws -> Void = { _ in }
    let run: @MainActor (AppModel) async throws -> Void
    var kept: (@MainActor (AppModel,_ at: String) async -> Bool)?
    var next: @MainActor (AppModel) -> Void = { _ in }              // what the next visit has open
    var holdsUp = false         // the next visit's own round in iCloud waits for this one, and begins when it ends
}
extension LateCase.World {
    static let chip = shareChip("late-owner")
    // `running`: what the system is asked to give time for, and when that ends.
    @MainActor func open(_ hold: Hold,running: @escaping @MainActor @Sendable (String,Int) -> Void = { _,_ in }) async throws -> (AppModel,[AnyObject]) {
        let scratch = try scratchFolder(); var phone = PhoneActions(); phone.scratch = { scratch }
        phone.keepRunning = { name in running(name,1); return { running(name,-1) } }
        if self == .apart {
            let model = AppModel(Services(vault:HeldVault(inner:DemoVault(.apart),hold:hold),pictures:HeldPictures(hold:hold)),phone:phone)
            await model.start(); model.moved(to:.active); await model.takeStep(); try await waits("open") { model.isOpen }
            model.desk.page = nil
            return (model,[])
        }
        let sky = try Sky(), chain = Chain(), first = try Gear(sky,chain)
        try await first.open()
        let picture = CleanPicture(jpeg:try DemoPictures.card(Demo.full[0],.front),width:1586,height:1000)       // one that opens
        _ = try await first.visit.save(demoCard("Alder"),adding:[NewPhoto(picture:picture,side:.front)]); _ = try await first.visit.save(demoCard("Birch"),adding:[])
        var all = [first]
        if self != .fresh {
            _ = try await first.visit.connect(lateSecret); await first.sync()
            if self == .two {
                let other = try Gear(sky,chain); try await other.open(); _ = try await other.visit.connect(lateSecret); await other.sync(); all.append(other)
            }
            // A day later Birch is in the Trash, and still in the backup of the day before.
            first.device.now += 86_400
        }
        let birch = await first.visit.items().first { $0.title == "Birch" }!
        _ = try await first.visit.change(.delete(birch)); await first.sync(); if all.count > 1 { await all[1].sync(); await first.sync() }
        var gear = first
        if self == .off {
            gear = try Gear(sky); try await gear.open(); _ = try await gear.visit.save(demoCard("Cedar"),adding:[]); all.append(gear)
        }
        gear.visit = nil
        let model = AppModel(Services(vault:HeldVault(inner:gear.service,hold:hold),pictures:HeldPictures(hold:hold),cloud:HeldCloud(inner:gear.box,hold:hold),share:Self.chip),phone:phone)
        await model.start(); model.moved(to:.active); await model.takeStep(); try await waits("open") { model.isOpen }
        model.desk.page = nil
        if self == .two || self == .alone || self == .unfinished { try await waits("iCloud") { model.desk.status.on } }
        if self == .unfinished { chain.refuses = true; model.desk.page = .erase; await model.eraseCloud(); chain.refuses = false; try expect(model.desk.status.unfinished,"the erase finished") }
        return (model,all+[sky,chain])
    }
}
@MainActor private func title(_ model: AppModel,_ title: String) -> Item? { model.items.first { $0.title == title } }
@MainActor private func loaded(_ model: AppModel) async throws { try await waits("the page") { !model.desk.loading } }
// Another person's share for this device, and that person in People.
@MainActor private func shared(_ model: AppModel,made: Int? = nil,pictures: [SharedPicture] = []) async throws -> Data {
    let sender = shareChip("late-sender"), session = model.session!, now = Int(Date().timeIntervalSince1970)
    try await session.setName("Demo Owner")
    let card = try PersonShare.myCard(shareOwner("Riley Chen",sender),me:sender,now:now).card
    _ = try await session.addPerson(card,proven:true)
    let mine = try await session.myCard(LateCase.World.chip)
    return try ShareFile.seal(ShareItem(words:Record.words(demoCard("Lakeside")),pictures:pictures),to:mine.devices,from:"Riley Chen",card:card,made:made ?? shareMade+86_400,me:sender)
}
@MainActor private func lateCases() -> [LateCase] {
    nonisolated(unsafe) var item: Item?, thing: Trash.Thing?, copy: DailyCopy?, other: KnownDevice?, data = Data()
    let onBackups: @MainActor (AppModel) async throws -> Void = { m in
        m.settings = true; m.openCopies(); try await loaded(m)
        copy = m.desk.copies.last; try expect(copy != nil,"no daily backup")
        item = try await m.session!.items(in:copy!).first { $0.title == "Birch" }; try expect(item != nil,"Birch is not in the backup")
    }
    let onDevices: @MainActor (AppModel) async throws -> Void = { m in
        m.settings = true; m.openDevices(); try await loaded(m); other = m.desk.devices.first { !$0.isThis }; try expect(other != nil,"no other device")
    }
    return [
        LateCase(name:"Save",at:["save","trash"],world:.two,ready:{ m in m.add(.card); m.form!.item.title = "Cedar"; m.form!.item.fields[.number] = "4000 0000 0000 0002" },
                 run:{ m in await m.save(m.form!); try expect(m.form == nil,"what is saved could be saved again") },kept:{ m,_ in title(m,"Cedar") != nil }),
        LateCase(name:"Delete",at:["change","trash"],world:.two,ready:{ m in m.path = [title(m,"Alder")!.id]; m.askDelete(title(m,"Alder")!) },run:{ m in await m.answerTrash() },kept:{ m,_ in title(m,"Alder") == nil }),
        LateCase(name:"Put Back",at:["change","trash"],world:.two,ready:{ m in m.openTrash(); thing = m.bin.trash.things.first },run:{ m in await m.putBack(thing!) },kept:{ m,_ in title(m,"Birch") != nil }),
        LateCase(name:"Put Back after a deletion",at:["change","trash"],world:.two,ready:{ m in thing = m.bin.trash.things.first; m.bin.offer = .init(thing:thing!.id,title:"Birch") },run:{ m in await m.takeOffer() },kept:{ m,_ in title(m,"Birch") != nil }),
        LateCase(name:"Keep My Choice",at:["choose","trash"],world:.apart,ready:{ m in
            item = m.items.first { ($0.question?.texts.count ?? 0) > 1 }; m.openChoice(item!.id)
            m.choice.picks.text = item!.question!.texts[0].mark; m.choice.picks.photos = Set(item!.question!.photos.map(\.info.id))
        },run:{ m in await m.finishChoice(item!.question!) },kept:{ m,_ in m.item(item!.id)?.question == nil }),
        LateCase(name:"Import",at:["importing","items","trash"],world:.two,ready:{ m in
            let from = try DemoDevice(), visit = try await from.visit(), file = try scratchFolder().appendingPathComponent("late.touchsafe")
            _ = try await visit.save(demoCard("Elm"),adding:[]); _ = try await visit.export(to:file,password:exportPassword) { _ in true }
            m.settings = true; m.openImport(); await m.chooseImport(.success(file)); m.backup.password = exportPassword
        },run:{ m in await m.runImport() },kept:{ m,_ in title(m,"Elm") != nil }),
        LateCase(name:"Connect",at:["join","connect","notePasswordSaved","cloud"],world:.off,ready:{ m in m.desk.page = .connect },run:{ m in await m.connect(password:lateSecret.password) },
                 kept:{ m,at in await m.backupPassword() == (at == "join" ? nil : lateSecret.password) }),
        LateCase(name:"Get My Items",at:["oldItems","items","trash"],world:.off,ready:{ m in m.desk.page = .connect; m.desk.question = .oldItems(OldKey(password:lateSecret.password,certain:true,others:0,newest:nil)) },
                 run:{ m in await m.answerCloud() },kept:{ m,_ in let on = await m.backupPassword() != nil; return title(m,"Alder") != nil && !on }),
        LateCase(name:"Turn On",at:["turnOn","connect","cloud"],world:.fresh,ready:{ m in m.desk.page = .connect },run:{ m in await m.startCloud() },
                 kept:{ m,at in (await m.backupPassword() == nil) == (at == "turnOn") }),
        LateCase(name:"Use It",at:["useThisAccount"],world:.two,ready:{ m in m.desk.page = .connect },run:{ m in await m.useThisAccount() },kept:{ m,_ in await m.backupPassword() == lateSecret.password }),
        LateCase(name:"Rename this device",at:["rename","devices"],world:.two,ready:onDevices,run:{ m in _ = await m.renameDevice("Den") },
                 kept:{ m,_ in await m.session!.devices().first { $0.isThis }?.name == "Den" }),
        LateCase(name:"Remove a device",at:["remove","devices"],world:.two,ready:{ m in try await onDevices(m); m.desk.question = .remove(other!) },run:{ m in await m.answerCloud() }),
        LateCase(name:"Remove a device from Delete the iCloud Copy",at:["eraseCheck"],world:.two,ready:{ m in try await onDevices(m); m.desk.page = .erase; m.desk.question = .remove(other!) },run:{ m in await m.answerCloud() }),
        LateCase(name:"Devices",at:["devices"],world:.two,ready:{ m in m.settings = true },run:{ m in m.openDevices() }),
        LateCase(name:"Daily Backups",at:["copies"],world:.two,ready:{ m in m.settings = true },run:{ m in m.openCopies() }),
        LateCase(name:"One daily backup",at:["items in a copy"],world:.two,ready:onBackups,run:{ m in let list = await m.items(in:copy!); try expect(list == nil,"the items of a backup came out after the lock") }),
        LateCase(name:"Bring an item back",at:["bring","trash"],world:.two,ready:onBackups,run:{ m in await m.bring(item!,from:copy!) },kept:{ m,_ in title(m,"Birch") != nil }),
        LateCase(name:"Bring an item back without a picture",at:["bring","trash"],world:.two,ready:{ m in try await onBackups(m); m.desk.question = .backWithout(item!,copy!,PicturesAway(names:["Front picture of Birch"])) },run:{ m in await m.answerCloud() },kept:{ m,_ in title(m,"Birch") != nil }),
        LateCase(name:"Turn Off iCloud",at:["disconnect","cloud"],world:.two,ready:{ m in m.settings = true; m.desk.question = .off },run:{ m in await m.answerCloud() },kept:{ m,_ in await m.backupPassword() == nil }),
        LateCase(name:"Change Key",at:["newKey","changeKey","cloud"],world:.two,ready:{ m in m.settings = true; m.desk.page = .password; m.desk.question = .changeKey },run:{ m in await m.answerCloud() },
                 kept:{ m,at in (await m.backupPassword() == lateSecret.password) == (at == "newKey") }),
        LateCase(name:"Change Key, shown",at:["key"],world:.two,ready:{ m in m.settings = true; m.desk.page = .password; m.desk.question = .changeKey },run:{ m in await m.answerCloud() }),
        LateCase(name:"Start Over, shown",at:["key"],world:.two,ready:{ m in m.settings = true; m.desk.page = .connect; m.desk.question = .startOver },run:{ m in await m.answerCloud() }),
        LateCase(name:"Saved",at:["notePasswordSaved"],world:.two,ready:{ m in m.desk.page = .password },run:{ m in await m.passwordIsSaved() },kept:{ m,_ in await m.session!.cloud().passwordSaved }),
        LateCase(name:"Delete the iCloud Copy, opened",at:["eraseCheck"],world:.two,ready:{ m in m.settings = true },run:{ m in m.openErase() },next:{ m in m.desk.page = .erase }),
        LateCase(name:"Delete the iCloud Copy",at:["eraseCloud","cloud"],world:.alone,ready:{ m in m.settings = true; m.desk.page = .erase },run:{ m in await m.eraseCloud() },kept:{ m,_ in await m.backupPassword() == nil }),
        LateCase(name:"Delete the Rest",at:["eraseRest","cloud"],world:.unfinished,run:{ m in await m.eraseCloud(rest:true) },kept:{ m,_ in await !m.session!.cloud().unfinished }),
        LateCase(name:"A visit to iCloud",at:["sync","items","trash","cloud"],world:.two,run:{ m in m.syncNow() },holdsUp:true),
        LateCase(name:"The look every few seconds",at:["cloudHasNews"],world:.two,run:{ m in m.watchCloud() }),
        LateCase(name:"Add Item",at:["take","trash"],world:.two,ready:{ m in m.take(try await shared(m)); try await waits("the share: \(m.notice?.text ?? "")") { m.people.page == .received } },
                 run:{ m in await m.addReceived() },kept:{ m,_ in title(m,"Lakeside") != nil }),
        LateCase(name:"A share that is refused",at:["sharing"],world:.two,ready:{ m in data = try await shared(m,made:1_000_000_000) },run:{ m in m.take(data) }),
        LateCase(name:"A small picture",at:["photo"],world:.two,ready:{ m in item = title(m,"Alder") },run:{ m in let image = await m.loadPreview(item!.photos[0].id,Previews.row); try expect(image == nil,"a picture came out after the lock") }),
        LateCase(name:"A picture for the viewer",at:["photo"],world:.two,ready:{ m in item = title(m,"Alder") },run:{ m in
            do { _ = try await m.photo(item!.photos[0].id) } catch LockProblem.canceled { return }
            throw Failed(message:"a picture came out after the lock")
        }),
        LateCase(name:"Share a picture",at:["photo"],world:.two,ready:{ m in item = title(m,"Alder"); Remembered.toldSharing = true },run:{ m in await m.share(item!.photos[0].id,of:item!.id) }),
    ]
}

enum LateTests { @MainActor static func run() async {
    // A second opening of the same vault, with other things in it, so that a late list would show.
    @MainActor func openAgain(_ model: AppModel,_ hold: Hold,rests: Bool) async throws {
        let before = hold.syncs
        await model.unlock(); try await waits("open again") { model.isOpen }
        let here = model.here!
        var newer = demoCard("Newer"); newer.id = UUID()
        let gone = demoCard("Gone")
        _ = try await here.session.save(newer,adding:[]); _ = try await here.session.save(gone,adding:[])
        let list = try await here.session.change(.delete(gone)), trash = await here.session.trash()
        try expect(model.show(list,trash,readIn:here),"the new visit shows nothing")
        if rests { try await quiet(model,hold,after:before) }
        (model.desk.page,model.desk.question,model.settings,model.notice) = (nil,nil,false,nil)
        model.path = [newer.id]
    }
    // Until iCloud rests: the round that every opening begins by itself, with iCloud on, has come and gone. `after`: the rounds before.
    @MainActor func quiet(_ model: AppModel,_ hold: Hold,after before: Int) async throws {
        let on = await model.backupPassword() != nil && model.hasCloud
        try await waits("iCloud at rest") { !model.desk.running && (!on || hold.syncs > before) }
        try await Task.sleep(for:.milliseconds(20))         // what the opening does beside it
        try await waits("iCloud at rest") { !model.desk.running }
    }
    let cases = lateCases()
    await test("T-660 whatever finishes after a lock shows nothing: no item, Trash, device, backup, page, word or picture of the visit that ended, neither on the lock screen nor in the next visit, which begins no sync for it either; what was saved stays saved") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        var wrong: [String] = [], count = 0
        for one in cases { for at in one.at { for again in [false,true] {
            let name = "\(one.name), at \(at), \(again ? "opened again" : "locked")", hold = Hold(); count += 1
            let (model,keep) = try await one.world.open(hold)
            _ = keep
            try await quiet(model,hold,after:0)
            try await one.ready(model)
            try await waits("iCloud at rest") { !model.desk.running }
            nonisolated(unsafe) var before: OnScreens?, syncs = 0, trouble: Error?
            nonisolated(unsafe) let app = model
            hold.set(at) {
                app.lock()
                do { if again { try await openAgain(app,hold,rests:!one.holdsUp); one.next(app) } } catch { trouble = error }
                (before,syncs) = (OnScreens(app),hold.syncs)
            }
            do { try await one.run(model) } catch let failed as Failed { wrong.append("\(name): \(failed.message)") }
            for _ in 0..<400 where before == nil { try await Task.sleep(for:.milliseconds(5)) }
            hold.clear()
            if let trouble { throw trouble }
            guard let before else { throw Failed(message:"\(name): never got there, so this proves nothing") }
            for _ in 0..<8 { try await Task.sleep(for:.milliseconds(5)) }
            var now = OnScreens(model)
            if one.holdsUp, again { now.status = before.status }
            let other = before.other(than:now)
            if !other.isEmpty { wrong.append("\(name): \(other.joined(separator:", "))") }
            if hold.syncs != syncs, !(one.holdsUp && again) { wrong.append("\(name): a sync began") }
            if !again { try expect(!model.isOpen && before.items.isEmpty && before.trash.isEmpty,"\(name): not locked") }
            // What it saved by then is there at the next opening.
            if let kept = one.kept {
                if !model.isOpen { await model.unlock(); try await waits("open") { model.isOpen } }
                if await !kept(model,at) { wrong.append("\(name): what was saved is gone") }
            }
            model.lock()
        } } }
        try expect(wrong.isEmpty,"\(wrong.count) wrong in \(count):\n         "+wrong.joined(separator:"\n         "))
    }
    await test("T-670 Add Item works in the opening it was touched in: a lock and an unlock while a picture of the share is cleaned save nothing, and the share can be added again") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let hold = Hold(), (model,keep) = try await LateCase.World.two.open(hold); _ = keep
        try await quiet(model,hold,after:0)
        let data = try await shared(model,pictures:[SharedPicture(data:try DemoPictures.card(Demo.full[0],.front),side:.front,width:1586,height:1000)])
        nonisolated(unsafe) let app = model
        nonisolated(unsafe) var opened = false
        model.take(data); try await waits("the share: \(model.notice?.text ?? "")") { model.people.page == .received }
        hold.set("clean") { app.lock(); await app.unlock(); opened = app.isOpen }
        await model.addReceived()
        try expect(opened && model.isOpen,"never got there, so this proves nothing")
        let items = await model.session!.items()
        try expect(!items.contains { $0.title == "Lakeside" },"the next opening saved the item of the one before")
        try expect(model.people.page == nil && model.path.isEmpty && model.banner == nil && !model.people.working,"it shows \(String(describing:model.people.page)) \(model.banner?.text ?? "")")
        model.take(data); try await waits("the share again: \(model.notice?.text ?? "")") { model.people.page == .received }
        await model.addReceived()
        try expect(title(model,"Lakeside")?.photos.count == 1,"not added at the second time: \(model.people.problem ?? "")")
        model.lock()
    }
    await test("T-671 a picture or file that is still on its way into a form at a lock is dropped, from Photos, Files, a drop, the camera or the cutting screen, whether it is being read, cleaned or cut; the form keeps what it has and says what did not arrive, and it can be added again at once") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let picture = try DemoPictures.card(Demo.full[0],.front), file = Arriving.file(.file(Data("made up".utf8),name:"Lease.pdf",type:"com.adobe.pdf"))
        // Each at the moment of the lock. `keeps`: the cutting screen is still there with its picture, so nothing is missing.
        struct Way { let name: String, at: String; var keeps = false, first = 0; let run: @MainActor (AppModel,CardForm,Hold) async -> Void }
        let ways = [
            Way(name:"a file being read",at:"read") { m,f,h in await m.bring(into:f,[{ await h.pass("read"); return file }]) },
            Way(name:"a picture being read",at:"read") { m,f,h in await m.bring(into:f,[{ await h.pass("read"); return .picture(picture) }]) },
            Way(name:"a read that fails late",at:"read") { m,f,h in await m.bring(into:f,[{ await h.pass("read"); throw Problem("late") }]) },
            Way(name:"the second of three dropped",at:"read",first:1) { m,f,h in await m.bring(into:f,[{ file },{ await h.pass("read"); return file },{ file }]) },
            Way(name:"a side from the camera",at:"clean") { m,f,h in _ = await m.take(Scanned(jpeg:picture,side:.front),into:f) },
            Way(name:"pages",at:"clean") { m,f,h in await m.take([picture,picture],into:f) },
            Way(name:"a cut",at:"clean",keeps:true) { m,f,h in await m.cut(picture,into:f); f.cutting?.edit.turn(right:true); await m.finishCutting(f) }]
        for way in ways { for (isNew,again) in [(true,false),(true,true),(false,false),(false,true)] {
            let what = "\(way.name), \(isNew ? "a new item" : "an item"), \(again ? "opened again" : "locked")", hold = Hold(), (model,keep) = try await LateCase.World.alone.open(hold); _ = keep
            try await quiet(model,hold,after:0)
            if isNew { model.add(.card) } else { model.edit(title(model,"Alder")!.id) }
            guard let form = model.form else { throw Failed(message:"no form") }
            let before = form.shots.count+way.first
            nonisolated(unsafe) let app = model, held = form
            nonisolated(unsafe) var there: (form: Bool,shots: Int,busy: Bool,problem: String?)?
            hold.set(way.at) { app.lock(); if again { await app.unlock() }; there = (app.form === held,held.shots.count,held.busy,held.problem) }
            await way.run(model,form,hold)
            for _ in 0..<600 where there == nil { try await Task.sleep(for:.milliseconds(5)) }
            guard let there else { throw Failed(message:"\(what): never got there, so this proves nothing") }
            try expect(there.form && !there.busy && there.shots == before,"\(what), at the lock: the form is \(there.form ? "there" : "gone"), busy \(there.busy), \(there.shots) pictures")
            try await Task.sleep(for:.milliseconds(30))
            if !model.isOpen { await model.unlock() }
            try expect(model.isOpen && model.form === form && form.shots.count == before && !form.busy,"\(what): \(form.shots.count) pictures in the form, before \(before)")
            try expect((form.cutting != nil) == way.keeps && form.problem == (way.keeps ? nil : CardForm.dropped),"\(what): it says \(form.problem ?? "nothing")")
            // And once more, now without a lock
            form.cutting = nil
            await model.bring(into:form,[{ file }]); try expect(form.shots.count == before+1 && form.problem == nil,"\(what): it cannot be added again")
            model.form = nil; model.lock()
        } }
        // The camera page: the camera ends at a lock, and what was chosen in its place from Photos is dropped with it.
        let (model,_,_) = await opened(.demo(.full))
        await model.takeStep(); model.add(.card); let form = model.form!; model.scan(form); guard let scan = form.scan else { throw Failed(message:"no camera page") }
        nonisolated(unsafe) let app = model
        await model.bring(into:form,scan) { await MainActor.run { app.lock() }; return picture }
        try expect(form.cutting == nil && form.scan == nil && form.problem == CardForm.dropped && !form.busy,"the camera page: \(form.problem ?? "nothing")")
    }
    await test("T-675 a copy of Save as File that the app did not live to finish is said once, at the next opening") {
        defer { (Remembered.copyRuns,Remembered.copyCut) = (false,false) }
        for cut in [true,false] {
            Remembered.copyRuns = cut
            // Started and ended again before anybody unlocked it: it is still said later.
            let early = AppModel(.demo(.full)); await early.start(); try expect(!Remembered.copyRuns && Remembered.copyCut == cut,"a start without an unlock forgets it")
            let (model,_,_) = await opened(.demo(.full))
            await model.takeStep(); try expect(model.isOpen && (model.notice?.title == "Your last file may not be saved") == cut,"it says \(model.notice?.title ?? "nothing")")
            model.lock(); await model.unlock(); try expect(model.notice == nil,"said twice")
            model.lock()
        }
    }
    // The opened vault itself, its key and everything decrypted in it. nil: nobody holds it anymore.
    @MainActor func realVault(_ model: AppModel) throws -> VaultVisit {
        guard let visit = (model.session as? HeldSession)?.inner as? VaultVisit ?? model.session as? VaultVisit else { throw Failed(message:"not a real vault") }
        return visit
    }
    @MainActor func goes(_ what: String,_ visit: () -> VaultVisit?) async throws {
        let start = ContinuousClock.now
        for _ in 0..<600 where visit() != nil { try await Task.sleep(for:.milliseconds(5)) }
        try expect(visit() == nil,"\(what): the opened vault is still in memory \(ContinuousClock.now-start) after the lock")
    }
    await test("T-664 a lock ends every wait for Face ID or Touch ID and for iCloud, so the opened vault goes out of memory at once and not when somebody answers; a panel that stays open does not keep it either") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let steps: [(ask: Ask,run: @MainActor (AppModel) async -> Void)] = [
            (.showPIN,{ m in let item = title(m,"Cedar")!; m.path = [item.id]; await m.reveal(.pin,of:item) }),
            (.copySSN,{ m in let item = title(m,"Number")!; m.path = [item.id]; await m.copyProtected(.ssn,of:item) }),
            (.showKey,{ m in m.settings = true; m.desk.page = .password; await m.showRecoveryKey() }),
            (.copyKey,{ m in m.settings = true; m.desk.page = .password; await m.copyRecoveryKey() }),
            (.export,{ m in m.settings = true; m.openExport(); (m.backup.password,m.backup.again) = (exportPassword,exportPassword); await m.makeExport() }),
            (.setAccessPIN,{ m in m.settings = true; m.openPin(); _ = await m.setPin(Demo.accessPin,Demo.accessPin) }),
            (.removeDevice,{ m in m.settings = true; m.desk.page = .devices; await m.askRemove(KnownDevice(id:UUID(),name:"Other",isThis:false,lastSeen:nil)) }),
            (.turnOffCloud,{ m in m.settings = true; m.desk.question = .off; await m.answerCloud() }),
            (.changeKey,{ m in m.settings = true; m.desk.page = .password; m.desk.question = .changeKey; await m.answerCloud() }),
            (.startOver,{ m in m.settings = true; m.desk.question = .startOver; await m.answerCloud() }),
            (.eraseCloud,{ m in m.settings = true; m.desk.page = .erase; await m.eraseCloud() })]
        for (ask,run) in steps {
            let gear = try Gear(try Sky()); try await gear.open()
            var card = demoCard("Cedar"); card.fields[.pin] = "1234"
            var number = Item(kind:.socialSecurity); number.title = "Number"; number.fields[.ssn] = "912345678"
            _ = try await gear.visit.save(card,adding:[]); _ = try await gear.visit.save(number,adding:[])
            _ = try await gear.visit.connect(lateSecret); await gear.sync(); gear.visit = nil
            let scratch = try scratchFolder(); var phone = PhoneActions(); phone.scratch = { scratch }
            let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box),phone:phone)
            await model.start(); model.moved(to:.active); await model.takeStep(); try await waits("open") { model.isOpen }
            try await waits("iCloud") { model.desk.status.on && !model.desk.running }
            // Nobody answers. The question is still up when the vault locks.
            nonisolated(unsafe) var asked = false
            gear.questions.refused = Set(Ask.allCases)
            gear.questions.around = { asked = true; for _ in 0..<4000 where !Task.isCancelled { try? await Task.sleep(for:.milliseconds(5)) } }
            var panel = SystemPanel(); panel.show(model); try expect(panel.open,"no panel")
            weak var visit = try realVault(model)
            let step = Task { await run(model) }
            try await waits("the question \(ask)") { asked }
            try expect(gear.questions.asked.last == ask.text && visit != nil,"asked \(gear.questions.asked.last ?? "nothing") for \(ask)")
            model.lock()
            try await goes("\(ask)") { visit }
            await step.value
            try expect(!panel.answer(model) {} && !model.isOpen && model.banner == nil && model.notice == nil,"\(ask): something came after the lock")
        }
        for (name,world) in [("bring",LateCase.World.two),("turnOn",.fresh),("oldItems",.off)] {
            let hold = Hold(), (model,keep) = try await world.open(hold); _ = keep
            try await quiet(model,hold,after:0)
            weak var visit = try realVault(model)
            hold.stop(name)
            if name == "bring" {
                model.settings = true; model.openCopies(); try await loaded(model)
                let copy = model.desk.copies.last!, item = try await model.session!.items(in:copy).first { $0.title == "Birch" }!
                Task { await model.bring(item,from:copy) }
            } else if name == "oldItems" {
                model.desk.page = .connect; model.desk.question = .oldItems(OldKey(password:lateSecret.password,certain:true,others:0,newest:nil)); Task { await model.answerCloud() }
            } else { model.desk.page = .connect; Task { await model.startCloud() } }
            try await waits("the wait of \(name)") { hold.isWaiting }
            model.lock()
            try await goes(name) { visit }
        }
    }
    await test("T-665 the door that waits for the Recovery Key after the faces changed locks after three minutes without use, and lets go of the vault behind it") {
        let gear = try Gear(try Sky()); try await gear.open(); _ = try await gear.visit.connect(lateSecret); await gear.sync(); gear.visit = nil
        gear.faces.now = Data("two".utf8)
        let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box))
        var now = Date(timeIntervalSince1970:1_800_000_000); model.now = { now }
        await model.start(); model.moved(to:.active); await model.takeStep()
        try await waits("the question") { model.asksBackupPassword }
        try expect(model.entered == now,"the answer to Face ID or Touch ID is no use")          // what the Mac counts from, see T-678
        now += 170; model.tick(); try expect(model.asksBackupPassword,"locked too early")
        model.touched(); now += 170; model.tick(); try expect(model.asksBackupPassword,"a touch is not use")
        now += 11; model.tick()
        try expect(!model.asksBackupPassword && !model.isOpen,"the vault still waits behind the door")
        await model.takeStep(); try await waits("the question again") { model.asksBackupPassword }
        try await model.prove(lateSecret.password); try expect(model.isOpen,"the Recovery Key does not open it anymore")
        model.lock()
    }
    await test("T-666 a lock while the first visit to iCloud still runs lets it finish in the time that the system gives, and so does one in the middle of a step that changes iCloud") {
        for step in ["sync","disconnect"] {
            nonisolated(unsafe) var running: [String:Int] = [:], began: [String] = [], known = true, late: [String:Int]?
            let hold = Hold(), (model,keep) = try await LateCase.World.two.open(hold) { running[$0,default:0] += $1; if $1 > 0 { began.append($0) } }; _ = keep
            try await quiet(model,hold,after:0)
            nonisolated(unsafe) let app = model
            let act: @MainActor @Sendable () async -> Void = { known = app.desk.status.on; let before = running; began = []; app.lock(); try? await Task.sleep(for:.milliseconds(20)); late = before.merging(running) { max($0,$1) }; for name in began { late?[name] = 1 } }
            if step == "sync" { model.lock(); hold.set(step,act); await model.unlock() }
            else { model.settings = true; model.desk.question = .off; hold.set(step,act); await model.answerCloud() }
            try await waits(step) { late != nil }
            try expect(known == (step != "sync") && !model.isOpen,"\(step): iCloud was known already, so this proves nothing")
            try expect(late?[step == "sync" ? "Sending to iCloud" : "iCloud"] == 1,"\(step): the system was not asked for time: \(late ?? [:])")
            try await waits("\(step): the end of that time") { running.values.allSatisfy { $0 == 0 } }
        }
    }
    await test("T-667 the 6 words are derived from public keys and fingerprints alone: no name and nothing of People goes to the other thread, and the words stay the same") {
        let ann = shareChip("t667-ann"), ben = shareChip("t667-ben")
        var book = try shareOwner("Ann Harbor",ann)
        let made = try PersonShare.myCard(book,me:ann,now:shareMade); book = made.book
        let reply = try PersonShare.reply(to:made.card,in:shareOwner("Ben Lakeside",ben),me:ben,now:shareMade).card
        for (seed,words) in [(try book.seed(for:reply),try book.words(for:reply)),(try made.card.seed,try made.card.words),(try reply.seed(answering:made.card),try reply.words(answering:made.card))] {
            let held = Mirror(reflecting:seed).children.map(\.value), bytes = held.compactMap { $0 as? Data }.reduce(Data(),+), texts = held.compactMap { $0 as? String }
            try expect(held.count == 2 && bytes.count >= 64 && texts.allSatisfy { $0.hasPrefix("TouchSafe/words/") },"it takes along \(held)")
            try expect(bytes.range(of:Data("Harbor".utf8)) == nil && bytes.range(of:Data("Lakeside".utf8)) == nil,"a name goes along")
            let again = try await AppModel.words(seed); try expect(again == words && words.count == 6,"other words: \(words)")
        }
    }
    await test("T-668 no page about iCloud comes over a share that opened the app or over its reading screen: the first offer waits for the next opening, and a question about iCloud for the end of the share's page") {
        defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        // The offer of a new vault without iCloud
        for file in [false,true] {
            UserDefaults.standard.removeObject(forKey:"cloudOffered")
            let gear = try Gear(try Sky()), me = LateCase.World.chip; try await gear.open(); _ = try await gear.visit.save(demoCard("Cedar"),adding:[]); gear.visit = nil
            let model = AppModel(Services(vault:gear.service,pictures:ImagePictureCleaner(),cloud:gear.box,share:me))
            if file { model.people.reading = 1 }
            await model.start(); model.moved(to:.active); try await waits("open") { model.isOpen }
            if file {
                for _ in 0..<40 { try await Task.sleep(for:.milliseconds(5)); try expect(model.opensFile && model.desk.page == nil,"the offer lies over the reading screen") }
                try expect(!UserDefaults.standard.bool(forKey:"cloudOffered"),"the offer is spent")
                model.people.reading = 0; model.settleOpening(); model.lock(); await model.unlock()
            }
            try await waits("the offer") { model.desk.page == .connect }
            model.lock()
        }
        // Another device made the iCloud copy with an older key: that asks once, after the page of the share.
        UserDefaults.standard.set(true,forKey:"cloudOffered")
        let hold = Hold(), (model,keep) = try await LateCase.World.two.open(hold); try await quiet(model,hold,after:0)
        let data = try await shared(model), sky = keep.compactMap { $0 as? Sky }.first!
        model.take(data); try await waits("the share: \(model.notice?.text ?? "")") { model.people.page == .received }
        for name in sky.names() where CloudName.device(in:name) != nil || name.hasPrefix("History") { try? FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)) }
        try await waits("the news") { model.syncNow(); return model.desk.status.gone }
        for _ in 0..<20 { try await Task.sleep(for:.milliseconds(5)); try expect(model.desk.page == nil && model.people.page == .received,"the page about iCloud lies over the share") }
        model.closeReceived(); model.watchCloud()
        try await waits("the question about iCloud") { model.desk.page == .connect }
        model.desk.page = nil; model.watchCloud(); try await Task.sleep(for:.milliseconds(100)); try expect(model.desk.page == nil,"it asks twice")
        model.lock(); await model.unlock(); try await quiet(model,hold,after:0); model.watchCloud(); try await Task.sleep(for:.milliseconds(100))
        try expect(model.isOpen && model.desk.status.gone && model.desk.page == nil,"it asks again at the next opening")
        model.lock()
        // It waits for a form and for another page too, and when a lock comes first, for the next opening.
        for front in ["form","page","backup page","people page","share, then a lock","a lock before it was seen"] {
            Remembered.toldGone = false
            let hold = Hold(), (model,keep) = try await LateCase.World.two.open(hold); try await quiet(model,hold,after:0)
            let sky = keep.compactMap { $0 as? Sky }.first!
            switch front {
            case "form": model.add(.card); model.form!.item.title = "Typed"
            case "page": model.settings = true; model.openDevices(); try await loaded(model)
            case "backup page": model.settings = true; model.openExport()
            case "people page": model.settings = true; model.openPeople()
            case "share, then a lock": model.take(try await shared(model)); try await waits("the share") { model.people.page == .received }
            default: break
            }
            for name in sky.names() where CloudName.device(in:name) != nil || name.hasPrefix("History") { try? FileManager.default.removeItem(at:sky.url.appendingPathComponent(name)) }
            if front == "a lock before it was seen" {
                nonisolated(unsafe) let app = model
                // The vault has noted it, and the screens have not looked yet.
                for _ in 0..<400 where !model.desk.status.gone { hold.set("sync") { if await !app.session!.cloud().on { app.lock() } }; model.syncNow(); try await Task.sleep(for:.milliseconds(10)); if !model.isOpen { break } }
                hold.clear(); try expect(!model.isOpen && !Remembered.toldGone,"it was seen, so this proves nothing")
            } else {
                try await waits("the news behind \(front)") { model.syncNow(); return model.desk.status.gone }
                for _ in 0..<10 { model.watchCloud(); try await Task.sleep(for:.milliseconds(5)); try expect(model.desk.page != .connect,"\(front): the page about iCloud lies over it") }
            }
            switch front {
            case "form": model.form = nil
            case "page": model.desk.page = nil; model.settings = false
            case "backup page", "people page": try expect(!Remembered.toldGone,"\(front): it counts as shown"); model.settings = false
            default: model.lock(); await model.unlock()
            }
            try await waits("the question after \(front)") { model.watchCloud(); return model.desk.page == .connect }
            try expect(model.isOpen && Remembered.toldGone,"\(front): shown, and not noted"); model.lock()
        }
        Remembered.toldGone = false
    }
    await test("T-661 a panel of the system for choosing or saving that answers after a lock, or in the next opening, brings nothing in: no file to import, no word about an export, no picture in a form that was kept; in its own opening it does") {
        let card = try DemoPictures.card(Demo.full[0],.front), place = try scratchFolder(), chosen = place.appendingPathComponent("chosen.touchsafe"), maker = try DemoDevice(), visit = try await maker.visit()
        _ = try await visit.save(demoCard("Elm"),adding:[]); _ = try await visit.export(to:chosen,password:exportPassword) { _ in true }
        // Each page as the person left it, and what the page does with the answer.
        let pages: [(name: String,ready: @MainActor (AppModel) -> Void,answer: @MainActor (AppModel) async -> Void,took: @MainActor (AppModel) -> Bool)] = [
            ("Import",{ m in m.settings = true; m.openImport() },{ m in await m.chooseImport(.success(chosen)) },{ m in m.backup.source != nil }),
            ("Import, refused",{ m in m.settings = true; m.openImport() },{ m in await m.chooseImport(.failure(CocoaError(.fileReadNoPermission))) },{ m in m.backup.problem != nil }),
            ("Export",{ m in m.settings = true; m.showBackup(.export,.ready(.demo)) },{ m in m.exportMoved(.success(chosen)) },{ m in m.backup.stage == .stored(.demo) }),
            ("Export, refused",{ m in m.settings = true; m.showBackup(.export,.ready(.demo)) },{ m in m.exportMoved(.failure(CocoaError(.fileWriteNoPermission))) },{ m in m.backup.problem != nil }),
            // Typed work stays through a lock, so the same form is there in the next opening.
            ("a file for a form",{ m in if m.form == nil { m.add(.card); m.form!.item.title = "Cedar" } },{ m in await m.arrive(.file(NewPhoto(picture:CleanPicture(jpeg:Data("made up".utf8),width:0,height:0),side:.other,file:FileInfo(name:"Lease.pdf",type:"com.adobe.pdf",size:7))),into:m.form!) },{ m in !m.form!.shots.isEmpty }),
            ("a picture for a form",{ m in if m.form == nil { m.add(.card); m.form!.item.title = "Cedar" } },{ m in await m.cut(card,into:m.form!) },{ m in m.form!.cutting != nil })]
        for (name,ready,answer,took) in pages { for (how,late) in [("in its own opening",false),("locked",true),("opened again",true)] {
            let (model,_,_) = await opened(.demo(.full))
            await model.takeStep(); try expect(model.isOpen,"not open")
            ready(model)
            var panel = SystemPanel()
            try expect(!panel.answer(model) {},"a panel that was never asked for may answer")
            panel.show(model); try expect(panel.open,"the panel does not open")
            if late { model.lock() }
            if how == "opened again" { await model.unlock(); try expect(model.isOpen,"not open again"); ready(model) }
            var used = false
            panel.answer(model) { used = true }
            if used { await answer(model) }
            try expect(late ? !used && (!model.isOpen || !took(model)) : took(model),"\(name), \(how): \(used ? "the answer came in" : "the answer is lost")")
            if how == "locked" { var next = SystemPanel(); next.show(model); try expect(!next.open && !next.answer(model) {},"a panel opens over the lock screen") }
            model.lock()
        } }
    }
} }
