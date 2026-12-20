import CoreGraphics
import Foundation

// Turns the lines that were recognized on a picture of a card into its fields. Nothing here guesses:
// with two answers, or a check digit that does not fit, the field stays empty.

// One recognized line. The box goes from 0 to 1 in both directions, from the top left corner.
struct TextLine: Equatable, Sendable {
    let text: String, box: CGRect
    var others: [String] = []           // what it could be instead, the likeliest first
}
struct TextPage: Equatable, Sendable {
    var lines: [TextLine]
    var ratio: CGFloat = 0.63           // height to width of the picture
    var turns = 0                       // quarters to the right until its text stands upright
}

// A place of the form that can be filled from a picture.
enum Spot: Hashable, Sendable {
    case title, field(Field)
    // In the order in which they are compared.
    static let read: [Spot] = [.title]+([.insurer,.organization,.number,.routing,.swift,.iban,.accountType,.vin,.plate,.year,.expires,.code,.code2,.name,.country,.state,.licenseClass,.born,.issued,.authority,.address,.group,.plan,.rxBIN,.rxPCN,.phone] as [Field]).map(Spot.field)      // never a PIN or a Social Security number
}

// What one picture, or all pictures of a card together, gave.
struct CardReading: Equatable, Sendable {
    struct Found: Equatable, Sendable {
        let value: String
        var box: CGRect                 // where it is printed, in the picture after its turns
        var weight = 1                  // how sure it is, against the same field of another picture
        var turns = 0, shot: UUID? = nil
        var asTaken = false             // read from the picture before it was cleaned
        var origin = Origin.print
    }
    enum Origin: Equatable, Sendable { case print, machine }        // machine: a barcode, or the two lines of a passport
    // A line of ordinary print on a document, to show somebody where a machine's value is printed.
    struct Printed: Equatable, Sendable { let text: String, dates: [String]; var box: CGRect, turns = 0, shot: UUID? = nil, asTaken = false }
    var printed: [Printed] = []
    var misfit = false                  // a number was seen, and its check digit does not fit

    var found: [Spot:Found] = [:]
    // The security codes by their length: an American Express has four digits in front and three on the back.
    var codes: [Int:Found] = [:]
    fileprivate var logo: Found?                        // large words that may be the bank
    fileprivate var sites: Set<String> = []             // "harborbank" of harborbank.com
    // A barcode says nothing to an eye. Where the same is printed, that is the place to compare.
    private mutating func compareWithPrint(_ lines: [Printed]) {
        let lines = lines.filter { $0.text.filter { $0 == "<" }.count <= 2 }
        func words(_ line: Printed) -> [String] { line.text.split(separator:" ").map { CardText.plain(String($0)) } }
        for (spot,value) in found where value.origin == .machine {
            // A name and an address stand on two lines. Each part has to be there, or a piece would be confirmed unseen.
            let parts: [(Printed) -> Bool]
            switch spot {
            case .field(.name):
                let all = value.value.split(separator:" ").map { CardText.plain(String($0)) }
                parts = all.map { word in { words($0).contains(word) } }
            case .field(.address):
                let all = value.value.components(separatedBy:", ").map(CardText.plain)
                parts = [all.first,all.dropLast().last].compactMap { $0 }.map { part in { CardText.plain($0.text).contains(part) } }
            case .field(.licenseClass): let own = CardText.plain(value.value); parts = [{ words($0).contains("CLASS") && words($0).contains(own) }]
            default: let own = CardText.plain(value.value); parts = [{ $0.dates.contains(value.value) || own.count >= 5 && CardText.plain($0.text).contains(own) }]
            }
            let hits = parts.compactMap { part in lines.filter(part).min { $0.text.count < $1.text.count } }
            guard hits.count == parts.count, let first = hits.first, hits.allSatisfy({ $0.shot == first.shot && $0.turns == first.turns && $0.asTaken == first.asTaken }) else { continue }
            let box = hits.dropFirst().reduce(first.box) { $0.union($1.box) }
            // Far from each other they do not belong together.
            guard box.height < (hits.map(\.box.height).max() ?? 0)*5.5 else { continue }
            found[spot]?.box = box; found[spot]?.turns = first.turns; found[spot]?.shot = first.shot; found[spot]?.asTaken = first.asTaken; found[spot]?.origin = .print
        }
    }
    var isEmpty: Bool { found.isEmpty && codes.isEmpty && !misfit }
    // To compare two readings of the same picture. The number is worth the most.
    var worth: Int { found.count+codes.count+(found[.field(.number)] == nil ? 0 : 3) }
    var asTaken: CardReading {
        var all = self
        for spot in all.found.keys { all.found[spot]?.asTaken = true }
        for length in all.codes.keys { all.codes[length]?.asTaken = true }
        for i in all.printed.indices { all.printed[i].asTaken = true }
        return all
    }

