import CoreGraphics
import Foundation

// Turns what is recognized on a document into its fields. A passport and a license say the same a second
// time in a form made for machines, with check digits or error correction, and that is what counts. From
// the ordinary print only what stands behind its own name is taken. In doubt a field stays empty.

// A barcode and its place, from 0 to 1 from the top left corner.
struct Barcode: Equatable, Sendable { let text: String, box: CGRect }

enum DocumentText {
    static func read(_ page: TextPage,_ kind: Kind,barcodes: [Barcode] = [],today: Date = Date()) -> CardReading {
        let labels = Labels(page)
        var all = CardReading()
        switch kind {
        case .card: return CardText.read(page,today:today)
        case .note, .socialSecurity: return all
        case .otherID: otherID(labels,barcodes,&all)
        case .bank: bank(page,labels,today,&all)
        case .vehicle: vehicle(labels,&all)
        case .passport: passport(labels,today,&all)
        case .license: license(labels,barcodes,&all)
        case .insurance: insurance(page,labels,today,&all)
        case .membership: membership(page,labels,today,&all)
        }
        // To find the ordinary print of what the machine part says, so that it can be compared.
        all.printed = labels.lines.map { .init(text:$0.text.uppercased(),dates:Dates.all($0.text),box:$0.box) }
        return all
    }

    // MARK: passport, the two lines at the bottom (ICAO 9303, 44 characters each)
    private static func passport(_ labels: Labels,_ today: Date,_ all: inout CardReading) {
        let rows = labels.lines.map { line in (line,MachineLine.cleaned(line.text)) }
        // The second line stands by itself: number, country, birth and end, each with a check digit.
        let seconds = rows.compactMap { row in MachineLine(row.1,today).map { ($0,row.0.box) } }
        if seconds.count == 1, let (line,box) = seconds.first {
            func add(_ field: Field,_ value: String?) { if let value = value { all.found[.field(field)] = .init(value:value,box:box,weight:5,origin:.machine) } }
            add(.number,line.number); add(.born,line.born); add(.expires,line.expires); add(.country,country(line.nation))
            all.misfit = line.number == nil
            // The name has no check digit, so its line counts only together with a good second one.
            let firsts = rows.compactMap { row in MachineLine.name(row.1).map { ($0,row.0.box) } }
            if line.number != nil || line.born != nil, firsts.count == 1, let (name,place) = firsts.first { all.found[.field(.name)] = .init(value:name,box:place,weight:5,origin:.machine) }
        }
        // These two are only printed. A date that can be read in two ways stays out.
        if let issued = labels.date("DATE OF ISSUE|ISSUED? ON|ISSUE DATE") { all.found[.field(.issued)] = .init(value:issued.0,box:issued.1) }
        if let by = labels.value("AUTHORITY|ISSUING AUTHORITY","[A-Z][A-Za-z .'-]{5,40}"), !MachineLine.cleaned(by.0).contains("<") { all.found[.field(.authority)] = .init(value:by.0,box:by.1) }
    }
    static func country(_ code: String?) -> String? {
        guard let code = code, code.count >= 1 else { return nil }
        let region = code == "D" ? "DEU" : code
        return region.count == 3 && Locale.Region(region).isISORegion ? Locale(identifier:"en_US").localizedString(forRegionCode:region) : nil
    }

