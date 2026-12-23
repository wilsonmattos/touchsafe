import Foundation

// The screens of sharing with a person, through AppModel (Core/PeopleModel.swift): People, a card that came, Send Your Card
// Back, Share on an item, the file on its way out, and a share that came in. Software keys stand in for the Secure Enclave.

private let message = "com.apple.UIKit.activity.Message", files = "com.apple.DocumentManagerUICore.SaveToFiles"     // what iOS calls two ways of its share sheet
private let other = shareMade+60         // a clock a minute after the made-up cards, as DemoDevice's is

@MainActor private func until(_ what: @autoclosure () -> String,seconds: Double = 20,_ ok: @MainActor () -> Bool) async throws {
    let end = ContinuousClock.now+(.seconds(seconds))
    while !ok() {
        guard ContinuousClock.now < end else { throw Failed(message:"never: \(what())") }
        try await Task.sleep(for:.milliseconds(10))
    }
}
// An open vault with this device's sharing keys, and the owner's name when one is given.
@MainActor private var alive: [DemoDevice] = []      // the vault service holds its device unowned
@MainActor private func sharingOpen(share: ShareDevice? = shareChip("people-owner"),named: String? = "Demo Owner") async throws -> (AppModel,DemoDevice,URL) {
    let device = try DemoDevice(), scratch = try scratchFolder()
    alive.append(device)
    var phone = PhoneActions(); phone.scratch = { scratch }
    let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner(),share:share),phone:phone)
    await model.start(); model.moved(to:.active)
    let end = ContinuousClock.now+(.seconds(10))
    while !model.isOpen, ContinuousClock.now < end { if !device.folder.has(device.folder.vault) { await model.takeStep() }; try? await Task.sleep(for:.milliseconds(5)) }
    try expect(model.isOpen,"the vault did not open")
    model.desk.page = nil           // the offer of an Access PIN to a new vault
    if let named { try await model.session!.setName(named) }
    return (model,device,scratch)
}
// Another person, with their own keys and name, and their card as their screen shows it.
private func someone(_ name: String,_ seed: String) throws -> (chip: ShareDevice,card: PersonCard,book: SharingBook) {
    let chip = shareChip(seed)
    let (card,book) = try PersonShare.myCard(shareOwner(name,chip),me:chip,now:shareMade)
    return (chip,card,book)
}
// A file somewhere the person keeps their files, not one of the app's own folders.
private func lying(_ data: Data,_ name: String) throws -> URL {
    let url = try scratchFolder().appendingPathComponent(name)
    try data.write(to:url)
    return url
}
private func ssnCard() -> Item { Item(kind:.socialSecurity,title:"Social",fields:[.name:"Demo Person",.ssn:"912-34-5678",.notes:"made-up notes"]) }
private func pinCard() -> Item { var card = demoCard("Alder"); card.fields[.pin] = "4821"; return card }
private extension AppModel {
    // They Match on the 6-word page: true when the person is then in People.
    func cardWordsMatchAdds(_ name: String) async -> Bool { await cardWordsMatch(true,name:name); return await session?.people().list.map(\.name) == [name] }
}
// The owner's own keys, as another person's book adds them from the owner's card.
@MainActor private func ownerCard(_ model: AppModel) async throws -> PersonCard {
    try await model.session!.myCard(model.services.share!)
}

enum PeopleTests { @MainActor static func run() async {
    await test("T-620 People: not offered without this device's keys; the owner's name comes first; Show My Code shows the card and its 6 words; a scanned code adds the person at once and opens their page ready to rename; rename and remove") {
        let (none,_,_) = try await sharingOpen(share:nil)
        try expect(!none.canShare,"sharing is offered without keys")
        none.openPeople()
        try expect(none.people.page == nil,"People opened without keys")

        let (model,_,_) = try await sharingOpen(named:nil)
        model.settings = true
        model.openPeople()
        try expect(model.people.page == .people,"People did not open")
        try await until("People are read") { model.people.book.me == nil && !model.people.working }
        model.go(.showCode)
        try expect(model.people.step == .name && model.people.then == .showCode,"the code came before a name: \(model.people.step)")
        try await expect(model.saveMyName("Demo Owner"),"the name was not kept")
        try expect(model.people.step == .showCode,"after the name it is not the code: \(model.people.step)")
        try await until("the card") { model.people.card != nil && !model.people.cardWords.isEmpty }
        try expect(model.people.cardWords == (try model.people.card!.words) && model.people.cardWords.count == 6,"the words are not the card's")
        try expect(QRCodec.payloads(in:QRCodec.image(model.people.card!.text)!).first == model.people.card!.text,"the code does not read back as the card")

        let jamie = try someone("Jamie Rivera","people-jamie")
        model.go(.add); model.go(.scan)
        await model.scanned(jamie.card.text)
        guard case .person(let id) = model.people.step else { throw Failed(message:"no person's page: \(model.people.step) \(model.people.problem ?? "")") }
        try expect(model.people.renameFirst && model.people.book.people[id]?.name == "Jamie Rivera","not ready to rename")
        try await expect(model.renamePerson(id,"Jamie R."),"not renamed")
        try expect(model.people.book.list.map(\.name) == ["Jamie R."],"People are \(model.people.book.list.map(\.name))")
        // A card of this owner is not a person.
        model.go(.scan)
        await model.scanned(try await ownerCard(model).text)
        try expect(model.people.problem == PeopleWords.ownCard,"the owner's own code was taken: \(model.people.problem ?? "")")
        model.askRemovePerson(model.people.book.people[id]!)
        await model.removePerson(model.people.book.people[id]!)
        try expect(model.people.book.list.isEmpty && model.people.step == .list,"not removed")
        model.settings = false
        try expect(model.people.page == nil,"People stay after Settings closed")
    }

