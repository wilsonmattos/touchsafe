import CoreGraphics
import Foundation

// All lines and pictures are invented. The numbers are the ones that payment companies publish for trying things out.
private let today = Calendar(identifier:.gregorian).date(from:DateComponents(year:2026,month:12,day:18))!
private let number = Spot.field(.number), expires = Spot.field(.expires), name = Spot.field(.name), phone = Spot.field(.phone)
// One line, placed as on a card: x, the middle in y, and the height of the letters, each from 0 to 1.
private func line(_ text: String,_ x: CGFloat,_ y: CGFloat,_ height: CGFloat = 0.05,others: [String] = []) -> TextLine {
    TextLine(text:text,box:CGRect(x:x,y:y-height/2,width:CGFloat(text.count)*height*0.36,height:height),others:others)
}
private func read(_ lines: [TextLine]) -> CardReading { CardText.read(TextPage(lines:lines),today:today) }
private func expect(_ reading: CardReading,_ wanted: [Spot:String],_ when: String) throws {
    for spot in Spot.read where reading.found[spot]?.value != wanted[spot] {
        throw Failed(message:"\(when), \(spot): \(reading.found[spot]?.value ?? "nothing") instead of \(wanted[spot] ?? "nothing")")
    }
}
private func seen(_ card: [DemoPictures.Print],_ looks: DemoPictures.Looks = .init()) async throws -> CardReading {
    try await vision.card(DemoPictures.printed(card,looks),today:today)
}

// Gives each picture its lines, and can be held until the test says so.
private final class Script: TextReader, @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [Data:[TextLine]] = [:], held = false, count = 0, broken = false
    func fail(_ on: Bool) { lock.withLock { broken = on } }
    func set(_ data: Data,_ lines: [TextLine]) { lock.withLock { pages[data] = lines } }
    func hold(_ on: Bool) { lock.withLock { held = on } }
    var asked: Int { lock.withLock { count } }
    func page(_ jpeg: Data,turns: Int) async throws -> TextPage {
        lock.withLock { count += 1 }
        while lock.withLock({ held }) { try? await Task.sleep(for:.milliseconds(2)) }       // goes on after a cancel, as a late answer would
        if lock.withLock({ broken }) { throw Failed(message:"the reader failed") }
        return TextPage(lines:turns == 0 ? lock.withLock { pages[jpeg] ?? [] } : [])
    }
}
private struct SamePicture: PictureCleaner { func clean(_ data: Data) async throws -> CleanPicture { CleanPicture(jpeg:data,width:100,height:63) } }
@MainActor private func until(_ what: String,_ ok: () -> Bool) async throws {
    for _ in 0..<1000 { if ok() { return }; try await Task.sleep(for:.milliseconds(3)) }
    throw Failed(message:"never: \(what)")
}

enum ReadTests { @MainActor static func run() async {
    let front = [line("Harbor Bank",0.06,0.12,0.09),line("Platinum Rewards",0.06,0.22),line("ALEX MORGAN",0.06,0.88,0.06),line("debit",0.84,0.78),line("VISA",0.8,0.88,0.1)]
    let back = [line("4000 0566 5566 5556",0.06,0.4,0.06),line("VALID THRU 09/29",0.06,0.5,0.035),line("SECURITY CODE 407",0.4,0.5,0.035),line("ALEX MORGAN",0.06,0.56,0.04),
                line("Customer service 1-800-555-0142",0.06,0.68,0.03),line("Outside the U.S. call collect 1-302-555-0199",0.06,0.73,0.03),
                line("This card is issued by Harbor Bank, N.A., pursuant to a license from Visa U.S.A. Inc.",0.06,0.8,0.024),line("0093817 5520118 REV 03/24",0.06,0.94,0.02)]
    let whole: [Spot:String] = [.title:"Harbor Bank",number:"4000 0566 5566 5556",expires:"09/29",name:"ALEX MORGAN",phone:"800 555 0142"]

