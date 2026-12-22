import CryptoKit
import Foundation

// Sharing with a person, in the vault. The engine is Core/PeopleShare.swift; the file of a share is Core/ShareFile.swift.
//
// Where People live
//   - people.v1 beside vault.v1 (VaultFolder.people): "TouchSafe/people/1\n", then AES-256-GCM of the SharingBook as JSON,
//     under the vault's own key, with "TouchSafe/people/1", the wrapped device key and the peer as its header. So only this
//     device opens it, and a file of another vault does not open here. It is written in the vault's save (DeviceVault.write),
//     after the vault and its photos (alone when only People changed), and read back before it counts. One that cannot be
//     read is moved aside as people.old-<time>, never written over, and never stops the vault from opening. An empty book
//     has no file.
//   - In this device's iCloud file, as `sharing` (News.sharing): what SharingBook.sent gives, without `siblings` and
//     `latest`. A version before sharing keeps it among the keys it does not know, and reads everything else as before.
//   - Never in the vault file, a daily copy or an export.
//
// The API for the screens (all through AppModel; nothing here asks anybody)
//   session.people()                            the book as it is: People (list), the owner's name (me), what can be shown
//   session.sharing { book,device,now in ... }  one step on the book, saved when it changed. Most screens use the steps
//                                               below, which are made of it
//   session.adoptKeys(me)                       after each unlock: this device's keys, when it has any, into the book, so
//                                               they reach the owner's other devices through iCloud. Makes none
//   session.setName / myCard / reply / addPerson / renamePerson / removePerson   PersonShare's steps, saved
//   session.sealShare(item,choice:,for:,me:)    the file to send: the words as the choice leaves them, the pictures and
//                                               files it ticks (refused before reading when over 100 MB)
//   session.openShare(file,me:)                 a share opened here (ShareRefusal says why not). A silent .update of its
//                                               sender is saved already. The received share holds the item in the clear
//   session.take(received,as:,adding:)          adds it as a new item, once on all the owner's devices. `adding`: the
//                                               pictures cleaned (services.pictures.clean) and the files as they came, as
//                                               NewPhoto, so each is sealed again under a new ID and key

extension DeviceVault {
    static let peopleMagic = Data("TouchSafe/people/1\n".utf8)
    static func peopleHeader(_ envelope: DeviceFile) -> Data { Data("TouchSafe/people/1".utf8)+envelope.wrapped+envelope.peer }
    static func sealPeople(_ book: SharingBook,key: SymmetricKey,envelope: DeviceFile) throws -> Data {
        var clear = try JSONEncoder().encode(book)
        defer { clear.resetBytes(in:0..<clear.count) }
        guard clear.count <= sizeLimit/2, let box = try AES.GCM.seal(clear,using:key,authenticating:peopleHeader(envelope)).combined else {
            throw Problem("People are too many to save. Nothing was changed.")
        }
        return peopleMagic+box
    }
    static func openPeople(_ file: Data,key: SymmetricKey,envelope: DeviceFile) throws -> SharingBook {
        guard file.starts(with:peopleMagic), file.count > peopleMagic.count+28 else { throw Problem("People cannot be read.") }
        var clear = try AES.GCM.open(AES.GCM.SealedBox(combined:file.dropFirst(peopleMagic.count)),using:key,authenticating:peopleHeader(envelope))
        defer { clear.resetBytes(in:0..<clear.count) }
        return try JSONDecoder().decode(SharingBook.self,from:clear)
    }
    // The book beside this vault. None, or one that cannot be read, is an empty one: the vault opens all the same.
    static func people(in folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey) -> SharingBook {
        guard folder.has(folder.people), let data = try? readLimited(folder.people) else { return SharingBook() }
        return (try? openPeople(data,key:key,envelope:envelope)) ?? SharingBook()
    }
    // Whether keepPeople would write anything: the book differs from the file, or the file cannot be read.
    static func peopleDiffer(_ book: SharingBook,in folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey) -> Bool {
        guard folder.has(folder.people) else { return !book.isEmpty }
        guard let data = try? readLimited(folder.people), let old = try? openPeople(data,key:key,envelope:envelope) else { return true }
        return old != book
    }
    // In a save, while holding the lock: only when it differs from what is there.
    static func keepPeople(_ book: SharingBook,in folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey) throws {
        let there = folder.has(folder.people)
        guard there || !book.isEmpty else { return }
        var unreadable = false
        if there {
            if let data = try? readLimited(folder.people), let old = try? openPeople(data,key:key,envelope:envelope) {
                if old == book { return }
            } else { unreadable = true }
        }
        if unreadable { try folder.setAside(folder.people,Int(Date().timeIntervalSince1970)) }
        if book.isEmpty { try folder.remove(folder.people); return }
        let data = try sealPeople(book,key:key,envelope:envelope)
        guard try openPeople(data,key:key,envelope:envelope) == book else { throw Problem("People could not be verified. Nothing was changed.") }
        try folder.replace(folder.people,with:data)
    }
}

