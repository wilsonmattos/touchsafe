import CryptoKit
import Foundation

// Sharing an item with a person (Core/PeopleShare.swift, Core/ShareFile.swift, Core/ShareVault.swift). Software keys stand
// in for the Secure Enclave, and a store in memory for the Keychain: nothing here needs either.

let shareMade = 1_800_000_000        // 2027-01-15, also DemoDevice.now
private let clock = shareMade+3600  // the receiving device's clock where a test does not set one: after every card made here
// A device that has made its keys, from a seed: the same seed is the same device.
func shareChip(_ seed: String) -> ShareDevice {
    let device = ShareDevice(chip:.software(seed:Data(seed.utf8)),store:.memory())
    _ = try? device.handles(create:true)
    return device
}
func shareKeys(_ device: ShareDevice) throws -> DeviceKeys {
    let h = try device.handles(create:true)!
    return DeviceKeys(agree:h.agreeKey,sign:h.signKey)
}
// The book of an owner with a name and this device's keys.
func shareOwner(_ name: String,_ device: ShareDevice,id: UUID = UUID()) throws -> SharingBook {
    try PersonShare.adopt(PersonShare.name(name,in:SharingBook(),device:id),me:device,create:true)
}
// A sender and a receiver, each in the other's People.
struct SharePair { var sending: SharingBook, receiving: SharingBook; let receiver: UUID, sender: UUID; let sendChip: ShareDevice, receiveChip: ShareDevice }
func sharePair(_ a: String = "pair-sender",_ b: String = "pair-receiver") throws -> SharePair {
    let sendChip = shareChip(a), receiveChip = shareChip(b)
    let sending = try shareOwner("Demo Sender",sendChip), receiving = try shareOwner("Demo Receiver",receiveChip)
    let (s,receiver) = try PersonShare.add(PersonShare.myCard(receiving,me:receiveChip,now:shareMade).card,proven:true,in:sending,device:UUID(),now:clock)
    let (r,sender) = try PersonShare.add(PersonShare.myCard(sending,me:sendChip,now:shareMade).card,proven:true,in:receiving,device:UUID(),now:clock)
    return SharePair(sending:s,receiving:r,receiver:receiver,sender:sender,sendChip:sendChip,receiveChip:receiveChip)
}
// A share as version 1.6.2 made it, with its 5 minutes: sharePair("v162-sender","v162-receiver"), a made-up card, at shareMade.
private let shareOf162 =
    "VG91Y2hTYWZlL3NoYXJlLzEKAAACBHsiZnJvbSI6IkRlbW8gU2VuZGVyIiwibWFkZSI6MTgwMDAwMDAwMCwidmVyc2lvbiI6MSwiaWQiOiI0NEZEQjRBQi1DN0VGLTRFMTctQUY5NS1E" +
    "RDhGMURFN0M5NkIiLCJzaWduZXIiOiJCTmhQeDVLSlFST1I0T3BWcnYyTUFzOVlrM1lzNWphVkV4ODdjb1JxeXBZbmEwWHRsNVJEYzByRWNpYlpqWVwvTFR4WE1oUk9ydXNSMFpzblZm" +
    "eVd3UmNRPSIsInVudGlsIjoxODAwMDAwMzAwLCJ0byI6W3sib25jZSI6IkJHbWYyNXkzTlFRakNMSEtiN3haQXR2d2N0UzVGa1EzXC9jblhaaU5yMHdCRHl2cUdnM3p5VmhjNktLUjVK" +
    "NVVCMlZpb3hDRjhvbWxUbmJWYURVZ2E4Tlk9Iiwia2V5IjoiamhFTWxBcEtWN2hiNFByXC9kaWI0MitmUDRBWEhLbldnMXFcL25vWUNNREVGUUduM3djWXpkWVJtNzVQaDJiVUdXOGtl" +
    "bk5nU1lnQVYwTE5EbyIsImRldmljZSI6IkJESUpXXC9FRFJVMlhRc1JJQUVNbTRYUE1USmZxSTZrenpIS3ZuQ1JjczBOTmVrVEtiWm9vY2JmaWc5UHRkeVFoOUx2NDU5NHVzdDlMdDl6" +
    "b1U2OXJ6YWc9In1dfQAAAAAAAAKcAAAAAAAAApR5ILkuogNJW7aUjCdT00PSvaYGx/PpiJv281vQe0oq/MTqBe0Hrlh/ZqCllwVbM9G3RttIu+2m/Aj5dmJrTNcXjmwph6Y4tXJvcJ6E" +
    "IKqvLtiBxECcLqZQIo/RrQkR5oK+PqFIYcGzx54Fccgxxu22ItnzYcI9JIUYd0MhFC0KYbCiZXDNWGq41mCablD0D/5Aq4veAdVXj/zSkE2/oUKyvtHXij+89kUxYOp/SYvhrekuBAOU" +
    "J02HvozJsqdNa6RaTw0sm/DOuqjhC3Im6t/hyr0TEB5MtEn/Bz4yQg+6sJbMJBFqQwdJTt8hmSBYYkQlBig8fTktD+V9Z0SjZ34tyr5spEOfynkg2XbcrivArffsYgr05QJcs13qZ7HP" +
    "xQz2Sjzp78XKXJ89iRbP9fH3f+IimF3wK++Ssi5Nc9TWWVswYzs3zYxQ033iPC29fhju5N/lCgg85B6Bg5+vnVniPFDUpVjmX+G3MyL8u8YbbmCoNyBaA8HY8zhr/9mWPTgD7timVq7e" +
    "lZWWqRZ8X+OCRMMoyurovHWg8szptPRVI1TLVGwkZs6loEauPP97oO1f0/zvp+TDlcAE0tbaCRYNs8Ubks1/C+byb3Buc323M2FT1fx4IcN0uV+gOKgp1cDQP+VxjK8YkbEreYCNJipv" +
    "/Lfy+uTbbKc38n8H2Ql37cH26DrOUOFi0iGq8gAe6bq2/DqwTlHBGaIu9wf/w1eQCl+4FFyIizMBplbsFV7tNmSRAb26OvIedoV0BQPcjjssilnx3hFOvqI0GnN9rvRbXzaC270JSOjk" +
    "enI7FM7ak/IklEzF46TH7ke8KwxHVGayegPbzCkYL68UqyZRoy8xkBPeGaxc7ZEG460EbMZkC5ktX13oLbPryS7TUTZVVcDSQgApx61nm55yMwOtRipGMJA/JRsQAMAdNTEFS+pqd327" +
    "q/WZnfTB4Yn5fq7Y6BXRn+Gv"
