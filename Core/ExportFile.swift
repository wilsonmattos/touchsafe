import CryptoKit
import Foundation

// One file with all text and pictures and a password of its own, see "Export and import" in Design/PHOTOS.md.
//
//   TouchSafe/export/1, 32 bytes of salt, 8 bytes with the size of the list, the sealed list, the sealed pictures
//
// The list holds the items as the vault does, so the key of every picture is in there. The pictures follow in the
// order of the list, byte for byte as they lie in the folder of the vault. Nobody needs more than one at a time.
enum Export {
    static let family = Data("TouchSafe/export/".utf8), header = family+Data("1\n".utf8)
    static let fileEnding = "touchsafe"
    static let least = 12                       // characters of a password

    // Between 0 and 1. The answer false ends the work, and then nothing has happened.
    typealias Progress = @Sendable (Double) -> Bool

    // The same for what was typed and what was pasted
    static func tidy(_ password: String) -> String { CardWords.edges(password).precomposedStringWithCanonicalMapping }
    // What is wrong with a new File Password. nil: nothing. Whether it is the Recovery Key is for the vault to say.
    static func problem(_ password: String,_ again: String) -> String? {
        let (one,two) = (tidy(password),tidy(again))
        if one.count < least || Set(one).count < 6 { return "Use at least \(least) characters, and not the same few again and again." }
        if one.utf8.count > 1024 { return "This File Password is too long." }
        if two.isEmpty { return "Enter the File Password a second time." }
        return one == two ? nil : "The two File Passwords are not the same."
    }
    static let isBackupPassword = Problem("This is your Recovery Key. Choose another File Password, so that whoever finds one of them cannot open both.")

    // As for the files in iCloud, with the same fixed cost
    static func key(_ password: String,salt: Data) throws -> SymmetricKey {
        let words = tidy(password)
        guard !words.isEmpty, words.utf8.count <= 1024 else { throw Problem("Enter the File Password.") }
        return SymmetricKey(data:try CloudFile.derive(words,salt:salt))
    }
    static func bytes(_ n: Int) -> Data { withUnsafeBytes(of:UInt64(n).bigEndian) { Data($0) } }
}

// What is in a finished file, and what is not.
struct ExportReport: Equatable, Sendable {
    var items = 0, pictures = 0, size = 0
    var missing: [String] = []          // each picture that is not on this device: "Front picture of Harbor Bank"
    var newer = 0                       // items and pictures that only a newer version of the app can read
}

extension Record {
    var title: String { item.shownTitle }
    func name(of photo: PhotoInfo) -> String { "\(item.label(of:photo)) of \(title)" }
}

