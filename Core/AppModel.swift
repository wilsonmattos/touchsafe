import CoreGraphics
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

// How the values of an item are named, grouped and copied.

extension Kind {
    var title: String {
        switch self {
        case .card: return "Card"
        case .license: return "Driver's License"
        case .passport: return "Passport"
        case .insurance: return "Insurance"
        case .membership: return "Membership"
        case .note: return "Notes & Files"
        case .bank: return "Bank Account"
        case .vehicle: return "Vehicle"
        case .socialSecurity: return "Social Security Card"
        case .otherID: return "Other Identification"
        }
    }
}

extension Kind {
    // What can be filled in, in the order of the form. The title comes first where there is one.
    var fields: [Field] {
        switch self {
        case .card: return [.number,.expires,.code,.code2,.pin,.name,.phone,.billing,.notes]
        case .license: return [.number,.name,.state,.licenseClass,.born,.issued,.expires,.address,.notes]
        case .passport: return [.number,.name,.country,.born,.issued,.expires,.authority,.notes]
        case .insurance: return [.insurer,.name,.number,.group,.plan,.rxBIN,.rxPCN,.phone,.notes]
        case .membership: return [.organization,.name,.number,.expires,.phone,.notes]
        case .note: return [.text]
        case .bank: return [.name,.accountType,.number,.routing,.wireRouting,.swift,.iban,.address,.phone,.notes]
        case .vehicle: return [.name,.plate,.state,.vin,.year,.expires,.notes]
        case .socialSecurity: return [.ssn,.name,.notes]
        case .otherID: return [.number,.name,.born,.address,.authority,.issued,.expires,.pin,.notes]
        }
    }
    // These two are called after who gave them out, so they need no title of their own.
    var hasTitle: Bool { self != .insurance && self != .membership }
    var long: String { switch self { case .insurance: return "Insurance Card"; case .membership: return "Membership Card"; default: return title } }
    // The heading of the form for a new one.
    var adding: String {
        switch self {
        case .insurance: return "Add an Insurance Card"
        case .note: return "Add Notes & Files"
        case .otherID: return "Add Other Identification"
        default: return "Add a \(long)"
        }
    }
    // The thing in the middle of a sentence: "Discard this bank account?"
    var thing: String {
        switch self {
        case .card: return "card"
        case .license: return "license"
        case .passport: return "passport"
        case .insurance: return "insurance card"
        case .membership: return "membership card"
        case .note: return "entry"
        case .bank: return "bank account"
        case .vehicle: return "vehicle"
        case .socialSecurity: return "Social Security card"
        case .otherID: return "ID"
        }
    }
    func title(of side: Side) -> String { self == .passport && side == .front ? "Photo page" : side.title }
}

extension Side {
    var title: String {
        switch self { case .front: return "Front"; case .back: return "Back"; case .other: return "Other" }
    }
}

extension Field {
    // Covered until somebody touches it.
    var isSecret: Bool { [.number,.code,.code2,.pin,.ssn].contains(self) }
    // Covered also after Show, and shown only after Face ID or Touch ID, for ten seconds. Never searched, never read
    // from a picture, and a PIN is never copied. See Protected.swift.
    var isProtected: Bool { self == .pin || self == .ssn }
    // Holds a number, so it is copied without any space, as websites want it: a plate as it is printed, only without
    // its spaces. A year, a type of account and an address are copied as they were written. Every field is named
    // here: a new one does not compile until somebody has decided.
    var copiesWithoutSpaces: Bool {
        switch self {
        case .number, .code, .code2, .phone, .group, .plan, .rxBIN, .rxPCN, .routing, .wireRouting, .swift, .iban, .vin, .plate, .ssn: return true
        case .name, .expires, .notes, .state, .licenseClass, .issued, .born, .address, .country, .authority, .insurer, .organization, .text,
             .billing, .accountType, .year: return false
        case .pin: return false             // never copied at all, see Item.clipboard
        }
    }
}

enum CardWords {
    // Also the spaces nobody sees: they come along when a number is pasted from a page or a PDF.
    static func withoutSpaces(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isWhitespace && !["\u{180E}","\u{200B}","\u{200C}","\u{200D}","\u{2060}","\u{FEFF}"].contains($0) }))
    }
    // A card number or code as it is saved and grouped: without the dashes between its groups, too.
    static func compact(_ text: String) -> String { withoutSpaces(text).filter { $0 != "-" } }
    static func edges(_ text: String) -> String { text.trimmingCharacters(in:.whitespacesAndNewlines) }
    // Nine digits as they are printed, 123-45-6789. Anything else stays as it was typed.
    static func ssn(_ text: String) -> String {
        let digits = compact(text)
        guard digits.count == 9, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return edges(text) }
        return digits.prefix(3)+"-"+digits.dropFirst(3).prefix(2)+"-"+digits.suffix(4)
    }
    // American Express prints four digits on the front and three on the back.
    static func isAmex(_ number: String) -> Bool { let n = compact(number); return n.hasPrefix("34") || n.hasPrefix("37") }
    static func title(_ field: Field,number: String = "") -> String {
        switch field {
        case .name: return "Name on card"
        case .number: return "Number"
        case .expires: return "Expiration"
        case .code: return isAmex(number) ? "4-digit code (front)" : "Security code"
        case .code2: return isAmex(number) ? "3-digit code (back)" : "Second code"
        case .phone: return "Issuer phone"
        case .notes: return "Notes"
        case .state: return "State"
        case .licenseClass: return "Class"
        case .issued: return "Issued"
        case .born: return "Birth date"
        case .address: return "Address"
        case .country: return "Country"
        case .authority: return "Issued by"
        case .insurer: return "Insurer"
        case .group: return "Group"
        case .plan: return "Plan"
        case .rxBIN: return "RxBIN"
        case .rxPCN: return "RxPCN"
        case .organization: return "Organization"
        case .text: return "Notes"
        case .pin: return "PIN"
        case .billing: return "Billing address"
        case .accountType: return "Account type"
        case .routing: return "Routing (direct deposit)"
        case .wireRouting: return "Routing (wires)"
        case .swift: return "SWIFT / BIC"
        case .iban: return "IBAN"
        case .plate: return "Plate"
        case .vin: return "VIN"
        case .year: return "Year"
        case .ssn: return "Social Security number"
        }
    }
    // As it is printed on the card: 4-6-5 for American Express, 4-6-4 for fourteen digits, otherwise fours.
    static func groups(_ number: String) -> [String] {
        let all = Array(compact(number))
        var sizes = isAmex(number) ? [4,6,5] : all.count == 14 ? [4,6,4] : []
        var groups: [String] = [], at = 0
        while at < all.count {
            let size = sizes.isEmpty ? 4 : sizes.removeFirst()
            groups.append(String(all[at..<min(at+size,all.count)]))
            at += size
        }
        return groups
    }
    static func grouped(_ number: String) -> String { groups(number).joined(separator:" ") }
    // The groups in rows of at most so many characters, so that each row can be as large as possible.
    static func rows(_ number: String,most: Int = 11) -> [String] {
        var rows: [String] = []
        for group in groups(number) {
            if let last = rows.last, last.count+1+group.count <= most { rows[rows.count-1] = last+" "+group } else { rows.append(group) }
        }
        return rows
    }
    // Digit by digit, with a pause between the groups.
    static func spoken(_ number: String) -> String {
        groups(number).map { $0.map(String.init).joined(separator:" ") }.joined(separator:", ")
    }
    // Only digits are typed, and the slash comes by itself. A year of four digits is shortened.
    static func date(_ typed: String) -> String {
        let digits = typed.filter { $0.isASCII && $0.isNumber }.prefix(8)
        return [digits.prefix(2),digits.dropFirst(2).prefix(2),digits.dropFirst(4)].filter { !$0.isEmpty }.joined(separator:"/")
    }
    static func expiration(_ typed: String) -> String {
        let digits = typed.filter { $0.isASCII && $0.isNumber }
        if digits.count == 6, digits.dropFirst(2).hasPrefix("20") { return digits.prefix(2)+"/"+digits.suffix(2) }
        return digits.count > 2 ? digits.prefix(2)+"/"+digits.dropFirst(2).prefix(2) : digits
    }
}

// One value on an item's page.
struct Line: Identifiable, Equatable, Sendable {
    let field: Field, title: String, value: String
    var id: Field { field }
    var spoken: String { field.isSecret ? CardWords.spoken(value) : value }
}

