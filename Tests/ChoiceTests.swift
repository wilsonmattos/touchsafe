import Foundation

private let day = 86_400
private extension Item { subscript(text title: String) -> Question.Text { question!.texts.first { $0.item.title == title }! } }
private func has(_ text: String,_ words: String...) -> Bool { words.allSatisfy(text.contains) }

// The real files of one device, after as many devices as there are changes changed the same card apart. Each
// change may add a photo. The first one is this device.
@MainActor private var alive: [DemoDevice] = []      // a visit asks its device for the time
@MainActor private func device(_ changes: [(SealedPhoto?,(inout Item) -> Void)],then: (inout [VaultBody]) throws -> Void = { _ in }) async throws -> (DemoDevice,any VaultSession) {
    let device = try DemoDevice()
    alive.append(device)
    _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front")])
    let start = try device.saved()
    var bodies = try changes.enumerated().map { n,change in
        var body = start, item = start.list[0]
        if n > 0 { body.device = UUID() }
        change.1(&item)
        return try body.saving(item,adding:(change.0.map { [$0] } ?? []).map { ($0,CleanPicture(jpeg:Data(),width:3,height:2),.other) },now:device.now)
    }
    try then(&bodies)
    for photo in changes.compactMap(\.0) { try photo.file.write(to:device.folder.photo(photo.id)) }
    try device.put(bodies[0].combined(with:Array(bodies.dropFirst()),now:device.now).json)
    return (device,try await device.visit())
}
private func photo(_ words: String) throws -> SealedPhoto { try PhotoStore.seal(demoPhoto(words).picture.jpeg) }