    // MARK: license, the barcode on its back (AAMVA)
    private static func license(_ labels: Labels,_ barcodes: [Barcode],_ all: inout CardReading) {
        let read = barcodes.compactMap { code in Aamva(code.text).map { ($0,code.box) } }
        if read.count == 1, let (card,box) = read.first {
            for (field,value) in card.fields { all.found[.field(field)] = .init(value:value,box:box,weight:5,origin:.machine) }
            return
        }
        // The front alone. Dates on an American license are month, day, year, and only its state says that it is one.
        let name = labels.lines.compactMap { line -> (String,CGRect)? in
            let words = " "+line.text.uppercased().filter { $0.isLetter || $0 == " " }+" "
            let hits = states.values.filter { words.contains(" \($0.uppercased()) ") }
            return hits.max { $0.count < $1.count }.map { ($0,line.box) }
        }
        guard Set(name.map(\.0)).count == 1, let state = name.first, labels.lines.contains(where:{ $0.text.uppercased().contains("LICEN") }) else { return }
        all.found[.field(.state)] = .init(value:state.0,box:state.1)
        for (field,label) in [(Field.expires,"EXP|EXPIRES|EXPIRATION"),(.born,"DOB|BIRTH|DATE OF BIRTH"),(.issued,"ISS|ISSUED|ISSUE DATE")] {
            if let date = labels.date(label,monthFirst:true) { all.found[.field(field)] = .init(value:date.0,box:date.1) }
        }
        if let kind = labels.value("CLASS","[A-Z]{1,2}(?![A-Za-z])") { all.found[.field(.licenseClass)] = .init(value:kind.0,box:kind.1) }
    }
    static let states = ["AL":"Alabama","AK":"Alaska","AZ":"Arizona","AR":"Arkansas","CA":"California","CO":"Colorado","CT":"Connecticut","DE":"Delaware","DC":"District of Columbia","FL":"Florida","GA":"Georgia","HI":"Hawaii","ID":"Idaho","IL":"Illinois","IN":"Indiana","IA":"Iowa","KS":"Kansas","KY":"Kentucky","LA":"Louisiana","ME":"Maine","MD":"Maryland","MA":"Massachusetts","MI":"Michigan","MN":"Minnesota","MS":"Mississippi","MO":"Missouri","MT":"Montana","NE":"Nebraska","NV":"Nevada","NH":"New Hampshire","NJ":"New Jersey","NM":"New Mexico","NY":"New York","NC":"North Carolina","ND":"North Dakota","OH":"Ohio","OK":"Oklahoma","OR":"Oregon","PA":"Pennsylvania","PR":"Puerto Rico","RI":"Rhode Island","SC":"South Carolina","SD":"South Dakota","TN":"Tennessee","TX":"Texas","UT":"Utah","VT":"Vermont","VA":"Virginia","WA":"Washington","WV":"West Virginia","WI":"Wisconsin","WY":"Wyoming"]

    // MARK: insurance and membership: only what stands behind its name
    private static let person = "[A-Z][A-Za-z'\u{2019}.-]*(?: [A-Z][A-Za-z'\u{2019}.-]*){1,3}"
    private static func insurance(_ page: TextPage,_ labels: Labels,_ today: Date,_ all: inout CardReading) {
        func add(_ field: Field,_ hit: (String,CGRect)?) { if let hit = hit { all.found[.field(field)] = .init(value:hit.0,box:hit.1) } }
        add(.number,labels.value("(?:MEMBER|SUBSCRIBER|IDENTIFICATION|POLICY) ?(?:ID|NO|NUMBER|#)|ID ?(?:NO|NUMBER|#)","[A-Z0-9](?:[A-Z0-9]|[ -](?=[A-Z0-9])){3,19}",digits:4))
        add(.group,labels.value("(?:GROUP|GRP) ?(?:NO|NUMBER|#|ID)?","[A-Z0-9][A-Z0-9-]{2,14}",digits:2))
        add(.rxBIN,labels.value("(?:RX ?)?BIN ?(?:NO|NUMBER|#)?","\\d{6}(?!\\d)"))
        add(.rxPCN,labels.value("(?:RX ?)?PCN ?(?:NO|NUMBER|#)?","[A-Z0-9]{2,12}(?![A-Za-z0-9])"))
        add(.plan,labels.value("PLAN ?(?:NAME|TYPE)?","[A-Za-z0-9][A-Za-z0-9+-]*(?: [A-Za-z0-9+-]+){0,3}"))
        add(.name,labels.value("(?:MEMBER|SUBSCRIBER|INSURED) ?(?:NAME)?|NAME",person))
        all.found[.field(.phone)] = CardText.read(page,today:today).found[.field(.phone)]
        // An insurer is taken when it is one of the well-known ones, or when the words say that they are one.
        let insurers = labels.lines.filter { line in
            let words = line.text.uppercased()
            guard line.text.split(separator:" ").count <= 5, !line.text.contains(":"), !line.text.contains(where:\.isNumber) else { return false }
            return ["AETNA","CIGNA","HUMANA","UNITEDHEALTHCARE","KAISER PERMANENTE","ANTHEM","BLUE CROSS","BLUE SHIELD","OSCAR HEALTH","MOLINA"].contains { words.contains($0) }
                || words.range(of:"(HEALTH PLAN|INSURANCE COMPANY|INSURANCE CO|MUTUAL INSURANCE| HEALTH)$",options:.regularExpression) != nil
        }
        if Set(insurers.map { CardText.plain($0.text) }).count == 1, let one = insurers.first { all.found[.field(.insurer)] = .init(value:one.text,box:one.box) }
    }
    private static func membership(_ page: TextPage,_ labels: Labels,_ today: Date,_ all: inout CardReading) {
        func add(_ field: Field,_ hit: (String,CGRect)?) { if let hit = hit { all.found[.field(field)] = .init(value:hit.0,box:hit.1) } }
        add(.number,labels.value("(?:MEMBER(?:SHIP)?|CARD|ACCOUNT) ?(?:ID|NO|NUMBER|#)|ID ?(?:NO|NUMBER|#)","[A-Z0-9](?:[A-Z0-9]|[ -](?=[A-Z0-9])){3,23}",digits:4))
        add(.name,labels.value("MEMBER ?(?:NAME)?|NAME",person))
        let card = CardText.read(page,today:today)
        all.found[.field(.phone)] = card.found[.field(.phone)]
        all.found[.field(.expires)] = labels.date("EXP|EXPIRES|EXPIRATION|VALID (?:THRU|THROUGH|UNTIL)").map { .init(value:$0.0,box:$0.1) } ?? card.found[.field(.expires)].flatMap { $0.weight > 1 ? $0 : nil }
    }

