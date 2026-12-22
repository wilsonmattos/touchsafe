import CryptoKit
import Foundation

// One item for one person, as a file (Core/PeopleShare.swift says who can open it and when). As written:
//
//   TouchSafe/share/1\n, 4 bytes with the size of the header, the header (JSON, ShareHead), 8 bytes with the size of the
//   box, the box, and 64 bytes of signature
//   box  = parts, each 8 bytes with its size, then AES-256-GCM (nonce, sealed bytes, tag) under the content key
//   part 0 = { format, reader, text: { kind, title, fields: { name: … } }, card, pictures: [ { size, side, width, height, what?, name?, type? } ] }
//   part 1 and on = the bytes of each picture or file, in the order of `pictures`, as they are in the vault in the clear
//
// Pictures and files are their own parts, never Base64 inside the JSON, so a share of 100 MB is never in memory as text
// and each part is sealed and opened by itself. Each part binds the header (its SHA-256), its number and the number of
// parts, so none can be moved, left out or put into another share. The sending device signs the start of the file, the
// header and the SHA-256 of the box. The content key is sealed for each device of the receiver in the header (ShareHead).
// The receiver seals every picture and file again under new IDs and keys of its own, see VaultBody.taking.
//
// Versions: the number after `share/` changes only when an older TouchSafe could not read the file at all. `reader` in
// part 0 is as in Design/FORMAT.md: an item that needs a newer reader, an unknown kind or an unknown `what` is refused
// whole (.unreadable). Fields this version does not know are kept as they came.

// What one share carries: the words of the item as the vault keeps them, and its pictures and files, in memory only.
struct ShareItem: Equatable, Sendable {
    var words: [String:JSON]
    var pictures: [SharedPicture] = []
}
// A picture, or a file as it came (then `data` holds its bytes, and the side is Other).
struct SharedPicture: Equatable, Sendable {
    let data: Data, side: Side, width: Int, height: Int
    var file: FileInfo? = nil
}

// What the person ticks before sending. The kind, the title and the fields always go. Pictures and files go unless taken
// out; the notes only when ticked; a PIN or a Social Security number only when ticked, after Face ID or Touch ID.
struct ShareChoice: Equatable, Sendable {
    var pictures = true
    var files = true
    var notes = false
    var guarded: Set<String> = []          // names of guarded fields that go along

    // A value that the app guards most, by its saved name. It stays behind unless the person ticks it.
    struct Guarded: Equatable, Hashable, Sendable { let name: String, title: String }
    // Every protected field, whatever the kind (Core/Protected.swift): the PIN of a card or another identification, and the
    // Social Security number. Taken from Field itself, so that a field protected later is left out here too.
    // The keys of an item's words that this version writes (Record.words). Any other one stays behind in a share.
    static let knownKeys: Set<String> = ["kind","title","fields"]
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
    // Whether there are notes that could be ticked.
    static func hasNotes(_ words: [String:JSON]) -> Bool { !(words["fields"]?.fields?[Field.notes.rawValue]?.string.map(CardWords.edges) ?? "").isEmpty }
    // The words as they leave: only the kind, the title and the fields this version knows (a field or key of a later version
    // could be protected there, and this one could not ask Face ID for it), without any protected field that was not
    // ticked, also one that is empty or not text, and without the notes unless they were ticked.
    func applied(to words: [String:JSON]) -> [String:JSON] {
        var next = words.filter { Self.knownKeys.contains($0.key) }, fields = (words["fields"]?.fields ?? [:]).filter { Field(rawValue:$0.key) != nil }
        for one in Self.guardedFields where !guarded.contains(one.name) { fields[one.name] = nil }
        if !notes { fields[Field.notes.rawValue] = nil }
        if words["fields"] != nil { next["fields"] = .object(fields) }
        return next
    }
    // Whether Face ID or Touch ID has to say yes first: a protected number goes, or the pictures and files of a card whose
    // pictures show one.
    func protects(_ item: Item,pictures: Int,files: Int) -> Bool {
        !guarded.isEmpty || item.guardsPictures && (self.pictures && pictures > 0 || self.files && files > 0)
    }
}

