import CoreImage
import CryptoKit
import Foundation
import Vision

// One entry for somebody else's TouchSafe, see "Share Entry" in README.md. As written:
//
//   TouchSafe/entry/1, 16 bytes with the ID of this share, 8 bytes with the size of the list, the sealed list, the sealed pictures
//
//   list = { format, reader, text: { kind, title, fields: { name: … } }, pictures: [ { id, key, size, side, width, height, what?, name?, type? } ] }
//
// "pictures" holds the files of the item as well, each with "what": "file", its name and its type, sealed in pieces as
// in the vault (Core/PhotoStore.swift). The whole entry is at most 100 MB, so that both devices can hold it in memory
// at once: a larger one is refused before anything is read, with words that say what to leave out.
// The list is sealed with a random key that is made for this one file and used for nothing else. The key is never in
// the file and needs no password: the sender's screen shows it once as a QR code, with the ID of the share, and forgets
// it at Done. Each picture is sealed as one in the vault is, with a key of its own that only the list holds. The start
// of the file is bound to the list, so the ID cannot be swapped. The two numbers are those of Design/FORMAT.md.
enum EntryFile {
    static let family = Data("TouchSafe/entry/".utf8), header = family+Data("1\n".utf8)
    static let fileEnding = "touchsafe-entry"
    static let typeName = "com.rapidcrush.touchsafe.entry"
    static let name = "TouchSafe Entry"                     // says nothing about whose it is or what is in it
    static let most = 100_000_000                           // bytes of one file, pictures and files included
    static let folderPrefix = "Entry-"                      // the folder of one file on its way out, in the temporary folder
    static let tooLarge = Problem("The pictures and files of this item are larger than 100 MB together, too large to share at once. Take out the files, or the pictures, and share again.")
    static let front = header.count+16+8

    static let damaged = Problem("This shared entry is damaged. Nothing was changed. Ask for it to be shared again.")
    static let newer = Problem("This entry was shared from a newer version of TouchSafe. Nothing was changed. Update the app, then open it again.")
    static let notOurs = Problem("This is not an entry shared from TouchSafe.")
    static let wrongKey = Problem("This code does not open this entry. Nothing was changed. Scan the code on their screen again.")
    static let otherShare = Problem("This code belongs to another shared entry. Nothing was changed. Open the entry that was sent with it.")
    static let again = Problem("You added this entry already. Each shared entry can be added once. Nothing was changed.")

    // Writes beside `file`, opens it again with its own key, and only then gives it its name. Trouble leaves no file behind.
    static func write(_ parts: EntryParts,to file: URL) throws -> EntryKey {
        try offMain()
        let key = EntryKey()
        var list: [JSON] = [], sealed: [Data] = []
        for picture in parts.pictures {
            let one = try autoreleasepool { try picture.file == nil ? PhotoStore.seal(picture.jpeg) : PhotoStore.sealFile(picture.jpeg) }
            sealed.append(one.file)
            var fields: [String:JSON] = ["id":.id(one.id),"key":.data(one.key),"size":.int(one.file.count),"side":.text(picture.side.rawValue),
                                        "width":.int(picture.width),"height":.int(picture.height)]
            if let file = picture.file { fields.merge(["what":.text("file"),"name":.text(file.name),"type":.text(file.type)]) { $1 } }
            list.append(.object(fields))
        }
        var clear = try JSONEncoder().encode(JSON.object(Format.numbers(Format.reader).merging(["text":.object(parts.words),"pictures":.list(list)]) { $1 }))
        defer { clear.resetBytes(in:0..<clear.count) }
        guard clear.count <= sizeLimit else { throw Problem("There is too much text in this item to share it.") }
        let start = header+key.shareBytes+Export.bytes(clear.count+28)
        guard let box = try AES.GCM.seal(clear,using:key.key,authenticating:start).combined else { throw Problem("The entry could not be sealed.") }
        guard start.count+box.count+sealed.reduce(0,{ $0+$1.count }) <= most else { throw tooLarge }

        let waiting = file.appendingPathExtension("part"), files = FileManager.default
        try files.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? files.removeItem(at:waiting)
        guard files.createFile(atPath:waiting.path,contents:nil,attributes:[.posixPermissions:0o600]) else { throw Problem("The entry could not be written.") }
        do {
            let out = try FileHandle(forWritingTo:waiting)
            defer { try? out.close() }
            try out.write(contentsOf:start+box)
            for one in sealed { try out.write(contentsOf:one) }
            try out.synchronize()
            // As the other device will read it
            let check = try EntrySource(Data(contentsOf:waiting,options:.alwaysMapped)).open(key)       // mapped: no second copy in memory
            guard check.words == parts.words, check.pictures == parts.pictures else { throw Problem("The entry did not come out right. Try again.") }
            guard rename(waiting.path,file.path) == 0 else { throw Problem("The entry could not be written.") }
        } catch { try? files.removeItem(at:waiting); throw error }
        return key
    }
}

