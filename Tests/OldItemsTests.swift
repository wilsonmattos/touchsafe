import CryptoKit
import Foundation

// Items that come back: with an old Recovery Key (Get My Items, Core/OldItems.swift) and from a daily backup, what happens to
// them once this device is together with the others again, and the pictures and files that come along. T-730 to T-743 are
// about the same in ReplacedKeyTests.swift.

private func photo(_ side: Side = .front) -> VaultBody.Adding { (SealedPhoto(id:UUID(),key:Data(repeating:7,count:32),file:Data(count:100)),CleanPicture(jpeg:Data(),width:3,height:2),side) }
private func item(_ body: VaultBody,_ title: String) throws -> Item {
    guard let found = body.list.first(where:{ $0.title == title }) else { throw Failed(message:"\(title) is not in the list") }
    return found
}
private func device(_ others: VaultBody...) -> VaultBody { VaultBody(device:UUID()).combined(with:others,now:1) }
private func noted(_ body: VaultBody,_ title: String,_ words: String,adding: [VaultBody.Adding] = [],now: Int = 5) throws -> VaultBody {
    var one = try item(body,title); one.fields[.notes] = words; return try body.saving(one,adding:adding,now:now)
}
private func without(_ body: VaultBody,_ title: String,_ photo: UUID,now: Int = 5) throws -> VaultBody {
    var one = try item(body,title); one.photos.removeAll { $0.id == photo }; return try body.saving(one,adding:[],now:now)
}
private func gone(_ body: VaultBody,_ title: String,now: Int = 5) throws -> VaultBody {
    let next = try body.deleting(item(body,title),now:now); return try next.deletingForGood(next.trash.first { $0.title == title }!,now:now)
}
// What a person can see of an item, for a comparison of two vaults. nil: nothing is left of it.
private func seen(_ body: VaultBody,_ id: UUID) -> String {
    guard let record = body.record(id) else { return "nothing" }
    let words = Set(record.words.map { $0.value["fields"]?.fields?["notes"]?.string ?? "" }).sorted()
    return "\(record.standing) \(words) \(record.here.map { "\($0.id) \($0.shown.side)" }.sorted()) asks \(record.question != nil)"
}

private func files(_ sky: Sky) throws -> [String:Data] {
    var all: [String:Data] = [:]
    for name in sky.names() {
        var folder: ObjCBool = false
        let url = sky.url.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath:url.path,isDirectory:&folder), !folder.boolValue { all[name] = try Data(contentsOf:url) }
    }
    return all
}
private func settle(_ all: [Gear],_ rounds: Int = 4) async { for _ in 0..<rounds { for each in all { await each.sync() } } }
private func listed() async throws { try await Task.sleep(for:.milliseconds(60)) }
private func offered(_ gear: Gear,_ password: String) async throws -> OldKey {
    do { _ = try await gear.box.join(password:password,nil) } catch let old as OldKey { return old }
    throw Failed(message:"Get My Items is not offered")
}
// A and B have K0, each with an item and a picture. B stays off, so its file keeps K0, and A changes the key to K1.
private func left(_ k0: CloudSecret,_ before: (_ a: Gear,_ b: Gear) async throws -> Void = { _,_ in }) async throws -> (sky: Sky,a: Gear,b: Gear,k1: CloudSecret) {
    let sky = try Sky(), a = try Gear(sky), b = try Gear(sky)
    for (each,title) in [(a,"Alder"),(b,"Birch")] { try await each.open(); _ = try await each.visit.connect(k0); _ = try await each.visit.save(demoCard(title),adding:[demoPhoto(title)]) }
    await settle([a,b]); try await before(a,b); await settle([a,b])
    let k1 = try await a.box.newKey(); try await a.visit.changeKey(k1); await settle([a],3); try await listed()
    return (sky,a,b,k1)
}
// A clock on which every look is three seconds later
private final class Steps: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> TimeInterval { lock.withLock { n += 1; return TimeInterval(n*3) } }
    var now: TimeInterval { lock.withLock { TimeInterval(n*3) } }
}
private func damaged(_ data: Data) -> Data { var data = data; data[data.count-5] ^= 1; return data }

enum OldItemsTests { @MainActor static func run() async {
    let k0 = try! CloudFile.new()

    await test("T-760 a device file at the top that never comes holds nobody up: once its time is up the question of Get My Items says Go On Without It, that brings the items, and the result says that one file is missing") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        // The note about the key never came either, or the key would connect, see T-755.
        let (sky,a,_,_) = try await left(k0); sky.late = [try a.name,CloudName.keyNote(k0.salt)]; try await listed()
        let x = try Gear(sky); try await x.open()
        let model = AppModel(Services(vault:x.service,pictures:ImagePictureCleaner(),cloud:x.box))
        func until(_ what: String,_ ok: () -> Bool) async throws { for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
        await model.start(); model.moved(to:.active); await model.takeStep(); try await until("open") { model.isOpen }
        model.desk.page = .connect; await model.connect(password:k0.password)
        try expect(model.desk.question?.go == "Go On Without It" && model.desk.question?.stay == "Cancel","the question: \(model.desk.question?.go ?? model.desk.problem ?? "none")")
        await model.answerCloud()
        try expect(model.items.map(\.title).sorted() == ["Alder","Birch"] && model.desk.question == nil && !model.desk.status.on,"\(model.items.map(\.title)), \(model.desk.problem ?? "")")
        try expect(model.notice?.text.contains("iCloud has not brought the file of 1 device.") == true,model.notice?.text ?? "nothing is said")
    }

