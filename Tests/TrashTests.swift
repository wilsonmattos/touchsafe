import CryptoKit
import Foundation

private let day = 86_400
private extension VaultSession {
    func delete(_ title: String) async throws { _ = try await change(.delete(await items().first { $0.title == title }!)) }
    func thing(_ title: String) async -> Trash.Thing { await trash().things.first { $0.item.title == title }! }
}
// Whether these words can still be read anywhere, with the key of the vault
@MainActor private func words(_ text: String,in device: DemoDevice) throws -> [String] {
    try [device.folder.vault,device.folder.previous].filter(device.folder.has).filter { String(decoding:try JSONEncoder().encode(device.saved($0).json),as:UTF8.self).contains(text) }.map(\.lastPathComponent)
}
// Two cards, the first with two pictures
@MainActor private func device() async throws -> (DemoDevice,any VaultSession) {
    let device = try DemoDevice(), visit = try await device.visit()
    _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])
    _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("birch")])
    return (device,visit)
}

enum TrashTests { @MainActor static func run() async {
    // On the real files, with iCloud off
    await test("T-129 a deleted item waits 30 days with its photos and is gone by itself at the next unlock") {
        let (device,visit) = try await device(), photos = await visit.items()[0].photos.map(\.id)
        try await visit.delete("Alder")
        // A vault from before lies beside it, as after bringing an old one up. It is the way back until something in it is over.
        try Data(contentsOf:device.folder.vault).write(to:device.folder.previous)
        let beside = try Data(contentsOf:device.folder.previous)
        try expect(await visit.items().map(\.title) == ["Birch"],"it is still in the list")
        for (days,left) in [(0,30),(1,29),(29,1)] {
            device.now = 1_800_000_000+days*day
            let next = try await device.visit(), thing = await next.trash().things
            try expect(thing.map(\.item.title) == ["Alder"] && thing[0].days == left && thing[0].left == (left == 1 ? "1 day left" : "\(left) days left"),"after \(days) days: \(thing)")
            try expect(thing[0].item.fields == demoCard("Alder").fields && thing[0].item.photos.map(\.id) == photos,"after \(days) days it is not whole")
            for id in photos { _ = try await next.photo(id) }
            try expect(try Data(contentsOf:device.folder.previous) == beside,"vault.previous was replaced without a reason")
        }
        device.now = 1_800_000_000+30*day
        let next = try await device.visit()
        let left = await next.items(), bin = await next.trash()
        try expect(bin.isEmpty && left.map(\.title) == ["Birch"],"it is still there after 30 days")
        try expect(try words("Alder",in:device).isEmpty && device.photoFiles().count == 1,"its words or its pictures are still there: \(try device.photoFiles().count) files")
        _ = try await next.photo(await next.items()[0].photos[0].id)
        for id in photos { try await refuses("a picture still opens") { _ = try await next.photo(id) } }
    }
    await test("T-130 Put Back returns an item as it was, after a new start too") {
        let (device,visit) = try await device(), before = await visit.items()[0]
        try await visit.delete("Alder")
        device.now += 20*day
        let next = try await device.visit(), list = try await next.change(.putBack(await next.thing("Alder")))
        var after = list.first { $0.title == "Alder" }; after?.shown = before.shown
        let bin = await next.trash()
        try expect(after == before && bin.isEmpty && (try device.saved()).items.allSatisfy { $0.question == nil },"it did not come back as it was")
        for photo in before.photos { _ = try await next.photo(photo.id) }
        device.now += 60*day; try expect(await device.visit().items().count == 2,"it goes after 30 days all the same")
    }
    await test("T-131 a removed and a replaced picture wait 30 days and can be put back") {
        let (device,visit) = try await device()
        var alder = await visit.items()[0]; let (front,back) = (alder.photos[0].id,alder.photos[1].id)
        alder.photos.removeAll(); alder = try await visit.save(alder,adding:[demoPhoto("new front")])[0]
        let trash = await visit.trash()
        try expect(trash.items.isEmpty && Set(trash.pictures.map(\.id)) == [front,back] && trash.pictures.allSatisfy { $0.owner == alder.id && $0.days == 30 && $0.item.fields.isEmpty && $0.item.title == "Alder" },"\(trash)")
        try expect(Set(trash.pictures.map(\.title)) == ["Front picture","Back picture"],"\(trash.pictures.map(\.title))")
        alder = try await visit.change(.putBack(trash[front]!))[0]
        let rest = await visit.trash()
        try expect(Set(alder.photos.map(\.id)).contains(front) && alder.photos.count == 2 && rest.pictures.map(\.id) == [back],"it is not back")
        try expect(try await visit.photo(front) == demoPhoto("front").picture.jpeg,"another picture came back")
        // In a deleted item it does not stand by itself.
        try await visit.delete("Alder"); try expect(await visit.trash().things.map(\.item.title) == ["Alder"],"the picture stands beside its item")
        _ = try await visit.change(.putBack(await visit.thing("Alder")))
        device.now += 30*day
        let next = try await device.visit()
        let bin = await next.trash(), list = await next.items()
        try expect(bin.isEmpty && list[0].photos.count == 2 && (try device.photoFiles()).count == 3 && !(try device.photoFiles()).contains(back.uuidString),"the removed picture stays, or more went")
    }
    await test("T-136 Delete for Good takes the words, the keys and the photo files, also with iCloud off") {
        let (device,visit) = try await device(), photos = await visit.items()[0].photos.map(\.id)
        // A vault from before lies beside it, as after bringing an old one up.
        try Data(contentsOf:device.folder.vault).write(to:device.folder.previous)
        try await visit.delete("Alder"); try expect(try device.photoFiles().count == 3 && words("Alder",in:device).count == 2,"deleting erased something")
        _ = try await visit.change(.forGood(await visit.thing("Alder")))
        try expect(try words("Alder",in:device).isEmpty,"the words are still in \(try words("Alder",in:device))")
        let left = await visit.items()
        try expect(try device.photoFiles() == left[0].photos.map(\.id.uuidString),"the files are \(try device.photoFiles().count)")
        for file in [device.folder.vault,device.folder.previous] { try expect(try device.saved(file).held.isDisjoint(with:photos),"a key is still in \(file.lastPathComponent)") }
        // One picture alone
        var birch = await visit.items()[0]; let single = birch.photos[0].id; birch.photos = []
        _ = try await visit.save(birch,adding:[]); _ = try await visit.change(.forGood(await visit.trash()[single]!))
        let cards = await visit.items(), bin = await visit.trash()
        try expect(try device.photoFiles().isEmpty && cards.count == 1 && bin.isEmpty,"the picture is still there, or its card went too")
        try expect(await device.visit().items().map(\.title) == ["Birch"],"something came back")
    }
    await test("T-139 Delete for Good finishes at the next unlock when the app ended halfway through") {
        var ended: [String] = []
        for n in 1...20 {
            let (device,_) = try await device(), photos = Set(try device.photoFiles())
            try Data(contentsOf:device.folder.vault).write(to:device.folder.previous)
            let child = try await startChild(["forGood",device.folder.url.path,device.key.withUnsafeBytes { Data($0).base64EncodedString() },"\(n)"])
            guard child.killed else { try expect(child.output == "done" && child.status == 0,"it failed: \(child.output)"); break }
            ended.append(child.output)
            let visit = try await device.visit(), list = await visit.items(), bin = await visit.trash()
            // Before the vault is written nothing happened. After that all of it has.
            if n == 1 { try expect(list.map(\.title) == ["Alder","Birch"] && Set(try device.photoFiles()) == photos,"\(n), \(child.output): half of it") }
            else {
                try expect(list.map(\.title) == ["Birch"] && bin.isEmpty && (try words("Alder",in:device)).isEmpty,"\(n), \(child.output): it is not gone")
                try expect(try device.photoFiles() == list[0].photos.map(\.id.uuidString),"\(n), \(child.output): \(try device.photoFiles().count) files")
            }
            for photo in list.flatMap(\.photos) { _ = try await visit.photo(photo.id) }
            try expect(try device.names().allSatisfy { !$0.hasSuffix(".new") },"\(n), \(child.output): something was left behind")
        }
        try expect(ended.filter { $0 == Step.photoErased.rawValue }.count == 2 && ended.contains(Step.previousWritten.rawValue) && ended.first == Step.vaultReady.rawValue,"ended at \(ended)")
    }
    await test("T-80 a finished photo file that nothing names is not erased by a deletion") {
        let (device,visit) = try await device(), stranger = UUID()
        try Data("not ours".utf8).write(to:device.folder.photo(stranger))
        try await visit.delete("Alder"); _ = try await visit.change(.forGood(await visit.thing("Alder")))
        device.now += 90*day; _ = try await device.visit()
        try expect(device.folder.has(device.folder.photo(stranger)),"it was erased because nothing names it")
    }
    await test("T-107 an older vault that was restored takes a new name at once, also with iCloud off") {
        let (device,_) = try await device(), older = try Data(contentsOf:device.folder.vault), name = try device.saved().device
        try expect(device.note == KeychainNote(device:name,count:2),"the Keychain says \(String(describing:device.note))")
        var alder = try await device.visit().items()[0]; alder.title = "Changed"
        _ = try await device.visit().save(alder,adding:[]); try expect(device.note?.count == 3,"the Keychain is behind")
        try older.write(to:device.folder.vault)
        let visit = try await device.visit(), now = try device.saved()
        try expect(now.device != name && now.own.earlier == [name] && now.away == [name] && device.note == KeychainNote(device:now.device,count:now.count,earlier:[name]),"it goes on as \(now.device == name ? "before" : "somebody else")")
        try expect(await visit.items().map(\.title) == ["Alder","Birch"],"an item is gone")
        _ = try await device.visit(); try expect(try device.saved().device == now.device,"one name after the other")
        // A new vault after one was set aside remembers the earlier names, too.
        try await device.service.setAside(); _ = try await device.visit().save(demoCard("New"),adding:[])
        try expect(try device.saved().own.earlier == [name,now.device] && device.saved().list.map(\.title) == ["New"],"it forgot its earlier names")
    }
    await test("T-104 a Keychain that cannot be read or written keeps no vault closed and is not written over") {
        let (device,_) = try await device(), count = device.note!.count
        for broken in [NoteKeeper(read:{ throw Failed(message:"read") },write:{ _ in device.note = nil }),NoteKeeper(read:{ nil },write:{ _ in throw Failed(message:"write") })] {
            let service = DeviceVaultService(folder:device.folder,check:DeviceCheck(name:{ "Face ID" },person:{ _ in { file in
                let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),device.key)
            } },passcode:{ _ in }),clock:{ 1_800_000_000 },note:broken)
            let list = try await service.open("test").save(demoCard("Cedar"),adding:[])
            try expect(list.contains { $0.title == "Cedar" } && device.note?.count == count,"it does not save, or the Keychain was written over")
        }
        _ = try await device.visit(); try expect(device.note?.count == count+2,"the Keychain does not catch up: \(String(describing:device.note?.count))")
    }

    await test("T-104 a note in the Keychain that cannot be understood is replaced at the next write") {
        let (device,_) = try await device(), good = device.note!
        // What the Keychain code does with bytes that are no note, and that a note survives its own bytes.
        for bytes in [Data("garbage".utf8),Data("{}".utf8),Data()] {
            do { _ = try KeychainNote.decode(bytes); try expect(false,"\(bytes.count) bytes were taken for a note") } catch is NoteMalformed {}
        }
        try expect(try KeychainNote.decode(JSONEncoder().encode(good.json)) == good,"a note does not survive its bytes")
        // A damaged note reads as none for that visit, and the visit's write puts a correct one there.
        final class Shelf: @unchecked Sendable { var note: KeychainNote?, damaged = true }
        let shelf = Shelf(); shelf.note = good
        let note = NoteKeeper(read:{ if shelf.damaged { throw NoteMalformed() } else { return shelf.note } },write:{ shelf.note = $0; shelf.damaged = false })
        let service = DeviceVaultService(folder:device.folder,check:DeviceCheck(name:{ "Face ID" },person:{ _ in { file in
            let raw = try readLimited(file); return (raw,try DeviceFile.read(raw),device.key)
        } },passcode:{ _ in }),clock:{ 1_800_000_000 },note:note)
        _ = try await service.open("test").save(demoCard("Cedar"),adding:[])
        let body = try device.saved()
        try expect(!shelf.damaged && shelf.note == body.remembered && shelf.note?.count == body.count,"the note was not replaced: \(String(describing:shelf.note))")
    }


    // On the screens
    await test("T-129 one question, then the item is in the Trash, and one touch takes it back") {
        let (model,_,_) = await opened(), item = model.items.first { $0.photos.count == 2 }!, count = model.items.count
        model.path = [item.id]; model.toggleCover(item.id); model.askDelete(item)
        try expect(model.items.count == count && model.bin.question != nil,"gone without a question")
        let words = model.bin.question!
        try expect(words.title == "Delete \(item.title)?" && words.text.contains("30 days") && words.text.contains("Trash") && words.text.contains("put it back"),"\(words.title) \(words.text)")
        model.view(item.photos[0].id,of:item.id); model.edit(item.id); model.toggleCover(item.id)
        try expect(model.viewing == nil && model.form == nil,"a touch behind the question opened something")
        model.bin.question = nil; try expect(model.item(item.id) != nil && model.items.count == count,"Keep does not keep")
        model.askDelete(item); await model.answerTrash()
        try expect(model.items.count == count-1 && model.path.isEmpty && model.bin.offer?.title == item.title && model.bin.trash.items.map(\.id) == [item.id],"it is not in the Trash, or nothing offers to take it back")
        await model.takeOffer(); try expect(model.items.count == count && model.bin.trash.isEmpty && model.bin.offer == nil && model.banner?.text == "\(item.title) is back","it did not come back")
        // The offer goes when the person goes on, and at a lock. The item stays in the Trash.
        for (name,leave) in [("another item",{ model.path = [model.items[0].id] }),("a form",{ model.add() }),("the lock",{ model.lock() })] as [(String,@MainActor () -> Void)] {
            model.form = nil; model.path = []; model.askDelete(model.item(item.id)!); await model.answerTrash(); try expect(model.bin.offer != nil,"\(name): no offer")
            leave(); try expect(model.bin.offer == nil,"\(name): the offer stays")
            if !model.isOpen { try expect(model.bin.trash.isEmpty && model.bin.question == nil,"the Trash can be read while locked"); await model.unlock() }
            await model.putBack(model.bin.trash[item.id]!); try expect(model.item(item.id) != nil && model.path == [item.id],"\(name): not back")
        }
    }
    await test("T-129 from a form the saved item is deleted, and the question says that the changes are not kept") {
        let (model,_,_) = await opened(), item = model.items[0]
        model.edit(item.id); let form = model.form!
        try expect(form.item.shown == item.shown && item.shown != nil && form.kept.shown == item.shown,"the form does not pass on what it was opened with")
        form.item.title = "Typed"; model.askDelete(model.item(item.id)!,unsaved:form.hasWork)
        try expect(model.bin.question?.title == "Delete \(item.title)?" && model.bin.question!.text.contains("not kept"),"\(model.bin.question?.text ?? "no question")")
        await model.answerTrash(); try expect(model.form == nil && model.bin.trash.items.map(\.item.title) == [item.title],"not the saved item")
        // The closing sheet and the page say once more that they are gone.
        model.form = nil; model.path = []; try expect(model.bin.offer != nil,"the offer went with the form")
    }
    await test("T-132 the list and its search hold no deleted item") {
        let (model,_,_) = await opened(.demo(.trash)), gone = model.bin.trash.items
        try expect(gone.count == 3 && Set(gone.map(\.id)).isDisjoint(with:model.items.map(\.id)),"a deleted item is in what the list shows and searches")
        try expect(gone.allSatisfy { thing in !model.items.contains { $0.shownTitle.localizedCaseInsensitiveContains(thing.item.title) } },"its title is found")
        // It opens from the Trash, covered, and cannot be edited there.
        let thing = gone.first { $0.item.photos.count == 2 }!
        model.openTrash(); model.openThrown(thing.id); try expect(model.path == [AppModel.trashPage,thing.id] && model.uncovered == nil && model.item(thing.id) != nil,"it does not open, or not covered")
        model.edit(thing.id); try expect(model.form == nil,"a deleted item opened in a form")
        model.toggleCover(thing.id); try expect(model.uncovered == thing.id,"Show does not work"); model.openTrash(); try expect(model.uncovered == nil,"it stays uncovered")
    }
    await test("T-136 Delete for Good and emptying ask once, and the Trash is empty afterward") {
        let (model,_,_) = await opened(.demo(.trash)), things = model.bin.trash.things, live = model.items.count
        model.openThrown(things[0].id); model.askForGood(things[0]); try expect(model.bin.trash.things.count == things.count,"gone without a question")
        await model.answerTrash()
        try expect(model.bin.trash.things.map(\.id) == things.dropFirst().map(\.id) && model.path == [AppModel.trashPage] && model.bin.question == nil,"not only this one")
        await model.putBack(things[0]); try expect(model.notice != nil && model.items.count == live,"what is gone for good came back"); model.notice = nil
        model.openTrash(); model.askEmpty(); await model.answerTrash()
        try expect(model.bin.trash.isEmpty && model.path.isEmpty && model.items.count == live,"it is not empty, or something else went")
        model.askEmpty(); try expect(model.bin.question == nil,"it asks about an empty Trash")
        // Trouble while writing
        let (refuses,_,_) = await opened(.demo(.refuses)); refuses.askDelete(refuses.items[0]); await refuses.answerTrash()
        try expect(refuses.notice != nil && refuses.bin.trash.isEmpty && refuses.items.count == Demo.full.count && refuses.bin.offer == nil,"it looks deleted, and it is not")
    }
    await test("T-145 Delete for Good names what goes, and says that it cannot be undone and that exported files still hold it") {
        let (model,_,_) = await opened(.demo(.trash)), trash = model.bin.trash
        let card = trash.items.first { $0.item.photos.count == 2 }!, picture = trash.pictures[0]
        for (question,names) in [(TrashQuestion.forGood(card),[card.title,"2 pictures"]),(.forGood(picture),["back picture","Harbor Bank"]),(.empty(trash),trash.items.map(\.title)+["back picture of Harbor Bank","3 items and 1 picture"])] {
            let all = question.title+" "+question.text
            for word in names+["cannot be undone","exported","still holds"] { try expect(all.contains(word),"no word of \(word): \(all)") }
            try expect(!all.contains("\u{2014}") && question.stay.hasPrefix("Keep"),"\(question.stay)")
        }
        // No number in any of these words
        for thing in trash.things { for line in thing.item.lines where line.field.isSecret { try expect(![TrashQuestion.forGood(thing),.delete(thing.item,unsaved:true),.empty(trash)].contains { ($0.title+$0.text).contains(line.value) },"a question shows a number") } }
    }
} }