// What goes into a shared entry: the words of the item as the vault keeps them, and its pictures, in memory only.
struct EntryParts: Equatable, Sendable {
    var words: [String:JSON]
    var pictures: [EntryPicture] = []
}
// A picture, or a file as it came (then `jpeg` holds its bytes, and the side is Other).
struct EntryPicture: Equatable, Sendable {
    let jpeg: Data, side: Side, width: Int, height: Int
    var file: FileInfo? = nil
}

// What the person ticks before sending. Text always goes. Pictures and files go unless taken out; a PIN or a Social
// Security number only when ticked.
struct EntryChoice: Equatable, Sendable {
    var pictures = true
    var files = true
    var guarded: Set<String> = []          // names of guarded fields that go along

    // A value that the app guards most, by its saved name. It stays behind unless the person ticks it.
    struct Guarded: Equatable, Hashable, Sendable { let name: String, title: String }
    // Every protected field, whatever the kind (Core/Protected.swift): the PIN of a card or another identification, and the
    // Social Security number. Taken from Field itself, so that a field protected later is left out here too.
    static let guardedFields: [Guarded] = Field.allCases.filter(\.isProtected).map { Guarded(name:$0.rawValue,title:title($0)) }
    private static func title(_ field: Field) -> String {
        switch field {
        case .pin: return "PIN"
        case .ssn: return "Social Security number"
        default: return field.rawValue
        }
    }

    // What can be ticked for these words, in the order of the screen.
    static func guarded(in words: [String:JSON]) -> [Guarded] {
        let fields = words["fields"]?.fields ?? [:]
        return guardedFields.filter { !(fields[$0.name]?.string.map(CardWords.edges) ?? "").isEmpty }
    }
    // The words as they leave: without any protected field that was not ticked, also one that is empty or not text.
    func applied(to words: [String:JSON]) -> [String:JSON] {
        var next = words, fields = words["fields"]?.fields ?? [:]
        for one in Self.guardedFields where !guarded.contains(one.name) { fields[one.name] = nil }
        if words["fields"] != nil { next["fields"] = .object(fields) }
        return next
    }
    // Whether Face ID or Touch ID has to say yes first: a protected number goes, or the pictures and files of a card whose
    // pictures show one.
    func protects(_ item: Item,pictures: Int,files: Int) -> Bool {
        !guarded.isEmpty || item.guardsPictures && (self.pictures && pictures > 0 || self.files && files > 0)
    }
}

// The key of one share and its ID. Each share has its own, and it is never written anywhere. The key is a CryptoKit
// key, whose bytes are wiped when the last reference goes, at Done or at the lock.
struct EntryKey: Sendable {
    let share: UUID, key: SymmetricKey
    init(share: UUID = UUID(),key: SymmetricKey = SymmetricKey(size:.bits256)) { self.share = share; self.key = key }
    var shareBytes: Data { withUnsafeBytes(of:share.uuid) { Data($0) } }
    private var keyText: String { key.withUnsafeBytes { Base32.encode(Data($0)) } }

    // What the QR code holds: a mark, the share and the key, in letters and digits that keep a QR code small and easy to read.
    // Nothing in it says who shares or what.
    static let mark = "TSE1"
    var code: String { "\(Self.mark):\(Base32.encode(shareBytes)):\(keyText)" }
    init?(code: String) {
        let parts = code.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:":",omittingEmptySubsequences:false)
        guard parts.count == 3, parts[0].uppercased() == Self.mark, let id = Base32.decode(String(parts[1])), id.count == 16,
              let key = Base32.decode(String(parts[2])), key.count == 32 else { return nil }
        self.init(share:UUID(uuid:id.withUnsafeBytes { $0.loadUnaligned(as:uuid_t.self) }),key:SymmetricKey(data:key))
    }
    // For typing, where there is no camera: the key alone, in groups of four. The share is the one of the file.
    var typed: [String] { stride(from:0,to:keyText.count,by:4).map { String(Array(keyText)[$0..<min($0+4,keyText.count)]) } }
    init?(typed text: String,share: UUID) {
        guard let key = Base32.decode(text), key.count == 32 else { return nil }
        self.init(share:share,key:SymmetricKey(data:key))
    }
}

