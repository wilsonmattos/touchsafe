import CryptoKit
import Foundation
import LocalAuthentication
import Security

private func problem(_ body: () async throws -> Void) async -> LockProblem? {
    do { try await body(); return nil } catch { return error as? LockProblem }
}
private func message(_ body: () async throws -> Void) async -> String? {
    do { try await body(); return nil } catch { return error.localizedDescription }
}
@MainActor private func openOnMain(_ device: DemoDevice) throws {
    guard Thread.isMainThread else { return }       // then the test fails, because nothing was refused
    _ = try device.visitNow()
}
// A context that can never show a question. A key that needs a person refuses instead.
private func silent() -> LAContext { let ctx = LAContext(); ctx.interactionNotAllowed = true; return ctx }
private func words(_ access: SecAccessControl) -> String { CFCopyDescription(access) as String }
private func control(_ flags: SecAccessControlCreateFlags) -> SecAccessControl {
    SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,flags,nil)!
}

// While the screen of the Mac is locked its keys are out of reach, whatever the app does. That is no
// fault of the app, and it is no pass either: nothing was checked.
private let locked = "the screen of this Mac is locked, so its keys are out of reach. Unlock the screen and run this again"
private func isLocked(_ error: Error) -> Bool {
    let e = error as NSError
    if e.code == Int(errSecInteractionNotAllowed), e.domain == NSOSStatusErrorDomain || e.domain == "CryptoTokenKit" { return true }
    return (e.userInfo[NSUnderlyingErrorKey] as? Error).map(isLocked) ?? false
}
private func unlocked<T>(_ work: () throws -> T) throws -> T {
    do { return try work() } catch { throw isLocked(error) ? Failed(message:locked) : error }
}

// Without the chip, or on a virtual Mac, a key that needs a person cannot be made at all. Nothing is checked then, and
// the test says so in these words, which the workflow of the project lets through exactly.
private let noEnclave = "this Mac has no Secure Enclave, so this cannot be checked here"
// A virtual Mac, such as a hosted test runner, can make keys in its Secure Enclave but has no store of enrolled faces
// or fingers. LocalAuthentication then refuses a key that needs a person with code -1000 ("Failed to get bio catacomb
// UUID"), before anybody could be asked. On a real Mac every refusal still fails the test.
private let noFacesOrFingers = -1000
private func cannotBeChecked(_ error: Error,virtual: Bool) -> Bool {
    let e = error as NSError
    return virtual && e.domain == LAError.errorDomain && e.code == noFacesOrFingers
}
private let isVirtualMac: Bool = {
    var present: Int32 = 0, size = MemoryLayout<Int32>.size
    if sysctlbyname("kern.hv_vmm_present",&present,&size,nil,0) == 0, present == 1 { return true }
    var length = 0
    guard sysctlbyname("hw.model",nil,&length,nil,0) == 0, length > 0 else { return false }
    var model = [CChar](repeating:0,count:length)
    guard sysctlbyname("hw.model",&model,&length,nil,0) == 0 else { return false }
    return String(cString:model).hasPrefix("VirtualMac")        // the model of every Mac made by Apple's Virtualization
}()

