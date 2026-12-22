import CryptoKit
import Foundation

let exportPassword = "a made-up password 1"
private let go: Export.Progress = { _ in true }
private func open(_ file: URL,_ password: String = exportPassword) async throws -> ExportContents { try await Task.detached { try ExportSource(file).open(password,go) }.value }
private func list(_ visit: any VaultSession) async -> [Item] { await visit.items().map { var item = $0; item.shown = nil; return item }.sorted { $0.title < $1.title } }

@MainActor private var alive: [DemoDevice] = []      // a visit asks its device for the time
@MainActor private func empty() throws -> DemoDevice { let device = try DemoDevice(); alive.append(device); return device }

// Three cards, two of them with pictures, and one more in the Trash
@MainActor private func full(_ device: DemoDevice) async throws -> any VaultSession {
    alive.append(device)
    let visit = try await device.visit()
    _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])
    _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("birch")])
    _ = try await visit.save(demoCard("Cedar"),adding:[])
    let gone = try await visit.save(demoCard("Deleted"),adding:[demoPhoto("deleted")]).first { $0.title == "Deleted" }!
    _ = try await visit.change(.delete(gone))
    return visit
}
@MainActor private func exported() async throws -> (DemoDevice,any VaultSession,URL) {
    let device = try DemoDevice(), visit = try await full(device), file = try scratchFolder().appendingPathComponent("all.touchsafe")
    _ = try await visit.export(to:file,password:exportPassword,go)
    return (device,visit,file)
}
private func beside(_ file: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath:file.deletingLastPathComponent().path).sorted() }

