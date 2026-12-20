import CryptoKit
import Foundation

// What a later version may write, see Design/FORMAT.md: kinds, fields and keys that this one does not know, and a file
// that needs a newer reader. Kept, passed on unchanged, or left alone.
private let go: Export.Progress = { _ in true }
private let strange = JSON.object(["deep":.list([.int(Int.max),.real(0.5),.bool(true),.null,.text("é\u{1F4B3}")])])
private let voucher: [String:JSON] = ["kind":.text("voucher"),"title":.text("Spa Day"),"fields":.object(["barcode":.text("0000 1111"),"name":.text("Demo Person")]),"later":strange]

// The list of an export, opened without the vault
private func list(_ file: URL,_ password: String = exportPassword) throws -> JSON {
    let bytes = try Data(contentsOf:file), front = Export.header.count+32+8
    let long = Int(bytes[front-8..<front].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    let key = try Export.key(password,salt:Data(bytes[Export.header.count..<Export.header.count+32]))
    let clear = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes[front..<front+long]),using:key,authenticating:bytes.prefix(front))
    return try JSONDecoder().decode(JSON.self,from:clear)
}
private func message(_ body: () async throws -> Void) async -> String? {
    do { try await body(); return nil } catch { return error.localizedDescription }
}
// The saved item with this ID
private func record(_ json: JSON,_ id: UUID) -> JSON? { json[["items"]]?.items?.first { $0[["id"]] == .id(id) } }
// An export that only holds this list
private func exportFile(_ list: JSON) throws -> URL {
    let file = try scratchFolder().appendingPathComponent("made.touchsafe"), salt = Data(repeating:3,count:32)
    let clear = try JSONEncoder().encode(list), start = Export.header+salt+Export.bytes(clear.count+28)
    try (start+AES.GCM.seal(clear,using:Export.key(exportPassword,salt:salt),authenticating:start).combined!).write(to:file)
    return file
}