extension ShareItem {
    // The files that are known to be too large together, refused before any of them is read. Pictures are 10 MB at most
    // each, and the whole file is checked again once sealed.
    static func fits(_ photos: [PhotoInfo],files: Bool) throws {
        let known = files ? photos.compactMap(\.file?.size).reduce(0,+) : 0
        guard known <= ShareRules.shareLimit else { throw ShareRules.tooLarge }
    }
    // The same in the vault, where the size of every picture and file is known from its sealed file: the pictures and
    // files that go, refused together before any of them is read when they are over 100 MB.
    static func fits(_ photos: [PhotoEntry],pictures: Bool,files: Bool) throws {
        let known = photos.reduce(0) { sum,photo in
            let info = photo.info
            return info.isPicture ? pictures ? sum+photo.clearSize : sum : files && info.file != nil ? sum+photo.clearSize : sum
        }
        guard known <= ShareRules.shareLimit else { throw ShareRules.tooLarge }
    }
}

extension PhotoEntry {
    // Its bytes in the clear, from the size of its sealed file, without reading it.
    var clearSize: Int {
        guard let file else { return 0 }
        if case .file = file.holds { return max(0,PhotoStore.clearSize(ofFile:file.size)) }
        return max(0,file.size-PhotoStore.extra)
    }
}

enum ShareFile {
    static let family = Data("TouchSafe/share/".utf8), magic = family+Data("1\n".utf8)
    private static let info = Data("TouchSafe/share/1".utf8)
    static let signatureSize = 64
    private static let sealing = 12+16             // what AES-GCM adds to each part: the nonce and the tag
    private static let headLimit = 64*1024

    static func bytes4(_ n: Int) -> Data { withUnsafeBytes(of:UInt32(n).bigEndian) { Data($0) } }
    private static func number(_ bytes: Data) -> Int { bytes.reduce(0) { $0 << 8 | Int($1) } }
    // What each part binds: the header, its number and how many there are.
    private static func bound(_ head: Data,_ part: Int,of count: Int) -> Data { magic+Data(SHA256.hash(data:head))+bytes4(part)+bytes4(count) }
    // What the sending device signs: the start, the header and the box, through its SHA-256.
    private static func signed(_ head: Data,box digest: Data) -> Data { magic+bytes4(head.count)+head+digest }

