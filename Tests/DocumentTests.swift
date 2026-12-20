import CoreGraphics
import CoreImage
import CryptoKit
import Foundation

// Invented documents only: the sample passport that ICAO prints in its document 9303, and a license nobody has.
private let today = Calendar(identifier:.gregorian).date(from:DateComponents(year:2026,month:12,day:18))!
private func line(_ text: String,_ x: CGFloat,_ y: CGFloat,_ height: CGFloat = 0.04) -> TextLine { TextLine(text:text,box:CGRect(x:x,y:y-height/2,width:CGFloat(text.count)*height*0.36,height:height)) }
private func read(_ kind: Kind,_ lines: [TextLine],_ bars: [String] = []) -> CardReading { CardReading.combined([DocumentText.read(TextPage(lines:lines),kind,barcodes:bars.map { Barcode(text:$0,box:CGRect(x:0.1,y:0.1,width:0.8,height:0.4)) },today:today)]) }
private func values(_ reading: CardReading) -> [Field:String] { Dictionary(uniqueKeysWithValues:reading.found.compactMap { spot,found in if case .field(let field) = spot { return (field,found.value) } else { return nil } }) }
private func same(_ reading: CardReading,_ wanted: [Field:String],_ when: String) throws { let got = values(reading); if got != wanted { throw Failed(message:"\(when): \(got.filter { wanted[$0.key] != $0.value }) instead of \(wanted.filter { got[$0.key] != $0.value })") } }
private let one = DemoPictures.sampleLines[0], two = DemoPictures.sampleLines[1]
private let anna: [Field:String] = [.number:"L898902C3",.name:"ANNA MARIA ERIKSSON",.born:"08/12/1974",.expires:"04/15/2012"]
private func license(_ change: (inout [String]) -> Void = { _ in }) -> String {
    var all = ["DAQM620014479210","DCSMORGAN","DDEN","DACALEX","DDFN","DADJAMIE","DDGN","DCAE","DCBNONE","DBD10152022","DBB05211979","DBA05212030","DBC1","DAG12 HARBOR LANE","DAIANYTOWN","DAJFL","DAK320000000  ","DCGUSA"]
    change(&all)
    return "@\n\u{1e}\rANSI 636010090102DL00410278ZF03190008DL"+all.joined(separator:"\n")+"\rZFZFA\r"
}
private let morgan: [Field:String] = [.number:"M620014479210",.name:"ALEX JAMIE MORGAN",.born:"05/21/1979",.issued:"10/15/2022",.expires:"05/21/2030",.state:"Florida",.licenseClass:"E",.address:"12 HARBOR LANE, ANYTOWN, FL 32000"]
private func barcode(_ text: String) -> CGImage? {
    guard let filter = CIFilter(name:"CIPDF417BarcodeGenerator"), let data = text.data(using:.isoLatin1) else { return nil }
    filter.setValue(data,forKey:"inputMessage"); filter.setValue(2,forKey:"inputCorrectionLevel")
    return filter.outputImage.flatMap { CIContext().createCGImage($0,from:$0.extent) }
}