    // Both sides in any order. Two sides that say different things with the same weight say nothing.
    static func combined(_ sides: [CardReading]) -> CardReading {
        var all = CardReading()
        for spot in Spot.read {
            let found = sides.compactMap { $0.found[spot] }
            guard let top = found.map(\.weight).max() else { continue }
            // A number never loses to another one: both are real, so nobody knows which is the card's.
            let best = spot == .field(.number) ? found : found.filter { $0.weight == top }
            if Set(best.map { CardText.plain($0.value) }).count == 1 { all.found[spot] = best[0] }
        }
        all.misfit = all.found[.field(.number)] == nil && sides.contains(where:\.misfit)
        all.compareWithPrint(sides.flatMap(\.printed))
        for side in sides {
            all.sites.formUnion(side.sites)
        }
        // Like every other field: the surer one wins, and two different ones of the same weight say nothing.
        for length in [3,4] {
            let found = sides.compactMap { $0.codes[length] }
            guard let top = found.map(\.weight).max() else { continue }
            let best = found.filter { $0.weight == top }
            if Set(best.map(\.value)).count == 1 { all.codes[length] = best[0] }
        }
        // A name without the word bank counts when the card names a website of that name.
        if all.found[.title] == nil {
            let logos = sides.compactMap(\.logo).filter { logo in all.sites.contains { $0.hasPrefix(CardText.plain(logo.value).lowercased()) } }
            if Set(logos.map { CardText.plain($0.value) }).count == 1 { all.found[.title] = logos[0] }
        }
        return all
    }
}

enum CardText {
    static func read(_ page: TextPage,today: Date = Date()) -> CardReading {
        var reader = Reader(page,today)
        return reader.read()
    }
    static func plain(_ text: String) -> String { text.uppercased().filter { $0.isLetter || $0.isNumber } }

    // The check digit that every card number ends with.
    static func fits(_ number: String) -> Bool {
        let digits = number.compactMap(\.wholeNumberValue)
        guard digits.count == number.count, digits.count >= 12 else { return false }
        return digits.reversed().enumerated().reduce(0) { sum,next in
            let twice = next.offset % 2 == 1 ? next.element*2 : next.element
            return sum+(twice > 9 ? twice-9 : twice)
        } % 10 == 0
    }
    // The first digits say whose card it is, and with it how long the number has to be.
    static func isCard(_ number: String) -> Bool {
        guard fits(number), let two = Int(number.prefix(2)), let four = Int(number.prefix(4)) else { return false }
        switch number.count {
        case 14: return two == 36 || two == 38 || (300...305).contains(four/10)
        case 15: return two == 34 || two == 37
        case 16: return number.hasPrefix("4") || (51...55).contains(two) || (2221...2720).contains(four) || two == 35 || two == 60 || two == 62 || two == 64 || two == 65
        default: return false
        }
    }
}

private func matches(_ pattern: String,_ text: String) -> [NSTextCheckingResult] {
    guard let rule = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return [] }
    return rule.matches(in:text,range:NSRange(text.startIndex...,in:text))
}
private func part(_ text: String,_ range: NSRange) -> String { Range(range,in:text).map { String(text[$0]) } ?? "" }

private struct Reader {
    // A piece of a line. Boxes are in widths of the picture in both directions, so distances can be compared.
    private struct Piece { let text: String, box: CGRect, line: Int }
    private let lines: [TextLine], ratio: CGFloat, year: Int, month: Int
    private var boxes: [CGRect] = []
    private var ofNumber: Set<Int> = []         // the lines that hold the card number
    private var digits: [Piece] = []            // every group of digits that stands by itself