    await test("T-621 a card that came as a file is read where it lies and left there; its 6 words are those on the sender's screen; They Match adds the person, They Differ adds nobody; the owner's own card is refused; a copy in the app's own temporary folder is erased once read") {
        let (model,_,scratch) = try await sharingOpen()
        let riley = try someone("Riley Chen","people-riley"), file = try lying(riley.card.file,ShareRules.cardFileName("Riley Chen"))
        model.receive(file)
        try await until("the 6 words: \(model.notice?.text ?? "") \(model.people.page.map { "\($0)" } ?? "no page")") { model.people.page == .card && !model.people.checkWords.isEmpty }
        try expect(model.people.checkWords == (try riley.card.words),"the words differ from the sender's Send My Card")
        try expect(FileManager.default.fileExists(atPath:file.path),"a file in the person's own folder was erased")
        try expect(model.people.canReply && !model.people.isReply,"Send Your Card Back is not offered")
        await model.cardWordsMatch(true,name:"Riley")
        let book1 = await model.session!.people()
        try expect(model.people.page == nil && book1.list.map(\.name) == ["Riley"],"not added")

        let sam = try someone("Sam Okafor","people-sam")
        model.take(sam.card.file)
        try await until("the 6 words: \(model.notice?.text ?? "") \(model.people.page.map { "\($0)" } ?? "no page")") { model.people.page == .card && !model.people.checkWords.isEmpty }
        await model.cardWordsMatch(false)
        let book2 = await model.session!.people()
        try expect(model.people.page == nil && model.notice?.title == "Not added" && book2.list.count == 1,"a differing card was added")
        model.notice = nil
        model.take(try await ownerCard(model).file)
        try await until("the answer") { model.notice != nil }
        try expect(model.notice?.text == PeopleWords.ownCard && model.people.page == nil,"the owner's own card opened: \(model.notice?.text ?? "")")
        // A copy in the app's own temporary folder is the system's, and goes once it was read.
        let copy = scratch.appendingPathComponent(ShareRules.cardFileName("Riley Chen"))
        try riley.card.file.write(to:copy)
        model.receive(copy)
        try await until("the copy erased") { !FileManager.default.fileExists(atPath:copy.path) }
        // On the Mac the scratch folder is TouchSafe's own folder inside the temporary folder that every app of the person
        // shares: a file of another app beside it is never ours.
        let shared = FileManager.default.temporaryDirectory, mac = shared.appendingPathComponent("com.rapidcrush.touchsafe",isDirectory:true)
        try expect(!AppModel.ours(shared.appendingPathComponent(ShareRules.shareFileName),temporary:mac) && AppModel.ours(mac.appendingPathComponent(ShareRules.shareFileName),temporary:mac),"a file of another app counts as ours")
    }

    await test("T-622 Send Your Card Back goes out as a file, and both screens then show the same 6 words, made from both cards; one call adds both ways") {
        let (model,_,scratch) = try await sharingOpen()
        let riley = try someone("Riley Chen","people-riley-2")
        model.take(riley.card.file)
        try await until("the 6 words: \(model.notice?.text ?? "") \(model.people.page.map { "\($0)" } ?? "no page")") { model.people.page == .card && !model.people.checkWords.isEmpty }
        let alone = model.people.checkWords
        await model.sendCardBack()
        guard let reply = model.people.replyCard, let file = model.people.cardFile else { throw Failed(message:"no reply: \(model.people.problem ?? "")") }
        try expect(file.path.hasPrefix(scratch.path) && file.deletingLastPathComponent().lastPathComponent.hasPrefix(ShareRules.folderPrefix) && file.pathExtension == ShareRules.cardExtension,"the reply is not in its own folder: \(file.path)")
        try expect(try PersonCard(file:Data(contentsOf:file)) == reply,"the file is not the reply")
        let here = model.people.checkWords, there = try riley.book.words(for:reply)
        try expect(here == there && here != alone && here.count == 6,"the screens differ: \(here) and \(there)")
        try expect(PeopleWords.sentBackNote("Riley Chen").contains("same 6 words"),"the page does not say so")
        // Riley confirms the words on her side, and the owner on this one.
        _ = try PersonShare.add(reply,proven:true,in:riley.book,device:UUID(),now:other)
        model.cardReported(file,.sent)
        try expect(!FileManager.default.fileExists(atPath:file.path),"the card file stays after it was sent")
        await model.cardWordsMatch(true,name:"Riley")
        try expect((await model.session!.people()).list.map(\.name) == ["Riley"],"not added")
    }

    await test("T-623 a share from someone not in People adds only the item: no 6 words, no person, and no screen offers to add its sender") {
        let (model,_,_) = try await sharingOpen()
        let me = try await ownerCard(model), stranger = try someone("Riley Chen","people-stranger")
        let data = try ShareFile.seal(ShareItem(words:Record.words(demoCard("Maple"))),to:me.devices,from:"Riley Chen",card:stranger.card,made:shareMade,me:stranger.chip)
        model.take(data)
        try await until("the share: \(model.notice?.text ?? "")") { model.people.page == .received }
        try expect(model.people.received?.known == false && model.people.checking == nil && model.people.checkWords.isEmpty,"a share showed words or a person")
        try expect(model.people.received?.sender.hasPrefix("Unknown sender, says it is Riley Chen (key ") == true,"the sender is \(model.people.received?.sender ?? "")")
        await model.addReceived()
        let book3 = await model.session!.people()
        try expect(model.items.map(\.title) == ["Maple"] && book3.list.isEmpty,"the sender was added to People")
        for file in ["App/SharePages.swift","App/PeopleView.swift","Core/PeopleModel.swift","Mac/PeopleWays.swift"] {
            let code = try String(contentsOfFile:file,encoding:.utf8)
            try expect(!code.contains("offersAdd") && !code.contains("offersPerson") && !code.contains("addSender") && !code.contains("to People\")"),"\(file) offers to add a sender")
        }
    }

