import CryptoKit
import Foundation

// Files besides the pictures, see Core/Files.swift. Invented contents only.
private let go: Export.Progress = { _ in true }
private func demoFile(_ name: String = "Policy.pdf",_ words: String = "made-up policy",size: Int = 4000) -> NewPhoto {
    var bytes = Data("%PDF-1.7 \(words) ".utf8)
    while bytes.count < size { bytes.append(contentsOf:words.utf8) }
    return NewPhoto.file(bytes,name:name,type:"com.adobe.pdf")
}
private func contains(_ bytes: Data,_ words: String) -> Bool { bytes.range(of:Data(words.utf8)) != nil }
@MainActor private var alive: [DemoDevice] = []      // a visit asks its device for the time
@MainActor private func newDevice() throws -> DemoDevice { let device = try DemoDevice(); alive.append(device); return device }

// One device in memory, as in CombineTests.
private final class FileDevice {
    var body: VaultBody
    init() { body = VaultBody().connected(to:Data("an Apple Account".utf8),here:[]) }
    func save(_ item: Item,_ new: [NewPhoto]) throws { let (adding,holding) = try new.sealed(); body = try body.saving(item,adding:adding,holding:holding,now:1_800_000_000) }
    func meet(_ other: FileDevice) { body = body.combined(with:[other.body.news(needed:[],here:other.body.held).body],now:1_800_000_000) }
}