    init(_ page: TextPage,_ today: Date) {
        ratio = max(0.1,page.ratio)
        lines = page.lines.filter { !CardWords.edges($0.text).isEmpty }
        let day = Calendar(identifier:.gregorian).dateComponents([.year,.month],from:today)
        (year,month) = (day.year ?? 2026,day.month ?? 1)
        boxes = lines.map { CGRect(x:$0.box.minX,y:$0.box.minY*ratio,width:$0.box.width,height:$0.box.height*ratio) }
        digits = lines.indices.flatMap { Self.groups(lines[$0].text,boxes[$0],$0) }
    }
    private func back(_ box: CGRect) -> CGRect { CGRect(x:box.minX,y:box.minY/ratio,width:box.width,height:box.height/ratio) }
    private func found(_ value: String,_ box: CGRect,_ weight: Int) -> CardReading.Found { .init(value:value,box:back(box),weight:weight) }
    // Where some letters of a line are. All letters count as equally wide, which is close enough.
    private static func box(_ text: String,_ range: NSRange,_ box: CGRect) -> CGRect {
        let all = CGFloat(max(1,(text as NSString).length))
        return CGRect(x:box.minX+box.width*CGFloat(range.location)/all,y:box.minY,width:box.width*CGFloat(range.length)/all,height:box.height)
    }
    private static func union(_ boxes: [CGRect]) -> CGRect { boxes.dropFirst().reduce(boxes[0]) { $0.union($1) } }

    mutating func read() -> CardReading {
        var all = CardReading()
        let number = self.number()
        if let number = number { all.found[.field(.number)] = number } else { all.misfit = looksLikeNumber() }
        if let date = expiration() { all.found[.field(.expires)] = date }
        if let phone = phone() { all.found[.field(.phone)] = phone }
        if let title = bank() { all.found[.title] = title }
        all.sites = Set(lines.flatMap { line in matches("([a-z0-9-]{3,})\\.(com|org|net|coop|bank)\\b",line.text).map { part(line.text,$0.range(at:1)).lowercased().replacingOccurrences(of:"-",with:"") } })
        all.logo = logo()
        if let name = name(number) { all.found[.field(.name)] = name }
        all.codes = codes(number?.value)
        return all
    }

    // Number