    await test("T-624 Share on an item: a Social Security card's pictures and files start left out; a PIN, a Social Security number and the notes go only when ticked; the file is sealed for that person only") {
        let (model,_,scratch) = try await sharingOpen()
        let jamie = try someone("Jamie Rivera","people-jamie-2")
        _ = try await model.session!.addPerson(jamie.card,proven:true)
        for card in [pinCard(),ssnCard()] { _ = try await model.session!.save(card,adding:card.kind == .socialSecurity ? [demoPhoto("ssn")] : []) }
        _ = model.show(await model.session!.items(),readIn:model.here!)
        let social = model.items.first { $0.kind == .socialSecurity }!, alder = model.items.first { $0.title == "Alder" }!
        model.startShare(social.id)
        try await until("the choice") { !model.people.guarded.isEmpty && !model.people.book.list.isEmpty }
        try expect(!model.people.choice.pictures && !model.people.choice.files && model.people.pictureCount == 1,"the Social Security card's picture starts ticked")
        model.closeShare()
        model.startShare(alder.id)
        try await until("the choice") { !model.people.guarded.isEmpty && !model.people.book.list.isEmpty }
        try expect(model.people.guarded.map(\.name) == ["pin"] && model.people.hasNotes && !model.people.choice.notes && model.people.choice.guarded.isEmpty,"what can be ticked: \(model.people.guarded)")
        await model.share(with:model.people.book.list[0])
        guard let file = model.people.outgoing else { throw Failed(message:"no file: \(model.people.problem ?? "")") }
        try expect(file.lastPathComponent == ShareRules.shareFileName && file.path.hasPrefix(scratch.path) && file.deletingLastPathComponent().lastPathComponent.hasPrefix(ShareRules.folderPrefix),"the file is \(file.path)")
        let got = try ShareFile.open(Data(contentsOf:file),me:jamie.chip,book:jamie.book,now:other)
        try expect(got.item.title == "Alder" && got.item[.number] == "4000 0000 0000 0002" && got.item[.pin].isEmpty && got.item[.notes].isEmpty,"the PIN or the notes went unticked: \(got.item.fields)")
        try await refuses("another person opened it") { _ = try ShareFile.open(Data(contentsOf:file),me:shareChip("people-nobody"),book:SharingBook(),now:other) }
    }

    // Face ID's sheet sends the app to inactive and back while it is up, on a real device in either order.
    for (number,what,ssn,late) in [(625,"a PIN, the app back in front before the answer",false,false),(626,"a Social Security number, the answer before the app is back in front",true,true)] {
        await test("T-\(number) Share with \(what): Face ID or Touch ID is asked first, and the share still reaches the share sheet with it") {
            let (model,device,_) = try await sharingOpen()
            let jamie = try someone("Jamie Rivera","people-jamie-\(number)")
            _ = try await model.session!.addPerson(jamie.card,proven:true)
            let card = ssn ? ssnCard() : pinCard()
            _ = try await model.session!.save(card,adding:[]); _ = model.show(await model.session!.items(),readIn:model.here!)
            model.startShare(model.items[0].id)
            try await until("the choice") { !model.people.guarded.isEmpty && !model.people.book.list.isEmpty }
            model.people.choice.guarded = [ssn ? "ssn" : "pin"]
            let before = device.asked
            device.during = { [unowned model] in
                await MainActor.run { model.moved(to:.inactive) }
                try? await Task.sleep(for:.milliseconds(150))
                if !late { await MainActor.run { model.moved(to:.active) } }
                else { Task { try? await Task.sleep(for:.milliseconds(300)); await MainActor.run { model.moved(to:.active) } } }
            }
            await model.share(with:model.people.book.list[0])
            try expect(device.asked > before && device.reasons.last == (ssn ? Ask.shareSSN : Ask.sharePIN).text,"Face ID or Touch ID was not asked: \(device.reasons)")
            guard let file = model.people.outgoing else { throw Failed(message:"the share did not reach the share sheet: \(model.people.problem ?? "no words")") }
            let got = try ShareFile.open(Data(contentsOf:file),me:jamie.chip,book:jamie.book,now:other)
            try expect(!got.item[ssn ? .ssn : .pin].isEmpty && !model.showsCover,"the ticked number did not go")
            // A no sends nothing.
            model.closeShare(); model.startShare(model.items[0].id)
            try await until("the choice") { !model.people.guarded.isEmpty && !model.people.book.list.isEmpty }
            model.people.choice.guarded = [ssn ? "ssn" : "pin"]
            device.during = nil; device.refusal = LockProblem.canceled
            await model.share(with:model.people.book.list[0])
            try expect(model.people.outgoing == nil && model.people.page == .share(model.items[0].id),"a no sent it")
        }
    }