enum FormatTests { @MainActor static func run() async {
    await test("T-191 an item of a newer kind is a plain row that nothing here changes, and all of it stays") {
        let device = try DemoDevice(), id = UUID()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front")])
        var json = try device.json(), other = json[["items",0]]!
        other[["id"]] = .id(id); other[["text",0,"value"]] = .object(voucher); other[["later"]] = strange
        var photo = other[["photos",0]]!, picture = UUID(); photo[["id"]] = .id(picture); other[["photos"]] = .list([photo])
        // A second text from another device, so that a newer version would ask which one to keep
        var second = other[["text",0]]!, apart = UUID()
        second[["device"]] = .id(apart); second[["count"]] = .int(9); second[["seen"]] = .object([apart.uuidString:.int(9)]); second[["value","title"]] = .text("Spa Night")
        other[["text"]] = .list([other[["text",0]]!,second]); json[["seen",apart.uuidString]] = .int(9)
        json[["items",0,"photos",0,"added","later"]] = strange          // when the photo came in: never changed later
        json[["items"]] = .list(json[["items"]]!.items!+[other])
        try device.put(json)
        let visit = try await device.visit()
        let shown = await visit.items().first { $0.id == id }
        try expect(shown?.newer == true && shown?.title == "Spa Night" && shown?.fields.isEmpty == true && shown?.photos.isEmpty == true && shown?.question == nil,"\(String(describing:shown))")
        let all = await visit.items()
        try expect(all.filter(\.newer).map(\.id) == [id],"another item counts as newer")
        let item = shown!, thing = Trash.Thing(item:item,owner:nil,days:30), before = try device.json()
        var renamed = item; renamed.title = "Renamed"
        try await refuses("it was saved") { _ = try await visit.save(renamed,adding:[]) }
        try await refuses("it was deleted for good") { _ = try await visit.change(.forGood(thing)) }
        try await refuses("its photo was deleted for good") { _ = try await visit.change(.forGood(Trash.Thing(item:Item(id:picture,kind:.note),owner:id,days:30))) }
        let question = try device.saved().record(id)!.question!
        try await refuses("a text was chosen") { _ = try await visit.choose(question,.keep(text:question.texts[0].mark,photos:[])) }
        try expect(try device.json() == before,"something was written")
        // The Trash: in and out again, and it is never offered there for good.
        _ = try await visit.change(.delete(item))
        let (listed,trash) = (await visit.items(),await visit.trash())
        try expect(!listed.contains { $0.id == id } && trash.isEmpty,"it is in the list, or offered in the Trash")
        _ = try await visit.change(.putBack(thing))
        let after = try device.saved().record(id)!
        try expect(await visit.items().contains { $0.id == id && $0.newer } && Set(after.words.map(\.value)) == Set(try VaultBody(before).record(id)!.words.map(\.value)),"it came back changed")
        try expect(record(try device.json(),id)?[["later"]] == strange,"what the item had of its own is gone")
        var card = await visit.items().first { !$0.newer }!; card.title = "Renamed"
        _ = try await visit.save(card,adding:[demoPhoto("back",.back)])
        try expect(record(try device.json(),card.id)?[["photos",0,"added","later"]] == strange,"the photo lost what was said of its arrival")
    }
    await test("T-192 a vault that needs a newer reader is left alone, one that does not opens and keeps its keys") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front")])
        var json = try device.json()
        try expect(json[["format"]] == .int(1) && json[["reader"]] == .int(1),"the numbers are not written: \(String(describing:json[["format"]]))")
        for needs in [JSON.int(2),.text("two")] {
            json[["reader"]] = needs; try device.put(json)
            let vault = try Data(contentsOf:device.folder.vault), photos = try device.photoFiles(), names = try device.names()
            let said = await message { _ = try await device.visit() }
            try expect(said == Format.update,"said \(said ?? "nothing")")
            try expect(try Data(contentsOf:device.folder.vault) == vault && device.photoFiles() == photos && device.names() == names,"something was written or set aside")
        }
        // A newer format that this one can still keep
        json[["reader"]] = .int(1); json[["format"]] = .int(7); json[["later"]] = strange
        try device.put(json)
        let visit = try await device.visit()
        var item = await visit.items()[0]; item.title = "Renamed"
        _ = try await visit.save(item,adding:[])
        let after = try device.json()
        try expect(after[["format"]] == .int(1) && after[["reader"]] == .int(1) && after[["later"]] == strange,"\(after.line.prefix(200))")
    }
    await test("T-193 an export says its numbers, and one that needs a newer reader is refused before anything changes") {
        let device = try DemoDevice(), visit = try await device.visit(), file = try scratchFolder().appendingPathComponent("all.touchsafe")
        _ = try await visit.save(demoCard("Alder"),adding:[])
        _ = try await visit.export(to:file,password:exportPassword,go)
        let written = try list(file)
        try expect(written[["format"]] == .int(1) && written[["reader"]] == .int(1),"\(written.line.prefix(120))")
        let other = try DemoDevice(), next = try await other.visit()
        _ = try await next.save(demoCard("Birch"),adding:[])
        let vault = try Data(contentsOf:other.folder.vault)
        var newer = written; newer[["reader"]] = .int(2); newer[["format"]] = .int(2)
        let made = try exportFile(newer)
        do { _ = try await Task.detached { try ExportSource(made).open(exportPassword,go) }.value; throw Failed(message:"it was opened") }
        catch let problem as Problem { try expect(problem.message.contains("newer version"),problem.message) }
        try expect(try Data(contentsOf:other.folder.vault) == vault,"the vault changed")
        // Without the numbers it is format 1, and an item of a newer kind in it comes in as it is.
        var plain = written; plain[["format"]] = nil; plain[["reader"]] = nil
        var item = plain[["items",0]]!; item[["id"]] = .id(UUID()); item[["text",0,"value"]] = .object(voucher)
        plain[["items"]] = .list([item])
        let contents = try await Task.detached { try ExportSource(exportFile(plain)).open(exportPassword,go) }.value
        _ = try await next.importing(contents,go)
        let came = await next.items()
        try expect(try other.saved().items.contains { $0.words.first?.value == voucher } && came.contains { $0.newer },"the item of a newer kind did not come in as it was")
    }
} }