    // One item for these devices, with `card` sealed beside it. The sending device signs the whole file. `card` must be
    // signed by this device or the receiver refuses the file: PersonShare.seal makes it so.
    static func seal(_ item: ShareItem,to devices: [DeviceKeys],from name: String,card: PersonCard,id: UUID = UUID(),made: Int,me: ShareDevice) throws -> Data {
        guard !devices.isEmpty, devices.count <= ShareRules.devicesLimit, devices.allSatisfy(\.valid) else { throw Problem("This person has no device to share with. Add them again.") }
        // Too large is known before anything is sealed.
        guard item.pictures.reduce(0,{ $0+$1.data.count }) <= ShareRules.shareLimit else { throw ShareRules.tooLarge }
        guard item.pictures.count <= ShareRules.partsLimit else { throw ShareRules.tooMany }
        guard let handles = try me.handles(create:true) else { throw Problem(PeopleShareWords.noKeys) }
        let content = SymmetricKey(size:.bits256)
        var head = ShareHead(id:id,from:ShareRules.tidy(name) ?? "TouchSafe",made:made,until:made+ShareRules.life,signer:handles.signKey,to:[])
        var clear = content.withUnsafeBytes { Data($0) }
        defer { clear.resetBytes(in:0..<clear.count) }
        for device in DeviceKeys.sorted(devices) {
            guard let peer = device.agreeKey else { throw Problem("This person has a device that cannot receive. Add them again.") }
            let once = P256.KeyAgreement.PrivateKey()
            let wrap = try once.sharedSecretFromKeyAgreement(with:peer).hkdfDerivedSymmetricKey(using:SHA256.self,salt:once.publicKey.x963Representation+device.agree,
                                                                                               sharedInfo:info,outputByteCount:32)
            guard let key = try AES.GCM.seal(clear,using:wrap,authenticating:head.core).combined else { throw Problem("The share could not be sealed. Nothing was sent.") }
            head.to.append(ShareHead.Slot(device:device.agree,once:once.publicKey.x963Representation,key:key))
        }
        let headBytes = try JSONEncoder().encode(head)
        var list: [JSON] = []
        for picture in item.pictures {
            var fields: [String:JSON] = ["size":.int(picture.data.count),"side":.text(picture.side.rawValue),"width":.int(picture.width),"height":.int(picture.height)]
            if let file = picture.file { fields.merge(["what":.text("file"),"name":.text(file.name),"type":.text(file.type)]) { $1 } }
            list.append(.object(fields))
        }
        var plain = try JSONEncoder().encode(JSON.object(Format.numbers(Format.reader).merging(["text":.object(item.words),"card":.text(card.text),"pictures":.list(list)]) { $1 }))
        defer { plain.resetBytes(in:0..<plain.count) }
        guard plain.count <= ShareRules.wordsLimit else { throw Problem("There is too much text in this item to share it.") }
        let count = 1+item.pictures.count
        let boxSize = 8*count+sealing*count+plain.count+item.pictures.reduce(0) { $0+$1.data.count }
        let whole = magic.count+4+headBytes.count+8+boxSize+signatureSize
        guard whole <= ShareRules.shareLimit else { throw ShareRules.tooLarge }
        var file = Data()
        file.reserveCapacity(whole)
        file.append(magic); file.append(bytes4(headBytes.count)); file.append(headBytes); file.append(Export.bytes(boxSize))
        var digest = SHA256()
        func add(_ part: Data,_ n: Int) throws {
            guard let sealed = try AES.GCM.seal(part,using:content,authenticating:bound(headBytes,n,of:count)).combined else { throw Problem("The share could not be sealed. Nothing was sent.") }
            let size = Export.bytes(sealed.count)
            digest.update(data:size); digest.update(data:sealed)
            file.append(size); file.append(sealed)
        }
        try add(plain,0)
        for (n,picture) in item.pictures.enumerated() { try autoreleasepool { try add(picture.data,n+1) } }
        guard file.count == whole-signatureSize else { throw Problem("The share could not be sealed. Nothing was sent.") }
        file.append(try me.sign(signed(headBytes,box:Data(digest.finalize()))))
        guard file.count == whole else { throw Problem("The share could not be sealed. Nothing was sent.") }
        return file
    }

    // The header, read and signed, without opening anything.
    static func head(_ file: Data) throws -> (head: ShareHead,bytes: Data,box: Range<Int>) {
        guard file.count <= ShareRules.shareLimit else { throw ShareRefusal.tooLarge }
        guard file.starts(with:magic) else { throw file.starts(with:family) ? ShareRefusal.unreadable("the sender") : ShareRefusal.notShare }
        let start = file.startIndex
        var at = start+magic.count
        func take(_ n: Int) throws -> Data {
            guard n >= 0, file.endIndex-at >= n else { throw ShareRefusal.changed }
            defer { at += n }
            return file.subdata(in:at..<at+n)
        }
        let headSize = number(try take(4))
        guard headSize > 0, headSize <= headLimit else { throw ShareRefusal.changed }
        let headBytes = try take(headSize)
        let boxSize = number(try take(8))
        guard boxSize > 0, boxSize == file.endIndex-at-signatureSize else { throw ShareRefusal.changed }
        let box = at..<at+boxSize
        at += boxSize
        let signature = try take(signatureSize)
        // Any limit up to the 24 hours, such as the 5 minutes of 1.6.2 and earlier. Never none, and never a longer one.
        guard let head = try? JSONDecoder().decode(ShareHead.self,from:headBytes), head.version == 1,
              ShareRules.sensible(head.made), ShareRules.sensible(head.until), (1...ShareRules.life).contains(head.until &- head.made),
              let key = try? P256.Signing.PublicKey(x963Representation:head.signer),
              let mark = try? P256.Signing.ECDSASignature(rawRepresentation:signature),
              key.isValidSignature(mark,for:signed(headBytes,box:Data(SHA256.hash(data:file[box])))) else { throw ShareRefusal.changed }
        return (head,headBytes,(box.lowerBound-start)..<(box.upperBound-start))
    }