    // MARK: other identification: the barcode of a state ID as on a license, or what stands behind its own name
    private static func otherID(_ labels: Labels,_ barcodes: [Barcode],_ all: inout CardReading) {
        let keep = Set(Kind.otherID.fields)
        let read = barcodes.compactMap { code in Aamva(code.text).map { ($0,code.box) } }
        if read.count == 1, let (card,box) = read.first {
            for (field,value) in card.fields where keep.contains(field) { all.found[.field(field)] = .init(value:value,box:box,weight:5,origin:.machine) }
            return
        }
        func add(_ field: Field,_ hit: (String,CGRect)?) { if let hit = hit { all.found[.field(field)] = .init(value:hit.0,box:hit.1) } }
        // A date that could be read two ways is month first only where the name of a state says that the card is American.
        let american = labels.lines.contains { line in
            let words = " "+line.text.uppercased().filter { $0.isLetter || $0 == " " }+" "
            return states.values.contains { words.contains(" \($0.uppercased()) ") }
        }
        for (field,label) in [(Field.expires,"EXP|EXPIRES|EXPIRATION|VALID (?:THRU|THROUGH|UNTIL)"),(.born,"DOB|BORN|BIRTH|DATE OF BIRTH"),(.issued,"ISS|ISSUED|ISSUE DATE")] {
            if let date = labels.date(label,monthFirst:american) { all.found[.field(field)] = .init(value:date.0,box:date.1) }
        }
        add(.number,labels.value("(?:ID|CARD|DOCUMENT|DL) ?(?:NO|NUMBER|#)|NO|NUMBER","[A-Z0-9](?:[A-Z0-9]|[ -](?=[A-Z0-9])){4,23}",digits:4))
        add(.name,labels.value("NAME",person))
    }