// A sealed entry that somebody opened in TouchSafe, held in memory: the file that came may be erased at any time.
// Nothing in it can be read without the key.
struct EntrySource: Sendable {
    let share: UUID, bytes: Data

    init(_ bytes: Data) throws {
        let start = bytes.prefix(EntryFile.header.count)
        if start != EntryFile.header {
            guard start.starts(with:EntryFile.family) else { throw EntryFile.notOurs }
            throw EntryFile.newer
        }
        guard bytes.count >= EntryFile.front+28, bytes.count <= EntryFile.most else { throw EntryFile.damaged }
        share = UUID(uuid:bytes.dropFirst(EntryFile.header.count).prefix(16).withUnsafeBytes { $0.loadUnaligned(as:uuid_t.self) })
        self.bytes = bytes
    }
    // From wherever the system hands it over. It may still have to come from iCloud. Mapped, so a large one costs no memory
    // until it is opened, and erasing the file meanwhile changes nothing here.
    static func arrived(_ file: URL) throws -> EntrySource {
        let allowed = file.startAccessingSecurityScopedResource()
        defer { if allowed { file.stopAccessingSecurityScopedResource() } }
        guard file.pathExtension.lowercased() == EntryFile.fileEnding else { throw EntryFile.notOurs }
        var trouble: NSError?, found: Result<EntrySource,Error> = .failure(Problem("The shared entry could not be opened. Try again."))
        NSFileCoordinator().coordinate(readingItemAt:file,options:.withoutChanges,error:&trouble) { place in
            found = Result {
                if let size = try place.resourceValues(forKeys:[.fileSizeKey]).fileSize, size > EntryFile.most { throw EntryFile.damaged }
                return try EntrySource(Data(contentsOf:place,options:.alwaysMapped))
            }
        }
        if let trouble { throw trouble }
        return try found.get()
    }

    // Looks at every part before anything is shown or added. Any trouble: nothing was opened.
    func open(_ key: EntryKey) throws -> OpenedEntry {
        try offMain()
        guard key.share == share else { throw EntryFile.otherShare }
        let start = bytes.prefix(EntryFile.front), long = start.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard long >= 28, long <= UInt64(sizeLimit+28), Int(long) <= bytes.count-EntryFile.front else { throw EntryFile.damaged }
        let box = bytes.dropFirst(EntryFile.front).prefix(Int(long))
        guard var clear = try? AES.GCM.open(AES.GCM.SealedBox(combined:box),using:key.key,authenticating:start) else { throw EntryFile.wrongKey }
        defer { clear.resetBytes(in:0..<clear.count) }
        guard let list = (try? JSONDecoder().decode(JSON.self,from:clear))?.fields else { throw EntryFile.damaged }
        // Before anything else in it: a newer version may have changed the rest.
        guard let reader = try? Format.reader(of:list) else { throw EntryFile.newer }
        guard let words = list["text"]?.fields, let all = list["pictures"]?.items else { throw EntryFile.damaged }
        // Of a kind that this version does not know: it could neither show nor keep it as it is meant.
        guard words["kind"]?.string.flatMap(Kind.init(rawValue:)) != nil else { throw EntryFile.newer }
        guard words["title"] == nil || words["title"]?.string != nil, words["fields"] == nil || words["fields"]?.fields != nil else { throw EntryFile.damaged }
        var at = EntryFile.front+Int(long), pictures: [EntryPicture] = []
        for each in all {
            guard let one = each.fields else { throw EntryFile.damaged }
            // A file, kept as it came, or a kind of thing that only a newer version knows: then nothing is added.
            var file: FileInfo?
            switch one["what"] {
            case nil: break
            case .text("file")?:
                guard let name = one["name"]?.string, !name.isEmpty, let type = one["type"]?.string else { throw EntryFile.damaged }
                file = FileInfo(name:Files.name(name),type:type,size:0)         // its size once it is open
            case .text?: throw EntryFile.newer
            default: throw EntryFile.damaged
            }
            guard let id = one["id"]?.uuid, let pictureKey = one["key"]?.data, pictureKey.count == 32, let size = one["size"]?.number,
                  size > PhotoStore.extra, size <= (file == nil ? PhotoStore.limit : PhotoStore.largest), at+size <= bytes.count,
                  let width = one["width"]?.number, let height = one["height"]?.number else { throw EntryFile.damaged }
            let jpeg: Data
            let part = Data(bytes[(bytes.startIndex+at)..<(bytes.startIndex+at+size)])
            // Each in the way it says it was sealed, and no other: a file in pieces, a picture whole.
            guard part.starts(with:file == nil ? PhotoStore.header : PhotoStore.fileHeader) else { throw EntryFile.damaged }
            do { jpeg = try autoreleasepool { try PhotoStore.open(part,id:id,key:pictureKey) } } catch { throw EntryFile.damaged }
            // A side from a newer version counts as Other, as it does in the vault. A file has no side.
            pictures.append(EntryPicture(jpeg:jpeg,side:file == nil ? one["side"]?.string.flatMap(Side.init(rawValue:)) ?? .other : .other,width:width,height:height,file:file.map { FileInfo(name:$0.name,type:$0.type,size:jpeg.count) }))
            at += size
        }
        guard at == bytes.count else { throw EntryFile.damaged }
        return OpenedEntry(share:share,words:words,pictures:pictures,reader:reader)
    }
}

