import CryptoKit
import Foundation

// The Access PIN with invented PINs, a chip in memory in place of the Secure Enclave and a Keychain in memory.
// What only the real chip can show is in TESTING.md.

let pinRight = "482915", pinWrong = "731406"

final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var now: Int { lock.withLock { count } }
}
// A vault folder, a Face ID that always says yes and counts each question, and the stand-ins for the PIN.
// A new vault gets an envelope of its own, so that a vault that was set aside is another vault.
final class PinDevice: @unchecked Sendable {
    let device: DemoDevice, chip = DemoChip(), store = DemoPinStore(), faceID = Asked()
    let service: DeviceVaultService
    init(cloud: CloudBox? = nil) throws {
        let device = try DemoDevice(), asked = faceID
        self.device = device
        service = DeviceVaultService(folder:device.folder,check:DeviceCheck(name:{ "Face ID" },person:{ _ in
            asked.add()
            return { file in
                guard FileManager.default.fileExists(atPath:file.path) else {
                    return (nil,DeviceFile(version:1,wrapped:Data((0..<16).map { _ in UInt8.random(in:0...255) }),peer:Data(repeating:4,count:65),box:Data()),device.key)
                }
                let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),device.key)
            }
        },passcode:{ _ in }),clock:{ device.now },note:.none,cloud:cloud,pins:PinGuard(chip:chip.chip,store:store.store))
    }
    func open() async throws -> any VaultSession { try await service.open("test") }
    // Opened by Face ID, with one card and a PIN.
    func ready() async throws -> any VaultSession {
        let visit = try await open()
        _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front")])
        try await service.setPin(pinRight,for:visit)
        return visit
    }
    func wrong(_ expected: PinProblem) async throws {
        do { _ = try await service.open(pin:pinWrong); throw Failed(message:"a wrong PIN opened it") } catch let problem as PinProblem {
            try expect(problem == expected,"\(problem), not \(expected)")
        }
    }
    var header: Data { get throws { try DeviceFile.read(Data(contentsOf:device.folder.vault)).header } }
}

