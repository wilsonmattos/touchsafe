import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The rules about what may be seen, what is copied and what is handed to another app.
private let number = "4539000012344821"

enum RuleTests { @MainActor static func run() async {
    await test("T-50 a number is covered until Show, and whatever comes in front covers it again") {
        let (model,copies,_) = await opened()
        let item = model.items.first { $0[.number] == number }!, other = model.items.first { $0.id != item.id }!
        try expect(model.uncovered == nil,"uncovered at the start")
        model.toggleCover(item.id); try expect(model.uncovered == nil,"uncovered without its page in front")
        model.path = [item.id]; try expect(model.uncovered == nil,"opening the page uncovers it")
        model.copy(.number,of:item); model.copy(.code,of:item)
        try expect(copies.texts.count == 2 && model.uncovered == nil,"copying uncovers it")
        model.toggleCover(other.id); try expect(model.uncovered == nil,"a page that is not in front was uncovered")
        @MainActor func show(_ after: String) throws {
            model.toggleCover(item.id); try expect(model.uncovered == item.id,"\(after): Show does not work")
        }
        try show("at first"); model.toggleCover(item.id); try expect(model.uncovered == nil,"Cover does not cover")
        // Every way away from the page, and what is there after the way back.
        let photo = item.photos[0].id
        let ways: [(String,() -> Void,() -> Void)] = [
            ("the list",{ model.path = [] },{ model.path = [item.id] }),
            ("another item",{ model.path = [other.id] },{ model.path = [item.id] }),
            ("the same page again",{ model.path = [item.id] },{}),
            ("the form",{ model.edit(item.id) },{ model.form = nil }),
            ("a picture",{ model.view(photo,of:item.id) },{ model.viewing = nil }),
            ("sharing",{ model.sharing = .which(item.id) },{ model.sharing = nil }),
            ("the settings",{ model.settings = true },{ model.settings = false }),
            ("the cover",{ model.moved(to:.inactive) },{ model.moved(to:.active) })]
        for (name,leave,back) in ways {
            try show(name); leave(); try expect(model.uncovered == nil,"\(name): still in view")
            back(); try expect(model.uncovered == nil,"\(name): in view again by itself")
        }
        model.sharing = .which(item.id); model.view(photo,of:item.id); model.edit(item.id); model.toggleCover(item.id)
        try expect(model.viewing == nil && model.form == nil && model.uncovered == nil,"a touch behind the question opened something"); model.sharing = nil
        // While something is in front, a touch that arrives late uncovers nothing.
        model.view(photo,of:item.id); model.toggleCover(item.id); try expect(model.uncovered == nil,"uncovered behind the picture"); model.viewing = nil
        try show("the lock"); model.lock(); try expect(model.uncovered == nil,"the lock does not cover")
        model.toggleCover(item.id); try expect(model.uncovered == nil,"uncovered while locked")
        await model.unlock(); try expect(model.isOpen && model.path == [item.id] && model.uncovered == nil,"in view after unlocking")
        // After a change was saved.
        try show("the save"); model.edit(item.id); model.form?[.notes] = "New"; await model.save(model.form!)
        try expect(model.form == nil && model.path == [item.id] && model.uncovered == nil,"in view after editing")
    }
    await test("T-50 a covered value is not in what the list says") {
        for item in Demo.full+Demo.mixed {
            for line in item.lines where line.field.isSecret { try expect(!item.shownTitle.contains(line.value),"\(item.title): \(line.title) is in the title") }
            if let ending = item.ending { try expect(ending.count == 4 && item[.number].count >= 12,"\(item.title): more than the end is in view") }
        }
        try expect(Demo.mixed.filter { $0.kind != .card }.allSatisfy { $0.ending == nil },"a document shows the end of its number")
        let passport = Demo.mixed.first { $0.kind == .passport }!
        try expect(passport.lines.first?.title == "Passport number","\(passport.lines.first?.title ?? "nothing") says nothing about the dots")
    }
    await test("T-50 in the form only the number that is typed or shown is in view") {
        let saved = CardForm(Demo.full[1])
        for field in [Field.number,.code,.code2] { try expect(saved.hides(field),"\(field) of a saved card is in view") }
        try expect(!saved.hides(.name) && !saved.hides(.expires),"a name or a date is covered")
        saved.open = .number; try expect(!saved.hides(.number) && saved.hides(.code),"Show shows the wrong one")
        saved.open = .code; try expect(saved.hides(.number) && !saved.hides(.code),"the number stayed in view")
        let (model,_,_) = await opened()
        model.add(); let form = model.form!
        try expect(!form.hides(.number),"an empty field is covered")
        @MainActor func type() { form.open = .number; form[.number] = number }
        type(); form.open = nil; try expect(form.hides(.number),"a typed number stays in view")
        type(); model.moved(to:.inactive); try expect(form.hides(.number),"in view behind the cover"); model.moved(to:.active)
        type(); model.lock(); try expect(form.hides(.number) && form[.number] == number,"in view after a lock, or gone")
        await model.unlock(); try expect(form.hides(.number),"in view after unlocking")
        type(); form.cutting = .init(data:Data([1]),side:.front); try expect(form.hides(.number),"in view behind a picture")
        form.cutting = nil; try expect(form.hides(.number),"in view after a picture")
    }
    await test("T-52 every field that holds a number is copied without any space") {
        // Each field has to be in one of the three lists, so a new one cannot be forgotten. A PIN is never copied.
        let numbers: Set<Field> = [.number,.code,.code2,.phone,.group,.plan,.rxBIN,.rxPCN,.routing,.wireRouting,.swift,.iban,.vin,.plate,.ssn]
        let words: Set<Field> = [.name,.expires,.notes,.state,.licenseClass,.issued,.born,.address,.country,.authority,.insurer,.organization,.text,.year,.accountType,.billing]
        let never: Set<Field> = [.pin]
        let all = numbers.union(words).union(never)
        try expect(numbers.isDisjoint(with:words) && never.isDisjoint(with:numbers.union(words)) && all == Set(Field.allCases),"decide about \(Set(Field.allCases).symmetricDifference(all))")
        let spaces = [" ","  ","\t","\n","\u{A0}","\u{1680}","\u{2002}","\u{2003}","\u{2007}","\u{2009}","\u{200A}","\u{200B}","\u{202F}","\u{205F}","\u{2060}","\u{3000}","\u{FEFF}"]
        for kind in Kind.allCases { for field in Field.allCases { for space in spaces {
            let typed = "\(space)12\(space)34 56\(space)", item = Item(kind:kind,fields:[field:typed]), copied = item.clipboard(field)
            let name = "\(kind) \(field) with U+\(String(space.unicodeScalars.first!.value,radix:16))"
            if never.contains(field) { try expect(copied.isEmpty,"\(name) is copied as \(copied.debugDescription)") }
            else if numbers.contains(field) { try expect(copied == "123456","\(name) is copied as \(copied.debugDescription)") }
            else { try expect(copied.contains("12\(space)34 56"),"\(name) lost its spaces: \(copied.debugDescription)") }
            try expect(item[field] == typed,"\(name): copying changed what is saved")
        } } }
        // A dash belongs to a license number. On a card it only divides the groups.
        try expect(Item(kind:.license,fields:[.number:"M620-0144 7921"]).clipboard(.number) == "M620-01447921","a license number lost its dash")
        try expect(Item(kind:.card,fields:[.number:"4539-0000 1234"]).clipboard(.number) == "453900001234","a card number kept its dash")
        // The new kinds as they are written on paper. A Social Security number goes as its digits only, a plate as it is
        // printed without its spaces, a year and a type of account as they were written. A PIN never leaves, on any kind.
        let bank = Item(kind:.bank,fields:[.routing:"063 104 517",.wireRouting:" 063104520 ",.swift:"NSBK NL2A",.iban:"NL47 NSBK 0417 1643 00",.accountType:" Checking ",.number:"0044 1782 0593"])
        try expect(bank.clipboard(.routing) == "063104517" && bank.clipboard(.wireRouting) == "063104520" && bank.clipboard(.swift) == "NSBKNL2A","routing or SWIFT")
        try expect(bank.clipboard(.iban) == "NL47NSBK0417164300" && bank.clipboard(.number) == "004417820593" && bank.clipboard(.accountType) == "Checking","IBAN, account or its type")
        let car = Item(kind:.vehicle,fields:[.plate:"KTW 482",.vin:"5J6RW2H80 KL004417",.year:" 2019 "])
        try expect(car.clipboard(.plate) == "KTW482" && car.clipboard(.vin) == "5J6RW2H80KL004417" && car.clipboard(.year) == "2019","\(car.clipboard(.plate)) \(car.clipboard(.vin)) \(car.clipboard(.year))")
        try expect(Item(kind:.socialSecurity,fields:[.ssn:"912-34-5678"]).clipboard(.ssn) == "912345678","a Social Security number with its dashes")
        try expect(Item(kind:.card,fields:[.billing:"12 Harbor Lane,\nAnytown"]).clipboard(.billing) == "12 Harbor Lane,\nAnytown","a billing address changed")
        for kind in Kind.allCases { try expect(Item(kind:kind,fields:[.pin:"4073"]).clipboard(.pin).isEmpty,"the PIN of \(kind) can be copied") }
        let (model,copies,_) = await opened()
        model.copy(.pin,of:Item(kind:.card,fields:[.number:"4539000012344821",.pin:"4073"]))
        try expect(copies.texts.isEmpty,"a PIN reached the clipboard: \(copies.texts)")
        // Saved and shown as it was typed.
        let form = CardForm(); form[.phone] = "800 555\u{A0}0142"; form[.name] = "Alex Morgan"
        try expect(form.kept.fields[.phone] == "800 555\u{A0}0142" && form.kept.lines.first { $0.field == .phone }?.value == "800 555\u{A0}0142","the phone was changed when it was saved")
    }
    await test("T-86 a shared picture is a JPEG from memory, without place, camera or date") {
        // A picture with all of it, through the same way in as every other.
        let page = CGContext(data:nil,width:300,height:200,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        let out = NSMutableData(), made = CGImageDestinationCreateWithData(out,UTType.jpeg.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(made,page.makeImage()!,[kCGImagePropertyGPSDictionary:[kCGImagePropertyGPSLatitude:1.25,kCGImagePropertyGPSLatitudeRef:"N"],
            kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFModel:"DEMO-CAMERA",kCGImagePropertyTIFFDateTime:"2031:02:03 04:05:06"]] as CFDictionary)
        CGImageDestinationFinalize(made)
        try expect((out as Data).range(of:Data("DEMO-CAMERA".utf8)) != nil,"the picture to test with has no camera")
        let device = try DemoDevice(), (model,_,_) = await opened(Services(vault:device.service,pictures:ImagePictureCleaner()))
        await model.takeStep(); try expect(model.isOpen,"the vault did not open")
        model.add(); await model.take([out as Data],into:model.form!); try await readingEnds(model.form!); await model.save(model.form!)
        let item = model.items[0]
        Remembered.toldSharing = false
        await model.share(item); try expect(model.sharing == .tell(item:item.id,photo:item.photos[0].id),"the first time says nothing: \(String(describing:model.sharing))")
        await model.shareAfterWord()
        guard case .sheet(let packet) = model.sharing else { throw Failed(message:"nothing is shared: \(String(describing:model.sharing))") }
        // What the sheet is handed, and not only what the vault gave.
        let provider = packet.provider
        try expect(provider.registeredTypeIdentifiers == [UTType.jpeg.identifier] && provider.registeredTypeIdentifiers(fileOptions:.openInPlace).isEmpty,"it offers \(provider.registeredTypeIdentifiers)")
        let handed: Data = try await withCheckedThrowingContinuation { answer in
            _ = provider.loadDataRepresentation(forTypeIdentifier:UTType.jpeg.identifier) { data,problem in
                if let data { answer.resume(returning:data) } else { answer.resume(throwing:problem ?? Failed(message:"no data")) }
            }
        }
        let source = CGImageSourceCreateWithData(handed as CFData,nil)!, facts = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as! [CFString:Any]
        try expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier && facts[kCGImagePropertyPixelWidth] as? Int == 300,"not the picture")
        try expect(facts[kCGImagePropertyGPSDictionary] == nil && handed.range(of:Data("DEMO-CAMERA".utf8)) == nil && handed.range(of:Data("2031".utf8)) == nil,"it tells more than the picture: \(facts)")
        try expect(packet.name == "Card front","the name tells too much: \(packet.name)")
        model.sharing = nil; await model.share(item)
        if case .sheet = model.sharing {} else { throw Failed(message:"it says the word a second time") }
        model.lock(); try expect(model.sharing == nil,"a picture to share outlived the lock")
        // Nothing else than sealed files in the folder of the vault.
        for file in try FileManager.default.subpathsOfDirectory(atPath:device.folder.url.path) {
            let bytes = try? Data(contentsOf:device.folder.url.appendingPathComponent(file))
            try expect(bytes?.range(of:Data([0xff,0xd8,0xff])) == nil || file.hasPrefix("Photos/") && bytes!.starts(with:PhotoStore.header),"\(file) holds a picture")
        }
    }
    await test("T-86 with several pictures Share asks which, and a lock in between shares nothing") {
        let (model,_,_) = await opened(), item = model.items.first { $0.photos.count == 2 }!
        Remembered.toldSharing = true
        await model.share(item); try expect(model.sharing == .which(item.id),"\(String(describing:model.sharing))")
        await model.share(item.photos[1].id,of:item.id)
        guard case .sheet(let packet) = model.sharing else { throw Failed(message:"nothing is shared") }
        try expect(packet.name == "Card back","\(packet.name)")
        model.sharing = nil; model.lock()
        await model.share(item.photos[0].id,of:item.id); try expect(model.sharing == nil,"shared while locked")
        await model.unlock(); let none = model.items.first { $0.photos.isEmpty }!
        await model.share(none); try expect(model.sharing == nil,"an item without a picture is shared")
        let (lost,_,_) = await opened(.demo(.lostPhoto)), card = lost.items.first { $0.photos.count == 1 }!
        await lost.share(card); try expect(lost.sharing == nil && lost.notice != nil,"a picture that does not open says nothing")
    }
    await test("T-77 what the system leaves behind after sharing is erased, also after a lock or a sudden end") {
        let folder = try scratchFolder(), kept = folder.deletingLastPathComponent().appendingPathComponent("beside-\(UUID().uuidString)")
        try Data([1]).write(to:kept)
        // The names that were found in a simulator, one of them hidden.
        func leave() throws {
            for place in [".com.apple.ShareSheet.Activity.X/.com.apple.ShareSheet.representation.Y","FB57C803"] {
                let there = folder.appendingPathComponent(place,isDirectory:true)
                try FileManager.default.createDirectory(at:there,withIntermediateDirectories:true); try Data([0xff,0xd8,0xff]).write(to:there.appendingPathComponent("Card front.jpeg"))
            }
        }
        func left() throws -> Int { try FileManager.default.subpathsOfDirectory(atPath:folder.path).count }
        var phone = PhoneActions(); phone.eraseLeftovers = { Leftovers.erase(in:folder) }
        Remembered.toldSharing = true
        try leave(); let model = AppModel(.demo(),phone:phone)
        await model.start(); try expect(try left() == 0,"the start left something")
        model.moved(to:.active); for _ in 0..<200 where !model.isOpen { try? await Task.sleep(for:.milliseconds(5)) }
        let item = model.items.first { $0.photos.count == 1 }!
        await model.share(item); guard case .sheet = model.sharing else { throw Failed(message:"nothing is shared") }
        try leave(); try expect(try left() == 5,"nothing to erase: \(try left())")
        model.sharing = nil; try expect(try left() == 0,"the end of sharing left something")
        await model.share(item); try leave(); model.lock(); try expect(try left() == 0,"the lock left something")
        try leave(); await model.unlock(); try expect(model.isOpen && (try left()) == 0,"what came after the lock is still there")
        try expect(FileManager.default.fileExists(atPath:kept.path) && FileManager.default.fileExists(atPath:folder.path),"it erased something beside the folder")
    }
    await test("Look: it follows the device until somebody chooses, and is remembered") {
        UserDefaults.standard.removeObject(forKey:"look")
        try expect(AppModel(.demo()).look == .system,"it does not follow the device")
        AppModel(.demo()).look = .dark
        try expect(AppModel(.demo()).look == .dark,"the choice is forgotten")
        UserDefaults.standard.set("sepia",forKey:"look"); try expect(AppModel(.demo()).look == .system,"an unknown look is no look")
        UserDefaults.standard.removeObject(forKey:"look")
    }
} }