    // Letters that look like digits count as such, but only in a word that is mostly digits, or when they look like 0 or 1.
    private static let alike: [Character:Character] = ["O":"0","o":"0","D":"0","Q":"0","I":"1","l":"1","|":"1","i":"1","Z":"2","z":"2","S":"5","s":"5","G":"6","B":"8"]
    private static func number(_ word: String) -> String? {
        let real = word.filter { $0.isASCII && $0.isNumber }.count
        guard real > 0, real*2 >= word.count || word.allSatisfy({ $0.isNumber || "OoDQIl|".contains($0) }) else { return nil }
        let all = word.map { alike[$0] ?? $0 }
        return all.allSatisfy { $0.isASCII && $0.isNumber } ? String(all) : nil
    }
    private static func groups(_ text: String,_ box: CGRect,_ line: Int) -> [Piece] {
        matches("[^\\s\\-\u{2013}.·•]+",text).compactMap { hit in
            number(part(text,hit.range)).map { Piece(text:$0,box:Self.box(text,hit.range,box),line:line) }
        }
    }
    // The ways a number is printed: groups may run together, but they never end anywhere else.
    private static func isNumber(_ parts: [String]) -> Bool {
        let all = parts.joined(), ends = all.count == 16 ? [4,8,12,16] : [4,10,all.count]
        var at = 0
        for part in parts { at += part.count; if !ends.contains(at) { return false } }
        return CardText.isCard(all)
    }
    private func number() -> CardReading.Found? {
        var hits: [String:[Int]] = [:]
        func look(_ row: [Int],_ all: [Piece],_ add: ([Int],String) -> Void) {
            for start in row.indices {
                for end in start..<min(row.count,start+4) {
                    let parts = row[start...end].map { all[$0].text }
                    if Self.isNumber(parts) { add(Array(row[start...end]),parts.joined()) }
                }
            }
        }
        let rows = digits.indices.map { chain($0) }
        for row in rows { look(row,digits) { hits[$1] = $0 } }
        // Below each other: whole rows, or only the first group of each when something else stands beside it.
        for start in digits.indices {
            for whole in [true,false] {
                var rowStart = start, all: [Int] = []
                for _ in 0..<4 {
                    all += whole ? rows[rowStart] : [rowStart]
                    if all.count > 4 { break }
                    let parts = all.map { digits[$0].text }
                    if Self.isNumber(parts) { hits[parts.joined()] = all; break }
                    guard let next = below(rowStart) else { break }
                    rowStart = next
                }
            }
        }
        if hits.count == 1, let hit = hits.first { return found(CardWords.grouped(hit.key),Self.union(hit.value.map { digits[$0].box }),2) }
        guard hits.isEmpty else { return nil }
        // One digit was read wrongly, perhaps. What else the line could be has to fit, and only one of them.
        var second: [String:CGRect] = [:]
        for (i,line) in lines.enumerated() {
            for other in line.others {
                let pieces = Self.groups(other,boxes[i],i)
                look(Array(pieces.indices),pieces) { second[$1] = Self.union($0.map { pieces[$0].box }) }
            }
        }
        return second.count == 1 ? second.first.map { found(CardWords.grouped($0.key),$0.value,1) } : nil
    }
    // Sixteen digits in fours, or fifteen as on an American Express, that are no card number: one was read or printed wrongly.
    private func looksLikeNumber() -> Bool {
        digits.indices.contains { i in
            let parts = chain(i).map { digits[$0].text }
            return parts == parts.prefix(4).map { $0 } && parts.map(\.count) == [4,4,4,4] || parts.map(\.count) == [4,6,5] || parts.count == 1 && parts[0].count == 16
        }
    }
    // The groups to the right of this one, each close to the one before and of the same size.
    private func chain(_ first: Int) -> [Int] {
        var row = [first]
        while row.count < 6, let last = row.last {
            let a = digits[last].box
            let next = digits.indices.filter { i in
                let b = digits[i].box
                return i != last && b.minX >= a.maxX-a.height*0.3 && b.minX-a.maxX < a.height*3.5 && abs(b.midY-a.midY) < max(a.height,b.height)*0.6 && alike(a,b)
            }.min { digits[$0].box.minX < digits[$1].box.minX }
            guard let next = next else { break }
            row.append(next)
        }
        return row
    }
    private func below(_ i: Int) -> Int? {
        let a = digits[i].box
        return digits.indices.filter { j in
            let b = digits[j].box
            return b.midY > a.midY+a.height*0.6 && b.minY-a.maxY < a.height*1.8 && abs(b.minX-a.minX) < a.height*1.2 && alike(a,b)
        }.min { digits[$0].box.minY < digits[$1].box.minY }
    }
    private func alike(_ a: CGRect,_ b: CGRect) -> Bool { a.height < b.height*1.7 && b.height < a.height*1.7 }

    // Expiration