// An entry whose key fitted. It holds the words and pictures in the clear, so it goes at the lock.
struct OpenedEntry: Equatable, Sendable {
    let share: UUID, words: [String:JSON], pictures: [EntryPicture], reader: Int
    // As the preview shows it. A new ID, so it can never be taken for an item that is here.
    var item: Item { Record.item(share,words) }
}

// Letters and digits that a person can read aloud and type, and that a QR code keeps small: Crockford's base 32.
// O counts as 0 and I and L as 1, in either case, and dashes and spaces do not count.
enum Base32 {
    private static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static func encode(_ data: Data) -> String {
        var text = "", buffer = 0, bits = 0
        for byte in data {
            buffer = buffer << 8 | Int(byte); bits += 8
            while bits >= 5 { bits -= 5; text.append(letters[(buffer >> bits) & 31]) }
            buffer &= (1 << bits)-1
        }
        if bits > 0 { text.append(letters[(buffer << (5-bits)) & 31]) }
        return text
    }
    static func decode(_ text: String) -> Data? {
        var data = Data(), buffer = 0, bits = 0
        for character in text.uppercased() where !" -\n\t".contains(character) {
            let same: Character = character == "O" ? "0" : character == "I" || character == "L" ? "1" : character
            guard let value = letters.firstIndex(of:same) else { return nil }
            buffer = buffer << 5 | value; bits += 5
            if bits >= 8 { bits -= 8; data.append(UInt8((buffer >> bits) & 255)) }
            buffer &= (1 << bits)-1
        }
        return buffer == 0 ? data : nil         // bits left over that are not zero were typed wrong
    }
}

// The QR code on the sender's screen, and finding one in a picture. Both on the device, with the system's own tools.
enum QRCode {
    // Black on white with the quiet zone around it, each module a sharp square of 12 pixels: no screen smooths its edges.
    static func image(_ text: String) -> CGImage? {
        guard let make = CIFilter(name:"CIQRCodeGenerator") else { return nil }
        make.setValue(Data(text.utf8),forKey:"inputMessage")
        make.setValue("M",forKey:"inputCorrectionLevel")
        guard let made = make.outputImage else { return nil }
        let quiet = made.extent.insetBy(dx:-4,dy:-4)
        let page = made.composited(over:CIImage(color:.white).cropped(to:quiet)).cropped(to:quiet).samplingNearest().transformed(by:CGAffineTransform(scaleX:12,y:12))
        return CIContext(options:[.useSoftwareRenderer:false]).createCGImage(page,from:page.extent.integral)
    }
    // Every QR code in the picture that holds a key of a shared entry.
    static func keys(in image: CGImage) -> [EntryKey] {
        let ask = VNDetectBarcodesRequest()
        ask.symbologies = [.qr]
        guard (try? VNImageRequestHandler(cgImage:image,options:[:]).perform([ask])) != nil else { return [] }
        return (ask.results ?? []).compactMap { $0.payloadStringValue.flatMap(EntryKey.init(code:)) }
    }
    static func keys(inPicture data: Data) -> [EntryKey] {
        guard let image = try? PictureEdit.upright(data,longest:2000) else { return [] }
        return keys(in:image)
    }
}