    // Opens on one of the devices it was sealed for, before its deadline, and once for all the owner's devices.
    static func open(_ file: Data,me: ShareDevice,book: SharingBook,now: Int) throws -> ReceivedShare {
        let (head,headBytes,boxRange) = try head(file)
        // Somebody in People by the key that signed, or unknown: then never a bare name, which could be any label in People.
        let known = book.person(signedBy:head.signer)
        let sender = known?.name ?? "Unknown sender, says it is \(ShareRules.tidy(head.from) ?? "nobody") (key \(fingerprint(head.signer)))"
        let asked = known?.name ?? "the sender"
        if book.taken[head.id] != nil { throw ShareRefusal.taken }
        guard let handles = try me.handles(create:false), let slot = head.to.first(where:{ $0.device == handles.agreeKey }) else {
            throw ShareRefusal.otherDevice(asked)
        }
        // Both times are in range (head), so nothing here can overflow. A clock out of range decides nothing in the share's favor.
        guard ShareRules.sensible(now) else { throw ShareRefusal.ended(head.until,asked) }
        if now > head.until+ShareRules.slack { throw ShareRefusal.ended(head.until,asked) }
        if head.made > now+ShareRules.slack { throw ShareRefusal.early(asked) }
        guard let once = try? P256.KeyAgreement.PublicKey(x963Representation:slot.once) else { throw ShareRefusal.changed }
        let wrap = try me.agree(once).hkdfDerivedSymmetricKey(using:SHA256.self,salt:slot.once+slot.device,sharedInfo:info,outputByteCount:32)
        guard var clear = try? AES.GCM.open(AES.GCM.SealedBox(combined:slot.key),using:wrap,authenticating:head.core), clear.count == 32 else { throw ShareRefusal.changed }
        let content = SymmetricKey(data:clear)
        clear.resetBytes(in:0..<clear.count)

        // The parts of the box, each where it says it is, and nothing after the last one. No more parts and no larger words
        // than a share made here can have, so a file made up by someone with the owner's card cannot take the memory.
        let start = file.startIndex
        var parts: [Range<Int>] = [], at = start+boxRange.lowerBound
        let end = start+boxRange.upperBound
        while at < end {
            guard end-at >= 8, parts.count <= ShareRules.partsLimit else { throw ShareRefusal.changed }
            let size = number(file.subdata(in:at..<at+8))
            guard size > sealing, size <= end-at-8 else { throw ShareRefusal.changed }
            parts.append(at+8..<at+8+size)
            at += 8+size
        }
        guard !parts.isEmpty, parts[0].count-sealing <= ShareRules.wordsLimit else { throw ShareRefusal.changed }
        func opened(_ n: Int) throws -> Data {
            guard let box = try? AES.GCM.SealedBox(combined:file.subdata(in:parts[n])),
                  let plain = try? AES.GCM.open(box,using:content,authenticating:bound(headBytes,n,of:parts.count)) else { throw ShareRefusal.changed }
            return plain
        }
        var plain = try opened(0)
        defer { plain.resetBytes(in:0..<plain.count) }
        guard let list = (try? JSONDecoder().decode(JSON.self,from:plain))?.fields else { throw ShareRefusal.unreadable(asked) }
        // Before anything else in it: a newer version may have changed the rest.
        guard (try? Format.reader(of:list)) != nil else { throw ShareRefusal.unreadable(asked) }
        // The sender's card: whole, and signed by the very device that signed the share, or the file is not theirs as made.
        guard let text = list["card"]?.string, let card = try? PersonCard(text:text), card.signerKeys.sign == head.signer else { throw ShareRefusal.changed }
        // An item of a kind that this version does not know could neither be shown nor kept as it is meant.
        guard let words = list["text"]?.fields, words["kind"]?.string.flatMap(Kind.init(rawValue:)) != nil,
              words["title"] == nil || words["title"]?.string != nil, words["fields"] == nil || words["fields"]?.fields != nil,
              let all = list["pictures"]?.items else { throw ShareRefusal.unreadable(asked) }
        guard all.count == parts.count-1 else { throw ShareRefusal.changed }
        var pictures: [SharedPicture] = []
        for (n,each) in all.enumerated() {
            guard let one = each.fields else { throw ShareRefusal.unreadable(asked) }
            // A file, kept as it came, or a kind of thing that only a newer version knows: then nothing is added.
            var file: FileInfo?
            switch one["what"] {
            case nil: break
            case .text("file")?:
                guard let name = one["name"]?.string, !name.isEmpty, let type = one["type"]?.string else { throw ShareRefusal.unreadable(asked) }
                file = FileInfo(name:Files.name(name),type:type,size:0)
            default: throw ShareRefusal.unreadable(asked)
            }
            guard let size = one["size"]?.number, size > 0, size <= (file == nil ? PhotoStore.limit : PhotoStore.fileLimit),
                  let width = one["width"]?.number, let height = one["height"]?.number else { throw ShareRefusal.unreadable(asked) }
            let data = try autoreleasepool { try opened(n+1) }
            guard data.count == size else { throw ShareRefusal.changed }
            // A side from a newer version counts as Other, as it does in the vault. A file has no side.
            let side = file == nil ? one["side"]?.string.flatMap(Side.init(rawValue:)) ?? .other : .other
            pictures.append(SharedPicture(data:data,side:side,width:width,height:height,file:file.map { FileInfo(name:$0.name,type:$0.type,size:data.count) }))
        }
        return ReceivedShare(id:head.id,content:ShareItem(words:words,pictures:pictures),sender:sender,known:known != nil,made:head.made,until:head.until,
                             card:card,cardCheck:book.check(card,now:now))
    }
    // Eight hex digits of the key that signed, in two groups, so two unknown senders can be told apart.
    static func fingerprint(_ key: Data) -> String {
        let hex = SHA256.hash(data:key).prefix(4).map { String(format:"%02X",$0) }.joined()
        return hex.prefix(4)+" "+hex.suffix(4)
    }
    // A share file or a card, by its first bytes. A share of a newer version counts as a share, which then says so.
    static func isShare(_ file: Data) -> Bool { file.starts(with:family) }
    static func isCard(_ file: Data) -> Bool { file.count <= ShareRules.cardLimit && (String(data:file.prefix(PersonCard.qrPrefix.count),encoding:.utf8)?.lowercased() == PersonCard.qrPrefix) }

