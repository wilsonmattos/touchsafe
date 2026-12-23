import CoreGraphics
import Foundation

// Bank accounts, vehicles, Social Security cards and other identification; the PIN of a card; Add in groups.
// Every number is made up. The routing number, the IBAN and the VIN are the examples of their standards or
// numbers that only fit the rule of their check digit.

private let today = Calendar(identifier:.gregorian).date(from:DateComponents(year:2026,month:12,day:19))!
private func line(_ text: String,_ x: CGFloat,_ y: CGFloat,_ height: CGFloat = 0.04) -> TextLine { TextLine(text:text,box:CGRect(x:x,y:y-height/2,width:CGFloat(text.count)*height*0.36,height:height)) }
private func values(_ kind: Kind,_ lines: [TextLine]) -> [Field:String] {
    let reading = CardReading.combined([DocumentText.read(TextPage(lines:lines),kind,today:today)])
    return Dictionary(uniqueKeysWithValues:reading.found.compactMap { spot,found in if case .field(let field) = spot { return (field,found.value) } else { return nil } })
}
// Says no to Face ID or Touch ID once more, as a person who looks away does.
private final class Refusing: VaultService, @unchecked Sendable {
    let inner = DemoVault(.every)
    var exists: Bool { inner.exists }
    var unlockName: String { "Face ID" }
    func open(_ reason: String) async throws -> any VaultSession { try await inner.open(reason) }
    func clearLockout() async throws {}
    func setAside() async throws {}
    func confirm(_ reason: String) async throws { throw LockProblem.failed }
}