extension Item {
    var shownTitle: String { [title,self[.insurer],self[.organization]].map(CardWords.edges).first { !$0.isEmpty } ?? (newer ? "Untitled" : kind.title) }
    // "09/28" is good until the end of that month, "11/30/2026" until the end of that day.
    func hasExpired(_ today: Date = Date()) -> Bool {
        let parts = self[.expires].split(separator:"/").compactMap { Int($0) }, now = Calendar.current.dateComponents([.year,.month,.day],from:today)
        guard let y = now.year, let m = now.month, let d = now.day else { return false }
        if parts.count == 2 { return (2000+parts[1] % 100,parts[0]) < (y,m) }
        return parts.count == 3 && (parts[2],parts[0],parts[1]) < (y,m,d)
    }
    var hasExpired: Bool { hasExpired() }
    // Found by its title, kind, names, notes and the end of a card or account number. Never by a number that is covered,
    // a PIN or a Social Security number.
    func matches(_ query: String) -> Bool {
        let query = CardWords.edges(query)
        if query.isEmpty { return true }
        let words = [shownTitle,title,newer ? "" : kind.title]+([.name,.insurer,.organization,.authority,.country,.state,.plan,.notes,.text,.accountType,.plate,.year] as [Field]).map { self[$0] }
        return words.contains { $0.localizedStandardContains(query) } || ending == query
    }
    subscript(_ field: Field) -> String { fields[field] ?? "" }
    // The values in the order they are asked for at a counter. An empty one takes no room.
    var lines: [Line] {
        let first: [Field] = [.number,.expires,.code,.code2,.pin,.name,.phone,.notes]
        return (first+Field.allCases.filter { !first.contains($0) }).compactMap { field in
            let value = CardWords.edges(self[field])
            return value.isEmpty ? nil : Line(field:field,title:title(field),value:value)
        }
    }
    // A document names its number, because covered it is nothing but dots.
    func title(_ field: Field) -> String {
        switch (kind,field) {
        case (.passport,.number): return "Passport number"
        case (.license,.number): return "License number"
        case (.insurance,.number), (.membership,.number): return "Member number"
        case (.otherID,.number): return "ID number"
        case (.card,_): return CardWords.title(field,number:self[.number])
        case (.bank,.number): return "Account number"
        case (.bank,.name): return "Account holder"
        case (.bank,.address): return "Bank address"
        case (.bank,.phone): return "Bank phone"
        case (.bank,.routing) where sameRouting: return "Routing (direct deposit and wires)"
        case (.vehicle,.name): return "Owner"
        case (.vehicle,.expires): return "Expires"
        case (_,.name): return "Name"
        case (_,.phone): return "Phone"
        default: return CardWords.title(field)
        }
    }
    // One routing number for direct deposit and wires is said once.
    var sameRouting: Bool { let a = CardWords.compact(self[.routing]); return !a.isEmpty && a == CardWords.compact(self[.wireRouting]) }
    // The last four characters of a long number, as on a receipt. A short one would be half given away.
    var ending: String? {
        let number = CardWords.compact(self[.number])
        switch kind {
        case .card: return number.count >= 12 && number.allSatisfy(\.isNumber) ? String(number.suffix(4)) : nil
        case .bank: return number.count >= 8 && number.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isLetter) }) ? String(number.suffix(4)) : nil
        default: return nil
        }
    }
    // The dashes of a card go as well. In any other number they may belong to it. A PIN is never copied, and a
    // Social Security number only its digits, as forms want it.
    func clipboard(_ field: Field) -> String {
        if field == .pin { return "" }
        if field == .ssn { return self[.ssn].filter { $0.isASCII && $0.isNumber } }
        if kind == .card, field.isSecret { return CardWords.compact(self[field]) }
        return field.copiesWithoutSpaces ? CardWords.withoutSpaces(self[field]) : CardWords.edges(self[field])
    }
    // What a phone dials: only a number that is only digits and the usual marks between them. With a word in it
    // ("ext 5", "1-800-FLOWERS") a part would be dropped and somebody else called, so then it can only be copied.
    var dial: URL? {
        let text = CardWords.edges(self[.phone]), digits = text.filter { $0.isASCII && $0.isNumber }
        guard (7...15).contains(digits.count), text.allSatisfy({ $0.isASCII && ($0.isNumber || " -.()+\u{00A0}".contains($0)) }), !text.dropFirst().contains("+") else { return nil }
        return URL(string:(text.hasPrefix("+") ? "tel:+" : "tel:")+digits)
    }
}

// Turning and cutting a picture before it is saved. Everything stays in memory.
struct PictureEdit: Equatable, Sendable {
    enum Corner: CaseIterable, Sendable { case topLeft, topRight, bottomLeft, bottomRight }
    static let whole = CGRect(x:0,y:0,width:1,height:1), least: CGFloat = 0.12
    private(set) var turns = 0                      // quarter turns to the right
    private(set) var crop = PictureEdit.whole       // in the turned picture, from its top left corner
    var isPlain: Bool { turns == 0 && crop == Self.whole }

    mutating func turn(right: Bool) {
        turns = (turns+(right ? 1 : 3)) % 4
        crop = Self.turned(crop,right:right)
    }
    mutating func move(_ corner: Corner,to point: CGPoint) {
        var (x0,y0,x1,y1) = (crop.minX,crop.minY,crop.maxX,crop.maxY)
        if corner == .topLeft || corner == .bottomLeft { x0 = min(max(0,point.x),x1-Self.least) } else { x1 = max(min(1,point.x),x0+Self.least) }
        if corner == .topLeft || corner == .topRight { y0 = min(max(0,point.y),y1-Self.least) } else { y1 = max(min(1,point.y),y0+Self.least) }
        crop = CGRect(x:x0,y:y0,width:x1-x0,height:y1-y0)
    }
    mutating func slide(to origin: CGPoint) {
        crop.origin = CGPoint(x:min(max(0,origin.x),1-crop.width),y:min(max(0,origin.y),1-crop.height))
    }
    mutating func useWhole() { crop = Self.whole }
    private static func turned(_ r: CGRect,right: Bool) -> CGRect {
        right ? CGRect(x:1-r.maxY,y:r.minX,width:r.height,height:r.width) : CGRect(x:r.minY,y:1-r.maxX,width:r.height,height:r.width)
    }

    struct Unreadable: LocalizedError { var errorDescription: String? { "This picture cannot be read. Try another one." } }
    // The picture as somebody sees it, with the turn of the camera already applied.
    static func upright(_ data: Data,longest: Int) throws -> CGImage {
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                                       kCGImageSourceThumbnailMaxPixelSize:longest,kCGImageSourceShouldCacheImmediately:true]
        guard let source = CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { throw Unreadable() }
        return image
    }
    // The same, turned to the right so many quarters, for a card that lies on its side.
    static func upright(_ data: Data,longest: Int,turns: Int) throws -> CGImage {
        let image = try upright(data,longest:longest)
        return turns % 4 == 0 ? image : try turned(image,turns)
    }
    private static func turned(_ image: CGImage,_ turns: Int) throws -> CGImage {
        let sideways = turns % 2 == 1, width = sideways ? image.height : image.width, height = sideways ? image.width : image.height
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:space,
                                  bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Unreadable() }
        ctx.setFillColor(CGColor(red:1,green:1,blue:1,alpha:1))
        ctx.fill(CGRect(x:0,y:0,width:width,height:height))
        ctx.translateBy(x:CGFloat(width)/2,y:CGFloat(height)/2)
        ctx.rotate(by:CGFloat(turns) * -.pi/2)
        ctx.draw(image,in:CGRect(x:-CGFloat(image.width)/2,y:-CGFloat(image.height)/2,width:CGFloat(image.width),height:CGFloat(image.height)))
        guard let done = ctx.makeImage() else { throw Unreadable() }
        return done
    }
    // A strip of the picture around some print, as a picture of its own: the rest is not kept.
    static func strip(_ image: CGImage,around box: CGRect) throws -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height), line = box.height*h
        let place = CGRect(x:box.minX*w,y:box.minY*h,width:box.width*w,height:line).insetBy(dx:-min(line*0.45,w*0.05),dy:-min(line*0.28,h*0.05))
            .intersection(CGRect(x:0,y:0,width:w,height:h)).integral
        guard place.width >= 1, place.height >= 1, let cut = image.cropping(to:place) else { throw Unreadable() }
        return try turned(cut,0)
    }
    static func jpeg(_ image: CGImage,quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil) else { throw Unreadable() }
        CGImageDestinationAddImage(target,image,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Unreadable() }
        return data as Data
    }
    // 6000 pixels keep the small print of a cut out card, and a huge picture still fits in memory.
    func applied(to data: Data) throws -> Data {
        if isPlain { return data }
        let image = try Self.upright(data,longest:6000)
        var place = crop
        for _ in 0..<turns { place = Self.turned(place,right:false) }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let pixels = CGRect(x:place.minX*w,y:place.minY*h,width:place.width*w,height:place.height*h).integral
        guard let cut = image.cropping(to:pixels) else { throw Unreadable() }
        return try Self.jpeg(Self.turned(cut,turns),quality:0.95)
    }
}