enum DocumentTests { @MainActor static func run() async {
    await test("T-65 a passport is read from its two lines, each value with its check digit") {
        try same(read(.passport,[line(one,0.05,0.85),line(two,0.05,0.93)]),anna,"the sample of ICAO 9303")
        func second(_ change: (inout [Character]) -> Void) -> [TextLine] { var a = Array(two); change(&a); return [line(one,0.05,0.85),line(String(a),0.05,0.93)] }
        func without(_ fields: Field...) -> [Field:String] { anna.filter { !fields.contains($0.key) } }
        let ways: [(String,[TextLine],[Field:String],Bool)] = [
            ("a wrong digit in the number",second { $0[1] = "9" },without(.number),true),("a wrong check digit of the number",second { $0[9] = "7" },without(.number),true),
            ("a wrong birth date",second { $0[14] = "5" },without(.born),false),("a wrong end",second { $0[22] = "3" },without(.expires),false),
            ("letters that look like digits",second { $0[5] = "O"; $0[15] = "O" },anna,false),
            ("a zero in the country and in the name",[line(one.replacingOccurrences(of:"ERIKSSON",with:"ERIKSS0N"),0.05,0.85),line(two.replacingOccurrences(of:"UTO",with:"UT0"),0.05,0.93)],anna,false),
            ("a few signs less at the end",[line(one,0.05,0.85),line(String(two.dropLast(5)),0.05,0.93)],anna,false),("other signs for the filling",[line(one.replacingOccurrences(of:"<<",with:"\u{ab}"),0.05,0.85),line(two.replacingOccurrences(of:"<",with:"\u{2039}"),0.05,0.93)],anna,false),
            ("spaces between",[line("P<UTOERIKSSON<<ANNA<MARIA <<<<<<<<<<<<< <<<<<<",0.05,0.85),line("L898902C36UTO 7408122F1204159 ZE184226B<<<<<10",0.05,0.93)],anna,false),
            ("half of the line is gone",[line(one,0.05,0.85),line(String(two.prefix(20)),0.05,0.93)],[:],false),("only the first line",[line(one,0.05,0.85)],[:],false),("the second line alone",[line(two,0.05,0.93)],without(.name),false),
            ("no passport",[line("HARBOR BANK 4000 0566 5566 5556",0.05,0.5)],[:],false)]
        for (what,lines,wanted,misfit) in ways { let got = read(.passport,lines); try same(got,wanted,what); try expect(got.misfit == misfit,"\(what): misfit \(got.misfit)") }
        // A real country has its name, and a child is not a hundred years old.
        func made(_ number: String,_ nation: String,_ born: String,_ end: String) -> String { func c(_ t: String) -> String { String(MachineLine.check(Substring(t))!) }; return (number+c(number)+nation+born+c(born)+"F"+end+c(end)).padding(toLength:44,withPad:"<",startingAt:0) }
        try same(read(.passport,[line(made("X04417290","USA","190521","310409"),0.05,0.93)]),[.number:"X04417290",.country:"United States",.born:"05/21/2019",.expires:"04/09/2031"],"a child")
        try same(read(.passport,[line(made("C01X0006H","D<<","640812","271031"),0.05,0.93)]),[.number:"C01X0006H",.country:"Germany",.born:"08/12/1964",.expires:"10/31/2027"],"a German one")
    }
    await test("T-65 what is only printed on a passport is taken with its name, and never a date with two meanings") {
        func printed(_ date: String) -> [TextLine] { [line(one,0.05,0.85),line(two,0.05,0.93),line("Date of issue",0.4,0.5,0.025),line(date,0.4,0.54),line("Authority",0.7,0.5,0.025),line("UTOPIA PASSPORT OFFICE",0.7,0.54)] }
        for (date,wanted) in [("16 APR 2007","04/16/2007"),("16 APR / AVR 2007","04/16/2007"),("16.04.2007","04/16/2007"),("04/16/2007","04/16/2007"),("04/05/2007",nil),("31 FEB 2007",nil),("05/05/2007","05/05/2007")] as [(String,String?)] {
            let got = values(read(.passport,printed(date))); try expect(got[.issued] == wanted && got[.authority] == "UTOPIA PASSPORT OFFICE","\(date): \(got[.issued] ?? "nothing"), \(got[.authority] ?? "nothing")")
        }
        // The number is compared with its print, not with the line for machines.
        let got = read(.passport,printed("16 APR 2007")+[line("L898902C3",0.7,0.2),line("12 AUG 1974",0.4,0.4)])
        let part = read(.license,[line("FLORIDA",0.05,0.1,0.08),line("MORGAN",0.4,0.3)],[license()]).found[.field(.name)]
        try expect(part?.origin == .machine,"a last name alone stands for the whole name")
        try expect(got.found[.field(.number)]?.origin == .print && got.found[.field(.number)]!.box.minY < 0.3 && got.found[.field(.born)]!.box.midY < 0.45 && got.found[.field(.expires)]?.origin == .machine,"compared with the wrong place")
    }
    await test("T-65 a license is read from its barcode") {
        try same(read(.license,[],[license()]),morgan,"the whole barcode")
        let ways: [(String,String,[Field:String])] = [
            ("no middle name",license { $0[5] = "DADNONE" },morgan.merging([.name:"ALEX MORGAN"]) { $1 }),("a Canadian date",license { $0[10] = "DBB19790521" },morgan),("a date that is none",license { $0[11] = "DBA13452030" },morgan.filter { $0.key != .expires }),
            ("a damaged line",license { $0[11] = "DBA0521" },morgan.filter { $0.key != .expires }),("no number",license { $0[0] = "DAQ" },[:]),("another barcode","012345678905",[:]),("a boarding pass","M1MORGAN/ALEX E123",[:])]
        for (what,code,wanted) in ways { try same(read(.license,[],[code]),wanted,what) }
        try same(read(.license,[],[license(),license { $0[0] = "DAQX1234567" }]),[:],"two licenses")
        // The front alone gives its dates, because the state says in which order they are.
        let front = [line("FLORIDA",0.05,0.1,0.08),line("DRIVER LICENSE",0.4,0.1),line("CLASS E",0.75,0.2),line("M620-014-47-921-0",0.4,0.2),line("DOB 05/04/1979",0.4,0.6),line("EXP 05/04/2030",0.4,0.7),line("ISS 10/15/2022",0.7,0.7)]
        try same(read(.license,front),[.state:"Florida",.licenseClass:"E",.born:"05/04/1979",.expires:"05/04/2030",.issued:"10/15/2022"],"the front")
        try same(read(.license,front.filter { $0.text != "FLORIDA" }),[:],"a license of nobody knows where")
    }
    await test("T-65 insurance and membership cards give only what stands behind its name") {
        let card = [line("Blue Ridge Health",0.05,0.1,0.08),line("Member Name: ALEX MORGAN",0.05,0.3),line("Member ID: BRH 5520 118",0.05,0.38),line("Group No. 70314",0.05,0.46),line("Plan: Family PPO",0.05,0.54),line("RxBIN 610014",0.05,0.66),line("RxPCN DEMOPCN",0.4,0.66),line("RxGRP 7788",0.7,0.66),line("Copay: Office $25",0.05,0.8),line("Customer service 1-800-555-0163",0.05,0.9)]
        let wanted: [Field:String] = [.insurer:"Blue Ridge Health",.name:"ALEX MORGAN",.number:"BRH 5520 118",.group:"70314",.plan:"Family PPO",.rxBIN:"610014",.rxPCN:"DEMOPCN",.phone:"800 555 0163"]
        try same(read(.insurance,card),wanted,"one line each")
        try same(read(.insurance,[line("MEMBER ID",0.05,0.3,0.03),line("BRH5520118",0.05,0.35),line("GROUP",0.5,0.3,0.03),line("70314",0.5,0.35)]),[.number:"BRH5520118",.group:"70314"],"the name above its value")
        try same(read(.insurance,[line("Member ID: 5520118  Group: 70314",0.05,0.3)]),[.number:"5520118",.group:"70314"],"two in one line")
        try same(read(.insurance,[line("BRH 5520 118",0.05,0.3),line("70314",0.05,0.4),line("Member since 2014",0.05,0.5),line("Member ID on the back",0.05,0.6)]),[:],"numbers without names")
        try same(read(.insurance,[line("Member ID: 5520118",0.05,0.3),line("Member ID: 5520119",0.05,0.5)]),[:],"two members")
        let club = [line("Seaside Library",0.05,0.1,0.08),line("Member No. 2213 0099 4417",0.05,0.5),line("Member since 2014",0.05,0.6),line("Expires 08/31/2028",0.05,0.7)]
        try same(read(.membership,club),[.number:"2213 0099 4417",.expires:"08/31/2028"],"a library card")
    }
    await test("T-65 drawn documents are read by the device, and land in their forms") {
        try await readerReady()
        let wanted: [Kind:[Field:String]] = [.passport:anna.merging([.issued:"04/16/2007",.authority:"UTOPIA PASSPORT OFFICE"]) { $1 },.license:morgan,
            .insurance:[.insurer:"Blue Ridge Health",.name:"ALEX MORGAN",.number:"BRH 5520 118",.group:"70314",.plan:"Family PPO",.rxBIN:"610014",.rxPCN:"DEMOPCN",.phone:"800 555 0163"],.membership:[.name:"ALEX MORGAN",.number:"2213 0099 4417",.expires:"08/31/2028",.phone:"800 555 0155"]]
        var wrong: [String] = []
        for (kind,all) in wanted.sorted(by:{ $0.key.rawValue < $1.key.rawValue }) { for backwards in kind == .license ? [false,true] : [false] {
            let vault = DemoVault(.empty), (model,_,clock) = await opened(Services(vault:vault,pictures:ImagePictureCleaner()),text:vision); clock.now = today
            model.add(kind); guard let form = model.form else { throw Failed(message:"no form") }
            let pages = try DemoPictures.pages(kind); await model.take(backwards ? pages.reversed() : pages,into:form)
            for _ in 0..<40_000 where form.isLooking { try await Task.sleep(for:.milliseconds(3)) }
            let got = Dictionary(uniqueKeysWithValues:form.unchecked.compactMap { spot -> (Field,String)? in if case .field(let f) = spot { return (f,form.value(spot)) } else { return nil } })
            if got != all { wrong.append("\(kind): \(got.filter { all[$0.key] != $0.value }) instead of \(all.filter { got[$0.key] != $0.value })") }
            // Nothing is saved unseen, and each value has a place to compare it.
            await model.save(form); if !vault.items.isEmpty || form.checking != .save { wrong.append("\(kind): saved unseen") }
            let strips = await model.strips(Array(form.unchecked),in:form); if strips.count != form.unchecked.count { wrong.append("\(kind): no strip for \(form.unchecked.subtracting(strips.keys))") }
            // A name is compared as a whole, and nothing of a license only with its barcode while the front says it, too.
            if kind == .license { for spot in form.unchecked where form.place(spot)?.origin != .print { wrong.append("license: \(spot) cannot be compared") } }
            if kind == .license || kind == .passport, let name = form.place(.field(.name)), let number = form.place(.field(.number)), name.box.height < number.box.height*1.6 { wrong.append("\(kind): only a part of the name is in view") }
            await model.confirm(form.unchecked,in:form); if vault.items.first?.fields != all || vault.items.first?.kind != kind { wrong.append("\(kind): saved \(vault.items.first?.fields ?? [:])") }
        } }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
        // A barcode with other contents, drawn here: without its last day, and upside down.
        guard let code = barcode(license { $0[11] = "DBA0521" }) else { throw Failed(message:"no barcode") }
        let back = try DemoPictures.page(1586,1000,[],bars:CGRect(x:120,y:120,width:1254,height:420),code:code)
        for turns in [0,2] { let jpeg = try PictureEdit.jpeg(PictureEdit.upright(back,longest:1586,turns:turns),quality:0.85); try same(.combined([try await vision.read(jpeg,.license,today:today)]),morgan.filter { $0.key != .expires },"turned \(turns) times") }
    }

