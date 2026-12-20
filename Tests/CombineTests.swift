import Foundation

// One device of these tests: a vault in memory and a clock. What it does is what Core does.
private final class Side1 {
    var body: VaultBody, now: Int
    init(_ now: Int = 1_800_000_000) { body = VaultBody().connected(to:home,here:[]); self.now = now }
    var item: Item { body.list[0] }
    var question: Question? { body.items.lazy.compactMap(\.question).first }
    func save(_ item: Item,_ photos: [SealedPhoto] = []) throws { body = try body.saving(item,adding:photos.map { ($0,CleanPicture(jpeg:Data(),width:3,height:2),.front) },now:now) }
    func edit(_ work: (inout Item) -> Void) throws { var next = item; work(&next); try save(next) }
    func meet(_ others: Side1...) { body = body.combined(with:others.map { $0.body.news(needed:[]).body },now:now) }
    func standing(_ id: UUID) -> Standing? { body.record(id)?.standing }
    func photo(_ id: UUID) -> Standing? { body.photo(id)?.standing }
}
private func sealed(_ words: String = "x") throws -> SealedPhoto { try PhotoStore.seal(Data(words.utf8)) }
private let day = 86_400
private let home = Data("an Apple Account".utf8), other = Data("another Apple Account".utf8)
private extension VaultBody { func news(needed: Set<UUID>) -> News { news(needed:needed,here:held) } }     // with all its pictures

// Devices that all have the same card with one photo.
private func devices(_ count: Int) throws -> ([Side1],Item,UUID) {
    let all = (0..<count).map { _ in Side1() }, photo = try sealed()
    try all[0].save(demoCard("Alder"),[photo])
    for other in all.dropFirst() { other.meet(all[0]) }
    return (all,all[0].item,photo.id)
}
private func meetAll(_ all: [Side1]) { for _ in 0..<2 { for a in all { for b in all where a !== b { a.meet(b) } } } }
private func same(_ all: [Side1]) -> Bool {
    Set(all.map { JSON.list($0.body.items.map(\.json).sorted { $0.line < $1.line }).line }).count == 1
}
private func sight(_ all: [Side1],photos: Set<UUID> = [],complete: Bool = true) -> Sight {
    Sight(account:home,complete:complete,devices:Dictionary(uniqueKeysWithValues:all.map { ($0.body.device,.read($0.body.news(needed:[]))) }),photos:photos)
}