    await test("T-627 the file on its way out is erased when it was sent, when the panel closed without sending, after 5 minutes and at the lock; an activity that came back keeps it; a report after the lock changes nothing") {
        let (model,_,_) = try await sharingOpen()
        let jamie = try someone("Jamie Rivera","people-jamie-3")
        _ = try await model.session!.addPerson(jamie.card,proven:true)
        _ = try await model.session!.save(demoCard("Alder"),adding:[]); _ = model.show(await model.session!.items(),readIn:model.here!)
        let id = model.items[0].id
        @MainActor func ready() async throws -> URL {
            if model.people.sending == nil { model.startShare(id) }
            try await until("People") { !model.people.book.list.isEmpty }
            await model.share(with:model.people.book.list[0])
            guard let file = model.people.outgoing else { throw Failed(message:"not sealed: \(model.people.problem ?? "")") }
            return file
        }
        // Sent: the file goes at once, and the page once the panel has gone.
        var file = try await ready(), gone: (@MainActor () -> Void)?
        model.shareReported(file,SendEnd(activity:message,completed:true)!) { gone = $0 }
        try expect(!FileManager.default.fileExists(atPath:file.path) && model.people.page == .share(id),"not erased, or the page went under the panel")
        gone?()
        try expect(model.people.page == nil && model.banner?.text == "Shared with Jamie Rivera","the page stays after the send")
        // An activity that came back, then the panel closed without sending: back at the choice, the file gone.
        file = try await ready()
        try expect(SendEnd(activity:message,completed:false) == nil,"an activity that came back is an end")
        try expect(FileManager.default.fileExists(atPath:file.path) && model.people.outgoing == file,"an activity that came back ended it")
        model.shareReported(file,SendEnd(activity:nil,completed:false)!) { _ in }
        try expect(!FileManager.default.fileExists(atPath:file.path) && model.people.outgoing == nil && model.people.page == .share(id),"closing the panel did not end it")
        // The 5 minutes, here a moment.
        model.people.life = .milliseconds(300)
        file = try await ready()
        try await until("the end of its time",seconds:5) { model.people.page == nil }
        try expect(!FileManager.default.fileExists(atPath:file.path),"the file outlived its time")
        model.people.life = AppModel.shareLife
        // The lock, and a report after it.
        model.startShare(id)
        file = try await ready()
        model.lock()
        try expect(!FileManager.default.fileExists(atPath:file.path) && model.people.page == nil && model.people.outgoing == nil,"the lock left the file")
        model.shareReported(file,.sent) { $0() }
        try expect(model.people.page == nil && model.banner == nil,"a report after the lock did something")
        try expect(AppModel.panelLeave(up:true,leaving:false) == .slideDown && AppModel.panelLeave(up:true,leaving:true) == .waitForIt && AppModel.panelLeave(up:false,leaving:false) == .already,"the panel leaves the wrong way")
    }

    await test("T-628 a share opens to its sender, kind, title and number of pictures, without values; Add makes a new item with its picture sealed again, once; an expired one says it has expired; a newer card of a trusted sender updates them silently") {
        let (model,device,_) = try await sharingOpen()
        let me = try await ownerCard(model), jamie = try someone("Jamie Rivera","people-jamie-4")
        _ = try await model.session!.addPerson(jamie.card,proven:true,name:"Jamie")
        var item = demoCard("Harbor"); item.fields[.notes] = nil
        let picture = try DemoPictures.card(Demo.full[0],.front)
        let parts = ShareItem(words:Record.words(item),pictures:[SharedPicture(data:picture,side:.front,width:1586,height:1000)])
        let newer = try PersonCard.make(name:"Jamie Rivera",devices:jamie.card.devices+[try shareKeys(shareChip("people-jamie-4-ipad"))],signer:try shareKeys(jamie.chip),made:shareMade+30) { try jamie.chip.sign($0) }
        let data = try ShareFile.seal(parts,to:me.devices,from:"Jamie Rivera",card:newer,made:shareMade,me:jamie.chip)
        model.take(data)
        try await until("the share: \(model.notice?.text ?? "")") { model.people.page == .received }
        let got = model.people.received!
        try expect(got.sender == "Jamie" && got.known && got.pictureCount == 1 && got.fileCount == 0 && got.item.kind == .card && got.item.shownTitle == "Harbor","the preview is \(got.sender) \(got.pictureCount)")
        let book4 = await model.session!.people()
        try expect(book4.list.first?.devices.count == 2 && book4.list.first?.name == "Jamie","the trusted sender was not updated, or lost the owner's label")
        await model.addReceived()
        let added = model.items.first { $0.title == "Harbor" }
        try expect(added != nil && added!.id != got.id && added!.photos.count == 1 && model.path == [added!.id] && model.people.page == nil,"not added as a new item")
        try expect(try device.photoFiles().contains { $0.hasPrefix(added!.photos[0].id.uuidString) },"the picture was not sealed again under a new ID")
        model.take(data)
        try await until("the answer") { model.notice != nil }
        try expect(model.notice?.title == "Already added","the same share opened twice: \(model.notice?.title ?? "")")
        model.notice = nil
        model.take(try ShareFile.seal(parts,to:me.devices,from:"Jamie Rivera",card:jamie.card,made:shareMade-ShareRules.life-1000,me:jamie.chip))
        try await until("the answer") { model.notice != nil }
        try expect(model.notice?.title == "This share has expired" && !(model.notice?.text ?? "").contains("ended"),"an expired share says \(model.notice?.title ?? "")")
    }