    await test("T-761 after Get My Items a question comes only when both sides changed the same item, whatever else the old file holds: an item in its Trash, a removed picture, a picture that never comes, an item here with other words") {
        for beside in ["nothing","an item in the Trash","an item deleted for good","a removed picture","a removed picture that is nowhere","a picture that is nowhere","other words of an item here"] {
            // A made Y with two pictures, one after the other. B edited it, and only B's file opens with the old key.
            let p = photo(), q = photo(.back), r = photo(.other), start = try device().saving(demoCard("X"),adding:[],now:1)
            var a = try device(start).saving(demoCard("Y"),adding:[p],now:1); a = try a.saving(item(a,"Y"),adding:[q],now:2)
            var b = try noted(device(a),"Y","as it came",now:2); let c = device(start)
            switch beside {
            case "an item in the Trash": b = try b.saving(demoCard("T"),adding:[],now:3); b = try b.deleting(item(b,"T"),now:3)
            case "an item deleted for good": b = try b.saving(demoCard("T"),adding:[],now:3); b = try gone(b,"T",now:3)
            case "a removed picture", "a removed picture that is nowhere": b = try b.saving(item(b,"Y"),adding:[r],now:3); b = try without(b,"Y",r.photo.id,now:VaultBody.born)
            case "a picture that is nowhere": b = try b.saving(item(b,"Y"),adding:[r],now:3)
            case "other words of an item here": b = try noted(b,"X","written on B",now:3)
            default: break
            }
            b = try noted(b,"Y","the last words",now:4)
            let now = VaultBody.born+100, here = Set([p.photo.id,q.photo.id]+(beside == "a removed picture" ? [r.photo.id] : [])), id = try item(b,"Y").id
            let (got,said,_) = c.gaining(b,here:here,now:now)
            try expect(said.items == ["Y"] && seen(got,id).contains("the last words") && seen(got,id).hasSuffix("asks false"),"\(beside): \(seen(got,id))")
            // What one side can do with it. A picture that never came, in the item or in its Trash, is one that nobody here saw, so
            // there a deletion here asks.
            let changes: [(name: String,change: (VaultBody) throws -> VaultBody)] = [
                ("nothing",{ $0 }),("an edit",{ try noted($0,"Y","edited",now:now) }),("another edit",{ try noted(noted($0,"Y","once",now:now),"Y","twice",now:now) }),
                ("a picture more",{ try $0.saving(item($0,"Y"),adding:[photo(.other)],now:now) }),("a picture less",{ try without($0,"Y",p.photo.id,now:now) }),
                ("another side",{ var one = try item($0,"Y"); one.photos[0].side = .other; return try $0.saving(one,adding:[],now:now) }),
                ("a deletion",{ try $0.deleting(item($0,"Y"),now:now) }),("a deletion and back",{ try $0.deleting(item($0,"Y"),now:now).puttingBack(id,now:now) }),("a deletion for good",{ try gone($0,"Y",now:now) })]
            for (name,change) in changes {
                let unseen = beside.hasSuffix("is nowhere"), deletes = name == "a deletion" || name == "a deletion for good"
                // Changed here only, then together with the others: it is as if it had been changed on B.
                let mine = try change(got)
                for others in [[b],[a,b],[b,a]] {
                    let met = mine.combined(with:others,now:now)
                    if unseen, deletes { try expect(met.record(id)!.standing == .list && met.held.contains(r.photo.id) && met.record(id)!.question != nil,"\(beside), \(name) here: a picture that nobody here saw went along: \(seen(met,id))"); continue }
                    let want = seen(mine,id), is_ = seen(met,id)
                    // Nor was the picture added here made knowing of that one, as with any two pictures that were added apart.
                    if beside == "a picture that is nowhere" { try expect(is_.hasSuffix("asks \(name == "a picture more")") && met.held.contains(r.photo.id),"\(beside), \(name) here only: \(is_)"); continue }
                    try expect(is_ == want,"\(beside), \(name) here only: \(is_), and it was \(want)")
                }
                // Changed there only: that wins, also a deletion for good, and the same on each device whatever the order.
                let theirs = try change(b), want = seen(theirs,id)
                for met in [got.combined(with:[theirs],now:now),got.combined(with:[a,theirs],now:now),got.combined(with:[theirs,b],now:now)] {
                    try expect(seen(met,id) == want,"\(beside), \(name) there only: \(seen(met,id)), and there it is \(want)")
                    let back = theirs.combined(with:[met.settledIn],now:now); try expect(seen(back,id) == want,"\(beside), \(name) there only, back on that device: \(seen(back,id)), and it was \(want)")
                }
                // Both changed it, each in its own way: nobody loses anything without a question.
                for (other,second) in changes where name != "nothing" && other == "an edit" && name.contains("deletion") && name != "a deletion and back" {
                    let met = try second(got).combined(with:[theirs],now:now); try expect(met.record(id)!.standing == .list && met.record(id)!.question != nil && seen(met,id).contains("edited"),"\(beside), \(name) there and \(other) here: \(seen(met,id))")
                }
            }
            let met = try noted(got,"Y","mine",now:now).combined(with:[noted(b,"Y","theirs",now:now)],now:now); try expect(try item(met,"Y").question?.texts.count == 2,"\(beside): two edits: \(seen(met,id))")
        }
    }

    await test("T-762 a copy that came with an old key is known by its marks to nobody: it gives way to the item it is a copy of, two of them stay one, a second Get My Items brings nothing twice, and what is sent holds no word of it") {
        // T in the Trash of the old file, so nothing keeps its marks.
        var b = try device().saving(demoCard("Y"),adding:[photo()],now:1); b = try b.saving(demoCard("T"),adding:[],now:1); b = try b.deleting(item(b,"T"),now:1)
        let here = b.held, id = try item(b,"Y").id
        let one = device().gaining(b,here:here,now:2).body, two = device().gaining(b,here:here,now:2).body
        try expect(!one.seen.keys.contains(b.device) && one.record(id)!.marks.allSatisfy(one.seen.covers),"it claims to know what it did not get, or has a mark that it does not know")
        try expect(one.record(id)!.text[0].copies == Set(b.record(id)!.text.map(\.mark)),"it does not say what it is a copy of")
        let read = try VaultBody(one.json); try expect(read == one,"it is another one after it was written and read")
        for (x,y) in [(one,two),(two,one)] {
            let both = x.combined(with:[y],now:3); try expect(both.list.filter { $0.title == "Y" }.count == 1 && both.list[0].question == nil && seen(both,id) == seen(b,id),"two copies: \(seen(both,id))")
            let all = x.combined(with:[y,b],now:3); try expect(all.record(id) == b.record(id),"the item itself does not win over its copies")
            let edited = try noted(x,"Y","mine",now:3).combined(with:[y],now:3); try expect(seen(edited,id).contains("[\"mine\"]") && seen(edited,id).hasSuffix("asks false"),"an edit beside another copy: \(seen(edited,id))")
        }
        // Again with the same key: also words that were replaced here do not come into the Trash.
        for x in [one,try noted(one,"Y","mine",now:3)] { let (again,said,_) = x.gaining(b,here:here,now:4); try expect(again == x && said.items.isEmpty && said.aside.isEmpty,"a second time: \(said)") }
        // From the file of a device that had it as a copy
        let third = try device().gaining(one,here:here,now:4).body.combined(with:[noted(b,"Y","since",now:4)],now:5)
        try expect(seen(third,id).contains("[\"since\"]") && seen(third,id).hasSuffix("asks false"),"a copy of a copy: \(seen(third,id))")
        let plain = one.settledIn; try expect(!plain.json.line.contains("copies") && seen(plain,id) == seen(one,id) && one.json.line.contains("copies"),"what is sent still says it")
        let export = ExportJob(one,in:VaultFolder(url:try scratchFolder())).records; try expect(export.count == 1 && !export[0].json.line.contains("copies"),"an exported file says it")
    }

