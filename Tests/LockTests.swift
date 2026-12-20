import Foundation

// What the model hands to the phone.
@MainActor final class Copies { var texts: [String] = [], reach: [Reach] = [] }
// Without a reader of its own a test reads nothing from its pictures.
@MainActor func readingEnds(_ form: CardForm) async throws {
    for _ in 0..<1000 { if !form.isLooking { return }; try await Task.sleep(for:.milliseconds(3)) }
    throw Failed(message:"the reading never ends")
}
struct NoText: TextReader { func page(_ jpeg: Data,turns: Int) async throws -> TextPage { TextPage(lines:[]) } }
@MainActor func opened(_ services: Services = .demo(),text: any TextReader = NoText()) async -> (AppModel,Copies,Clock) {
    var services = services
    services.text = text
    let copies = Copies(), clock = Clock()
    var phone = PhoneActions()
    phone.copy = { copies.texts.append($0); copies.reach.append($1) }
    let model = AppModel(services,phone:phone)
    model.now = { clock.now }
    await model.start()
    model.moved(to:.active)
    for _ in 0..<200 where !model.isOpen { try? await Task.sleep(for:.milliseconds(5)) }
    return (model,copies,clock)
}
@MainActor final class Clock { var now = Date(timeIntervalSince1970:1_000_000) }

// Answers when the test says so, to lock in the middle of a wait.
private final class SlowVault: VaultService, @unchecked Sendable {
    let inner = DemoVault(), gate = Gate()
    var exists: Bool { inner.exists }
    var unlockName: String { "Face ID" }
    weak var last: SlowSession?
    func open(_ reason: String) async throws -> any VaultSession {
        let session = SlowSession(try await inner.open(reason),gate)
        last = session
        return session
    }
    func clearLockout() async throws {}
    func setAside() async throws {}
}
private final class SlowSession: VaultSession {
    let inner: any VaultSession, gate: Gate
    init(_ inner: any VaultSession,_ gate: Gate) { self.inner = inner; self.gate = gate }
    func items() async -> [Item] { await inner.items() }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] { await gate.wait(); return try await inner.save(item,adding:adding) }
    func photo(_ id: UUID) async throws -> Data { await gate.wait(); return try await inner.photo(id) }
    func trash() async -> Trash { await inner.trash() }
    func change(_ change: TrashChange) async throws -> [Item] { await gate.wait(); return try await inner.change(change) }
    func isBackupPassword(_ password: String) async throws -> Bool { try await inner.isBackupPassword(password) }
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport { await gate.wait(); return try await inner.export(to:file,password:password,progress) }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported { await gate.wait(); return try await inner.importing(file,progress) }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] { await gate.wait(); return try await inner.choose(question,answer) }
}
private actor Gate {
    private var open = false, waiting: [CheckedContinuation<Void,Never>] = []
    var count: Int { waiting.count }
    func wait() async { if !open { await withCheckedContinuation { waiting.append($0) } } }
    func release() { open = true; waiting.forEach { $0.resume() }; waiting = [] }
    func somebody() async { while waiting.isEmpty { try? await Task.sleep(for:.milliseconds(2)) } }
}