extension VaultBody {
    // The item as it leaves: its words as kept, fields that this version does not know included, and its pictures.
    func leaving(_ id: UUID) throws -> (words: [String:JSON],photos: [PhotoEntry]) {
        guard let record = record(id), record.standing == .list, let words = record.words.newest?.value else { throw Problem("This item is not in the list anymore.") }
        guard !record.isNewer else { throw Problem.newer }
        return (words,record.here)
    }
    // A share added as a new item with a new ID, its pictures and files sealed again like any new ones. Nothing that is here
    // changes. The share is remembered in the same save, so this device and every other device of the owner (through
    // iCloud, SharingBook.taken) refuse it from then on.
    func taking(_ received: ReceivedShare,as id: UUID,adding photos: [Adding],holding: [UUID:PhotoFile.Holds] = [:],now: Int) throws -> VaultBody {
        guard sharing.taken[received.id] == nil else { throw ShareRefusal.taken }
        let failed = Problem("This item could not be added. Nothing was changed. Try again.")
        guard record(id) == nil else { throw failed }
        var item = received.item
        (item.id,item.photos,item.shown) = (id,[],nil)
        var next = try saving(item,adding:photos,holding:holding,now:now)
        // The words as they came, so that what a newer TouchSafe wrote is kept as it is.
        guard let i = next.items.firstIndex(where:{ $0.id == id }), next.items[i].text.count == 1 else { throw failed }
        next.items[i].text[0].value = Record.words(item,over:received.content.words)
        next.sharing.taken[received.id] = received.until
        return next
    }
    // The books of the owner's other devices, from their iCloud files.
    func sharingCombined(with news: [News],now: Int) -> VaultBody {
        var next = self
        next.sharing = sharing.merged(with:news.filter { $0.body.device != device }.compactMap(\.sharing),now:now)
        return next
    }
}

extension ReceivedShare {
    // What `take` needs, with the pictures as they came: for a vault that cleans nothing, such as the tests. The app cleans
    // each picture first (services.pictures.clean), as every picture that comes in.
    var asTheyCame: [NewPhoto] {
        content.pictures.map { one in one.file.map { NewPhoto.file(one.data,name:$0.name,type:$0.type) } ?? NewPhoto(picture:CleanPicture(jpeg:one.data,width:one.width,height:one.height),side:one.side) }
    }
}

// The defaults are for a vault without its own file, such as the demos: nothing is remembered, and sharing is not offered.
extension VaultSession {
    func shareItem(_ id: UUID,pictures: Bool,files: Bool) async throws -> ShareItem {
        guard let item = await items().first(where:{ $0.id == id }), !item.newer else { throw Problem("This item is not in the list anymore.") }
        var parts = ShareItem(words:Record.words(item))
        try ShareItem.fits(item.photos,files:files)
        for photo in item.photos where photo.isPicture ? pictures : files && photo.file != nil {
            let data = try await self.photo(photo.id)
            parts.pictures.append(SharedPicture(data:data,side:photo.file == nil ? photo.side : .other,width:photo.width,height:photo.height,file:photo.file.map { FileInfo(name:$0.name,type:$0.type,size:data.count) }))
        }
        return parts
    }
    func people() async -> SharingBook { SharingBook() }
    func sharing<T: Sendable>(_ work: @escaping @Sendable (_ book: SharingBook,_ device: UUID,_ now: Int) throws -> (T,SharingBook)) async throws -> T {
        throw Problem("Sharing is not available here.")
    }
    func take(_ received: ReceivedShare,as id: UUID,adding: [NewPhoto]) async throws -> [Item] {
        var item = received.item
        (item.id,item.shown) = (id,nil)
        return try await save(item,adding:adding)
    }