enum VaultTests { @MainActor static func run() async {
    // Nothing real is reached
    await test("T-16 every folder of a test is in the scratch home") {
        func real(_ path: String) -> String { URL(fileURLWithPath:path).resolvingSymlinksInPath().path }
        let home = real(NSHomeDirectory()), owner = real(String(cString:getpwuid(getuid()).pointee.pw_dir))
        try expect(home != owner && !home.hasPrefix(owner+"/"),"the tests run in the real home folder")
        for url in [DeviceVaultService.usualFolder,FileManager.default.homeDirectoryForCurrentUser,try scratchFolder(),try DemoDevice().folder.url] {
            try expect(real(url.path).hasPrefix(home+"/") || real(url.path) == home,"a test uses \(url.lastPathComponent) outside the scratch home")
        }
        try expect(String(reflecting:UserDefaults.self).hasPrefix("Swift.") == false && !(UserDefaults.standard as AnyObject is Foundation.UserDefaults),"the real settings are used")
    }
    await test("T-16 the tests hold no way to the Keychain, iCloud, the network or a prompt") {
        let program = try Data(contentsOf:Bundle.main.executableURL!,options:.alwaysMapped)
        // In pieces, so the test does not find itself.
        let parts = [["Sec","Item"],["evaluate","Policy:"],["evaluate","AccessControl:"],["Ubiquity","Container"],["Ubiquitous","KeyValue"],["NSURL","Session"],["nw_","connection"]]
        for each in parts { try expect(program.range(of:Data(each.joined().utf8)) == nil,"the test program contains \(each.joined())") }
        try expect(program.range(of:Data(["setInteraction","NotAllowed:"].joined().utf8)) != nil,"the search finds nothing at all")
        let service = DeviceVaultService()
        let answer = await problem { _ = try await service.open("test") }
        try expect(answer == .turnedOff && !service.exists,"the usual service of a test build asks somebody")
    }