// A card that is being added or changed. It is the one thing that outlives a lock,
// hidden behind the lock screen, so a look in another app costs no typing.
@MainActor @Observable final class CardForm: Identifiable {
    struct Shot: Identifiable, Equatable {
        enum Source: Equatable { case saved(PhotoInfo), new(CleanPicture), file(NewPhoto) }      // file: a new one, kept as it came
        var id = UUID()
        var side: Side, source: Source
        var taken: CleanPicture? = nil  // the new picture as it was before it was cleaned, until Save
        var removed = false             // a saved one, until Save
        var isSaved: Bool { if case .saved = source { return true } else { return false } }
        // What only a picture has: a side, a reading, the camera and the cutting. A file has none of them.
        var isPicture: Bool { switch source { case .saved(let info): return info.isPicture; case .new: return true; case .file: return false } }
        var file: FileInfo? { switch source { case .saved(let info): return info.file; case .file(let new): return new.file; case .new: return nil } }
        var isNewer: Bool { if case .saved(let info) = source { return info.newer } else { return false } }
    }
    // A picture that is being turned and cut.
    struct Cutting: Equatable {
        var data: Data
        var edit = PictureEdit(), side: Side
        var replaces: UUID? = nil
        var taken: CleanPicture? = nil      // as it was before it was cleaned
        var isNew = false                   // straight from the camera, also in the place of another one
        private(set) var cleaned: Data? = nil
        var asTaken: Bool { cleaned != nil }
        // From the cleaned picture to the one that was taken, and back.
        mutating func swap() {
            if let clean = cleaned { data = clean; cleaned = nil } else if let taken = taken { cleaned = data; data = taken.jpeg }
            edit = PictureEdit()
        }
    }
    nonisolated let id = UUID()
    let isNew: Bool
    private(set) var picksKind = false          // a new one starts with the question what it is
    private var start: Item
    private let startShots: [Shot]
    var item: Item { didSet { noticed(oldValue) } }
    var shots: [Shot] { didSet { forget() } }
    var cutting: Cutting? { didSet { if cutting != nil { open = nil } } }
    var scan: Scan?                             // the camera is in front
    // The one number or code in view, because somebody types it or pressed Show. Every other one that
    // is filled in is covered, also in a new card.
    var open: Field?
    func hides(_ field: Field) -> Bool { field.isSecret && open != field && !self[field].isEmpty }
    var wantsSecondCode = false
    fileprivate(set) var saving = false
    fileprivate(set) var reading = false        // a picture is on its way into the form
    fileprivate var coming = 0                  // and so many from the camera wait for it
    fileprivate var loading = 0                 // and so many are still being read: from Photos, Files, the clipboard or a drop
    var problem: String?

    // What was read from the pictures. A value stays marked until the person has compared it or changed it.
    private(set) var unchecked: Set<Spot> = []
    private var theirs: Set<Spot> = []          // what the person typed, emptied or confirmed. Nothing is ever read over it
    private var readings: [UUID:CardReading] = [:]
    private var looks: [UUID:Task<Void,Never>] = [:]        // the pictures that are being read
    private var filling = false
    var typing: Spot? { didSet { if typing != oldValue { fill() } } }       // nothing appears under somebody's fingers
    enum Checking: Equatable { case look, save }
    var checking: Checking? { didSet { if checking != nil { open = nil } } }        // the page that compares is in front
    var waitsToSave = false                     // Save was touched before the reading was done
    var asksNext = false                        // pictures came from the camera, so what was read in them is asked by itself

    init(_ item: Item? = nil,kind: Kind = .card,asks: Bool = false) {
        isNew = item == nil
        picksKind = asks
        let first = item ?? Item(kind:kind)
        startShots = first.photos.map { Shot(id:$0.id,side:$0.side,source:.saved($0)) }
        start = first; self.item = first
        shots = startShots
    }
    func pick(_ kind: Kind) {
        guard picksKind else { return }
        filling = true; defer { filling = false }
        start.kind = kind; item.kind = kind; picksKind = false
    }
    // What can be filled in: the title, where this kind has one or somebody gave it one, and the fields.
    var spots: [Spot] {
        (item.kind.hasTitle || !start.title.isEmpty ? [.title] : [])+item.kind.fields.filter { $0 != .code2 || showsSecondCode }.map(Spot.field)
    }
    // An unusual number can be saved, and it is said. Not while somebody is still typing it.
    var numberDoubt: String? {
        let number = CardWords.compact(self[.number])
        guard item.kind == .card, typing != .field(.number), number.count >= 12, number.allSatisfy(\.isNumber), !CardText.fits(number) else { return nil }
        return "The last digit does not fit the others. Please compare the number."
    }
    var sawMisfit: Bool { !isLooking && best.misfit && self[.number].isEmpty }
    var isLooking: Bool { !looks.isEmpty }
    // Read, and it gave nothing for this card.
    var foundNothing: Bool { !isLooking && !readings.isEmpty && best.isEmpty }
    // Pictures nobody has read yet, as after a lock, or in a card that was saved before. Only worth a button while something is missing.
    var unread: [Shot] { shots.filter { !$0.removed && $0.isPicture && readings[$0.id] == nil && looks[$0.id] == nil } }
    var mayRead: Bool {
        let wanted: [Spot]
        switch item.kind {
        case .note, .socialSecurity: return false      // a Social Security card is not read: its number would stand in the form
        case .card: wanted = [.title,.field(.number),.field(.expires),.field(.name)]
        case .insurance, .membership: wanted = [.field(.number),.field(.name)]
        case .license, .passport, .otherID: wanted = [.field(.number),.field(.name),.field(.expires),.field(.born)]
        case .bank: wanted = [.field(.number),.field(.routing),.field(.iban)]
        case .vehicle: wanted = [.field(.vin),.field(.plate),.field(.expires)]
        }
        return !isLooking && !unread.isEmpty && wanted.contains { value($0).isEmpty && !theirs.contains($0) }
    }
    func value(_ spot: Spot) -> String { Self.value(spot,item) }
    private static func value(_ spot: Spot,_ item: Item) -> String { switch spot { case .title: return item.title; case .field(let field): return item[field] } }
    func title(_ spot: Spot) -> String { switch spot { case .title: return item.kind == .card ? "Card" : item.kind == .bank ? "Bank" : "Title"; case .field(let field): return title(field) } }
    private var best: CardReading { CardReading.combined(shots.filter { !$0.removed }.compactMap { readings[$0.id] }) }
    // A code belongs to its field by its length: American Express has four digits in front and three on the back.
    private func length(_ field: Field) -> Int { field == .code && isAmex ? 4 : 3 }
    // Where a value was read, to compare it.
    func place(_ spot: Spot) -> CardReading.Found? {
        if case .field(let field) = spot, field == .code || field == .code2 { return best.codes[length(field)] }
        return best.found[spot]
    }
    // Whatever changes a value by another way than fill() comes from the person. Spaces and slashes come by themselves.
    private func noticed(_ old: Item) {
        guard !filling else { return }
        for spot in Spot.read {
            let a = Self.value(spot,old).filter { !" -/".contains($0) }, b = value(spot).filter { !" -/".contains($0) }
            if a != b { theirs.insert(spot); unchecked.remove(spot) }
        }
        if old.kind == .card, CardWords.isAmex(old[.number]) != isAmex { fill() }      // its codes are in other fields
    }
    private func fill() {
        let best = best
        filling = true
        defer { filling = false }
        for spot in Spot.read where !theirs.contains(spot) && typing != spot && (value(spot).isEmpty || unchecked.contains(spot)) {
            var value = best.found[spot]?.value ?? ""
            if case .field(let field) = spot, field == .code || field == .code2 { value = field == .code2 && !isAmex ? "" : best.codes[length(field)]?.value ?? "" }
            if value != self.value(spot) { if case .field(let field) = spot { self[field] = value } else { item.title = value } }
            if value.isEmpty { unchecked.remove(spot) } else { unchecked.insert(spot) }
        }
        if unchecked.isEmpty { checking = nil }
    }
    // A picture that was taken away or changed takes along what nobody has confirmed.
    private func forget() {
        let here = Set(shots.filter { !$0.removed }.map(\.id)), gone = Set(readings.keys).union(looks.keys).subtracting(here)
        guard !gone.isEmpty else { return }
        forget(gone)
    }
    fileprivate func forget(_ gone: Set<UUID>) {
        for id in gone { looks.removeValue(forKey:id)?.cancel(); readings[id] = nil }
        fill()
    }
    fileprivate func look(_ shot: UUID,_ work: Task<Void,Never>) { looks.removeValue(forKey:shot)?.cancel(); looks[shot] = work }
    fileprivate func took(_ reading: CardReading?,from shot: UUID) {
        looks[shot] = nil
        if var reading = reading {
            for spot in reading.found.keys { reading.found[spot]?.shot = shot }
            for length in reading.codes.keys { reading.codes[length]?.shot = shot }
            for i in reading.printed.indices { reading.printed[i].shot = shot }
            readings[shot] = reading
        }                       // one that was stopped is not "nothing found": it can be read again
        fill()
    }
    // Only what was in view together with its picture.
    func confirm(_ spots: Set<Spot>) {
        let spots = spots.intersection(unchecked)
        theirs.formUnion(spots); unchecked.subtract(spots)
        if unchecked.isEmpty { checking = nil }
    }
    // What is being read is dropped, at a lock and when the form closes.
    fileprivate func stopLooking() {
        for work in looks.values { work.cancel() }
        looks = [:]; waitsToSave = false; checking = nil; asksNext = false
    }
    var busy: Bool { saving || reading || coming > 0 }
    var hasWork: Bool { item != start || shots != startShots || cutting != nil || reading || coming > 0 || loading > 0 }
    // At a lock: what has not arrived yet is dropped, whatever it still waits for. The form says so after the unlock, and what is
    // in it stays. Not when only a cut was under way: the cutting screen is still there, with its picture. true: something was dropped.
    static let dropped = "A picture or file did not arrive, because TouchSafe locked. Please add it again."
    fileprivate func dropComing() -> Bool {
        let lost = loading > 0 || coming > 0 || reading && cutting == nil
        (loading,coming,reading) = (0,0,false)
        if lost { problem = Self.dropped }
        return lost
    }
    var isAmex: Bool { item.kind == .card && CardWords.isAmex(item[.number]) }
    // What was typed stays in view, also when the number turns out to be of another kind.
    var showsSecondCode: Bool { isAmex || wantsSecondCode || !item[.code2].isEmpty }
    func title(_ field: Field) -> String { item.title(field) }
    subscript(_ field: Field) -> String {
        get { item[field] }
        set { item.fields[field] = newValue.isEmpty ? nil : newValue }
    }
    var front: Shot? { shots.first { $0.side == .front && !$0.removed && $0.isPicture } }
    var nextSide: Side {
        let taken = shots.filter { !$0.removed && $0.isPicture }.map(\.side)
        return !taken.contains(.front) ? .front : !taken.contains(.back) ? .back : .other
    }
    var kept: Item {
        var kept = item
        kept.title = CardWords.edges(item.title)
        kept.fields = [:]
        for (field,value) in item.fields {
            let tidy = field == .ssn ? CardWords.ssn(value) : kept.kind == .card && field.isSecret ? CardWords.compact(value) : CardWords.edges(value)
            if !tidy.isEmpty { kept.fields[field] = tidy }
        }
        kept.photos = shots.compactMap { shot in
            guard case .saved(var info) = shot.source, !shot.removed else { return nil }
            info.side = shot.side
            return info
        }
        return kept
    }
    var added: [NewPhoto] {
        shots.compactMap { shot in
            switch shot.source {
            case .new(let picture): return NewPhoto(picture:picture,side:shot.side)
            case .file(let file): return file
            case .saved: return nil
            }
        }
    }
    var isEmpty: Bool { let kept = kept; return kept.title.isEmpty && kept.fields.isEmpty && kept.photos.isEmpty && added.isEmpty }
}

