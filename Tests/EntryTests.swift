import CryptoKit
import Foundation

// Share Entry: one item sealed for somebody else's TouchSafe, its key in a QR code, and added there once.

@MainActor private var kept: [DemoDevice] = []      // a visit asks its device for the time
@MainActor private func device() throws -> DemoDevice { let one = try DemoDevice(); kept.append(one); return one }
private func list(_ visit: any VaultSession) async -> [Item] { await visit.items().map { var item = $0; item.shown = nil; return item } }
private func throwsProblem(_ expected: Problem,_ what: String,_ body: () async throws -> Void) async throws {
    do { try await body() } catch let problem as Problem { try expect(problem == expected,"\(what): \(problem.message)"); return }
    catch { throw Failed(message:"\(what): \(error)") }
    throw Failed(message:"\(what): it went through")
}
private func opened(_ file: URL,_ key: EntryKey) async throws -> OpenedEntry { try await Task.detached { try EntrySource.arrived(file).open(key) }.value }
private func written(_ parts: EntryParts,_ file: URL) async throws -> EntryKey { try await Task.detached { try EntryFile.write(parts,to:file) }.value }
private func adding(_ entry: OpenedEntry) -> [NewPhoto] { entry.pictures.map { NewPhoto(picture:CleanPicture(jpeg:$0.jpeg,width:$0.width,height:$0.height),side:$0.side) } }

// A card with two pictures on one device, sealed into a file the way Share does it.
@MainActor private func shared(_ choice: EntryChoice = EntryChoice()) async throws -> (Item,any VaultSession,URL,EntryKey) {
    let sender = try await device().visit()
    let card = try await sender.save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)]).first { $0.title == "Alder" }!
    var parts = try await sender.entry(card.id,pictures:choice.pictures,files:choice.files)
    parts.words = choice.applied(to:parts.words)
    let file = try scratchFolder().appendingPathComponent("\(EntryFile.name).\(EntryFile.fileEnding)")
    return (card,sender,file,try await written(parts,file))
}
// A file as another version might write it: any list, any start.
private func crafted(_ list: JSON,header: Data = EntryFile.header,key: EntryKey,to file: URL) throws {
    let clear = try JSONEncoder().encode(list), start = header+key.shareBytes+Export.bytes(clear.count+28)
    try (start+AES.GCM.seal(clear,using:key.key,authenticating:start).combined!).write(to:file)
}