    await test("T-763 the whole way: an old key gives an item beside one in the Trash, and connecting with the newer key later asks nothing about an item edited, deleted or left alone here; one that was deleted for good there goes here too, and no file in iCloud speaks of copies") {
        for what in ["edited","deleted","left alone","deleted for good there"] {
            let (sky,a,_,k1) = try await left(k0) { a,b in
                _ = try await b.visit.save(demoCard("Trashed"),adding:[]); let all = await b.visit.items(); _ = try await b.visit.change(.delete(all.first { $0.title == "Trashed" }!))
                _ = try await b.visit.save(all.first { $0.title == "Birch" }!,adding:[demoPhoto("later",.back)])
            }
            func birch(_ gear: Gear) async -> Item? { await gear.visit.items().first { $0.title == "Birch" } }
            if what == "deleted for good there" { _ = try await a.visit.change(.delete(birch(a)!)); let thing = await a.visit.trash().things.first { $0.item.title == "Birch" }!; _ = try await a.visit.change(.forGood(thing)); await settle([a],2); try await listed() }
            // Delete for Good took its pictures from iCloud, so the person goes on without them.
            let x = try Gear(sky); try await x.open(); let said = try await x.visit.oldItems(offered(x,k0.password),without:what == "deleted for good there",while:StepPass())
            try expect(said.items.sorted() == ["Alder","Birch"] && said.missing.count == (what == "deleted for good there" ? 2 : 0),"\(what): \(said)")
            if what == "edited" { var one = await birch(x)!; one.fields[.notes] = "changed on X"; _ = try await x.visit.save(one,adding:[]) }
            if what == "deleted" { _ = try await x.visit.change(.delete(birch(x)!)) }
            _ = try await x.visit.connect(try await x.box.join(password:k1.password,nil)); await settle([x,a],3)
            for each in [x,a] {
                let items = await each.visit.items(), found = items.first { $0.title == "Birch" }
                try expect(items.allSatisfy { $0.question == nil },"\(what): it asks about \(items.filter { $0.question != nil }.map(\.title))")
                try expect((found == nil) == what.hasPrefix("deleted") && (what != "edited" || found?.fields[.notes] == "changed on X") && (found?.photos.count ?? 2) == 2,"\(what): \(items.map(\.title)), \(found?.fields[.notes] ?? "")")
            }
            for (name,data) in try files(sky) where CloudName.device(in:name) != nil { if case .json(let json) = CloudFile.open(data,key:k1.key) { try expect(!json.line.contains("copies"),"\(what): a file in iCloud speaks of copies") } }
        }
    }

    // A picture of an item of A, that A deleted, with a daily backup that has the item. The file here is gone.
    @MainActor func backedUp(_ pictures: Int = 1) async throws -> (sky: Sky,a: Gear,item: Item,copy: DailyCopy,ids: [UUID],data: [UUID:Data]) {
        let sky = try Sky(), a = try Gear(sky); try await a.open(); _ = try await a.visit.connect(k0)
        _ = try await a.visit.save(demoCard("Alder"),adding:(0..<pictures).map { demoPhoto("Alder \($0)") }); await settle([a],2)
        let item = await a.visit.items()[0], ids = item.photos.map(\.id); var data: [UUID:Data] = [:]; for id in ids { data[id] = try Data(contentsOf:sky.url.appendingPathComponent(CloudName.photo(id))) }
        a.device.now += 86_400; _ = try await a.visit.change(.delete(item)); await a.sync(); guard let copy = await a.visit.copies().last else { throw Failed(message:"no daily backup") }
        return (sky,a,item,copy,ids,data)
    }