enum Haptic: Sendable { case done, warning }
enum Reach: Sendable { case thisDevice, nearbyDevices }

// The few things only the device can do, so the model can be tested without one.
struct PhoneActions: Sendable {
    var copy: @MainActor @Sendable (String,Reach) -> Void = { _,_ in }      // gone after 30 seconds
    var copyPicture: @MainActor @Sendable (Data) -> Void = { _ in }         // a JPEG, for nearby devices too, gone after 30 seconds
    var feel: @MainActor @Sendable (Haptic) -> Void = { _ in }
    // Asks the system for time to finish. Call the result when done.
    var keepRunning: @MainActor @Sendable (String) -> @MainActor @Sendable () -> Void = { _ in {} }
    var scratch: @MainActor @Sendable () -> URL = { FileManager.default.temporaryDirectory }      // for a file until it is handed over
    var openSettings: @MainActor @Sendable () -> Void = {}
    var eraseLeftovers: @MainActor @Sendable () -> Void = {}                // what the system left in the temporary folder
    var camera: @MainActor @Sendable () -> (any ScanCamera)? = { nil }      // a new one for each visit
    var mayUseCamera: @MainActor @Sendable () async -> Bool = { false }     // asks the first time
}

struct Notice: Identifiable, Equatable, Sendable {
    let id = UUID()
    let title: String, text: String
    var opensSettings = false
}
struct Banner: Equatable, Sendable {
    let id = UUID()
    let text: String
}

// One opening of the vault, from the unlock to the lock, and the session of it. A step that waits takes it before the wait and
// works with its session. What it read is shown only while the same opening goes on, see AppModel.show and still.
struct Here: Sendable {
    let session: any VaultSession
    fileprivate let visit: Int
}
// What puts something into the Trash of the screens. Only AppModel.show has it, so nothing gets there without naming its visit.
struct ShowKey { fileprivate init() {} }

// One panel of the system: for choosing or saving a picture or a file, or for handing one over. It is not the app's own, so it
// can answer after a lock, even in the next opening. Every answer comes in through `answer`, which uses it only in the opening
// the panel was asked for in. Later ones read, write, open and close nothing. A page of SwiftUI keeps one (App/SystemPanels.swift).
struct SystemPanel {
    var open = false
    private(set) var number = 0     // goes up with every opening, so that each is one of its own
    private var visit: Int?         // the number alone: a panel can stay for good, and must not keep the opened vault with it
    init() {}
    @MainActor init(_ model: AppModel) { show(model) }
    @MainActor mutating func show(_ model: AppModel) { visit = model.isOpen ? model.visit : nil; open = visit != nil; if open { number += 1 } }
    @MainActor @discardableResult func answer(_ model: AppModel,_ use: () -> Void) -> Bool {
        guard let visit, model.isOpen, model.visit == visit else { return false }
        use()
        return true
    }
}

// What the screens show and do. Every wait here can be crossed by a lock, so
// each one remembers its visit and drops what arrives for an older one.
@MainActor @Observable final class AppModel {
    enum Phase: Equatable { case starting, welcome(LockProblem?), locked(LockProblem?), opening(first: Bool), open }
    struct Copied: Equatable { let item: UUID, field: Field }
    struct Viewing: Identifiable, Equatable { let item: UUID; var photo: UUID; var id: UUID { item } }
    private(set) var phase = Phase.starting
    private(set) var covered = true
    private(set) var items: [Item] = []             // empty unless open
    private(set) var copied: Copied?                // shows a check mark on that button for a moment
    private(set) var banner: Banner?
    // The one item whose number and codes are in view. Only Show sets it. Whatever else comes in
    // front or goes away covers them again, so nothing can bring them back by itself.
    private(set) var uncovered: UUID?
    // The one PIN or Social Security number in view, after Face ID or Touch ID, and the seconds it has left. See Protected.swift.
    var revealed: Revealed?
    @ObservationIgnored var reveals = 0             // goes up with each, so an older clock stops
    var path: [UUID] = [] { didSet { coverAll(); if !path.isEmpty { bin.offer = nil } } }     // item pages, by ID
    var form: CardForm? { didSet { coverAll(); if form != nil { bin.offer = nil }; if oldValue !== form { oldValue?.stopLooking() } } }
    var viewing: Viewing? { didSet { coverAll() } }            // the picture that fills the screen
    var sharing: Sharing? {
        didSet {
            if sharing != nil { shareRequest += 1 }
            coverAll()
            if case .sheet = oldValue { phone.eraseLeftovers() }
            if case .file(let copy) = oldValue, sharing != oldValue { FileCopies.erase(copy) }
        }
    }
    // Goes up with every request to share, so that each is one of its own. A page that is drawn late never sees that `sharing` was
    // nil in between, and would take the next picture for the one before.
    private(set) var shareRequest = 0
    // The file in Apple's viewer. Its decrypted copy goes as soon as it is closed or another takes its place.
    var opened: OpenedFile? { didSet { if oldValue != opened { FileCopies.erase(oldValue); coverAll() } } }
    @ObservationIgnored private var opening = false         // a file is being decrypted for the viewer or the share sheet
    // The settings are in front, People with them. Closing them, also by the lock, forgets what their pages held.
    var settings = false { didSet { coverAll(); if oldValue, !settings { endSteps(); forgetSettings() } else if !settings, people.page == .people { endPeople() } } }
    let bin = TrashBin()                                            // the Trash, see TrashModel.swift
    let desk = CloudDesk()                                          // iCloud, see CloudModel.swift
    let backup = BackupDesk()                                       // export and import, see BackupModel.swift
    let choice = ChoiceDesk()                                       // what to keep after changes made apart, see ChoiceModel.swift
    let pin = PinDesk()                                             // the Access PIN, see PinModel.swift
    let people = PeopleDesk()                                       // sharing with a person, see PeopleModel.swift
    var look = Remembered.look { didSet { Remembered.look = look } }
    var notice: Notice?
    @ObservationIgnored let previews = Previews()
    @ObservationIgnored let services: Services
    @ObservationIgnored let phone: PhoneActions
    @ObservationIgnored var now: () -> Date = { Date() }    // tests set their own clock
    // Face ID's sheet sends the app to inactive while it asks, and the system names no order: the answer may come before
    // the app is in front again, up to seconds before it, or before the app even hears that the sheet is up. See Protected.swift.
    @ObservationIgnored var sheetPatience: Duration = .seconds(10)     // how long a yes waits for the app to be in front again
    @ObservationIgnored private var sheetGrace: ContinuousClock.Instant?    // until then a cover is the sheet of the last yes
    @ObservationIgnored private var policy = LockPolicy()
    @ObservationIgnored private(set) var session: (any VaultSession)?
    @ObservationIgnored private(set) var visit = 0          // goes up at every lock
    // The opening that goes on now. nil while locked.
    var here: Here? { session.map { Here(session:$0,visit:visit) } }
    func holds(_ here: Here) -> Bool { session != nil && here.visit == visit }
    // For a step that waited: goes on only in the opening it began in. What it saved by then stays saved.
    func still(_ here: Here) throws { if !holds(here) { throw LockProblem.canceled } }
    // A wait that changes nothing: for Face ID or Touch ID, or for iCloud. A lock cancels it, so that the opened vault, and what
    // the step holds in the clear, goes with the lock and not when somebody answers. What changes something is never in here.
    @ObservationIgnored private var waits: [UUID:@Sendable () -> Void] = [:]
    func untilLock<T: Sendable>(_ wait: @escaping @Sendable () async throws -> T) async throws -> T {
        let id = UUID(), task = Task { try await wait() }
        waits[id] = { task.cancel() }
        defer { waits[id] = nil }
        return try await task.value
    }
    // Face ID or Touch ID, for a step while the vault is open.
    func ask(_ reason: Ask) async throws {
        let vault = services.vault
        try await untilLock { try await vault.confirm(reason.text) }
    }
    @ObservationIgnored private(set) var entered = Date.distantPast      // when Face ID, Touch ID or a key last opened it. That is use, too
    @ObservationIgnored fileprivate(set) var lists = 0      // goes up with every list that is shown
    @ObservationIgnored private var asksAtStart = false     // the app came to the front before start() ran
    @ObservationIgnored private var gate: (any VaultGate)?  // the vault is open behind it, after the enrolled faces changed
    @ObservationIgnored private var copies = 0
    @ObservationIgnored private(set) var stepPass = StepPass()     // of the page of Settings in front now, see StepPass
    @ObservationIgnored var menuOpen = false                // the Mac's share menu is open, see Mac/SendOut.swift
    @ObservationIgnored var asking = 0                      // Face ID or Touch ID questions of confirm still open, see stepRuns
    // A file another app handed over is read within this many seconds, or given up: an iCloud Drive file that cannot
    // download never ends its read. Tests set a shorter wait and a read of their own. See receive.
    @ObservationIgnored var readWait = 12.0
    @ObservationIgnored var readFile: @Sendable (URL) throws -> Data = { try ShareFile.read($0) }
    // Cards the Mac's share menu is still sending after a click-away closed their page, until the sending is over or their
    // 5 minutes are. See clickedAway, sendingOver and sendOut.
    @ObservationIgnored private(set) var keptUntilSent: Set<URL> = []
    // Told before a share or a card on its way out is erased here, whatever the reason. The Mac closes a save panel that is
    // still open for it (Mac/SaveFile.swift), so a late answer saves nothing.
    @ObservationIgnored var fileErased: @MainActor (URL) -> Void = { _ in }
    @ObservationIgnored var locked: @MainActor () -> Void = {}      // at every lock, whatever its reason. The Mac forgets the search and more, see Desk.locked