    // Forms and items
    await test("T-45 each kind has its own fields, keeps them, and can be changed") {
        // T-45 to T-49: exactly what was agreed for each.
        let agreed: [Kind:Set<Field>] = [.license:[.name,.number,.state,.licenseClass,.issued,.expires,.born,.address,.notes],.passport:[.name,.number,.country,.born,.issued,.expires,.authority,.notes],
            .insurance:[.insurer,.name,.number,.group,.plan,.rxBIN,.rxPCN,.phone,.notes],.membership:[.organization,.name,.number,.expires,.phone,.notes],.note:[.text],
            .card:[.name,.number,.expires,.code,.code2,.pin,.phone,.billing,.notes],.bank:[.name,.accountType,.number,.routing,.wireRouting,.swift,.iban,.address,.phone,.notes],
            .vehicle:[.name,.plate,.state,.vin,.year,.expires,.notes],.socialSecurity:[.ssn,.name,.notes],.otherID:[.number,.name,.born,.address,.authority,.issued,.expires,.pin,.notes]]
        for kind in Kind.allCases {
            try expect(Set(kind.fields) == agreed[kind]! && kind.fields.count == agreed[kind]!.count,"\(kind): \(kind.fields)")
            let device = try DemoDevice(), (model,_,_) = await opened(Services(vault:device.service,pictures:ImagePictureCleaner()))
            await model.takeStep(); model.add(nil); guard let form = model.form, form.picksKind else { throw Failed(message:"it does not ask") }
            form.pick(kind); try expect(!form.picksKind && form.item.kind == kind && !form.hasWork && form.unchecked.isEmpty,"\(kind): picking counts as work")
            if kind.hasTitle { form.item.title = "Demo \(kind.title)" }
            for field in kind.fields { form[field] = field == .number ? "AB-12 34" : "Demo \(field.rawValue)" }
            await model.save(form); guard let item = model.items.first else { throw Failed(message:"\(kind) was not saved: \(form.problem ?? "")") }
            try expect(item.kind == kind && Set(item.fields.keys) == agreed[kind]! && item.title == (kind.hasTitle ? "Demo \(kind.title)" : ""),"\(kind): \(item)")
            // Dashes and spaces belong to the number of a document. On a card they only divide it.
            if kind.fields.contains(.number) { try expect(item[.number] == (kind == .card ? "AB1234" : "AB-12 34") && item.ending == nil,"\(kind): \(item[.number])") }
            model.lock(); await model.unlock(); try expect(model.items == [item],"\(kind): not the same after a lock")
            model.edit(item.id); guard let edit = model.form else { throw Failed(message:"\(kind) cannot be changed") }
            let last = kind.fields.last!; edit[last] = ""; edit[kind.fields[0]] = "Other 99"; await model.save(edit)
            try expect(model.items[0][kind.fields[0]] == (kind.fields.count == 1 ? "Other 99" : kind == .card ? "Other99" : "Other 99") && (kind.fields.count == 1 || model.items[0].fields[last] == nil),"\(kind): not changed")
            try expect(model.items[0].lines.allSatisfy { !$0.value.isEmpty },"an empty field shows")
        }
    }
    await test("T-50 the number of a document is covered in its form") {
        for kind in [Kind.passport,.license,.insurance,.membership] { let form = CardForm(Item(kind:kind,fields:[.number:"M620-0144-7921"])); try expect(form.hides(.number) && form.item.ending == nil,"\(kind)"); form.open = .number; try expect(!form.hides(.number) && form.title(.number) == form.item.title(.number),"\(kind), open") }
        let long = Item(kind:.membership,fields:[.number:"221300994417"]); try expect(long.ending == nil,"the end of a long member number is shown")
    }
    await test("T-53 the search finds titles, names, issuers and notes, and a card by its last four digits") {
        let all = Demo.mixed+[Item(kind:.insurance,fields:[.insurer:"Cedar Mutual",.number:"998877"]),Item(kind:.membership,fields:[.organization:"Seaside Library"])]
        func found(_ q: String) -> [String] { all.filter { $0.matches(q) }.map(\.shownTitle).sorted() }
        try expect(found("").count == all.count && found("  harbor ") == ["Harbor Bank"] && found("passport") == ["Alex\u{2019}s Passport"],"titles: \(found("harbor"))")
        try expect(found("cedar mut") == ["Cedar Mutual"] && found("seaside") == ["Seaside Library"] && found("blue folder") == ["Harbor Bank"] && found("second dock") == ["Boat Slip and Gate"] && found("florida").count == 1 && found("ALEX MORGAN").count >= 5,"names and notes")
        try expect(found("4821") == ["Harbor Bank"] && found("821").isEmpty && found("04417290").isEmpty && found("998877").isEmpty && found("0000").allSatisfy { $0 == "Boat Slip and Gate" },"a covered number can be searched: \(found("0000"))")
    }
    // The search with pills: any pill fits, every word of one pill fits, more pills fit first.
    let harbor = Item(kind:.card,title:"Harbor Bank",fields:[.number:"4539000012344821"]), north = Item(kind:.card,title:"Northwind Card",fields:[.number:"4716000098763306"])
    let union = Item(kind:.card,title:"Harbor Credit Union",fields:[.number:"5291000044437778"]), boat = Item(kind:.note,title:"Boat gate",fields:[.text:"Second dock on the left"])
    let shelf = [harbor,north,union,boat]
    func search(_ text: String,_ pills: String...) -> [String] { var s = Search(); for pill in pills { s.text = pill+","}; s.text = text; return s.find(shelf).map(\.shownTitle) }
    await test("T-53 a list fits ANY of the pills, and the text still being typed counts as one more") {
        try expect(search("","northwind","boat") == ["Northwind Card","Boat gate"],"two pills: \(search("","northwind","boat"))")
        try expect(search("second","northwind") == ["Northwind Card","Boat gate"],"pill and text: \(search("second","northwind"))")
        try expect(search("   ","northwind") == ["Northwind Card"],"blanks are no group")
    }
    await test("T-53 inside one pill every word has to fit, in any order") {
        try expect(search("","harbor union") == ["Harbor Credit Union"],"\(search("","harbor union"))")
        try expect(search("","union harbor") == ["Harbor Credit Union"] && search("","harbor 4821") == ["Harbor Bank"],"order, or a word and the end of a number")
        try expect(search("","harbor gate").isEmpty,"all words of the pill are needed")
    }
    await test("T-53 what fits more pills comes first, the rest stays in order") {
        try expect(search("","harbor","union") == ["Harbor Credit Union","Harbor Bank"],"\(search("","harbor","union"))")
        try expect(search("","northwind","harbor","union") == ["Harbor Credit Union","Harbor Bank","Northwind Card"],"\(search("","northwind","harbor","union"))")
        try expect(search("","boat","dock","harbor") == ["Boat gate","Harbor Bank","Harbor Credit Union"],"\(search("","boat","dock","harbor"))")
    }
    await test("T-54 the last four digits find a card in a pill, and a covered number does not") {
        try expect(search("","4821","3306") == ["Harbor Bank","Northwind Card"],"\(search("","4821","3306"))")
        try expect(search("","821").isEmpty && search("","4539000012344821").isEmpty && search("","4716","harbor") == ["Harbor Bank","Harbor Credit Union"],"covered: \(search("","821")) \(search("","4716","harbor"))")
    }
    await test("T-53 with no pill and one group the list is what the search always gave") {
        let all = Demo.mixed+shelf
        for query in ["","harbor","  harbor ","cedar mut","ALEX MORGAN","blue folder","second dock","0000","821","florida","nothing at all","4821"] {
            var s = Search(); s.text = query
            try expect(s.find(all) == all.filter { $0.matches(query) },"\"\(query)\" gives another list")
        }
    }
    await test("T-53 a comma or Return makes a pill, a pill is not made twice, and one touch empties all") {
        var s = Search(); s.text = "harbor"
        try expect(s.pills.isEmpty && s.text == "harbor","a pill before the comma")
        s.text = "harbor,"; try expect(s.pills == ["harbor"] && s.text.isEmpty,"comma: \(s.pills) \(s.text)")
        s.text = "Boat  gate, Harbor ,north"; try expect(s.pills == ["harbor","Boat gate"] && s.text == "north","pasted: \(s.pills) \(s.text)")
        s.text = ",, ,"; try expect(s.pills == ["harbor","Boat gate"] && s.text.isEmpty,"empty groups are dropped")
        s.text = "BOAT GATE"; try expect(s.endText() && s.pills.count == 2 && s.text.isEmpty,"Return: the same words again")
        s.text = " "; try expect(!s.endText() && s.text == " ","Return on blanks does nothing")
        s.text = "dock"; try expect(s.endText() && s.pills == ["harbor","Boat gate","dock"],"Return makes a pill")
        s.removePill(at:1); try expect(s.pills == ["harbor","dock"],"one pill off")
        s.removePill(at:9); s.removeLastPill(); try expect(s.pills == ["harbor"],"the last pill off")
        s.text = "x"; try expect(!s.isEmpty,"not empty"); s.clear(); try expect(s.isEmpty && s.groups.isEmpty && s.text.isEmpty && s.pills.isEmpty,"one touch leaves something")
    }
    await test("T-59 a card or document that has expired says so") {
        func item(_ date: String) -> Item { Item(kind:.passport,fields:[.expires:date]) }
        for (date,expired) in [("12/26",false),("11/26",true),("12/18/2026",false),("12/17/2026",true),("04/09/2031",false),("04/15/2012",true),("",false),("soon",false)] { try expect(item(date).hasExpired(today) == expired,"\(date)") }
        for (typed,shown) in [("0","0"),("0409","04/09"),("04092031","04/09/2031"),("04/09/2031","04/09/2031"),("04/0","04/0"),("040920319","04/09/2031")] { try expect(CardWords.date(typed) == shown,"\(typed) became \(CardWords.date(typed))") }
    }
    await test("T-57 an unusual number is pointed out and can still be saved") {
        let (model,_,_) = await opened(.demo(.empty)); model.add(); guard let form = model.form else { throw Failed(message:"no form") }
        form[.number] = "4539 0000 1234 4821"; form.typing = .field(.number); try expect(form.numberDoubt == nil,"said while it is typed")
        form.typing = nil; try expect(form.numberDoubt != nil,"not said")
        form[.number] = "4000 0566 5566 5556"; try expect(form.numberDoubt == nil,"a good one is doubted")
        form[.number] = "60113400"; try expect(form.numberDoubt == nil,"a short one, as of a store, is doubted")
        form[.number] = "4539 0000 1234 4821"; await model.save(form); try expect(model.items.count == 1,"refused")
        try expect(CardForm(Item(kind:.license,fields:[.number:"4539000012344821"])).numberDoubt == nil,"a license number is doubted")
    }
    await test("T-68 a number whose check digit does not fit is pointed out, and not filled in") {
        func card(_ text: String) -> CardReading { CardText.read(TextPage(lines:[line(text,0.1,0.5)]),today:today) }
        try expect(card("4000 0566 5566 5557").misfit && card("3782 822463 10006").misfit && card("4000056655665557").misfit && card("4000 0566 5566 5557").found.isEmpty,"not pointed out")
        try expect(!card("4000 0566 5566 5556").misfit && !card("1-800-555-0142").misfit && !card("0093817 5520118").misfit && !card("2026 2027 2028").misfit,"pointed out without a reason")
        // The other side has the right one: nothing to say.
        try expect(!CardReading.combined([card("4000 0566 5566 5557"),card("4000 0566 5566 5556")]).misfit,"still said")
    }
    await test("T-74 a vault that version 1.0.19 wrote still opens, with its pictures") {
        let device = try DemoDevice(key:SymmetricKey(data:Data(repeating:0x31,count:32)))
        try device.folder.prepare()
        try Data(base64Encoded:EarlierApp.file)!.write(to:device.folder.vault)
        for (name,data) in EarlierApp.photos { try Data(base64Encoded:data)!.write(to:device.folder.photos.appendingPathComponent(name)) }
        let (model,_,_) = await opened(Services(vault:device.service,pictures:ImagePictureCleaner())); await model.takeStep()
        try expect(model.isOpen && model.items.count == 4,"\(model.items.count) items")
        guard let card = model.items.first(where:{ $0.kind == .card }), let passport = model.items.first(where:{ $0.kind == .passport }) else { throw Failed(message:"something is missing") }
        try expect(card[.number] == "4539000012344821" && card[.notes] == "Blue folder." && card.photos.map(\.side) == [.front,.back] && passport[.born] == "05/21/1979" && model.items.contains { $0.kind == .license && $0[.number] == "M620-0144-7921" && $0.shownTitle == "Driver's License" } && model.items.contains { $0[.text] == "Code 0000." },"\(model.items)")
        for photo in card.photos+passport.photos { try expect(try await model.photo(photo.id).starts(with:Data("demo photo".utf8)),"a picture does not open") }
        // Changed by this version, and the pictures keep their files.
        let before = try device.photoFiles(); model.edit(passport.id); model.form?[.authority] = "Department of State"; await model.save(model.form!)
        try expect(model.item(passport.id)?[.authority] == "Department of State" && (try device.photoFiles()) == before,"it cannot be changed")
    }
} }