    // A card or a share from wherever the system hands it over: the app's own inbox, Files, Downloads or iCloud Drive. Too
    // large is known from the size before anything is read, so a big file in iCloud Drive is refused before it downloads.
    // Read in place, and never changed or erased here. Off the main thread.
    static func read(_ url: URL) throws -> Data {
        try offMain()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try fits(url)
        // A file on this device (where AirDrop puts it) is read as it is. Only one in iCloud Drive, which may have to download
        // first, goes through a file coordinator, which can wait for the file provider.
        if (try? url.resourceValues(forKeys:[.isUbiquitousItemKey]).isUbiquitousItem) != true,
           let bytes = try? readLimited(url,limit:ShareRules.shareLimit) { return bytes }
        var trouble: NSError?, result: Result<Data,Error> = .failure(Problem("This file could not be read."))
        NSFileCoordinator(filePresenter:nil).coordinate(readingItemAt:url,options:.withoutChanges,error:&trouble) { at in
            result = Result {
                try fits(at)
                return try readLimited(at,limit:ShareRules.shareLimit)
            }
        }
        if let trouble { throw trouble }
        return try result.get()
    }
    private static func fits(_ url: URL) throws {
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { throw Problem("This file is not a card or a share.") }
        guard size <= ShareRules.shareLimit else { throw ShareRefusal.tooLarge }
    }
}