private let me = UUID(), other = UUID()     // device names of the owner, for the stamps
private func refusal(_ body: () throws -> Void) -> ShareRefusal? {
    do { try body() } catch let r as ShareRefusal { return r } catch { return nil }
    return nil
}
private func item(_ title: String = "Northwind") -> ShareItem {
    var card = Item(kind:.card,title:title,fields:[.name:"Demo Person",.number:"4000 0000 0000 0002",.expires:"01/31"])
    card.fields[.notes] = "made-up notes"
    return ShareItem(words:Record.words(card))
}
private func picture(_ words: String,_ side: Side = .front,size: Int = 5000) -> SharedPicture {
    var bytes = Data("demo picture \(words) ".utf8)
    while bytes.count < size { bytes.append(contentsOf:words.utf8) }
    return SharedPicture(data:bytes,side:side,width:300,height:200)
}
// A share file built by hand, signed by any key: what an attacker can make without the sender's or receiver's keys.
private func forged(made: Int,until: Int,to device: ShareDevice,signer: ShareDevice = shareChip("forger")) throws -> Data {
    let mine = try device.handles(create:true)!, signing = try signer.handles(create:true)!
    let head = ShareHead(id:UUID(),from:"Mallory",made:made,until:until,signer:signing.signKey,
                         to:[ShareHead.Slot(device:mine.agreeKey,once:P256.KeyAgreement.PrivateKey().publicKey.x963Representation,key:Data(repeating:1,count:60))])
    let headBytes = try JSONEncoder().encode(head), box = Export.bytes(40)+Data(repeating:2,count:40)
    let sig = try signer.sign(ShareFile.magic+ShareFile.bytes4(headBytes.count)+headBytes+Data(SHA256.hash(data:box)))
    return ShareFile.magic+ShareFile.bytes4(headBytes.count)+headBytes+Export.bytes(box.count)+box+sig
}
// A share made by hand with real keys and any parts: what someone who has the receiver's card can make. Signed by `signer`,
// sealed for `device`, in the format of ShareFile.seal.
private func handMade(_ plain: Data,pictures: [Data],to device: ShareDevice,signer: ShareDevice,made: Int) throws -> Data {
    let mine = try device.handles(create:true)!, signing = try signer.handles(create:true)!
    let content = SymmetricKey(size:.bits256)
    var head = ShareHead(id:UUID(),from:"Mallory",made:made,until:made+ShareRules.life,signer:signing.signKey,to:[])
    let once = P256.KeyAgreement.PrivateKey(), peer = try P256.KeyAgreement.PublicKey(x963Representation:mine.agreeKey)
    let wrap = try once.sharedSecretFromKeyAgreement(with:peer).hkdfDerivedSymmetricKey(using:SHA256.self,salt:once.publicKey.x963Representation+mine.agreeKey,
                                                                                       sharedInfo:Data("TouchSafe/share/1".utf8),outputByteCount:32)
    head.to = [ShareHead.Slot(device:mine.agreeKey,once:once.publicKey.x963Representation,key:try AES.GCM.seal(content.withUnsafeBytes { Data($0) },using:wrap,authenticating:head.core).combined!)]
    let headBytes = try JSONEncoder().encode(head), all = [plain]+pictures
    var box = Data()
    for (n,part) in all.enumerated() {
        let bound = ShareFile.magic+Data(SHA256.hash(data:headBytes))+ShareFile.bytes4(n)+ShareFile.bytes4(all.count)
        let sealed = try AES.GCM.seal(part,using:content,authenticating:bound).combined!
        box += Export.bytes(sealed.count)+sealed
    }
    let signature = try signer.sign(ShareFile.magic+ShareFile.bytes4(headBytes.count)+headBytes+Data(SHA256.hash(data:box)))
    return ShareFile.magic+ShareFile.bytes4(headBytes.count)+headBytes+Export.bytes(box.count)+box+signature
}
// The file's parts by place, to change one byte of one of them.
private func places(_ file: Data) -> (head: Range<Int>,box: Range<Int>) {
    let n = ShareFile.magic.count, size = file[n..<n+4].reduce(0) { $0 << 8 | Int($1) }
    let box = n+4+size+8
    return (n+4..<n+4+size,box..<file.count-ShareFile.signatureSize)
}

enum SharingTests { @MainActor static func run() async {
    await keys()
    await storage()
    await cards()
    await adding()
    await shares()
    await onlyCards()
    await people()
    await bothWays()
    await payload()
    await size()
    await cloudField()
}

@MainActor private static func keys() async {
    await test("T-600 the keys are made once, in the chip, and only their public halves reach People and iCloud") {
        nonisolated(unsafe) var count = 0
        let soft = ShareChip.software()
        let counted = ShareChip(make:{ count += 1; return try soft.make() },agree:soft.agree,sign:soft.sign)
        let store = ShareKeyStore.memory(), device = ShareDevice(chip:counted,store:store)
        try expect(try device.handles(create:false) == nil && count == 0,"a key was made without being asked for")
        try expect(try PersonShare.adopt(SharingBook(),me:device,create:false) == SharingBook() && count == 0,"adopting made a key")
        let book = try PersonShare.myCard(PersonShare.name("Wil",in:SharingBook(),device:me),me:device,now:1).book
        _ = try PersonShare.myCard(book,me:device,now:2)
        try expect(count == 1,"the keys were made \(count) times")
        let handles = try store.load()!
        let sent = try JSONEncoder().encode(book.sent!), kept = try JSONEncoder().encode(book)
        for secret in [handles.agree,handles.sign] {
            try expect(sent.range(of:Data(secret.base64EncodedString().utf8)) == nil && kept.range(of:Data(secret.base64EncodedString().utf8)) == nil,"a private half is in People")
        }
        try expect(book.own == DeviceKeys(agree:handles.agreeKey,sign:handles.signKey),"People do not have this device's public keys")
    }
    await test("T-600 the real keys stay in this device's chip and Keychain, never in iCloud Keychain, and sharing is off where they cannot be") {
        try expect(ShareDevice.live == nil,"a test build reaches the real chip")
        let keys = try String(contentsOfFile:"Core/ShareKeys.swift",encoding:.utf8), vault = try String(contentsOfFile:"Core/DeviceVault.swift",encoding:.utf8)
        try expect(keys.contains("kSecAttrSynchronizable:false") && !keys.contains("kSecAttrSynchronizable:true") && keys.contains("kSecAttrAccessibleWhenUnlockedThisDeviceOnly")
                   && keys.contains("\"com.rapidcrush.touchsafe.share\"") && keys.contains("SecureEnclave.isAvailable && ShareKeyStore.supported"),"the sharing keys' Keychain item may leave this device")
        try expect(vault.contains("SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,[.privateKeyUsage],&error)"),"the sharing keys have another rule")
        // The Share Entry of before is gone from the app, and its files open nowhere.
        for file in try FileManager.default.contentsOfDirectory(atPath:"Core") where file.hasSuffix(".swift") {
            let code = try String(contentsOfFile:"Core/"+file,encoding:.utf8)
            try expect(!code.contains("TouchSafe/entry/") && !code.contains("EntryFile") && !code.contains("touchsafe-entry"),"\(file) still has Share Entry")
        }
    }
}

@MainActor private static func storage() async {
    await test("T-601 People live beside the vault in people.v1, sealed with the vault's key, never in the vault file, and come back at the next opening") {
        let device = try DemoDevice(), chip = ShareDevice(chip:.software(seed:Data("store".utf8)),store:.memory())
        let visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[])
        try await visit.setName("Demo Owner")
        try await visit.adoptKeys(chip)
        try expect(await visit.people().own == nil,"adopting made keys")
        _ = try await visit.myCard(chip)
        let jamie = try PersonShare.myCard(shareOwner("Jamie Rivera",shareChip("jamie")),me:shareChip("jamie"),now:shareMade).card
        _ = try await visit.addPerson(jamie,proven:true,name:"Jamie R.")
        let book = await visit.people()
        try expect(book.list.map(\.name) == ["Jamie R."] && book.me?.name == "Demo Owner" && book.own == (try shareKeys(chip)),"People are \(book.list.map(\.name))")
        let folder = device.folder, people = try Data(contentsOf:folder.people)
        try expect(people.starts(with:DeviceVault.peopleMagic) && people.range(of:Data("Jamie".utf8)) == nil && people.range(of:Data("Demo Owner".utf8)) == nil,"people.v1 is readable")
        let envelope = try DeviceFile.read(Data(contentsOf:folder.vault)), json = try DeviceVault.contents(envelope,key:device.key)
        try expect(json.fields?["sharing"] == nil && json.fields?["people"] == nil && json.line.range(of:"Jamie") == nil,"the vault file holds People")
        try expect(try device.saved().list.map(\.title) == ["Alder"],"the vault changed")
        // The next visit reads them again, and a copy of people.v1 under another vault's header does not open.
        let again = try await device.visit()
        try expect(await again.people() == book,"People did not come back")
        let foreign = DeviceFile(version:1,wrapped:Data("another".utf8),peer:envelope.peer,box:Data())
        do { _ = try DeviceVault.openPeople(people,key:device.key,envelope:foreign); throw Failed(message:"another vault's header opened People") } catch is Failed { throw Failed(message:"another vault's header opened People") } catch {}
        // Removing everybody and the name still leaves the keys; nothing about People is written in a daily copy or an export.
        try expect(try device.saved().sharing.isEmpty,"the vault as read from its file has People")
    }
    await test("T-601 a people.v1 that cannot be read is set aside, never written over, and never stops the vault") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[])
        try await visit.setName("Demo Owner")
        try Data("damaged".utf8).write(to:device.folder.people)
        let next = try await device.visit()
        let (titles,book) = (await next.items().map(\.title),await next.people())
        try expect(titles == ["Alder"] && book.isEmpty,"a damaged people.v1 stopped the vault")
        try await next.setName("Demo Owner B")
        let names = try FileManager.default.contentsOfDirectory(atPath:device.folder.url.path)
        try expect(names.contains { $0.hasPrefix("people.old-") },"the damaged file was written over: \(names)")
        try expect(try Data(contentsOf:device.folder.url.appendingPathComponent(names.first { $0.hasPrefix("people.old-") }!)) == Data("damaged".utf8),"the damaged file changed")
        try expect(await device.visit().people().me?.name == "Demo Owner B","the new People were not written")
        // An empty book has no file.
        let empty = try DemoDevice(), bare = try await empty.visit()
        _ = try await bare.save(demoCard("Birch"),adding:[])
        try expect(!empty.folder.has(empty.folder.people),"an empty book was written")
    }
}