    init(_ services: Services,phone: PhoneActions = PhoneActions()) {
        self.services = services
        self.phone = phone
        people.pageChanged = { [weak self] in self?.settleOpening() }
        desk.pageChanged = { [weak self] in self?.endSteps() }
    }
    var isOpen: Bool { phase == .open }
    var showsLock: Bool { !isOpen }
    private(set) var recorded = false               // the screen is recorded, mirrored or shown elsewhere
    var showsCover: Bool { showsLock || covered || recorded }
    private(set) var opensFile = false              // a file is being read or opened: a plain screen is in front of the list, see settleOpening
    // The cover says why, and only then: in the app switcher and behind the lock screen nobody needs the words.
    var tellsRecording: Bool { recorded && !showsLock && !covered }
    var unlockName: String { services.vault.unlockName }
    func item(_ id: UUID) -> Item? { items.first { $0.id == id } ?? bin.trash[id]?.item }

    // App life. Called by the app and its cover only.

    // The one place that erases every copy made for a moment, at the start, at every unlock and at every lock: a file
    // decrypted for Apple's viewer or the share sheet, a picture handed to the share sheet, a share or a card on its way
    // out, what the system left in the temporary folder, and on iOS the Inbox where a share or a card that came is put.
    func eraseCopies() {
        phone.eraseLeftovers()
        Leftovers.eraseCopies(in:phone.scratch())
    }
    func start() async {
        guard phase == .starting else { return }
        eraseCopies()                   // also after the app was ended in the middle
        if Remembered.copyRuns { (Remembered.copyCut,Remembered.copyRuns) = (true,false) }
        Remembered.eraseCopyFolders()
        phase = closed
        if asksAtStart { asksAtStart = false; await unlock() }
    }
    func moved(to scene: AppScene) {
        let step = policy.moved(to:scene,isOpen:isOpen,now:now())
        covered = policy.covered
        coverChanged()
        follow(step)
        if !covered { takeWaitingFile() }
    }
    // The cover has cleared (the scene is active again after Face ID): a card or share that waited is taken now, so its page
    // or the reading screen is the first thing in front. Safe to call at any time: it does nothing when no file waits, when
    // one is being taken, or when a page is up (that page's closing takes the next file).
    func takeWaitingFile() {
        guard isOpen, !covered, !people.handling, people.page == nil, !people.inbox.isEmpty else { return }
        Task { await takeIncoming() }
    }
    // A plain screen ("Opening the file securely…") stands in front of the list from the unlock until the page of a file
    // that is being read or opened is up, so the list never sits there waiting. Nothing about the file shows before the unlock.
    // Not while a page with work keeps the file waiting (holdsWork, which says so), nor where sharing cannot work: there the
    // file ends in a plain notice (takeIncoming).
    func settleOpening() {
        let now = isOpen && people.page == nil && canShare && !holdsWork && (people.reading > 0 || people.handling || !people.inbox.isEmpty)
        if now != opensFile { opensFile = now }
    }
    // Told by the system when a recording, mirroring or AirPlay begins and ends. What was open stays open below the cover.
    func recorded(_ now: Bool) {
        guard recorded != now else { return }
        recorded = now
        // The Recovery Key and a File Password that was shown stay covered after it ends: nobody has to remember to cover them.
        if now { hideRecoveryKey(); backup.shown = false }
        coverChanged()
    }
    private func coverChanged() {
        let hidden = covered || recorded
        form?.scan?.cover(hidden)
        // The sheet of a question that was just answered can come after its answer. It hides what the yes showed and
        // leaves it, as the cover of the question itself does. Any other cover, a recording and a lock take it away.
        if hidden { if recorded || !sheetOwnsCover { coverAll(); form?.open = nil; form?.checking = nil } }
        else if let form = form { askNext(form) }
    }
    private var sheetOwnsCover: Bool { sheetGrace.map { ContinuousClock.now < $0 } ?? false }
    // After a yes of Face ID or Touch ID: waits while the question's sheet keeps the app inactive, for as long as
    // sheetPatience, because iPhones with the Dynamic Island bring the app back 2.5 seconds after the answer on average
    // since iOS 18.4. A cover that comes within a second after is the same sheet's. false: locked, recorded, or still not
    // in front, and then nothing that was asked for is done.
    func inFront(after turn: Int) async -> Bool {
        let end = ContinuousClock.now+sheetPatience
        while covered, turn == visit, ContinuousClock.now < end { try? await Task.sleep(for:.milliseconds(50)) }
        guard turn == visit, isOpen, !showsCover else { return false }
        sheetGrace = ContinuousClock.now.advanced(by:.seconds(1))
        return true
    }
    func touched() { policy.touched(now()) }
    // Every few seconds while in front. A step at work is use, never idleness.
    func tick() { if !covered { if stepRuns { touched() }; follow(policy.check(now(),isOpen:isOpen || asksBackupPassword)); watchCloud(); tickPin(); if !people.inbox.isEmpty { Task { await takeIncoming() } } } }
    private func follow(_ step: LockPolicy.Step) {
        switch step {
        case .nothing: break
        case .lock: asksAtStart = false; lock()
        case .unlock: if phase == .starting { asksAtStart = true } else { Task { await unlock() } }
        }
    }
    private var closed: Phase { services.vault.exists ? .locked(nil) : .welcome(nil) }
    // After the vault went away behind a closed door, as after a removed device erased itself.
    func refreshClosed() { switch phase { case .locked, .welcome: phase = closed; default: break } }