    // MARK: bank account: the line at the bottom of a check, or a letter of the bank
    private static func bank(_ page: TextPage,_ labels: Labels,_ today: Date,_ all: inout CardReading) {
        func add(_ field: Field,_ hit: (String,CGRect)?) { if let hit = hit { all.found[.field(field)] = .init(value:hit.0,box:hit.1) } }
        // The routing number stands between two marks that are read as anything, followed by the account number. It has a
        // check digit, so a line of a check counts without a name.
        var lines: [(routing: String,account: String,box: CGRect)] = []
        for line in labels.lines {
            let groups = line.text.components(separatedBy:CharacterSet(charactersIn:"0123456789").inverted).filter { !$0.isEmpty }
            if let at = groups.firstIndex(where:{ $0.count == 9 && BankNumbers.routingFits($0) }), at+1 < groups.count, (4...17).contains(groups[at+1].count) {
                lines.append((groups[at],groups[at+1],line.box))
            }
        }
        if lines.count == 1, let line = lines.first {
            all.found[.field(.routing)] = .init(value:line.routing,box:line.box,weight:3)
            all.found[.field(.number)] = .init(value:line.account,box:line.box,weight:3)
        } else {
            add(.routing,labels.value("ROUTING ?(?:NO|NUMBER|#)?|ABA ?(?:NO|NUMBER|#)?|RTN","\\d{9}(?!\\d)"))
            add(.number,labels.value("ACCOUNT ?(?:NO|NUMBER|#)?|ACCT ?(?:NO|NUMBER|#)?","\\d(?:\\d|[ -](?=\\d)){3,20}",digits:4).map { (CardWords.compact($0.0),$0.1) })
        }
        // An IBAN has its own check digits, so it is taken wherever it stands.
        var ibans: [String:CGRect] = [:]
        for line in labels.lines {
            for hit in Dates.matched("(?<![A-Z0-9])([A-Z]{2}\\d{2}(?: ?[A-Z0-9]){11,30})(?![A-Z0-9])",line.text.uppercased()) where BankNumbers.ibanFits(hit[1]) { ibans[BankNumbers.grouped(hit[1])] = line.box }
        }
        if ibans.count == 1, let (iban,box) = ibans.first { all.found[.field(.iban)] = .init(value:iban,box:box,weight:3) }
        add(.swift,labels.value("SWIFT(?: ?/ ?BIC)?|BIC","[A-Z]{6}[A-Z0-9]{2}(?:[A-Z0-9]{3})?(?![A-Za-z0-9])"))
        add(.name,labels.value("ACCOUNT HOLDER|ACCOUNT NAME|HOLDER",person))
        add(.accountType,labels.value("(?:ACCOUNT )?TYPE","(?i:business checking|checking|savings|money market)").map { ($0.0.capitalized,$0.1) })
        all.found[.field(.phone)] = CardText.read(page,today:today).found[.field(.phone)]
    }

    // MARK: vehicle registration
    private static func vehicle(_ labels: Labels,_ all: inout CardReading) {
        func add(_ field: Field,_ hit: (String,CGRect)?) { if let hit = hit { all.found[.field(field)] = .init(value:hit.0,box:hit.1) } }
        // A VIN has 17 letters and digits, never I, O or Q. Its ninth is a check digit, so one that fits counts without its name.
        var vins: [String:CGRect] = [:]
        for line in labels.lines {
            let text = line.text.uppercased()
            for hit in Dates.matched("(?<![A-Z0-9])([A-HJ-NPR-Z0-9]{17})(?![A-Z0-9])",text) where BankNumbers.vinFits(hit[1]) || text.range(of:"\\bVIN\\b",options:.regularExpression) != nil { vins[hit[1]] = line.box }
        }
        if vins.count == 1, let (vin,box) = vins.first { all.found[.field(.vin)] = .init(value:vin,box:box,weight:3) }
        add(.plate,labels.value("(?:LICENSE )?PLATE(?: ?(?:NO|NUMBER|#))?|TAG(?: ?(?:NO|NUMBER|#))?","[A-Z0-9](?:[A-Z0-9]|[ -](?=[A-Z0-9])){1,7}(?![A-Za-z0-9])"))
        add(.name,labels.value("REGISTERED OWNER|OWNER|NAME",person))
        // The year stands behind its name, or at the start of a line with the make: "2019 HONDA CR-V".
        let years = labels.lines.compactMap { line -> (String,CGRect)? in Dates.matched("^((?:19|20)\\d{2}) +[A-Z]{2,}",line.text.uppercased()).first.map { ($0[1],line.box) } }
        add(.year,labels.value("(?:MODEL )?YEAR|YR","(?:19|20)\\d{2}(?!\\d)") ?? (Set(years.map(\.0)).count == 1 ? years.first : nil))
        let named = labels.lines.compactMap { line -> (String,CGRect)? in
            let words = " "+line.text.uppercased().filter { $0.isLetter || $0 == " " }+" "
            guard words.contains("REGISTRATION") else { return nil }
            return states.values.filter { words.contains(" \($0.uppercased()) ") }.max { $0.count < $1.count }.map { ($0,line.box) }
        }
        if Set(named.map(\.0)).count == 1 { add(.state,named.first) }
        if let date = labels.date("EXP|EXPIRES|EXPIRATION|VALID (?:THRU|THROUGH|UNTIL)",monthFirst:!named.isEmpty) { all.found[.field(.expires)] = .init(value:date.0,box:date.1) }
    }
}