enum ExportTests { @MainActor static func run() async {
    await test("T-146 an exported file opens on a new device, with all items and pictures as they were") {
        let device = try DemoDevice(), visit = try await full(device), file = try scratchFolder().appendingPathComponent("all.touchsafe")
        let report = try await visit.export(to:file,password:exportPassword,go)
        let size = try Data(contentsOf:file).count
        try expect(report == ExportReport(items:3,pictures:3,size:size),"the report says \(report)"); try expect(try beside(file) == ["all.touchsafe"],"something else was left there: \(try beside(file))")
        let other = try DemoDevice(), next = try await other.visit()
        let brought = try await next.importing(open(file),go), (here,there) = (await list(visit),await list(next))
        try expect(brought.items.count == 3 && brought.pictures == 3 && brought.here == 0 && brought.missing.isEmpty && brought.aside.isEmpty,"\(brought)")
        try expect(here == there && there.count == 3,"not the same items")
        for photo in here.flatMap(\.photos) { let (a,b) = (try await visit.photo(photo.id),try await next.photo(photo.id)); try expect(a == b,"another picture") }
        let trash = await next.trash(); try expect(trash.isEmpty,"the Trash came along")
        // It is really on the disk, and counts as never sent to iCloud.
        let again = try await other.visit(), left = await list(again), saved = try other.saved()
        try expect(left == there && saved.own.unsent == saved.held && (try other.photoFiles()).count == 3 && saved.items.allSatisfy { $0.question == nil },"after a new start something is missing")
    }
    await test("T-146 nothing in the file or beside it is readable, and another password does not open it") {
        let (_,_,file) = try await exported(), bytes = try Data(contentsOf:file)
        for word in ["Alder","Demo Person","4000 0000","demo photo","fields","\"key\""] { try expect(bytes.range(of:Data(word.utf8)) == nil,"\(word) can be read") }
        try expect(bytes.starts(with:Data("TouchSafe/export/1\n".utf8)),"another start")
        try await refuses("a wrong password opens it") { _ = try await open(file,"a made-up password 2") }
        _ = try await open(file," \(exportPassword)\n")             // as it comes out of a password manager
        // Two files of the same vault have nothing in common but their start.
        let (_,_,second) = try await exported(); try expect(try Data(contentsOf:second).dropFirst(19).prefix(32) != bytes.dropFirst(19).prefix(32),"the same salt twice")
    }
    await test("T-147 500 MB of pictures are exported and imported with less than 200 MB of memory") {
        let device = try DemoDevice(), visit = try await device.visit(), words = "8 MB of noise"
        for n in 0..<21 {
            var photos: [NewPhoto] = []
            for side in Side.allCases { var photo = demoPhoto(words,side); photo.picture = CleanPicture(jpeg:SymmetricKey(size:.init(bitCount:8_000_000*8)).withUnsafeBytes { Data($0) },width:3000,height:2000); photos.append(photo) }
            _ = try await visit.save(demoCard("Card \(n)"),adding:photos)
        }
        let file = try scratchFolder().appendingPathComponent("large.touchsafe"), other = try DemoDevice()
        for (word,device) in [("export",device),("bring",other)] {
            let started = Date(), child = try await startChild([word,device.folder.url.path,device.key.withUnsafeBytes { Data($0).base64EncodedString() },file.path])
            let numbers = child.output.split(separator:" ").compactMap { Int($0) }
            try expect(child.status == 0 && numbers.count == 4 && numbers[0] == 63,"\(word): \(child.output)")
            print("note   \(word): \(numbers[2]) MB more than the \(numbers[3]) MB before, in \(Int(Date().timeIntervalSince(started))) s")
            if word == "export" { try expect(numbers[1] > 500_000_000,"only \(numbers[1]) bytes") }
            try expect(numbers[2]+numbers[3] < 200,"\(word) took \(numbers[2]+numbers[3]) MB")
        }
        try expect(try other.photoFiles().count == 63,"not every picture arrived")
    }
    await test("T-148 a picture that is not here or is damaged is named before and after, and all the others are in the file") {
        let device = try DemoDevice(), visit = try await full(device), items = await list(visit), file = try scratchFolder().appendingPathComponent("all.touchsafe")
        try FileManager.default.removeItem(at:device.folder.photo(items[0].photos[1].id))
        try Data("damaged".utf8).write(to:device.folder.photo(items[1].photos[0].id))
        let report = try await visit.export(to:file,password:exportPassword,go), names = ["Back picture of Alder","Front picture of Birch"]
        try expect(report.missing.sorted() == names && report.pictures == 1 && report.items == 3,"\(report)")
        try expect(names.allSatisfy { report.left?.contains($0) ?? false } && report.left!.contains("not on this iPhone"),report.left ?? "no words")
        let next = try await empty().visit(), brought = try await next.importing(open(file),go), there = await next.items()
        try expect(brought.missing.sorted() == names && names.allSatisfy { brought.left?.contains($0) ?? false } && brought.pictures == 1 && there.count == 3 && there.flatMap(\.photos).count == 1,"\(brought)")
    }
    await test("T-149 a file that is damaged anywhere is refused, and nothing is changed") {
        let (_,_,file) = try await exported(), good = try Data(contentsOf:file), other = try DemoDevice(), visit = try await other.visit()
        _ = try await visit.save(demoCard("Mine"),adding:[demoPhoto("mine")])
        let (vault,photos) = (try Data(contentsOf:other.folder.vault),try other.photoFiles())
        func tries(_ what: String,_ bytes: Data) async throws {
            try bytes.write(to:file)
            try await refuses("\(what): it was taken") { _ = try await visit.importing(open(file),go) }
            try expect(try Data(contentsOf:other.folder.vault) == vault && other.photoFiles() == photos,"\(what): something changed")
        }
        // The start, the salt, the size, the list, and the first and the last picture
        for at in [0,18,25,52,58,90,good.count-16_000,good.count-1] { var bad = good; bad[at] ^= 1; try await tries("byte \(at)",bad) }
        for count in [0,10,60,300,good.count-1] { try await tries("\(count) bytes",good.prefix(count)) }
        try await tries("one byte more",good+Data([0])); try await tries("another file",Data(repeating:65,count:9000))
        // Two pictures in each other's place
        let one = 5000+PhotoStore.extra, end = good.count
        try await tries("two pictures exchanged",good.prefix(end-3*one)+good.suffix(2*one).prefix(one)+good.suffix(3*one).prefix(one)+good.suffix(one))
        // Damaged after it was looked at, and stopped halfway: no picture may stay behind
        try good.write(to:file)
        let contents = try await open(file), handle = try FileHandle(forWritingTo:file)
        try handle.seek(toOffset:UInt64(end-1)); try handle.write(contentsOf:Data([good[end-1]^1])); try handle.close()
        try await refuses("it was taken although it changed") { _ = try await visit.importing(contents,go) }
        try good.write(to:file); let whole = try await open(file)
        try await refuses("stopped, and taken all the same") { _ = try await visit.importing(whole) { $0 < 0.5 } }
        try expect(try Data(contentsOf:other.folder.vault) == vault && other.photoFiles() == photos,"something of it stayed")
        // And the good one works in the same visit.
        try expect(try await visit.importing(whole,go).items.count == 3,"the good file is refused")
    }
    await test("T-149 an export that is stopped or fails leaves no file behind") {
        let device = try DemoDevice(), visit = try await full(device)
        for end in [0.1,0.5,0.9] {
            let file = try scratchFolder().appendingPathComponent("all.touchsafe")
            try await refuses("it went on") { _ = try await visit.export(to:file,password:exportPassword) { $0 < end } }
            try expect(try beside(file).isEmpty,"\(end): \(try beside(file))")
        }
        // From a newer version, whole or in one item
        let (_,_,file) = try await exported(); var bytes = try Data(contentsOf:file); bytes[17] = UInt8(ascii:"2"); try bytes.write(to:file)
        do { _ = try await open(file); throw Failed(message:"it was opened") } catch let problem as Problem { try expect(problem.message.contains("newer version"),problem.message) }
    }
    await test("T-150 an export refuses the Recovery Key, and one that is weak or typed twice in different ways") {
        let device = try DemoDevice(), ours = "caf\u{e9} backup password 7"
        _ = try await full(device)
        // iCloud is on, so its Recovery Key is in the vault.
        var body = try device.saved(); body.own.secret = CloudSecret(password:ours,salt:Data(count:32),key:Data(count:32)); try device.put(body.json)
        let file = try scratchFolder().appendingPathComponent("all.touchsafe"), mine = try await device.visit()
        for same in [ours," \(ours) ","cafe\u{301} backup password 7"] {
            do { _ = try await mine.export(to:file,password:same,go); throw Failed(message:"it was accepted") } catch let problem as Problem { try expect(problem == Export.isBackupPassword,problem.message) }
        }
        try expect(try beside(file).isEmpty,"a file was made"); _ = try await mine.export(to:file,password:exportPassword,go)
        for (one,two) in [("short","short"),("aaaaaaaaaaaaaaaa","aaaaaaaaaaaaaaaa"),(exportPassword,""),(exportPassword,exportPassword+"x")] { try expect(Export.problem(one,two) != nil,"\(one) and \(two) pass") }
        try expect(Export.problem(exportPassword,exportPassword+" ") == nil,"a good one is refused")
        // On the screen
        let (model,_,_) = await opened(); model.openExport(); (model.backup.password,model.backup.again) = (Demo.backupPassword,Demo.backupPassword); await model.makeExport()
        try expect(model.backup.stage == .asking && model.backup.problem?.contains("Recovery Key") == true && model.backup.file == nil,"\(model.backup.problem ?? "no words")")
    }
    await test("T-151 an import leaves what is in the list as it is") {
        let (_,visit,file) = try await exported(); var alder = await visit.items().first { $0.title == "Alder" }!
        alder.fields[.phone] = "555 0100"; alder.photos.removeLast(); _ = try await visit.save(alder,adding:[demoPhoto("new",.other)])
        let before = await visit.items(), trash = await visit.trash()
        let brought = try await visit.importing(open(file),go), (after,left) = (await visit.items(),await visit.trash())
        try expect(brought == Imported(here:3) && after == before && left == trash && brought.title == "Nothing new" && brought.words.contains("3 items were here already"),"\(brought) \(brought.words)")
    }
    await test("T-151 what is in the Trash comes back, and a newer text there is not lost") {
        let (device,visit,file) = try await exported(); var items = await visit.items()
        var alder = items.first { $0.title == "Alder" }!; let photos = alder.photos.map(\.id)
        alder.fields[.phone] = "555 0100"; items = try await visit.save(alder,adding:[])
        for title in ["Alder","Birch"] { _ = try await visit.change(.delete(items.first { $0.title == title }!)) }
        let brought = try await visit.importing(open(file),go), list = await visit.items(), trash = await visit.trash()
        try expect(brought.items.count == 2 && brought.here == 1 && brought.pictures == 3 && brought.aside == ["Alder"] && brought.trashed?.contains("Alder") == true,"\(brought)")
        let back = list.first { $0.title == "Alder" }!
        try expect(back[.phone] == "" && back.photos.map(\.id) == photos && list.count == 3 && list.allSatisfy { $0.question == nil },"it did not come back as it was")
        try expect(trash.items.first { $0.title == "Alder" }?.item[.phone] == "555 0100" && trash.items.count == 2,"the newer text is gone: \(trash.count)")
        for id in photos { _ = try await visit.photo(id) }; try expect(try device.photoFiles().count == 4,"a picture lies there twice")
    }
    await test("T-142 an import brings a picture that was deleted for good back under a new ID and key, on the real files") {
        let (device,visit,file) = try await exported(), alder = await visit.items().first { $0.title == "Alder" }!, old = alder.photos.map(\.id)
        _ = try await visit.change(.delete(alder)); _ = try await visit.change(.forGood(await visit.trash()[alder.id]!))
        let keys = try await open(file).records.flatMap(\.photos).compactMap(\.key), brought = try await visit.importing(open(file),go), back = await visit.items().first { $0.title == "Alder" }!
        try expect(brought.items == [alder.id] && brought.pictures == 2 && back.photos.count == 2 && Set(back.photos.map(\.id)).isDisjoint(with:old),"\(brought)")
        let held = try device.saved().items.first { $0.id == alder.id }!.here.compactMap(\.key)
        try expect(held.count == 2 && Set(held).isDisjoint(with:keys),"the old keys are used again")
        for (photo,words) in zip(back.photos,["front","back"]) { let jpeg = try await visit.photo(photo.id); try expect(jpeg == demoPhoto(words).picture.jpeg,"another picture") }
        let next = try await device.visit(); try expect(await next.items().first { $0.title == "Alder" }?.photos == back.photos,"it is gone after a new start")
    }
    await test("T-146 two texts of an open question both come along, one of them in the Trash") {
        let device = try DemoDevice(); _ = try await device.visit().save(demoCard("Alder"),adding:[])
        let start = try device.saved(); var other = start; other.device = UUID()
        func edit(_ body: VaultBody,_ title: String) throws -> VaultBody { var item = body.list[0]; item.title = title; return try body.saving(item,adding:[],now:0) }
        try device.put(edit(start,"One").combined(with:[edit(other,"Two")],now:device.now).json)
        let file = try scratchFolder().appendingPathComponent("all.touchsafe"); _ = try await device.visit().export(to:file,password:exportPassword,go)
        let target = try DemoDevice(), next = try await target.visit()
        _ = try await next.importing(open(file),go); let list = await next.items(), trash = await next.trash()
        try expect(list.count == 1 && list[0].question == nil && Set((list+trash.items.map(\.item)).map(\.title)) == ["One","Two"] && trash.items.count == 1,"a text is lost: \(list.map(\.title))")
    }
    await test("T-146 the pages: made, handed over and brought in again, and a lock keeps nothing, not even what was typed") {
        let device = try DemoDevice(), scratch = try scratchFolder(), place = try scratchFolder().appendingPathComponent("kept.touchsafe"); _ = try await full(device)
        var phone = PhoneActions(); phone.scratch = { scratch }
        @MainActor func start(_ device: DemoDevice) async -> AppModel {
            let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner()),phone:phone); await model.start(); model.moved(to:.active)
            for _ in 0..<400 where !model.isOpen { if !device.folder.has(device.folder.vault) { await model.takeStep() }; try? await Task.sleep(for:.milliseconds(5)) }
            return model
        }
        func inScratch() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath:scratch.path) }
        let model = await start(device); model.openExport(); await model.makeExport(); try expect(model.backup.problem != nil && model.backup.stage == .asking,"it went on without a password")
        (model.backup.password,model.backup.again) = (exportPassword,exportPassword); await model.makeExport()
        guard case .ready(let report) = model.backup.stage, let file = model.backup.file else { throw Failed(message:"not ready: \(model.backup.problem ?? "")") }
        try expect(report.items == 3 && file.pathExtension == "touchsafe" && file.lastPathComponent.hasPrefix("TouchSafe "),file.lastPathComponent)
        model.lock(); try expect(try model.backup.stage == .asking && model.backup.page == nil && model.backup.password.isEmpty && model.backup.again.isEmpty && model.backup.file == nil && inScratch().isEmpty,"after a lock the file or the File Password is still there"); await model.unlock()
        model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword)
        await model.makeExport(); try FileManager.default.moveItem(at:model.backup.file!,to:place); model.exportMoved(.success(place))
        try expect(try model.backup.stage == .stored(report) && model.backup.password.isEmpty && inScratch().isEmpty,"not handed over, or something stays"); model.closeBackup()
        let other = await start(try empty()); other.openImport(); await other.chooseImport(.success(place)); try expect(other.backup.source?.name == "kept.touchsafe","\(other.backup.problem ?? "no file")")
        other.backup.password = "not this password"; await other.runImport(); try expect(other.backup.problem?.contains("File Password") == true && other.items.isEmpty && other.backup.source != nil,"a wrong password")
        other.backup.password = exportPassword; other.lock(); try expect(other.backup.source == nil && other.backup.page == nil && other.backup.password.isEmpty,"the file to import or its File Password stayed through a lock"); await other.takeStep()
        other.openImport(); await other.chooseImport(.success(place)); other.backup.password = exportPassword; await other.runImport()
        guard case .brought(let brought,let titles) = other.backup.stage else { throw Failed(message:other.backup.problem ?? "nothing") }
        try expect(brought.title == "3 items came in" && titles == ["Alder","Birch","Cedar"] && other.items.count == 3 && other.backup.password.isEmpty,"\(brought.title) \(titles)")
        other.lock(); try expect(other.backup.page == nil,"the titles can be read while locked")
    }
    await test("T-464 Export asks Face ID or Touch ID every time, also while the app is open, and a refusal makes no file and keeps what was typed") {
        let device = try DemoDevice(), scratch = try scratchFolder(); _ = try await full(device)
        var phone = PhoneActions(); phone.scratch = { scratch }
        let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner()),phone:phone); await model.start(); model.moved(to:.active)
        for _ in 0..<400 where !model.isOpen { try? await Task.sleep(for:.milliseconds(5)) }
        try expect(model.isOpen,"not open")
        model.openExport(); let before = device.asked
        await model.makeExport()
        try expect(device.asked == before && model.backup.problem != nil,"Face ID was asked before the password was right")
        (model.backup.password,model.backup.again) = (exportPassword,exportPassword); device.refusal = LockProblem.failed
        await model.makeExport()
        try expect(device.reasons.dropFirst(before) == [Ask.export.text],"asked \(device.reasons.dropFirst(before))")
        try expect(try model.backup.stage == .asking && model.backup.file == nil && FileManager.default.contentsOfDirectory(atPath:scratch.path).isEmpty,"a file was made without a yes")
        try expect(model.backup.password == exportPassword && model.backup.again == exportPassword && model.backup.page == .export && model.backup.problem == nil,"the refusal changed the page")
        try expect(model.banner?.text == "Face ID did not confirm it. Nothing was exported.","the words: \(model.banner?.text ?? "none")")
        device.refusal = nil
        await model.makeExport()
        guard case .ready(let report) = model.backup.stage, model.backup.file != nil else { throw Failed(message:"not made after a yes: \(model.backup.problem ?? "")") }
        try expect(report.items == 3 && device.reasons.dropFirst(before) == [Ask.export.text,Ask.export.text],"asked \(device.reasons.dropFirst(before))")
        model.closeBackup(); model.openExport(); (model.backup.password,model.backup.again) = (exportPassword,exportPassword); await model.makeExport()
        try expect(device.reasons.dropFirst(before).count == 3,"the yes of a moment ago was reused")
        model.closeBackup()
    }
} }