    private func expiration() -> CardReading.Found? {
        // What stands before a date, or above it, says what the date is.
        let words = lines.indices.flatMap { i in
            matches("\\b(?:(?:VALID|GOOD|MEMBER)\\s+)?(FROM|SINCE|ISSUED?|START|REV|PRINTED|THRU|THROUGH|EXP|EXPIRES?|EXPIRY|EXPIRATION|UNTIL|END|ENDS|(?<=VALID )TO|(?<=GOOD )TO)\\b",lines[i].text).map { (text:part(lines[i].text,$0.range(at:1)).uppercased(),box:Self.box(lines[i].text,$0.range,boxes[i])) }
        }
        var ends: [(String,CGRect)] = [], plain: [(String,CGRect)] = []
        for (i,line) in lines.enumerated() {
            for hit in matches("(?<![\\d/\\-.])(0[1-9]|1[0-2])\\s?[/\\-|]\\s?(20\\d\\d|\\d\\d)(?![\\d/\\-]|\\s?[/\\-]\\s?\\d)",line.text) {
                let short = part(line.text,hit.range(at:2)).suffix(2), m = part(line.text,hit.range(at:1))
                guard let y = Int(short).map({ 2000+$0 }), let monthNumber = Int(m), (year-10...year+20).contains(y) else { continue }
                let date = (m+"/"+short,Self.box(line.text,hit.range,boxes[i])), box = date.1
                let label = words.compactMap { word -> (String,CGRect,CGFloat)? in
                    if abs(word.box.midY-box.midY) < box.height*0.7, word.box.maxX <= box.minX+box.height*0.4, box.minX-word.box.maxX < box.height*6 { return (word.text,word.box,max(0,box.minX-word.box.maxX)) }
                    let over = min(word.box.maxX,box.maxX)-max(word.box.minX,box.minX)
                    if word.box.midY < box.midY-box.height*0.4, box.minY-word.box.maxY < box.height*2, over > -box.height*0.5 { return (word.text,word.box,max(0,box.minY-word.box.maxY)+box.height*0.2) }
                    return nil
                }.min { $0.2 < $1.2 }
                switch label?.0 {
                case nil: if (y,monthNumber) >= (year,month) { plain.append(date) } else { plain.append(("",box)) }
                case "FROM", "SINCE", "ISSUE", "ISSUED", "START", "REV", "PRINTED": break
                // Together with its word, so that somebody who compares sees which date it is.
                default: ends.append((date.0,label.map { box.union($0.1) } ?? box))
                }
            }
        }
        if let first = ends.first { return Set(ends.map(\.0)).count == 1 ? found(first.0,first.1,2) : nil }
        // Without a word it counts only alone and in the future: the date of printing is also on many cards.
        guard Set(plain.map(\.0)).count == 1, let first = plain.first, !first.0.isEmpty else { return nil }
        return found(first.0,first.1,1)
    }

    // Phone

    private func phone() -> CardReading.Found? {
        var all: [String:(score: Int,box: CGRect)] = [:]
        for (i,line) in lines.enumerated() {
            for hit in matches("(?<![\\d\\-])(?:\\+?1[\\s.\\-]{0,2})?\\(?([2-9]\\d\\d)\\)?[\\s.\\-]{1,2}(\\d{3})[\\s.\\-]{1,2}(\\d{4})(?![\\d\\-])",line.text) {
                let number = (1...3).map { part(line.text,hit.range(at:$0)) }, box = Self.box(line.text,hit.range,boxes[i])
                // The words before it in its line, otherwise those of the line above.
                var words = part(line.text,NSRange(location:0,length:hit.range.location))
                if !words.contains(where:\.isLetter), let above = lines.indices.filter({ boxes[$0].midY < boxes[i].midY && boxes[i].minY-boxes[$0].maxY < box.height*1.2 && boxes[$0].maxX > box.minX && boxes[$0].minX < box.maxX }).max(by:{ boxes[$0].midY < boxes[$1].midY }), matches("\\d{3}[\\s.\\-]\\d{4}",lines[above].text).isEmpty { words = lines[above].text }
                if !matches("\\b(FAX|TTY|TDD)\\b",words).isEmpty { continue }
                var score = ["800","833","844","855","866","877","888"].contains(number[0]) ? 4 : 1
                if !matches("SERVICE|QUESTION|HELP|SUPPORT|ASSIST",words).isEmpty { score += 3 }
                if !matches("\\bCALL\\b|TOLL|24",words).isEmpty { score += 1 }
                if !matches("OUTSIDE|COLLECT|ABROAD|INTERNATIONAL|OVERSEAS",words).isEmpty { score -= 4 }
                if !matches("LOST|STOLEN|FRAUD|ATM|PIN\\b",words).isEmpty && matches("SERVICE",words).isEmpty { score -= 1 }
                let value = number.joined(separator:" ")
                if score > all[value]?.score ?? Int.min { all[value] = (score,box) }
            }
        }
        guard let top = all.values.map(\.score).max(), top > 0 else { return nil }
        let best = all.filter { $0.value.score == top }
        return best.count == 1 ? best.first.map { found($0.key,$0.value.box,top) } : nil
    }

    // Bank