enum FileTests { @MainActor static func run() async {
    await test("T-250 a file is kept byte for byte with its name and type, sealed in a file of its own with its own key") {
        let device = try newDevice(), visit = try await device.visit(), file = demoFile()
        let list = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),file]), item = list[0]
        let info = try item.files.first.orThrow("no file")
        try expect(info.file == FileInfo(name:"Policy.pdf",type:"com.adobe.pdf",size:file.picture.jpeg.count) && info.side == .other && item.pictures.count == 1,"\(info)")
        try expect(try await visit.photo(info.id) == file.picture.jpeg,"another file came back")
        // On the disk: its own sealed file, and nothing of it in the clear, its name neither.
        let sealed = try Data(contentsOf:device.folder.photo(info.id)), vault = try Data(contentsOf:device.folder.vault)
        try expect(sealed.starts(with:PhotoStore.fileHeader) && !contains(sealed,"made-up policy") && !contains(sealed,"%PDF"),"the file can be read")
        try expect(!contains(vault,"Policy.pdf") && !contains(vault,"com.adobe.pdf"),"its name can be read in the vault")
        let entry = try device.saved().photo(info.id).orThrow("no entry"), picture = try device.saved().photo(item.pictures[0].id).orThrow("no picture")
        try expect(entry.key != picture.key && entry.file?.holds == .file(name:"Policy.pdf",type:"com.adobe.pdf") && picture.file?.holds == .picture,"keys or what they hold")
        // The same after a new start, and a text edit writes no file again.
        let before = try device.photoFiles(), again = try await device.visit()
        var edited = await again.items()[0]; edited.title = "Alder 2"
        _ = try await again.save(edited,adding:[])
        let now = await again.items()[0]
        try expect(now.files == item.files && (try device.photoFiles()) == before,"changed by a new start or an edit")
    }
    await test("T-250 a name that came from another device cannot leave its folder, and an empty one becomes File") {
        for (given,wanted) in [("../../vault.v1","-..-vault.v1"),("/etc/hosts","-etc-hosts"),(".hidden","hidden"),("a\u{0}b:c\nd.pdf","a-b-c-d.pdf"),("","File"),("...","File"),("  Lease 2026.pdf ","Lease 2026.pdf")] {
            try expect(Files.name(given) == wanted,"\(given) became \(Files.name(given))")
        }
        let long = Files.name(String(repeating:"x",count:400)+".pdf")
        try expect(long.utf8.count <= 160 && long.hasSuffix(".pdf"),long)
        let scratch = try scratchFolder(), photo = PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"../../escape.txt",type:"public.plain-text",size:4))
        let copy = try FileCopies.write(Data("demo".utf8),of:photo,in:UUID(),scratch:scratch)
        try expect(copy.url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == scratch.standardizedFileURL && copy.name == "-..-escape.txt","it went elsewhere: \(copy.url.path)")
        let mode = (try FileManager.default.attributesOfItem(atPath:copy.url.path)[.posixPermissions] as? NSNumber)?.intValue
        try expect(mode == 0o600,"readable by others: \(String(mode ?? 0,radix:8))")
    }
    await test("T-250 a file sealed in pieces does not open under another ID, with a piece moved, cut off or changed") {
        let clear = Data((0..<(3*PhotoStore.piece+123)).map { UInt8(truncatingIfNeeded:$0*7) }), sealed = try PhotoStore.sealFile(clear)
        try expect(sealed.file.count == PhotoStore.sealedSize(ofFile:clear.count) && PhotoStore.clearSize(ofFile:sealed.file.count) == clear.count,"sizes")
        try expect(try PhotoStore.open(sealed.file,id:sealed.id,key:sealed.key) == clear,"it does not open whole")
        let url = try scratchFolder().appendingPathComponent("sealed"); try sealed.file.write(to:url)
        try PhotoStore.check(url,id:sealed.id,key:sealed.key)
        let head = PhotoStore.fileHeader.count, whole = PhotoStore.piece+16, file = sealed.file
        var wrong: [(String,Data)] = [("cut after a whole piece",file.prefix(head+3*whole)),("cut inside",file.dropLast(5)),("one byte more",file+Data([0])),
                                      ("two pieces exchanged",file.prefix(head)+file.dropFirst(head+whole).prefix(whole)+file.dropFirst(head).prefix(whole)+file.dropFirst(head+2*whole))]
        for at in [0,head,head+whole-1,head+2*whole+9,file.count-1] { var bad = file; bad[at] ^= 1; wrong.append(("bit \(at)",bad)) }
        for (what,bytes) in wrong {
            try await refuses("\(what): it opened") { try PhotoStore.check(bytes,id:sealed.id,key:sealed.key) }
            try bytes.write(to:url); try await refuses("\(what): it opened from the disk") { try PhotoStore.check(url,id:sealed.id,key:sealed.key) }
        }
        try await refuses("another ID opens it") { try PhotoStore.check(file,id:UUID(),key:sealed.key) }
        try await refuses("another key opens it") { try PhotoStore.check(file,id:sealed.id,key:SymmetricKey(size:.bits256).withUnsafeBytes { Data($0) }) }
        // Sealed again, it is a file in pieces once more, under a new key.
        let again = try PhotoStore.sealAgain(file,id:sealed.id,key:sealed.key)
        try expect(again.file.starts(with:PhotoStore.fileHeader) && again.key != sealed.key && (try PhotoStore.open(again.file,id:again.id,key:again.key)) == clear,"sealed again in another way")
    }
    await test("T-251 a file of 50 MB is saved, and a larger one is refused without any change") {
        let device = try newDevice(), visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[])
        let (vault,files) = (try Data(contentsOf:device.folder.vault),try device.photoFiles())
        let large = NewPhoto.file(Data(repeating:7,count:PhotoStore.fileLimit+1),name:"Large.mov",type:"com.apple.quicktime-movie")
        do { _ = try await visit.save(await visit.items()[0],adding:[large]); throw Failed(message:"it was saved") }
        catch let problem as Problem { try expect(problem.message == Files.tooLarge,problem.message) }
        try expect(try Data(contentsOf:device.folder.vault) == vault && device.photoFiles() == files,"something changed")
        let most = NewPhoto.file(Data(repeating:8,count:PhotoStore.fileLimit),name:"Most.mov",type:"com.apple.quicktime-movie")
        let item = try await visit.save(await visit.items()[0],adding:[most])[0]
        try expect(item.files.first?.file?.size == PhotoStore.fileLimit,"\(item.files)")
        try expect(try await visit.photo(item.files[0].id).count == PhotoStore.fileLimit,"it does not open whole")
        // A picture still has its own limit.
        let picture = NewPhoto(picture:CleanPicture(jpeg:Data(count:PhotoStore.limit),width:1,height:1),side:.front)
        try await refuses("a picture of 10 MB was saved") { _ = try await visit.save(item,adding:[picture]) }
    }
    await test("T-252 a removed file waits in the Trash under its name, comes back, and Delete for Good erases it") {
        let device = try newDevice(), visit = try await device.visit()
        var item = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoFile()])[0]
        let file = item.files[0]
        item.photos.removeAll { $0.id == file.id }
        _ = try await visit.save(item,adding:[])
        var trash = await visit.trash()
        let thing = try trash.things.first { $0.id == file.id }.orThrow("not in the Trash")
        try expect(thing.title == "Policy.pdf" && trash.count == "1 file","\(thing.title), \(trash.count)")
        _ = try await visit.change(.putBack(thing))
        try expect(await visit.items()[0].files.map(\.id) == [file.id],"it did not come back")
        item = await visit.items()[0]; item.photos.removeAll { $0.id == file.id }
        _ = try await visit.save(item,adding:[])
        trash = await visit.trash()
        _ = try await visit.change(.forGood(try trash.things.first { $0.id == file.id }.orThrow("gone from the Trash")))
        try expect(!(try device.photoFiles()).contains(file.id.uuidString) && device.saved().good.contains(file.id),"its file is still there")
    }
    await test("T-253 files go into an export and come out of it with their names, and one of 50 MB opens there") {
        let device = try newDevice(), visit = try await device.visit(), big = NewPhoto.file(Data(repeating:3,count:PhotoStore.fileLimit),name:"Scan.tiff.zip",type:"public.zip-archive")
        _ = try await visit.save(demoCard("Alder"),adding:[demoFile(),big,demoPhoto("front")])
        let file = try scratchFolder().appendingPathComponent("all.touchsafe")
        let report = try await visit.export(to:file,password:exportPassword,go)
        try expect(report.pictures == 3 && report.missing.isEmpty,"\(report)")
        try expect(!contains(try Data(contentsOf:file),"Policy.pdf"),"a name can be read in the file")
        let other = try newDevice(), next = try await other.visit()
        let brought = try await next.importing(try await Task.detached { try ExportSource(file).open(exportPassword,go) }.value,go)
        let there = await next.items()[0], here = await visit.items()[0]
        try expect(brought.pictures == 3 && there.files.map(\.file) == here.files.map(\.file),"\(brought), \(there.files)")
        for info in there.files { let (a,b) = (try await next.photo(info.id),try await visit.photo(info.id)); try expect(a == b,"\(info.file!.name) differs") }
        // A file that is missing is named as a file.
        try FileManager.default.removeItem(at:device.folder.photo(here.files.first { $0.file?.name == "Policy.pdf" }!.id))
        let short = try await visit.export(to:file,password:exportPassword,go)
        try expect(short.missing == ["File Policy.pdf of Alder"],"\(short.missing)")
    }
    await test("T-253 500 MB of files are exported and imported with less than 200 MB of memory, and so is one of 50 MB") {
        for count in [1,10] {
            let device = try DemoDevice(), visit = try await device.visit()
            for n in 0..<count { _ = try await visit.save(demoCard("Card \(n)"),adding:[NewPhoto.file(SymmetricKey(size:.init(bitCount:256)).withUnsafeBytes { Data($0) }+Data(repeating:UInt8(n),count:PhotoStore.fileLimit-32),name:"Large \(n).mov",type:"com.apple.quicktime-movie")]) }
            let file = try scratchFolder().appendingPathComponent("large.touchsafe"), other = try DemoDevice()
            for (word,device) in [("export",device),("bring",other)] {
                let started = Date(), child = try await startChild([word,device.folder.url.path,device.key.withUnsafeBytes { Data($0).base64EncodedString() },file.path])
                let numbers = child.output.split(separator:" ").compactMap { Int($0) }
                try expect(child.status == 0 && numbers.count == 4 && numbers[0] == count,"\(word): \(child.output)")
                print("note   \(count) of 50 MB, \(word): \(numbers[2]) MB more than the \(numbers[3]) MB before, in \(Int(Date().timeIntervalSince(started))) s")
                if word == "export" { try expect(numbers[1] >= count*PhotoStore.fileLimit,"only \(numbers[1]) bytes") }
                try expect(numbers[2]+numbers[3] < 200,"\(word) took \(numbers[2]+numbers[3]) MB")
            }
            try expect(try other.photoFiles().count == count,"not every file arrived")
            try? FileManager.default.removeItem(at:device.folder.url.deletingLastPathComponent())
            try? FileManager.default.removeItem(at:other.folder.url.deletingLastPathComponent())
            try? FileManager.default.removeItem(at:file.deletingLastPathComponent())
        }
    }
    await test("T-254 a picture or file of a kind that only a newer version knows is kept, combined, exported and imported, and never opens here") {
        let device = try newDevice(), visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoFile()])
        // As a newer version would write it: another word, and a key of its own.
        var json = try device.json()
        json[["items",0,"photos",1,"what"]] = .text("hologram")
        json[["items",0,"photos",1,"depth"]] = .int(12)
        json[["items",0,"photos",1,"name"]] = .text("Seal.holo")
        try device.put(json)
        let again = try await device.visit(), item = await again.items()[0], strange = try item.photos.first { $0.newer }.orThrow("not shown as newer")
        try expect(strange.file == nil && !strange.isPicture && item.files.count == 1 && item.pictures.count == 1,"\(item.photos)")
        // An edit that drops it, or gives it a side, changes nothing about it.
        var edited = item; edited.title = "Alder 2"; edited.photos.removeAll { $0.id == strange.id }
        _ = try await again.save(edited,adding:[])
        var after = await again.items()[0]
        try expect(after.photos.contains { $0.id == strange.id && $0.newer },"it was taken away")
        after.photos = after.photos.map { var photo = $0; if photo.id == strange.id { photo.side = .front }; return photo }
        _ = try await again.save(after,adding:[])
        let kept = try device.json()[["items",0,"photos"]]?.items?.first { $0.fields?["id"]?.uuid == strange.id }
        try expect(kept?.fields?["what"] == .text("hologram") && kept?.fields?["depth"] == .int(12) && kept?.fields?["name"] == .text("Seal.holo"),"\(String(describing:kept))")
        let trashed = await again.trash()
        try expect(!trashed.things.contains { $0.id == strange.id } && (try device.saved()).photo(strange.id)?.standing == .list,"it went to the Trash")
        // The screens: it does not open, and it is not offered for sharing.
        let (model,_,_) = await opened(Services(vault:device.another(),pictures:ImagePictureCleaner()))
        Remembered.toldSharing = true; defer { Remembered.toldSharing = false }
        model.view(strange.id,of:item.id)
        await model.share(strange.id,of:item.id)
        try await Task.sleep(for:.milliseconds(200))
        try expect(model.viewing == nil && model.opened == nil && model.sharing == nil,"it was opened or shared")
        // Combined with another device, exported and imported as it is.
        let one = FileDevice(), two = FileDevice()
        one.body = try device.saved().connected(to:Data("an Apple Account".utf8),here:[])
        two.meet(one); one.meet(two)
        try expect(two.body.photo(strange.id)?.info.newer == true && one.body.photo(strange.id)?.json == two.body.photo(strange.id)?.json,"lost in combining")
        let file = try scratchFolder().appendingPathComponent("all.touchsafe")
        _ = try await again.export(to:file,password:exportPassword,go)
        let other = try newDevice(), next = try await other.visit()
        _ = try await next.importing(try await Task.detached { try ExportSource(file).open(exportPassword,go) }.value,go)
        let imported = try other.json()[["items",0,"photos"]]?.items?.first { $0.fields?["id"]?.uuid == strange.id }
        try expect(imported?.fields?["what"] == .text("hologram") && imported?.fields?["depth"] == .int(12),"lost in export: \(String(describing:imported))")
        model.lock()
    }
    await test("T-255 files added on two devices apart are both kept, and the question names them") {
        let one = FileDevice(), two = FileDevice()
        try one.save(demoCard("Alder"),[])
        two.meet(one)
        try one.save(one.body.list[0],[demoFile("One.pdf")])
        try two.save(two.body.list[0],[demoFile("Two.pdf")])
        one.meet(two); two.meet(one)
        let item = one.body.list[0]
        try expect(Set(item.files.compactMap(\.file?.name)) == ["One.pdf","Two.pdf"] && two.body.list[0].files.count == 2,"\(item.files)")
        let question = try item.question.orThrow("no question")
        try expect(Set(question.photos.compactMap(\.info.file?.name)) == ["One.pdf","Two.pdf"],"\(question.photos.map(\.info))")
    }
    await test("T-256 the decrypted copy is erased when the viewer closes, when sharing ends, at a lock and at the start") {
        let device = try newDevice(), scratch = try scratchFolder()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoFile()])
        var phone = PhoneActions(); phone.scratch = { scratch }
        let model = AppModel(Services(vault:device.another(),pictures:ImagePictureCleaner()),phone:phone)
        await model.start(); model.moved(to:.active)
        for _ in 0..<400 where !model.isOpen { try await Task.sleep(for:.milliseconds(5)) }
        let item = try model.items.first.orThrow("not saved"), info = try item.files.first.orThrow("no file")
        func copies() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath:scratch.path).filter { $0.hasPrefix(FileCopies.prefix) } }
        @MainActor func waitOpened() async throws -> OpenedFile { for _ in 0..<400 where model.opened == nil { try await Task.sleep(for:.milliseconds(5)) }; return try model.opened.orThrow("it did not open") }
        model.view(info.id,of:item.id)
        let copy = try await waitOpened()
        let inside = try Data(contentsOf:copy.url), saved = try await model.photo(info.id)
        try expect(model.viewing == nil && inside == saved && copy.url.lastPathComponent == "Policy.pdf","not the file")
        model.closeFile()
        try expect(try copies().isEmpty,"left after the viewer: \(try copies())")
        model.view(info.id,of:item.id); _ = try await waitOpened()
        model.lock()
        try expect(try copies().isEmpty && model.opened == nil,"left after a lock")
        await model.unlock(); try expect(model.isOpen,"it did not open again")
        Remembered.toldSharing = true; defer { Remembered.toldSharing = false }
        await model.share(info.id,of:item.id)
        guard case .file(let shared) = model.sharing else { throw Failed(message:"not shared as a file: \(String(describing:model.sharing))") }
        try expect(shared.name == "Policy.pdf" && FileManager.default.fileExists(atPath:shared.url.path),"not under its name")
        model.sharing = nil
        try expect(try copies().isEmpty,"left after sharing")
        // What an ended app left behind goes at the next start.
        try FileManager.default.createDirectory(at:scratch.appendingPathComponent(FileCopies.prefix+"left/x.pdf"),withIntermediateDirectories:true)
        let next = AppModel(Services(vault:device.another(),pictures:ImagePictureCleaner()),phone:phone)
        await next.start()
        try expect(try copies().isEmpty,"left after a start")
        model.lock(); next.lock()
    }
    await test("T-257 a file in the form has no side, is never read as a picture, and is saved with Save or goes with Remove") {
        let (model,_,_) = await opened(.demo(.empty))
        model.add(.note)
        let form = try model.form.orThrow("no form")
        form.item.fields[.text] = "Lease"
        model.add(demoFile("Lease.pdf"),to:form)
        model.add(demoFile("Gone.pdf"),to:form)
        try expect(form.unread.isEmpty && form.front == nil && form.nextSide == .front && form.added.compactMap(\.file?.name) == ["Lease.pdf","Gone.pdf"],"\(form.shots)")
        form.shots.removeAll { $0.file?.name == "Gone.pdf" }
        await model.save(form)
        let item = try model.items.first.orThrow("not saved")
        try expect(item.files.compactMap(\.file?.name) == ["Lease.pdf"] && item.pictures.isEmpty && model.form == nil,"\(item.photos)")
        // Edited again, it stands in the form as a saved file.
        model.edit(item.id)
        try expect(model.form?.shots.first.map { $0.isSaved && !$0.isPicture && $0.file?.name == "Lease.pdf" } == true,"not in the form")
        model.form = nil; model.lock()
    }
} }

private extension Optional {
    func orThrow(_ message: String) throws -> Wrapped { if let self { return self }; throw Failed(message:message) }
}