// Everything that goes into one file, taken from the vault at one moment. It holds the keys, so it goes with the work.
struct ExportJob: Sendable {
    let records: [Record], newer: Int, reader: Int, folder: VaultFolder
    init(_ body: VaultBody,in folder: VaultFolder) {
        records = body.dailyCopy.items          // what is in the list, without the Trash
        newer = body.strange.count+records.reduce(0) { $0+$1.strange.count }
        reader = body.reader
        self.folder = folder
    }
    // Writes beside `file`, reads everything back, and only then gives it its name. Trouble leaves no file behind.
    func write(to file: URL,password: String,_ progress: Export.Progress) throws -> ExportReport {
        try offMain()
        let total = Double(max(1,records.flatMap(\.photos).reduce(0) { $0+($1.file?.size ?? 0) })*3)
        var done = 0.0, report = ExportReport(items:records.count,newer:newer), list = records
        func step(_ bytes: Int) throws { done += Double(bytes); guard progress(min(0.99,done/total)) else { throw CancellationError() } }

        // Each picture has to be here and to open. What does not is named, and the file says so as well.
        for r in list.indices {
            list[r].strange = []
            for p in list[r].photos.indices {
                let photo = list[r].photos[p]
                let size = autoreleasepool { try? Self.checked(photo,folder) }
                if let size, let file = photo.file {
                    list[r].photos[p].file = file.resealed(key:file.key,size:size)        // what it holds goes along
                    report.pictures += 1
                } else { report.missing.append(list[r].name(of:photo.info)); list[r].photos[p].file = nil }
                try step(photo.file?.size ?? 0)
            }
        }
        var clear = try JSONEncoder().encode(JSON.object(Format.numbers(reader).merging(["items":.list(list.map(\.json))]) { $1 }))
        defer { clear.resetBytes(in:0..<clear.count) }
        guard clear.count <= sizeLimit else { throw Problem("There is too much text for one file.") }
        let salt = SymmetricKey(size:.bits256).withUnsafeBytes { Data($0) }
        let start = Export.header+salt+Export.bytes(clear.count+28)
        guard let box = try AES.GCM.seal(clear,using:Export.key(password,salt:salt),authenticating:start).combined else { throw Problem("The list could not be sealed.") }

        let waiting = file.appendingPathExtension("part"), files = FileManager.default
        try files.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? files.removeItem(at:waiting)
        // Everything in it is sealed, so it needs no protection by the system that would stop its upload later.
        guard files.createFile(atPath:waiting.path,contents:nil,attributes:[.posixPermissions:0o600]) else { throw Problem("The file could not be written.") }
        do {
            let out = try FileHandle(forWritingTo:waiting)
            defer { try? out.close() }
            try out.write(contentsOf:start+box)
            for photo in list.flatMap(\.photos) where photo.file != nil {
                try autoreleasepool {
                    let sealed = try Self.sealed(photo,folder)
                    guard sealed.count == photo.file!.size else { throw Problem("A picture changed meanwhile. Try again.") }
                    try out.write(contentsOf:sealed)
                }
                try step(photo.file!.size)
            }
            try out.synchronize()
            // As an import would read it
            let check = try ExportSource(waiting).open(password) { progress(min(0.99,(2+$0)/3)) }
            guard check.records == list else { throw Problem("The file did not come out right. Try again.") }
            report.size = check.source.size
            guard rename(waiting.path,file.path) == 0 else { throw Problem("The file could not be written.") }
        } catch { try? files.removeItem(at:waiting); throw error }
        _ = progress(1)
        return report
    }
    // Its size, once it is proven to open where it lies
    private static func checked(_ photo: PhotoEntry,_ folder: VaultFolder) throws -> Int {
        guard let key = photo.key, let file = [folder.photo(photo.id),folder.waiting(photo.id)].first(where:folder.has) else { throw Problem("This photo is not on this device yet.") }
        try PhotoStore.check(file,id:photo.id,key:key)
        return try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
    }
    // As it lies here, and proven to open
    private static func sealed(_ photo: PhotoEntry,_ folder: VaultFolder) throws -> Data {
        guard let key = photo.key, let file = [folder.photo(photo.id),folder.waiting(photo.id)].first(where:folder.has) else { throw Problem("This photo is not on this device yet.") }
        let sealed = try readLimited(file,limit:PhotoStore.largest)
        try PhotoStore.check(sealed,id:photo.id,key:key)
        return sealed
    }
}

// A file that somebody chose, still sealed. It stays open, so it is the same one to the end of the import,
// also when it is moved meanwhile. It may outlive a lock: nothing in it can be read without the password.
final class ExportSource: @unchecked Sendable {
    let name: String, size: Int
    private let handle: FileHandle, lock = NSLock()
    static let damaged = Problem("This file is damaged. Nothing was changed. Try another copy of it.")