    await test("T-629 files that came wait one at a time, at most 4, and behind a form with work; a file larger than 100 MB is refused by its size before it is read; old Share Entry files open nowhere") {
        let (model,_,_) = try await sharingOpen()
        let me = try await ownerCard(model), jamie = try someone("Jamie Rivera","people-jamie-5")
        func share(_ title: String) throws -> Data { try ShareFile.seal(ShareItem(words:Record.words(demoCard(title))),to:me.devices,from:"Jamie",card:jamie.card,made:shareMade,me:jamie.chip) }
        model.take(try share("One")); model.take(try share("Two"))
        try await until("the first") { model.people.received?.item.title == "One" }
        try expect(model.people.inbox.count == 1,"the second did not wait: \(model.people.inbox.count)")
        model.closeReceived()
        try await until("the second") { model.people.received?.item.title == "Two" }
        model.closeReceived()
        for n in 0..<5 { model.people.inbox.append(try share("W\(n)")) }
        model.people.inbox.removeLast()
        model.add(.card); model.form?.item.title = "typed"
        model.take(try share("Five"))
        try expect(model.notice?.title == "Too many files at once" && model.people.inbox.count == 4,"a fifth waits")
        model.notice = nil
        await model.takeIncoming()
        try expect(model.notice?.title == PeopleWords.waitFirst && model.people.page == nil && model.form != nil && model.people.inbox.count == 4,"a file went over a form with work")
        model.notice = nil; model.form = nil
        await model.takeIncoming()
        try await until("the waiting file") { model.people.received?.item.title == "W0" }
        model.closeReceived(); model.people.inbox = []

        let large = try scratchFolder().appendingPathComponent("Large.touchsafe-share"), big = FileManager.default.createFile(atPath:large.path,contents:ShareFile.magic)
        let handle = try FileHandle(forWritingTo:large); try handle.truncate(atOffset:UInt64(ShareRules.shareLimit+1)); try handle.close()
        try expect(big,"no large file")
        model.receive(large)
        try await until("the answer") { model.notice != nil }
        try expect(model.notice?.title == "This file could not be opened" && model.people.page == nil,"a large file opened")
        model.notice = nil
        model.take(Data("TouchSafe/entry/1\n".utf8)+Data(count:64))
        try expect(model.notice?.title == "This file could not be opened" && model.people.inbox.isEmpty,"an old Share Entry file was taken")
    }

    await test("T-630 the words of sharing: no dashes, \"has expired\" and never \"ended\", \"item\" and never \"account\"; the apps open their own share and card files in place and no Share Entry file") {
        let refusals: [ShareRefusal] = [.notShare,.changed,.otherDevice("A"),.ended(shareMade,"A"),.early("A"),.taken,.unreadable("A"),.tooLarge]
        let all = PeopleWords.all+refusals.flatMap { let w = $0.words(now:shareMade); return [w.title,w.text] }
        for words in all {
            try expect(!words.contains("\u{2014}") && !words.contains("\u{2013}") && !words.contains(" - "),"a dash: \(words)")
            try expect(!words.lowercased().contains("account") && !words.contains("ended"),"wrong words: \(words)")
        }
        for screen in ["App/PeopleView.swift","App/SharePages.swift","App/PeopleCamera.swift","Mac/PeopleWays.swift"] {
            let code = try String(contentsOfFile:screen,encoding:.utf8)
            try expect(!code.contains("\u{2014}") && !code.contains(".red") && !code.contains("Color.red"),"\(screen) has a dash or red")
        }
        for plist in ["iOS/Config/Info.plist","Mac/Info.plist"] {
            let text = try String(contentsOfFile:plist,encoding:.utf8)
            try expect(text.contains("<string>com.rapidcrush.touchsafe.share</string>") && text.contains("<string>com.rapidcrush.touchsafe.card</string>") && text.contains("<string>touchsafe-share</string>")
                       && text.contains("<string>touchsafe-card</string>") && text.components(separatedBy:"<string>Owner</string>").count == 3 && !text.contains("touchsafe.entry") && !text.contains("touchsafe-entry"),"\(plist) has the wrong file types")
        }
        try expect((try String(contentsOfFile:"iOS/Config/Info.plist",encoding:.utf8)).contains("<key>LSSupportsOpeningDocumentsInPlace</key><true/>"),"the iPhone does not open files in place")
    }