    // The lock screen: what went wrong, and the one button that helps.
    var problem: LockProblem? {
        switch phase { case .welcome(let p), .locked(let p): return p; default: return nil }
    }
    var isFirst: Bool {
        switch phase { case .welcome, .opening(first:true): return true; default: return false }
    }
    var step: LockStep {
        switch phase {
        case .welcome(nil), .welcome(.canceled), .opening(first:true): return .start
        default: return problem?.step(unlockName) ?? .unlock
        }
    }
    var mayStartAgain: Bool { if case .locked(let p?) = phase { return p.mayStartAgain } else { return false } }
    var problemWords: (title: String,text: String)? {
        if case .welcome(.notNow) = phase { return ("TouchSafe could not be set up","Nothing was saved. Try again.") }
        if case .welcome(nil) = phase, Remembered.removedHere { return ("This \(Device.name) was removed","It was removed from TouchSafe on another device, so everything TouchSafe kept here was erased. Set it up as new, and connect it to iCloud again to get your items back.") }
        if problem == .newFace, offersPin, let words = problem?.words(unlockName) { return (words.title,"Enter your Recovery Key or your Access PIN once. Then \(unlockName) opens your items again.") }
        return problem?.words(unlockName)
    }
    func takeStep() async {
        switch step {
        case .start: await enter(first:true)
        case .unlock, .again: await isFirst ? enter(first:true) : unlock()
        case .passcode: await clearLockout()
        case .settings: phone.openSettings()        // coming back asks again by itself
        }
    }
    func unlock() async { if case .locked = phase { await enter(first:false) } }
    private func enter(first: Bool) async {
        phase = .opening(first:first)
        let turn = visit, made = first && !services.vault.exists
        do {
            let opened = try await services.vault.open((first ? Ask.setUp : Ask.open).text)
            await use(opened,turn,made:made)
        } catch let changed as FaceChanged {
            if turn == visit { behind(changed); await refreshPin() }
        } catch {
            guard turn == visit else { return }
            let problem = error as? LockProblem ?? .notNow
            phase = first && !services.vault.exists ? .welcome(problem) : .locked(problem)
            await refreshPin()
        }
    }
    private func use(_ opened: any VaultSession,_ turn: Int,made: Bool = false) async {
        let list = await opened.items(), trash = await opened.trash()
        guard turn == visit else { return }
        eraseCopies()               // and what arrived late, after the lock
        session = opened
        guard let here, show(list,trash,readIn:here) else { return }
        phase = .open
        entered = now()
        settleOpening()         // in the same update as the unlock: the list never shows before the page of a file that is coming
        pin.opened()
        policy.touched(now())
        if Remembered.copyCut, !opensFile {
            Remembered.copyCut = false          // only now: the app can end again before anybody has unlocked it
            notice = Notice(title:"Your last file may not be saved",text:"TouchSafe closed while it was saving a file for you. Look for the file, and save it again if it is not there.")
        }
        if made { Remembered.removedHere = false; offerPin() }      // once, when the vault is made, and before iCloud is offered
        beginCloud()
        adoptShareKeys()
        if !people.inbox.isEmpty { Task { await takeIncoming() } }        // a card or a share that came while it was locked
    }
    // The Access PIN on the door, after Face ID or Touch ID did not open it, and in place of the Recovery Key after the faces changed.
    func open(pin typed: String) async {
        guard offersPin, !pin.busy else { return }
        let turn = visit
        (pin.busy,pin.problem) = (true,nil)
        defer { if turn == visit { pin.busy = false } }
        do {
            let opened = try await services.vault.open(pin:typed)
            if turn == visit { gate = nil }
            await use(opened,turn)
        } catch let changed as FaceChanged {
            if turn == visit { pin.entry = false; behind(changed) }
        } catch LockProblem.newFaceWaits(let minutes) {
            if turn == visit { pin.entry = false; phase = .locked(.newFaceWaits(minutes)) }
        } catch {
            guard turn == visit else { return }
            await refreshPin()
            pin.problem = (error as? PinProblem)?.words(unlockName) ?? (error as? LockProblem)?.words(unlockName)?.text ?? "Your items did not open. Nothing was changed. Try again."
            phone.feel(.warning)
        }
    }
    // The vault is open behind the door, and waits for the Recovery Key. Not for longer than three minutes without use, as when it is open.
    private func behind(_ changed: FaceChanged) { gate = changed.gate; phase = .locked(.newFace); entered = now(); policy.touched(now()) }
    var asksBackupPassword: Bool { phase == .locked(.newFace) && gate != nil }
    // The Recovery Key, once, after the enrolled faces changed. A wrong one can be repeated.
    func prove(_ password: String) async throws {
        guard let gate = gate else { throw LockProblem.canceled }
        let turn = visit, opened = try await gate.enter(password)
        guard turn == visit else { return }
        self.gate = nil
        await use(opened,turn)
    }
    private func clearLockout() async {
        let before = phase, turn = visit, first = isFirst
        phase = .opening(first:first)
        do {
            try await services.vault.clearLockout()
            if turn == visit { await enter(first:first) }
        } catch { if turn == visit { phase = before } }     // still true, and the button is still the way out
    }
    func startAgain() async {
        guard mayStartAgain else { return }
        let before = phase, turn = visit
        phase = .opening(first:false)
        do {
            try await services.vault.setAside()
            gate = nil
            path = []
            if form?.isNew == false { form = nil }      // it belongs to the old vault
            if !isOpen { phase = closed }
        } catch {
            guard turn == visit else { return }
            phase = before
            notice = Notice(title:"TouchSafe could not start again",text:error.localizedDescription)
        }
    }
    // What a step that waits for Face ID or Touch ID asked for is gone: the vault locked, Settings closed or its page changed.
    func endSteps() { stepPass.end(); stepPass = StepPass() }
    func lock() {
        endSteps()
        visit += 1
        for cancel in waits.values { cancel() }
        waits = [:]
        sheetGrace = nil
        gate = nil
        endCloud(session)
        session = nil
        items = []
        previews.clear()
        coverAll()
        form?.open = nil
        form?.stopLooking()
        if let form = form { keepPages(form) }      // pages that were said yes to stay, as a file in the form
        let dropped = form?.dropComing() == true    // after them, because a file that joins the form clears its words
        form?.scan?.end(); form?.scan = nil         // also drops the picture nobody has said yes to
        viewing = nil
        opened = nil
        sharing = nil
        copied = nil
        banner = nil
        notice = nil
        bin.clear()
        settings = false            // Settings closes with whatever its pages held (forgetSettings)
        backup.lock()
        pin.lock()
        endPeople()                 // a share that came in, its item in the clear, and the files on their way out
        // Nothing was changed in it, so it is only a copy of what has just been put away.
        if let open = form, !open.isNew, !open.hasWork, !open.saving, !dropped { form = nil }
        eraseCopies()
        if phase != .starting { phase = closed }
        opensFile = false
        locked()
    }

    // Settings, as decided on 2026-12-21. It opens only while the vault is open, so neither it nor its
    // pages ask Face ID or Touch ID; only the steps in Ask.settingsSteps do, each time. It closes at the lock (sleep, the
    // screen lock, the screen saver, three minutes without use, leaving the app on an iPhone or iPad), and its pages close
    // when another app stays in front of the Mac (clickedAway). Whatever they held goes with them: a shown or typed Recovery
    // Key, the File Password, a finished export or a file to import, a typed PIN, People with its card.

    // A step at work: a Face ID or Touch ID question, iCloud, a file being made or read, a file panel, the Mac's share menu, a
    // PIN being kept, a step of People. It is use, never idleness (tick, and the Mac's Watch), and a click-away waits for it.
    var stepRuns: Bool {
        asking > 0 || menuOpen || desk.working || desk.waiting || backup.isWorking || backup.confirming || backup.picking || pin.busy || people.working || people.picking
    }
    // Settings closed: its pages and what they held go. The Settings list is gone already.
    private func forgetSettings() {
        desk.question = nil
        hideRecoveryKey()
        backup.lock()
        if desk.page == .pin, !pin.offering { desk.page = nil }
        pin.problem = nil
        if people.page == .people { endPeople() }
        dropKeptUntilSent()
    }
    // Another app came to the front of the Mac and stayed there a second (Mac/Watch.swift), with no step at work: the page of
    // Settings in front closes with what it held, and the Settings list stays. A card the share menu is still sending stays
    // for Mail or Messages, which come to the front themselves, until the sending is over (sendingOver), its 5 minutes are
    // over (sendOut), Settings closes or the vault locks.
    func clickedAway() {
        guard isOpen, settings, !stepRuns else { return }
        if people.page == .people, let file = people.cardFile { keptUntilSent.insert(file); people.cardFile = nil }
        desk.closePage()
        pin.problem = nil
        backup.lock()
        if people.page == .people { endPeople() }
    }
    // The share menu says the sending of this file is over. true: it was a card kept for it, and is erased now.
    @discardableResult func sendingOver(_ url: URL) -> Bool {
        guard keptUntilSent.remove(url) != nil else { return false }
        erase(url)
        return true
    }
    func dropKeptUntilSent() {
        let files = keptUntilSent
        keptUntilSent = []
        for url in files { erase(url) }
    }