    await test("T-65 a card with everything on the back is read from both sides, in any order") {
        try expect(read(front),[.title:"Harbor Bank",name:"ALEX MORGAN"],"the front")
        try expect(read(back),whole,"the back")
        for sides in [[front,back],[back,front]] { try expect(CardReading.combined(sides.map { read($0) }),whole,"both") }
        try expect(CardReading.combined([read(front)]),[.title:"Harbor Bank",name:"ALEX MORGAN"],"the front alone")
    }
    await test("T-65 the number is found in every way it is printed, and only with its check digit") {
        let ways: [(String,[TextLine],String?)] = [
            ("together",[line("4000056655665556",0.1,0.5)],"4000 0566 5566 5556"),
            ("with dashes",[line("4000-0566-5566-5556",0.1,0.5)],"4000 0566 5566 5556"),
            ("in four pieces",[line("4000",0.1,0.5),line("0566",0.22,0.5),line("5566",0.34,0.505),line("5556",0.46,0.51)],"4000 0566 5566 5556"),
            ("in four lines",[line("4000",0.1,0.3),line("0566",0.1,0.37),line("5566",0.1,0.44),line("5556",0.1,0.51)],"4000 0566 5566 5556"),
            ("in four lines beside a date",[line("4000",0.1,0.3),line("0566 1234",0.1,0.37),line("5566",0.1,0.44),line("5556  09/29",0.1,0.51)],"4000 0566 5566 5556"),
            ("in two lines",[line("4000 0566",0.1,0.3),line("5566 5556",0.1,0.37)],"4000 0566 5566 5556"),
            ("American Express",[line("3782 822463 10005",0.1,0.5)],"3782 822463 10005"),
            ("American Express in three lines",[line("3782",0.1,0.3),line("822463",0.1,0.37),line("10005",0.1,0.44)],"3782 822463 10005"),
            ("with letters that look like digits",[line("4OOO O566 5566 5556",0.1,0.5)],"4000 0566 5566 5556"),
            ("with a second try",[line("4000 0566 5566 5558",0.1,0.5,others:["4000 0566 5566 5556"])],"4000 0566 5566 5556"),
            ("after the first four digits in small print",[line("5555 5555 5555 4444",0.1,0.6,0.1),line("5555",0.1,0.67,0.03)],"5555 5555 5555 4444"),
            ("beside its code",[line("4000 0566 5566 5556 407",0.1,0.5)],"4000 0566 5566 5556"),
            ("a wrong check digit",[line("4000 0566 5566 5557",0.1,0.5)],nil),
            ("a digit too few",[line("4000 0566 5566 555",0.1,0.5)],nil),
            ("no card begins like this",[line("9000 0000 0000 0001",0.1,0.5)],nil),
            ("zeros",[line("0000 0000 0000 0000",0.1,0.5)],nil),
            ("a long number of something else",[line("40000566556655561234",0.1,0.5)],nil),
            ("two numbers that both fit",[line("4000 0566 5566 5556",0.1,0.3),line("5555 5555 5555 4444",0.1,0.6)],nil),
            ("pieces far from each other",[line("4000 0566",0.05,0.2),line("5566 5556",0.6,0.9)],nil)]
        for (what,lines,wanted) in ways { try expect(read(lines).found[number]?.value == wanted,"\(what): \(read(lines).found[number]?.value ?? "nothing")") }
        try expect(CardReading.combined([read([line("4000 0566 5566 5556",0.1,0.3)]),read([line("5555 5555 5555 4444",0.1,0.3)])]).found[number] == nil,"two sides with different numbers")
    }
    await test("T-65 only the end of a card is its expiration") {
        let ways: [(String,[TextLine],String?)] = [
            ("from and thru",[line("VALID FROM 01/24 THRU 01/29",0.1,0.5)],"01/29"),
            ("words above",[line("VALID FROM",0.1,0.5,0.03),line("VALID THRU",0.4,0.5,0.03),line("01/24",0.1,0.55),line("01/29",0.4,0.55)],"01/29"),
            ("words above, each pair in one line",[line("VALID FROM      VALID THRU",0.1,0.5),line("  01/24            01/29  ",0.1,0.56)],"01/29"),
            ("words in two lines beside it",[line("VALID",0.1,0.49,0.02),line("THRU",0.1,0.515,0.02),line("01/29",0.15,0.5)],"01/29"),
            ("a year of four digits",[line("EXPIRES 01/2029",0.1,0.5)],"01/29"),
            ("an expired card",[line("EXP 02/25",0.1,0.5)],"02/25"),
            ("alone and in the future",[line("01/29",0.1,0.5)],"01/29"),
            ("alone and in the past, as a date of printing",[line("03/24",0.1,0.5)],nil),
            ("only from",[line("VALID FROM 01/27",0.1,0.5)],nil),
            ("member since",[line("MEMBER SINCE 01/27",0.1,0.5)],nil),
            ("a revision",[line("REV 03/27",0.1,0.5)],nil),
            ("two without words",[line("01/27",0.1,0.5),line("01/29",0.5,0.5)],nil),
            ("two ends",[line("EXP 01/27",0.1,0.3),line("EXP 01/29",0.1,0.7)],nil),
            ("no such month",[line("VALID THRU 13/29",0.1,0.5)],nil),
            ("a whole date",[line("EXP 01/29/2031",0.1,0.5)],nil),
            ("all day",[line("Call 24/7",0.1,0.5)],nil)]
        for (what,lines,wanted) in ways { try expect(read(lines).found[expires]?.value == wanted,"\(what): \(read(lines).found[expires]?.value ?? "nothing")") }
    }
    await test("T-65 the name of a card is its bank, and not its kind") {
        let ways: [(String,[String],String?)] = [
            ("one line for all",["HARBOR BANK Debit"],"Harbor Bank"),("only its kind",["Debit","Visa","Platinum","World Elite"],nil),("a credit union",["CEDAR CREDIT UNION"],"Cedar Credit Union"),
            ("an abbreviation",["PNC BANK"],"PNC Bank"),("a known one",["CHASE","SAPPHIRE"],"Chase"),("one word",["Harborbank"],"Harborbank"),
            ("American Express",["AMERICAN EXPRESS"],"American Express"),("a bank with that network",["AMERICAN EXPRESS","Harbor Bank"],"Harbor Bank"),
            ("a sentence",["Visit your bank to activate this card"],nil),("a sentence that says it",["This card is the property of Harbor Bank and must be returned"],"Harbor Bank"),
            ("two banks",["Harbor Bank","Cedar Bank"],nil),("a product that nobody can know",["Evergreen"],nil),("with its website",["Evergreen","www.evergreen.com"],"Evergreen"),("online banking",["Online Banking 24 hours"],nil)]
        for (what,lines,wanted) in ways {
            let reading = CardReading.combined([read(lines.enumerated().map { line($1,0.1,0.1+0.1*CGFloat($0)) })])
            try expect(reading.found[.title]?.value == wanted,"\(what): \(reading.found[.title]?.value ?? "nothing")")
        }
        let wrapped = [line("This card is issued by Harbor",0.1,0.5,0.03),line("Bank, N.A., pursuant to a license",0.1,0.535,0.03)]
        try expect(read(wrapped).found[.title]?.value == "Harbor Bank","over two lines: \(read(wrapped).found[.title]?.value ?? "nothing")")
    }
    await test("T-65 a name on the card is a person, or it stays empty") {
        for words in ["PLATINUM REWARDS","CASH BACK","Customer Service","AUTHORIZED SIGNATURE","NEW YORK","DEMO CARD","VALID THRU","MORGAN DESIGN LLC","ALEX"] {
            try expect(read([line("4000 0566 5566 5556",0.06,0.6),line(words,0.06,0.88)]).found[name] == nil,"\(words) is not a person")
        }
        for words in ["ALEX MORGAN","ALEXANDRA M WHITFIELD","JO-ANN O'NEIL","MR ALEX MORGAN"] {
            let found = read([line("4000 0566 5566 5556",0.06,0.6),line(words,0.06,0.88)]).found[name]?.value
            try expect(found == words.replacingOccurrences(of:"MR ",with:""),"\(words): \(found ?? "nothing")")
        }
        try expect(read([line("4000 0566 5566 5556",0.06,0.6),line("ALEX MORGAN",0.06,0.85),line("SAM WHITFIELD",0.06,0.93)]).found[name] == nil,"two people")
    }
    await test("T-65 the phone of the issuer is the one for questions") {
        let ways: [(String,[String],String?)] = [
            ("with words",["Customer service: 1-800-555-0142","Lost or stolen: 1-800-555-0143","TTY 1-800-555-0144"],"800 555 0142"),("in brackets",["Call (800) 555-0142"],"800 555 0142"),
            ("only for travelers",["Outside the U.S. call collect 1-302-555-0199"],nil),("two that say nothing",["800-555-0142","800-555-0143"],nil),("a fax",["FAX 800-555-0142"],nil),("a card number",["4000 0566 5566 5556"],nil)]
        for (what,lines,wanted) in ways {
            let found = read(lines.enumerated().map { line($1,0.1,0.1+0.1*CGFloat($0)) }).found[phone]?.value
            try expect(found == wanted,"\(what): \(found ?? "nothing")")
        }
    }
    await test("T-65 a security code is read with the rest, and an American Express keeps its two apart") {
        let seen = read(back)
        try expect(seen.codes[3]?.value == "407" && seen.codes[4] == nil,"the back: \(seen.codes)")
        try expect(read(front).codes.isEmpty && CardReading.combined([read(front),seen]).codes[3]?.value == "407","the front says nothing, the sides together say 407")
        // American Express: four digits in front beside the number, three on the back with the signature.
        let amexFront = [line("3782 822463 10005",0.06,0.6,0.1),line("7315",0.8,0.43),line("MEMBER SINCE 98",0.06,0.75,0.03),line("ALEX MORGAN",0.06,0.85,0.05)]
        let amexBack = [line("AUTHORIZED SIGNATURE",0.06,0.3,0.03),line("264",0.7,0.5),line("Customer service 1-800-555-0177",0.06,0.8,0.03)]
        let front4 = read(amexFront), back3 = read(amexBack)
        try expect(front4.codes[4]?.value == "7315" && front4.codes[3] == nil,"American Express, front: \(front4.codes)")
        try expect(back3.codes[3]?.value == "264" && back3.codes[4] == nil,"American Express, back: \(back3.codes)")
        for sides in [[front4,back3],[back3,front4]] {
            let both = CardReading.combined(sides)
            try expect(both.codes[4]?.value == "7315" && both.codes[3]?.value == "264" && both.codes.count == 2,"both sides: \(both.codes)")
        }
        try expect(read([line("3782 822463 10005",0.06,0.2),line("264",0.7,0.5)]).codes[3]?.value == "264","American Express, back with its number")
        try expect(read([line("5556 407",0.5,0.5),line("4000 0566 5566 5556",0.06,0.2)]).codes[3]?.value == "407","after the last digits")
        // Pieces of the number are never a code, whichever way the number is split into lines.
        for (what,lines) in [("in three lines",[line("3782",0.1,0.3),line("822463",0.1,0.37),line("10005",0.1,0.44)]),
                             ("in three lines with the code",[line("3782",0.1,0.3),line("822463",0.1,0.37),line("10005",0.1,0.44),line("7315",0.8,0.3)]),
                             ("a piece in the middle",[line("3782 822463 10005",0.06,0.6,0.1),line("8224",0.8,0.43)]),
                             ("a piece at the end",[line("3782 822463 10005",0.06,0.6,0.1),line("0005",0.8,0.43)]),
                             ("the first four",[line("3782 822463 10005",0.06,0.6,0.1),line("3782",0.8,0.43)])] {
            let got = read(lines).codes[4]?.value
            try expect(got == (what == "in three lines with the code" ? "7315" : nil),"\(what): \(got ?? "nothing")")
        }
        // Two different codes of the same weight say nothing. A code with its label beats one without.
        let other = read([line("118",0.7,0.5)])
        try expect(CardReading.combined([seen,other]).codes[3]?.value == "407","a labeled code lost to a lone one")
        try expect(CardReading.combined([read([line("407",0.7,0.5)]),other]).codes[3] == nil,"two lone codes: one was picked")
        for nothing in [[line("407",0.1,0.3),line("118",0.1,0.6)],[line("4000 0566 5566 5556",0.1,0.2),line("7315",0.8,0.5)],[line("1-800-555-0142",0.1,0.5)]] {
            try expect(read(nothing).codes.isEmpty,"not a code for certain: \(read(nothing).codes)")
        }
    }

