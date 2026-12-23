import CryptoKit
import Foundation

// A lock ends every wait for iCloud, and what waited holds neither the opened vault nor a key. What was changed still goes out.

// A device whose sight of iCloud can be held at one place, and is counted.
private final class Watched: @unchecked Sendable {
    let sky: Sky, chain = Chain(), device: DemoDevice
    private(set) var box: CloudBox!, service: DeviceVaultService!
    private let lock = NSLock()
    private var looks = 0, watching = 0, hold: (@Sendable () -> Void)?
    var rounds: Int { lock.withLock { looks } }             // a round looks once which account it is, when nothing is late
    var watches: Int { lock.withLock { watching } }
    func atTheEnd(_ then: @escaping @Sendable () -> Void) { lock.withLock { hold = then } }      // once, after the file was written
    private func taken() -> (@Sendable () -> Void)? { lock.withLock { let now = hold; hold = nil; return now } }
    private func count(_ n: Int) { lock.withLock { watching += n } }
    init(_ sky: Sky,patience: TimeInterval = 0) throws {
        self.sky = sky; device = try DemoDevice()
        let real = sky.sight(); var sight = real
        sight.account = { [weak self] in if let self { self.lock.withLock { self.looks += 1 } }; return real.account() }
        sight.watch = { [weak self] queue,report in
            self?.count(1)
            let stop = real.watch(queue,report)
            return { stop(); self?.count(-1) }
        }
        sight.left = { [weak self] file in self?.taken()?(); return real.left(file) }
        let device = device, box = CloudBox(sight:sight,keys:chain.keys,faces:Faces().guarded,pace:0.01,patience:patience)
        self.box = box
        service = DeviceVaultService(folder:device.folder,check:DeviceCheck(name:{ "Face ID" },person:{ _ in { file in
            guard FileManager.default.fileExists(atPath:file.path) else { return (nil,DemoDevice.blank,device.key) }
            let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),device.key)
        } },passcode:{ _ in }),clock:{ device.now },note:NoteKeeper(read:{ device.note },write:{ device.note = $0 },remove:{ device.note = nil }),cloud:box)
    }
    // What its file in iCloud lists
    func titles(_ key: CloudSecret) throws -> [String] {
        let data = try Data(contentsOf:sky.url.appendingPathComponent(CloudName.device(try device.saved().device)))
        guard case .json(let json) = CloudFile.open(data,key:key.key) else { return ["it does not open"] }
        return try News(json).body.list.map(\.title).sorted()
    }
}
@MainActor private func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
private func seconds(_ work: () async -> Void) async -> Double {
    let start = ContinuousClock.now; await work(); let took = ContinuousClock.now-start
    return Double(took.components.seconds)+Double(took.components.attoseconds)/1e18
}
private final class Weak: @unchecked Sendable { weak var it: AnyObject?; init(_ it: Any?) { self.it = it as AnyObject? } }
// What a page that connects has been told so far
private final class Told: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [CloudFinding] = []
    var list: [CloudFinding] { lock.withLock { all } }
    func add(_ one: CloudFinding) { lock.withLock { all.append(one) } }
}

enum LockedCloudTests { @MainActor static func run() async {
    let key = try! CloudFile.new()