    // Items
    func copy(_ field: Field,of item: Item) {
        let text = item.clipboard(field)
        guard isOpen, !field.isProtected, !text.isEmpty else { return }       // a Social Security number has its own way, see Protected.swift
        phone.copy(text,.nearbyDevices)
        phone.feel(.done)
        say("Copied. Gone from the clipboard in 30 seconds.")
        let mine = Copied(item:item.id,field:field)
        copied = mine
        copies += 1
        let copy = copies
        Task {
            try? await Task.sleep(for:.seconds(2.5))
            if copy == copies { copied = nil }
        }
    }
    // A picture on the clipboard: it reaches nearby devices like a copied number, and is gone after 30 seconds. The iPhone puts it there again after the share sheet's Copy.
    func copyPicture(_ jpeg: Data) {
        guard isOpen else { return }
        phone.copyPicture(jpeg)
        say("Copied. Gone from the clipboard in 30 seconds.")
    }
    // Not behind the question of Share: a touch that comes too early would open the picture there.
    // A file opens in Apple's viewer, and one of a newer kind does not open here. The pictures and files of a Social
    // Security card only while it is unveiled, after Face ID or Touch ID.
    func view(_ photo: UUID,of item: UUID) {
        guard isOpen, sharing == nil, bin.question == nil, self.item(item)?.guardsPictures != true || revealed?.item == item else { return }
        if let info = info(photo,of:item), !info.isPicture { if !info.newer { Task { await open(file:info,of:item) } }; return }
        viewing = Viewing(item:item,photo:photo)
    }
    private func info(_ photo: UUID,of item: UUID) -> PhotoInfo? {
        let found = self.item(item)
        return found?.photos.first { $0.id == photo } ?? found?.question?.photos.first { $0.info.id == photo }?.info
    }
    func open(file photo: PhotoInfo,of item: UUID) async {
        guard isOpen, sharing == nil, bin.question == nil, photo.file != nil, !opening else { return }
        opening = true
        defer { opening = false }
        let turn = visit
        do {
            let copy = try await copy(of:photo,in:item)
            guard turn == visit, isOpen else { FileCopies.erase(copy); return }
            opened = copy
        } catch {
            if turn == visit { notice = Notice(title:"This file did not open",text:place(photo.id).map { "\($0.words). Nothing was deleted. It opens as soon as iCloud has brought it." } ?? "Nothing was deleted. Try again.") }
        }
    }
    func closeFile() { opened = nil }
    // Decrypted into its own folder in the temporary folder, away from the main thread. A lock meanwhile erases it again.
    private func copy(of photo: PhotoInfo,in item: UUID) async throws -> OpenedFile {
        let data = try await self.photo(photo.id), scratch = phone.scratch()
        let copy = try await Task.detached(priority:.userInitiated) { try FileCopies.write(data,of:photo,in:item,scratch:scratch) }.value
        // Locked while it was written: the lock erased what was there then, so this one goes now.
        guard isOpen else { FileCopies.erase(copy); throw LockProblem.canceled }
        return copy
    }
    // The JPEG, for the one view that shows it. Nothing here keeps it.
    func photo(_ id: UUID) async throws -> Data {
        guard let session = session else { throw LockProblem.canceled }
        let turn = visit
        let data = try await session.photo(id)
        guard turn == visit else { throw LockProblem.canceled }
        return data
    }
    // Small pictures for the list, the pages and the form. The first gives what is there at once.
    func preview(_ id: UUID,_ longest: Int) -> CGImage? { isOpen ? previews[.init(id:id,longest:longest)] : nil }
    func loadPreview(_ id: UUID,_ longest: Int,of shot: CardForm.Shot? = nil) async -> CGImage? {
        if let there = preview(id,longest) { return there }
        let turn = visit
        await previews.enter(); defer { previews.leave() }
        guard isOpen, turn == visit, !Task.isCancelled else { return nil }
        var data: Data?
        if let shot = shot, case .new(let clean) = shot.source { data = clean.jpeg } else { data = try? await photo(id) }
        guard let jpeg = data, let image = try? await Task.detached(priority:.userInitiated,operation:{ try PictureEdit.upright(jpeg,longest:longest) }).value else { return nil }
        guard isOpen, turn == visit, !Task.isCancelled else { return nil }
        previews.keep(image,.init(id:id,longest:longest))
        return image
    }
    // Covers what Show uncovered and what Face ID or Touch ID revealed. Whatever comes in front or goes away calls it.
    func coverAll() { uncovered = nil; revealed = nil }
    // Show and Cover. Only the page in front can uncover anything.
    func toggleCover(_ id: UUID) {
        guard !showsCover, path.last == id, form == nil, viewing == nil, sharing == nil, !settings, bin.question == nil, people.page == nil else { return }
        uncovered = uncovered == id ? nil : id
    }

    // Sharing, one picture or file at a time. With one there is nothing to choose.
    func share(_ item: Item) async {
        let all = item.photos.filter { !$0.newer }
        guard isOpen, sharing == nil, let first = all.first else { return }
        // The picture of a Social Security card shows its number, so it is handed over only after Face ID or Touch ID.
        if item.guardsPictures, revealed?.item != item.id, !(await confirm(.shareSSNCard)) { return }
        if all.count == 1 { await share(first.id,of:item.id) } else { sharing = .which(item.id) }
    }
    func share(_ photo: UUID,of item: UUID) async {
        guard isOpen else { return }
        if Remembered.toldSharing { await handOver(photo,of:item) } else { sharing = .tell(item:item,photo:photo) }
    }
    func shareAfterWord() async {
        guard case .tell(let item,let photo) = sharing else { return }
        Remembered.toldSharing = true
        await handOver(photo,of:item)
    }
    private func handOver(_ photo: UUID,of item: UUID) async {
        sharing = nil
        guard let found = self.item(item), let info = found.photos.first(where:{ $0.id == photo }), !info.newer else { return }
        let turn = visit
        // A file goes under its own name, from a copy that is erased when sharing ends.
        if info.file != nil {
            guard !opening else { return }
            opening = true
            defer { opening = false }
            do {
                let copy = try await copy(of:info,in:item)
                if turn == visit, sharing == nil { sharing = .file(copy) } else { FileCopies.erase(copy) }
            } catch {
                if turn == visit { notice = Notice(title:"This file cannot be shared",text:"It did not open. Nothing was deleted. Try again.") }
            }
            return
        }
        do {
            // The name goes along, so it says what it is and not whose or from where.
            guard let packet = Packet(try await self.photo(photo),name:"\(found.kind.title) \(info.side.title.lowercased())") else { throw PictureEdit.Unreadable() }
            if turn == visit { sharing = .sheet(packet) }
        } catch {
            if turn == visit { notice = Notice(title:"This picture cannot be shared",text:"It did not open. Nothing was deleted. Try again.") }
        }
    }
    // The one way for a list and a Trash onto the screens. Only while the opening goes on that they were read in: after a lock,
    // and in a later opening, they are dropped. false: then the caller does nothing more on the screens either.
    func show(_ list: [Item],_ trash: Trash? = nil,readIn here: Here) -> Bool {
        guard holds(here) else { return false }
        let list = list.sorted { $0.shownTitle.localizedStandardCompare($1.shownTitle) == .orderedAscending }
        lists += 1
        if list != items { items = list }
        if let trash, trash != bin.trash { bin.show(trash,ShowKey()) }
        return true
    }

    // The form
    // A new one of a kind. Without a kind the form asks first.
    func add(_ kind: Kind? = .card) {
        guard isOpen, form == nil else { return }
        form = CardForm(kind:kind ?? .card,asks:kind == nil)
        let text = services.text
        Task.detached(priority:.utility) { await text.warm() }
    }
    func edit(_ id: UUID) { if form == nil, sharing == nil, bin.question == nil, let item = items.first(where:{ $0.id == id }), !item.newer { form = CardForm(item) } }
    func save(_ form: CardForm) async {
        guard let here, !form.busy else { return }
        form.problem = nil
        // Nothing that was read is saved before the person has compared it.
        if form.isLooking { form.waitsToSave = true; return }
        form.waitsToSave = false
        if !form.unchecked.isEmpty { form.checking = .save; return }
        let item = form.kept
        if form.isEmpty { form.problem = form.item.kind == .note ? "Write something, or add a picture." : "Enter at least a number or a name, or add a picture."; phone.feel(.warning); return }
        form.saving = true
        let done = phone.keepRunning("Saving")
        defer { form.saving = false; done() }
        do {
            let list = try await here.session.save(item,adding:form.added), trash = await here.session.trash()
            // Also after a lock: what is saved must not be saved a second time.
            if self.form === form { self.form = nil }
            guard show(list,trash,readIn:here) else { return }
            if path.last != item.id { path = [item.id] }
            phone.feel(.done)
            say("Saved \(item.shownTitle)")
            syncNow()
        } catch {
            form.problem = (error as? LockProblem).map { $0.words(unlockName)?.text ?? "Nothing was saved. Try again." } ?? error.localizedDescription
            phone.feel(.warning)
        }
    }
    // The person has compared these values with their pictures.
    func confirm(_ spots: Set<Spot>,in form: CardForm) async {
        guard let why = form.checking, !form.isLooking, !form.busy else { return }
        form.confirm(spots)
        if why == .save, form.unchecked.isEmpty { await save(form) }
    }
    // Save does not have to wait for a slow reading.
    func saveUnread(_ form: CardForm) async {
        form.stopLooking()
        await save(form)
    }
    // Reads the pictures that are new in the form. The person goes on meanwhile.
    // Not for a form that was closed while its picture was still on the way, and not behind the lock.
    private func look(_ form: CardForm) { if isOpen, self.form === form { for shot in form.unread where !shot.isSaved { look(at:shot,in:form) } } }
    // After a lock, and for pictures of a card that was saved before, somebody asks for it.
    func readPictures(_ form: CardForm) { if isOpen, form.mayRead { for shot in form.unread { look(at:shot,in:form) } } }
    private func look(at shot: CardForm.Shot,in form: CardForm) {
        guard form.item.kind != .note, form.item.kind != .socialSecurity else { return }
        let turn = visit, text = services.text, kind = form.item.kind
        form.look(shot.id,Task { [weak self,weak form] in
            var reading: CardReading?
            let today = self?.now() ?? Date()
            if !Task.isCancelled, let picture = try? await self?.picture(shot) { reading = try? await text.read(picture,kind,today:today) }
            // Where something is missing, the picture as it was taken may say more.
            if let taken = shot.taken, reading?.found[.field(.number)] == nil || reading?.found[.field(.expires)] == nil,
               !Task.isCancelled, let other = try? await text.read(taken.jpeg,kind,today:today), other.worth > reading?.worth ?? -1 { reading = other.asTaken }
            // A lock, Cancel, another picture: each has stopped this, and then nothing of it is used.
            guard !Task.isCancelled, let self = self, let form = form, turn == self.visit, self.form === form else { return }
            form.took(reading,from:shot.id)
            if !form.isLooking, form.waitsToSave { await self.save(form) } else { self.askNext(form) }
        })
    }
    private func picture(_ shot: CardForm.Shot) async throws -> Data {
        switch shot.source { case .new(let clean): return clean.jpeg; case .saved(let info): return try await photo(info.id); case .file: throw PictureEdit.Unreadable() }
    }
    // The strip of the picture that each value was read from.
    func strips(_ spots: [Spot],in form: CardForm) async -> [Spot:CGImage] {
        var all: [Spot:CGImage] = [:]
        let turn = visit
        for shot in form.shots {
            let here = spots.compactMap { spot in form.place(spot).flatMap { $0.shot == shot.id ? (spot,$0) : nil } }
            guard let first = here.first?.1, let data = first.asTaken ? shot.taken?.jpeg : try? await picture(shot) else { continue }
            let turns = first.turns
            let cut = try? await Task.detached(priority:.userInitiated) {
                let image = try PictureEdit.upright(data,longest:ImagePictureCleaner.longest,turns:turns)
                return try here.map { ($0.0,try PictureEdit.strip(image,around:$0.1.box)) }
            }.value
            for (spot,image) in cut ?? [] { all[spot] = image }
        }
        return turn == visit ? all : [:]
    }