// The check digits of the numbers of a bank account and of a vehicle.
enum BankNumbers {
    // An American routing number: 3, 7 and 1 times its digits add up to a multiple of ten.
    static func routingFits(_ digits: String) -> Bool {
        let d = digits.compactMap(\.wholeNumberValue)
        guard d.count == 9, digits.count == 9 else { return false }
        return (3*(d[0]+d[3]+d[6])+7*(d[1]+d[4]+d[7])+d[2]+d[5]+d[8]) % 10 == 0
    }
    // ISO 13616: the first four characters to the end, letters as numbers from 10, and the whole leaves 1 when divided by 97.
    static func ibanFits(_ text: String) -> Bool {
        let bare = text.uppercased().filter { !$0.isWhitespace }
        guard (15...34).contains(bare.count), bare.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isLetter) }) else { return false }
        var rest = 0
        for c in bare.dropFirst(4)+bare.prefix(4) {
            let value = c.wholeNumberValue ?? Int(c.asciiValue ?? 0)-55
            for digit in String(value) { rest = (rest*10+(digit.wholeNumberValue ?? 0)) % 97 }
        }
        return rest == 1
    }
    // As it is printed: in fours.
    static func grouped(_ iban: String) -> String {
        let bare = Array(iban.uppercased().filter { !$0.isWhitespace })
        return stride(from:0,to:bare.count,by:4).map { String(bare[$0..<min($0+4,bare.count)]) }.joined(separator:" ")
    }
    // ISO 3779 as used in North America: the ninth character is the check digit, or X for ten.
    static func vinFits(_ vin: String) -> Bool {
        let chars = Array(vin.uppercased())
        guard chars.count == 17 else { return false }
        let values: [Character:Int] = ["A":1,"B":2,"C":3,"D":4,"E":5,"F":6,"G":7,"H":8,"J":1,"K":2,"L":3,"M":4,"N":5,"P":7,"R":9,"S":2,"T":3,"U":4,"V":5,"W":6,"X":7,"Y":8,"Z":9]
        let weights = [8,7,6,5,4,3,2,10,0,9,8,7,6,5,4,3,2]
        var sum = 0
        for (c,w) in zip(chars,weights) { guard let v = c.wholeNumberValue ?? values[c] else { return false }; sum += v*w }
        let check = sum % 11
        return chars[8] == (check == 10 ? "X" : Character(String(check)))
    }
}

// Dates as they are saved: month, day and year. A numeric date with a day that could be a month is only
// read where the order is known.
enum Dates {
    static func made(_ y: Int,_ m: Int,_ d: Int) -> String? {
        var day = DateComponents(); (day.year,day.month,day.day) = (y,m,d)
        guard (1900...2120).contains(y), day.isValidDate(in:Calendar(identifier:.gregorian)) else { return nil }
        return String(format:"%02d/%02d/%04d",m,d,y)
    }
    private static let months = ["JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"]
    static func find(_ text: String,monthFirst: Bool = false) -> [String] {
        let t = text.uppercased()
        var all: [String] = []
        for hit in matched("(?<!\\d)(\\d{1,2}) ?([A-Z]{3})[A-Z]*(?: ?/ ?[A-Z]{3,})?[ .,]*(\\d{4})(?!\\d)",t) { if let m = months.firstIndex(of:hit[2]), let d = Int(hit[1]), let y = Int(hit[3]), let date = made(y,m+1,d) { all.append(date) } }
        for hit in matched("\\b([A-Z]{3})[A-Z]* (\\d{1,2}),? (\\d{4})(?!\\d)",t) { if let m = months.firstIndex(of:hit[1]), let d = Int(hit[2]), let y = Int(hit[3]), let date = made(y,m+1,d) { all.append(date) } }
        for hit in matched("(?<![\\d/.-])(\\d{1,2})([/.-])(\\d{1,2})\\2(\\d{4})(?![\\d/-])",t) {
            guard let a = Int(hit[1]), let b = Int(hit[3]), let y = Int(hit[4]) else { continue }
            if monthFirst || a == b { if let date = made(y,a,b) { all.append(date) } } else if a > 12, let date = made(y,b,a) { all.append(date) } else if b > 12, let date = made(y,a,b) { all.append(date) }
        }
        return all
    }
    // Every date that a line could mean, only to find the print of a date that is known already.
    static func all(_ text: String) -> [String] {
        find(text,monthFirst:true)+find(text)+matched("(?<!\\d)(\\d{1,2})[/.-](\\d{1,2})[/.-](\\d{4})(?!\\d)",text).compactMap { hit in Int(hit[1]).flatMap { d in Int(hit[2]).flatMap { m in Int(hit[3]).flatMap { made($0,m,d) } } } }
    }
    static func matched(_ pattern: String,_ text: String) -> [[String]] {
        guard let rule = try? NSRegularExpression(pattern:pattern) else { return [] }
        return rule.matches(in:text,range:NSRange(text.startIndex...,in:text)).map { hit in (0..<hit.numberOfRanges).map { Range(hit.range(at:$0),in:text).map { String(text[$0]) } ?? "" } }
    }
}