enum EntryTests { @MainActor static func run() async {
    await test("T-340 a shared entry goes through the QR code and comes in as a new item with new IDs and its pictures") {
        let (card,sender,file,key) = try await shared()
        // The code on the screen, read back from its picture as the camera of the other device would.
        guard let image = QRCode.image(key.code) else { throw Failed(message:"no QR code") }
        let found = QRCode.keys(in:image)
        try expect(found.count == 1 && found[0].code == key.code && found[0].share == key.share,"the QR code does not give the key back")
        try expect(key.code.count < 100 && !key.code.contains("Alder") && !key.code.contains("Demo") && key.code.hasPrefix("TSE1:"),"the QR code says more than the key: \(key.code)")
        // Nothing in the file can be read, and nothing is beside it.
        let bytes = try Data(contentsOf:file)
        for word in ["Alder","Demo Person","4000 0000","demo photo","fields","\"key\""] { try expect(bytes.range(of:Data(word.utf8)) == nil,"\(word) can be read") }
        try expect(bytes.starts(with:Data("TouchSafe/entry/1\n".utf8)),"another start")
        try expect(try FileManager.default.contentsOfDirectory(atPath:file.deletingLastPathComponent().path) == [file.lastPathComponent],"something else was left beside it")
        try expect((try FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int) == 0o600,"others may read it")
        // The other person's vault
        let receiver = try device(), visit = try await receiver.visit()
        _ = try await visit.save(demoCard("Birch"),adding:[])
        let entry = try await opened(file,found[0])
        try expect(entry.item.title == "Alder" && entry.item.fields == card.fields && entry.pictures.map(\.side) == [.front,.back],"another entry: \(entry.item)")
        try expect(await !visit.hasAccepted(entry.share),"accepted before")
        let id = UUID(), after = try await visit.accept(entry,as:id,adding:adding(entry))
        guard let added = after.first(where:{ $0.title == "Alder" }) else { throw Failed(message:"not added") }
        try expect(after.count == 2 && added.id == id && added.id != card.id && added.fields == card.fields,"not added as a new item")
        try expect(Set(added.photos.map(\.id)).isDisjoint(with:card.photos.map(\.id)) && added.photos.map(\.side) == [.front,.back],"the pictures kept their IDs")
        for (mine,theirs) in zip(card.photos,added.photos) { try expect(try await sender.photo(mine.id) == (try await visit.photo(theirs.id)),"another picture") }
        // It is on the disk, sealed like any new picture, and Birch is as it was.
        let again = try await receiver.visit(), saved = try receiver.saved()
        try expect(await list(again).map(\.title).sorted() == ["Alder","Birch"] && saved.accepted == [entry.share] && (try receiver.photoFiles()).count == 2,"after a new start something is missing")
        // T-345: without pictures, only the text goes.
        let (_,_,bare,bareKey) = try await shared(EntryChoice(pictures:false))
        let text = try await opened(bare,bareKey); try expect(text.pictures.isEmpty && text.item.title == "Alder","pictures went along")
    }
    await test("T-341 a wrong key, a key of another share and a mistyped code open nothing") {
        let (_,_,file,key) = try await shared()
        let source = try EntrySource.arrived(file)
        try await throwsProblem(EntryFile.wrongKey,"another key") { _ = try await opened(file,EntryKey(share:key.share)) }
        try await throwsProblem(EntryFile.otherShare,"another share") { _ = try await opened(file,EntryKey()) }
        // Typed, in any case, with O for 0 and dashes between the groups
        let typed = key.typed.joined(separator:"-").lowercased().replacingOccurrences(of:"0",with:"o")
        guard let back = EntryKey(typed:typed,share:source.share) else { throw Failed(message:"the typed code is not read") }
        try expect(back.code == key.code && key.typed.count == 13 && key.typed.allSatisfy { $0.count == 4 },"the typed code is another one")
        _ = try await opened(file,back)
        var wrong = Array(key.typed.joined()); wrong[20] = wrong[20] == "A" ? "B" : "A"
        if let mistyped = EntryKey(typed:String(wrong),share:source.share) { try await throwsProblem(EntryFile.wrongKey,"a mistyped code") { _ = try await opened(file,mistyped) } }
        try expect(EntryKey(typed:String(key.typed.joined().dropLast()),share:source.share) == nil && EntryKey(typed:"not a code!",share:source.share) == nil,"half a code is taken")
        try expect(EntryKey(code:"TSE1:\(Base32.encode(key.shareBytes))") == nil && EntryKey(code:"https://example.com") == nil,"another QR code is taken for a key")
    }
    await test("T-342 a damaged or cut file, or one that is not ours, is refused and changes nothing") {
        let (_,_,file,key) = try await shared(), bytes = try Data(contentsOf:file)
        let receiver = try device(), visit = try await receiver.visit()
        _ = try await visit.save(demoCard("Birch"),adding:[]); let before = try receiver.saved()
        func with(_ change: (inout Data) -> Void) throws -> URL {
            var copy = bytes; change(&copy)
            let place = try scratchFolder().appendingPathComponent("damaged.\(EntryFile.fileEnding)"); try copy.write(to:place); return place
        }
        let front = EntryFile.front
        // A changed list cannot be told from a wrong key: either way nothing opens.
        try await throwsProblem(EntryFile.wrongKey,"a changed list") { _ = try await opened(try with { $0[front+40] ^= 1 },key) }
        try await throwsProblem(EntryFile.wrongKey,"a changed size") { _ = try await opened(try with { $0[front-1] ^= 1 },key) }
        try await throwsProblem(EntryFile.damaged,"a changed picture") { _ = try await opened(try with { $0[$0.count-5] ^= 1 },key) }
        try await throwsProblem(EntryFile.damaged,"a cut picture") { _ = try await opened(try with { $0.removeLast(100) },key) }
        try await throwsProblem(EntryFile.damaged,"more after the end") { _ = try await opened(try with { $0.append(Data(count:10)) },key) }
        try await throwsProblem(EntryFile.damaged,"only the start") { _ = try await opened(try with { $0 = $0.prefix(front+10) },key) }
        try await throwsProblem(EntryFile.otherShare,"another ID at the start") { _ = try await opened(try with { $0[EntryFile.header.count] ^= 1 },key) }
        try await throwsProblem(EntryFile.notOurs,"an exported file") { _ = try await opened(try with { $0.replaceSubrange(0..<EntryFile.header.count,with:Export.header) },key) }
        let picture = try scratchFolder().appendingPathComponent("card.jpg"); try bytes.write(to:picture)
        try await throwsProblem(EntryFile.notOurs,"another ending") { _ = try await opened(picture,key) }
        try expect(try receiver.saved() == before,"the vault changed")
    }
    await test("T-343 a share is added once, also after a new start") {
        let (_,_,file,key) = try await shared()
        let receiver = try device(), visit = try await receiver.visit(), entry = try await opened(file,key)
        _ = try await visit.accept(entry,as:UUID(),adding:adding(entry))
        try expect(await visit.hasAccepted(entry.share),"it is not remembered")
        try await throwsProblem(EntryFile.again,"the same share again") { _ = try await visit.accept(entry,as:UUID(),adding:adding(entry)) }
        let again = try await receiver.visit()
        try await throwsProblem(EntryFile.again,"after a new start") { _ = try await again.accept(entry,as:UUID(),adding:adding(entry)) }
        try expect(await again.items().count == 1 && (try receiver.photoFiles()).count == 2,"it came in twice")
        // A second share of the same item is another share, and comes in as another item.
        let (_,_,second,secondKey) = try await shared(); let other = try await opened(second,secondKey)
        _ = try await again.accept(other,as:UUID(),adding:adding(other)); try expect(await again.items().count == 2,"a new share was refused")
    }
    await test("T-344 a share added on one device is refused on the other devices of the same person once they have combined") {
        let (_,_,file,key) = try await shared(), entry = try await opened(file,key)
        let phone = try device(), visit = try await phone.visit(), id = UUID()
        _ = try await visit.accept(entry,as:id,adding:adding(entry))
        // The iPad has a vault of its own and learns of the share from the phone's file, as from iCloud.
        let pad = VaultBody(), news = try phone.saved().news(needed:[],here:[])
        let read = try News(news.json)
        try expect(read.body.accepted == [entry.share],"the file for the other devices does not say it")
        let combined = pad.combined(with:[read.body],now:1_800_000_000)
        try expect(combined.accepted == [entry.share] && combined.record(id) != nil,"not combined")
        try await throwsProblem(EntryFile.again,"on the iPad") { _ = try combined.accepting(entry,as:UUID(),adding:[],now:1_800_000_000) }
        var lacking = combined; lacking.accepted = []; try expect(combined.knows(news) && !lacking.knows(news),"a device that does not know the share knows everything")
        // The order does not matter, and nothing leaves the list.
        try expect(read.body.combined(with:[pad],now:1_800_000_000).accepted == [entry.share] && combined.combined(with:[pad],now:1_800_000_000).accepted == [entry.share],"the list lost it")
    }
    await test("T-345 a PIN and a Social Security number stay behind unless ticked") {
        let card: [String:JSON] = ["kind":.text("card"),"title":.text("Alder"),"fields":.object(["number":.text("4000 0000 0000 0002"),"pin":.text("4821"),"name":.text("Demo Person")])]
        let ssn: [String:JSON] = ["kind":.text("socialSecurity"),"title":.text("Social Security"),"fields":.object(["ssn":.text("000-00-0000"),"name":.text("Demo Person")])]
        try expect(EntryChoice.guarded(in:card).map(\.title) == ["PIN"] && EntryChoice.guarded(in:ssn).map(\.title) == ["Social Security number"],"what can be ticked")
        try expect(EntryChoice.guarded(in:Record.words(demoCard("Alder"))).isEmpty,"a card without a PIN offers one")
        let plain = EntryChoice()
        try expect(plain.applied(to:card)["fields"]?.fields?["pin"] == nil && plain.applied(to:card)["fields"]?.fields?["number"] != nil,"the PIN went along")
        try expect(plain.applied(to:ssn)["fields"]?.fields?["ssn"] == nil && plain.applied(to:ssn)["fields"]?.fields?["name"] != nil,"the Social Security number went along")
        try expect(EntryChoice(guarded:["pin"]).applied(to:card) == card && EntryChoice(guarded:["ssn"]).applied(to:ssn) == ssn,"a ticked one stayed behind")
        // From the vault, as the words are kept there, through the file and into the other vault.
        var body = VaultBody(); let pen = Pen(body), id = UUID()
        body.items = [Record(id:id,text:[pen.change(card)],place:[pen.change(["place":.text("list")])])]; body.seen = pen.seen
        let (words,photos) = try body.sharing(id)
        try expect(words == card && photos.isEmpty,"the vault gives other words")
        let file = try scratchFolder().appendingPathComponent("pin.\(EntryFile.fileEnding)")
        let key = try await written(EntryParts(words:plain.applied(to:words)),file), entry = try await opened(file,key)
        try expect(entry.words["fields"]?.fields?["pin"] == nil,"the PIN is in the file")
        let other = VaultBody(), newID = UUID(), added = try other.accepting(entry,as:newID,adding:[],now:1_800_000_000)
        try expect(added.record(newID)?.words.first?.value["fields"]?.fields?["pin"] == nil && added.record(newID)?.item.fields[.number] == "4000 0000 0000 0002","the PIN came in")
        // With it ticked it arrives, kept as it came, also where this version does not know the field.

        let ticked = try await written(EntryParts(words:EntryChoice(guarded:["pin"]).applied(to:words)),file), all = try await opened(file,ticked)
        try expect(try other.accepting(all,as:newID,adding:[],now:1_800_000_000).record(newID)?.words.first?.value["fields"]?.fields?["pin"] == .text("4821"),"a ticked PIN is lost")
    }
    await test("T-346 an entry from a newer TouchSafe is refused and changes nothing") {
        let key = EntryKey(), folder = try scratchFolder(), file = folder.appendingPathComponent("newer.\(EntryFile.fileEnding)")
        let text: JSON = .object(["kind":.text("card"),"title":.text("Alder"),"fields":.object([:])])
        try crafted(.object(["format":.int(2),"reader":.int(2),"text":text,"pictures":.list([])]),key:key,to:file)
        try await throwsProblem(EntryFile.newer,"a higher reader") { _ = try await opened(file,key) }
        try crafted(.object(["format":.int(2),"reader":.int(2),"words":.text("in a shape of the future")]),key:key,to:file)
        try await throwsProblem(EntryFile.newer,"a newer shape") { _ = try await opened(file,key) }
        try crafted(.object(["format":.int(2),"reader":.int(1),"text":.object(["kind":.text("boat"),"title":.text("Alder")]),"pictures":.list([])]),key:key,to:file)
        try await throwsProblem(EntryFile.newer,"a kind of a newer version") { _ = try await opened(file,key) }
        try crafted(.object(["format":.int(1),"reader":.int(1),"text":text,"pictures":.list([])]),header:Data("TouchSafe/entry/2\n".utf8),key:key,to:file)
        try await throwsProblem(EntryFile.newer,"a newer start") { _ = try await opened(file,key) }
        // A newer one that this version can read: its other fields and keys stay with the item.
        let more: JSON = .object(["kind":.text("card"),"title":.text("Alder"),"color":.text("teal"),"fields":.object(["number":.text("4000"),"tail":.text("N1234")])])
        try crafted(.object(["format":.int(2),"reader":.int(1),"text":more,"pictures":.list([]),"later":.bool(true)]),key:key,to:file)
        let entry = try await opened(file,key), id = UUID(), added = try VaultBody().accepting(entry,as:id,adding:[],now:1_800_000_000)
        try expect(added.record(id)?.words.first?.value == more.fields,"what a newer version wrote is lost")
    }
    await test("T-347 the sender's file is only in the scratch folder until sharing ends, and the key goes at Done and at the lock") {
        let sender = try device(), receiver = try device(), scratch = try scratchFolder()
        var phone = PhoneActions(); phone.scratch = { scratch }
        @MainActor func start(_ device: DemoDevice) async -> AppModel {
            let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner()),phone:phone); await model.start(); model.moved(to:.active)
            for _ in 0..<400 where !model.isOpen { if !device.folder.has(device.folder.vault) { await model.takeStep() }; try? await Task.sleep(for:.milliseconds(5)) }
            return model
        }
        func inScratch() throws -> [String] { try FileManager.default.subpathsOfDirectory(atPath:scratch.path) }
        let model = await start(sender), cleaner = ImagePictureCleaner(), item = Demo.full[0]
        var card = item; card.id = UUID(); card.photos = []
        let picture = try await cleaner.clean(DemoPictures.card(item,.front))
        _ = try await model.session!.save(card,adding:[NewPhoto(picture:picture,side:.front)]); model.show(await model.session!.items())
        model.openShareEntry(card.id)
        try expect(model.entry.sending == card.id && model.entry.stage == .choosing && model.entry.pictureCount == 1 && model.entry.choice == EntryChoice(),"the choice is not there")
        await model.sealEntry()
        guard case .handing(let file) = model.entry.stage, model.entry.key != nil else { throw Failed(message:"not handed: \(model.entry.problem ?? "")") }
        try expect(file.path.hasPrefix(scratch.path) && file.pathExtension == EntryFile.fileEnding && file.deletingPathExtension().lastPathComponent == "TouchSafe Entry","in another place: \(file.path)")
        let bytes = try Data(contentsOf:file); try expect(bytes.range(of:Data(item.title.utf8)) == nil && bytes.range(of:Data(picture.jpeg.prefix(64))) == nil,"something can be read in the file")
        let other = scratch.appendingPathComponent("arrived.\(EntryFile.fileEnding)"); try FileManager.default.copyItem(at:file,to:other)
        // Cancel in the share sheet: nothing went, so the key goes, too.
        model.entryHanded(sent:false); try expect(model.entry.stage == .choosing && model.entry.key == nil && (try inScratch()) == ["arrived.\(EntryFile.fileEnding)"],"after a cancel")
        await model.sealEntry(); model.lock()
        try expect(model.entry.page == nil && model.entry.key == nil && (try inScratch()) == ["arrived.\(EntryFile.fileEnding)"],"after the lock the file or the key is still there")
        await model.unlock(); model.openShareEntry(card.id); await model.sealEntry()
        guard case .handing(let last) = model.entry.stage, let key = model.entry.key else { throw Failed(message:"not handed again") }
        try FileManager.default.removeItem(at:other); try FileManager.default.copyItem(at:last,to:other)
        model.entryHanded(sent:true); try expect(model.entry.stage == .code && model.entry.key?.code == key.code && (try inScratch()) == ["arrived.\(EntryFile.fileEnding)"],"the code is not shown, or the file stays")
        model.closeEntry(); try expect(model.entry.page == nil && model.entry.key == nil,"Done keeps the key")
        // The other person: the file, the code, what comes, and Add.
        let theirs = await start(receiver)
        theirs.entryArrived(other); try expect(theirs.entry.page == .receive && theirs.entry.stage == .scanning,"the entry does not open its page")
        await theirs.beginReceiving(); try expect(theirs.entry.stage == .scanning,"refused before")
        await theirs.openEntry(EntryKey(share:key.share)); try expect(theirs.entry.stage == .scanning && theirs.entry.problem == EntryFile.wrongKey.message,"a wrong key")
        theirs.typeEntryCode(); theirs.entry.typed = key.typed.joined(separator:" "); await theirs.openTypedCode()
        guard case .preview(let entry) = theirs.entry.stage else { throw Failed(message:"no preview: \(theirs.entry.problem ?? "")") }
        try expect(entry.item.title == item.title && entry.pictures.count == 1,"another preview")
        theirs.lock(); try expect(theirs.entry.stage == .scanning && theirs.entry.source != nil,"a lock keeps what was opened, or drops what came"); await theirs.takeStep()       // a vault with nothing in it yet is made again
        await theirs.openEntry(key); await theirs.addEntry()
        guard let id = theirs.path.last, let added = theirs.item(id) else { throw Failed(message:"not added: \(theirs.entry.problem ?? "")") }
        try expect(theirs.entry.page == nil && added.title == item.title && added.photos.count == 1 && added.id != card.id,"not added as a new item")
        // The same file again
        theirs.entryArrived(other); await theirs.beginReceiving(); try expect(theirs.entry.stage == .refused(EntryFile.again.message),"a second time is not refused")
        theirs.closeEntry(); theirs.entryArrived(scratch.appendingPathComponent("gone.\(EntryFile.fileEnding)")); try expect(theirs.notice != nil && theirs.entry.page == nil,"a missing file says nothing")
    }
} }