    init(_ file: URL) throws {
        name = file.lastPathComponent
        handle = try FileHandle(forReadingFrom:file)
        size = Int(try handle.seekToEnd())
        let start = try read(0,min(size,Export.header.count))
        if start != Export.header {
            guard start.starts(with:Export.family) else { throw Problem("This is not a file that TouchSafe exported. Choose one that ends in .\(Export.fileEnding).") }
            throw Problem("This file was made by a newer version of TouchSafe. Update the app, then try again.")
        }
        // The smallest list there is
        guard size >= Export.header.count+32+8+28 else { throw Self.damaged }
    }
    deinit { try? handle.close() }
    // From a place that the person chose. It may still have to come from iCloud, which takes as long as it takes.
    static func chosen(_ file: URL) throws -> ExportSource {
        try offMain()
        let allowed = file.startAccessingSecurityScopedResource()
        defer { if allowed { file.stopAccessingSecurityScopedResource() } }
        var trouble: NSError?, found: Result<ExportSource,Error> = .failure(Problem("The file could not be opened. Try again."))
        NSFileCoordinator().coordinate(readingItemAt:file,options:[],error:&trouble) { place in found = Result { try ExportSource(place) } }
        if let trouble { throw trouble }
        return try found.get()
    }
    fileprivate func read(_ at: Int,_ count: Int) throws -> Data {
        try lock.withLock {
            try handle.seek(toOffset:UInt64(at))
            var bytes = Data()
            bytes.reserveCapacity(count)            // a piece at a time, so a large file is not in memory twice
            while bytes.count < count, let part = try readPiece(handle,upTo:min(1 << 20,count-bytes.count)), !part.isEmpty { bytes.append(part) }
            guard bytes.count == count else { throw Self.damaged }
            return bytes
        }
    }
    // Looks at every part of the file before anybody takes anything out of it.
    func open(_ password: String,_ progress: Export.Progress) throws -> ExportContents {
        try offMain()
        let front = Export.header.count+32+8, start = try read(0,front)
        let long = start.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard long >= 28, long <= UInt64(sizeLimit+28), Int(long) <= size-front else { throw Self.damaged }
        let box = try read(front,Int(long)), key = try Export.key(password,salt:Data(start.dropFirst(Export.header.count).prefix(32)))
        guard progress(0) else { throw CancellationError() }
        guard var clear = try? AES.GCM.open(AES.GCM.SealedBox(combined:box),using:key,authenticating:start) else {
            throw Problem("The File Password is not right, or the file is damaged. Nothing was changed.")
        }
        defer { clear.resetBytes(in:0..<clear.count) }
        guard let list = (try? JSONDecoder().decode(JSON.self,from:clear))?.fields, let all = list["items"]?.items else { throw Self.damaged }
        guard let reader = try? Format.reader(of:list) else { throw Problem("This file was made by a newer version of TouchSafe. Nothing was changed. Update the app, then try again.") }
        // Its pictures could not be placed either, so nothing is taken from such a file by halves.
        let records = all.compactMap { try? Record($0) }
        guard records.count == all.count, records.allSatisfy(\.strange.isEmpty) else { throw Problem("This file holds items from a newer version of TouchSafe. Nothing was changed. Update the app, then try again.") }
        var place: [UUID:Int] = [:], at = front+Int(long)
        for photo in records.flatMap(\.photos) {
            guard let file = photo.file else { continue }
            guard place[photo.id] == nil, file.size > 0, file.size <= PhotoStore.largest else { throw Self.damaged }
            place[photo.id] = at
            at += file.size
        }
        guard at == size, Set(records.map(\.id)).count == records.count else { throw Self.damaged }
        let contents = ExportContents(source:self,records:records,reader:reader,place:place)
        for photo in records.flatMap(\.photos) where photo.file != nil {
            try autoreleasepool { try contents.check(photo) }
            guard progress(Double(place[photo.id]!+photo.file!.size)/Double(max(1,size))) else { throw CancellationError() }
        }
        return contents
    }
}

// An opened file. It holds the words and the keys of everything in it, so it goes with the visit.
struct ExportContents: Sendable {
    let source: ExportSource, records: [Record]
    let reader: Int                     // what the file said, so that the vault says it too once the items are in it
    fileprivate let place: [UUID:Int]
    // Opened every time: the file can have changed since it was looked at.
    // That it opens where it lies in the file, a piece at a time.
    func check(_ photo: PhotoEntry) throws {
        guard let at = place[photo.id], let file = photo.file else { throw ExportSource.damaged }
        do { try PhotoStore.check(size:file.size,id:photo.id,key:file.key) { try source.read(at+$0,$1) } } catch { throw ExportSource.damaged }
    }
    func sealed(_ photo: PhotoEntry) throws -> SealedPhoto {
        guard let at = place[photo.id], let file = photo.file else { throw ExportSource.damaged }
        let sealed = SealedPhoto(id:photo.id,key:file.key,file:try source.read(at,file.size))
        do { try PhotoStore.check(sealed.file,id:sealed.id,key:sealed.key) } catch { throw ExportSource.damaged }
        return sealed
    }
}