// The second line of a passport's machine part, and the name in the first.
struct MachineLine: Equatable {
    var number: String?, nation: String?, born: String?, expires: String?
    // "<" is what recognizers know least, so other signs of its shape become one again.
    static func cleaned(_ text: String) -> String {
        String(text.uppercased().compactMap { c -> Character? in
            switch c {
            case "<", "\u{2039}", "\u{3008}", "\u{27E8}": return "<"
            case "\u{00AB}", "\u{300A}": return "\u{00AB}"
            default: return c.isASCII && (c.isLetter || c.isNumber) ? c : nil
            }
        }).replacingOccurrences(of:"\u{00AB}",with:"<<")
    }
    static func check(_ text: Substring) -> Int? {
        var sum = 0
        for (i,c) in text.enumerated() {
            guard let v = c == "<" ? 0 : c.wholeNumberValue ?? c.asciiValue.map({ Int($0)-55 }), (0...35).contains(v) else { return nil }
            sum += v*[7,3,1][i%3]
        }
        return sum%10
    }
    private static let digits: [Character:Character] = ["O":"0","D":"0","Q":"0","I":"1","L":"1","Z":"2","S":"5","G":"6","B":"8"]
    private static func numeric(_ t: Substring) -> String { String(t.map { digits[$0] ?? $0 }) }
    // Where only letters can stand, a digit is a letter of the same shape.
    private static let letters: [Character:Character] = ["0":"O","1":"I","5":"S","8":"B","2":"Z","6":"G"]
    private static func lettered(_ t: String) -> String { String(t.map { letters[$0] ?? $0 }) }

    init?(_ line: String,_ today: Date) {
        // The end of the line is only filling and a personal number, so a few signs more or less there do not matter.
        guard (36...48).contains(line.count) else { return nil }
        let a = Array(line)
        func part(_ r: Range<Int>) -> Substring { Substring(String(a[r])) }
        let birth = Self.numeric(part(13..<19)), end = Self.numeric(part(21..<27))
        guard birth.allSatisfy(\.isNumber), end.allSatisfy(\.isNumber), "MFX<".contains(a[20]), Self.lettered(String(part(10..<13))).allSatisfy({ $0.isLetter || $0 == "<" }) else { return nil }
        func fits(_ text: String,_ digit: Character) -> Bool { Self.check(Substring(text)) == Int(Self.numeric(Substring(String(digit)))) }
        let year = Calendar(identifier:.gregorian).component(.year,from:today)
        func date(_ t: String,birth: Bool) -> String? {
            guard let y = Int(t.prefix(2)), let m = Int(t.dropFirst(2).prefix(2)), let d = Int(t.suffix(2)) else { return nil }
            return Dates.made(birth && 2000+y > year ? 1900+y : 2000+y,m,d)
        }
        if fits(birth,a[19]) { born = date(birth,birth:true) }
        if fits(end,a[27]) { expires = date(end,birth:false) }
        // A letter and a digit that look alike: the check digit decides. One such mistake is likely and two are not,
        // so only one is tried, and it counts when there is no other way that fits.
        let raw = String(part(0..<9)), check = a[9]
        let ways = raw.enumerated().compactMap { i,c -> String? in (Self.letters[c] ?? Self.digits[c]).map { var w = Array(raw); w[i] = $0; return String(w) } }
        let good = fits(raw,check) ? [raw] : ways.filter { fits($0,check) }
        if good.count == 1, let one = good.first { let bare = one.replacingOccurrences(of:"<",with:""); if bare.count >= 5, !one.hasPrefix("<") { number = bare } }
        if born != nil || expires != nil || number != nil { nation = Self.lettered(String(part(10..<13))).replacingOccurrences(of:"<",with:"") }
        if number == nil && born == nil && expires == nil { return nil }
    }
    // "P<UTOERIKSSON<<ANNA<MARIA<<<" is Anna Maria Eriksson.
    static func name(_ line: String) -> String? {
        guard line.hasPrefix("P"), (30...48).contains(line.count) else { return nil }
        let rest = lettered(String(line.dropFirst(5))), cut = rest.components(separatedBy:"<<")
        guard cut.count >= 2, !cut[0].isEmpty, !cut[1].isEmpty else { return nil }
        let last = cut[0].split(separator:"<"), first = cut[1].split(separator:"<")
        guard (last+first).allSatisfy({ $0.allSatisfy(\.isLetter) }), !first.isEmpty, (last+first).count <= 7 else { return nil }
        return (first+last).joined(separator:" ")
    }
}