    await test("T-764 iCloud's double of a picture, such as its ID and a 2, is used when the picture in its place is damaged: with an old key, from a daily backup, and in an ordinary visit, which also puts the good one in its place") {
        func spoil(_ sky: Sky,_ id: UUID) throws { let place = sky.url.appendingPathComponent(CloudName.photo(id)), good = try Data(contentsOf:place); try good.write(to:sky.url.appendingPathComponent(CloudName.photo(id)+" 2")); try damaged(good).write(to:place) }
        let (sky,a,_,k1) = try await left(k0); for id in sky.photos() { try spoil(sky,id) }; try await listed()
        let x = try Gear(sky); try await x.open(); let said = try await x.visit.oldItems(offered(x,k0.password),without:false,while:StepPass()); try expect(said.pictures == 2 && said.missing.isEmpty,"with an old key: \(said)")
        for each in await x.visit.items() { for photo in each.photos { _ = try await x.visit.photo(photo.id) } }
        let (sky2,b,item,copy,ids,_) = try await backedUp(); try spoil(sky2,ids[0]); b.device.folder.erase(ids[0]); try await listed()
        _ = try await b.visit.bring(item.id,from:copy); _ = try await b.visit.photo(ids[0])
        // A new device in the iCloud of A
        let y = try Gear(sky); try await y.open(); _ = try await y.visit.connect(k1); await y.sync()
        try expect(y.ids == sky.photos() && y.ids.count == 2,"in a visit \(y.ids.count) of 2 came"); try expect(try y.device.saved().own.damaged.isEmpty,"it still says that they are damaged")
        for id in y.ids { try expect(try Data(contentsOf:sky.url.appendingPathComponent(CloudName.photo(id))) == Data(contentsOf:y.device.folder.photo(id)),"the damaged one is still in its place") }
        // Only the double is there.
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.photo(y.ids.first!))); try await listed()
        let z = try Gear(sky); try await z.open(); _ = try await z.visit.connect(k1); await z.sync(); try expect(z.ids.count == 2,"only a double is there: \(z.ids.count) of 2 came"); _ = a
    }

    await test("T-765 a damaged picture that lies here gives way to a good one from iCloud when its item comes back, and is never replaced by a damaged one or by nothing") {
        for there in ["good","damaged","nowhere"] {
            let (sky,a,item,copy,ids,data) = try await backedUp(), here = a.device.folder.photo(ids[0]), place = sky.url.appendingPathComponent(CloudName.photo(ids[0])), bad = damaged(data[ids[0]]!)
            try bad.write(to:here); if there == "damaged" { try Data("worse".utf8).write(to:place) } else if there == "nowhere" { try FileManager.default.removeItem(at:place) }; try await listed()
            let back = try await a.visit.bring(item.id,from:copy); try expect(back.items.map(\.title) == ["Alder"] && back.missing.isEmpty,"\(there): \(back)")
            try expect(try Data(contentsOf:here) == (there == "good" ? data[ids[0]]! : bad),"\(there): \(there == "good" ? "the damaged one stays" : "the one that was here is gone")")
            try expect(!a.device.folder.has(a.device.folder.waiting(ids[0])),"\(there): a file stays behind")
        }
        // The same with an old key: it lies here under its ID, and no item names it.
        let (sky,_,_,_) = try await left(k0), x = try Gear(sky); try await x.open(); _ = try await x.visit.save(demoCard("Cedar"),adding:[])
        for id in sky.photos() { try damaged(Data(contentsOf:sky.url.appendingPathComponent(CloudName.photo(id)))).write(to:x.device.folder.photo(id)) }
        let said = try await x.visit.oldItems(offered(x,k0.password),without:false,while:StepPass()); try expect(said.pictures == 2 && said.missing.isEmpty,"with an old key: \(said)")
        for each in await x.visit.items() { for photo in each.photos { _ = try await x.visit.photo(photo.id) } }
    }

    await test("T-766 bringing back from a daily backup does not wait for pictures whose copies are all here and damaged, and says which are damaged; it waits for those that are missing once, not for each") {
        // `pace` of these devices is 0.01 s, so one wait is a third of a second. Reading takes longer than that on a busy Mac.
        let (sky,a,item,copy,ids,data) = try await backedUp(3), folder = sky.url.appendingPathComponent(CloudName.notBackPrefix+"2026-12-21 10.00.00/Photos")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        for id in ids { a.device.folder.erase(id); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.photo(id))); try damaged(data[id]!).write(to:folder.appendingPathComponent(id.uuidString)) }; try await listed()
        let vault = try Data(contentsOf:a.device.folder.vault)
        func refusal() async -> (away: PicturesAway?,seconds: Double) { let start = ContinuousClock.now; var away: PicturesAway?; do { _ = try await a.visit.bring(item.id,from:copy) } catch { away = error as? PicturesAway }; return (away,(ContinuousClock.now-start)/Duration.seconds(1)) }
        let names = Set(["Front picture of Alder"])
        var said = await refusal(); try expect(said.away?.damaged.count == 3 && said.away?.names.isEmpty == true && Set(said.away!.damaged) == names && said.away?.ids == Set(ids) && said.seconds < 10,"damaged: \(said)")
        // Not here yet: that is waited for, and said in other words.
        let late = ids.map { String(folder.appendingPathComponent($0.uuidString).path.dropFirst(sky.url.path.count+1)) }; sky.late = Set(late); try await listed()
        said = await refusal(); try expect(said.away?.names.count == 3 && said.away?.damaged.isEmpty == true && said.away?.ids == Set(ids) && said.seconds < 20,"missing: \(said)")
        // The words for each, for one and for several
        func words(_ away: PicturesAway) -> [String] { let question = CloudDesk.Question.backWithout(item,copy,away); return [question.title,question.text(Date()),question.go,question.stay] }
        try expect(words(PicturesAway(names:["A"],damaged:["B","C"],ids:Set(ids))) == ["Some pictures or files have not arrived","iCloud has not brought A. The copies of B, C in iCloud are damaged. Nothing was changed yet. You can try again later, or get the item without them.","Get It Without These","Cancel"],"\(words(PicturesAway(names:["A"],damaged:["B","C"],ids:Set(ids))))")
        // One that the person did not agree to asks again, with all of them.
        do { _ = try await a.visit.bring(item.id,from:copy,without:[ids[0]]); throw Failed(message:"it left out a picture that nobody was asked about") } catch let away as PicturesAway { try expect(away.ids == Set(ids),"\(away)") }
        try expect(try Data(contentsOf:a.device.folder.vault) == vault,"the vault was written")
        // They arrive one by one while it waits, and the item comes back whole.
        for id in ids { try data[id]!.write(to:folder.appendingPathComponent(id.uuidString)) }
        let step = Task { try await a.visit.bring(item.id,from:copy) }; for name in late { try await Task.sleep(for:.milliseconds(20)); sky.late.remove(name) }
        let back = try await step.value; try expect(back.items.map(\.title) == ["Alder"] && Set(ids).isSubset(of:a.ids),"they came while it waited: \(back)")
    }

    await test("T-767 a drive that hangs does not hold up the start: what an app that ended left there is erased beside it, a new copy on that drive waits for that and is not erased, and another drive waits for nothing") {
        let place = try scratchFolder(), left = place.appendingPathComponent("around",isDirectory:true).appendingPathComponent(Remembered.newCopyName(),isDirectory:true), new = place.appendingPathComponent(Remembered.newCopyName(),isDirectory:true)
        let answers = DispatchSemaphore(value:0), asked = Switch(), written = Switch()
        for each in [left,new] { try FileManager.default.createDirectory(at:each,withIntermediateDirectories:true) }
        try Data("plain".utf8).write(to:left.appendingPathComponent("Card.jpg")); Remembered.copyFolder(left,isThere:true)
        Remembered.eraseHangs = { if $0 == left || $0.path == left.path { asked.on = true; _ = answers.wait(timeout:.now()+3) } }
        defer { Remembered.eraseHangs = nil; UserDefaults.standard.set(nil,forKey:"copyFolders") }
        let model = AppModel(.demo(.full)), start = ContinuousClock.now; await model.start(); let took = (ContinuousClock.now-start)/Duration.seconds(1)
        try expect(took < 2 && model.phase != .starting,"the start waited \(took) seconds")
        // A copy that begins now is remembered in the same list, and stays.
        Remembered.copyFolder(new,isThere:true)
        let copy = Task.detached { Remembered.waitForErased(beside:place.appendingPathComponent("Card.jpg")); written.on = true }
        let free = ContinuousClock.now; Remembered.waitForErased(beside:URL(fileURLWithPath:"/Volumes/Another Drive/Card.jpg")); try expect((ContinuousClock.now-free)/Duration.seconds(1) < 1,"another drive waits too")
        for _ in 0..<200 where !asked.on { try await Task.sleep(for:.milliseconds(5)) }
        try expect(asked.on && !written.on && FileManager.default.fileExists(atPath:left.path),"it did not wait: \(asked.on), \(written.on)")
        answers.signal(); await copy.value
        try expect(!FileManager.default.fileExists(atPath:left.path) && FileManager.default.fileExists(atPath:new.path) && UserDefaults.standard.stringArray(forKey:"copyFolders") == [new.path],"after it: \(UserDefaults.standard.stringArray(forKey:"copyFolders") ?? [])")
    }

    await test("T-768 an item from a daily backup comes back without a picture that is damaged everywhere or never arrives, once the person says so: before that nothing changes, a cancel and a lock end the question, and the picture is deleted nowhere and shown again when a good copy comes") {
        UserDefaults.standard.set(true,forKey:"cloudOffered"); defer { UserDefaults.standard.removeObject(forKey:"cloudOffered") }
        @MainActor func until(_ what: String,_ ok: @MainActor () -> Bool) async throws { for _ in 0..<2000 { if ok() { return }; try await Task.sleep(for:.milliseconds(5)) }; throw Failed(message:"never: \(what)") }
        for (how,over) in [("damaged",false),("damaged",true),("late",false),("late",true)] {
            let what = "\(how), \(over ? "after" : "within") its 30 days"
            // B has the item with both pictures, and is off while A deletes it. The first picture is lost on A.
            let sky = try Sky(), a = try Gear(sky), b = try Gear(sky); for each in [a,b] { try await each.open(); _ = try await each.visit.connect(k0) }
            let item = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("one"),demoPhoto("two",.back)])[0], id = item.photos.first { $0.side == .front }!.id; await settle([a,b]); try expect(b.ids.count == 2,"B has \(b.ids.count) pictures")
            a.device.now += 86_400; _ = try await a.visit.change(.delete(item)); await a.sync(); if over { a.device.now += 40*86_400; await a.sync(); a.device.now += 86_400; await a.sync() }
            try expect((try a.device.saved().photo(id)?.file == nil) == over,"\(what): this proves nothing")
            let place = CloudName.photo(id), good = try Data(contentsOf:sky.url.appendingPathComponent(place)); a.device.folder.erase(id)
            if how == "damaged" { try damaged(good).write(to:sky.url.appendingPathComponent(place)) } else { sky.late = [place] }; try await listed()
            let model = AppModel(Services(vault:a.service,pictures:ImagePictureCleaner(),cloud:a.box))
            @MainActor func open() async throws { model.moved(to:.active); if !model.isOpen { await model.unlock() }; try await until("open") { model.isOpen && model.desk.status.on && !model.desk.running } }
            await model.start(); model.moved(to:.active); await model.takeStep(); try await open()
            @MainActor func asks() async throws -> Data {
                model.settings = true; model.openCopies(); try await until("the backups") { !model.desk.loading && !model.desk.copies.isEmpty }
                let before = try Data(contentsOf:a.device.folder.vault); await model.bring(item,from:model.desk.copies.last!); return before
            }
            var before = try await asks(), said = model.desk.question
            try expect(said?.go == "Get It Without This" && said?.stay == "Cancel" && said?.title == (how == "damaged" ? "Some pictures or files are damaged" : "Some pictures or files have not arrived"),"\(what): \(said?.title ?? model.desk.problem ?? "it does not ask")")
            try expect(said?.text(Date()) == (how == "damaged" ? "The copy of Front picture of Alder in iCloud is damaged. Nothing was changed yet. You can get the item without it." : "iCloud has not brought Front picture of Alder. Nothing was changed yet. You can try again later, or get the item without it."),"\(what): \(said?.text(Date()) ?? "")")
            @MainActor func untouched(_ when: String) throws { try expect(try model.items.isEmpty && Data(contentsOf:a.device.folder.vault) == before && !a.ids.contains(id),"\(what), \(when): something changed") }
            try untouched("the question"); model.desk.question = nil; try untouched("cancel"); try expect(model.desk.page == .copies && model.desk.problem == nil,"\(what): cancel leaves the page")
            before = try await asks(); try expect(model.desk.question == said,"\(what): it does not ask again"); model.lock(); try expect(model.desk.question == nil && model.desk.page == nil,"\(what): the question stays after a lock")
            try untouched("a lock"); try await open()
            _ = try await asks(); said = model.desk.question; try expect(said != nil,"\(what): it does not ask after a lock"); await model.answerCloud()
            try expect(model.items.map(\.title) == ["Alder"] && model.path == [item.id] && model.desk.page == nil && model.desk.problem == nil && model.banner?.text == "Alder is back without 1 picture or file that did not come","\(what): \(model.items.map(\.title)), \(model.banner?.text ?? model.desk.problem ?? "nothing said")")
            // One that is only late keeps its place in the item, so that it follows by itself, see T-825.
            let left = over && how == "damaged"
            let entry = try a.device.saved().photo(id); try expect((entry?.file == nil) == left && !a.ids.contains(id) && model.items[0].photos.count == (left ? 1 : 2),"\(what): \(model.items[0].photos.count) pictures, and the vault says of the one that did not come that it is \(entry.map { "\($0.standing)" } ?? "nothing")")
            // B comes back. It loses nothing, asks nothing, and its good copy puts things right.
            try await until("the visit") { !model.desk.running }
            await b.sync(); let there = await b.visit.items(); try expect(there.count == 1 && there[0].photos.count == 2 && there[0].question == nil && b.ids.contains(id),"\(what): on the other device \(there.map(\.photos.count)) pictures")
            sky.late = []; try await listed()
            for _ in 0..<4 { model.syncNow(); try await until("a visit") { !model.desk.running }; await b.sync() }
            try expect(model.items.first?.photos.count == 2 && model.items[0].question == nil && a.ids.contains(id),"\(what): the good copy did not come: \(model.items.first?.photos.count ?? 0) pictures"); _ = try await model.photo(id)
        }
    }

    // After an outside review
    await test("T-820 a picture that does not open with its key never goes to iCloud: not one that was never sent, and not over a good one that another device put there; the good one takes its place here") {
        // Never sent, and damaged before the first visit
        let sky = try Sky(), a = try Gear(sky); try await a.open(); _ = try await a.visit.connect(k0)
        let id = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")])[0].photos[0].id, place = sky.url.appendingPathComponent(CloudName.photo(id)), here = a.device.folder.photo(id), good = try Data(contentsOf:here), bad = damaged(good)
        try bad.write(to:here); await settle([a],3); try expect(!FileManager.default.fileExists(atPath:place.path),"a damaged picture was sent")
        try expect(try a.device.saved().own.damaged == [id],"no other device hears of it"); let rests = await a.visit.cloudHasNews(); try expect(!rests,"it never rests")
        try FileManager.default.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true); try good.write(to:place); try await listed(); await settle([a],2)
        try expect(try Data(contentsOf:place) == good && Data(contentsOf:here) == good && a.device.saved().own.damaged.isEmpty,"the good one did not take its place, or was written over")
        // B found the one in iCloud damaged, C sends its good one, and A has a damaged one.
        let sky2 = try Sky(), all = [try Gear(sky2),try Gear(sky2),try Gear(sky2)]; for each in all { try await each.open(); _ = try await each.visit.connect(k0) }
        let (x,y,z) = (all[0],all[1],all[2]), one = try await x.visit.save(demoCard("Birch"),adding:[demoPhoto("birch")])[0].photos[0].id; await settle(all,3)
        let top = sky2.url.appendingPathComponent(CloudName.photo(one)), whole = try Data(contentsOf:top); try expect(all.allSatisfy { $0.ids == [one] },"a device has no picture")
        try damaged(whole).write(to:top); try damaged(whole).write(to:x.device.folder.photo(one)); y.device.folder.erase(one); try await listed()
        await y.sync(); await z.sync(); try expect(try Data(contentsOf:top) == whole,"C did not send its good one, so this proves nothing")
        await x.sync(); try expect(try Data(contentsOf:top) == whole,"the damaged one of A went over the good one in iCloud")
        await settle(all,2); for (n,each) in all.enumerated() { try expect(try Data(contentsOf:each.device.folder.photo(one)) == whole,"device \(n) has a damaged one, or none") }
        // One that came back damaged from a daily backup, because iCloud had no good one then
        let (sky3,w,item,copy,ids,data) = try await backedUp(); try damaged(data[ids[0]]!).write(to:w.device.folder.photo(ids[0])); try damaged(data[ids[0]]!).write(to:sky3.url.appendingPathComponent(CloudName.photo(ids[0]))); try await listed()
        _ = try await w.visit.bring(item.id,from:copy); await w.sync(); try data[ids[0]]!.write(to:sky3.url.appendingPathComponent(CloudName.photo(ids[0]))); try await listed(); await settle([w],2)
        try expect(try Data(contentsOf:w.device.folder.photo(ids[0])) == data[ids[0]]!,"the damaged one stays although a good one came")
    }

    await test("T-821 what happens while an item from a daily backup waits for a picture counts: another picture that is erased meanwhile is asked about, an item deleted for good meanwhile stays deleted, one put back meanwhile stays as it is, and a lock ends the wait") {
        for what in ["erased","deleted for good","put back","a lock"] {
            let (sky,a,item,copy,ids,data) = try await backedUp(2), name = CloudName.photo(ids[0]); a.device.folder.erase(ids[0]); sky.late = [name]; try await listed()
            let step = Task { try await a.visit.bring(item.id,from:copy) }; try await Task.sleep(for:.milliseconds(40))
            switch what {
            case "erased": a.device.folder.erase(ids[1]); try FileManager.default.removeItem(at:sky.url.appendingPathComponent(CloudName.photo(ids[1])))
            case "deleted for good": _ = try await a.visit.change(.forGood(await a.visit.trash().things[0]))
            case "put back": _ = try await a.visit.change(.putBack(await a.visit.trash().things[0]))
            default: await a.visit.finish()
            }
            let vault = try a.device.saved().items; if what != "a lock" { sky.late = [] }
            var said = "it came back"; do { _ = try await step.value } catch { said = error is LockProblem ? "a lock" : (error as? PicturesAway).map { "asks for \($0.ids == [ids[1]] ? "the erased one" : "others")" } ?? error.localizedDescription }
            try expect(try a.device.saved().items == vault,"\(what): the vault was written: \(said)")
            try expect(said.contains(["erased":"the erased one","deleted for good":"deleted for good meanwhile","put back":"in your list already","a lock":"a lock"][what]!),"\(what): \(said)")
            if what == "deleted for good" { try expect(!a.ids.contains(ids[0]),"a picture of it is here again") }; _ = data
        }
    }

    await test("T-822 nothing that this device never saw goes in silence: words and pictures for an item that is in the Trash here, a picture whose words wait there already, and a removed picture of a new item that is late") {
        let start = try device().saving(demoCard("Alder"),adding:[photo()],now:1), p = photo(.back), now = VaultBody.born, id = start.items[0].id
        let d = try noted(device(start),"Alder","words of D",adding:[p],now:now), here = Set([p.photo.id]+Array(start.held))
        func waits(_ body: VaultBody) -> [Record] { body.items.filter { $0.id != id && $0.standing == .trash && !$0.words.isEmpty } }
        for days in [0,31] {
            var b = try device(start).deleting(item(device(start),"Alder"),now:now); b = device(start); b = try b.deleting(item(b,"Alder"),now:now); b = b.settled(now:now+days*86_400,before:b)
            let late = b.gaining(d,here:here,now:now+days*86_400,quiet:true).body
            try expect(late.held.contains(p.photo.id) && waits(late).contains { $0.words[0].value["fields"]?.fields?["notes"]?.string == "words of D" } && late.list.isEmpty,"after \(days) days: what a late file has for an item in the Trash is gone")
            try expect(late.gaining(d,here:here,now:now+days*86_400,quiet:true).body.items == late.items,"every visit brings it again")
            let (got,said,_) = b.gaining(d,here:here,now:now+days*86_400); try expect(waits(got).count == 1 && said.aside == ["Alder"] && said.left.contains("Back picture of Alder"),"after \(days) days, Get My Items: \(said)")
        }
        // Deleted for good here: that stays the last word.
        var over = device(start); over = try gone(over,"Alder",now:now); try expect(over.gaining(d,here:here,now:now,quiet:true).body.items == over.items,"something of an item that was deleted for good is back")
        // The words came with Get My Items, and the late file comes after it.
        let words = device(start).gaining(d,here:here,now:now).body; try expect(waits(words).count == 1 && !words.held.contains(p.photo.id),"this proves nothing")
        let both = words.gaining(d,here:here,now:now,quiet:true).body; try expect(both.held.contains(p.photo.id),"the picture is dropped because its words are there"); try expect(both.gaining(d,here:here,now:now,quiet:true).body.items == both.items,"every visit brings it again")
        // A removed picture of an item that is new here: it is waited for, and named when it does not come.
        for comes in [false,true] {
            let (sky,_,b,_) = try await left(k0) { _,b in
                var birch = await b.visit.items().first { $0.title == "Birch" }!; birch = try await b.visit.save(birch,adding:[demoPhoto("removed",.back)]).first { $0.id == birch.id }!
                birch.photos.removeAll { $0.side == .back }; _ = try await b.visit.save(birch,adding:[])
            }
            let removed = await b.visit.trash().things[0].id, x = try Gear(sky); try await x.open(); let offer = try await offered(x,k0.password); sky.late = [CloudName.photo(removed)]; try await listed()
            let step = Task { try await x.visit.oldItems(offer,without:false,while:StepPass()) }; if comes { try await Task.sleep(for:.milliseconds(40)); sky.late = [] }
            let said = try await step.value; try expect(said.items.count == 2 && said.pictures == 2 && said.missing.isEmpty,"\(said)")
            try expect(x.ids.contains(removed) == comes && said.words.contains("Back picture of Birch") != comes,"comes \(comes): \(said.words)")
        }
    }

    await test("T-823 a picture that waits in the Trash stays there while the item it belongs to has nothing left of it, and Delete for Good of the one takes nothing from the other, also after an older file brought it back into both") {
        let start = try device().saving(demoCard("Alder"),adding:[],now:1), p = photo(), now = VaultBody.born, id = start.items[0].id
        let d = try device(start).saving(item(device(start),"Alder"),adding:[p],now:now), b = device(start).gaining(d,here:[p.photo.id],now:now,quiet:true).body
        try expect(b.held == [p.photo.id] && b.list[0].photos.isEmpty,"this proves nothing")
        // D removed it from its item, and there its days are over.
        var old = try without(d,"Alder",p.photo.id,now:now); old = old.settled(now:now+31*86_400,before:old); try expect(old.held.isEmpty,"its days are not over")
        let met = b.combined(with:[old],now:now+86_400); try expect(met.held == [p.photo.id] && met.trash.contains { $0.id != id },"it went on the first day")
        // D still has it: the item gets it. A file from before that puts it into the other one again while the item is in the Trash.
        var c = b.combined(with:[d],now:now); try expect(c.list[0].photos.count == 1 && c.items.filter { $0.photos.contains { $0.id == p.photo.id } }.count == 1,"it is not in its item alone")
        c = try c.deleting(item(c,"Alder"),now:now).combined(with:[b],now:now); let other = c.trash.first { $0.id != id }!
        c = try c.deletingForGood(other,now:now); try expect(!c.good.contains(p.photo.id) && c.held == [p.photo.id] && c.photo(p.photo.id)?.key != nil,"Delete for Good of the other one took it")
        c = try c.puttingBack(id,now:now).combined(with:[b],now:now); try expect(c.list.count == 1 && c.list[0].photos.count == 1 && c.photosToErase(here:[p.photo.id],nil).isEmpty,"the item came back without it")
        // Delete for Good of the only one that has it is what it says.
        c = try gone(c,"Alder",now:now); try expect(c.good.contains(p.photo.id),"Delete for Good leaves its picture")
    }

    await test("T-824 an item that came as a copy gives way to a device file that arrives late, and nothing about copies leaves the device: not in its file, a daily backup or an export, and not when iCloud is turned on while Get My Items waits") {
        for what in ["deleted for good","edited"] {
            let (sky,a,_,k1) = try await left(k0) { _,b in _ = try await b.visit.save(demoCard("Trashed"),adding:[]); let thing = await b.visit.items().first { $0.title == "Trashed" }!; _ = try await b.visit.change(.delete(thing)) }
            // `patience` as in the app: a file that is listed and not here is waited for.
            let x = try Gear(sky,patience:10); try await x.open(); let said = try await x.visit.oldItems(offered(x,k0.password),without:false,while:StepPass()); try expect(said.items.count == 2,"\(said)")
            var birch = await a.visit.items().first { $0.title == "Birch" }!
            if what == "edited" { birch.fields[.notes] = "since"; _ = try await a.visit.save(birch,adding:[]) } else { _ = try await a.visit.change(.delete(birch)); _ = try await a.visit.change(.forGood(await a.visit.trash().things.first { $0.title == "Birch" }!)) }
            await a.sync(); sky.late = [try a.name]; try await listed()
            _ = try await x.visit.connect(k1); await x.sync(); try expect(try files(sky)[x.name] == nil,"\(what): it wrote its file before the one of A came")
            sky.late = []; try await listed(); await settle([x,a],4)
            for (n,each) in [x,a].enumerated() { let items = await each.visit.items(), found = items.first { $0.title == "Birch" }; try expect(items.allSatisfy { $0.question == nil } && (what == "edited" ? found?.fields[.notes] == "since" : found == nil),"\(what), device \(n): \(items.map { "\($0.title)\($0.question == nil ? "" : " asks")" }), \(found?.fields[.notes] ?? "")") }
            try expect(try files(sky)[x.name] != nil,"\(what): it never writes its file")
        }
        // A file that never comes holds it up only for its time, which is over at once here.
        let (sky,a,_,k1) = try await left(k0) { _,b in _ = try await b.visit.save(demoCard("Trashed"),adding:[]); let thing = await b.visit.items().first { $0.title == "Trashed" }!; _ = try await b.visit.change(.delete(thing)) }
        let x = try Gear(sky); try await x.open(); let offer = try await offered(x,k0.password); _ = try await x.visit.oldItems(offer,without:false,while:StepPass()); let copied = try x.device.saved()
        try expect(copied.json.line.contains("copies") && !copied.news(needed:[],here:[]).json.line.contains("copies") && !copied.dailyCopy.json.line.contains("copies"),"copies leave the device")
        sky.late = [try a.name]; try await listed(); _ = try await x.visit.connect(k1); await settle([x],2); try expect(try files(sky)[x.name] != nil && !x.device.json().line.contains("copies"),"a file that never comes holds it up for good")
        // With the waits of the app it is held up for two minutes of looking, also over locks, and then a visit begins by itself.
        for locks in [false,true] {
            let (sky,a,_,k1) = try await left(k0) { _,b in _ = try await b.visit.save(demoCard("Trashed"),adding:[]); let thing = await b.visit.items().first { $0.title == "Trashed" }!; _ = try await b.visit.change(.delete(thing)) }
            let clock = Steps(), x = try Gear(sky,patience:10,clock:{ clock.next() }); try await x.open(); _ = try await x.visit.oldItems(offered(x,k0.password),without:false,while:StepPass())
            sky.late = [try a.name]; try await listed(); _ = try await x.visit.connect(k1); let from = clock.now; await x.sync(); try expect(try files(sky)[x.name] == nil,"locks \(locks): it did not wait")
            for n in 0..<200 where try files(sky)[x.name] == nil {
                if locks, n%10 == 9 { await x.visit.finish(); try await x.open(); await x.sync() } else if await x.visit.cloudHasNews() { await x.sync() }
                try await Task.sleep(for:.milliseconds(1))
            }
            guard let sent = try files(sky)[x.name], case .json(let json) = CloudFile.open(sent,key:k1.key) else { throw Failed(message:"locks \(locks): silent for good, after \(Int(clock.now-from)) s of looking") }
            try expect(clock.now-from > 100 && !json.line.contains("copies") && json.line.contains("Birch"),"locks \(locks): after \(Int(clock.now-from)) s, copies \(json.line.contains("copies"))")
        }
        // Connected while it waits for a picture
        sky.late = []; let y = try Gear(sky); try await y.open(); let picture = sky.photos().map(CloudName.photo); sky.late = Set(picture); try await listed()
        let step = Task { try await y.visit.oldItems(offer,without:false,while:StepPass()) }; try await Task.sleep(for:.milliseconds(40)); _ = try await y.visit.connect(k1); sky.late = []
        var refused = false; do { _ = try await step.value } catch { refused = !(error is PicturesAway) }; try expect(refused,"it went on although iCloud is on"); try expect(try !y.device.json().line.contains("copies"),"copies on a connected device")
    }

    await test("T-812 copies give way to nothing yet while the file of no other device could be read, or while this device's own file cannot be written because the list is not complete; both end with their time") {
        var old = try device().saving(demoCard("Birch"),adding:[],now:1).saving(demoCard("Trashed"),adding:[],now:1); old = try old.deleting(item(old,"Trashed"),now:1)
        var kept = device().gaining(old,here:[],now:2).body; kept.own.account = Data("home".utf8); try expect(kept.hasCopies,"no copies, so this proves nothing")
        var sight = Sight(account:Data("home".utf8),complete:true); sight.devices[UUID()] = .broken
        try expect(kept.combined(with:sight,now:3).hasCopies && !kept.mayWrite(sight,nil),"settled beside a file that could not be read")
        sight.waited = true; try expect(!kept.combined(with:sight,now:3).hasCopies && kept.mayWrite(sight,nil),"its time is up, and it still waits")
        sight = Sight(account:Data("home".utf8),complete:false); sight.waited = true; try expect(kept.combined(with:sight,now:3).hasCopies && !kept.mayWrite(sight,nil),"settled on a list that is not complete although its file cannot be written")
        sight.complete = true; try expect(!kept.combined(with:sight,now:3).hasCopies && kept.mayWrite(sight,nil),"it still waits once the list is there")
        // In a visit: A's file is damaged, and that never changes.
        let (sky,a,_,k1) = try await left(k0) { _,b in _ = try await b.visit.save(demoCard("Trashed"),adding:[]); let thing = await b.visit.items().first { $0.title == "Trashed" }!; _ = try await b.visit.change(.delete(thing)) }
        let clock = Steps(), x = try Gear(sky,patience:10,clock:{ clock.next() }); try await x.open(); _ = try await x.visit.oldItems(offered(x,k0.password),without:false,while:StepPass()); _ = try await x.visit.connect(k1)
        for name in try files(sky).keys where CloudName.device(in:name) != nil { let place = sky.url.appendingPathComponent(name); try damaged(try Data(contentsOf:place)).write(to:place) }; _ = a
        try await listed(); let from = clock.now; await x.sync(); try expect(try files(sky)[x.name] == nil,"it did not wait")
        for _ in 0..<200 where try files(sky)[x.name] == nil { if await x.visit.cloudHasNews() { await x.sync() }; try await Task.sleep(for:.milliseconds(1)) }
        try expect(try files(sky)[x.name] != nil && clock.now-from > 100,"silent for good, after \(Int(clock.now-from)) s")
    }

    await test("T-816 a damaged picture here gives way to a good one that iCloud brings later: that begins a visit by itself, and a damaged one there begins none again and again") {
        let sky = try Sky(), a = try Gear(sky); try await a.open(); _ = try await a.visit.connect(k0); let id = try await a.visit.save(demoCard("Alder"),adding:[demoPhoto("alder")])[0].photos[0].id; await settle([a],2)
        let place = sky.url.appendingPathComponent(CloudName.photo(id)), good = try Data(contentsOf:place), here = a.device.folder.photo(id); try damaged(good).write(to:here); try damaged(good).write(to:place); try await listed()
        var body = try a.device.saved(); body.own.damaged = [id]; try a.device.put(body.json); try await a.open(); await settle([a],2)
        try expect(try a.device.saved().own.damaged == [id],"it is not noted, so this proves nothing"); for _ in 0..<3 { let news = await a.visit.cloudHasNews(); try expect(!news,"it never rests") }
        try await Task.sleep(for:.milliseconds(20)); try good.write(to:place); try await listed(); let news = await a.visit.cloudHasNews(); try expect(news,"a good one came, and nothing happens"); await a.sync()
        try expect(try Data(contentsOf:here) == good && a.device.saved().own.damaged.isEmpty,"the good one did not take its place"); let rests = await a.visit.cloudHasNews(); try expect(!rests,"it never rests after that")
    }

    await test("T-825 a picture that was only late when its item came back from a daily backup, long after the item was deleted, follows by itself") {
        let (sky,a,item,copy,ids,_) = try await backedUp(2); a.device.now += 40*86_400; await a.sync(); a.device.now += 86_400; await a.sync(); try expect(try a.device.saved().held.isEmpty,"its days are not over, so this proves nothing")
        for id in ids { a.device.folder.erase(id) }; sky.late = [CloudName.photo(ids[0])]; try await listed()
        let back = try await a.visit.bring(item.id,from:copy,without:[ids[0]]); try expect(back.without == 1 && !a.ids.contains(ids[0]) && a.ids.contains(ids[1]),"\(back)")
        await a.sync(); sky.late = []; try await listed(); let news = await a.visit.cloudHasNews(); try expect(news,"nothing begins when it is there"); await a.sync()
        let list = await a.visit.items(); try expect(list[0].photos.count == 2 && a.ids == Set(ids),"it never came: \(list[0].photos.count) pictures"); _ = try await a.visit.photo(ids[0])
    }

    await test("T-826 Get My Items changes no picture that is here before the step is whole, and never one whose ID an old file gives to a picture with another key") {
        let (sky,_,_,_) = try await left(k0), x = try Gear(sky); try await x.open()
        let own = try await x.visit.save(demoCard("Cedar"),adding:[demoPhoto("cedar")])[0].photos[0].id, mine = try Data(contentsOf:x.device.folder.photo(own))
        // Somebody who saw the old key made an item with that ID, and put a picture for it beside it.
        let made = try PhotoStore.seal(Data("made up".utf8),id:own), fake = try device().saving(demoCard("Fake"),adding:[(made,CleanPicture(jpeg:Data(),width:3,height:2),.front)],now:1)
        try CloudFile.seal(News(body:fake).json,k0).write(to:sky.url.appendingPathComponent(CloudName.device(fake.device))); try made.file.write(to:sky.url.appendingPathComponent(CloudName.photo(own)+" 2"))
        // One of the old pictures lies here damaged, and the other one is nowhere.
        let names = try files(sky).keys.filter { CloudName.photo(in:$0).map { $0 != own } ?? false }.sorted(), lies = x.device.folder.photo(CloudName.photo(in:names[0])!), bad = damaged(try Data(contentsOf:sky.url.appendingPathComponent(names[0]))); try bad.write(to:lies)
        try FileManager.default.removeItem(at:sky.url.appendingPathComponent(names[1])); try await listed(); let offer = try await offered(x,k0.password)
        do { _ = try await x.visit.oldItems(offer,without:false,while:StepPass()); throw Failed(message:"it went on without asking") } catch is PicturesAway {}
        try expect(try Data(contentsOf:lies) == bad && Data(contentsOf:x.device.folder.photo(own)) == mine,"a picture was written over although nothing has happened yet"); try expect(try x.device.photoFiles().allSatisfy { !$0.hasSuffix("waiting") },"something stays behind")
        let said = try await x.visit.oldItems(offer,without:true,while:StepPass()); try expect(said.items.count == 3 && said.pictures == 1 && said.missing.count == 2,"\(said)")
        try expect(try Data(contentsOf:x.device.folder.photo(own)) == mine && Data(contentsOf:lies) != bad,"the made-up one took the place of the good one, or the damaged one stays"); _ = try await x.visit.photo(own); _ = try await x.visit.photo(CloudName.photo(in:names[0])!)
    }
} }