enum PinTests { @MainActor static func run() async {
    await test("T-182 the right Access PIN opens the same vault, and only through the chip that made its key") {
        let d = try PinDevice(); var visit: (any VaultSession)? = try await d.ready()
        try expect(d.faceID.now == 2,"setting the PIN did not ask Face ID once more: \(d.faceID.now)")
        visit = nil; _ = visit
        let before = d.chip.asked
        let opened = try await d.service.open(pin:pinRight)
        try expect(await opened.items().map(\.title) == ["Alder"] && d.chip.asked == before+1 && d.faceID.now == 2,"it did not open with the PIN alone, through the chip")
        try expect(await d.service.pinState() == .ready(wrong:0),"\(await d.service.pinState())")
        // A copy of the Keychain on another device: its chip does not know the key, so no guess can be tried there.
        let elsewhere = DemoChip(), copy = DemoPinStore(); copy.seal = d.store.seal
        let thief = PinGuard(chip:elsewhere.chip,store:copy.store)
        do { _ = try thief.open(pinRight,header:try d.header); throw Failed(message:"the copied seal opened on another chip") } catch PinProblem.wrong(1) {}
        // The seal holds no PIN and no length of one.
        let kept = try JSONEncoder().encode(d.store.seal!)
        try expect(kept.range(of:Data(pinRight.utf8)) == nil && String(decoding:kept,as:UTF8.self).range(of:"\"length\"|\"count\"|\"digits\"",options:.regularExpression) == nil,"the seal says something about the PIN")
    }
    await test("T-183 a wrong Access PIN is counted before the chip sees it, and the waits grow: 1, 5, 15 and 60 minutes") {
        let d = try PinDevice(); _ = try await d.ready()
        // The count is in the Keychain before the chip is asked: an app that ends in the middle has used the try.
        let counted = DemoPinStore(), chip = DemoChip(), seen = Asked()
        let watching = PinChip(make:chip.chip.make) { handle,pin,peer in try expect(counted.tries.wrong == seen.now+1,"the chip was asked before the try was counted"); seen.add(); return try chip.chip.agree(handle,pin,peer) }
        let guarded = PinGuard(chip:watching,store:counted.store), header = Data("a test vault".utf8)
        try guarded.set(pinRight,key:SymmetricKey(size:.bits256),header:header)
        for _ in 0..<3 { _ = try? guarded.open(pinWrong,header:header) }
        try expect(seen.now == 3 && counted.tries.wrong == 3,"\(seen.now) asked, \(counted.tries.wrong) counted")
        // On the device itself
        for n in 1...4 { try await d.wrong(.wrong(n)); try expect(d.store.tries.wrong == n,"not counted") }
        try await d.wrong(.waits(60))
        let asked = d.chip.asked
        do { _ = try await d.service.open(pin:pinRight); throw Failed(message:"it opened while it waits") } catch PinProblem.waits {}
        try expect(d.chip.asked == asked && d.store.tries.wrong == 5,"a try while it waits reached the chip or was counted")
        for (n,wait) in [(6,300.0),(7,900),(8,3600),(9,3600)] {
            d.store.now += PinGuard.wait(after:n-1)+1
            try await d.wrong(.waits(wait))
        }
        try expect(await d.service.pinState() == .waits(3600),"\(await d.service.pinState())")
        // A restart sets the clock back: the wait begins again, it never ends early.
        d.store.now = 10
        try expect(await d.service.pinState() == .waits(3600),"a restart ended the wait")
        // A new start of the app, or a new install, finds the same count in the Keychain.
        let again = PinGuard(chip:d.chip.chip,store:d.store.store)
        try expect(again.state(try d.header) == .waits(3600),"a new start forgot the count")
        try expect(PinGuard.wait(after:4) == 0 && PinGuard.wait(after:5) == 60 && PinGuard.wait(after:6) == 300 && PinGuard.wait(after:7) == 900 && PinGuard.wait(after:8) == 3600,"other waits")
    }
    await test("T-184 ten wrong tries turn the Access PIN off until Face ID opens, and any opening starts the count again") {
        let d = try PinDevice(); var visit: (any VaultSession)? = try await d.ready(); visit = nil; _ = visit
        for n in 1...3 { try await d.wrong(.wrong(n)) }
        _ = try await d.service.open(pin:pinRight); try expect(d.store.tries.wrong == 0,"the right PIN did not start the count again")
        for n in 1...10 { d.store.now += 3601; do { _ = try await d.service.open(pin:pinWrong) } catch let problem as PinProblem { if n == 10 { try expect(problem == .spent,"\(problem)") } } }
        try expect(await d.service.pinState() == .spent,"\(await d.service.pinState())")
        let asked = d.chip.asked; d.store.now += 100_000
        do { _ = try await d.service.open(pin:pinRight); throw Failed(message:"the right PIN opened after ten wrong ones") } catch PinProblem.spent {}
        try expect(d.chip.asked == asked,"the chip was asked after ten wrong tries")
        _ = try await d.open()
        try expect(await d.service.pinState() == .ready(wrong:0),"Face ID did not make the PIN work again")
        _ = try await d.service.open(pin:pinRight)
    }
    await test("T-186 turning the Access PIN off erases its key, and the PIN of a vault that was set aside opens nothing") {
        let d = try PinDevice(); let visit = try await d.ready()
        try await d.service.turnOffPin()
        let off = await d.service.pinState(); try expect(d.store.seal == nil && off == .off,"the key is still there")
        do { _ = try await d.service.open(pin:pinRight); throw Failed(message:"it opened") } catch PinProblem.off {}
        try await d.service.setPin(pinRight,for:visit); try expect(await d.service.pinState() == .ready(wrong:0),"not set again")
        try await d.service.setAside()
        let fresh = try await d.open(); _ = try await fresh.save(demoCard("Birch"),adding:[])
        try expect(await d.service.pinState() == .off && d.store.seal == nil,"the old PIN still counts for the new vault")
        do { _ = try await d.service.open(pin:pinRight); throw Failed(message:"the old PIN opened the new vault") } catch PinProblem.off {}
        // A PIN is set for an empty new vault too: it is written at once, so it stays the same vault.
        let empty = try PinDevice(); let new = try await empty.open()
        try expect(!empty.service.exists,"an empty vault was written before anything"); try await empty.service.setPin(pinRight,for:new)
        let kept = await empty.service.pinState(); try expect(empty.service.exists && kept == .ready(wrong:0),"the PIN of an empty vault is lost")
        // A PIN that is easy to guess, too short or not digits is refused, and nothing is kept.
        for weak in ["123456","000000","987654","12345","48291a",String(repeating:"4",count:33)] { try expect(PinGuard.problem(weak) != nil,"\(weak) is taken") }
        for fine in ["482915","4829157316"] { try expect(PinGuard.problem(fine) == nil,"\(fine) is refused") }
        let blank = try PinDevice(); let mine = try await blank.open()
        do { try await blank.service.setPin("123456",for:mine); throw Failed(message:"an easy PIN was set") } catch is Problem {}
        try expect(blank.store.seal == nil && blank.faceID.now == 1,"something was kept, or Face ID was asked for nothing")
    }
    await test("T-187 nothing about the Access PIN is in the vault file or an export") {
        let d = try PinDevice(); let visit = try await d.ready()
        let file = try scratchFolder().appendingPathComponent("all.touchsafe"); _ = try await visit.export(to:file,password:exportPassword) { _ in true }
        // The vault and the export, opened as only their owner can.
        let envelope = try DeviceFile.read(Data(contentsOf:d.device.folder.vault)), json = try DeviceVault.contents(envelope,key:d.device.key)
        let raw = try Data(contentsOf:file), front = Export.header.count+32+8, start = raw.prefix(front)
        let long = Int(start.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined:raw.dropFirst(front).prefix(long)),using:Export.key(exportPassword,salt:Data(start.dropFirst(Export.header.count).prefix(32))),authenticating:start)
        func names(_ json: JSON) -> [String] { (json.fields.map { $0.keys.map { $0 }+$0.values.flatMap(names) } ?? [])+(json.items?.flatMap(names) ?? []) }
        for (name,tree) in [("the vault",json),("the export",try JSONDecoder().decode(JSON.self,from:clear))] {
            try expect(!names(tree).contains { $0.lowercased().contains("pin") },"\(name) has a place for a PIN")
        }
        let seal = d.store.seal!, parts = [seal.chip,seal.box,seal.peer,seal.vault]
        for (name,data) in [("the vault",try JSONEncoder().encode(json)),("the export",clear),("the export file",raw),("the vault file",try Data(contentsOf:d.device.folder.vault))] {
            try expect(data.range(of:Data(pinRight.utf8)) == nil,"\(name) holds the PIN")
            for part in parts+parts.map({ Data($0.base64EncodedString().utf8) }) { try expect(data.range(of:part) == nil,"\(name) holds a part of the seal") }
        }
        try expect(try d.device.names().allSatisfy { !$0.lowercased().contains("pin") },"a file of the PIN beside the vault")
    }
    await test("T-188 the door offers the Access PIN only after Face ID did not open it or the faces changed, and it opens there") {
        UserDefaults.standard.set(true,forKey:"pin"); defer { UserDefaults.standard.removeObject(forKey:"pin") }
        func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<400 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
        let model = AppModel(.demo(.failed)); await model.start()
        try expect(!model.offersPin,"offered before Face ID was asked")
        model.moved(to:.active); try await until("Face ID said no") { model.problem == .failed && model.offersPin }
        model.usePin(); try expect(model.pin.entry,"no field for the PIN")
        await model.open(pin:pinWrong); try expect(!model.isOpen && model.pin.problem == "That is not your Access PIN. Try again.","\(model.pin.problem ?? "")")
        await model.open(pin:Demo.accessPin); try expect(model.isOpen && !model.pin.entry,"the right PIN did not open it")
        model.lock(); try expect(!model.offersPin && !model.pin.entry,"the PIN is offered after a lock, before Face ID was asked")
        // After the faces changed the door asks for the Recovery Key and offers the PIN beside it. Either one opens.
        UserDefaults.standard.set(DemoSky.newFace.rawValue,forKey:"icloud"); defer { UserDefaults.standard.removeObject(forKey:"icloud") }
        let changed = AppModel(.demo(.full)); await changed.start(); changed.moved(to:.active)
        try await until("the question and the PIN") { changed.asksBackupPassword && changed.offersPin }
        changed.usePin(); await changed.open(pin:pinWrong); try expect(!changed.isOpen && changed.asksBackupPassword,"a wrong PIN left the question")
        await changed.open(pin:Demo.accessPin); try expect(changed.isOpen && !changed.asksBackupPassword,"the right PIN did not open after the faces changed")
        // Locked out after too many tries: the PIN is offered beside the passcode.
        UserDefaults.standard.removeObject(forKey:"icloud")
        let out = AppModel(.demo(.lockedOut)); await out.start(); out.moved(to:.active)
        try await until("the lockout") { out.problem == .lockedOut && out.offersPin }
        out.usePin(); await out.open(pin:Demo.accessPin); try expect(out.isOpen,"the PIN did not open while Face ID is locked out")
    }
    await test("T-189 the Access PIN is offered once when the vault is made, before iCloud, and setting it needs the same PIN twice") {
        UserDefaults.standard.set(DemoSky.off.rawValue,forKey:"icloud"); UserDefaults.standard.removeObject(forKey:"cloudOffered")
        defer { UserDefaults.standard.removeObject(forKey:"icloud"); UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        let model = AppModel(.demo(.first)); await model.start(); await model.takeStep()
        try expect(model.isOpen && model.desk.page == .pin && model.pin.offering,"not offered: \(String(describing:model.desk.page))")
        try expect(!(await model.setPin(pinRight,pinWrong)) && model.pin.problem == "The two PINs are not the same.","\(model.pin.problem ?? "")")
        try expect(!(await model.setPin("123456","123456")) && model.pin.problem != nil,"an easy PIN was taken")
        try expect(await model.setPin(pinRight,pinRight),"not set: \(model.pin.problem ?? "")"); try expect(model.pin.state == .ready(wrong:0),"\(model.pin.state)")
        model.closePin()
        for _ in 0..<200 where model.desk.page != .connect { try await Task.sleep(for:.milliseconds(5)) }
        try expect(model.desk.page == .connect,"iCloud is not offered after it")
        // An existing vault is not offered it again.
        let later = AppModel(.demo(.full)); await later.start(); later.moved(to:.active); await later.takeStep()
        try await Task.sleep(for:.milliseconds(50)); try expect(later.isOpen && later.desk.page != .pin,"offered to a vault that was made before")
        await later.turnOffPin(); try expect(later.pin.state == .off,"not turned off")
    }
}}