// What an American or Canadian license says in its barcode. Each line begins with three letters that name it.
struct Aamva: Equatable {
    var fields: [Field:String] = [:]
    init?(_ text: String) {
        guard text.hasPrefix("@"), text.contains("ANSI ") || text.contains("AAMVA") else { return nil }
        var parts: [String:String] = [:]
        for raw in text.components(separatedBy:CharacterSet(charactersIn:"\n\r\u{1e}\u{1c}\u{1d}")) {
            var line = raw
            // The first one follows the header: "ANSI 636010…DL00410278…DLDAQ…".
            if let start = line.range(of:"(DL|ID)D[A-Z]{2}",options:[.regularExpression,.backwards]), line.hasPrefix("ANSI") || line.hasPrefix("AAMVA") || start.lowerBound == line.startIndex { line = String(line[line.index(start.lowerBound,offsetBy:2)...]) }
            let name = String(line.prefix(3)), value = line.dropFirst(3).trimmingCharacters(in:.whitespaces)
            guard name.range(of:"^D[A-Z]{2}$",options:.regularExpression) != nil, !value.isEmpty, !["NONE","UNAVL","UNAVAIL","UNKNOWN"].contains(value.uppercased()) else { continue }
            if parts[name] == nil { parts[name] = value }
        }
        // The United States write month first, Canada the year. One of both is never a date.
        func date(_ name: String) -> String? {
            guard let v = parts[name], v.count == 8, v.allSatisfy(\.isNumber) else { return nil }
            let n = Array(v); func int(_ r: Range<Int>) -> Int { Int(String(n[r])) ?? 0 }
            let ways = Set([Dates.made(int(4..<8),int(0..<2),int(2..<4)),Dates.made(int(0..<4),int(4..<6),int(6..<8))].compactMap { $0 })
            return ways.count == 1 ? ways.first : nil
        }
        guard let number = parts["DAQ"] else { return nil }
        fields[.number] = number
        fields[.born] = date("DBB"); fields[.issued] = date("DBD"); fields[.expires] = date("DBA")
        let given = [parts["DAC"] ?? parts["DCT"],parts["DAD"]].compactMap { $0 }.map { $0.replacingOccurrences(of:",",with:" ") }
        if let last = parts["DCS"], !given.isEmpty { fields[.name] = (given+[last]).joined(separator:" ") }
        else if let whole = parts["DAA"] { let all = whole.split(separator:",").map(String.init); fields[.name] = (all.dropFirst()+all.prefix(1)).joined(separator:" ") }
        if let state = parts["DAJ"] { fields[.state] = DocumentText.states[state.uppercased()] ?? state }
        fields[.licenseClass] = parts["DCA"]
        var zip = parts["DAK"] ?? ""
        if parts["DCG"] != "CAN", zip.allSatisfy(\.isNumber), zip.count >= 5 { zip = zip.count == 9 && !zip.hasSuffix("0000") ? zip.prefix(5)+"-"+zip.suffix(4) : String(zip.prefix(5)) }
        if let street = parts["DAG"], let city = parts["DAI"] { fields[.address] = ([street,parts["DAH"],city].compactMap { $0 }.joined(separator:", ")+", "+[parts["DAJ"] ?? "",zip].filter { !$0.isEmpty }.joined(separator:" ")) }
    }
}