    await test("T-717 a lock ends the wait for late device files in the first round of a visit: the vault is let go at once and not after five seconds, and what was changed still goes out") {
        let sky = try Sky(), other = try Gear(sky), one = try Watched(sky)
        try await other.open(); _ = try await other.visit.connect(key); await other.sync()
        var visit: (any VaultSession)? = try await one.service.open("test")
        _ = try await visit!.connect(key); _ = await visit!.sync(); await visit!.finish()
        // The other device's file is not here now, so the first round of the next opening waits for it.
        sky.late = [try other.name]; visit = try await one.service.open("test")
        let held = Weak(visit)
        _ = try await visit!.save(demoCard("Alder"),adding:[])
        let inRound = visit!, round = Task { _ = await inRound.sync() }
        try await Task.sleep(for:.milliseconds(300))
        let took = await seconds { await inRound.finish(); await round.value }
        try expect(took < 1.5,"it went on for \(took) seconds after the lock")
        try expect(try one.titles(key) == ["Alder"],"what was changed did not go out")
        visit = nil; try expect(held.it != nil,"it was not held, so this proves nothing")
    }
    await test("T-718 a lock during a round begins no other one when nothing was changed, and a change made after the round had written its file is still sent") {
        for changes in [false,true] {
            let sky = try Sky(), one = try Watched(sky), visit = try await one.service.open("test")
            _ = try await visit.connect(key); _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("alder")]); _ = await visit.sync(); _ = await visit.sync()
            let before = one.rounds; _ = await visit.sync(); try expect(one.rounds == before+1,"a round does not look once, so this proves nothing: \(one.rounds-before)")
            // A round is at its end: its file is written, and it asks whether that has left.
            let there = Switch(), goesOn = Switch()
            one.atTheEnd { there.on = true; for _ in 0..<400 where !goesOn.on { usleep(5000) } }
            _ = try await visit.save(demoCard("Birch"),adding:[])
            let start = one.rounds, round = Task { _ = await visit.sync() }
            try await until("the end of the round") { there.on }
            if changes { _ = try await visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")]) }
            let end = Task { await visit.finish() }
            try await Task.sleep(for:.milliseconds(50)); goesOn.on = true; await end.value; await round.value
            let titles = try one.titles(key), rounds = one.rounds-start
            try expect(titles == (changes ? ["Alder","Birch","Cedar"] : ["Alder","Birch"]),"changed: \(changes): in iCloud: \(titles)")
            try expect(sky.photos().count == (changes ? 2 : 1),"changed: \(changes): \(sky.photos().count) pictures")
            try expect(rounds == (changes ? 2 : 1),"changed: \(changes): \(rounds) rounds")
        }
    }
    await test("T-737 a Recovery Key that was changed while a round was at its end, and a lock right then: the note is written and the files are sealed again before the vault is let go") {
        let sky = try Sky(), one = try Watched(sky), visit = try await one.service.open("test")
        _ = try await visit.connect(key); _ = try await visit.save(demoCard("Alder"),adding:[]); _ = await visit.sync(); _ = await visit.sync()
        let there = Switch(), goesOn = Switch(); one.atTheEnd { there.on = true; for _ in 0..<400 where !goesOn.on { usleep(5000) } }
        _ = try await visit.save(demoCard("Birch"),adding:[]); let round = Task { _ = await visit.sync() }; try await until("the end of the round") { there.on }
        let made = try CloudFile.new(); try await visit.changeKey(made)
        let end = Task { await visit.finish() }; try await Task.sleep(for:.milliseconds(50)); goesOn.on = true; await end.value; await round.value
        let titles = try one.titles(made), note = FileManager.default.fileExists(atPath:sky.url.appendingPathComponent(CloudName.keyNote(key.salt)).path)
        try expect(titles == ["Alder","Birch"] && note,"its file: \(titles), a note: \(note)")
    }
    await test("T-719 a lock ends the wait of a Start Over for iCloud's list at once, and moves nothing") {
        let sky = try Sky(), old = try Gear(sky); try await old.open(); _ = try await old.visit.connect(key); await old.sync()
        // The list never becomes whole. The box looks thirty times, in the app once a second.
        sky.complete = false
        let box = CloudBox(sight:sky.sight(),keys:Chain().keys,faces:Faces().guarded,pace:0.1,patience:0), pass = StepPass(), names = sky.names()
        let step = Task { () -> (any Error)? in do { _ = try await box.startOver(while:pass); return nil } catch { return error } }
        try await Task.sleep(for:.milliseconds(250)); pass.end()
        let start = ContinuousClock.now, ended = await step.value, took = ContinuousClock.now-start
        try expect(took < .seconds(1) && ended as? LockProblem == .canceled,"it went on for \(took), and ended with \(String(describing:ended))")
        try expect(sky.names() == names,"something moved")
    }
    await test("T-720 the waits for the right Recovery Key hold neither the vault nor a key: a page that closes at a lock ends them, a touch that waits for iCloud's list connects nothing after it, and the next opening waits the whole time again") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        // A Start Over set everything aside, and its new file is not here: the page waits.
        let sky = try Sky(), old = try Gear(sky), manager = FileManager.default; try await old.open(); _ = try await old.visit.connect(key); await old.sync(); await old.visit.finish()
        let folder = sky.url.appendingPathComponent(CloudName.asidePrefix+"2026-12-22 10.00.00"); try manager.createDirectory(at:folder,withIntermediateDirectories:false)
        for name in try manager.contentsOfDirectory(atPath:sky.url.path) where name != folder.lastPathComponent { try manager.moveItem(at:sky.url.appendingPathComponent(name),to:folder.appendingPathComponent(name)) }
        let one = try Watched(sky,patience:0.1); _ = one.chain.keys.share(key); _ = try await one.service.open("test").save(demoCard("Alder"),adding:[])
        let model = AppModel(Services(vault:one.service,pictures:ImagePictureCleaner(),cloud:one.box))
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        // The page looks as long as it is in front, and a lock closes it.
        @MainActor func page() -> (task: Task<Void,Never>,told: Told) { let told = Told(), stream = model.searchCloud(); return (Task { for await each in stream { told.add(each) } },told) }
        model.desk.page = .connect; let first = page(); try await Task.sleep(for:.milliseconds(300))
        try expect(first.told.list == [.looking] && one.watches == 1,"it does not wait: \(first.told.list)")
        var held = Weak(model.session); try expect(held.it != nil,"no vault")
        model.lock(); try expect(model.desk.page == nil,"the page stays"); first.task.cancel()
        try await until("the vault let go") { held.it == nil }; try await until("nobody looks anymore") { one.watches == 0 }
        model.moved(to:.active); if !model.isOpen { await model.unlock() }; try await until("open again") { model.isOpen }
        model.desk.page = .connect; let second = page(); try await Task.sleep(for:.milliseconds(400))
        try expect(second.told.list == [.looking],"it does not wait again: \(second.told.list)")
        try await until("the end of the wait") { second.told.list.last == .nothing }; second.task.cancel()
        // Connect, while iCloud's list is not whole, and a lock right then: nothing is connected or shown, now or at the next opening.
        sky.complete = false; try await until("nobody looks") { one.watches == 0 }
        held = Weak(model.session)
        let touch = Task { await model.connect(password:key.password) }
        try await until("the wait") { one.watches == 1 }; model.lock(); await touch.value
        try expect(model.desk.problem == nil && !model.isOpen && model.desk.page == nil && one.chain.all.count == 1,"something came after the lock")
        try await until("the vault let go") { held.it == nil }
        model.moved(to:.active); if !model.isOpen { await model.unlock() }; try await until("open") { model.isOpen }
        let kept = await model.backupPassword(); try expect(kept == nil && !model.desk.status.on,"it connected"); model.lock()
    }
} }