enum KindTests { @MainActor static func run() async {
    await test("T-200 the new kinds and fields keep the names they are saved under, and come back whole") {
        try expect([Kind.bank,.vehicle,.socialSecurity,.otherID].map(\.rawValue) == ["bank","vehicle","socialSecurity","otherID"],"a kind is saved under another name")
        try expect(([.pin,.billing,.accountType,.routing,.wireRouting,.swift,.iban,.plate,.vin,.year,.ssn] as [Field]).map(\.rawValue) == ["pin","billing","accountType","routing","wireRouting","swift","iban","plate","vin","year","ssn"],"a field is saved under another name")
        for item in [Demo.harbor,Demo.express,Demo.bank,Demo.abroad,Demo.vehicle,Demo.ssn,Demo.otherID] {
            var back = Record.item(item.id,Record.words(item)); back.photos = item.photos
            try expect(back == item,"\(item.shownTitle) came back as \(back)")
        }
    }
    await test("T-201 the values stand in rows: a PIN after the short values and alone when unpaired, routing numbers in a pair") {
        func rows(_ item: Item,largest: Bool = false) -> [[Field]] { item.valueRows(largest:largest) }
        try expect(rows(Demo.harbor) == [[.expires,.code],[.pin],[.phone],[.billing]],"a card: \(rows(Demo.harbor))")
        try expect(rows(Demo.express) == [[.expires,.code],[.code2,.pin],[.phone]],"an American Express: \(rows(Demo.express))")
        try expect(Demo.express.title(.code) == "4-digit code (front)" && Demo.express.title(.code2) == "3-digit code (back)","the codes of an American Express")
        try expect(rows(Demo.otherID) == [[.expires,.issued],[.born,.pin],[.address],[.authority]],"other identification: \(rows(Demo.otherID))")
        try expect(rows(Demo.bank) == [[.routing,.wireRouting],[.address],[.phone]],"a bank account: \(rows(Demo.bank))")
        try expect(rows(Demo.abroad) == [[.swift],[.iban],[.address],[.phone]],"an account abroad: \(rows(Demo.abroad))")
        var same = Demo.bank; same.fields[.wireRouting] = "063 104 517"
        try expect(rows(same) == [[.routing],[.address],[.phone]] && same.title(.routing) == "Routing (direct deposit and wires)","the same routing number twice: \(rows(same)) \(same.title(.routing))")
        var wiresOnly = Demo.bank; wiresOnly.fields[.routing] = nil
        try expect(rows(wiresOnly).first == [.wireRouting] && wiresOnly.title(.wireRouting) == "Routing (wires)","only the routing number for wires")
        var typed = Demo.bank; typed.fields[.number] = nil
        try expect(rows(typed).contains([.accountType]),"the account type is lost without an account number")
        try expect(rows(Demo.vehicle) == [[.plate,.state],[.vin],[.expires,.year]],"a vehicle: \(rows(Demo.vehicle))")
        try expect(rows(Demo.express,largest:true).allSatisfy { $0.count == 1 } && rows(Demo.express,largest:true).count == 5,"the largest letters")
        try expect(Demo.vehicle.headCopy == .vin && Demo.bank.headCopy == .number && Demo.ssn.headCopy == nil && Demo.mixed.last!.headCopy == .text,"what the head copies")
    }
    await test("T-202 a PIN and a Social Security number are never searched, a PIN never copied, and both shown only after Face ID, for ten seconds") {
        for word in ["4073","6290","5168","912","5678","912-34-5678"] { try expect(!Demo.every.contains { $0.matches(word) },"\(word) is found") }
        try expect(Demo.harbor.clipboard(.pin).isEmpty && Demo.ssn.clipboard(.ssn) == "912345678","what is copied")
        try expect(!Spot.read.contains(.field(.pin)) && !Spot.read.contains(.field(.ssn)),"a PIN or a Social Security number is read from a picture")
        let (model,copies,_) = await opened(.demo(.every))
        await model.takeStep()
        guard let card = model.item(Demo.harbor.id), let ssn = model.item(Demo.ssn.id) else { throw Failed(message:"the items are not there") }
        model.copy(.pin,of:card); try expect(copies.texts.isEmpty,"a PIN was copied")
        await model.reveal(.pin,of:card); try expect(model.revealed == nil,"shown without its page in front")
        model.path = [card.id]; model.toggleCover(card.id); try expect(model.revealed == nil,"Show shows the PIN without Face ID")
        await model.reveal(.pin,of:card); try expect(model.revealed == Revealed(item:card.id,field:.pin,left:10),"not shown after Face ID: \(String(describing:model.revealed))")
        // The first tick itself, however slow this Mac is: a second later, and one less.
        let shown = ContinuousClock.now
        nonisolated(unsafe) var ticked: Revealed??, app = model
        withObservationTracking { _ = app.revealed } onChange: { Task { @MainActor in ticked = .some(app.revealed) } }
        for _ in 0..<4000 where ticked == nil { try await Task.sleep(for:.milliseconds(5)) }
        try expect(ticked??.left == 9 && ContinuousClock.now-shown >= .milliseconds(950),"the clock does not run: \(String(describing:ticked)) after \(ContinuousClock.now-shown)")
        await model.reveal(.pin,of:card); try expect(model.revealed == nil,"a second touch does not cover it")
        await model.reveal(.pin,of:card); model.lock(); try expect(model.revealed == nil,"it stays shown after a lock")
        await model.unlock(); model.path = [card.id]; await model.reveal(.pin,of:card); model.path = []; try expect(model.revealed == nil,"it stays shown when the page goes")
        // The Social Security number: its picture is veiled until Face ID, and Copy asks and copies in one step, to nearby devices too.
        model.path = [ssn.id]; model.view(ssn.photos[0].id,of:ssn.id); try expect(model.viewing == nil && !model.unveils(ssn),"its picture opens while veiled")
        await model.copyProtected(.ssn,of:ssn); try expect(copies.texts == ["912345678"] && copies.reach == [.nearbyDevices] && model.revealed == nil,"Copy: \(copies.texts) \(copies.reach)")
        await model.reveal(.ssn,of:ssn); try expect(model.unveils(ssn),"its picture stays veiled after Face ID")
        model.view(ssn.photos[0].id,of:ssn.id); try expect(model.viewing != nil,"its picture does not open after Face ID")
        // In the form as well: veiled until its number is shown there, and veiled again when somebody goes on. A card is not.
        let ssnForm = CardForm(ssn), cardForm = CardForm(card)
        try expect(!ssnForm.unveils && cardForm.unveils,"veiled in the form: \(ssnForm.unveils) \(cardForm.unveils)")
        ssnForm.open = .ssn; try expect(ssnForm.unveils,"veiled while its number is shown")
        ssnForm.open = nil; try expect(!ssnForm.unveils,"unveiled after its number was covered again")
        // Refused: nothing is shown or copied.
        let (other,otherCopies,_) = await opened(Services(vault:Refusing(),pictures:ImagePictureCleaner()))
        await other.takeStep(); other.path = [ssn.id]
        await other.reveal(.ssn,of:ssn); await other.copyProtected(.ssn,of:ssn); other.path = [card.id]; await other.reveal(.pin,of:card)
        try expect(other.isOpen && other.revealed == nil && otherCopies.texts.isEmpty,"shown or copied without Face ID")
    }
    await test("T-203 covered numbers never say how long they are") {
        func item(_ kind: Kind,_ number: String) -> Item { Item(kind:kind,fields:[.number:number]) }
        let short = CoveredShape.head(item(.otherID,"D41")), long = CoveredShape.head(item(.otherID,"D415-702-88-391-0-77"))
        try expect(short == long && short.ending == nil,"an ID number: \(short) \(long)")
        try expect(CoveredShape.head(item(.card,"4539000012344821")).groups == CoveredShape.head(item(.card,"371200345641007")).groups,"a card number of 15 digits looks shorter")
        try expect(CoveredShape.head(item(.bank,"004417820593")) == CoveredShape(groups:2,count:4,ending:"0593") && CoveredShape.head(item(.bank,"0044178")).ending == nil,"an account number")
        try expect(CoveredShape.value(Demo.express,.code) == CoveredShape.value(Demo.express,.code2) && CoveredShape.value(Demo.harbor,.pin) == CoveredShape.value,"codes and PINs")
    }
    await test("T-204 a check, a bank letter and a registration are read; a Social Security card is not") {
        let check = values(.bank,[line("LAKEVIEW SAVINGS",0.05,0.1),line("PAY TO THE ORDER OF",0.05,0.4),line(":123456780: 004417820593\" 1024",0.05,0.9)])
        try expect(check[.routing] == "123456780" && check[.number] == "004417820593","a check: \(check)")
        let wrong = values(.bank,[line(":123456789: 004417820593\" 1024",0.05,0.9)])
        try expect(wrong[.routing] == nil && wrong[.number] == nil,"a routing number with a wrong check digit: \(wrong)")
        let letter = values(.bank,[line("Account holder ALEX MORGAN",0.05,0.2),line("Type Savings",0.05,0.3),line("IBAN GB82 WEST 1234 5698 7654 32",0.05,0.4),line("SWIFT / BIC NSBKNL2A",0.05,0.5)])
        try expect(letter[.iban] == "GB82 WEST 1234 5698 7654 32" && letter[.swift] == "NSBKNL2A" && letter[.name] == "ALEX MORGAN" && letter[.accountType] == "Savings","a letter: \(letter)")
        try expect(!BankNumbers.ibanFits("GB83 WEST 1234 5698 7654 32") && BankNumbers.vinFits("1M8GDM9AXKP042788") && !BankNumbers.vinFits("1M8GDM9A1KP042788"),"the check digits")
        let registration = values(.vehicle,[line("FLORIDA VEHICLE REGISTRATION",0.05,0.1),line("PLATE KTW 482",0.05,0.25),line("1M8GDM9AXKP042788",0.05,0.35),line("2019 HONDA CR-V",0.05,0.45),line("OWNER ALEX MORGAN",0.05,0.55),line("EXPIRES 03/31/2027",0.05,0.7)])
        try expect(registration == [.vin:"1M8GDM9AXKP042788",.plate:"KTW 482",.year:"2019",.name:"ALEX MORGAN",.state:"Florida",.expires:"03/31/2027"],"a registration: \(registration)")
        let card = values(.socialSecurity,[line("SOCIAL SECURITY",0.3,0.1),line("123-45-6789",0.3,0.4),line("ALEX MORGAN",0.3,0.6)])
        try expect(card.isEmpty,"a Social Security card was read: \(card)")
        let id = values(.otherID,[line("FLORIDA IDENTIFICATION CARD",0.05,0.1),line("NAME ALEX MORGAN",0.4,0.3),line("NO D415-702-88-391-0",0.4,0.4),line("DOB 05/21/1979",0.4,0.5),line("EXP 05/21/2030",0.4,0.6)])
        try expect(id[.number] == "D415-702-88-391-0" && id[.born] == "05/21/1979" && id[.expires] == "05/21/2030" && id[.name] == "ALEX MORGAN" && id[.pin] == nil,"other identification: \(id)")
    }
    await test("T-205 Add offers every kind once, in five groups, and the list shows every kind") {
        let added = Kind.addGroups.flatMap(\.kinds), listed = Kind.listGroups.flatMap(\.kinds)
        try expect(Kind.addGroups.map(\.title) == ["Money","Identity","Health & memberships","Vehicles","Everything else"],"the groups")
        try expect(added == [.card,.bank,.license,.passport,.socialSecurity,.otherID,.insurance,.membership,.vehicle,.note],"\(added)")
        try expect(Set(listed) == Set(Kind.allCases) && listed.count == Kind.allCases.count,"\(listed)")
        try expect(Kind.allCases.map(\.choice).allSatisfy { $0.first!.isUppercase && $0.dropFirst().split(separator:" ").allSatisfy { $0 == "Security" || $0 == "Social" || $0.first!.isLowercase || $0 == "&" } },"not in sentence case")
    }
    await test("T-206 every kind has notes, and a note is Notes & files everywhere a person reads it") {
        for kind in Kind.allCases { try expect(kind.fields.contains(kind == .note ? .text : .notes),"\(kind) has no notes") }
        try expect(Kind.note.title == "Notes & Files" && Kind.note.choice == "Notes & files" && Kind.note.adding == "Add Notes & Files" && Kind.note.thing == "entry" && Item(kind:.note).title(.text) == "Notes","the words")
        try expect(Kind.allCases.map(\.adding) == ["Add a Card","Add a Driver's License","Add a Passport","Add an Insurance Card","Add a Membership Card","Add Notes & Files","Add a Bank Account","Add a Vehicle","Add a Social Security Card","Add Other Identification"],"the headings")
    }
    await test("T-207 a Social Security number of nine digits is kept as it is printed") {
        let (model,_,_) = await opened(.demo(.empty)); await model.takeStep()
        model.add(.socialSecurity); guard let form = model.form else { throw Failed(message:"no form") }
        form[.ssn] = "912 345 678"; form[.name] = "Alex Morgan"; await model.save(form)
        try expect(model.items.first?[.ssn] == "912-34-5678","\(model.items.first?[.ssn] ?? "nothing")")
        try expect(CardWords.ssn("12-345") == "12-345","another number was changed")
    }
    await test("T-208 the device asks Face ID or Touch ID for each showing of a PIN, and a refusal shows nothing") {
        let device = try DemoDevice(), visit = try await device.visit(); var card = Demo.harbor; card.photos = []
        _ = try await visit.save(card,adding:[])
        let before = device.asked
        try await device.service.confirm(Ask.showPIN.text); try await device.service.confirm(Ask.showPIN.text)
        try expect(device.asked == before+2,"asked \(device.asked-before) times for two showings")
        device.refusal = LockProblem.canceled
        do { try await device.service.confirm(Ask.showPIN.text); throw Failed(message:"a refusal counts as yes") } catch let problem as LockProblem { try expect(problem == .canceled,"\(problem)") }
    }
    await test("T-460 every reason given to Face ID or Touch ID is a short verb phrase that completes \"TouchSafe is trying to ...\" on the Mac, in lowercase, and begins with a capital on an iPhone or iPad") {
        let verbs: Set<String> = ["open","set","show","copy","share","start","change","delete","export","remove","turn"]
        for ask in Ask.allCases {
            let phrase = ask.phrase, first = phrase.split(separator:" ").first.map(String.init) ?? ""
            try expect(verbs.contains(first),"\"\(phrase)\" does not begin with a verb")
            try expect(!phrase.hasSuffix(".") && !phrase.hasSuffix(" "),"\"\(phrase)\" ends with a period or a space")
            try expect(phrase.count < 40,"\"\(phrase)\" is \(phrase.count) signs")
            try expect(ask.text(on:.mac) == phrase && phrase.first?.isLowercase == true,"\"\(phrase)\" is not lowercase on the Mac")
            for device in [Device.phone,.pad] {
                let text = ask.text(on:device)
                try expect(text.first?.isUppercase == true && text.dropFirst() == phrase.dropFirst(),"\"\(text)\" is not the phrase with a capital on the \(device.rawValue)")
            }
        }
        try expect(Set(Ask.allCases.map(\.phrase)).count == Ask.allCases.count,"two reasons read the same")
        try expect(Ask.show(.pin) == .showPIN && Ask.show(.ssn) == .showSSN,"a field asks for its own showing")
        try expect(Ask.setUp.phrase == "set up your vault" && Ask.open.phrase == "open your vault","the first opening and the next ones")
        try expect(Ask.showKey.phrase == "show your Recovery Key" && Ask.copyKey.phrase == "copy your Recovery Key" && Ask.export.phrase == "export your vault","the Recovery Key and the export")
    }
}}