// Finds a value by the name that is printed before it, beside it or above it.
struct Labels {
    let lines: [TextLine]
    private let boxes: [CGRect]
    private static let any = "\\b(?:MEMBER|SUBSCRIBER|INSURED|GROUP|GRP|RX ?BIN|BIN|RX ?PCN|PCN|RX ?GRP|PLAN|NAME|POLICY|EXP|EXPIRES|EFFECTIVE|ISSUED?|DOB|CLASS|PHONE|AUTHORITY|DATE|SINCE|COPAY|DEDUCTIBLE|ISSUER|DEPENDENTS?|CUSTOMER|SERVICES?)\\b"
    init(_ page: TextPage) {
        lines = page.lines.filter { !CardWords.edges($0.text).isEmpty }
        let ratio = max(0.1,page.ratio)
        boxes = lines.map { CGRect(x:$0.box.minX,y:$0.box.minY*ratio,width:$0.box.width,height:$0.box.height*ratio) }
    }
    // What stands behind each place where the name is found. The names are looked for in capitals and small letters.
    private func after(_ label: String) -> [(rest: String,line: Int,next: [Int])] {
        guard let rule = try? NSRegularExpression(pattern:"(?<![A-Za-z])(?:\(label))(?![A-Za-z])[ .:#]*",options:.caseInsensitive), let stop = try? NSRegularExpression(pattern:Self.any,options:.caseInsensitive) else { return [] }
        return lines.indices.flatMap { i -> [(String,Int,[Int])] in
            let text = lines[i].text
            return rule.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { hit in
                guard let range = Range(hit.range,in:text) else { return nil }
                // "RxGRP" is another thing than "GRP", and "Member since" is no member.
                if range.lowerBound > text.startIndex, let before = text[..<range.lowerBound].split(separator:" ").last, before.uppercased() == "RX" { return nil }
                var rest = String(text[range.upperBound...])
                if let end = stop.firstMatch(in:rest,range:NSRange(rest.startIndex...,in:rest)), let cut = Range(end.range,in:rest) { if cut.lowerBound == rest.startIndex { return nil }; rest = String(rest[..<cut.lowerBound]) }
                let a = boxes[i]
                let right = lines.indices.filter { j in let b = boxes[j]; return j != i && abs(b.midY-a.midY) < a.height*0.6 && b.minX >= a.maxX-a.height*0.3 && b.minX-a.maxX < a.height*8 }.min { boxes[$0].minX < boxes[$1].minX }
                let below = lines.indices.filter { j in let b = boxes[j]; return b.midY > a.midY+a.height*0.5 && b.minY-a.maxY < a.height*1.6 && b.minX < a.maxX && b.maxX > a.minX && abs(b.minX-a.minX) < a.height*3 }.min { boxes[$0].minY < boxes[$1].minY }
                return (CardWords.edges(rest),i,[right,below].compactMap { $0 })
            }
        }
    }
    func value(_ label: String,_ value: String,digits: Int = 0) -> (String,CGRect)? {
        guard let rule = try? NSRegularExpression(pattern:"^(?:\(value))"), let names = try? NSRegularExpression(pattern:Self.any,options:.caseInsensitive) else { return nil }
        func fits(_ text: String,whole: Bool) -> String? {
            let t = CardWords.edges(text)
            guard let hit = rule.firstMatch(in:t,range:NSRange(t.startIndex...,in:t)), let range = Range(hit.range,in:t) else { return nil }
            let found = CardWords.edges(String(t[range]))
            if whole && (found.count < t.count || names.firstMatch(in:t,range:NSRange(t.startIndex...,in:t)) != nil) { return nil }
            return found.filter(\.isNumber).count >= digits ? found : nil
        }
        var all: [String:(String,CGRect)] = [:]
        for hit in after(label) {
            if !hit.rest.isEmpty { if let v = fits(hit.rest,whole:false) { all[CardText.plain(v)] = (v,lines[hit.line].box) }; continue }
            for j in hit.next { if let v = fits(lines[j].text,whole:true) { all[CardText.plain(v)] = (v,lines[j].box.union(lines[hit.line].box)); break } }
        }
        return all.count == 1 ? all.first?.value : nil
    }
    func date(_ label: String,monthFirst: Bool = false) -> (String,CGRect)? {
        var all: [String:CGRect] = [:]
        for hit in after(label) {
            let own = Dates.find(hit.rest,monthFirst:monthFirst)
            if let one = own.first { all[one] = lines[hit.line].box; continue }
            if !hit.rest.isEmpty, hit.rest.contains(where:\.isNumber) { continue }
            for j in hit.next { if let one = Dates.find(lines[j].text,monthFirst:monthFirst).first { all[one] = lines[j].box.union(lines[hit.line].box); break } }
        }
        return all.count == 1 ? all.first.map { ($0.key,$0.value) } : nil
    }
}