    await test("T-677 the share sheet of the iPhone and iPad hides only what is no way to share a picture or a file, and may only add to the photo library; a sealed file keeps its own list") {
        func hidden(_ file: String) throws -> [String] {
            try String(contentsOfFile:file,encoding:.utf8).components(separatedBy:"\n").filter { $0.contains("excludedActivityTypes = ") }.map { $0.components(separatedBy:" = ")[1] }
        }
        let sheet = try hidden("App/ShareSheet.swift"), sealed = try hidden("App/FileSheet.swift")
        try expect(sheet == ["[.copyToPasteboard,.addToReadingList,.assignToContact]","[.addToReadingList,.assignToContact]"],"a file and a picture: \(sheet)")
        try expect(sealed == ["[.copyToPasteboard,.saveToCameraRoll,.assignToContact,.print,.addToReadingList]"],"a sealed file: \(sealed)")
        let info = try PropertyListSerialization.propertyList(from:Data(contentsOf:URL(fileURLWithPath:"iOS/Config/Info.plist")),format:nil) as? [String:Any] ?? [:]
        try expect(info["NSPhotoLibraryAddUsageDescription"] as? String == "Saves a picture to your photo library when you choose Save Image." && info["NSPhotoLibraryUsageDescription"] == nil,"iOS would end the app, or it may read the library")
    }
    await test("T-636 the item action and the page it opens are named Share via TouchSafe, with the two-people symbol, on the iPhone, the iPad and the Mac") {
        let pages = try String(contentsOfFile:"App/SharePages.swift",encoding:.utf8)
        try expect(pages.contains("static let title = \"Share via TouchSafe…\"") && pages.contains("static let title = \"Share via TouchSafe\"")
                   && pages.contains("BigButton(Self.title,symbol:\"person.line.dotted.person\""),"the item page lacks the new button")
        try expect(pages.contains("SharePage(desk.outgoing == nil ? \"Share via TouchSafe\"") && !pages.contains("\"Share \\(title)\"") && !pages.contains("Share with a Person"),"the share page's heading repeats the old name")
    }
    await test("T-643 the sender's copy is kept 5 minutes at the most, though the share opens for 24 hours, and the words say which is which") {
        try expect(ShareRules.copyKept == 300 && AppModel.shareLife == .seconds(300) && PeopleDesk().life == .seconds(300),"the copy is kept \(AppModel.shareLife)")
        let (model,_,_) = try await sharingOpen()
        let jamie = try someone("Jamie Rivera","people-jamie-643")
        _ = try await model.session!.addPerson(jamie.card,proven:true)
        _ = try await model.session!.save(demoCard("Alder"),adding:[]); _ = model.show(await model.session!.items(),readIn:model.here!)
        let start = Date(timeIntervalSince1970:Double(shareMade)); model.now = { start }
        model.startShare(model.items[0].id)
        try await until("People") { !model.people.book.list.isEmpty }
        await model.share(with:model.people.book.list[0])
        try expect(model.people.ends == start.addingTimeInterval(300),"the page counts down to \(String(describing:model.people.ends))")
        let head = try ShareFile.head(Data(contentsOf:model.people.outgoing!)).head
        try expect(head.until-head.made == 86_400,"the share opens for \(head.until-head.made) s")
        for text in [PeopleWords.note,PeopleWords.pickNote,PeopleWords.shareNote("Dan"),PeopleWords.saveShareNote("Dan")] { try expect(text.contains("24 hours"),"the words are \(text)") }
        for text in PeopleWords.all where text.contains("5 minutes") { try expect(text.contains("The copy here is erased once it is sent, or after 5 minutes."),"5 minutes of what: \(text)") }
        try expect((try String(contentsOfFile:"App/SharePages.swift",encoding:.utf8)).contains("\"The copy here is erased in "),"the clock does not say what it counts")
    }