    // What a card is, and not whose.
    private static let product: Set<String> = ["DEBIT","CREDIT","CARD","VISA","MASTERCARD","PLATINUM","GOLD","SILVER","TITANIUM","SIGNATURE","INFINITE","WORLD","ELITE","BUSINESS","CORPORATE","REWARDS","REWARD","CASH","CASHBACK","TRAVEL","PREFERRED","CLASSIC","STANDARD","CHECKING","PREPAID","GIFT","CONTACTLESS","ELECTRON","STUDENT","SECURED","EVERYDAY","UNLIMITED","MEMBER","FDIC","NCUA","NA","INC","LLC","CO","VALID","THRU"]
    private static let sentence: Set<String> = ["THIS","IS","ARE","BY","TO","YOUR","YOU","IF","WITH","OR","FOR","AT","ON","USE","FROM","ANY","MUST","NOT","CALL","VISIT","WWW","COM","LICENSE","LICENSED","PROPERTY","ISSUED","ISSUER","PURSUANT","SUBJECT","AGREEMENT","RETURN","FOUND","ONLINE","MOBILE","BANKING","BOX","HOUSING","LENDER","DEPOSITS","MORE"]
    // Well-known issuers whose name does not say that they are a bank.
    private static let issuers: Set<String> = ["CHASE","CITI","CITIBANK","CAPITALONE","WELLSFARGO","USAA","BARCLAYS","PNC","TRUIST","ALLY","SYNCHRONY","SANTANDER","HSBC","KEYBANK","FIFTHTHIRD","NAVYFEDERAL","CHARLESSCHWAB","FIDELITY","REVOLUT","CHIME","SOFI","PAYPAL","VENMO"]
    private static let networks: Set<String> = ["AMERICANEXPRESS","DISCOVER"]     // they issue cards, and they are on the cards of others
    private static func words(_ text: String) -> [String] { text.split(whereSeparator:\.isWhitespace).map(String.init).filter { CardText.plain($0) != "" } }

    // The name without what is around it: "HARBOR BANK Debit" is "Harbor Bank".
    private static func bankName(_ text: String) -> String? {
        var all = words(text).map { $0.trimmingCharacters(in:CharacterSet(charactersIn:",;:*®™©\"")) }
        func drops(_ word: String,_ next: String?) -> Bool { product.contains(CardText.plain(word)) && !(CardText.plain(word) == "CREDIT" && next.map(CardText.plain) == "UNION") }
        while let last = all.last, drops(last,nil) { all.removeLast() }
        while let first = all.first, drops(first,all.dropFirst().first) { all.removeFirst() }
        guard (1...7).contains(all.count), all.allSatisfy({ !$0.contains(where:\.isNumber) }) else { return nil }
        return all.map(spelled).joined(separator:" ")
    }
    // Capitals become a name that reads well. Short ones are often an abbreviation, such as PNC.
    private static func spelled(_ word: String) -> String {
        let letters = word.filter(\.isLetter), vowels = letters.filter { "AEIOUY".contains($0) }.count
        guard word == word.uppercased(), letters.count > 1 else { return word }
        if ["OF","AND","THE","FOR"].contains(word) { return word == "THE" ? "The" : word.lowercased() }
        if letters.count <= 3 && !["ONE","NEW","BAY","SUN","OAK","SEA","RED","KEY"].contains(word) || vowels == 0 || ["USAA","HSBC"].contains(word) { return word }
        return word.split(separator:"-",omittingEmptySubsequences:false).map { $0.prefix(1)+$0.dropFirst().lowercased() }.joined(separator:"-")
    }
    private func bank() -> CardReading.Found? {
        var all: [(name: String,box: CGRect,weight: Int)] = []
        for (i,line) in lines.enumerated() {
            // "This card is issued by Harbor Bank, N.A., pursuant to" may go on in the next line.
            let under = lines.indices.filter { boxes[$0].midY > boxes[i].midY && boxes[$0].minY-boxes[i].maxY < boxes[i].height && boxes[$0].minX < boxes[i].maxX && boxes[$0].maxX > boxes[i].minX }.min { boxes[$0].midY < boxes[$1].midY }
            let text = line.text+(under.map { " "+lines[$0].text } ?? "")
            for hit in matches("\\b(?:issued by|property of|issuer:?)\\s+(?:the\\s+issuer,?\\s+)?([A-Z][^,.;]*?)(?=\\s*(?:,|;|\\.|\\bN\\.?A\\b|\\bpursuant|\\bunder\\b|\\band\\b|\\bMember\\b|\\bsubject|\\bwho\\b|$))",text) where hit.range.location < (line.text as NSString).length {
                let words = part(text,hit.range(at:1)), own = hit.range(at:1)
                guard isBank(words), let name = Self.bankName(words) else { continue }
                let first = NSRange(location:own.location,length:max(0,min(NSMaxRange(own),(line.text as NSString).length)-own.location))
                let goesOn = NSMaxRange(own) > (line.text as NSString).length
                let start = first.length > 0 ? [Self.box(line.text,first,boxes[i])] : []
                all.append((name,Self.union(start+(goesOn ? under.map { [boxes[$0]] } ?? [] : [])),2))
            }
            let words = Self.words(line.text), plain = Set(words.map(CardText.plain))
            guard words.count <= 8, plain.isDisjoint(with:Self.sentence), let name = Self.bankName(line.text) else { continue }
            if isBank(name) { all.append((name,boxes[i],4)) }
            else if Self.issuers.contains(CardText.plain(name)) { all.append((name,boxes[i],4)) }
            else if Self.networks.contains(CardText.plain(name)) { all.append((name,boxes[i],1)) }
        }
        guard let top = all.map(\.weight).max() else { return nil }
        let best = all.filter { $0.weight == top }.sorted { $0.box.height > $1.box.height }
        // Two banks: the one in clearly larger letters is the card's.
        if let other = best.first(where:{ CardText.plain($0.name) != CardText.plain(best[0].name) }), best[0].box.height < other.box.height*1.4 { return nil }
        return found(best[0].name,best[0].box,top)
    }
    private func isBank(_ text: String) -> Bool {
        let words = Set(Self.words(text).map(CardText.plain))
        guard words.count > 1 else { return matches("^[A-Z]{3,}BANK$",text).count == 1 }
        return !words.isDisjoint(with:["BANK","BANCORP","FCU","FINANCIAL","BANCO","BANQUE"]) || words.isSuperset(of:["CREDIT","UNION"]) || words.isSuperset(of:["SAVINGS","TRUST"])
    }
    // The largest words of the upper half. They only count together with the card's website.
    private func logo() -> CardReading.Found? {
        let all = lines.indices.compactMap { i -> (String,CGRect)? in
            guard boxes[i].midY < ratio*0.5, Self.words(lines[i].text).count <= 3, let name = Self.bankName(lines[i].text), CardText.plain(name).count >= 4 else { return nil }
            return (name,boxes[i])
        }
        return all.max { $0.1.height < $1.1.height }.map { found($0.0,$0.1,1) }
    }