    // In the form
    let script = Script(), a = try! DemoPictures.printed(DemoPictures.modernFront), b = try! DemoPictures.printed(DemoPictures.modernBack)
    script.set(a,front); script.set(b,back)
    @MainActor func start(_ scenario: DemoScenario = .empty) async throws -> (AppModel,CardForm,DemoVault) {
        script.hold(false)
        let vault = DemoVault(scenario), (model,_,clock) = await opened(Services(vault:vault,pictures:SamePicture()),text:script)
        clock.now = today
        model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        return (model,form,vault)
    }
    // The code is read like the rest.
    let everything = whole.merging([Spot.field(.code):"407"]) { $1 }, all = Set(everything.keys)
    await test("T-65 both pictures fill the form, and what somebody typed stays") {
        for pictures in [[a,b],[b,a]] {
            let (model,form,_) = try await start()
            form[.name] = "A. Morgan"
            await model.take(pictures,into:form); try await until("read") { !form.isLooking }
            for spot in all where spot != name { try expect(form.value(spot) == everything[spot],"\(spot): \(form.value(spot))") }
            try expect(form[.name] == "A. Morgan" && form.unchecked == all.subtracting([name]) && !form.foundNothing,"typed: \(form[.name]), \(form.unchecked)")
            try expect(form.hides(.number) && form.shots.map(\.id).contains(form.place(number)?.shot),"the number is open, or has no picture")
        }
        // What somebody emptied stays empty, and nothing appears where somebody is typing.
        let (model,form,_) = try await start()
        form.typing = phone; await model.take([a],into:form); try await until("read") { !form.isLooking }
        form.item.title = ""; await model.take([b],into:form); try await until("read") { !form.isLooking }
        try expect(form.item.title.isEmpty && form[.phone].isEmpty && form[.number] == whole[number],"emptied or typing: \(form.item.title), \(form[.phone])")
        form.typing = nil
        try expect(form[.phone] == whole[phone],"not filled after typing")
        // A saved card keeps what it has.
        let old = Item(kind:.card,title:"Old Name",fields:[.number:"5555 5555 5555 4444",.expires:"01/27"]), edit = CardForm(old)
        model.form = edit; await model.take([a,b],into:edit); try await until("read") { !edit.isLooking }
        try expect(edit.item.title == "Old Name" && edit[.number] == old[.number] && edit[.expires] == "01/27" && edit.unchecked == [name,phone,.field(.code)],"a saved value was changed: \(edit.unchecked)")
    }
    await test("T-65 a card that was saved with pictures and empty fields is read when somebody asks") {
        let (model,first,vault) = try await start()
        await model.take([a,b],into:first); await model.saveUnread(first)
        guard let id = vault.items.first?.id, vault.items[0].fields.isEmpty, vault.items[0].photos.count == 2 else { throw Failed(message:"no such card: \(vault.items)") }
        let asked = script.asked
        model.edit(id); guard let form = model.form else { throw Failed(message:"no form") }
        try expect(form.mayRead && !form.isLooking && script.asked == asked,"not offered, or read without asking")
        model.readPictures(form); try await until("read") { !form.isLooking }
        try expect(form.unchecked == all && !form.mayRead,"\(form.unchecked)")
        await model.save(form); try expect(vault.items[0].fields.isEmpty,"saved unseen")
        await model.confirm(all,in:form)
        try expect(vault.items.count == 1 && vault.items[0][.number] == "4000056655665556" && vault.items[0].photos.count == 2,"\(vault.items)")
        // A card that has everything is not offered it.
        let (full,_,_) = await opened(text:script); full.edit(full.items.first { $0.title == "Harbor Bank" }!.id); try expect(full.form?.mayRead == false,"offered for nothing")
    }
    await test("T-65 nothing found is said, and the form goes on") {
        let (model,form,vault) = try await start(), blank = Data("no text".utf8)
        await model.take([blank],into:form); try await until("read") { !form.isLooking }
        try expect(form.foundNothing && form.unchecked.isEmpty && form.problem == nil,"not said")
        form.item.title = "Typed Bank"; await model.save(form)
        try expect(model.form == nil && vault.items.first?.title == "Typed Bank","not saved")
    }
    await test("T-67 nothing that was read is saved before somebody confirmed it") {
        let (model,form,vault) = try await start()
        await model.take([a,b],into:form); try await until("read") { !form.isLooking }
        await model.save(form)
        try expect(vault.items.isEmpty && model.form === form && form.checking == .save,"saved, or not led to the check")
        await model.confirm([.title,number],in:form)        // two of five
        try expect(vault.items.isEmpty && form.unchecked == all.subtracting([.title,number]) && form.checking == .save,"half is enough")
        await model.confirm(form.unchecked,in:form)
        try expect(vault.items.count == 1,"not saved after all of it: \(vault.items.count) cards")
        try expect(model.form == nil && vault.items.count == 1 && vault.items[0].title == "Harbor Bank" && vault.items[0][.number] == "4000056655665556" && vault.items[0].photos.count == 2,"saved wrongly: \(vault.items)")
        // Nothing is confirmed from outside of the page that shows it.
        let (second,other,store) = try await start()
        await second.take([b],into:other); try await until("read") { !other.isLooking }
        await second.confirm(all,in:other); try expect(other.unchecked == all && store.items.isEmpty,"confirmed unseen")
        // Changing a value is enough for that one, and typing the slash or a space is no change.
        other[.expires] = "0929"; try expect(other.unchecked.contains(expires),"a slash counts as a change")
        other[.expires] = "10/29"; other.item.title = "Harbor"; other[.phone] = ""
        try expect(other.unchecked == [number,name,.field(.code)],"\(other.unchecked)")
        await second.save(other); try expect(store.items.isEmpty && other.checking == .save,"the rest was saved unseen")
        await second.confirm(other.unchecked,in:other)
        try expect(store.items.first?[.expires] == "10/29" && store.items.first?[.phone] == "" && store.items.first?.title == "Harbor","\(store.items)")
    }
    await test("T-67 Save during the reading waits, and leads to the check") {
        let (model,form,vault) = try await start()
        script.hold(true); await model.take([a,b],into:form)
        try expect(form.isLooking && !form.busy,"it is not reading, or it blocks the form")
        form[.notes] = "typed meanwhile"; await model.save(form)
        try expect(form.waitsToSave && vault.items.isEmpty,"saved half a card")
        script.hold(false); try await until("the check") { form.checking == .save }
        try expect(vault.items.isEmpty && form[.notes] == "typed meanwhile" && !form.waitsToSave,"saved unseen")
        // Or it does not wait.
        let (second,other,store) = try await start()
        other.item.title = "Typed Bank"; script.hold(true); await second.take([b],into:other); await second.save(other); await second.saveUnread(other)
        try expect(second.form == nil && store.items.first?.title == "Typed Bank" && store.items.first?.fields.isEmpty == true,"\(store.items)")
        script.hold(false); try await Task.sleep(for:.milliseconds(60)); try expect(store.items.count == 1 && other.unchecked.isEmpty && other[.number].isEmpty,"it arrived late")
    }
    await test("T-65 a lock, Cancel, or a picture that goes ends its reading, and nothing arrives late") {
        @MainActor func late(_ what: String,_ form: CardForm,_ gone: @MainActor () async -> Void) async throws {
            let before = form.item
            await gone(); script.hold(false); try await Task.sleep(for:.milliseconds(80))
            try expect(form.item == before && form.unchecked.isEmpty && !form.isLooking && form.checking == nil,"\(what): \(form.unchecked)")
        }
        var (model,form,_) = try await start()
        script.hold(true); await model.take([b],into:form); try await late("a lock",form) { model.lock() }
        await model.unlock(); try expect(model.form === form && form.mayRead,"after the lock nobody can ask again")
        model.readPictures(form); try await until("read again") { !form.isLooking }; try expect(form.unchecked == all,"not read again")
        (model,form,_) = try await start()
        script.hold(true); await model.take([b],into:form); try await late("Cancel",form) { model.form = nil }
        (model,form,_) = try await start()
        script.hold(true); await model.take([b],into:form); try await late("removed",form) { form.shots.removeAll() }
        // Replaced while it is read: only the new one counts.
        (model,form,_) = try await start()
        script.hold(true); await model.take([b],into:form)
        await model.cut(a,into:form,replacing:form.shots[0]); await model.finishCutting(form)
        script.hold(false); try await until("the new one") { !form.isLooking }
        try expect(form.unchecked == [.title,name] && form[.number].isEmpty,"the old picture filled in: \(form.unchecked)")
        // And what nobody confirmed goes with its picture.
        (model,form,_) = try await start()
        await model.take([a,b],into:form); try await until("read") { !form.isLooking }
        form.checking = .look; await model.confirm([name],in:form)
        let backside = form.place(number)?.shot
        form.shots.removeAll { $0.id == backside }
        try expect(form.unchecked == [.title] && form[.number].isEmpty && form[.name] == "ALEX MORGAN","\(form.unchecked)")
        // The page that compares shows the number, so a look away closes it.
        form.checking = .look; model.moved(to:.inactive); try expect(form.checking == nil,"still in front")
    }
    await test("T-65 the code is filled in like the other values, and is checked, too") {
        let (model,form,vault) = try await start()
        await model.take([a,b],into:form); try await until("read") { !form.isLooking }
        try expect(form[.code] == "407" && form.hides(.code) && form.unchecked == all && form.place(.field(.code))?.shot != nil,"\(form[.code]), \(form.unchecked)")
        await model.save(form); try expect(vault.items.isEmpty,"saved unseen")
        await model.confirm(all,in:form); try expect(vault.items.first?[.code] == "407","not saved: \(vault.items)")
        // A failed look takes nothing away, and a typed code is never read over.
        let (second,other,_) = try await start()
        other[.code] = "000"; await second.take([b],into:other); try await until("read") { !other.isLooking }
        try expect(other[.code] == "000" && !other.unchecked.contains(.field(.code)),"read over a typed code")
        // The three digits belong to another field once the number is an American Express.
        let (third,again,_) = try await start()
        await third.take([a,b],into:again); try await until("read") { !again.isLooking }
        again[.number] = "3782 822463 10005"; try expect(again[.code].isEmpty && again[.code2] == "407" && again.unchecked.contains(.field(.code2)),"\(again[.code]), \(again[.code2])")
        try expect(!again.unchecked.contains(.field(.code)),"an empty code is still to be checked")
    }
    await test("T-43 an American Express is read into its two codes: four digits from the front, three from the back") {
        let front = try DemoPictures.printed(DemoPictures.amexFront), back = Data("amex back".utf8), code = Spot.field(.code), code2 = Spot.field(.code2)
        script.set(front,[line("3782 822463 10005",0.06,0.6,0.1),line("7315",0.8,0.43),line("03/29",0.06,0.72,0.04),line("ALEX MORGAN",0.06,0.85,0.05)])
        script.set(back,[line("AUTHORIZED SIGNATURE",0.06,0.3,0.03),line("264",0.7,0.5)])
        for pictures in [[front,back],[back,front]] {
            let (model,form,_) = try await start()
            await model.take(pictures,into:form); try await until("read") { !form.isLooking }
            try expect(form[.number] == "3782 822463 10005" && form[.code] == "7315" && form[.code2] == "264","\(form[.number]), \(form[.code]), \(form[.code2])")
            try expect(form.unchecked.isSuperset(of:[code,code2]) && form.title(.code) == "4-digit code (front)" && form.title(.code2) == "3-digit code (back)","\(form.unchecked)")
            try expect(form.place(code)?.shot != nil && form.place(code2)?.shot != nil && form.place(code)?.shot != form.place(code2)?.shot,"each code is compared with its own picture")
        }
        // The back alone has no number to say what it is: its three digits wait in the first field until the front comes.
        let (model,form,_) = try await start()
        await model.take([back],into:form); try await until("read") { !form.isLooking }
        try expect(form[.code] == "264" && form[.code2].isEmpty,"\(form[.code]), \(form[.code2])")
        await model.take([front],into:form); try await until("read") { !form.isLooking }
        try expect(form[.code] == "7315" && form[.code2] == "264","after the front: \(form[.code]), \(form[.code2])")
        // Nothing ever lands in the wrong field, also when the person had typed one of them.
        let (second,typed,_) = try await start()
        typed[.code2] = "999"; await second.take([front,back],into:typed); try await until("read") { !typed.isLooking }
        try expect(typed[.code] == "7315" && typed[.code2] == "999","a typed code was read over: \(typed[.code]), \(typed[.code2])")
    }
    await test("T-66 each value is compared with its own strip of the picture") {
        let (model,form,_) = try await start()
        await model.take([a,b],into:form); try await until("read") { !form.isLooking }
        let strips = await model.strips(Array(all),in:form)
        try expect(Set(strips.keys) == all,"missing: \(all.subtracting(strips.keys))")
        for (spot,strip) in strips { try expect(strip.width > 20 && strip.height > 10 && strip.height < 400,"\(spot): \(strip.width) by \(strip.height)") }
        model.lock(); try expect(await model.strips(Array(all),in:form).isEmpty || !model.isOpen,"strips after the lock")
    }