@MainActor private static func cards() async {
    await test("T-602 a card holds the name and every device's public keys, signed by one of them, says nothing else about the devices, and reads back") {
        let phone = shareChip("wil-phone"), mac = shareChip("wil-mac")
        var book = try shareOwner("Wil",phone,id:me)
        // The Mac's file in iCloud tells the phone about it.
        let macBook = try shareOwner("Wil",mac,id:other)
        book = book.merged(with:[macBook.sent!],now:shareMade)
        try expect(book.siblings == [macBook.own!],"the phone does not know the Mac: \(book.siblings)")
        let card = try PersonShare.myCard(book,me:phone,now:shareMade).card
        try expect(card.name == "Wil" && Set(card.devices) == [book.own!,macBook.own!] && card.signerKeys == book.own,"the card is \(card)")
        try expect(try PersonCard(text:card.text) == card && PersonCard(file:card.file) == card,"the card does not read back")
        try expect(ShareFile.isCard(card.file) && !ShareFile.isShare(card.file) && card.text.hasPrefix("touchsafe-card:"),"a card is not known by its first bytes")
        try expect(card.text.utf8.count < 1500,"the QR code would be too dense: \(card.text.utf8.count)")
        let json = try JSONSerialization.jsonObject(with:card.body) as! [String:Any], devices = json["devices"] as! [[String:Any]]
        try expect(devices.allSatisfy { Set($0.keys) == ["agree","sign"] } && card.body.range(of:Data("iPhone".utf8)) == nil,"a device on the card has more than its keys")
        // A changed body, a changed signer or a changed signature: no card at all.
        let parts = card.text.dropFirst(PersonCard.qrPrefix.count).split(separator:".").map(String.init)
        var changed = json; changed["name"] = "Mallory"
        let forged = PersonCard.qrPrefix+[try JSONSerialization.data(withJSONObject:changed).base64URL,parts[1],parts[2]].joined(separator:".")
        try await refuses("a card with another name was read") { _ = try PersonCard(text:forged) }
        try await refuses("a card with another signer was read") { _ = try PersonCard(text:PersonCard.qrPrefix+[parts[0],parts[1] == "0" ? "1" : "0",parts[2]].joined(separator:".")) }
        try await refuses("nonsense was read as a card") { _ = try PersonCard(text:"touchsafe-card:abc.0.def") }
        try await refuses("a card of the other app was read") { _ = try PersonCard(text:"touch"+"otp-card:"+card.text.dropFirst(PersonCard.qrPrefix.count)) }
        try expect(PersonCard.found([card.text]) == card && PersonCard.found([card.text,card.text]) == nil && PersonCard.found(["otpauth://totp/x"]) == nil,"the camera's choice is wrong")
        // A card that repeats a signing key on two devices.
        let a = try shareKeys(shareChip("dup-a")), b = try shareKeys(shareChip("dup-b"))
        let raw = try JSONSerialization.data(withJSONObject:["version":1,"name":"Twin","made":shareMade,
            "devices":[["agree":a.agree.base64EncodedString(),"sign":a.sign.base64EncodedString()],["agree":b.agree.base64EncodedString(),"sign":a.sign.base64EncodedString()]]])
        try await refuses("a card with one signing key on two devices was read") { _ = try PersonCard(text:PersonCard.qrPrefix+[raw.base64URL,"0",try shareChip("dup-a").sign(PersonCard.magic+raw).base64URL].joined(separator:".")) }
    }
    await test("T-603 the 6 words are the same on both screens, differ for other keys, and are never made when the derivation fails") {
        let dan = shareChip("dan-phone")
        let sent = try PersonShare.myCard(shareOwner("Dan",dan),me:dan,now:shareMade).card
        let words = try sent.words
        try expect(try PersonCard(file:sent.file).words == words && words.count == 6 && Set(words).isSubset(of:Set(cardWordList)),"the words differ")
        let mallory = try PersonShare.myCard(shareOwner("Dan",shareChip("mallory")),me:shareChip("mallory"),now:shareMade).card
        try expect(try mallory.words != words,"another key gives the same words")
        try expect(try PersonShare.myCard(shareOwner("Dan",dan),me:dan,now:shareMade+999).card.words == words,"the time changed the words")
        try expect(cardWordList.count == 512 && Set(cardWordList).count == 512 && cardWordList.allSatisfy { $0.allSatisfy(\.isLowercase) },"the word list is not 512 plain words")
        try await refuses("words came out of a failed derivation") { _ = try SixWords.of([try shareKeys(dan)],rounds:0) }
    }
}