enum ChoiceTests { @MainActor static func run() async {
    await test("T-114 the item in the list brings its question, with a name for every device") {
        let (a,b) = (try photo("a"),try photo("b"))
        let (device,visit) = try await device([(a,{ _ in }),(b,{ _ in })]), item = await visit.items()[0], question = item.question!
        try expect(question.texts.count == 1 && question.differences.isEmpty && question.photos.count == 2,"asks about more than the pictures")
        try expect(Set(question.photos.map(question.words(about:))) == ["From this iPhone","From another device"],"\(question.photos.map(question.words(about:)))")
        try expect(question.photoPicks.map(\.title) == ["Keep both pictures","Keep only the one from this iPhone","Keep only the one from another device"],"\(question.photoPicks.map(\.title))")
        var body = try device.saved(); body.names[body.items[0].photos.first { $0.id == b.id }!.added.mark.device] = "iPad"; try device.put(body.json)
        let named = try await device.visit().items()[0].question!
        try expect(named.photoPicks.last!.title == "Keep only the one from iPad" && named.photoPicks.last!.photos == [b.id] && named.photoPicks[1].photos == [a.id],"\(named.photoPicks)")
    }
    await test("T-118 one version of the text is picked, and what differs is named") {
        let (_,visit) = try await device([(nil,{ $0.title = "One"; $0.fields[.code] = nil }),(nil,{ $0.title = "Two"; $0.fields[.phone] = "555 0100" })])
        let item = await visit.items()[0], question = item.question!, order = question.texts.map(\.item.title)
        try expect(question.differences.map(\.title) == ["Title","Security code","Issuer phone"] && question.differences[0].values == order,"\(question.differences)")
        try expect(question.differences.allSatisfy { $0.id == "title" || $0.values.contains("") } && question.differences[1].isSecret && !question.differences[2].isSecret,"an empty one is not said to be empty, or a code is not covered")
        try expect(Set(question.same.map(\.title)) == ["Number","Expiration","Name on card","Notes"] && question.hasSecret,"\(question.same.map(\.title))")
        // Nothing is decided for the person, and what is not on offer does not count.
        try expect(question.answer(Picks()) == nil && question.answer(Picks(text:Mark(count:99,device:UUID()))) == nil && question.answer(Picks(deletes:true)) == nil,"a choice without a text")
        try expect(question.outcome(Picks()).contains("30 days"),"it does not say where the rest goes")
        let list = try await visit.choose(question,question.answer(Picks(text:item[text:"Two"].mark))!)
        try expect(list.count == 1 && list[0].title == "Two" && list[0].question == nil && list[0][.phone] == "555 0100" && list[0].photos.count == 1,"not the one that was picked")
    }
    await test("T-119 the pictures of one side, of the other, or of both stay") {
        for n in 0..<3 {
            let (a,b) = (try photo("a"),try photo("b")), (_,visit) = try await device([(a,{ _ in }),(b,{ _ in })])
            let question = await visit.items()[0].question!, pick = question.photoPicks[n].photos
            try expect(n > 0 || pick == question.photos(Picks()),"without a pick something would go")
            let item = try await visit.choose(question,question.answer(Picks(photos:pick))!)[0], trash = await visit.trash()
            try expect(Set(item.photos.map(\.id)).intersection([a.id,b.id]) == pick && item.photos.count == pick.count+1 && item.question == nil,"\(n): not those that were picked")
            try expect(Set(trash.pictures.map(\.id)) == Set([a.id,b.id]).subtracting(pick) && trash.items.isEmpty,"\(n): the others are not in the Trash")
            for id in [a.id,b.id] { _ = try await visit.photo(id) }
        }
    }
    await test("T-122 pictures and the text that were not picked wait in the Trash for 30 days, as the screen said before") {
        let (a,b) = (try photo("a"),try photo("b")), (device,visit) = try await device([(a,{ $0.title = "One" }),(b,{ $0.title = "Two" })])
        let item = await visit.items()[0], question = item.question!, picks = Picks(text:item[text:"One"].mark,photos:[a.id])
        try expect(has(question.outcome(picks),"Trash for 30 days","the text from another device","1 picture"),question.outcome(picks))
        try expect(question.outcome(Picks(text:picks.text)).contains("the text from another device.") && !question.outcome(Picks(text:picks.text)).contains("picture"),question.outcome(Picks(text:picks.text)))
        _ = try await visit.choose(question,question.answer(picks)!)
        for (days,left) in [(0,30),(29,1)] {
            device.now = 1_800_000_000+days*day
            let trash = await (try await device.visit()).trash()
            try expect(trash.items.map(\.item.title) == ["Two"] && trash.pictures.map(\.id) == [b.id] && trash.things.allSatisfy { $0.days == left },"after \(days) days: \(trash)")
            try expect(trash.items[0].item.fields == demoCard("Alder").fields,"its words are not whole")
        }
        device.now += day
        let next = try await device.visit(), bin = await next.trash(), list = await next.items()
        try expect(bin.isEmpty && list.map(\.title) == ["One"] && list[0].photos.count == 2,"after 30 days: \(bin)")
    }
    await test("T-125 three texts from three devices are offered, each with a name of its own") {
        let (_,visit) = try await device([(nil,{ $0.title = "One" }),(nil,{ $0.title = "Two" }),(nil,{ $0.title = "Three" })])
        let item = await visit.items()[0], question = item.question!
        try expect(Set(question.texts.map { question.name($0.devices) }) == ["This iPhone","Another device 1","Another device 2"],"\(question.names.values)")
        let picks = Picks(text:item[text:"Three"].mark)
        try expect(has(question.outcome(picks),"this iPhone","another device","put them back"),question.outcome(picks))
        let list = try await visit.choose(question,question.answer(picks)!), trash = await visit.trash()
        try expect(list.map(\.title) == ["Three"] && list[0].question == nil && Set(trash.items.map(\.item.title)) == ["One","Two"],"a text is lost")
    }
    await test("T-126 deleted there and changed here: plain words, and both answers work") {
        for forGood in [false,true] { for deletes in [false,true] {
            let (_,visit) = try await device([(nil,{ $0.title = "Changed" }),(nil,{ _ in })]) { bodies in
                bodies[1] = forGood ? try bodies[1].deletingForGood(bodies[1].list[0],now:1_800_000_000) : try bodies[1].deleting(bodies[1].list[0],now:1_800_000_000)
            }
            let item = await visit.items()[0], question = item.question!
            try expect(has(question.deletion(.card) ?? "","This card was deleted on another device","still here"),question.deletion(.card) ?? "no words")
            try expect(question.lost == (forGood ? "One picture was deleted for good on another device. It cannot come back." : nil) && item.photos.count == (forGood ? 0 : 1),question.lost ?? "no word of the picture")
            let answer = question.answer(Picks(deletes:deletes))!
            let list = try await visit.choose(question,answer), trash = await visit.trash()
            try expect(list.map(\.title) == (deletes ? [] : ["Changed"]) && trash.items.map(\.item.title) == (deletes ? ["Changed"] : []) && list.allSatisfy { $0.question == nil },"for good \(forGood), delete \(deletes): \(list.count) in the list")
        } }
    }
    await test("T-128 an item with the sign is opened, copied, edited and shared as always, and the question stays") {
        let (model,copies,_) = await opened(.demo(.apart)), bank = model.items.first { $0.title == "Harbor Bank" }!
        try expect(model.items.filter { $0.question != nil }.count == 5 && bank.question!.texts.count == 2 && bank.question!.photos.count == 2,"the demo does not ask")
        model.path = [bank.id]; model.toggleCover(bank.id); try expect(model.uncovered == bank.id,"Show does not work")
        model.copy(.number,of:bank); try expect(copies.texts == [bank.clipboard(.number)],"it does not copy")
        _ = try await model.photo(bank.photos[0].id); model.view(bank.photos[0].id,of:bank.id); try expect(model.viewing != nil,"a picture does not open"); model.viewing = nil
        await model.share(bank); try expect(model.sharing == .which(bank.id),"it cannot be shared"); model.sharing = nil
        model.edit(bank.id); let form = model.form!; try expect(!form.hasWork,"the form has changes already")
        form[.notes] = "Edited"; await model.save(form)
        let now = model.item(bank.id)!
        try expect(now[.notes] == "Edited" && now.question?.texts.count == 2 && now.question!.texts.contains { $0.item[.notes] != "Edited" } && model.bin.trash.isEmpty,"the edit settled the question, or the other text is gone")
    }
    await test("T-118 the page: leaving it changes nothing, the large button finishes, a lock keeps it closed") {
        let (model,_,_) = await opened(.demo(.apart)), bank = model.items.first { $0.title == "Harbor Bank" }!, question = bank.question!
        model.openChoice(Demo.full[2].id); try expect(model.path.isEmpty,"a page without a question")
        model.openChoice(bank.id); try expect(model.path == [bank.id,AppModel.choosePage] && model.uncovered == nil,"it does not open, or not covered")
        await model.finishChoice(question); try expect(model.item(bank.id) == bank,"it was saved without a pick")
        model.toggleCover(AppModel.choosePage); try expect(model.uncovered == AppModel.choosePage,"Show does not work")
        model.choice.picks.text = question.texts[1].mark; model.path = [bank.id]
        try expect(model.item(bank.id) == bank && model.uncovered == nil && model.bin.trash.isEmpty,"leaving changed something")
        model.openChoice(bank.id); try expect(model.choice.picks == Picks(),"the old pick is still there")
        model.choice.picks.text = question.texts[1].mark; model.toggleCover(AppModel.choosePage); model.lock()
        try expect(model.items.isEmpty && model.uncovered == nil,"the texts can be read while locked"); await model.unlock()
        try expect(model.choice.picks.text == question.texts[1].mark && model.uncovered == nil,"the pick is gone, or the numbers are in view")
        await model.finishChoice(model.item(bank.id)!.question!)
        let now = model.item(bank.id)!
        try expect(now.fields == question.texts[1].item.fields && now.question == nil && now.photos.count == 4 && model.path == [bank.id] && model.bin.trash.items.count == 1 && model.banner != nil,"not what was picked")
        // Deleting after all, with the way back
        let note = model.items.first { $0.kind == .note }!
        model.openChoice(note.id); model.choice.picks.deletes = true; await model.finishChoice(note.question!)
        try expect(model.item(note.id) != nil && !model.items.contains { $0.id == note.id } && model.path.isEmpty && model.bin.offer?.thing == note.id,"it is not in the Trash, or nothing offers to take it back")
    }
} }