enum LockTests { @MainActor static func run() async {
    let t0 = Date(timeIntervalSince1970:1_000_000)
    await test("T-30 leaving the app locks it at once") {
        let (model,_,_) = await opened()
        try expect(model.isOpen && model.items.count == Demo.full.count && !model.covered,"not open")
        model.moved(to:.inactive)
        try expect(model.isOpen && model.showsCover,"inactive must cover and not lock")
        model.moved(to:.background)
        try expect(!model.isOpen && model.items.isEmpty && model.showsLock,"still open in the background")
    }
    await test("T-30 the background locks, whether open or not, and only a return asks by itself") {
        var p = LockPolicy()
        try expect(p.covered && p.moved(to:.active,isOpen:false,now:t0) == .unlock,"a launch did not ask")
        _ = p.moved(to:.inactive,isOpen:false,now:t0)
        try expect(p.moved(to:.active,isOpen:false,now:t0) == .nothing,"asked again after a cancel")
        try expect(p.moved(to:.background,isOpen:true,now:t0) == .lock && p.covered,"open stayed open")
        try expect(p.moved(to:.background,isOpen:false,now:t0) == .lock,"a running Face ID question was kept")
        _ = p.moved(to:.inactive,isOpen:false,now:t0)
        try expect(p.moved(to:.active,isOpen:false,now:t0) == .unlock,"a return did not ask")
    }
    await test("T-30 an answer of Face ID that comes after leaving opens nothing") {
        let model = AppModel(.demo(.locked))
        await model.start(); model.moved(to:.active)
        try? await Task.sleep(for:.milliseconds(30))
        try expect(model.phase == .opening(first:false),"\(model.phase)")
        model.moved(to:.background)
        try expect(model.phase == .locked(nil),"\(model.phase)")
        await model.unlock()
        try expect(model.isOpen,"the next try does not work")
    }
    await test("T-31 three minutes without a touch lock the app, not before") {
        let (model,_,clock) = await opened()
        clock.now += 179; model.tick(); try expect(model.isOpen,"locked too early")
        model.touched()
        clock.now += 179; model.tick(); try expect(model.isOpen,"a touch did not count")
        clock.now += 1; model.tick(); try expect(!model.isOpen && model.items.isEmpty,"still open after three minutes")
        var p = LockPolicy()
        p.touched(t0)
        try expect(p.check(t0+180,isOpen:false) == .nothing,"locked what was not open")
        try expect(p.check(t0-3600,isOpen:true) == .lock,"a clock set back kept it open")
        _ = p.moved(to:.inactive,isOpen:true,now:t0)
        try expect(p.moved(to:.active,isOpen:true,now:t0+200) == .lock,"three minutes behind Control Center")
    }
    await test("T-36 a lock takes the items, the open picture and the keys") {
        let vault = SlowVault(), (model,_,_) = await opened(Services(vault:vault,pictures:ImagePictureCleaner()))
        let item = model.items[0]
        model.path = [item.id]; model.view(item.photos[0].id,of:item.id); model.say("Saved")
        try expect(model.viewing != nil && vault.last != nil,"nothing to lock")
        // A picture that is still being opened must not arrive after the lock.
        let late = Task { try await model.photo(item.photos[0].id) }
        await vault.gate.somebody()
        model.lock()
        try expect(model.items.isEmpty && model.viewing == nil && model.banner == nil && model.copied == nil,"something stayed")
        await vault.gate.release()
        do { _ = try await late.value; throw Failed(message:"the picture came after the lock") } catch is LockProblem {}
        try expect(vault.last == nil,"the keys are still held")
        do { _ = try await model.photo(item.photos[0].id); throw Failed(message:"a picture opened while locked") } catch is LockProblem {}
        await model.unlock()
        try expect(model.path == [item.id] && model.item(item.id) != nil && model.viewing == nil,"the page is not there again")
    }
    await test("T-56 a form keeps what was typed and its pictures through a lock") {
        let (model,_,_) = await opened()
        model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        form.item.title = "Harbor"; form[.number] = "4539"
        await model.take([try DemoPictures.card(Demo.full[0],.front)],into:form)
        await model.cut(try DemoPictures.card(Demo.full[0],.back,onTable:true),into:form)
        form.cutting?.edit.turn(right:true)
        model.moved(to:.background); model.moved(to:.active)
        for _ in 0..<200 where !model.isOpen { try? await Task.sleep(for:.milliseconds(5)) }
        try expect(model.isOpen && model.form === form && form[.number] == "4539" && form.shots.count == 1 && form.cutting?.edit.turns == 1,"something is gone")
        await model.finishCutting(form); try await readingEnds(form); await model.save(form)
        try expect(model.form == nil && model.items.contains { $0.title == "Harbor" && $0.photos.count == 2 },"not saved after the lock")
    }
    await test("T-56 an edit with changes stays, an untouched one is put away") {
        let (model,_,_) = await opened()
        let id = model.items[0].id
        model.edit(id); model.lock()
        try expect(model.form == nil,"a copy of a saved card stayed behind")
        await model.unlock()
        model.edit(id); model.form?[.notes] = "New"; model.lock()
        try expect(model.form?[.notes] == "New","the changes are gone")
    }
    await test("T-56 a save that ends after a lock is not offered a second time") {
        let vault = SlowVault(), (model,_,_) = await opened(Services(vault:vault,pictures:ImagePictureCleaner()))
        model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        form.item.title = "Late"
        let save = Task { await model.save(form) }
        await vault.gate.somebody()
        model.lock(); await vault.gate.release(); await save.value
        try expect(model.form == nil && model.items.isEmpty && !model.isOpen,"the form is still there, or the list came back")
        await model.unlock()
        try expect(model.items.filter { $0.title == "Late" }.count == 1,"saved \(model.items.count)")
    }
    await test("T-56 a save that fails keeps the form and says why") {
        let (model,_,_) = await opened(.demo(.refuses))
        model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        await model.save(form); try expect(form.problem != nil && model.form === form,"an empty card was saved")
        form.item.title = "Harbor"; await model.save(form)
        try expect(form.problem != nil && model.form === form && !form.saving,"the failure was not shown")
        await model.cut(Data("no picture".utf8),into:form)
        try expect(form.cutting == nil && form.problem == PictureEdit.Unreadable().localizedDescription,"\(form.problem ?? "nothing")")
    }
    await test("T-37 each problem of the lock screen has words and a way out") {
        for scenario in [DemoScenario.canceled,.failed,.notNow] {
            let model = AppModel(.demo(scenario)); await model.start(); await model.unlock()
            try expect(model.problem == scenario.problem && (model.problemWords == nil) == (scenario == .canceled),"\(scenario): \(model.phase)")
            await model.takeStep(); try expect(model.isOpen,"\(scenario): the button did not open it")
        }
        // An error that was not named never offers to move the cards aside: they may be fine.
        let passing = AppModel(.demo(.notNow)); await passing.start(); await passing.unlock()
        try expect(passing.problem == .notNow && !passing.mayStartAgain,"a passing error offers Start Again")
        let gives: [LockProblem] = [.canceled,.failed,.lockedOut,.notEnrolled,.turnedOff,.noPasscode,.notNow,.faceUnread,.newFaceWaits(5)]
        try expect(!gives.contains { $0.mayStartAgain } && LockProblem.unopenable.mayStartAgain && LockProblem.newFace.mayStartAgain,"Start Again is offered where it should not be")
        let out = AppModel(.demo(.lockedOut)); await out.start(); await out.unlock()
        try expect(out.step == .passcode,"\(out.step)"); await out.takeStep(); try expect(out.isOpen,"the passcode did not open it")
        for (scenario,step) in [(DemoScenario.notEnrolled,LockStep.again),(.turnedOff,.settings),(.noPasscode,.again),(.unopenable,.again)] {
            let model = AppModel(.demo(scenario)); await model.start(); await model.unlock()
            try expect(model.step == step && model.problemWords != nil && model.mayStartAgain == (scenario == .unopenable),"\(scenario): \(model.step)")
        }
        let broken = AppModel(.demo(.unopenable)); await broken.start(); await broken.unlock(); await broken.startAgain()
        try expect(broken.phase == .welcome(nil),"\(broken.phase)")
    }
    await test("T-37 the first start makes a vault, and a problem there keeps the way in") {
        let model = AppModel(.demo(.first)); await model.start()
        model.moved(to:.active); try? await Task.sleep(for:.milliseconds(30))
        try expect(model.phase == .welcome(nil) && model.step == .start,"it asked by itself: \(model.phase)")
        await model.takeStep(); try expect(model.isOpen && model.items.isEmpty,"\(model.phase)")
        model.lock(); try expect(model.phase == .locked(nil),"\(model.phase)")
        let out = AppModel(.demo(.firstLockedOut)); await out.start(); await out.takeStep()
        try expect(out.phase == .welcome(.lockedOut) && out.step == .passcode,"\(out.phase)")
        await out.takeStep(); try expect(out.isOpen,"\(out.phase)")
    }
} }