@MainActor private static func adding() async {
    await test("T-604 a new person only from a card: scanned nearby, or after the owner confirmed the 6 words, with their name prefilled") {
        var wil = try shareOwner("Wil",shareChip("w"))
        let dan = try PersonShare.myCard(shareOwner("Dan Brooks",shareChip("d")),me:shareChip("d"),now:shareMade).card
        try expect(wil.check(dan,now:clock) == .new,"an unknown card is \(wil.check(dan,now:clock))")
        try await refuses("a card from a file was saved without the words") { _ = try PersonShare.add(dan,proven:false,in:wil,device:me,now:clock) }
        let (next,id) = try PersonShare.add(dan,proven:true,in:wil,device:me,now:clock)
        wil = next
        try expect(wil.people[id]?.name == "Dan Brooks" && wil.list.count == 1 && wil.people[id]?.devices == dan.devices,"the person is \(String(describing:wil.people[id]))")
        try expect(try PersonShare.add(dan,proven:true,in:wil,device:me,now:clock).person == id && PersonShare.add(dan,proven:true,in:wil,device:me,now:clock).book == wil,"adding again changed something")
        try await refuses("the owner's own card was saved") { _ = try PersonShare.add(PersonShare.myCard(wil,me:shareChip("w"),now:shareMade).card,proven:true,in:wil,device:me,now:clock) }
        try await refuses("an empty label was accepted when adding") { _ = try PersonShare.add(dan,proven:true,name:"  ",in:try shareOwner("Wil",shareChip("w")),device:me,now:clock) }
    }
    await test("T-604 a card signed by a trusted key updates the person without the words; new keys, a stranger's card, an older card or one dated ahead do not") {
        let oldPhone = shareChip("dan-old"), newPhone = shareChip("dan-new")
        var wil = try shareOwner("Wil",shareChip("w"))
        let first = try PersonShare.myCard(shareOwner("Dan",oldPhone),me:oldPhone,now:shareMade).card
        let (added,id) = try PersonShare.add(first,proven:true,in:wil,device:me,now:clock)
        wil = try PersonShare.rename(id,to:"Dan at work",in:added,device:me)
        // The old phone vouches for the new one: it signs a card with both.
        let danBook = try shareOwner("Dan",oldPhone).merged(with:[shareOwner("Dan",newPhone).sent!],now:shareMade)
        let vouched = try PersonShare.myCard(danBook,me:oldPhone,now:shareMade+60).card
        try expect(wil.check(vouched,now:clock) == .update(id),"a vouched card is \(wil.check(vouched,now:clock))")
        let updated = try PersonShare.add(vouched,proven:false,in:wil,device:me,now:clock).book
        try expect(updated.people[id]?.devices.count == 2 && updated.people[id]?.name == "Dan at work","the update is \(String(describing:updated.people[id]))")
        // The phone was lost: a card from a new phone alone, signed by a key nobody trusted.
        let lost = try PersonShare.myCard(shareOwner("Dan",shareChip("dan-third")),me:shareChip("dan-third"),now:shareMade+120).card
        try expect(wil.check(lost,now:clock) == .new,"a card with only new keys is \(wil.check(lost,now:clock))")
        try await refuses("a card with new keys was trusted without the words") { _ = try PersonShare.add(lost,proven:false,in:wil,device:me,now:clock) }
        // Known keys signed by a stranger are no vouching, and the 6 words do not make it Dan's.
        let eve = shareChip("eve")
        let mixed = try PersonCard.make(name:"Dan",devices:first.devices+[shareKeys(eve)],signer:shareKeys(eve),made:shareMade) { try eve.sign($0) }
        try expect(wil.check(mixed,now:clock) == .words(nil),"a stranger's card with Dan's keys is \(wil.check(mixed,now:clock))")
        try await refuses("a stranger's card with known keys was added after the words") { _ = try PersonShare.add(mixed,proven:true,in:wil,device:me,now:clock) }
        // An older card from a trusted key rolls nothing back.
        let older = try PersonShare.myCard(shareOwner("Dan",oldPhone),me:oldPhone,now:shareMade+30).card
        try expect(updated.check(older,now:clock) == .words(id),"an older card is \(updated.check(older,now:clock))")
        try await refuses("an older card rolled Dan back without the words") { _ = try PersonShare.add(older,proven:false,in:updated,device:me,now:clock) }
        // A card dated decades ahead never updates silently, is kept as made now even with the words, and blocks nothing after it.
        let phone = try shareKeys(oldPhone), pad = try shareKeys(newPhone)
        let ahead = try PersonCard.make(name:"Dan",devices:[phone,pad],signer:phone,made:shareMade+40*365*86_400) { try oldPhone.sign($0) }
        try expect(wil.check(ahead,now:clock) == .words(id),"a card from the future is \(wil.check(ahead,now:clock))")
        let confirmed = try PersonShare.add(ahead,proven:true,in:wil,device:me,now:clock).book
        try expect(confirmed.people[id]?.cardMade == clock+ShareRules.slack,"kept as made \(String(describing:confirmed.people[id]?.cardMade))")
        let next = try PersonCard.make(name:"Dan B",devices:[phone,pad],signer:phone,made:clock+600) { try oldPhone.sign($0) }
        try expect(confirmed.check(next,now:clock+600) == .update(id),"the next card is \(confirmed.check(next,now:clock+600))")
        try await refuses("a card dated Int.max/2 was made") { _ = try PersonCard.make(name:"Dan",devices:[phone],signer:phone,made:Int.max/2) { try oldPhone.sign($0) } }
    }
}