    // Pages from the scanner are already straight and cut out.
    func take(_ scans: [Data],into form: CardForm) async {
        await reading(form) { here in for scan in scans { try await self.put(scan,form.nextSide,into:form,here) } }
    }
    // The one way for every picture, from wherever it comes: clean it, put it into the form with its side, and read it.
    private func put(_ data: Data,_ side: Side,into form: CardForm,replacing old: UUID? = nil,taken: CleanPicture? = nil,cleans: Bool = true,_ here: Here) async throws {
        try place(try await ready(data,cleans:cleans),side,into:form,replacing:old,taken:taken,here)
    }
    func ready(_ data: Data,cleans: Bool = true) async throws -> ReadyPicture {
        ReadyPicture(plain:try await services.pictures.clean(data),better:cleans ? try? await services.pictures.tidied(data) : nil)
    }
    // In the place of another one it is a new picture, so nothing that was read from that one stays.
    // Nor does one that comes after a lock go in, see CardForm.dropComing.
    private func place(_ picture: ReadyPicture,_ side: Side,into form: CardForm,replacing old: UUID?,taken: CleanPicture? = nil,_ here: Here) throws {
        try still(here)
        var shot = CardForm.Shot(side:side,source:.new(picture.best))
        shot.taken = picture.better == nil ? taken : picture.plain
        if let i = form.shots.firstIndex(where:{ $0.id == old }) { form.shots[i] = shot } else { form.shots.append(shot) }
        look(form)
    }
    // One from the camera, which is often cleaned already while somebody looked at it. It takes the place of the picture of that side,
    // and waits for the side before it, which may still be worked on. False: the form says why.
    func take(_ picture: Scanned,into form: CardForm) async -> Bool { form.coming += 1; return await arrive(picture,form) }
    // The same without waiting. It counts from the touch on, so neither Save nor the question after the last side can overlook it.
    func hand(_ picture: Scanned,to form: CardForm) { form.coming += 1; Task { _ = await arrive(picture,form) } }
    private func arrive(_ picture: Scanned,_ form: CardForm) async -> Bool {
        guard let here else { return false }
        while form.reading, holds(here) { try? await Task.sleep(for:.milliseconds(30)) }
        guard holds(here) else { return false }
        var done = false
        await reading(form) { here in
            let ready = try await picture.ready != nil ? picture.ready! : self.ready(picture.jpeg)
            try self.place(ready,picture.side,into:form,replacing:form.unsaved(picture.side),here)
            form.retire(picture.side); done = true
        }
        guard holds(here) else { return false }
        form.coming -= 1
        askNext(form)
        return done
    }
    // After the last side from the camera nobody has to look for a button: as soon as everything is read, it is asked whether it is
    // right. Not while somebody types. Then the form says that there is something to check.
    func askNext(_ form: CardForm) {
        guard form.asksNext, !showsCover, self.form === form, form.scan == nil, form.cutting == nil, !form.busy, !form.isLooking else { return }
        form.asksNext = false
        if form.typing == nil, form.checking == nil, !form.unchecked.isEmpty { form.checking = form.isNew ? .save : .look }
    }
    // Any other picture may show a whole table, so it is cut first.
    func cut(_ data: Data,into form: CardForm,replacing shot: CardForm.Shot? = nil) async {
        await reading(form) { here in
            _ = try await Task.detached(priority:.userInitiated) { try PictureEdit.upright(data,longest:64) }.value
            try self.still(here)
            form.cutting = .init(data:data,side:shot?.side ?? form.nextSide,replaces:shot?.id,taken:shot?.taken)
        }
    }
    func finishCutting(_ form: CardForm) async {
        guard let cutting = form.cutting else { return }
        // Only looked at, or only another side: the picture itself stays as it is.
        if cutting.edit.isPlain, let i = form.shots.firstIndex(where:{ $0.id == cutting.replaces }), case .new(let same) = form.shots[i].source, same.jpeg == cutting.data {
            if !form.busy { form.shots[i].side = cutting.side; form.cutting = nil }
            return
        }
        await reading(form) { here in
            let cut = try await Task.detached(priority:.userInitiated) { try cutting.edit.applied(to:cutting.data) }.value
            try await self.put(cut,cutting.side,into:form,replacing:cutting.replaces,taken:cutting.asTaken ? nil : cutting.taken,cleans:cutting.replaces == nil || cutting.isNew,here)
            form.cutting = nil
        }
    }
    // Only in the opening it began in. After a lock the form belongs to the next one, and nothing here touches it.
    // The one way for what a page has to read first: from Photos or Files, which may still have to come from iCloud, from the
    // clipboard or from a drop. One after the other, and a picture is cut before the next one comes. Locked meanwhile, all that
    // is not in the form yet is dropped, and the form says so.
    // `waits`: takes what arrived, until the person has said what the new item is.
    func bring(into form: CardForm,_ reads: [@Sendable () async throws -> Arriving],waits: (Arriving) -> Bool = { _ in false }) async {
        guard let here, self.form === form else { return }
        form.loading += reads.count
        for read in reads {
            let found: Result<Arriving,Error>
            do { found = .success(try await read()) } catch { found = .failure(error) }
            guard holds(here) else { return }
            form.loading -= 1
            guard self.form === form else { continue }
            switch found {
            case .success(let arriving): if !waits(arriving) { await arrive(arriving,into:form) }
            case .failure(let error): form.problem = error.localizedDescription
            }
            while form.loading > 0, form.cutting != nil || form.reading, self.form === form, holds(here) { try? await Task.sleep(for:.milliseconds(200)) }
        }
    }
    // The same on the page of the camera, for the side it asks for.
    func bring(into form: CardForm,_ scan: Scan,_ read: @escaping @Sendable () async throws -> Data) async {
        guard let here, self.form === form else { return }
        form.loading += 1
        do {
            let data = try await read()
            guard holds(here) else { return }
            await chosen(data,form,scan)
        } catch { if holds(here) { form.problem = error.localizedDescription } }
        if holds(here) { form.loading -= 1 }
    }
    private func reading(_ form: CardForm,_ work: (Here) async throws -> Void) async {
        guard let here, !form.saving, !form.reading else { return }
        form.problem = nil
        form.reading = true
        defer { if holds(here) { form.reading = false } }
        do { try await work(here) } catch {
            guard holds(here) else { return }
            form.problem = error.localizedDescription
            phone.feel(.warning)
        }
    }
    func scanner(_ steps: [ScanStep]) -> Scan? {
        Scan(steps,camera:phone.camera(),allowed:phone.mayUseCamera) { [weak self] in try? await self?.ready($0) }
    }
    func openSettings() { phone.openSettings() }

    func say(_ text: String) {              // a banner for a moment. It can name an item, so none comes while locked
        guard isOpen else { return }
        let next = Banner(text:text)
        banner = next
        Task {
            try? await Task.sleep(for:.seconds(3))
            if banner == next { banner = nil }
        }
    }
}
