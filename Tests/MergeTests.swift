import Foundation

// Where the four parts of version 2 meet: scanned pages become a file of the item, a share carries files and
// leaves the protected numbers of the new kinds behind, every kind keeps files, and one place erases every copy.

private func pdf(_ words: String,size: Int = 6000) -> Data {
    var bytes = Data("%PDF-1.7 \(words) ".utf8)
    while bytes.count < size { bytes.append(contentsOf:words.utf8) }
    return bytes
}
@MainActor private var kept: [DemoDevice] = []      // a visit asks its device for the time
@MainActor private func device() throws -> DemoDevice { let one = try DemoDevice(); kept.append(one); return one }

enum MergeTests { @MainActor static func run() async {
    await test("T-380 scanned pages join the item as one PDF file, sealed with Save like a file from Files") {
        try expect(ScanPages.most == PhotoStore.fileLimit && ScanPages.most == 50_000_000,"the scan has another limit than a file: \(ScanPages.most)")
        let (model,_,_) = await opened(.demo(.empty))
        model.add(.vehicle)
        let form = try model.form.orThrow("no form")
        form.item.fields[.plate] = "KTW 482"
        let scanned = ScannedFile(name:"Scan 2026-12-19.pdf",pdf:pdf("registration"),pages:2)
        model.attach(scanned,to:form)
        let shot = try form.shots.first.orThrow("the scan is not in the form")
        try expect(!shot.isPicture && shot.side == .other && shot.file == FileInfo(name:"Scan 2026-12-19.pdf",type:"com.adobe.pdf",size:scanned.pdf.count),"\(form.shots)")
        try expect(form.unread.isEmpty && form.front == nil,"the file is read as a picture")
        await model.save(form)
        let item = try model.items.first.orThrow("not saved"), info = try item.files.first.orThrow("no file")
        try expect(item.pictures.isEmpty && info.file?.name == "Scan 2026-12-19.pdf" && info.file?.type == "com.adobe.pdf","\(item.photos)")
        try expect(try await model.photo(info.id) == scanned.pdf,"the PDF changed on the way")
        // Locked while pages were said yes to: they go to the form the same way.
        model.edit(item.id)
        let again = try model.form.orThrow("no form again")
        model.attach(ScannedFile(name:"Scan 2026-12-20.pdf",pdf:pdf("second"),pages:1),to:again)
        try expect(again.shots.filter { !$0.isPicture }.compactMap(\.file?.name) == ["Scan 2026-12-19.pdf","Scan 2026-12-20.pdf"],"\(again.shots)")
        model.form = nil; model.lock()
    }
    await test("T-381 each kind scans what it is: pages for notes and vehicles, cards front and back, a check, a Social Security card") {
        for kind in [Kind.note,.vehicle] { try expect(kind.scanSteps.map(\.pages) == [true] && kind.scanSteps[0].shape == .page && kind.scanAll == "Scan Pages","\(kind): \(kind.scanSteps.map(\.title))") }
        let other = Kind.otherID.scanSteps
        try expect(other.map(\.side) == [.front,.back] && other.allSatisfy { !$0.pages && $0.shape == .card },"other identification: \(other.map(\.title))")
        try expect(Kind.bank.scanSteps.map(\.shape) == [.check] && Kind.socialSecurity.scanSteps.map(\.side) == [.front] && Kind.socialSecurity.scanSteps[0].shape == .card,"a check or a Social Security card")
        // Only a kind that is not made of pages offers Scan Pages among the choices of Add Picture or File.
        let offers = Kind.allCases.filter { !$0.scanSteps.contains(where:\.pages) }
        try expect(Set(Kind.allCases).subtracting(offers) == [.note,.vehicle],"\(offers)")
        // A form of pages keeps asking for more, and a card that has its sides asks for nothing.
        let (model,_,_) = await opened(.demo(.empty))
        model.add(.note)
        let form = try model.form.orThrow("no form")
        model.attach(ScannedFile(name:"Scan 2026-12-19.pdf",pdf:pdf("lease"),pages:1),to:form)
        try expect(form.missingSteps.map(\.pages) == [true] && form.doneSteps.isEmpty,"after one file: \(form.missingSteps.map(\.title))")
        model.form = nil; model.lock()
    }
    await test("T-382 a PIN and a Social Security number, by the names the kinds keep them under, never travel unticked, notes only when ticked, and a field this version does not know never") {
        try expect(ShareChoice.guardedFields.map(\.name) == Field.allCases.filter(\.isProtected).map(\.rawValue) && ShareChoice.guardedFields.map(\.name) == ["pin","ssn"],"\(ShareChoice.guardedFields)")
        for item in [Demo.harbor,Demo.express,Demo.otherID,Demo.ssn] {
            let words = Record.words(item), offered = ShareChoice.guarded(in:words).map(\.name)
            try expect(offered == (item.kind == .socialSecurity ? ["ssn"] : ["pin"]),"\(item.title): \(offered)")
            let plain = ShareChoice().applied(to:words)["fields"]?.fields ?? [:]
            try expect(plain["pin"] == nil && plain["ssn"] == nil && plain["name"] != nil,"\(item.title): a protected number goes unticked")
            var all = ShareChoice(guarded:Set(offered)); all.notes = true
            try expect(all.applied(to:words) == words,"\(item.title): a ticked one stays behind")
        }
        // Also one that is empty, only spaces, or not text, which nothing offers to tick.
        let odd: [String:JSON] = ["kind":.text("otherID"),"title":.text("Odd"),"fields":.object(["pin":.text("   "),"ssn":.int(5),"name":.text("Demo Person")])]
        try expect(ShareChoice.guarded(in:odd).isEmpty && ShareChoice().applied(to:odd)["fields"]?.fields == ["name":.text("Demo Person")],"an odd one went along")
        // A field this version does not know (kept in the vault from a later version) never leaves, ticked or not: it could
        // be protected there.
        let later: [String:JSON] = ["kind":.text("card"),"title":.text("Later"),"fields":.object(["name":.text("Demo Person"),"laterPin":.text("4821")])]
        var every = ShareChoice(guarded:Set(ShareChoice.guardedFields.map(\.name))); every.notes = true
        try expect(ShareChoice().applied(to:later)["fields"]?.fields == ["name":.text("Demo Person")] && every.applied(to:later)["fields"]?.fields == ["name":.text("Demo Person")],"a field of a later version went along")
        // The notes stay behind unless ticked.
        var noted = demoCard("Alder"); noted.fields[.notes] = "Branch 4411, ask for the made-up manager"
        let words = Record.words(noted)
        try expect(ShareChoice.hasNotes(words) && ShareChoice().applied(to:words)["fields"]?.fields?["notes"] == nil,"the notes went along unticked")
        var ticked = ShareChoice(); ticked.notes = true
        try expect(ticked.applied(to:words)["fields"]?.fields?["notes"] == .text("Branch 4411, ask for the made-up manager"),"ticked notes stayed behind")
        try expect(!ShareChoice.hasNotes(Record.words(Item(kind:.card,title:"Birch"))),"notes are offered for a card without any")
        // When Face ID or Touch ID is asked first: a ticked number, or the pictures and files of a Social Security card.
        try expect(ShareChoice().protects(Demo.ssn,pictures:1,files:0) && ShareChoice(guarded:["pin"]).protects(Demo.harbor,pictures:2,files:0) && !ShareChoice().protects(Demo.harbor,pictures:2,files:0)
                   && !ShareChoice(pictures:false,files:false).protects(Demo.ssn,pictures:1,files:1),"when Face ID is asked")
    }
    await test("T-383 a share carries files byte for byte with their names, ticked by default, and adds them as files") {
        let sender = try await device().visit()
        let policy = NewPhoto.file(pdf("made-up policy",size:PhotoStore.piece+5000),name:"Policy.pdf",type:"com.adobe.pdf")
        let card = try await sender.save(demoCard("Alder"),adding:[demoPhoto("front"),policy]).first { $0.title == "Alder" }!
        try expect(ShareChoice().pictures && ShareChoice().files,"files are not ticked by default")
        let parts = try await sender.shareItem(card.id,pictures:true,files:true)
        try expect(parts.pictures.count == 2 && parts.pictures.compactMap(\.file) == [FileInfo(name:"Policy.pdf",type:"com.adobe.pdf",size:policy.picture.jpeg.count)],"\(parts.pictures.map(\.file))")
        let pair = try sharePair()
        let file = try PersonShare.seal(parts,for:pair.receiver,in:pair.sending,me:pair.sendChip,now:shareMade).file
        try expect(file.range(of:Data("made-up policy".utf8)) == nil && file.range(of:Data("Policy.pdf".utf8)) == nil && file.range(of:Data("Alder".utf8)) == nil,"the file is readable")
        let received = try ShareFile.open(file,me:pair.receiveChip,book:pair.receiving,now:shareMade)
        let came = try received.content.pictures.first { $0.file != nil }.orThrow("no file came")
        try expect(came.data == policy.picture.jpeg && came.file?.name == "Policy.pdf" && came.side == .other,"another file came")
        try expect(received.pictureCount == 1 && received.fileCount == 1 && received.item.title == "Alder","the preview counts \(received.pictureCount) and \(received.fileCount)")
        // Into the vault of a device, as Add hands it over: the picture as a picture, the file as a file, kept as it came.
        let receiver = try await device().visit(), id = UUID()
        let added = try await receiver.take(received,as:id,adding:received.asTheyCame).first { $0.id == id }.orThrow("not added")
        let info = try added.files.first.orThrow("the file is not a file")
        try expect(added.pictures.count == 1 && info.file?.name == "Policy.pdf" && info.file?.type == "com.adobe.pdf","\(added.photos)")
        try expect(try await receiver.photo(info.id) == policy.picture.jpeg,"the file changed on the way")
        // Taken out: only the picture goes.
        let bare = try await sender.shareItem(card.id,pictures:true,files:false)
        try expect(bare.pictures.count == 1 && bare.pictures[0].file == nil,"a file went along unticked")
    }
    await test("T-384 a share whose files are larger than 100 MB together is refused before anything is read") {
        func info(_ size: Int) -> PhotoInfo { PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Big.mov",type:"com.apple.quicktime-movie",size:size)) }
        let two = [info(50_000_000),info(50_000_000)], three = two+[info(1)]
        try ShareItem.fits(two,files:true)
        do { try ShareItem.fits(three,files:true); throw Failed(message:"three large files fit") } catch let problem as Problem { try expect(problem == ShareRules.tooLarge,"\(problem.message)") }
        try ShareItem.fits(three,files:false)
        try expect(ShareRules.tooLarge.message.contains("100 MB") && !ShareRules.tooLarge.message.contains("\u{2014}"),"the words")
        // Three files of 40 MB, known only by their sizes: the session refuses before it reads any of them.
        let session = try await device().visit()
        var big = demoCard("Alder"); big.photos = [info(40_000_000),info(40_000_000),info(40_000_000)]
        let sizes = DemoSizes(inner:session,item:big)
        do { _ = try await sizes.shareItem(big.id,pictures:true,files:true); throw Failed(message:"three files of 40 MB fit") } catch let problem as Problem { try expect(problem == ShareRules.tooLarge,"\(problem.message)") }
        let text = try await sizes.shareItem(big.id,pictures:true,files:false)
        try expect(text.pictures.isEmpty && text.words["title"] == .text("Alder"),"without the files it is refused")
    }
    await test("T-631 a share made in the vault leaves without a field or a key that a later version wrote, ticked or not") {
        let owner = try device(), chip = shareChip("later-owner"), receiveChip = shareChip("later-receiver")
        let sender = try await owner.visit()
        let card = try await sender.save(demoCard("Alder"),adding:[]).first { $0.title == "Alder" }.orThrow("not saved")
        try await sender.setName("Demo Owner"); try await sender.adoptKeys(chip)
        let receiving = try shareOwner("Demo Receiver",receiveChip)
        let person = try await sender.addPerson(PersonShare.myCard(receiving,me:receiveChip,now:shareMade).card,proven:true)
        // What a later version wrote into the item: a field and a key of its own, kept in the vault as they came.
        var body = try owner.saved()
        let i = try body.items.firstIndex { $0.id == card.id }.orThrow("no record")
        var words = body.items[i].text[0].value
        var fields = words["fields"]?.fields ?? [:]; fields["laterPin"] = .text("4821")
        (words["fields"],words["later"]) = (.object(fields),.text("made-up secret"))
        body.items[i].text[0].value = words
        try owner.put(body.json)
        let again = try await owner.visit()
        var every = ShareChoice(guarded:Set(ShareChoice.guardedFields.map(\.name))); every.notes = true
        for choice in [ShareChoice(),every] {
            let file = try await again.sealShare(card.id,choice:choice,for:person,me:chip)
            let came = try PersonShare.open(file,in:receiving,me:receiveChip,device:UUID(),now:shareMade+10).received.content.words
            try expect(came["later"] == nil && came["fields"]?.fields?["laterPin"] == nil,"a later version's words went along: \(came)")
            try expect(came["title"] == .text("Alder") && came["kind"] == .text("card") && came["fields"]?.fields?["name"] != nil,"the item did not go: \(came)")
        }
    }
    await test("T-632 the sharing keys live and die with the vault: Remove device forgets them, and a new vault never takes keys a vault before left") {
        let owner = try device(), chip = ShareDevice(chip:.software(),store:.memory())
        owner.share = chip
        let first = try await owner.visit()
        try await first.setName("Demo Owner")
        _ = try await first.myCard(chip)
        let old = try chip.handles(create:false).orThrow("no keys were made")
        // The same vault opened again keeps them.
        _ = try await owner.visit()
        try expect(try chip.handles(create:false) == old,"the keys changed while the vault stayed")
        try await owner.service.eraseHere()
        try expect(try chip.handles(create:false) == nil,"the keys outlived the erased vault")
        // Keys still in the Keychain when there is no vault (an older build, or an erase that ended early): a new vault drops them.
        let leftover = try chip.handles(create:true).orThrow("no keys")
        let fresh = try await owner.visit()
        try expect(try chip.handles(create:false) == nil,"a new vault took the keys a vault before left")
        try await fresh.setName("Kid")
        let card = try await fresh.myCard(chip), now = try chip.handles(create:false).orThrow("no new keys")
        try expect(now != old && now != leftover && card.devices == [DeviceKeys(agree:now.agreeKey,sign:now.signKey)],"the new vault signs with the old keys")
    }
    await test("T-633 an Add that fails after People were changed leaves them as they were: the same share can still be added") {
        let owner = try device(), chip = shareChip("taking-owner")
        let receiver = try await owner.visit()
        try await receiver.setName("Demo Owner"); try await receiver.adoptKeys(chip)
        let mine = try await receiver.myCard(chip)
        let senderChip = shareChip("taking-sender")
        let (book,person) = try PersonShare.add(PersonCard(file:mine.file),proven:true,in:shareOwner("Demo Sender",senderChip),device:UUID(),now:shareMade)
        var parts = ShareItem(words:Record.words(demoCard("Alder")))
        parts.pictures = [SharedPicture(data:Data(repeating:7,count:5000),side:.front,width:300,height:200)]
        let file = try PersonShare.seal(parts,for:person,in:book,me:senderChip,now:owner.now).file
        let received = try await receiver.openShare(file,me:chip)
        // The picture cannot be written: the disk refuses the Photos folder.
        let photos = owner.folder.photos, files = FileManager.default
        try files.setAttributes([.posixPermissions:0o500],ofItemAtPath:photos.path)
        defer { try? files.setAttributes([.posixPermissions:0o700],ofItemAtPath:photos.path) }
        try await refuses("the item was added with its picture refused") { _ = try await receiver.take(received,as:UUID(),adding:received.asTheyCame) }
        try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:photos.path)
        // Locked and opened again, People on the disk do not hold the share as added.
        let again = try await owner.visit()
        let taken = await again.people().taken, titles = await again.items().map(\.title)
        try expect(taken[received.id] == nil && titles.isEmpty,"after the failed Add: taken \(taken), items \(titles)")
        let back = try await again.openShare(file,me:chip)
        _ = try await again.take(back,as:UUID(),adding:back.asTheyCame)
        let added = await again.items().map(\.title)
        try expect(added == ["Alder"],"the share could not be added after a failed Add: \(added)")
    }
    await test("T-613 a share whose pictures are larger than 100 MB together is refused from their sizes in the vault, before any of them is read") {
        let owner = try device(), sender = try await owner.visit()
        // 11 pictures of almost 10 MB each, the largest a picture can be: 110 MB together.
        let big = (0..<11).map { n in NewPhoto(picture:CleanPicture(jpeg:Data(repeating:UInt8(n),count:PhotoStore.limit-PhotoStore.extra),width:300,height:200),side:.other) }
        let card = try await sender.save(demoCard("Alder"),adding:big).first { $0.title == "Alder" }.orThrow("not saved")
        // Gone from the disk: reading any of them would fail as damaged, so only their sizes can refuse it.
        try FileManager.default.removeItem(at:owner.folder.photos)
        do { _ = try await sender.shareItem(card.id,pictures:true,files:true); throw Failed(message:"110 MB of pictures fit") }
        catch let problem as Problem { try expect(problem == ShareRules.tooLarge,"refused otherwise: \(problem.message)") }
        let text = try await sender.shareItem(card.id,pictures:false,files:true)
        try expect(text.pictures.isEmpty && text.words["title"] == .text("Alder"),"without the pictures it is refused")
        // The size in the clear comes from the sealed file, for a picture and for a file.
        let other = try device(), sizes = try await Task.detached { try other.visitNow() }.value
        let policy = NewPhoto.file(pdf("made-up policy",size:PhotoStore.piece+5000),name:"Policy.pdf",type:"com.adobe.pdf"), front = demoPhoto("front")
        let kept = try await sizes.save(demoCard("Birch"),adding:[front,policy]).first { $0.title == "Birch" }.orThrow("not saved")
        let entries = await sizes.body.record(kept.id)?.here ?? []
        try expect(Set(entries.map(\.clearSize)) == [front.picture.jpeg.count,policy.picture.jpeg.count],"sizes \(entries.map(\.clearSize))")
    }
    await test("T-385 one place erases every copy: viewer and share copies, shares and cards on their way out, and nothing else of the folder") {
        let scratch = try scratchFolder(), files = FileManager.default
        for name in [FileCopies.prefix+"a",ShareRules.folderPrefix+"b","export-on-its-way"] { try files.createDirectory(at:scratch.appendingPathComponent(name),withIntermediateDirectories:true) }
        var erased = 0
        var phone = PhoneActions(); phone.scratch = { scratch }; phone.eraseLeftovers = { erased += 1 }
        let model = AppModel(.demo(.empty),phone:phone)
        await model.start()
        try expect(try files.contentsOfDirectory(atPath:scratch.path) == ["export-on-its-way"] && erased == 1,"at the start: \(try files.contentsOfDirectory(atPath:scratch.path)), \(erased)")
        model.moved(to:.active)
        for _ in 0..<200 where !model.isOpen { try await Task.sleep(for:.milliseconds(5)) }
        try expect(erased == 2,"not at the unlock: \(erased)")
        try files.createDirectory(at:scratch.appendingPathComponent(ShareRules.folderPrefix+"c"),withIntermediateDirectories:true)
        model.lock()
        try expect(try files.contentsOfDirectory(atPath:scratch.path) == ["export-on-its-way"] && erased == 3,"at the lock: \(erased)")
    }
    await test("T-386 every kind keeps pictures and files") {
        let (model,_,_) = await opened(.demo(.empty))
        for kind in Kind.allCases {
            model.add(kind)
            let form = try model.form.orThrow("no form for \(kind)")
            form.item.title = "\(kind)"
            model.add(.file(pdf("\(kind)"),name:"\(kind).pdf",type:"com.adobe.pdf"),to:form)
            await model.save(form)
            let item = try model.items.first { $0.title == "\(kind)" }.orThrow("\(kind) not saved")
            try expect(item.files.compactMap(\.file?.name) == ["\(kind).pdf"],"\(kind): \(item.photos)")
        }
        model.lock()
    }
} }

// A vault session that tells of an item with large files, which are never there: a share has to refuse it from its sizes alone.
private struct DemoSizes: VaultSession {
    let inner: any VaultSession, item: Item
    func items() async -> [Item] { [item] }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] { throw Failed(message:"saved") }
    func photo(_ id: UUID) async throws -> Data { throw Failed(message:"a file was read") }
    func trash() async -> Trash { await inner.trash() }
    func change(_ change: TrashChange) async throws -> [Item] { throw Failed(message:"changed") }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] { throw Failed(message:"chosen") }
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport { throw Failed(message:"exported") }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported { throw Failed(message:"imported") }
}

private extension Optional {
    func orThrow(_ message: String) throws -> Wrapped { if let self { return self }; throw Failed(message:message) }
}