enum CombineTests { @MainActor static func run() async {
    // What was made apart
    await test("T-113 photos added apart both stay") {
        let (all,_,_) = try devices(2), a = try sealed(), b = try sealed()
        try all[0].save(all[0].item,[a]); try all[1].save(all[1].item,[b])
        meetAll(all)
        try expect(same(all) && all.allSatisfy { $0.item.photos.count == 3 },"a photo is lost")
    }
    await test("T-114 photos added apart raise the question, with their devices") {
        let (all,_,old) = try devices(2), a = try sealed(), b = try sealed()
        try all[0].save(all[0].item,[a]); try all[1].save(all[1].item,[b])
        meetAll(all)
        let question = all[1].question
        try expect(Set(question?.photos.map(\.info.id) ?? []) == [a.id,b.id] && question?.texts.count == 1,"asks about \(question?.photos.count ?? 0) photos")
        try expect(question!.photos.allSatisfy { $0.devices == [all[$0.info.id == a.id ? 0 : 1].body.device] } && !question!.photos.contains { $0.info.id == old },"the wrong device")
        // Turning one of them around is no choice.
        try all[0].edit { item in item.photos[item.photos.firstIndex { $0.id == a.id }!].side = .back }
        meetAll(all)
        try expect(all.allSatisfy { $0.question?.photos.count == 2 },"another side settled the question")
    }
    await test("T-115 different texts made apart are both kept and asked about") {
        let (all,_,_) = try devices(2)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        meetAll(all)
        try expect(same(all) && all.allSatisfy { Set($0.question?.texts.map(\.item.title) ?? []) == ["One","Two"] },"a text is lost")
        try expect(all[0].item.title == all[1].item.title,"the devices show different texts")
    }
    await test("T-115 the same text made apart is one") {
        let (all,_,_) = try devices(2)
        for side in all { try side.edit { $0.title = "Same" } }
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.item.title == "Same" },"equal texts raise a question")
    }
    await test("T-116 a text here and a photo there is no question") {
        let (all,_,old) = try devices(2), a = try sealed()
        try all[0].edit { $0.title = "One" }; try all[1].save(all[1].item,[a])
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.item.title == "One" && $0.item.photos.count == 2 },"a question, or a change is lost")
        try all[0].edit { $0.title = "Three" }; try all[1].edit { $0.photos.removeAll { $0.id == old } }
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.item.title == "Three" && $0.item.photos.map(\.id) == [a.id] },"a removed photo raises a question")
    }
    await test("T-117 a change that knew the other one is no question") {
        let (all,_,_) = try devices(2)
        try all[0].edit { $0.title = "One" }; all[1].meet(all[0])
        try all[1].edit { $0.title = "Two" }; try all[1].save(all[1].item,[sealed()])
        all[0].meet(all[1]); try all[0].save(all[0].item,[sealed()])
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.item.title == "Two" && $0.item.photos.count == 3 },"a question about nothing")
    }
    await test("T-120 what was not chosen waits in the Trash") {
        let (all,_,_) = try devices(2), a = try sealed(), b = try sealed()
        try all[0].save(all[0].item,[a]); try all[1].save(all[1].item,[b])
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        meetAll(all)
        let question = all[0].question!, two = question.texts.first { $0.item.title == "Two" }!
        all[0].body = try all[0].body.choosing(question,text:two.mark,photos:[b.id],now:all[0].now)
        meetAll(all)
        for side in all {
            try expect(side.question == nil && side.item.title == "Two" && Set(side.item.photos.map(\.id)).isSuperset(of:[b.id]),"not what was chosen")
            try expect(side.photo(a.id) == .trash && side.body.daysLeft(a.id,now:side.now) == 30,"the photo is not in the Trash for 30 days")
            let other = side.body.trash
            try expect(other.map(\.title) == ["One"] && other[0].fields == question.texts.first { $0.item.title == "One" }!.item.fields && side.body.daysLeft(other[0].id,now:side.now) == 30,"the other text is not in the Trash for 30 days")
            try expect(side.body.list.count == 1,"a second item in the list")
        }
        all[1].body = try all[1].body.puttingBack(photo:a.id,now:all[1].now).puttingBack(all[1].body.trash[0].id,now:all[1].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.body.list.count == 2 && $0.photo(a.id) == .list && $0.question == nil },"it cannot be put back")
    }
    await test("T-124 opposite texts chosen apart lose nothing, and the question returns") {
        let (all,_,_) = try devices(2)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        meetAll(all)
        for (side,title) in zip(all,["One","Two"]) { side.body = try side.body.choosing(side.question!,text:side.question!.texts.first { $0.item.title == title }!.mark,photos:[],now:side.now) }
        try expect(all.allSatisfy { $0.question == nil && $0.body.list.count == 1 && $0.body.trash.count == 1 },"not one text each")
        meetAll(all)
        try expect(same(all) && all.allSatisfy { $0.body.list.count == 1 && Set($0.question?.texts.map(\.item.title) ?? []) == ["One","Two"] && Set($0.body.trash.map(\.title)) == ["One","Two"] },"a text is lost, or nobody is asked")
        // The same choice on both is one choice, with one item in the Trash.
        let (both,_,_) = try devices(2)
        try both[0].edit { $0.title = "One" }; try both[1].edit { $0.title = "Two" }
        meetAll(both)
        for side in both { side.body = try side.body.choosing(side.question!,text:side.question!.texts.first { $0.item.title == "One" }!.mark,photos:[],now:side.now) }
        meetAll(both)
        try expect(same(both) && both.allSatisfy { $0.question == nil && $0.item.title == "One" && $0.body.trash.map(\.title) == ["Two"] },"the same choice twice is not one")
    }
    await test("T-123 a choice ends the question everywhere, and all photos can be kept") {
        let (all,_,_) = try devices(3), a = try sealed(), b = try sealed()
        try all[0].save(all[0].item,[a]); try all[1].save(all[1].item,[b])
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        all[0].meet(all[1])
        let question = all[0].question!
        all[0].body = try all[0].body.choosing(question,text:question.texts[0].mark,photos:[a.id,b.id],now:all[0].now)
        meetAll(all)
        try expect(same(all) && all.allSatisfy { $0.question == nil && $0.body.list.map(\.title) == [question.texts[0].item.title] && $0.photo(a.id) == .list && $0.photo(b.id) == .list },"a photo is gone, or it still asks")
        try await refuses("a choice without any text") { _ = try all[0].body.choosing(question,text:nil,photos:[],now:0) }
        try await refuses("a choice of a text that was not offered") { _ = try all[0].body.choosing(question,text:Mark(count:99,device:UUID()),photos:[],now:0) }
    }
    await test("T-124 opposite choices made apart bring the question back") {
        let (all,_,_) = try devices(2), a = try sealed(), b = try sealed()
        try all[0].save(all[0].item,[a]); try all[1].save(all[1].item,[b])
        meetAll(all)
        for (side,photo) in zip(all,[a,b]) { side.body = try side.body.choosing(side.question!,text:nil,photos:[photo.id],now:side.now) }
        try expect(all.allSatisfy { $0.question == nil },"a choice is none")
        meetAll(all)
        try expect(same(all) && all.allSatisfy { Set($0.question?.photos.map(\.info.id) ?? []) == [a.id,b.id] && $0.question!.photos.allSatisfy { !$0.removedOn.isEmpty } },"a photo is lost, or nobody is asked")
    }
    await test("T-125 a choice decides only about what was offered") {
        let (all,_,_) = try devices(3)
        for (n,side) in all.enumerated() { try side.edit { $0.title = "Text \(n)" } }
        all[0].meet(all[1])
        let question = all[0].question!
        all[0].meet(all[2])             // arrives while the person is choosing
        all[0].body = try all[0].body.choosing(question,text:question.texts[0].mark,photos:[],now:all[0].now)
        meetAll(all)
        try expect(all.allSatisfy { Set($0.question?.texts.map(\.item.title) ?? []) == [question.texts[0].item.title,"Text 2"] },"a text that was not offered is gone")
    }
    await test("T-125 three texts made apart are all offered") {
        let (all,_,_) = try devices(3)
        for (n,side) in all.enumerated() { try side.edit { $0.title = "Text \(n)" } }
        meetAll(all)
        try expect(same(all) && all.allSatisfy { Set($0.question?.texts.map(\.item.title) ?? []) == ["Text 0","Text 1","Text 2"] },"a text is missing")
    }
    await test("T-126 deleted here and changed there stays, with the question") {
        let (all,item,_) = try devices(2)
        all[0].body = try all[0].body.deleting(all[0].item,now:all[0].now)
        try all[1].edit { $0.title = "Changed" }
        meetAll(all)
        try expect(same(all) && all.allSatisfy { $0.standing(item.id) == .list && $0.question?.deletedOn == [all[0].body.device] },"it is gone, or nobody is asked")
        // An edit is no answer. Keeping it, or deleting it again, is.
        try all[1].edit { $0.title = "Again" }
        meetAll(all)
        try expect(all.allSatisfy { $0.question != nil && $0.item.title == "Again" },"an edit answered the question")
        let before = all[0].body
        all[0].body = try before.choosing(all[0].question!,text:nil,photos:[],now:all[0].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.standing(item.id) == .list },"keeping it does not work")
        all[1].body = try all[1].body.deleting(all[1].item,now:all[1].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.standing(item.id) == .trash },"deleting it does not work")
    }
    await test("T-126 a photo removed here and turned there stays, with the question") {
        let (all,_,photo) = try devices(2)
        try all[0].edit { $0.photos = [] }; try all[1].edit { $0.photos[0].side = .back }
        meetAll(all)
        try expect(all.allSatisfy { $0.item.photos.map(\.side) == [.back] && $0.question?.photos.map(\.info.id) == [photo] },"it is gone, or nobody is asked")
    }
    await test("T-127 an edit while the question is open leaves the other version") {
        let (all,_,_) = try devices(3)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        meetAll(all)
        let shown = all[2].item.title
        try all[2].edit { $0.fields[.phone] = "555 0100" }
        meetAll(all)
        try expect(all.allSatisfy { side in side.question?.texts.count == 2 && side.question!.texts.contains { $0.item.title != shown } && side.item[.phone] == "555 0100" },"the other version is gone")
    }
    await test("T-127 an open form neither replaces nor drops what arrives") {
        let (all,_,old) = try devices(2), new = try sealed()
        var form = all[0].item
        try all[1].edit { $0.title = "Arrived" }; try all[1].save(all[1].item,[new]); try all[1].edit { $0.photos[0].side = .other }
        all[0].meet(all[1])
        form.title = "Typed"
        try all[0].save(form)
        meetAll(all)
        try expect(all.allSatisfy { Set($0.question?.texts.map(\.item.title) ?? []) == ["Arrived","Typed"] },"a text was replaced")
        try expect(all.allSatisfy { $0.item.photos.count == 2 && $0.item.photos.contains { $0.id == old && $0.side == .other } },"a photo was dropped or turned back")
        // Nothing typed and nothing removed: nothing to save.
        let body = all[0].body
        form = body.list[0]; all[0].meet(all[1])
        try expect(try body.saving(form,adding:[],now:0) == body,"it was saved anyway")
        // The item was deleted meanwhile. What was typed is not lost, and nobody overrules the deletion in silence.
        for forGood in [false,true] {
            let (all,item,photo) = try devices(2)
            var form = all[0].item
            all[1].body = forGood ? try all[1].body.deletingForGood(all[1].item,now:all[1].now) : try all[1].body.deleting(all[1].item,now:all[1].now)
            all[0].meet(all[1])
            form.title = "Typed"
            try all[0].save(form)
            meetAll(all)
            try expect(all.allSatisfy { $0.item.title == "Typed" && $0.question?.deletedOn.count == 1 && $0.standing(item.id) == .list },"the typed text is gone")
            try expect(all.allSatisfy { $0.photo(photo) == (forGood ? .gone : .list) && $0.question?.goneForGood == (forGood ? [photo] : []) },"wrong about the photo")
        }
    }
    await test("T-100 any order, any grouping and any repetition give the same result") {
        let (all,_,_) = try devices(3)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.photos = [] }; try all[2].save(all[2].item,[sealed(),sealed()])
        all[1].meet(all[2]); all[2].body = try all[2].body.deleting(all[2].item,now:0); try all[1].edit { $0.title = "Two" }
        let bodies = all.map(\.body), news = bodies.map { $0.news(needed:[]).body }
        func line(_ body: VaultBody) -> String { body.news(needed:[]).body.json[["items"]]!.line }
        for order in [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]] {
            let one = news[order[0]].joined(news[order[1]]).joined(news[order[2]])
            let two = news[order[0]].joined(news[order[1]].joined(news[order[2]]))
            try expect(line(one) == line(two) && line(one) == line(news[0].joined(news[1]).joined(news[2])),"the order matters")
            try expect(one.joined(news[order[1]]).joined(one) == one,"once more changes something")
            try expect(one.count == news[order[0]].count,"combining made a change")
        }
    }
    await test("T-100 the words of a text do not depend on the order, also when some devices emptied their Trash") {
        // Two devices change the text apart. Each of them, or a third, changes it again, and only the emptied version of that is left.
        let (all,item,_) = try devices(4)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        let stale = all[0].body.joined(all[1].body)             // a device that has both, and knows of nothing later
        func emptied(_ side: Side1) throws -> VaultBody {
            try side.edit { $0.title = "Later" }
            side.body = try side.body.deletingForGood(side.item,now:side.now)
            return side.body
        }
        let bodies = try [stale,emptied(all[0]),emptied(all[1])].map { $0.news(needed:[]).body }
        func text(_ body: VaultBody) -> [Change] { body.record(item.id)!.text }
        try expect(bodies.dropFirst().allSatisfy { text($0).allSatisfy(\.value.isEmpty) },"nothing was emptied")
        let want = text(bodies[0].joined(bodies[1]).joined(bodies[2]))
        try expect(Set(want.compactMap { $0.value["title"]?.string }) == ["One","Two"],"the last words that anybody has are gone")
        for order in [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]] {
            let one = bodies[order[0]].joined(bodies[order[1]]).joined(bodies[order[2]]), two = bodies[order[0]].joined(bodies[order[1]].joined(bodies[order[2]]))
            try expect(text(one) == want && text(two) == want && text(one.joined(one)) == want && text(one.joined(bodies[order[1]])) == want,"the order matters")
        }
        // An ordinary edit still leaves nothing of what it replaced.
        let (two,_,_) = try devices(2)
        try two[0].edit { $0.title = "New" }; two[1].meet(two[0])
        try expect(two[1].body.items[0].text.count == 1 && two[1].question == nil,"the old words stay")
    }

    // The Trash
    await test("T-129 a deleted item waits 30 days with its photos") {
        let (all,item,photo) = try devices(1), side = all[0]
        side.body = try side.body.deleting(item,now:side.now)
        for (after,there) in [(0,true),(30*day-1,true),(30*day,false)] {
            let body = side.body.settled(now:side.now+after,before:side.body)
            try expect((body.trash.map(\.id) == [item.id]) == there && body.held.contains(photo) == there && body.standing(item.id) == .trash,"after \(after) seconds")
            try expect(body.photosToErase(here:[photo],nil) == (there ? [] : [photo]),"its photo file after \(after) seconds")
            if !there { try expect(!String(decoding:JSONEncoder().encode(body.json),as:UTF8.self).contains("Alder"),"its words are still there") }
        }
    }
    await test("T-130 Put Back returns an item everywhere") {
        let (all,item,photo) = try devices(2)
        all[0].body = try all[0].body.deleting(item,now:all[0].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.body.list.isEmpty },"it was not deleted")
        all[1].body = try all[1].body.puttingBack(item.id,now:all[1].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.item.title == "Alder" && $0.item.photos.map(\.id) == [photo] && $0.question == nil },"it did not come back")
    }
    await test("T-131 a removed photo waits 30 days and can be put back") {
        let (all,_,photo) = try devices(2)
        try all[0].edit { $0.photos = [] }
        meetAll(all)
        try expect(all.allSatisfy { $0.photo(photo) == .trash && $0.body.daysLeft(photo,now:$0.now) == 30 },"it is not in the Trash")
        let late = all[1].body.settled(now:all[1].now+30*day,before:all[1].body)
        try expect(!late.held.contains(photo) && late.list.count == 1,"it stays longer, or its item went too")
        all[1].body = try all[1].body.puttingBack(photo:photo,now:all[1].now)
        meetAll(all)
        try expect(all.allSatisfy { $0.item.photos.map(\.id) == [photo] },"it did not come back")
    }
    await test("T-141 a date that cannot be right counts from now") {
        for wrong in [VaultBody.born-1,0,1_800_000_000+3*day] {
            let (all,item,_) = try devices(1), new = Side1()
            all[0].body = try all[0].body.deleting(item,now:wrong)
            new.meet(all[0])
            try expect(new.body.daysLeft(item.id,now:new.now) == 30,"\(wrong) was believed")
            all[0].body = all[0].body.settled(now:all[0].now,before:all[0].body)
            try expect(all[0].body.trash.count == 1 && all[0].body.daysLeft(item.id,now:all[0].now) == 30,"\(wrong) was believed where it was made")
        }
    }
    await test("T-141 days that are over stay over when the clock is corrected") {
        let (all,item,photo) = try devices(2), side = all[0]
        side.body = try side.body.deleting(item,now:side.now); all[1].meet(side)
        side.now += 33*day; side.body = side.body.settled(now:side.now,before:side.body)
        try expect(side.body.trash.isEmpty && side.body.held.isEmpty,"its own clock does not count")
        side.now -= 33*day
        side.body = try VaultBody(side.body.json).settled(now:side.now,before:side.body)
        side.meet(all[1])
        try expect(side.body.trash.isEmpty && side.body.held.isEmpty && side.body.daysLeft(item.id,now:side.now) == 0,"the days began again, without the picture")
        // Somebody puts the item back: it is here again. A new deletion has 30 days of its own.
        all[1].body = try all[1].body.puttingBack(item.id,now:all[1].now); side.meet(all[1])
        try expect(side.body.list.count == 1 && side.body.held == [photo],"it does not come back")
        all[1].body = try all[1].body.deleting(all[1].item,now:all[1].now); side.meet(all[1])
        try expect(side.body.daysLeft(item.id,now:side.now) == 30 && side.body.held == [photo],"the new deletion has no days of its own")
        // The same when both are news at once.
        let (two,again,_) = try devices(2)
        two[0].body = try two[0].body.deleting(again,now:two[0].now); two[1].meet(two[0])
        two[0].now += 33*day; two[0].body = two[0].body.settled(now:two[0].now,before:two[0].body); two[0].now -= 33*day
        two[1].body = try two[1].body.puttingBack(again.id,now:two[1].now); two[1].body = try two[1].body.deleting(two[1].item,now:two[1].now)
        two[0].meet(two[1])
        try expect(two[0].body.daysLeft(again.id,now:two[0].now) == 30 && two[0].body.trash.count == 1,"a deletion after a Put Back counts as the old one")
    }
    await test("T-109 a removed device that comes back takes a new name and loses nothing") {
        let (all,_,photo) = try devices(2), side = all[0], old = side.body.device, new = try sealed()
        all[1].meet(side); all[1].body = all[1].body.removing(old)
        // It was used meanwhile, and the other device lost its picture.
        try side.save(side.item,[new]); try side.edit { $0.title = "Changed there" }
        let seen = sight([all[1]])
        try expect(side.body.needsNewName(seen,side.body.remembered) && !side.body.mayWrite(seen,side.body.remembered),"it goes on under the old name")
        try expect(!all[1].body.needsNewName(sight([all[1]]),all[1].body.remembered),"the other one takes a new name too")
        side.body = side.body.renamed(UUID(),side.body.remembered).combined(with:seen,now:side.now)
        try expect(!side.body.needsNewName(seen,side.body.remembered) && side.body.mayWrite(seen,side.body.remembered) && side.body.device != old,"it never settles")
        try expect(side.body.photosToSend(here:[photo,new.id],seen) == [photo,new.id],"what it has is not sent")
        all[1].meet(side)
        try expect(all[1].item.title == "Changed there" && all[1].item.photos.count == 2 && all[1].question == nil,"what was changed there is gone")
        // From now on everybody waits for the new name.
        try all[1].edit { $0.photos.removeAll { $0.id == photo } }; all[1].now += 31*day; all[1].body = all[1].body.settled(now:all[1].now,before:all[1].body)
        try expect(all[1].body.photosToErase(here:[photo],sight([all[1]])).isEmpty,"nobody waits for it")
    }
    await test("T-143 a slow clock does not shorten the 30 days of another device") {
        let (all,item,_) = try devices(2)
        all[0].body = try all[0].body.deleting(item,now:all[0].now-13*day)
        all[1].meet(all[0])
        try expect(all[1].body.daysLeft(item.id,now:all[1].now) == 30,"\(all[1].body.daysLeft(item.id,now:all[1].now) ?? -1) days left")
        // A device that never had it counts from the date of the deletion.
        let new = Side1(); new.meet(all[0])
        try expect(new.body.daysLeft(item.id,now:new.now) == 17,"a new device counts from somewhere else")
    }
    await test("T-144 a device that was off for months learns of a deletion") {
        for forGood in [false,true] {
            let (all,item,photo) = try devices(2)
            all[0].body = forGood ? try all[0].body.deletingForGood(item,now:all[0].now) : try all[0].body.deleting(item,now:all[0].now)
            for side in all { side.now += 100*day }
            for _ in 0..<3 { all[0].meet(all[1]); try expect(all[0].body.list.isEmpty && all[0].body.trash.isEmpty && all[0].body.held.isEmpty,"it came back") }
            all[1].meet(all[0])
            try expect(all[1].standing(item.id) == (forGood ? .gone : .trash) && all[1].body.held.contains(photo) == !forGood,"it does not know")
            try expect(forGood || all[1].body.daysLeft(item.id,now:all[1].now) == 30,"its 30 days are cut short")
        }
    }

    // Delete for Good
    await test("T-136 Delete for Good erases the photo files, in its order") {
        let (all,item,photo) = try devices(1), side = all[0]
        side.body = try side.body.deletingForGood(item,now:side.now)
        try expect(side.body.good == [photo] && side.body.held.isEmpty && side.body.own.unclean,"the first step")
        var seen = sight(all,photos:[photo]); seen.devices[side.body.device] = .read(News(body:VaultBody()))
        try expect(side.body.photosToErase(here:[photo],nil).isEmpty && side.body.photosToEraseInCloud(here:[],needed:[],seen).isEmpty,"files went before the copies")
        side.body = side.body.noting { $0.unclean = false }
        try expect(side.body.photosToErase(here:[photo],nil) == [photo],"the file here stays")
        try expect(side.body.photosToEraseInCloud(here:[],needed:[],seen).isEmpty,"erased in iCloud before anybody could know why")
        // Another device's file that cannot be read does not hold it up, nor a daily copy that names it.
        seen = sight(all,photos:[photo]); seen.devices[UUID()] = .broken
        try expect(side.body.photosToEraseInCloud(here:[],needed:[photo],seen) == [photo],"the file in iCloud stays")
    }
    await test("T-137 Delete for Good takes the item out of the copies") {
        let (all,item,photo) = try devices(1), side = all[0]
        try side.save(demoCard("Birch"))
        let daily = side.body.dailyCopy, previous = side.body
        side.body = try side.body.deletingForGood(item,now:side.now)
        for copy in [side.body.cleaned(daily),side.body.cleaned(previous)] {
            try expect(copy.list.map(\.title) == ["Birch"] && !copy.held.contains(photo),"it is still there")
            try expect(!String(decoding:JSONEncoder().encode(copy.json),as:UTF8.self).contains("Alder"),"its words are still there")
        }
    }
    await test("T-137 the copies are looked at in every visit, whatever an older vault says") {
        let (all,item,photo) = try devices(2), side = all[0]
        // Deleted for good and cleaned, as this vault will say again later.
        side.body = try side.body.deletingForGood(item,now:side.now).noting { $0.unclean = false }
        let older = side.body
        // It comes back with a change from the other device, and is in the next daily copy.
        try all[1].edit { $0.title = "Changed" }; try all[1].save(all[1].item,[sealed()])
        side.meet(all[1])
        try side.save(demoCard("Birch"))
        var trashed = demoCard("Cedar"); try side.save(trashed); trashed = side.body.list.first { $0.title == "Cedar" }!
        let copy = side.body.dailyCopy
        try expect(Set(copy.list.map(\.title)) == ["Changed","Birch","Cedar"] && side.body.copiesToClean([1:copy]).isEmpty,"nothing to look at")
        // The older vault is restored, and the other device deletes the item for good. That is no news here.
        all[1].meet(side)
        all[1].body = try all[1].body.deletingForGood(all[1].body.list.first { $0.title == "Changed" }!,now:all[1].now).deleting(trashed,now:all[1].now)
        side.body = older; side.meet(all[1])
        let clean = side.body.noting { $0.unclean = false }.copiesToClean([1:copy,2:older.dailyCopy])
        try expect(Set(clean.keys) == [1] && Set(clean[1]!.list.map(\.title)) == ["Birch","Cedar"],"it stays in the copy, or too much goes")
        try expect(!String(decoding:JSONEncoder().encode(clean[1]!.json),as:UTF8.self).contains("Changed") && !clean[1]!.held.contains(photo),"its words are still there")
        try expect(side.body.copiesToClean(clean).isEmpty,"a clean copy is written again")
    }
    await test("T-137 vault.previous is replaced when it holds what was deleted for good, whatever a note says") {
        let (all,item,photo) = try devices(1), side = all[0], before = side.body
        try expect(!before.replacesPrevious(before) && !before.replacesPrevious(nil),"replaced, and nothing was deleted for good")
        let trashed = try before.deleting(item,now:side.now)
        try expect(!trashed.replacesPrevious(before) && !trashed.replacesPrevious(nil),"the Trash is no reason")
        side.body = try side.body.deletingForGood(item,now:side.now).noting { $0.unclean = false }
        try expect(side.body.replacesPrevious(before) && side.body.replacesPrevious(trashed) && side.body.replacesPrevious(nil),"it stays")
        try expect(!side.body.replacesPrevious(side.body),"the copy of this vault is replaced again and again")
        // One photo alone, and an item that came without photos
        let (one,_,single) = try devices(1), old = one[0].body
        let after = try old.deletingForGood(photo:single,now:one[0].now).noting { $0.unclean = false }
        try expect(after.replacesPrevious(old) && !after.replacesPrevious(after) && single != photo,"the key of a photo stays")
        // A photo that waits to be sealed again is in both.
        let (two,again,_) = try devices(2)
        two[0].body = try two[0].body.deleting(again,now:two[0].now); two[1].meet(two[0])
        two[0].body = try two[0].body.deletingForGood(two[0].body.trash[0],now:two[0].now)
        two[1].body = try two[1].body.puttingBack(again.id,now:two[1].now); two[1].meet(two[0])
        try expect(!two[1].body.awaiting.isEmpty && !two[1].body.replacesPrevious(two[1].body),"it would be replaced in every visit")
    }
    await test("T-138 a change that Delete for Good did not know keeps the item") {
        let (all,item,photo) = try devices(2), new = try sealed()
        all[0].body = try all[0].body.deletingForGood(item,now:all[0].now)
        try all[1].edit { $0.title = "Changed" }; try all[1].save(all[1].item,[new])
        meetAll(all)
        for side in all {
            try expect(side.item.title == "Changed" && side.item.photos.map(\.id) == [new.id] && side.photo(photo) == .gone,"not what should stay")
            try expect(side.question?.goneForGood == [photo] && side.question?.deletedOn == [all[0].body.device],"the question does not say what is gone")
        }
    }
    await test("T-139 Delete for Good goes on where it ended") {
        let (all,item,photo) = try devices(1), side = all[0]
        let saved = try side.body.deletingForGood(item,now:side.now)
        // Only the vault was written. All the rest follows from it.
        let next = try VaultBody(saved.json).settled(now:side.now,before:saved)
        try expect(next.own.unclean && next.good == [photo] && next.noting { $0.unclean = false }.photosToErase(here:[photo],nil) == [photo],"it is forgotten")
    }
    await test("T-140 a photo deleted for good is nowhere sent, fetched or kept") {
        let (all,item,photo) = try devices(2)
        all[0].body = try all[0].body.deletingForGood(item,now:all[0].now)
        all[1].body.own.unsent = [photo]
        all[1].meet(all[0])
        let seen = sight(all)
        for side in all { try expect(side.body.photosToSend(here:[photo],seen).isEmpty && side.body.photosToFetch(here:[]).isEmpty && side.body.held.isEmpty,"it is used") }
        // Also from a copy that still has it.
        let old = try devices(1).0[0].body, (back,missing) = try old.deletingForGood(old.list[0],now:0).bringing(old.items[0],now:0)
        try expect(back.list.map(\.title) == ["Alder"] && back.held.isEmpty && missing.map(\.id) == [old.items[0].photos[0].id],"the copy brought it back, or does not say so")
    }
    await test("T-142 a photo put back apart from Delete for Good stays under a new ID and key") {
        for single in [false,true] {
            let (all,item,photo) = try devices(2)
            if single { try all[0].edit { $0.photos = [] } } else { all[0].body = try all[0].body.deleting(item,now:all[0].now) }
            all[1].meet(all[0])
            all[0].body = single ? try all[0].body.deletingForGood(photo:photo,now:all[0].now) : try all[0].body.deletingForGood(all[0].body.trash[0],now:all[0].now)
            all[1].body = single ? try all[1].body.puttingBack(photo:photo,now:all[1].now) : try all[1].body.puttingBack(item.id,now:all[1].now)
            all[1].meet(all[0])
            let side = all[1]
            try expect(side.body.toSealAgain.map(\.id) == [photo],"it is not sealed again")
            try expect(side.body.noting { $0.unclean = false }.photosToErase(here:[photo],nil).isEmpty,"the old file goes too early")
            let new = try sealed("again"), key = side.body.photo(photo)!.key
            side.body = try side.body.sealedAgain(photo,as:new,now:side.now)
            meetAll(all)
            for side in all {
                try expect(side.item.photos.map(\.id) == [new.id] && side.body.photo(new.id)!.key != key && side.photo(photo) == .gone,"not under a new ID and key")
                try expect(side.body.toSealAgain.isEmpty && side.question?.goneForGood.isEmpty != false,"it goes on")
                try expect(side.body.noting { $0.unclean = false }.photosToErase(here:[photo],nil) == [photo],"the old file stays")
            }
        }
        // Put back, seen by the other device, and then deleted for good: that counts.
        let (all,item,photo) = try devices(2)
        all[1].body = try all[1].body.deleting(item,now:0).puttingBack(item.id,now:0)
        all[0].meet(all[1]); all[0].body = try all[0].body.deletingForGood(all[0].item,now:0); all[1].meet(all[0])
        try expect(all[1].body.toSealAgain.isEmpty && all[1].body.held.isEmpty && all[1].photo(photo) == .gone,"an old Put Back wins")
    }
    // The first device puts the photo back, the third has that and turns the photo around, and the second,
    // which heard of neither, deletes it for good.
    func keptApart() throws -> (put: Side1,good: Side1,kept: Side1,photo: UUID) {
        let (all,_,photo) = try devices(3)
        try all[0].edit { $0.photos = [] }; meetAll(all)
        all[0].body = try all[0].body.puttingBack(photo:photo,now:all[0].now); all[2].meet(all[0])
        try all[2].edit { $0.photos[0].side = .back }
        all[1].body = try all[1].body.deletingForGood(photo:photo,now:all[1].now)
        return (all[0],all[1],all[2],photo)
    }
    func erases(_ side: Side1,_ photo: UUID) -> Bool { side.body.noting { $0.unclean = false }.photosToErase(here:[photo],nil) == [photo] }
    await test("T-142 a device that kept a photo does not erase it when whoever put it back removes it again") {
        for late in [false,true] {
            let (put,good,kept,photo) = try keptApart()
            try put.edit { $0.photos = [] }         // does not know that the third device kept it
            if !late { put.meet(good); try expect(erases(put,photo),"nobody there wants it, and it stays") }
            kept.meet(good)
            try expect(!erases(kept,photo) && kept.body.held == [photo],"it erases a photo that it kept")
            try expect(kept.body.toSealAgain.isEmpty,"it does not wait for the device that put it back")
            kept.body = try VaultBody(kept.body.json); kept.meet(put)
            try expect(!erases(kept,photo) && kept.body.toSealAgain.map(\.id) == [photo],"nobody seals it again")
            let new = try sealed("again")
            kept.body = try kept.body.sealedAgain(photo,as:new,now:kept.now)
            meetAll([put,good,kept])
            for side in [put,good,kept] { try expect(side.item.photos.map(\.id) == [new.id] && side.item.photos[0].side == .back && side.body.held == [new.id] && side.question == nil && erases(side,photo),"it is gone, or the old one stays") }
        }
    }
    await test("T-142 a device that kept a photo leaves it to the one that put it back as long as that one does it") {
        let (put,good,kept,photo) = try keptApart(), new = try sealed("again")
        kept.meet(good,put)
        try expect(!erases(kept,photo) && kept.body.toSealAgain.isEmpty,"it erases it, or does not wait")
        put.meet(good); put.body = try put.body.sealedAgain(photo,as:new,now:put.now); kept.meet(put)
        try expect(erases(kept,photo) && kept.body.awaiting.isEmpty && kept.item.photos.map(\.id) == [new.id],"it waits for good")
    }
    await test("T-142 giving a photo up on one device leaves the copy of another") {
        for knew in [false,true] {
            let (put,good,kept,photo) = try keptApart()
            if knew { put.meet(kept) }
            put.meet(good)
            let seen = sight([put,good])
            try expect(put.body.photosToGiveUp(here:[],seen) == [photo],"nothing to give up")
            put.body = try put.body.givingUp(photo,now:put.now)
            try expect(put.body.photosToGiveUp(here:[],seen).isEmpty && put.body.awaiting.isEmpty,"it gives up again and again")
            kept.meet(good,put); put.meet(kept)
            try expect(put.body.awaiting.isEmpty,"it takes the photo up again")
            try expect(!erases(kept,photo) && kept.body.toSealAgain.map(\.id) == [photo],"the other copy is canceled")
            // Without a picture there either, that is the end of it.
            let last = try VaultBody(kept.body.json).givingUp(photo,now:kept.now)
            try expect(last.awaiting.isEmpty && last.held.isEmpty && last.joined(put.body).awaiting.isEmpty,"it never ends")
        }
        // It kept the photo a second time before it gave up, so the first Put Back is not in its vault anymore.
        let (put,good,kept,photo) = try keptApart(), item = put.item
        put.body = try put.body.deleting(item,now:put.now).puttingBack(item.id,now:put.now)
        put.meet(good)
        try expect(put.body.toSealAgain.map(\.id) == [photo],"the second Put Back does not count")
        put.body = try put.body.givingUp(photo,now:put.now)
        for first in [put,good] { kept.meet(first) }
        meetAll([put,good,kept])
        try expect(!erases(kept,photo) && kept.body.toSealAgain.map(\.id) == [photo] && put.body.awaiting.isEmpty,"giving up counts as knowing of the first Put Back")
    }
    await test("T-142 a photo sealed again on two devices raises the question, and loses nothing") {
        let (put,good,kept,photo) = try keptApart(), one = try sealed("one"), two = try sealed("two")
        // The device that put it back was removed in Settings, and is used all the same.
        kept.body = kept.body.removing(put.body.device); kept.meet(good); put.meet(good)
        try expect(kept.body.toSealAgain.map(\.id) == [photo] && put.body.toSealAgain.map(\.id) == [photo],"not sealed on both")
        put.body = try put.body.sealedAgain(photo,as:one,now:put.now); kept.body = try kept.body.sealedAgain(photo,as:two,now:kept.now)
        put.body.items[0].answered = [[photo,UUID()]]       // an old choice, about the photo and another one
        let all = [put,good,kept]
        meetAll(all)
        try expect(same(all) && all.allSatisfy { Set($0.question?.photos.map(\.info.id) ?? []) == [one.id,two.id] && $0.body.held == [one.id,two.id] },"a copy is lost, or nobody is asked")
        // Both can stay. Then nobody asks again, also when one of them is sealed again once more.
        let both = try good.body.choosing(good.question!,text:nil,photos:[one.id,two.id],now:good.now)
        try expect(both.items[0].question == nil && both.list[0].photos.count == 2,"keeping both is no answer")
        good.body = try good.body.choosing(good.question!,text:nil,photos:[two.id],now:good.now)
        meetAll(all)
        try expect(all.allSatisfy { $0.question == nil && $0.item.photos.map(\.id) == [two.id] && $0.photo(one.id) == .trash },"the choice does not count")
    }
    await test("T-142 a Delete for Good that knew of the Put Back still wins over a device that kept the photo") {
        let (put,_,kept,photo) = try keptApart()
        put.body = try put.body.deletingForGood(photo:photo,now:put.now)
        kept.meet(put)
        try expect(erases(kept,photo) && kept.body.held.isEmpty && kept.photo(photo) == .gone,"it comes back")
    }
    await test("T-142 an import brings a photo that was deleted for good back under a new ID and key") {
        let (all,item,photo) = try devices(1), side = all[0], export = side.body.items[0], new = try sealed()
        side.body = try side.body.deletingForGood(item,now:0)
        let (body,missing) = side.body.bringing(export,renewed:[photo:new],now:0)
        try expect(missing.isEmpty && body.list[0].photos.map(\.id) == [new.id] && body.own.unsent == [new.id],"it did not come back")
        try expect(body.bringing(export,now:0).body == body,"an item that is here was changed")
    }

    // What later code carries out
    await test("T-99 a photo is sent again only when that is safe") {
        let (all,_,photo) = try devices(2), side = all[1]
        func sent(_ change: (inout Sight) -> Void) -> Bool { var seen = sight(all); change(&seen); return side.body.photosToSend(here:[photo],seen) == [photo] }
        try expect(sent { _ in },"not sent again")
        try expect(!sent { $0.photos = [photo] } && !sent { $0.complete = false } && !sent { $0.devices[UUID()] = .waiting } && !sent { $0.devices[UUID()] = .broken },"sent without knowing enough")
        try all[0].edit { $0.title = "News" }
        try expect(!sent { _ in },"sent before the news was combined")
    }
    await test("T-102 a photo that was never sent needs nobody's file") {
        let (all,_,photo) = try devices(2), side = all[0]
        let seen = Sight(account:home,complete:false,devices:[UUID():.broken],photos:[])
        try expect(side.body.photosToSend(here:[photo],seen) == [photo] && side.body.photosToSend(here:[],seen).isEmpty,"it waits")
        side.body = side.body.noting { $0.unsent = [] }
        try expect(side.body.photosToSend(here:[photo],seen).isEmpty,"it is sent again and again")
    }
    await test("T-98 a damaged photo is compared by whoever has it") {
        let (all,_,photo) = try devices(2)
        all[1].body = all[1].body.noting { $0.damaged = [photo] }
        let seen = sight(all,photos:[photo])
        try expect(all[0].body.photosToCompare(here:[photo],seen) == [photo] && all[0].body.photosToCompare(here:[],seen).isEmpty,"nobody looks")
    }
    await test("T-103 a device never writes over a file that knows more") {
        let (all,_,_) = try devices(2), side = all[0], old = side.body
        func may(_ file: Sight.File?,_ body: VaultBody,_ remembered: KeychainNote?) -> Bool { body.mayWrite(Sight(account:home,complete:true,devices:file.map { [body.device:$0] } ?? [:]),remembered) }
        try expect(may(nil,old,old.remembered) && may(.read(old.news(needed:[])),old,old.remembered),"it never writes")
        try all[1].edit { $0.title = "News" }; side.meet(all[1])
        try expect(!may(.read(side.body.news(needed:[])),old,old.remembered),"news from another device would be lost")
        try expect(!may(.waiting,old,old.remembered) && !may(.newer,old,old.remembered),"it writes over what it cannot read")
        // Damaged for good: nobody can read it, so it knows nothing more, unless this vault is an older one.
        try side.edit { $0.title = "Mine" }
        try expect(may(.broken,side.body,side.body.remembered) && !may(.broken,old,side.body.remembered) && !may(.broken,old,nil),"wrong about a broken file")
        try expect(!old.mayWrite(Sight(account:home,complete:false),old.remembered),"it writes before the list is complete")
    }
    await test("T-107 an older vault takes a new name before its next change") {
        let (all,_,_) = try devices(2), side = all[0], old = side.body
        try side.edit { $0.title = "Lost" }; all[1].meet(side)
        let remembered = side.body.remembered
        try expect(!side.body.needsNewName(sight(all),remembered) && old.needsNewName(nil,remembered) && old.needsNewName(sight(all),nil),"it does not notice")
        side.body = old.renamed(UUID(),remembered)
        try expect(!side.body.needsNewName(sight(all),remembered),"it takes one name after the other")
        try side.edit { $0.title = "After" }
        meetAll(all)
        try expect(all.allSatisfy { Set($0.question?.texts.map(\.item.title) ?? []) == ["Lost","After"] },"the edit was taken for an old one")
        // The old file goes when everything in it is in the new one.
        var seen = sight(all)
        seen.devices[old.device] = .read(News(body:old.news(needed:[]).body))
        try expect(side.body.earlierToRemove(seen) == [old.device],"the old file stays")
        seen.devices[side.body.device] = nil
        try expect(side.body.earlierToRemove(seen).isEmpty,"the old file goes before the new one is there")
    }
    await test("T-133 after 30 days a photo goes from iCloud when nobody needs it") {
        let (all,_,photo) = try devices(2)
        try all[0].edit { $0.photos = [] }; all[1].meet(all[0])
        all[0].now += 31*day; all[0].body = all[0].body.settled(now:all[0].now,before:all[0].body)
        func erased(_ needed: Set<UUID> = [],_ change: (inout Sight) -> Void = { _ in }) -> Bool {
            var seen = sight(all,photos:[photo]); change(&seen); return all[0].body.photosToEraseInCloud(here:[],needed:needed,seen) == [photo]
        }
        try expect(!erased(),"another device still has it in its Trash")
        all[1].now += 31*day; all[1].body = all[1].body.settled(now:all[1].now,before:all[1].body)
        try expect(erased(),"it stays for good")
        try expect(!erased([photo]) && !erased { $0.devices[all[1].body.device] = .read(all[1].body.news(needed:[photo])) },"a daily copy needs it")
        // What cannot be read may still have it, see T-134.
        for file in [Sight.File.waiting,.broken,.newer] { try expect(!erased { $0.devices[UUID()] = file },"erased although a file could not be read") }
        try expect(!erased { $0.complete = false } && !erased { $0.devices[all[0].body.device] = nil },"erased without seeing everything")
    }
    await test("T-101 the last picture stays until the days are over on every device") {
        let (all,_,photo) = try devices(2), (here,there) = (all[0],all[1]), early = there.body
        try here.edit { $0.photos = [] }
        func missing(_ body: VaultBody) -> Sight.File { .read(body.news(needed:[],here:[])) }
        let before = there.body
        here.now += 31*day; here.body = here.body.settled(now:here.now,before:here.body)
        func erased(_ file: Sight.File,listed: Bool = true) -> Bool {
            var seen = sight([here],photos:listed ? [photo] : []); seen.devices[there.body.device] = file
            return here.body.photosToErase(here:[photo],seen) == [photo]
        }
        // That iCloud lists the photo is not enough: the list can be old and the file damaged.
        try expect(!erased(missing(before)) && !erased(missing(before),listed:false),"a device that has not heard of the deletion does not have the picture")
        try expect(!erased(.read(before.news(needed:[]))),"its answer is to nothing it knew of")
        there.meet(here)
        try expect(!erased(missing(there.body)),"a device that still needs it does not have the picture")
        try expect(!erased(.read(there.body.news(needed:[]))),"erased because the other device has it, although the days are not over there")
        there.now += 31*day; there.body = there.body.settled(now:there.now,before:there.body)
        try expect(erased(missing(there.body)),"the days are over everywhere, and it stays")
        for file in [Sight.File.waiting,.broken,.newer] { try expect(!erased(file),"erased although a file could not be read") }
        try expect(early.news(needed:[],here:[]).missing == [photo] && early.news(needed:[],here:[photo]).missing.isEmpty,"it does not say what it misses")
    }
    await test("T-101 two devices do not both erase a picture because an old file says that the other has it") {
        let (all,item,photo) = try devices(3), (zero,one,lost) = (all[0],all[1],all[2])
        var files: [UUID:Set<UUID>] = [zero.body.device:[photo],one.body.device:[photo]]
        func news(_ side: Side1) -> Sight.File { .read(side.body.news(needed:[],here:files[side.body.device]!)) }
        // What the app does at the end of a visit. `file` is the other device's file as iCloud shows it, and the list is complete.
        func erase(_ side: Side1,_ other: Side1,_ file: Sight.File) {
            let seen = Sight(account:home,complete:true,devices:[side.body.device:news(side),other.body.device:file],photos:[photo])
            files[side.body.device]!.subtract(side.body.photosToErase(here:files[side.body.device]!,seen))
        }
        func later(_ side: Side1) { side.now += 31*day; side.body = side.body.settled(now:side.now,before:side.body) }
        // A device deletes the item and is lost. The other two have heard of it, and one of them has a form open.
        var form = one.item
        lost.body = try lost.body.deleting(item,now:lost.now); zero.meet(lost); one.meet(lost,zero); zero.meet(one)
        for side in [zero,one] { side.body = side.body.removing(lost.body.device) }
        let (oldOne,oldZero) = (news(one),news(zero)), oldBody = zero.body
        // The days are over there. The other device still has its picture, and says so.
        later(one); erase(one,zero,oldZero)
        // The form brings the item back, and the old file of the other device the key of its photo. Then it is deleted again.
        form.title = "Typed"; try one.save(form)
        one.body = try one.body.deleting(one.item,now:one.now).combined(with:[oldBody.news(needed:[]).body],now:one.now)
        try expect(one.body.held == [photo] && one.body.trash.count == 1,"nothing is wanted there")
        // Now the days are over on the first device. iCloud still shows it the old file of the other one.
        later(zero); erase(zero,one,oldOne)
        try expect(!files.values.allSatisfy(\.isEmpty),"the last picture is gone, and a device still wants it")
        try expect(files[one.body.device] == [photo],"the device that wants it has lost its picture")
        // When both know of everything and the days are over on both, it goes from both.
        zero.meet(one); one.meet(zero); later(one); later(zero)
        erase(one,zero,news(zero)); erase(zero,one,news(one))
        try expect(files.values.allSatisfy(\.isEmpty),"it stays for good")
        // With iCloud off there is nobody to wait for.
        let alone = try devices(1), side = alone.0[0]
        side.body = try side.body.deleting(alone.1,now:side.now); later(side)
        try expect(side.body.photosToErase(here:[alone.2],nil) == [alone.2],"it waits with iCloud off")
    }
    await test("T-106 another Apple Account: nothing happens before the person decides") {
        let (all,_,photo) = try devices(2), side = all[0]
        try all[1].edit { $0.title = "News" }
        var seen = Sight(account:other,complete:true,devices:[all[1].body.device:.read(News(body:all[1].body.news(needed:[]).body,damaged:[photo]))],photos:[photo])
        func quiet(_ body: VaultBody) -> Bool {
            body.combined(with:seen,now:side.now) == body && !body.mayWrite(seen,body.remembered) && !body.belongs(to:other)
                && body.photosToSend(here:body.held,seen).isEmpty && body.photosToCompare(here:body.held,seen).isEmpty && body.photosToGiveUp(here:[],seen).isEmpty
                && body.photosToErase(here:[photo],seen).isEmpty && body.photosToEraseInCloud(here:[photo],needed:[],seen).isEmpty && body.earlierToRemove(seen).isEmpty
        }
        try expect(quiet(side.body) && quiet(VaultBody()),"something happens")
        let gone = try side.body.deletingForGood(side.item,now:side.now).noting { $0.unclean = false }
        seen.devices[gone.device] = .read(gone.news(needed:[]))
        try expect(quiet(gone) && gone.photosToErase(here:[photo],nil) == [photo],"a photo is erased")
        // The person chose it: everything that is here goes there, whoever else cannot be read.
        let sent = side.body.noting { $0.unsent = [] }, moved = sent.connected(to:other,here:[photo])
        seen = Sight(account:other,complete:true,devices:[UUID():.broken],photos:[])
        try expect(sent.photosToSend(here:[photo],seen).isEmpty && moved.photosToSend(here:[photo],seen) == [photo] && moved.mayWrite(seen,moved.remembered),"it is not sent")
        try expect(moved.connected(to:other,here:[]) == moved && !moved.belongs(to:home) && moved.items == sent.items,"more changed than the account")
        try expect(try VaultBody(moved.json) == moved,"the account is not saved")
    }
    await test("T-134 no photo file is erased while a device file could not be read") {
        let (all,_,photo) = try devices(2)
        try all[0].edit { $0.photos = [] }; all[1].meet(all[0]); all[0].meet(all[1])
        for side in all { side.now += 31*day; side.body = side.body.settled(now:side.now,before:side.body) }
        func erased(_ change: (inout Sight) -> Void = { _ in }) -> Bool {
            var seen = sight(all,photos:[photo]); change(&seen)
            return !all[0].body.photosToEraseInCloud(here:[photo],needed:[],seen).isEmpty || !all[0].body.photosToErase(here:[photo],seen).isEmpty
        }
        try expect(erased(),"it is never erased, so this says nothing")
        for file in [Sight.File.waiting,.broken,.newer] {
            try expect(!erased { $0.devices[UUID()] = file } && !erased { $0.devices[all[1].body.device] = file },"erased although \(file) could not be read")
        }
        try expect(!erased { $0.devices[all[1].body.device] = nil } && !erased { $0.complete = false },"erased although a device has no file, or the list is not complete")
    }
    await test("T-135 nothing is erased because nothing names it") {
        let (all,_,photo) = try devices(1), seen = sight(all,photos:[photo,UUID()])
        try expect(all[0].body.photosToErase(here:[photo,UUID()],nil).isEmpty && all[0].body.photosToEraseInCloud(here:[],needed:[],seen).isEmpty,"a file went without a deletion")
    }
    await test("T-27 the new parts of the vault and the file for iCloud are saved and read") {
        let (all,item,photo) = try devices(2)
        try all[0].edit { $0.title = "One" }; try all[1].edit { $0.title = "Two" }
        meetAll(all)
        try all[0].edit { $0.title = "Three" }          // has `left`
        all[0].body = try all[0].body.saving(demoCard("Birch"),adding:[(sealed(),CleanPicture(jpeg:Data(),width:1,height:1),.back)],now:0)
        all[0].body = try all[0].body.deletingForGood(all[0].body.list.first { $0.title == "Birch" }!,now:0).noting { $0.damaged = [photo]; $0.earlier = [UUID()] }
        func again(_ json: JSON) throws -> JSON { try JSONDecoder().decode(JSON.self,from:JSONEncoder().encode(json)) }
        try expect(all[0].body.items[0].text.contains { !$0.left.isEmpty } && all[0].body.standing(item.id) == .list,"nothing to look at")
        try expect(try VaultBody(again(all[0].body.json)) == all[0].body,"the vault is another one")
        let news = all[0].body.news(needed:[photo])
        try expect(try News(again(news.json)) == news && news.json.fields?["own"] == nil,"the file is another one")
    }
} }
private extension VaultBody { func standing(_ id: UUID) -> Standing? { record(id)?.standing } }
private extension Item { subscript(_ field: Field) -> String? { fields[field] } }