    // The steps of the screens, each one save.
    func adoptKeys(_ me: ShareDevice) async throws {
        try await sharing { book,_,_ in ((),try PersonShare.adopt(book,me:me,create:false)) }
    }
    func setName(_ typed: String) async throws {
        try await sharing { book,device,_ in ((),try PersonShare.name(typed,in:book,device:device)) }
    }
    func myCard(_ me: ShareDevice) async throws -> PersonCard {
        try await sharing { book,_,now in try PersonShare.myCard(book,me:me,now:now) }
    }
    func reply(to card: PersonCard,me: ShareDevice) async throws -> PersonCard {
        try await sharing { book,_,now in try PersonShare.reply(to:card,in:book,me:me,now:now) }
    }
    func addPerson(_ card: PersonCard,proven: Bool,name: String? = nil) async throws -> UUID {
        try await sharing { book,device,now in
            let (next,id) = try PersonShare.add(card,proven:proven,name:name,in:book,device:device,now:now)
            return (id,next)
        }
    }
    func renamePerson(_ id: UUID,to typed: String) async throws {
        try await sharing { book,device,_ in ((),try PersonShare.rename(id,to:typed,in:book,device:device)) }
    }
    func removePerson(_ id: UUID) async throws {
        try await sharing { book,device,_ in ((),PersonShare.remove(id,in:book,device:device)) }
    }
    func sealShare(_ item: UUID,choice: ShareChoice,for person: UUID,me: ShareDevice) async throws -> Data {
        var parts = try await shareItem(item,pictures:choice.pictures,files:choice.files)
        parts.words = choice.applied(to:parts.words)
        let ready = parts
        return try await sharing { book,_,now in try PersonShare.seal(ready,for:person,in:book,me:me,now:now) }
    }
    func openShare(_ file: Data,me: ShareDevice) async throws -> ReceivedShare {
        try await sharing { book,device,now in try PersonShare.open(file,in:book,me:me,device:device,now:now) }
    }
}

extension VaultVisit {
    func shareItem(_ id: UUID,pictures: Bool,files: Bool) async throws -> ShareItem {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (words,photos) = try body.leaving(id)
        var parts = ShareItem(words:words)
        let infos = photos.map(\.info)
        // Pictures count too: many of them together can be over 100 MB as well, and they are never read then.
        try ShareItem.fits(photos,pictures:pictures,files:files)
        // In memory only, as for the viewer. Before anything is read, the size is known to fit.
        for (photo,info) in zip(photos,infos) where info.isPicture ? pictures : files && info.file != nil {
            let data = try PhotoStore.read(photo,in:folder)
            parts.pictures.append(SharedPicture(data:data,side:info.file == nil ? info.side : .other,width:info.width,height:info.height,file:info.file.map { FileInfo(name:$0.name,type:$0.type,size:data.count) }))
        }
        return parts
    }
    func people() async -> SharingBook { body.sharing }
    func sharing<T: Sendable>(_ work: @escaping @Sendable (_ book: SharingBook,_ device: UUID,_ now: Int) throws -> (T,SharingBook)) async throws -> T {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (answer,book) = try work(body.sharing,body.device,clock())
        if book != body.sharing {
            var next = body
            next.sharing = book
            try upkeep.save(next,into:&kept)
            if body.own.secret != nil { memory.unsent = true }
        }
        return answer
    }
    func take(_ received: ReceivedShare,as id: UUID,adding: [NewPhoto]) async throws -> [Item] {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (sealed,holding) = try adding.sealed()          // a file as a file, see Core/Files.swift
        try upkeep.save(body.taking(received,as:id,adding:sealed,holding:holding,now:clock()),adding:sealed.map(\.photo),into:&kept)
        if body.own.secret != nil { memory.unsent = true }
        return body.list
    }
}

extension SharingBook {
    // Inside the iCloud file. A record that cannot be read is none, and costs nothing else in the file.
    init?(_ json: JSON) {
        guard let data = try? JSONEncoder().encode(json), let book = try? JSONDecoder().decode(SharingBook.self,from:data) else { return nil }
        self = book
    }
    var json: JSON? { (try? JSONEncoder().encode(self)).flatMap { try? JSONDecoder().decode(JSON.self,from:$0) } }
}