    // With the real recognizer, through the form, as a person adds them.
    await test("T-65 the number may be on the front or on the back, whichever side comes first, alone or with the wrong name") {
        let older: [Spot:String] = [.title:"Cedar Credit Union",number:"5555 5555 5555 4444",expires:"01/29",name:"ALEXANDRA M WHITFIELD",phone:"800 555 0177",.field(.code):"118"]
        try await readerReady()
        var wrong: [String] = []
        for (card,face,behind,wanted,numberInFront) in [("number behind",DemoPictures.modernFront,DemoPictures.modernBack,everything,false),("number in front",DemoPictures.olderFront,DemoPictures.olderBack,older,true)] {
            let one = try DemoPictures.printed(face), two = try DemoPictures.printed(behind)
            for (how,pictures,sides) in [("front first",[one,two],[Side.front,.back]),("back first",[two,one],[.back,.front]),("front first, names swapped",[one,two],[.back,.front]),("back first, names swapped",[two,one],[.front,.back]),
                                         ("front alone",[one],[.front]),("front alone, called back",[one],[.back]),("back alone",[two],[.back]),("back alone, called front",[two],[.front])] {
                let (model,_,clock) = await opened(Services(vault:DemoVault(.empty),pictures:ImagePictureCleaner()),text:vision); clock.now = today
                model.add(); guard let form = model.form else { throw Failed(message:"no form") }
                for (picture,side) in zip(pictures,sides) { await model.take([picture],into:form); if let last = form.shots.indices.last { form.shots[last].side = side } }
                for _ in 0..<40_000 where form.isLooking { try await Task.sleep(for:.milliseconds(3)) }
                let got = Dictionary(uniqueKeysWithValues:form.unchecked.map { ($0,form.value($0)) })
                if pictures.count == 2 { if got != wanted { wrong.append("\(card), \(how): \(got)") }; continue }
                // One side alone gives what is printed on it, and nothing that is wrong.
                let hasNumber = (pictures[0] == one) == numberInFront
                if (got[number] != nil) != hasNumber || got.contains(where:{ wanted[$0.key] != $0.value }) || hasNumber && got[expires] != wanted[expires] { wrong.append("\(card), \(how): \(got)") }
            }
        }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
    }
    await test("T-65 drawn cards are read by the device") {
        let older: [Spot:String] = [.title:"Cedar Credit Union",number:"5555 5555 5555 4444",expires:"01/29",name:"ALEXANDRA M WHITFIELD"]
        let amex: [Spot:String] = [.title:"American Express",number:"3782 822463 10005",expires:"03/29",name:"ALEX MORGAN"]
        let stacked: [Spot:String] = [.title:"Juniper Bank",number:"4000 0566 5566 5556",expires:"12/30",name:"ALEX MORGAN"]
        try await readerReady()
        var wrong: [String] = []
        for (what,looks) in [("plain",DemoPictures.Looks()),("tilted",.init(tilt:4)),("tilted the other way",.init(tilt:-5)),("glare",.init(glare:true)),("low contrast",.init(faint:true)),
                             ("light on a light table",.init(onLight:true)),("light, faint and tilted",.init(tilt:3,faint:true,onLight:true)),("on its side",.init(turns:1)),("upside down",.init(turns:2))] {
            for (card,pages,wanted) in [("modern",[DemoPictures.modernFront,DemoPictures.modernBack],whole),("older",[DemoPictures.olderFront],older),("American Express",[DemoPictures.amexFront],amex),("four lines",[DemoPictures.stackedFront],stacked)] {
                var sides: [CardReading] = []
                for page in pages { sides.append(try await seen(page,looks)) }
                let reading = CardReading.combined(sides)
                do { try expect(reading,wanted,"\(card), \(what)") } catch let no as Failed { wrong.append(no.message) }
                // The code is read like the rest, and only the one that is printed may come out of it.
                if let stray = reading.codes.values.first(where:{ !["407","7315","118"].contains($0.value) }) { wrong.append("\(card), \(what): the code \(stray.value) is not printed") }
            }
        }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
    }
} }