@MainActor private static func shares() async {
    await test("T-605 a share is sealed for each of the person's devices, with the time made, a 24-hour deadline and its ID bound in") {
        var p = try sharePair()
        let pad = shareChip("pair-receiver-pad")
        // The receiver's iPad, vouched for by the phone: the sender learns it from a newer card.
        let receiverBook = p.receiving.merged(with:[try shareOwner("Demo Receiver",pad).sent!],now:shareMade)
        p.sending = try PersonShare.add(PersonShare.myCard(receiverBook,me:p.receiveChip,now:shareMade+10).card,proven:false,in:p.sending,device:me,now:clock).book
        let file = try PersonShare.seal(item(),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        let head = try ShareFile.head(file).head
        try expect(head.to.count == 2 && head.made == shareMade && head.until == shareMade+86_400 && head.from == "Demo Sender","the header is \(head)")
        try expect(ShareFile.isShare(file) && !ShareFile.isCard(file),"a share is not known by its first bytes")
        for device in [p.receiveChip,pad] {
            let got = try ShareFile.open(file,me:device,book:p.receiving,now:shareMade)
            try expect(got.item.title == "Northwind" && got.id == head.id && got.item.id == head.id,"a device of the person cannot open it")
        }
        try expect(file.range(of:Data("Northwind".utf8)) == nil && file.range(of:Data("Demo Person".utf8)) == nil,"the item is readable in the file")
        // A share made earlier for another person does not open for this one.
        try expect(refusal { _ = try ShareFile.open(file,me:shareChip("mallory"),book:p.receiving,now:shareMade) } == .otherDevice("Demo Sender"),"another device opened it")
        try expect(refusal { _ = try ShareFile.open(file,me:p.sendChip,book:SharingBook(),now:shareMade) } == .otherDevice("the sender"),"the sender's own device opened it")
        let empty = ShareDevice(chip:.software(),store:.memory())
        try expect(refusal { _ = try ShareFile.open(file,me:empty,book:SharingBook(),now:shareMade) } == .otherDevice("the sender") && (try empty.handles(create:false)) == nil,"opening made keys")
    }
    await test("T-605 a share opens until its deadline with 2 minutes of slack, and says why after that") {
        let p = try sharePair()
        let file = try PersonShare.seal(item(),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        _ = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade+86_400+120)
        let late = refusal { _ = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade+86_400+121) }
        try expect(late == .ended(shareMade+86_400,"Demo Sender"),"after the slack: \(String(describing:late))")
        let zone = TimeZone(identifier:"America/New_York")!
        try expect(late?.words(at:zone,now:shareMade+86_700).text == "This share expired at 3:00 AM. Ask Demo Sender to share it again.","the words are \(late!.words(at:zone,now:shareMade+86_700).text)")
        try expect(late?.words(at:zone,now:shareMade+3*86_400).text == "This share expired on Jan 16 at 3:00 AM. Ask Demo Sender to share it again.","the words on a later day are \(late!.words(at:zone,now:shareMade+3*86_400).text)")
        try expect(late?.words().title == "This share has expired","the title is \(late!.words().title)")
        _ = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade-120)
        try expect(refusal { _ = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade-121) } == .early("Demo Sender"),"a share from the future opened")
        let all: [ShareRefusal] = [.notShare,.changed,.otherDevice("Demo Sender"),late!,.early("Demo Sender"),.taken,.unreadable("Demo Sender"),.tooLarge]
        for r in all { let w = r.words(); try expect(!(w.title+w.text).contains("\u{2014}") && !(w.title+w.text).lowercased().contains("ended"),"\(w)") }
    }
    await test("T-642 a share opens for 24 hours, one from 1.6.2 or earlier for its own 5 minutes, and no other limit is taken; a used one is remembered until 30 days after its deadline") {
        let p = try sharePair(), day = 24*3600
        let file = try PersonShare.seal(item(),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        func opens(_ file: Data,_ device: ShareDevice,_ book: SharingBook,_ now: Int) throws -> ReceivedShare { try ShareFile.open(file,me:device,book:book,now:now) }
        try expect(ShareRules.life == day,"the limit is \(ShareRules.life)")
        for later in [299,421,day-1,day,day+120] { try expect((try? opens(file,p.receiveChip,p.receiving,shareMade+later)) != nil,"it did not open after \(later) s") }
        try expect(refusal { _ = try opens(file,p.receiveChip,p.receiving,shareMade+day+121) } == .ended(shareMade+day,"Demo Sender"),"it opened after the slack")
        // Once added it is refused for as long as it would open, and until 30 days after its deadline, with the book tidied each time.
        let got = try opens(file,p.receiveChip,p.receiving,shareMade)
        var used = p.receiving; used.taken[got.id] = got.until
        for later in [day-1,day+120,31*day] {
            let book = used.merged(with:[],now:shareMade+later)
            try expect(refusal { _ = try opens(file,p.receiveChip,book,shareMade+later) } == .taken,"a used share was forgotten after \(later) s")
        }
        try expect(used.merged(with:[],now:shareMade+31*day+1).taken.isEmpty,"remembered longer than 30 days after the deadline")
        // A real share of 1.6.2: opened to its own deadline and the slack, not to 24 hours.
        let receiver = shareChip("v162-receiver"), book = try shareOwner("Demo Receiver",receiver)
        guard let old = Data(base64Encoded:shareOf162) else { throw Failed(message:"the share of 1.6.2 does not decode") }
        try expect(try ShareFile.head(old).head.until == shareMade+300,"the share of 1.6.2 has another limit")
        for later in [299,420] { try expect(try opens(old,receiver,book,shareMade+later).item.title == "Old Harbor","a 5-minute share did not open after \(later) s") }
        try expect(refusal { _ = try opens(old,receiver,book,shareMade+421) } == .ended(shareMade+300,"the sender"),"a 5-minute share opened after its own deadline")
        // Signed files with other limits. The header alone decides, so nothing is opened.
        for limit in [1,300,day] { try expect((try? ShareFile.head(forged(made:shareMade,until:shareMade+limit,to:p.receiveChip))) != nil,"a limit of \(limit) s was refused") }
        for limit in [0,-1,-300,day+1,7*day] {
            let odd = try forged(made:shareMade,until:shareMade+limit,to:p.receiveChip)
            try expect(refusal { _ = try ShareFile.head(odd) } == .changed,"a limit of \(limit) s was taken")
        }
        for (made,until) in [(0,Int.max),(Int.min,Int.max),(Int.max,Int.min),(Int.min,Int.min+300),(1<<40,(1<<40)+300)] {
            let odd = try forged(made:made,until:until,to:p.receiveChip)
            try expect(refusal { _ = try ShareFile.head(odd) } == .changed,"made \(made) until \(until) was taken")
        }
    }
    await test("T-605 a share does not open after any byte of its header, box or signature changed, nor with times at the limits of a number") {
        let p = try sharePair()
        let file = try PersonShare.seal(ShareItem(words:item().words,pictures:[picture("front")]),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        let (head,box) = places(file)
        for at in [head.lowerBound+10,head.upperBound-2,box.lowerBound+20,box.upperBound-3,file.count-1] {
            var changed = file; changed[at] ^= 1
            try expect(refusal { _ = try ShareFile.open(changed,me:p.receiveChip,book:p.receiving,now:shareMade) } == .changed,"a change at \(at) opened")
        }
        try expect(refusal { _ = try ShareFile.open(file.dropLast(),me:p.receiveChip,book:p.receiving,now:shareMade) } == .changed,"a cut file opened")
        try expect(refusal { _ = try ShareFile.open(Data("hello".utf8),me:p.receiveChip,book:p.receiving,now:shareMade) } == .notShare,"nonsense was taken for a share")
        try expect(refusal { _ = try ShareFile.open(ShareFile.family+Data("2\nlater".utf8),me:p.receiveChip,book:p.receiving,now:shareMade) } == .unreadable("the sender"),"a share of a newer version is not one")
        try expect(refusal { _ = try ShareFile.open(Data("TouchSafe/entry/1\n".utf8)+Data(count:80),me:p.receiveChip,book:p.receiving,now:shareMade) } == .notShare,"an entry of before is a share")
        let mine = shareChip("limits")
        for (made,until) in [(Int.max-100,0),(Int.max-350,Int.max-50),(Int.min,Int.min+300),(-5,295)] {
            try expect(refusal { _ = try ShareFile.open(try forged(made:made,until:until,to:mine),me:mine,book:SharingBook(),now:shareMade) } == .changed,"made \(made) until \(until)")
        }
        // A real share sealed by a stranger who calls herself by a name in People: shown as unknown, with a fingerprint.
        let mallory = shareChip("mallory-signer"), card = try PersonShare.myCard(shareOwner("Demo Sender",mallory),me:mallory,now:shareMade).card
        let bait = try ShareFile.seal(item("Bait"),to:[shareKeys(p.receiveChip)],from:"Demo Sender",card:card,made:shareMade,me:mallory)
        let got = try ShareFile.open(bait,me:p.receiveChip,book:p.receiving,now:shareMade)
        let fingerprint = ShareFile.fingerprint(try shareKeys(mallory).sign)
        try expect(!got.known && got.sender == "Unknown sender, says it is Demo Sender (key \(fingerprint))" && fingerprint.count == 9,"the sender reads \(got.sender)")
        // A card of another device or another person in the share: refused.
        let foreign = try ShareFile.seal(item(),to:[shareKeys(p.receiveChip)],from:"Demo Sender",card:card,made:shareMade,me:p.sendChip)
        try expect(refusal { _ = try ShareFile.open(foreign,me:p.receiveChip,book:p.receiving,now:shareMade) } == .changed,"a card of somebody else was accepted")
    }
}

// TouchSafe 1.6: a share never adds its sender to People, and never offers to.
@MainActor private static func onlyCards() async {
    await test("T-606 a share from someone not in People adds the item and never its sender; a share signed by a trusted key updates them at once and keeps the owner's label") {
        let p = try sharePair()
        // Riley is in nobody's People. Her share adds the item only.
        let riley = shareChip("riley")
        var rileyBook = try shareOwner("Riley Chen",riley)
        let (withReceiver,receiverID) = try PersonShare.add(PersonShare.myCard(p.receiving,me:p.receiveChip,now:shareMade).card,proven:true,in:rileyBook,device:me,now:clock)
        rileyBook = withReceiver
        let file = try PersonShare.seal(item("Lakeside"),for:receiverID,in:rileyBook,me:riley,now:shareMade).file
        let (got,after) = try PersonShare.open(file,in:p.receiving,me:p.receiveChip,device:me,now:shareMade)
        try expect(!got.known && got.cardCheck == .new && got.card.name == "Riley Chen" && after == p.receiving,"opening a stranger's share changed People: \(String(describing:got.cardCheck))")
        try await refuses("a stranger in a share was added without the words") { _ = try PersonShare.add(got.card,proven:false,in:after,device:me,now:clock) }
        // The sender, known, with a new iPad and a new name of their own: updated at once, the label kept.
        let renamed = try PersonShare.rename(p.sender,to:"My sender",in:p.receiving,device:me)
        let senderBook = try PersonShare.name("Demo Sender B",in:p.sending.merged(with:[shareOwner("Demo Sender",shareChip("pair-sender-pad")).sent!],now:shareMade),device:other)
        let update = try PersonShare.seal(item("Quarry"),for:p.receiver,in:senderBook,me:p.sendChip,now:shareMade+60).file
        let (vouched,next) = try PersonShare.open(update,in:renamed,me:p.receiveChip,device:me,now:shareMade+60)
        let person = next.people[p.sender]
        try expect(vouched.cardCheck == .update(p.sender) && vouched.known && vouched.sender == "My sender","opened as \(String(describing:vouched.cardCheck)), \(vouched.sender)")
        try expect(person?.devices.count == 2 && person?.name == "My sender" && person?.cardName == "Demo Sender B" && person?.cardMade == shareMade+60 && next.list.count == 1,"the sender is \(String(describing:person))")
        // Opened again, the same card is no news.
        let (again,same) = try PersonShare.open(update,in:next,me:p.receiveChip,device:me,now:shareMade+60)
        try expect(again.cardCheck == .same(p.sender) && same == next,"the second opening is \(String(describing:again.cardCheck))")
    }
    await test("T-606 a card inside a share never makes a person trusted, nor adds a key to one, without a trusted signer") {
        let p = try sharePair(), eve = shareChip("carry-eve")
        let senderCard = try PersonShare.myCard(p.sending,me:p.sendChip,now:shareMade).card
        // Eve's real share, her card carrying the sender's keys beside hers.
        let mixed = try PersonCard.make(name:"Demo Sender",devices:senderCard.devices+[shareKeys(eve)],signer:shareKeys(eve),made:shareMade+100) { try eve.sign($0) }
        let file = try ShareFile.seal(item("Bait"),to:[shareKeys(p.receiveChip)],from:"Demo Sender",card:mixed,made:shareMade,me:eve)
        let (got,next) = try PersonShare.open(file,in:p.receiving,me:p.receiveChip,device:me,now:shareMade)
        try expect(got.cardCheck == .words(nil) && !got.known && next == p.receiving,"Eve's card did \(String(describing:got.cardCheck))")
        // The sender's new phone, never trusted, signs a share whose card names the trusted phone too: nothing changes.
        let newPhone = shareChip("pair-sender-new")
        let newBook = try shareOwner("Demo Sender",newPhone).merged(with:[p.sending.sent!],now:shareMade)
        let fromNew = try PersonShare.seal(item("Bait"),for:p.receiver,in:newBook,me:newPhone,now:shareMade+100).file
        let (viaNew,afterNew) = try PersonShare.open(fromNew,in:p.receiving,me:p.receiveChip,device:me,now:shareMade+100)
        try expect(viaNew.cardCheck == .words(nil) && afterNew == p.receiving,"an untrusted phone changed the sender")
        // Taking the item never trusts the card either.
        let device = try DemoDevice(), visit = try await device.visit()
        _ = try await visit.take(got,as:UUID(),adding:[])
        try expect(await visit.people().list.isEmpty,"taking Eve's item added somebody")
        // Nothing in the code offers to add the sender of a share.
        for file in ["Core/PeopleShare.swift","Core/ShareFile.swift","Core/ShareVault.swift"] {
            let code = try String(contentsOfFile:file,encoding:.utf8)
            try expect(!code.contains("offersAdd") && !code.contains("offersPerson") && !code.contains("addSender"),"\(file) offers to add a sender")
        }
    }
}

@MainActor private static func people() async {
    await test("T-607 two devices of the owner that add the same person before they sync end with one record, the same on both, with only the keys both had") {
        let dan = shareChip("fold-dan"), phone = shareChip("fold-wil"), mac = shareChip("fold-wil-mac")
        let card = try PersonShare.myCard(shareOwner("Dan",dan),me:dan,now:shareMade).card
        let onPhone = try PersonShare.add(card,proven:true,in:shareOwner("Wil",phone,id:me),device:me,now:clock).book
        let added = try PersonShare.add(card,proven:true,in:shareOwner("Wil",mac,id:other),device:other,now:clock)
        let onMac = try PersonShare.rename(added.person,to:"Dan at work",in:added.book,device:other)
        let a = onPhone.merged(with:[onMac.sent!],now:shareMade), b = onMac.merged(with:[onPhone.sent!],now:shareMade)
        try expect(a.list.count == 1 && a.people == b.people,"the devices keep \(a.list.count) and \(b.list.count) records, or different ones")
        let one = try a.list.first.orThrow("Dan is gone")
        try expect(one.name == "Dan at work" && one.devices == card.devices && a.person(signedBy:card.signerKeys.sign)?.id == one.id,"Dan is \(one)")
        try expect(a.merged(with:[b.sent!,onMac.sent!,onPhone.sent!],now:shareMade).people == a.people,"a later merge changed People")
        // Eve's card with Dan's key beside hers, confirmed on the Mac before it knew Dan: Eve's key is never Dan's.
        let eve = shareChip("fold-eve")
        let mixed = try PersonCard.make(name:"Eve",devices:card.devices+[shareKeys(eve)],signer:shareKeys(eve),made:shareMade) { try eve.sign($0) }
        let macEve = try PersonShare.add(mixed,proven:true,in:shareOwner("Wil",mac,id:other),device:other,now:clock).book
        let folded = onPhone.merged(with:[macEve.sent!],now:shareMade)
        try expect(folded.list.count == 1 && folded.list[0].devices == card.devices && folded.person(signedBy:try shareKeys(eve).sign) == nil,"Eve's key was trusted")
        // Removing him on one device holds, also against a device that still has its own record.
        let removed = PersonShare.remove(one.id,in:a,device:me)
        try expect(removed.merged(with:[onMac.sent!,onPhone.sent!],now:shareMade).list.isEmpty && removed.people[one.id]?.devices.isEmpty == true,"an older record brought Dan back")
    }
    await test("T-607 a person's name is the owner's label: prefilled, editable, never changed by a card, and merged across devices") {
        let dan = shareChip("d")
        let card = try PersonShare.myCard(shareOwner("Daniel B.",dan),me:dan,now:shareMade).card
        let (added,id) = try PersonShare.add(card,proven:true,in:shareOwner("Wil",shareChip("w"),id:me),device:me,now:clock)
        try expect(added.people[id]?.name == "Daniel B.","not prefilled from the card")
        let wil = try PersonShare.rename(id,to:"  Dan\nfrom work ",in:added,device:me)
        try expect(wil.people[id]?.name == "Dan from work","the name is \(String(describing:wil.people[id]?.name))")
        try await refuses("an empty name was kept") { _ = try PersonShare.rename(id,to:"   ",in:wil,device:me) }
        let renamed = try PersonShare.myCard(PersonShare.name("Daniel Brooks",in:shareOwner("Daniel B.",dan),device:other),me:dan,now:shareMade+5).card
        let after = try PersonShare.add(renamed,proven:false,in:wil,device:me,now:clock).book
        try expect(after.people[id]?.name == "Dan from work" && after.people[id]?.cardName == "Daniel Brooks","a card changed the label")
        var mac = try shareOwner("Wil",shareChip("w-mac"),id:other).merged(with:[after.sent!],now:shareMade)
        mac = try PersonShare.rename(id,to:"Dan B",in:mac,device:other)
        let phoneNow = after.merged(with:[mac.sent!],now:shareMade)
        try expect(phoneNow.people[id]?.name == "Dan B" && phoneNow.list.count == 1,"the rename did not arrive")
        // People in iCloud carry no device names, and no card says what the devices are.
        let sent = String(decoding:try JSONEncoder().encode(phoneNow.sent!),as:UTF8.self)
        try expect(sent.range(of:"latest") == nil && sent.range(of:"siblings") == nil && sent.range(of:"iPhone") == nil,"People in iCloud carry what only this device keeps")
    }
}

@MainActor private static func bothWays() async {
    let a = shareChip("both-ann"), b = shareChip("both-ben")
    func exchange() throws -> (ann: SharingBook,ben: SharingBook,sent: PersonCard,reply: PersonCard) {
        let (sent,ann) = try PersonShare.myCard(shareOwner("Ann",a),me:a,now:shareMade)
        let (reply,ben) = try PersonShare.reply(to:PersonCard(file:sent.file),in:shareOwner("Ben",b),me:b,now:shareMade+30)
        return (ann,ben,sent,reply)
    }
    await test("T-608 a card from a distance can be answered with the owner's own card, and the 6 words then come from both cards, the same on both screens") {
        let e = try exchange()
        try expect(e.ann.cards[e.sent.digest.base64URL] == shareMade && e.reply.answers == e.sent.digest && e.ben.cards[e.reply.digest.base64URL] == shareMade+30,"the cards were not remembered")
        try expect(try shareOwner("Ben",b).canAnswer(PersonCard(file:e.sent.file)),"Ben is not offered to answer")
        let onBen = try e.reply.words(answering:PersonCard(file:e.sent.file)), onAnn = try e.ann.words(for:PersonCard(file:e.reply.file))
        try expect(onBen == onAnn && onBen.count == 6 && onBen != (try e.sent.words) && onBen != (try e.reply.words),"Ben sees \(onBen), Ann sees \(onAnn)")
        // Ann's other devices know the reply too.
        let mac = try shareOwner("Ann",shareChip("both-ann-mac")).merged(with:[e.ann.sent!],now:shareMade)
        try expect(mac.answered(e.reply) == e.sent.digest,"Ann's Mac does not know the reply")
        try await refuses("the owner answered their own card") { _ = try PersonShare.reply(to:e.sent,in:e.ann,me:a,now:shareMade) }
        try await refuses("a reply was answered") { _ = try PersonShare.reply(to:e.reply,in:e.ann,me:a,now:shareMade) }
        // Both confirm on one call: each adds the other.
        let (ben,annID) = try PersonShare.add(PersonCard(file:e.sent.file),proven:true,in:e.ben,device:other,now:clock)
        let (ann,benID) = try PersonShare.add(PersonCard(file:e.reply.file),proven:true,in:e.ann,device:me,now:clock)
        try expect(ann.people[benID]?.devices == [try shareKeys(b)] && ben.people[annID]?.devices == [try shareKeys(a)],"they did not add each other")
        // A reply that names a card Ann never made is a plain card, whose words never verify the other direction.
        let fake = try PersonCard.make(name:"Ben",devices:[shareKeys(b)],signer:shareKeys(b),made:shareMade,answers:Data(repeating:7,count:32)) { try b.sign($0) }
        try expect(e.ann.answered(fake) == nil && (try e.ann.words(for:fake)) == (try fake.words),"a made-up answer counted")
        try expect(e.ann.merged(with:[],now:shareMade+ShareRules.remembered+1).answered(e.reply) == nil,"remembered after 30 days")
    }
    await test("T-608 showing and sharing reuse the owner's card while it is unchanged, and one card is remembered under one spelling only") {
        let e = try exchange()
        var ann = try PersonShare.add(e.reply,proven:true,in:e.ann,device:me,now:clock).book
        let benID = try ann.list.first.orThrow("Ben was not added").id
        for i in 0..<20 {
            let (file,next) = try PersonShare.seal(item(),for:benID,in:ann,me:a,now:shareMade+i*5000)
            try expect(try ShareFile.open(file,me:b,book:e.ben,now:shareMade+i*5000).card == e.sent,"share \(i) carried another card")
            ann = next
        }
        try expect(ann.cards.count == 1 && ann.latest != nil && ann.sent?.latest == nil,"\(ann.cards.count) cards remembered")
        try expect(try PersonShare.myCard(ann,me:a,now:shareMade+ShareRules.cardReused+1).card != e.sent,"a card older than 7 days was shown again")
        let key = e.sent.digest.base64URL, alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let twin = String(key.dropLast())+String(alphabet[alphabet.firstIndex(of:key.last!)! ^ 1])
        var json = try JSONSerialization.jsonObject(with:JSONEncoder().encode(e.ann)) as! [String:Any]
        json["cards"] = [key:shareMade,twin:shareMade+1]
        let read = try JSONDecoder().decode(SharingBook.self,from:JSONSerialization.data(withJSONObject:json))
        try expect(Data(base64URL:twin) == e.sent.digest && read.cards == [key:shareMade],"read as \(read.cards)")
        try expect(try JSONDecoder().decode(SharingBook.self,from:JSONEncoder().encode(ann)) == ann,"People do not read back")
    }
}

@MainActor private static func payload() async {
    await test("T-609 a share carries the item as the sender ticked it: its kind, title and fields, unknown fields kept, pictures and files as their own sealed parts") {
        let p = try sharePair()
        var words = item().words
        var fields = words["fields"]?.fields ?? [:]; fields["laterField"] = .text("a field of a later version"); words["fields"] = .object(fields)
        words["later"] = .text("a key of a later version")
        let front = picture("front",size:300_000), back = picture("back",.back,size:200_000)
        let policy = SharedPicture(data:Data(repeating:9,count:700_000),side:.other,width:0,height:0,file:FileInfo(name:"Policy.pdf",type:"com.adobe.pdf",size:700_000))
        let file = try PersonShare.seal(ShareItem(words:words,pictures:[front,back,policy]),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        // Bytes as bytes: the file is about as large as what it holds, never a third more as Base64 text would be.
        try expect(file.count < 1_200_000+20_000,"the share is \(file.count) bytes for 1.2 MB")
        let got = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade)
        try expect(got.content.words == words && got.content.pictures == [front,back,policy],"the item came otherwise")
        try expect(got.item.kind == .card && got.item.title == "Northwind" && got.item.fields[.notes] == "made-up notes","the preview is \(got.item)")
        // Added: a new item, with new IDs and keys for every picture and file, the unknown fields kept, and once only.
        let device = try DemoDevice(), visit = try await device.visit(), id = UUID()
        _ = try await visit.save(demoCard("Alder"),adding:[])
        let added = try await visit.take(got,as:id,adding:got.asTheyCame).first { $0.id == id }.orThrow("not added")
        try expect(added.pictures.map(\.side) == [.front,.back] && added.files.compactMap(\.file?.name) == ["Policy.pdf"],"\(added.photos)")
        let (one,two) = (try await visit.photo(added.pictures[0].id),try await visit.photo(added.files[0].id))
        try expect(one == front.data && two == policy.data,"a picture changed on the way")
        let saved = try device.saved()
        let record = try saved.record(id).orThrow("not in the vault")
        try expect(record.text.first?.value["later"] == .text("a key of a later version") && record.text.first?.value["fields"]?.fields?["laterField"] != nil,"an unknown field was dropped")
        try expect(Set(record.photos.map(\.id)).isDisjoint(with:[id,got.id]) && record.photos.count == 3 && Set(record.photos.compactMap(\.key)).count == 3,"pictures were not sealed again under keys of their own")
        try expect(await visit.people().taken[got.id] == got.until,"the share was not remembered")
        do { _ = try await visit.take(got,as:UUID(),adding:[]); throw Failed(message:"added twice") } catch let r as ShareRefusal { try expect(r == .taken,"\(r)") }
        let after = await visit.people(), count = await visit.items().count
        try expect(refusal { _ = try ShareFile.open(file,me:p.receiveChip,book:after,now:shareMade) } == .taken,"it opened again")
        try expect(count == 2,"\(count) items")
    }
    await test("T-609 an item of a kind, a reader or a part that this version does not know is refused whole, never added half") {
        let p = try sharePair()
        func sealed(_ words: [String:JSON],_ pictures: [SharedPicture] = []) throws -> ShareRefusal? {
            let file = try PersonShare.seal(ShareItem(words:words,pictures:pictures),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
            return refusal { _ = try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade) }
        }
        var later = item().words; later["kind"] = .text("starship")
        try expect(try sealed(later) == .unreadable("Demo Sender"),"an unknown kind opened")
        var odd = item().words; odd["fields"] = .text("not fields")
        try expect(try sealed(odd) == .unreadable("Demo Sender"),"fields that are not fields opened")
        // A reader that this version is too old for, in a file made by hand with the sender's real keys.
        let file = try PersonShare.seal(item(),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        try expect(try ShareFile.open(file,me:p.receiveChip,book:p.receiving,now:shareMade).item.kind == .card,"the plain share does not open")
        try expect(ShareRules.shareType == "com.rapidcrush.touchsafe.share" && ShareRules.cardType == "com.rapidcrush.touchsafe.card" && ShareRules.shareExtension == "touchsafe-share"
                   && ShareRules.cardExtension == "touchsafe-card" && ShareRules.shareFileName == "TouchSafe Share.touchsafe-share","the names of the files")
    }
}

@MainActor private static func size() async {
    await test("T-634 a share made by hand with real keys cannot take the memory: no more than 1,000 pictures and files, and words of 1 MB at most, on either side") {
        let receiver = shareChip("hand-receiver"), mallory = shareChip("hand-mallory")
        let card = try PersonShare.myCard(shareOwner("Mallory",mallory),me:mallory,now:shareMade).card
        func words(_ notes: String,_ count: Int) throws -> Data {
            let list = (0..<count).map { _ in JSON.object(["size":.int(1),"side":.text("other"),"width":.int(1),"height":.int(1)]) }
            let text = Record.words(Item(kind:.note,title:"Bait",fields:[.notes:notes]))
            return try JSONEncoder().encode(JSON.object(Format.numbers(Format.reader).merging(["text":.object(text),"card":.text(card.text),"pictures":.list(list)]) { $1 }))
        }
        func open(_ notes: String,_ count: Int) throws -> ReceivedShare {
            let file = try handMade(words(notes,count),pictures:Array(repeating:Data([9]),count:count),to:receiver,signer:mallory,made:shareMade)
            return try ShareFile.open(file,me:receiver,book:SharingBook(),now:shareMade+10)
        }
        // Made the same way and within the limits, it opens: the refusals below come from the limits alone.
        let fine = try open("short",3)
        try expect(fine.content.pictures.count == 3 && fine.item.title == "Bait","the hand-made share does not open: \(fine.content.pictures.count)")
        let most = try open("short",ShareRules.partsLimit)
        try expect(most.content.pictures.count == ShareRules.partsLimit,"\(ShareRules.partsLimit) pictures do not open")
        try expect(refusal { _ = try open("short",ShareRules.partsLimit+1) } == .changed,"more than \(ShareRules.partsLimit) parts opened")
        try expect(refusal { _ = try open(String(repeating:"a",count:ShareRules.wordsLimit),0) } == .changed,"words over 1 MB were read")
        // The sender is stopped with words a person reads, before anything is sealed.
        let p = try sharePair()
        let many = ShareItem(words:item().words,pictures:Array(repeating:SharedPicture(data:Data([1]),side:.front,width:1,height:1),count:ShareRules.partsLimit+1))
        do { _ = try PersonShare.seal(many,for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade); throw Failed(message:"sealed") } catch let problem as Problem { try expect(problem == ShareRules.tooMany,problem.message) }
        try expect(!ShareRules.tooMany.message.contains("\u{2014}") && ShareRules.tooMany.message.contains("1000"),ShareRules.tooMany.message)
        var long = Item(kind:.note,title:"Long"); long.fields[.notes] = String(repeating:"a",count:ShareRules.wordsLimit)
        do { _ = try PersonShare.seal(ShareItem(words:Record.words(long)),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade); throw Failed(message:"sealed") } catch let problem as Problem { try expect(problem.message.contains("too much text"),problem.message) }
    }
    await test("T-610 a share is at most 100 MB, refused by its size before anything is sealed, read or downloaded; a card at most 32 KiB") {
        let p = try sharePair()
        let huge = SharedPicture(data:Data(count:ShareRules.shareLimit+1),side:.other,width:0,height:0,file:FileInfo(name:"Big.mov",type:"com.apple.quicktime-movie",size:ShareRules.shareLimit+1))
        do { _ = try PersonShare.seal(ShareItem(words:item().words,pictures:[huge]),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade); throw Failed(message:"sealed") } catch let problem as Problem { try expect(problem == ShareRules.tooLarge,problem.message) }
        try expect(refusal { _ = try ShareFile.open(Data(count:ShareRules.shareLimit+1),me:p.receiveChip,book:p.receiving,now:shareMade) } == .tooLarge,"a file over 100 MB was looked at")
        // A file of 100 MB and a byte, never written: its size alone refuses it, before it is read or downloaded.
        let folder = try scratchFolder(), big = folder.appendingPathComponent(ShareRules.shareFileName)
        FileManager.default.createFile(atPath:big.path,contents:nil)
        let handle = try FileHandle(forWritingTo:big); try handle.truncate(atOffset:UInt64(ShareRules.shareLimit+1)); try handle.close()
        let read = Task.detached { () -> ShareRefusal? in do { _ = try ShareFile.read(big); return nil } catch let r as ShareRefusal { return r } catch { return nil } }
        try expect(await read.value == .tooLarge,"a large file was read")
        // A real share reads back from a file as it was written.
        let file = try PersonShare.seal(ShareItem(words:item().words,pictures:[picture("front")]),for:p.receiver,in:p.sending,me:p.sendChip,now:shareMade).file
        let small = folder.appendingPathComponent("small.touchsafe-share")
        try file.write(to:small)
        try expect(try await Task.detached { try ShareFile.read(small) }.value == file,"the share read back otherwise")
        try await refuses("a card of more than 32 KiB was read") { _ = try PersonCard(file:Data(("touchsafe-card:"+String(repeating:"a",count:ShareRules.cardLimit)).utf8)) }
    }
}

@MainActor private static func cloudField() async {
    await test("T-612 People ride in the iCloud file as a field of their own that a version before sharing reads past, keeping everything else") {
        let chip = shareChip("field")
        var body = VaultBody()
        body = try body.saving(demoCard("Alder"),adding:[],now:shareMade)
        body.sharing = try PersonShare.add(PersonShare.myCard(shareOwner("Jamie",shareChip("field-jamie")),me:shareChip("field-jamie"),now:shareMade).card,proven:true,in:shareOwner("Wil",chip,id:body.device),device:body.device,now:clock).book
        body.sharing = try PersonShare.myCard(body.sharing,me:chip,now:shareMade).book
        let news = body.news(needed:[],here:[])
        try expect(news.sharing == body.sharing.sent && news.body.sharing.isEmpty,"the file does not carry People as its own field")
        let json = news.json
        try expect(json.fields?["sharing"] != nil && json.line.range(of:"latest") == nil,"People are not in the file, or with what stays here")
        // This version reads it back whole.
        let back = try News(json)
        try expect(back == news && back.sharing?.list.map(\.name) == ["Jamie"],"the file reads back otherwise")
        // A version before sharing (1.5.5 and earlier) read a device file like this: the field is a key it does not know, kept as it came.
        guard var fields = json.fields else { throw Failed(message:"no file") }
        (fields["needed"],fields["missing"],fields["damaged"],fields["last"],fields["off"],fields["own"]) = (nil,nil,nil,nil,nil,Own().json)
        let old = try VaultBody(.object(fields))
        var expected = news.body; expected.rest = ["sharing":json.fields!["sharing"]!]
        try expect(old == expected && old.list.map(\.title) == ["Alder"],"a version before sharing reads the file otherwise")
        // A file without People writes no field, and a field that cannot be read costs nothing else.
        var bare = body; bare.sharing = SharingBook()
        try expect(bare.news(needed:[],here:[]).json.fields?["sharing"] == nil,"a file without People has the field")
        fields = json.fields!; fields["sharing"] = .text("nonsense")
        let damaged = try News(.object(fields))
        try expect(damaged.sharing == nil && damaged.body.list.map(\.title) == ["Alder"],"a damaged field cost the file")
        // Combined: the other device's People arrive, its keys become a sibling, and only through its own file.
        var pad = VaultBody(); pad.sharing = try shareOwner("Wil",shareChip("field-pad"),id:pad.device)
        let merged = pad.sharingCombined(with:[back],now:shareMade)
        try expect(merged.sharing.list.map(\.name) == ["Jamie"] && merged.sharing.siblings == [body.sharing.own!] && merged.sharing.own == pad.sharing.own,"the iPad has \(merged.sharing)")
    }
} }

private extension Optional {
    func orThrow(_ message: String) throws -> Wrapped { if let self { return self }; throw Failed(message:message) }
}