    // Name

    private static let notNames: Set<String> = product.union(sentence).subtracting(["GOLD","SILVER","CASH","CO"]).union(["BANK","UNION","AMERICAN","EXPRESS","DISCOVER","SINCE","GOOD","EXPIRES","EXP","DATE","MONTH","YEAR","SECURITY","CODE","AUTHORIZED","CUSTOMER","SERVICE","SERVICES","LOST","STOLEN","INSURED","EQUAL","PAYWAVE","PAYPASS","INTERLINK","MAESTRO","CIRRUS","DINERS","JCB","UNIONPAY","FEDERAL","FINANCIAL","TRUST","NATIONAL","COMPANY","CORP","LTD","THE","OF","AND","ONLY","ELECTRONIC","DEMO","REAL","SAMPLE","NUMBER","ACCOUNT","CARDHOLDER","CARDMEMBER","NAME","SAVINGS","TOLL","FREE","HOURS","OUTSIDE","COLLECT","STATES","UNITED","NEW","YORK","NETWORK","POINTS","MILES","BONUS","LIMITED","EDITION","SAPPHIRE","FREEDOM","VENTURE","RESERVE","PLUS","CLUB","PULSE","NYCE","ACCEL","CVV","CVC","CID","SIGN","HERE","PANEL","TAP","PAY","PIN","ATM","FAX"])
    private static let maybeNot: Set<String> = ["GOLD","SILVER","CASH","BACK","BLUE","GREEN","BLACK","STAR","CO"]
    private func name(_ number: CardReading.Found?) -> CardReading.Found? {
        let at = number.map { CGRect(x:$0.box.minX,y:$0.box.minY*ratio,width:$0.box.width,height:$0.box.height*ratio) }
        let bankLines = lines.indices.filter { i in Self.bankName(lines[i].text).map { isBank($0) || Self.issuers.contains(CardText.plain($0)) } ?? false }
        var all: [(String,CGRect,Int)] = []
        for (i,line) in lines.enumerated() where !bankLines.contains(i) {
            var words = Self.words(line.text)
            if let first = words.first, ["MR","MRS","MS","MISS","DR"].contains(CardText.plain(first)) { words.removeFirst() }
            let plain = words.map(CardText.plain)
            guard (2...4).contains(words.count), plain.filter({ $0.count >= 2 }).count >= 2, Set(plain).isDisjoint(with:Self.notNames), !Set(plain).isSubset(of:Self.maybeNot),
                  words.allSatisfy({ matches("^[\\p{Lu}][\\p{L}'\u{2019}.\\-]*$",$0).count == 1 && $0.first?.isUppercase == true }) else { continue }
            let capitals = line.text == line.text.uppercased(), box = boxes[i]
            var score = (capitals ? 2 : 0)+(box.midY > ratio*0.5 ? 1 : 0)
            if let at = at {
                let away = max(0,box.minY-at.maxY,at.minY-box.maxY)
                if away < ratio*0.28 { score += 1 }
                if abs(box.minX-at.minX) < 0.06 { score += 1 }
            } else if box.minX < 0.2, box.midY > ratio*0.5 { score += 1 }
            if !Set(plain).isDisjoint(with:Self.maybeNot) { score -= 1 }
            all.append((words.joined(separator:" "),box,score))
        }
        guard let top = all.map(\.2).max(), top >= 2 else { return nil }
        // Somebody else who is nearly as likely leaves it open.
        guard Set(all.filter { $0.2 >= top-1 }.map { CardText.plain($0.0) }).count == 1, let best = all.first(where:{ $0.2 == top }) else { return nil }
        return found(best.0,best.1,top)
    }

