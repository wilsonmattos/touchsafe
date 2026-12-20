import CryptoKit
import Foundation

// Tests/Old/build-1.0.19 was written by the program of that build, from commit 9d60f3f, with invented cards and a key
// that is no secret. It is never written again: what that build left on a phone looks like this.
private let key19 = SymmetricKey(data:Data(repeating:0x19,count:32))
@MainActor private func old19(reached: @escaping @Sendable (Step) -> Void = { _ in }) throws -> DemoDevice {
    let place = try scratchFolder().appendingPathComponent("TouchSafe",isDirectory:true)
    try FileManager.default.copyItem(at:URL(fileURLWithPath:"Tests/Old/build-1.0.19",isDirectory:true),to:place)
    let device = try DemoDevice(place,key:key19,reached:reached)
    device.now = 1_798_100_000          // a day after it was written
    return device
}
// Everything that the old build showed and kept, with what is inside its pictures.
@MainActor private func whole(_ visit: any VaultSession,_ when: String) async throws {
    let list = await visit.items(), trash = await visit.trash()
    try expect(list.map(\.title) == ["Alder Bank Gold","Birch","Cedar"],"\(when): \(list.map(\.title))")
    try expect(list[0].fields == [.name:"Demo Person",.number:"4000 0000 0000 0002",.expires:"01/31",.code:"000",.phone:"800 555 0100",.notes:"Alder Bank notes"],"\(when): \(list[0].fields)")
    try expect(list[1].fields.isEmpty && list[1].photos.isEmpty,"\(when): the empty card is not empty")
    try expect(list[2].fields == [.name:"Demo Person",.number:"4000 0000 0000 0010",.expires:"02/32",.code:"111",.code2:"2222",.phone:"800 555 0101",.notes:"Two\nlines"],"\(when): \(list[2].fields)")
    try expect(list[0].photos.map(\.side) == [.other,.back,.front] && list[2].photos.map(\.side) == [.front] && list.flatMap(\.photos).allSatisfy { $0.width == 300 && $0.height == 200 },"\(when): other pictures, or another order")
    // The picture that the old build had taken out. That build did not count any days, so all 30 begin now.
    try expect(trash.items.isEmpty && trash.pictures.map(\.item.title) == ["Alder Bank Gold"] && trash.pictures[0].item.photos[0].side == .other && trash.pictures[0].days == 30,"\(when): the Trash holds \(trash.things)")
    let words = ["alder front","alder back","alder new","cedar front","alder old"], ids = (list+trash.things.map(\.item)).flatMap(\.photos).map(\.id)
    for (id,word) in zip([ids[0],ids[1],ids[2],ids[3],ids[4]],words) { try expect(try await visit.photo(id) == demoPhoto(word,size:300).picture.jpeg,"\(when): another picture than \(word)") }
}

enum OldVaultTests { @MainActor static func run() async {
    await test("T-27 a vault of build 1.0.19 opens with everything in it and is brought up to the new format") {
        let device = try old19(), raw = try Data(contentsOf:device.folder.vault)
        try expect(OldVault.fits(try device.json()) && (try? VaultBody(device.json())) == nil,"this is no vault of that build")
        let photos = try device.photoFiles(), before = try device.json()
        try await whole(device.visit(),"opened")
        let saved = try device.json()
        try expect(!OldVault.fits(saved) && (try? VaultBody(saved)) != nil,"it was not saved in the new format")
        for place in [["device"],["seen"],["items",0,"text"],["items",0,"place"],["items",0,"id"]] as [[Any]] { try expect(saved[place] == before[place],"\(place) changed") }
        try expect(try device.photoFiles() == photos && photos.count == 5,"a photo file is gone or new")
        try expect(try Data(contentsOf:device.folder.previous) == raw,"the old vault was not kept beside it")
        // The second time there is nothing left to do.
        let now = try Data(contentsOf:device.folder.vault)
        try await whole(device.visit(),"opened again"); try expect(try Data(contentsOf:device.folder.vault) == now,"it is written at every opening")
        // It can be used as any other: nothing asks, the order of the pictures stays, and the old picture can come back.
        let visit = try await device.visit(); var alder = await visit.items()[0]
        alder.title = "Alder"; alder = try await visit.save(alder,adding:[demoPhoto("later",.back,size:300)])[0]
        try expect(alder.title == "Alder" && alder.photos.map(\.side) == [.other,.back,.front,.back],"not what was saved: \(alder.photos.map(\.side))")
        alder = try await visit.change(.putBack(await visit.trash().pictures[0]))[0]
        try expect(alder.photos.count == 5 && (try device.saved()).items.allSatisfy { $0.question == nil },"a picture is missing, or it asks about two devices")
    }
    await test("T-27 the app can end at every step of bringing the old vault up") {
        var ended: [String] = []
        for n in 1...20 {
            let device = try old19(), raw = try Data(contentsOf:device.folder.vault), photos = try device.photoFiles()
            let child = try await startChild(["open",device.folder.url.path,key19.withUnsafeBytes { Data($0).base64EncodedString() },"\(n)"])
            guard child.killed else { try expect(child.output == "done" && child.status == 0,"it failed: \(child.output)"); break }
            ended.append(child.output)
            let now = try Data(contentsOf:device.folder.vault)
            try expect((now == raw) == (child.output != Step.vaultWritten.rawValue),"\(child.output): neither the old vault nor the new one")
            try expect(try device.photoFiles() == photos,"\(child.output): a photo file is gone")
            // The old build could still go on from here, or the new one.
            if now == raw { try expect(OldVault.fits(try device.json()),"\(child.output): half of each") }
            try await whole(device.visit(),child.output)
            try expect(try Data(contentsOf:device.folder.previous) == raw && device.names().allSatisfy { !$0.hasSuffix(".new") },"\(child.output): the old vault is not beside it, or something was left behind")
        }
        try expect(ended == [Step.previousReady,.previousWritten,.vaultReady,.vaultWritten].map(\.rawValue),"ended at \(ended)")
    }
    await test("T-27 an old vault that cannot be written just now still opens, and is brought up the next time") {
        let device = try old19(), raw = try Data(contentsOf:device.folder.vault), files = FileManager.default
        try files.setAttributes([.posixPermissions:0o500],ofItemAtPath:device.folder.url.path)
        defer { try? files.setAttributes([.posixPermissions:0o700],ofItemAtPath:device.folder.url.path) }
        try await whole(device.visit(),"while nothing can be written")
        try expect(try Data(contentsOf:device.folder.vault) == raw,"it was written all the same")
        try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:device.folder.url.path)
        try await whole(device.visit(),"afterward"); try expect(!OldVault.fits(try device.json()),"it stays old")
    }
    await test("T-28 in an old vault too, what cannot be read stays as it is and costs nothing else") {
        let device = try old19()
        var json = try device.json()
        json[["items",0,"photos",1,"key"]] = .text("short"); json[["items",1,"text"]] = .list([]); json[["later"]] = .text("kept")
        let (photo,item) = (json[["items",0,"photos",1]]!,json[["items",1]]!)
        try device.put(json)
        let list = try await device.visit().items()
        try expect(list.map(\.title) == ["Alder Bank Gold","Cedar"] && list[0].photos.map(\.side) == [.other,.front],"more is gone than what cannot be read")
        let saved = try device.json()
        try expect(saved[["items"]]!.items!.contains(item) && saved[["items",0,"photos"]]!.items!.contains(photo) && saved[["later"]] == .text("kept"),"what cannot be read was changed or dropped")
        try expect(try device.photoFiles().count == 5,"its file was erased")
    }
} }
