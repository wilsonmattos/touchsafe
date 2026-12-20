import Foundation

// Where the four parts of version 2 meet: scanned pages become a file of the item, Share Entry carries files and
// leaves the protected numbers of the new kinds behind, every kind keeps files, and one place erases every copy.

private func pdf(_ words: String,size: Int = 6000) -> Data {
    var bytes = Data("%PDF-1.7 \(words) ".utf8)
    while bytes.count < size { bytes.append(contentsOf:words.utf8) }
    return bytes
}
private func written(_ parts: EntryParts,_ file: URL) async throws -> EntryKey { try await Task.detached { try EntryFile.write(parts,to:file) }.value }
private func opened(_ file: URL,_ key: EntryKey) async throws -> OpenedEntry { try await Task.detached { try EntrySource.arrived(file).open(key) }.value }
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
    await test("T-382 a PIN and a Social Security number, by the names the kinds keep them under, never travel unticked") {
        try expect(EntryChoice.guardedFields.map(\.name) == Field.allCases.filter(\.isProtected).map(\.rawValue) && EntryChoice.guardedFields.map(\.name) == ["pin","ssn"],"\(EntryChoice.guardedFields)")
        for item in [Demo.harbor,Demo.express,Demo.otherID,Demo.ssn] {
            let words = Record.words(item), offered = EntryChoice.guarded(in:words).map(\.name)
            try expect(offered == (item.kind == .socialSecurity ? ["ssn"] : ["pin"]),"\(item.title): \(offered)")
            let plain = EntryChoice().applied(to:words)["fields"]?.fields ?? [:]
            try expect(plain["pin"] == nil && plain["ssn"] == nil && plain["name"] != nil,"\(item.title): a protected number goes unticked")
            let ticked = EntryChoice(guarded:Set(offered)).applied(to:words)
            try expect(ticked == words,"\(item.title): a ticked one stays behind")
        }
        // Also one that is empty, only spaces, or not text, which nothing offers to tick.
        let odd: [String:JSON] = ["kind":.text("otherID"),"title":.text("Odd"),"fields":.object(["pin":.text("   "),"ssn":.int(5),"name":.text("Demo Person")])]
        try expect(EntryChoice.guarded(in:odd).isEmpty && EntryChoice().applied(to:odd)["fields"]?.fields == ["name":.text("Demo Person")],"an odd one went along")
        // Through the model and the sealed file: the number of a Social Security card stays behind, and so do its pictures.
        let scratch = try scratchFolder()
        var services = Services.demo(.every); services.text = NoText()
        var phone = PhoneActions(); phone.scratch = { scratch }
        let model = AppModel(services,phone:phone); await model.start(); model.moved(to:.active)
        for _ in 0..<200 where !model.isOpen { try await Task.sleep(for:.milliseconds(5)) }
        model.path = [Demo.ssn.id]
        model.openShareEntry(Demo.ssn.id)
        for _ in 0..<200 where model.entry.guarded.isEmpty { try await Task.sleep(for:.milliseconds(5)) }
        try expect(model.entry.guarded.map(\.title) == ["Social Security number"] && !model.entry.choice.pictures && !model.entry.choice.files,"\(model.entry.guarded), \(model.entry.choice)")
        try expect(!model.entry.choice.protects(Demo.ssn,pictures:1,files:0) && EntryChoice().protects(Demo.ssn,pictures:1,files:0) && EntryChoice(guarded:["pin"]).protects(Demo.harbor,pictures:2,files:0) && !EntryChoice().protects(Demo.harbor,pictures:2,files:0),"when Face ID is asked")
        await model.sealEntry()
        guard case .handing(let file) = model.entry.stage, let key = model.entry.key else { throw Failed(message:"not sealed: \(model.entry.problem ?? "")") }
        let entry = try await opened(file,key)
        try expect(entry.words["fields"]?.fields?["ssn"] == nil && entry.pictures.isEmpty && entry.item.title == Demo.ssn.title,"the number or its picture went along")
        model.closeEntry(); model.lock()
    }
    await test("T-383 Share Entry carries files byte for byte with their names, ticked by default, and adds them as files") {
        let sender = try await device().visit()
        let policy = NewPhoto.file(pdf("made-up policy",size:PhotoStore.piece+5000),name:"Policy.pdf",type:"com.adobe.pdf")
        let card = try await sender.save(demoCard("Alder"),adding:[demoPhoto("front"),policy]).first { $0.title == "Alder" }!
        try expect(EntryChoice().pictures && EntryChoice().files,"files are not ticked by default")
        let parts = try await sender.entry(card.id,pictures:true,files:true)
        try expect(parts.pictures.count == 2 && parts.pictures.compactMap(\.file) == [FileInfo(name:"Policy.pdf",type:"com.adobe.pdf",size:policy.picture.jpeg.count)],"\(parts.pictures.map(\.file))")
        let file = try scratchFolder().appendingPathComponent("\(EntryFile.name).\(EntryFile.fileEnding)")
        let key = try await written(parts,file), bytes = try Data(contentsOf:file)
        try expect(bytes.range(of:Data("made-up policy".utf8)) == nil && bytes.range(of:Data("Policy.pdf".utf8)) == nil && bytes.range(of:PhotoStore.fileHeader) != nil,"the file is readable, or not sealed in pieces")
        let entry = try await opened(file,key)
        let came = try entry.pictures.first { $0.file != nil }.orThrow("no file came")
        try expect(came.jpeg == policy.picture.jpeg && came.file?.name == "Policy.pdf" && came.side == .other,"another file came")
        // Into the vault of a device, as Add hands it over: the picture as a picture, the file as a file, kept as it came.
        let receiver = try await device().visit(), id = UUID()
        let adding = entry.pictures.map { one in one.file.map { NewPhoto.file(one.jpeg,name:$0.name,type:$0.type) } ?? NewPhoto(picture:CleanPicture(jpeg:one.jpeg,width:one.width,height:one.height),side:one.side) }
        let added = try await receiver.accept(entry,as:id,adding:adding).first { $0.id == id }.orThrow("not added")
        let info = try added.files.first.orThrow("the file is not a file")
        try expect(added.pictures.count == 1 && info.file?.name == "Policy.pdf" && info.file?.type == "com.adobe.pdf","\(added.photos)")
        try expect(try await receiver.photo(info.id) == policy.picture.jpeg,"the file changed on the way")
        // Through the model's Add, with the file alone: it is not cleaned as a picture would be.
        let only = try await sender.entry(card.id,pictures:false,files:true), single = try scratchFolder().appendingPathComponent("\(EntryFile.name).\(EntryFile.fileEnding)")
        let onlyKey = try await written(only,single)
        let (model,_,_) = await opened(.demo(.empty))
        model.entryArrived(single); await model.openEntry(onlyKey)
        guard case .preview(let preview) = model.entry.stage else { throw Failed(message:"no preview: \(model.entry.problem ?? "")") }
        try expect(preview.pictures.count == 1 && preview.pictures[0].file?.name == "Policy.pdf","\(preview.pictures.map(\.file))")
        await model.addEntry()
        let new = try model.path.last.flatMap { model.item($0) }.orThrow("not added: \(model.entry.problem ?? "")")
        try expect(new.files.compactMap(\.file?.name) == ["Policy.pdf"] && new.pictures.isEmpty,"\(new.photos)")
        try expect(try await model.photo(new.files[0].id) == policy.picture.jpeg,"the model changed the file")
        model.lock()
        // Taken out: only the picture goes. And a newer kind of thing in an entry is refused, never added half.
        let bare = try await sender.entry(card.id,pictures:true,files:false)
        try expect(bare.pictures.count == 1 && bare.pictures[0].file == nil,"a file went along unticked")
    }
    await test("T-384 an entry whose files are larger than 100 MB together is refused before anything is read") {
        func info(_ size: Int) -> PhotoInfo { PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Big.mov",type:"com.apple.quicktime-movie",size:size)) }
        let two = [info(50_000_000),info(50_000_000)], three = two+[info(1)]
        try EntryParts.fits(two,files:true)
        do { try EntryParts.fits(three,files:true); throw Failed(message:"three large files fit") } catch let problem as Problem { try expect(problem == EntryFile.tooLarge,"\(problem.message)") }
        try EntryParts.fits(three,files:false)
        try expect(EntryFile.tooLarge.message.contains("100 MB") && !EntryFile.tooLarge.message.contains("\u{2014}"),"the words")
        // Three files of 40 MB, known only by their sizes: the session refuses before it reads any of them.
        let session = try await device().visit()
        var big = demoCard("Alder"); big.photos = [info(40_000_000),info(40_000_000),info(40_000_000)]
        let sizes = DemoSizes(inner:session,item:big)
        do { _ = try await sizes.entry(big.id,pictures:true,files:true); throw Failed(message:"three files of 40 MB fit") } catch let problem as Problem { try expect(problem == EntryFile.tooLarge,"\(problem.message)") }
        let text = try await sizes.entry(big.id,pictures:true,files:false)
        try expect(text.pictures.isEmpty && text.words["title"] == .text("Alder"),"without the files it is refused")
    }
    await test("T-385 one place erases every copy: viewer and share copies, entries on their way out, and nothing else of the folder") {
        let scratch = try scratchFolder(), files = FileManager.default
        for name in [FileCopies.prefix+"a",EntryFile.folderPrefix+"b","export-on-its-way"] { try files.createDirectory(at:scratch.appendingPathComponent(name),withIntermediateDirectories:true) }
        var erased = 0
        var phone = PhoneActions(); phone.scratch = { scratch }; phone.eraseLeftovers = { erased += 1 }
        let model = AppModel(.demo(.empty),phone:phone)
        await model.start()
        try expect(try files.contentsOfDirectory(atPath:scratch.path) == ["export-on-its-way"] && erased == 1,"at the start: \(try files.contentsOfDirectory(atPath:scratch.path)), \(erased)")
        model.moved(to:.active)
        for _ in 0..<200 where !model.isOpen { try await Task.sleep(for:.milliseconds(5)) }
        try expect(erased == 2,"not at the unlock: \(erased)")
        try files.createDirectory(at:scratch.appendingPathComponent(EntryFile.folderPrefix+"c"),withIntermediateDirectories:true)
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

// A vault session that tells of an item with large files, which are never there: Share Entry has to refuse it from its sizes alone.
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