    await test("T-644 a card file is erased after 5 minutes at the latest, for Send My Card, Send Your Card Back and one kept until its send ends; each file has its own time, and Send Again makes a new one") {
        let (model,_,scratch) = try await sharingOpen()
        func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath:url.path) }
        func folders() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath:scratch.path)) ?? []).filter { $0.hasPrefix(ShareRules.folderPrefix) } }
        var erased: [URL] = []
        model.fileErased = { erased.append($0) }
        @MainActor func card() async throws -> URL {
            model.go(.sendCard)
            try await until("the card") { model.people.cardFile != nil && !model.people.working }
            return model.people.cardFile!
        }
        model.settings = true; model.openPeople(); try await until("People") { model.people.book.me != nil }
        // Send My Card: after its time the file goes and the page stays, with its words, and Send Again is there.
        model.people.life = .milliseconds(400)
        let first = try await card()
        try await until("the end of its time",seconds:5) { model.people.cardFile == nil }
        try expect(!there(first) && folders().isEmpty && erased == [first],"the card file outlived its time, or its folder did")
        try expect(model.people.page == .people && model.people.step == .sendCard && model.people.card != nil && model.people.cardWords.count == 6 && model.people.problem == nil,"the page went with the file")
        // Send Again: a new file. The time of an earlier one, still running, never ends a newer one.
        model.people.life = .milliseconds(600)
        let second = try await card()
        model.people.life = .seconds(60)
        let third = try await card()
        try expect(second != third && !there(second) && there(third),"Send Again made no new file")
        try await Task.sleep(for:.milliseconds(900))
        try expect(model.people.cardFile == third && there(third),"an earlier file's time erased a newer one")
        // A card kept for Mail after a click-away: at the end of its time too, though its sending never ends.
        model.people.life = .milliseconds(400)
        let kept = try await card()
        model.clickedAway()
        try expect(model.people.page == nil && model.keptUntilSent == [kept] && there(kept),"the card being sent was erased by a click-away")
        try await until("the end of the kept one",seconds:5) { model.keptUntilSent.isEmpty }
        try expect(!there(kept) && folders().isEmpty && !model.sendingOver(kept),"a kept card outlived its time")
        model.settings = false

        // Send Your Card Back, and once more.
        let riley = try someone("Riley Chen","people-riley-644")
        model.take(riley.card.file)
        try await until("the 6 words") { model.people.page == .card && !model.people.checkWords.isEmpty }
        await model.sendCardBack()
        guard let back = model.people.cardFile, let reply = model.people.replyCard else { throw Failed(message:"no reply: \(model.people.problem ?? "")") }
        let words = model.people.checkWords
        try await until("the end of the reply's time",seconds:5) { model.people.cardFile == nil }
        try expect(!there(back) && model.people.page == .card && model.people.replyCard == reply && model.people.checkWords == words,"the page went with the reply's file")
        model.sendReplyAgain()
        guard let again = model.people.cardFile else { throw Failed(message:"Send Again made no file: \(model.people.problem ?? "")") }
        try expect(again != back && (try PersonCard(file:Data(contentsOf:again))) == reply,"another card the second time")
        try await until("the end of the second one's time",seconds:5) { model.people.cardFile == nil }
        try expect(!there(again) && folders().isEmpty,"the second reply file outlived its time")
        try await expect(model.cardWordsMatchAdds("Riley"),"the person cannot be added after the file went")
    }

    await test("T-645 how a sending ended: a saved share never says Shared with, a card sent back says it is on its way only once a way reported it was sent, a save that failed says why and keeps the file for its time, and a late report changes nothing; Save to Files on an iPhone or iPad is saved, not sent") {
        // What the share sheet of iOS says. A way without a known name counts as sent once it completed.
        let ends: [(String?,Bool,SendEnd?)] = [(files,true,.saved),(message,true,.sent),("com.example.any",true,.sent),(nil,true,.sent),(nil,false,.closed),(files,false,nil),(message,false,nil)]
        for (way,completed,end) in ends { try expect(SendEnd(activity:way,completed:completed) == end,"\(way ?? "no way"), completed \(completed): \(String(describing:SendEnd(activity:way,completed:completed)))") }
        let (sheet,out) = (try String(contentsOfFile:"App/FileSheet.swift",encoding:.utf8),try String(contentsOfFile:"App/ShareOut.swift",encoding:.utf8))
        try expect(sheet.contains("done(type?.rawValue,finished)") && out.contains("SendEnd(activity:activity,completed:completed)"),"the share sheet does not say which way was chosen")
        let (model,_,_) = try await sharingOpen()
        func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath:url.path) }
        let riley = try someone("Riley Chen","people-riley-645")
        model.take(riley.card.file)
        try await until("the 6 words") { model.people.page == .card && !model.people.checkWords.isEmpty }
        await model.sendCardBack()
        let file = model.people.cardFile!
        try expect(!model.people.cardSent,"on its way before a way was chosen")
        try expect(model.saveNote(file) == PeopleWords.saveCardNote,"the panel says \(model.saveNote(file))")
        model.cardReported(file,.failed("The disk is full."))
        try expect(!model.people.cardSent,"on its way after a save that failed")
        try expect(model.people.problem == "The disk is full." && there(file) && model.people.cardFile == file && !model.people.cardSaved,"a failed save")
        model.cardReported(file,SendEnd(activity:files,completed:true)!)
        try expect(model.people.cardSaved && model.people.problem == nil && model.people.cardFile == nil && !there(file),"a saved card")
        try expect(!model.people.cardSent,"on its way after a save")
        // A share sheet closed without sending, and the end of the 5 minutes with nothing sent.
        model.sendReplyAgain()
        model.cardReported(model.people.cardFile!,SendEnd(activity:nil,completed:false)!)
        try expect(!model.people.cardSent && model.people.cardFile == nil,"on its way after the share sheet closed without sending")
        model.people.life = .milliseconds(200)
        model.sendReplyAgain()
        try await until("the end of its time",seconds:5) { model.people.cardFile == nil }
        try expect(!model.people.cardSent && model.people.page == .card,"on its way after its 5 minutes with nothing sent")
        model.people.life = AppModel.shareLife
        model.sendReplyAgain()
        let next = model.people.cardFile!
        model.cardReported(file,.sent)
        try expect(!model.people.cardSent && model.people.cardSaved && model.people.cardFile == next && there(next),"a report about an earlier file did something")
        model.cardReported(next,.sent)
        try expect(model.people.cardSent && !model.people.cardSaved && !there(next),"a card that was sent does not say so")
        // Sent stays sent: another file that goes nowhere changes nothing about the first.
        model.sendReplyAgain(); model.cardReported(model.people.cardFile!,.closed)
        try expect(model.people.cardSent,"a card that was sent is no longer on its way")
        // The page chooses its words by that.
        let pages = try String(contentsOfFile:"App/SharePages.swift",encoding:.utf8)
        try expect(pages.contains("desk.cardSent ? PeopleWords.sentBackNote(card.name) : PeopleWords.savedBackNote(card.name)"),"the page does not tell them apart")
        try expect(!PeopleWords.savedBackNote("A").contains("on its way") && !PeopleWords.cardSaved.contains("on its way") && PeopleWords.savedBackNote("A").contains("same 6 words"),"the words of a saved card")
        for text in [PeopleWords.saveCardNote,PeopleWords.cardSaved,PeopleWords.savedBackNote("A")] { try expect(!text.contains("hour") && !text.contains("minute"),"a card has no limit: \(text)") }
        model.closeCard()
        try expect(!model.people.cardSent,"the next page starts as sent")
        try expect(PeopleWords.saveShareNote("A").contains("only for 24 hours after it was made") && !PeopleWords.saveShareNote("A").contains("from now"),"the panel counts from the save: \(PeopleWords.saveShareNote("A"))")

        _ = try await model.session!.addPerson(riley.card,proven:true)
        _ = try await model.session!.save(demoCard("Alder"),adding:[]); _ = model.show(await model.session!.items(),readIn:model.here!)
        model.startShare(model.items[0].id)
        try await until("People") { !model.people.book.list.isEmpty }
        await model.share(with:model.people.book.list[0])
        let share = model.people.outgoing!
        try expect(model.saveNote(share) == PeopleWords.saveShareNote("Riley Chen"),"the panel says \(model.saveNote(share))")
        model.shareReported(share,.failed("The disk is full.")) { $0() }
        try expect(model.people.problem == "The disk is full." && model.people.outgoing == share && there(share) && model.people.ends != nil,"a failed save of a share")
        model.shareReported(file,.saved) { $0() }
        try expect(model.people.outgoing == share,"a report about another file ended the share")
        model.shareReported(share,SendEnd(activity:files,completed:true)!) { $0() }
        try expect(model.people.page == nil && !there(share) && model.banner?.text == "Saved a file for Riley Chen","a saved share says \(model.banner?.text ?? "nothing")")

        // Send My Card, from Settings, by Save to Files: the page says that it is saved.
        model.settings = true; model.openPeople(); try await until("People") { model.people.book.me != nil }
        model.go(.sendCard); try await until("the card") { model.people.cardFile != nil && !model.people.working }
        let card = model.people.cardFile!
        model.cardReported(card,SendEnd(activity:files,completed:true)!)
        try expect(model.people.cardSaved && !model.people.cardSent && !there(card) && model.people.step == .sendCard,"a card saved to Files from Send My Card")
        for text in [PeopleWords.cardSaved,PeopleWords.savedBackNote("A")] { try expect(!text.contains("Mac"),"words of the Mac on an iPhone: \(text)") }
    }

    await test("T-650 the README, SECURITY.md and TESTING.md: a share opens for 24 hours, and in Messages on an iPhone or iPad the file goes to Files first; iOS still opens documents in place") {
        for name in ["README.md","SECURITY.md","TESTING.md"] {
            let text = try String(contentsOfFile:name,encoding:.utf8)
            for old in ["only for 5 minutes","opens for 5 minutes","until 5 minutes","its 5 minutes and slack"] { try expect(!text.contains(old),"\(name) still says: \(old)") }
            try expect(text.contains("24 hours"),"\(name) does not say 24 hours")
        }
        let help = try String(contentsOfFile:"README.md",encoding:.utf8)
        for words in ["touch and hold the file","**More**","**Save to Files**","**Save as File…**","1.6.3 or newer"] { try expect(help.contains(words),"the README lacks \(words)") }
        try expect((try String(contentsOfFile:"iOS/Config/Info.plist",encoding:.utf8)).contains("<key>LSSupportsOpeningDocumentsInPlace</key><true/>"),"the key that opens files in place is gone")
    }

    // Files that would leave the reading screen up for good: a read that never ends, a build without sharing keys, a form with typed work.
    await test("T-640 a file whose read never ends gives up after the wait and says it could not be opened; without sharing keys a file ends in a plain notice, never the reading screen; a form with typed work keeps a file waiting until it is done") {
        let (slow,_,_) = try await sharingOpen()
        let me = try await ownerCard(slow), jamie = try someone("Jamie Rivera","people-jamie-640")
        let share = try ShareFile.seal(ShareItem(words:Record.words(demoCard("Maple"))),to:me.devices,from:"Jamie",card:jamie.card,made:shareMade,me:jamie.chip)
        // An iCloud Drive file that cannot download: the read never ends.
        try expect(slow.readWait == 12,"the wait is \(slow.readWait) seconds")
        slow.readWait = 0.3
        slow.readFile = { _ in Thread.sleep(forTimeInterval:2); return Data() }
        slow.receive(URL(fileURLWithPath:"/never/TouchSafe Share.touchsafe-share"))
        try expect(slow.people.reading == 1 && slow.opensFile,"no reading screen while it reads")
        try await Task.sleep(for:.milliseconds(700))
        try expect(slow.people.reading == 0 && !slow.opensFile && slow.notice?.title == "This file could not be opened" && slow.notice?.text == PeopleWords.unreadFile,
                   "the read never gave up: \(slow.people.reading), \(slow.notice?.title ?? "no notice")")
        try await Task.sleep(for:.seconds(1.5))     // the read ends at last: nothing more happens
        try expect(slow.people.reading == 0 && slow.people.inbox.isEmpty && slow.people.page == nil,"the late read did something")
        // A read that ends in time is taken as before, and its time limit later does nothing.
        slow.notice = nil
        slow.readFile = { _ in share }
        slow.receive(URL(fileURLWithPath:"/quick/TouchSafe Share.touchsafe-share"))
        try await until("the share page") { slow.people.page == .received }
        try await Task.sleep(for:.milliseconds(500))
        try expect(slow.people.reading == 0 && slow.people.page == .received && slow.notice == nil,"reading \(slow.people.reading), \(slow.notice?.title ?? "")")
        slow.closeReceived()
        // No sharing keys (a build from source): canShare follows the device given, and the file ends in a plain notice.
        let (bare,_,_) = try await sharingOpen(share:nil,named:nil)
        try expect(!bare.canShare,"sharing without keys")
        var saw = false
        bare.take(share)
        for _ in 0..<200 where bare.notice == nil { saw = saw || bare.opensFile; try await Task.sleep(for:.milliseconds(5)) }
        try expect(!saw && !bare.opensFile && bare.notice?.title == "This file could not be opened" && bare.notice?.text == PeopleWords.unavailable && bare.people.inbox.isEmpty && bare.people.page == nil,
                   "without sharing keys: saw \(saw), notice \(bare.notice?.title ?? "none"), \(bare.people.inbox.count) waiting")
        // A form with typed work stays in front while the file waits, and the file opens when the form is done.
        let form = slow
        form.add(.card); form.form?.item.title = "typed"
        form.take(share)
        try await until("the word") { form.notice != nil }
        try expect(form.form != nil && form.people.page == nil && !form.opensFile && form.people.inbox.count == 1 && form.notice?.title == PeopleWords.waitFirst,"the form was hidden or the file lost")
        form.notice = nil; form.form = nil
        await form.takeIncoming()
        try await until("the file after the form") { form.people.page != nil || form.notice != nil }
        try expect(form.people.inbox.isEmpty && form.people.page == .received,"the file did not open after the form: \(form.notice?.title ?? "")")
    }
} }