    // Security codes, found by their length. Like every other value they are only a suggestion until somebody has compared them.

    private func codes(_ number: String?) -> [Int:CardReading.Found] {
        let label = "\\b(?:CVV2?|CVC2?|CVN2?|CID|CSC|SEC(?:URITY)?\\.?\\s*CODE)\\b"
        let own = number.map(CardWords.compact) ?? ""
        var sure: [Int:[String:CGRect]] = [:], alone: [Int:[String:CGRect]] = [:]
        let labels = lines.indices.flatMap { i in matches(label,lines[i].text).map { Self.box(lines[i].text,$0.range,boxes[i]) } }
        for (i,line) in lines.enumerated() {
            for hit in matches(label+"\\W{0,4}(\\d{3,4})(?!\\d|[\\s\\-/]\\d)",line.text) {
                let code = part(line.text,hit.range(at:1)); sure[code.count,default:[:]][code] = Self.box(line.text,hit.range,boxes[i])
            }
            // By itself in its line, or after the last four digits in the field for the signature.
            for hit in matches("^\\W*(?:(\\d{4})\\s+)?(\\d{3,4})\\W*$",line.text) {
                let before = part(line.text,hit.range(at:1)), code = part(line.text,hit.range(at:2)), box = Self.box(line.text,hit.range(at:2),boxes[i])
                if !before.isEmpty && (code.count != 3 || !own.isEmpty && !own.hasSuffix(before)) { continue }
                let beside = labels.contains { word in
                    abs(word.midY-box.midY) < box.height && word.maxX <= box.minX+box.height*0.4 && box.minX-word.maxX < box.height*5 ||
                    word.midY < box.midY && box.minY-word.maxY < box.height*1.5 && word.maxX > box.minX && word.minX < box.maxX
                }
                if beside { sure[code.count,default:[:]][code] = box; continue }
                // Four digits alone are a code only on an American Express, and not when they are a piece of its number.
                if code.count == 4 && (!CardWords.isAmex(own) || own.contains(code)) { continue }
                alone[code.count,default:[:]][code] = box
            }
        }
        var all: [Int:CardReading.Found] = [:]
        for length in [3,4] {
            let best = sure[length] ?? alone[length] ?? [:]
            if best.count == 1, let one = best.first { all[length] = found(one.key,one.value,sure[length] == nil ? 1 : 2) }
        }
        // On a card with three digits, four more are something else.
        if !CardWords.isAmex(own) && !own.isEmpty { all[4] = nil }
        return all
    }
}