    // The key
    await test("T-24 the key is made in the Secure Enclave and needs a person") {
        try expect(SecureEnclave.isAvailable,noEnclave)
        let file = try scratchFolder().appendingPathComponent("vault.v1")
        // The code of the app, up to the point where it would ask.
        do { _ = try unlocked { try DeviceVault.open(file,context:silent()) }; throw Failed(message:"a key opened without anybody") }
        catch let error as Failed { throw error }
        catch {
            if cannotBeChecked(error,virtual:isVirtualMac) { throw Failed(message:noEnclave) }
            try expect((error as NSError).domain == LAError.errorDomain && (error as NSError).code == LAError.notInteractive.rawValue,"refused for another reason\(isVirtualMac ? " on a virtual Mac" : ""): \(error)")
        }
        // The same steps with a key that asks for nobody do work, so it is the person that was missing.
        _ = try unlocked {
            let free = try SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:control(.privateKeyUsage),authenticationContext:silent())
            return try free.sharedSecretFromKeyAgreement(with:P256.KeyAgreement.PrivateKey().publicKey)
        }
    }
    await test("T-24 only a virtual Mac without faces or fingers is let off the test of the key, and only for that answer") {
        let none = NSError(domain:LAError.errorDomain,code:noFacesOrFingers,userInfo:[NSDebugDescriptionErrorKey:"Failed to get bio catacomb UUID for user 501."])
        try expect(cannotBeChecked(none,virtual:true),"a virtual Mac without faces or fingers fails the test")
        try expect(!cannotBeChecked(none,virtual:false),"a real Mac is let off")
        for other in [NSError(domain:LAError.errorDomain,code:LAError.notInteractive.rawValue),NSError(domain:LAError.errorDomain,code:LAError.biometryNotEnrolled.rawValue),
                      NSError(domain:NSOSStatusErrorDomain,code:noFacesOrFingers),NSError(domain:"CryptoTokenKit",code:noFacesOrFingers)] {
            try expect(!cannotBeChecked(other,virtual:true),"\(other) lets a virtual Mac off")
        }
    }
    await test("T-24 a locked screen fails the test of the key, and says so") {
        func said(_ error: Error) -> String { do { try unlocked { throw error }; return "passed" } catch { return (error as? Failed)?.message ?? "another reason" } }
        let status = NSError(domain:NSOSStatusErrorDomain,code:Int(errSecInteractionNotAllowed))
        for error in [status,NSError(domain:"CryptoTokenKit",code:-3,userInfo:[NSUnderlyingErrorKey:status])] { try expect(said(error) == locked,"\(error) is called \(said(error))") }
        for error in [NSError(domain:LAError.errorDomain,code:LAError.notInteractive.rawValue),NSError(domain:NSOSStatusErrorDomain,code:Int(errSecParam))] { try expect(said(error) == "another reason","\(error) is taken for a locked screen") }
    }
    await test("T-24 another key, or a changed part of the file, opens nothing") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[])
        let raw = try Data(contentsOf:device.folder.vault), file = try DeviceFile.read(raw)
        let other = try DemoDevice(device.folder.url)
        try expect(await problem { _ = try await other.visit() } == .unopenable,"another key opened the vault")
        for changed in [DeviceFile(version:1,wrapped:Data("another key".utf8),peer:file.peer,box:file.box),DeviceFile(version:1,wrapped:file.wrapped,peer:Data(repeating:5,count:65),box:file.box)] {
            try JSONEncoder().encode(changed).write(to:device.folder.vault)
            try expect(await problem { _ = try await device.visit() } == .unopenable,"a changed file opened")
        }
        try raw.write(to:device.folder.vault)
        try expect(await device.visit().items().map(\.title) == ["Alder"],"the right file does not open")
        for secret in ["Alder","4000 0000","Demo Person"] { try expect(raw.range(of:Data(secret.utf8)) == nil,"\(secret) can be read in the file") }
    }
    await test("T-24 one question opens the vault, and a no opens nothing") {
        let device = try DemoDevice()
        _ = try await device.visit()
        try expect(device.asked == 1,"asked \(device.asked) times")
        func la(_ code: LAError.Code) -> Error { NSError(domain:LAError.errorDomain,code:code.rawValue) }
        let pairs: [(LAError.Code,LockProblem)] = [(.userCancel,.canceled),(.appCancel,.canceled),(.systemCancel,.canceled),(.notInteractive,.canceled),(.authenticationFailed,.failed),
            (.biometryLockout,.lockedOut),(.biometryNotEnrolled,.notEnrolled),(.biometryNotAvailable,.turnedOff),(.passcodeNotSet,.noPasscode)]
        for (code,expected) in pairs {
            device.refusal = la(code)
            let got = [await problem { _ = try await device.visit() },await problem { try await device.service.clearLockout() }]
            try expect(got == [expected,expected],"\(expected) became \(got)")
        }
        try expect(LockProblem(NSError(domain:"CryptoKit",code:1,userInfo:[NSUnderlyingErrorKey:la(.biometryLockout)])) == .lockedOut,"a wrapped answer was lost")
        try expect(LockProblem(Problem("other")) == nil,"something else became a problem of the lock")
        try expect(!device.service.exists,"a refusal left a vault")
    }
    await test("T-25 the passcode is no way to the key") {
        let ours = words(try DeviceVault.access())
        try expect(ours == words(control([.privateKeyUsage,.biometryAny])),"the key is not made for any enrolled face or finger")
        // How the system writes down a passcode (cup) and "face, finger or passcode" (cpo).
        for (name,flags,mark) in [("passcode",[.privateKeyUsage,.devicePasscode],"cup("),("either",[.privateKeyUsage,.biometryAny,.or,.devicePasscode],"cup("),
                                  ("user presence",[.privateKeyUsage,.userPresence],"cpo(")] as [(String,SecAccessControlCreateFlags,String)] {
            try expect(words(control(flags)).contains(mark),"this system writes \(name) in another way, so the check says nothing")
            try expect(!ours.contains(mark),"the key opens with \(name)")
        }
        try expect(ours.contains("cbio("),"the key asks for no face or finger")
    }

    // Saving
    await test("T-26 the app can end at every step of a save") {
        var ended: Set<String> = []
        for how in ["save","previous"] {
            let start = try DemoDevice()
            let visit = try await start.visit()
            _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("old front"),demoPhoto("old back",.back)])
            let before = try await visit.save(demoCard("Birch"),adding:[demoPhoto("other")])
            let old = try Data(contentsOf:start.folder.vault), key = start.key.withUnsafeBytes { Data($0).base64EncodedString() }
            for n in 1...20 {
                let copy = try scratchFolder().appendingPathComponent("TouchSafe",isDirectory:true)
                try FileManager.default.copyItem(at:start.folder.url,to:copy)
                let child = try await startChild([how,copy.path,key,"\(n)"])
                guard child.killed else {
                    try expect(child.output == "done" && child.status == 0,"the save failed: \(child.output)")
                    try expect(n > Step.allCases.count-3,"the save has only \(n-1) steps")
                    break
                }
                ended.insert(child.output)
                let device = try DemoDevice(copy,key:start.key), step = "\(how), \(child.output) (\(n))"
                let saved = [Step.vaultWritten,.photoNamed].map(\.rawValue).contains(child.output)
                try expect(try (Data(contentsOf:device.folder.vault) == old) == !saved,"\(step): the vault is neither the one before nor the one after")
                if device.folder.has(device.folder.previous) { try expect(try device.saved(device.folder.previous).list == before,"\(step): the copy from before does not open") }
                let next = try await device.visit(), items = await next.items()
                try expect(items.count == 2 && items[1] == before[1],"\(step): another item changed")
                try expect(items[0].title == (saved ? "Changed" : "Alder") && items[0].photos.count == (saved ? 3 : 2),"\(step): half a save")
                try expect(saved || items == before,"\(step): not as it was before")
                // Every photo, also the one that the save moved to the Trash.
                let all = try device.saved().items.flatMap(\.photos), texts = ["old front","old back","other"]+(saved ? ["added front","added back"] : [])
                var read: Set<Data> = []
                for photo in all { read.insert(try await next.photo(photo.id)) }
                try expect(all.count == texts.count && read == Set(texts.map { demoPhoto($0).picture.jpeg }),"\(step): a photo is lost")
                try expect(try device.photoFiles() == all.map(\.id.uuidString).sorted(),"\(step): a file was left behind or lost")
                try expect(try device.names().allSatisfy { !$0.hasSuffix(".new") },"\(step): a half-written vault was left behind")
                // And it goes on from there.
                _ = try await next.save(Child.item(items),adding:Child.added)
            }
        }
        // A save erases nothing. See T-139 for that step.
        let steps = Set(Step.allCases.filter { $0 != .photoErased }.map(\.rawValue))
        try expect(ended == steps,"never ended at \(steps.subtracting(ended))")
    }
    await test("T-26 a half-written file is no harm") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("old")])
        let good = try Data(contentsOf:device.folder.vault)
        try good.prefix(good.count/2).write(to:device.folder.url.appendingPathComponent("vault.v1.new"))
        try Data("half".utf8).write(to:device.folder.waiting(UUID()))
        let visit = try await device.visit()
        try expect(await visit.items().map(\.title) == ["Alder"],"the vault is gone")
        try expect(try device.photoFiles().count == 1 && !device.names().contains("vault.v1.new"),"it was left behind")
    }
    await test("T-26 the folders and every file of the vault are for the owner alone") {
        let files = FileManager.default
        func mode(_ file: URL) throws -> Int { (try files.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int ?? -1) & 0o777 }
        let device = try DemoDevice()
        // A folder and a file that an earlier build made with the usual rights.
        try files.createDirectory(at:device.folder.photos,withIntermediateDirectories:true)
        try files.setAttributes([.posixPermissions:0o755],ofItemAtPath:device.folder.url.path)
        try files.setAttributes([.posixPermissions:0o755],ofItemAtPath:device.folder.photos.path)
        try Data("old".utf8).write(to:device.folder.url.appendingPathComponent("vault.v1.new"))
        try files.setAttributes([.posixPermissions:0o644],ofItemAtPath:device.folder.url.appendingPathComponent("vault.v1.new").path)
        let visit = try await device.visit()
        _ = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front")])
        _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("back")])          // the vault is written again over the first
        var found = [device.folder.url,device.folder.photos,device.folder.vault,device.folder.previous]
        found += try files.contentsOfDirectory(atPath:device.folder.photos.path).map { device.folder.photos.appendingPathComponent($0) }
        for file in found where device.folder.has(file) {
            let want = [device.folder.url,device.folder.photos].contains(file) ? 0o700 : 0o600
            try expect(try mode(file) == want,"\(file.lastPathComponent) has \(String(try mode(file),radix:8))")
        }
        try expect(try files.contentsOfDirectory(atPath:device.folder.photos.path).count == 2,"the photos are not all there")
    }
    await test("T-26 a save that cannot be written changes nothing") {
        let device = try DemoDevice(), files = FileManager.default
        let visit = try await device.visit()
        let before = try await visit.save(demoCard("Alder"),adding:[demoPhoto("old")]), old = try Data(contentsOf:device.folder.vault)
        for closed in [device.folder.photos,device.folder.url] {        // before the photo, and between photo and vault
            let listed = try device.photoFiles()
            try files.setAttributes([.posixPermissions:0o500],ofItemAtPath:closed.path)
            let said = await message { _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("new")]) }
            try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:closed.path)
            try expect(said != nil,"a save that was not written looked fine")
            try expect(try Data(contentsOf:device.folder.vault) == old && device.photoFiles() == listed,"something was left in \(closed.lastPathComponent)")
            try expect(await visit.items() == before,"the visit shows what was not saved")
        }
        try expect(try await visit.save(demoCard("Birch"),adding:[demoPhoto("new")]).count == 2,"the next try does not work")
    }
    await test("T-26 a second window cannot write over the first") {
        let device = try DemoDevice()
        let first = try await device.visit(), second = try await device.another().open("test")
        _ = try await first.save(demoCard("Alder"),adding:[])
        try await refuses("the second window saved over the first") { _ = try await second.save(demoCard("Birch"),adding:[demoPhoto("new")]) }
        try expect(try device.saved().list.map(\.title) == ["Alder"] && device.photoFiles().isEmpty,"the first save was lost")
        // Unlocking again ends the visit before it.
        _ = try await device.visit()
        try expect(await problem { _ = try await first.save(demoCard("Cedar"),adding:[]) } == .canceled,"a visit that is over still saves")
    }
    await test("T-26 the main thread is refused") {
        let device = try DemoDevice()
        try await refuses("a vault was opened on the main thread") { try openOnMain(device) }
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        try expect(!device.usedMain,"the file was opened on the main thread")
    }
    await test("T-26 a save changes only what differs, and marks it") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        var item = demoCard("Alder")
        item.fields[.phone] = ""
        item = try await visit.save(item,adding:[demoPhoto("front"),demoPhoto("back",.back)])[0]
        try expect(item.fields[.phone] == nil && item.photos.map(\.side) == [.front,.back],"not what was saved")
        let one = try device.saved(), me = one.device, raw = try Data(contentsOf:device.folder.vault)
        func first(_ body: VaultBody) -> Record { body.items[0] }
        try expect(([first(one).text,first(one).place]+first(one).photos.map(\.state)).allSatisfy { $0.count == 1 && $0[0].mark == Mark(count:1,device:me) && $0[0].seen == [me:1] },"a new item is not marked")
        _ = try await visit.save(item,adding:[])
        try expect(try Data(contentsOf:device.folder.vault) == raw,"nothing changed, and it was written")
        // The text alone.
        item.fields[.notes] = nil; item.fields[.number] = "4000 0000 0000 0010"
        _ = try await visit.save(item,adding:[])
        let two = try device.saved()
        try expect(first(two).text.map(\.mark.count) == [2] && first(two).text[0].seen == [me:2] && two.seen == [me:2],"the text has no new mark")
        try expect(first(two).place == first(one).place && first(two).photos == first(one).photos,"a text edit touched a photo or the place")
        // One photo out, the other one turned into another side.
        device.now = 1_800_000_777
        item.photos = [PhotoInfo(id:item.photos[1].id,side:.other,width:300,height:200)]
        let list = try await visit.save(item,adding:[])
        let three = first(try device.saved())
        try expect(list[0].photos == item.photos && three.text == first(two).text,"not what was saved")
        try expect(three.photos[0].inTrash && three.photos[0].state[0].value["deleted"] == .int(1_800_000_777) && three.photos[0].key == first(one).photos[0].key,"the photo is not in the Trash")
        try expect(three.photos.allSatisfy { $0.state.map(\.mark.count) == [3] },"the photos have no new marks")
        try expect(try await visit.photo(three.photos[0].id) == demoPhoto("front").picture.jpeg,"a photo in the Trash is gone")
        // A photo that is not there, or not anymore, is never saved as if it were.
        item = list[0]
        item.photos = [PhotoInfo(id:three.photos[0].id,side:.front,width:300,height:200)]
        try await refuses("an item took a photo out of the Trash by itself") { _ = try await visit.save(item,adding:[]) }
    }
    await test("T-26 an edit replaces only the version that was shown") {
        // As combining will leave it: the same text changed on two devices.
        let device = try DemoDevice(), other = UUID()
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        var json = try device.json()
        let mine = json[["items",0,"text",0]]!
        var theirs = mine
        theirs[["device"]] = .id(other); theirs[["count"]] = .int(5); theirs[["seen"]] = .object([other.uuidString:.int(5)]); theirs[["value","title"]] = .text("Theirs")
        json[["items",0,"text"]] = .list([mine,theirs])
        json[["seen",other.uuidString]] = .int(5)
        try device.put(json)
        let visit = try await device.visit()
        var item = await visit.items()[0]
        try expect(item.title == "Theirs","the highest mark is not shown")
        item.title = "Edited"
        _ = try await visit.save(item,adding:[])
        let saved = try device.saved().items[0].text
        try expect(saved.map { $0.value["title"] } == [.text("Alder"),.text("Edited")],"the other version is lost")
        try expect(saved[1].mark.count == 6 && saved[1].seen == [try device.saved().device:6,other:5],"the edit does not say what it had seen")
    }

    // Other versions
    await test("T-27 what this version does not know survives") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])
        var json = try device.json()
        let strange = JSON.object(["deep":.list([.int(Int.max),.big(UInt.max),.real(0.5),.bool(true),.null,.text("é\u{1F4B3}")])])
        let places: [[Any]] = [["later"],["items",0,"later"],["items",0,"text",0,"later"],["items",0,"text",0,"value","later"],["items",0,"text",0,"value","fields","later"],
                               ["items",0,"place",0,"later"],["items",0,"place",0,"value","later"],["items",0,"photos",0,"later"],["items",0,"photos",0,"state",0,"later"],["items",0,"photos",0,"state",0,"value","later"]]
        for place in places { json[place] = strange }
        json[["items",0,"photos",0,"state",0,"value","side"]] = .text("inside")
        json[["items",0,"text",0,"value","fields","group"]] = strange        // a field we know, in a form we do not
        try device.put(json)
        let visit = try await device.visit()
        var item = await visit.items()[0]
        try expect(item.title == "Alder" && item.photos[0].side == .other,"the item cannot be read")
        item.title = "Renamed"; item.fields[.code] = nil
        item = try await visit.save(item,adding:[demoPhoto("third")])[0]
        var after = try device.json()
        for place in places where !place.elementsEqual(["items",0,"text",0,"later"],by:{ "\($0)" == "\($1)" }) { try expect(after[place] == strange,"\(place) is lost") }
        try expect(after[["items",0,"photos",0,"state",0,"value","side"]] == .text("inside") && after[["items",0,"text",0,"value","fields","group"]] == strange,"a strange value was replaced")
        try expect(after[["items",0,"text",0,"value","fields","code"]] == nil && after[["items",0,"text",0,"value","title"]] == .text("Renamed"),"the edit is not in the file")
        // Removing the photo keeps what is strange about it too.
        item.photos.removeFirst()
        _ = try await visit.save(item,adding:[])
        after = try device.json()
        try expect(after[["items",0,"photos",0,"state",0,"value","later"]] == strange && after[["items",0,"photos",0,"state",0,"value","side"]] == .text("inside"),"the Trash lost it")
    }
    await test("T-27 an item of a kind from a newer version is listed and stays what it is") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Voucher"),adding:[])
        var json = try device.json()
        json[["items",0,"text",0,"value","kind"]] = .text("voucher")
        json[["items",0,"place",0,"value","place"]] = .text("archive")
        try device.put(json)
        let visit = try await device.visit()
        var item = await visit.items().first
        try expect(item?.title == "Voucher" && item?.newer == true && item?.fields.isEmpty == true,"it is hidden, or shown as something it is not")
        item!.title = "Renamed"
        let before = try device.json()
        try await refuses("it was changed here") { _ = try await visit.save(item!,adding:[]) }
        try expect(try device.json() == before && before[["items",0,"text",0,"value","kind"]] == .text("voucher"),"its kind was replaced")
    }
    await test("T-27 a vault from a newer version is left alone") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        let raw = try Data(contentsOf:device.folder.vault)
        var file = try JSONDecoder().decode(JSON.self,from:raw)
        file[["version"]] = .int(2); file[["peer"]] = nil
        try JSONEncoder().encode(file).write(to:device.folder.vault)
        for _ in 0..<2 {
            let said = await message { _ = try await device.visit() }
            try expect(said?.contains("newer version") == true,"said \(said ?? "nothing")")
            try raw.write(to:device.folder.vault)
            try device.put(.object(["all":.text("different")]))
        }
        try expect(await problem { _ = try await device.visit() } == nil,"it offers to start again")
    }
    await test("T-28 one unreadable record costs no other") {
        let device = try DemoDevice()
        var visit = try await device.visit()
        for name in ["Alder","Birch","Cedar"] { _ = try await visit.save(demoCard(name),adding:[demoPhoto(name),demoPhoto(name+" back",.back)]) }
        let good = try device.json(), photo = UUID(uuidString:good[["items",1,"photos",0,"id"]]!.string!)!
        // Each in its own way: without an ID, without a text, not an object at all, with a mark that is no mark.
        let ways: [([Any],JSON?)] = [(["id"],.int(5)),(["text"],nil),(["text"],.list([])),([],.text("nonsense")),(["place",0,"count"],.text("one")),(["photos"],.bool(false))]
        for (place,value) in ways {
            var json = good
            json[["items",1]+place] = value
            let broken = json[["items",1]]!
            try device.put(json)
            visit = try await device.visit()
            try expect(await visit.items().map(\.title) == ["Alder","Cedar"],"\(place): another item is gone")
            let list = try await visit.save(demoCard("Dogwood"),adding:[])
            try expect(list.count == 3,"\(place): saving does not work")
            for item in list { for photo in item.photos { _ = try await visit.photo(photo.id) } }
            try expect(try device.json()[["items"]]!.items!.contains(broken),"\(place): the record was changed or dropped")
        }
        // One photo entry alone costs neither its item nor the other photo, and its file stays, whatever name it has.
        for (place,value) in [(["key"],.text("short")),(["state"],.list([])),(["width"],nil)] as [([Any],JSON?)] {
            var json = good
            json[["items",1,"photos",0]+place] = value
            try device.put(json)
            if device.folder.has(device.folder.photo(photo)) { try FileManager.default.moveItem(at:device.folder.photo(photo),to:device.folder.waiting(photo)) }
            visit = try await device.visit()
            var item = await visit.items()[1]
            try expect(item.title == "Birch" && item.photos.map(\.side) == [.back],"\(place): the item or its other photo is gone")
            item.title = "Renamed"
            _ = try await visit.save(item,adding:[])
            try expect(try device.json()[["items",1,"photos"]]!.items!.contains(json[["items",1,"photos",0]]!),"\(place): the entry was dropped")
            try expect(try device.photoFiles().contains { $0.hasPrefix(photo.uuidString) },"\(place): its file was erased")
        }
    }

    // A vault that does not open
    await test("T-29 a vault that cannot be opened is set aside with its photos") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front")])
        let parent = device.folder.url.deletingLastPathComponent(), files = FileManager.default
        func content(_ url: URL) throws -> [String:Data] {
            try files.subpathsOfDirectory(atPath:url.path).reduce(into:[:]) { $0[$1] = files.contents(atPath:url.appendingPathComponent($1).path) }
        }
        let before = try content(device.folder.url)
        let other = try DemoDevice(device.folder.url)       // as on a new phone: the key is another one
        other.now = device.now
        try expect(await problem { _ = try await other.visit() } == .unopenable,"it opened")
        try expect(try content(device.folder.url) == before,"trying to open it changed something")
        try await other.service.setAside()
        try expect(!other.service.exists,"it is still there")
        let empty = try await other.visit()
        try expect(await empty.items().isEmpty,"the new vault is not empty")
        _ = try await empty.save(demoCard("Birch"),adding:[demoPhoto("new")])
        try await other.service.setAside()                  // a second one in the same second
        let old = try files.contentsOfDirectory(atPath:parent.path).filter { $0.contains(".old-") }.sorted()
        try expect(old.count == 2,"set aside: \(old)")
        try expect(try content(parent.appendingPathComponent(old[0])) == before,"the vault or a photo is not as it was")
        // With its own key everything in it still opens.
        let again = try DemoDevice(parent.appendingPathComponent(old[0]),key:device.key)
        let visit = try await again.visit(), photo = await visit.items()[0].photos[0]
        try expect(try await visit.photo(photo.id) == demoPhoto("front").picture.jpeg,"its photo does not open")
    }
    await test("T-29 a moment's trouble is not called hopeless") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        for (error,expected) in [(NSError(domain:"CryptoTokenKit",code:-2),LockProblem.notNow),(NSError(domain:"CryptoTokenKit",code:-3),.unopenable),
                                 (NSError(domain:NSOSStatusErrorDomain,code:Int(errSecInteractionNotAllowed)),.canceled),(NSError(domain:NSOSStatusErrorDomain,code:Int(errSecDecode)),.unopenable)] {
            device.keyProblem = error
            let got = await problem { _ = try await device.visit() }
            try expect(got == expected,"\(error.domain) \(error.code) became \(String(describing:got))")
        }
        device.keyProblem = NSError(domain:"CryptoTokenKit",code:-3)
        try FileManager.default.setAttributes([.posixPermissions:0],ofItemAtPath:device.folder.vault.path)
        let said = await message { _ = try await device.visit() }
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:device.folder.vault.path)
        try expect(said?.contains("just now") == true,"a file that cannot be read now: \(said ?? "nothing")")
        device.keyProblem = nil
        try expect(await device.visit().items().count == 1,"it does not open afterward")
    }
    await test("T-29 nothing is set aside while a save is running") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        let service = device.service
        let fd = Darwin.open(device.folder.url.appendingPathComponent("writer.lock").path,O_RDWR)
        flock(fd,LOCK_EX)
        try await refuses("the folder was moved away under a save") { try await service.setAside() }
        close(fd)
        try await service.setAside()
        try expect(!service.exists,"it does not work afterward")
    }

    // Locking
    await test("T-36 dropping the visit drops its keys, and it keeps no photo") {
        let device = try DemoDevice()
        var visit: (any VaultSession)? = try await device.visit()
        let list = try await visit!.save(demoCard("Alder"),adding:[demoPhoto("secret picture")])
        let photo = try await visit!.photo(list[0].photos[0].id)
        // Everything the visit holds, however deep. The text is in there while it is open, a picture never.
        func holds(_ value: Any,_ secret: Data,_ depth: Int = 0) -> Bool {
            if let data = value as? Data { return data.range(of:secret) != nil }
            if let text = value as? String { return Data(text.utf8).range(of:secret) != nil }
            return depth < 14 && Mirror(reflecting:value).children.contains { holds($0.value,secret,depth+1) }
        }
        try expect(holds(visit!,Data("Alder notes".utf8)),"the search finds nothing, so it proves nothing")
        try expect(!holds(visit!,photo.prefix(24)),"the visit keeps a decrypted photo")
        weak var gone: AnyObject?
        gone = visit as AnyObject
        try expect(gone != nil,"nothing to look at")
        visit = nil
        for _ in 0..<100 where gone != nil { try await Task.sleep(for:.milliseconds(10)) }
        try expect(gone == nil,"somebody still holds the visit and its keys")
        _ = device.service.exists                           // the service itself is still here
    }
} }
