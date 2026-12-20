import CryptoKit
import Foundation

// A photo as it lies on the disk, with the one key that opens it.
struct SealedPhoto: Sendable { let id: UUID, key: Data, file: Data }

// Each photo is its own file with its own random key, see Design/PHOTOS.md.
// The file: the header, then AES-256-GCM of the JPEG. Header and ID are authenticated with it.
//
// A file besides the pictures (Core/Files.swift) is sealed in pieces of 1 MiB, each with AES-256-GCM under the file's
// own key: `TouchSafe/file/1`, then for each piece its sealed bytes and its tag. The nonce is the number of the piece,
// which is safe because the key seals this one file once. Each piece authenticates the header, the ID, its number and
// whether it is the last, so pieces cannot be moved, left out, cut off or put under another ID. So a file of 50 MB is
// checked and opened piece by piece, and nothing needs the memory of the whole file twice.
enum PhotoStore {
    static let header = Data("TouchSafe/photo/1\n".utf8)
    static let limit = 10_000_000       // bytes of one sealed photo. A file may be larger, see PhotoStore.largest
    static let extra = header.count+28  // what sealing adds
    static let fileHeader = Data("TouchSafe/file/1\n".utf8)
    static let piece = 1 << 20          // bytes of one piece of a file, before sealing
    private static let tag = 16
    private static func bound(_ id: UUID) -> Data { header + withUnsafeBytes(of:id.uuid) { Data($0) } }
    private static let damaged = Problem("This photo cannot be opened. Its file is damaged.")

    // `limit`: of the sealed file. A picture has 10 MB, see Core/Files.swift for a file.
    static func seal(_ jpeg: Data,id: UUID = UUID(),limit: Int = limit) throws -> SealedPhoto {
        guard !jpeg.isEmpty, jpeg.count+extra <= limit else { throw Problem(limit > Self.limit ? Files.tooLarge : "This photo is too large to save.") }
        let key = SymmetricKey(size:.bits256)
        guard let box = try AES.GCM.seal(jpeg,using:key,authenticating:bound(id)).combined else { throw Problem("The photo could not be sealed.") }
        return SealedPhoto(id:id,key:key.withUnsafeBytes { Data($0) },file:header+box)
    }
    // Either kind, whole, in memory.
    static func open(_ file: Data,id: UUID,key: Data) throws -> Data {
        if file.starts(with:fileHeader) {
            var clear = Data()
            clear.reserveCapacity(max(0,clearSize(ofFile:file.count)))
            try pieces(file.count,id:id,key:key,read:{ file.subdata(in:file.startIndex+$0..<file.startIndex+$0+$1) }) { clear.append($0) }
            return clear
        }
        guard file.count > extra, file.starts(with:header),
              let box = try? AES.GCM.SealedBox(combined:file.dropFirst(header.count)),
              let jpeg = try? AES.GCM.open(box,using:SymmetricKey(data:key),authenticating:bound(id)) else { throw damaged }
        return jpeg
    }
    // That it opens, without keeping what is inside: a file costs one piece of memory, wherever it lies.
    static func check(_ file: Data,id: UUID,key: Data) throws {
        if file.starts(with:fileHeader) { try pieces(file.count,id:id,key:key,read:{ file.subdata(in:file.startIndex+$0..<file.startIndex+$0+$1) }) { _ in } }
        else { _ = try open(file,id:id,key:key) }
    }
    static func check(_ url: URL,id: UUID,key: Data) throws {
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        let size = Int(try handle.seekToEnd())
        guard size > 0, size <= largest else { throw damaged }
        func read(_ at: Int,_ count: Int) throws -> Data {
            try handle.seek(toOffset:UInt64(at))
            var bytes = Data()
            bytes.reserveCapacity(count)        // a picture is read whole: grown step by step it leaves its smaller blocks behind, 500 MB for 500 MB of pictures
            while bytes.count < count, let part = try readPiece(handle,upTo:min(1 << 20,count-bytes.count)), !part.isEmpty { bytes.append(part) }
            guard bytes.count == count else { throw damaged }
            return bytes
        }
        try check(size:size,id:id,key:key,read:read)
    }
    // From anywhere that can give a part of it: `read(at, count)`.
    static func check(size: Int,id: UUID,key: Data,read: (Int,Int) throws -> Data) throws {
        guard size > 0, size <= largest else { throw damaged }
        if try read(0,min(size,fileHeader.count)) == fileHeader { try pieces(size,id:id,key:key,read:read) { _ in } }
        else { _ = try open(read(0,size),id:id,key:key) }
    }
    // In memory only. The waiting name counts too: the app may have ended before the last step of a save.
    static func read(_ entry: PhotoEntry,in folder: VaultFolder) throws -> Data {
        try open(sealedBytes(entry,in:folder),id:entry.id,key:entry.key!)
    }
    // A new ID and key for the same picture or file, sealed the way it was.
    static func sealAgain(_ file: Data,id: UUID,key: Data) throws -> SealedPhoto {
        let clear = try open(file,id:id,key:key)
        return file.starts(with:fileHeader) ? try sealFile(clear) : try seal(clear,limit:largest)
    }
    // As it lies here, sealed. The waiting name counts too.
    static func sealedBytes(_ entry: PhotoEntry,in folder: VaultFolder) throws -> Data {
        let file = [folder.photo(entry.id),folder.waiting(entry.id)].first(where:folder.has)
        guard let file else { throw Problem("This photo is not on this device yet.") }
        guard entry.key != nil else { throw Problem("This photo was deleted.") }
        return try readLimited(file,limit:largest)
    }

    // A file, in pieces.
    static func pieces(_ clear: Int) -> Int { max(1,(clear+piece-1)/piece) }
    static func sealedSize(ofFile clear: Int) -> Int { fileHeader.count+clear+tag*pieces(clear) }
    static func clearSize(ofFile sealed: Int) -> Int {
        let body = sealed-fileHeader.count
        return body-tag*((body+piece+tag-1)/(piece+tag))
    }
    static func sealFile(_ data: Data,id: UUID = UUID()) throws -> SealedPhoto {
        guard !data.isEmpty, data.count <= fileLimit else { throw Problem(Files.tooLarge) }
        let key = SymmetricKey(size:.bits256), count = pieces(data.count)
        var file = Data()
        file.reserveCapacity(sealedSize(ofFile:data.count))
        file.append(fileHeader)
        for n in 0..<count {
            let part = data.subdata(in:data.startIndex+n*piece..<data.startIndex+min(data.count,(n+1)*piece))
            let box = try AES.GCM.seal(part,using:key,nonce:nonce(n),authenticating:bound(id,n,last:n == count-1))
            file.append(box.ciphertext); file.append(box.tag)
        }
        return SealedPhoto(id:id,key:key.withUnsafeBytes { Data($0) },file:file)
    }
    private static func nonce(_ n: Int) -> AES.GCM.Nonce { try! AES.GCM.Nonce(data:Data(count:4)+withUnsafeBytes(of:UInt64(n).bigEndian) { Data($0) }) }
    private static func bound(_ id: UUID,_ n: Int,last: Bool) -> Data {
        fileHeader+withUnsafeBytes(of:id.uuid) { Data($0) }+withUnsafeBytes(of:UInt64(n).bigEndian) { Data($0) }+Data([last ? 1 : 0])
    }
    // Each piece in its order, opened, to `each`. The first one that does not open ends it.
    private static func pieces(_ size: Int,id: UUID,key: Data,read: (Int,Int) throws -> Data,_ each: (Data) throws -> Void) throws {
        let whole = piece+tag, body = size-fileHeader.count
        guard key.count == 32, body > tag, try read(0,fileHeader.count) == fileHeader else { throw damaged }
        let count = (body+whole-1)/whole, key = SymmetricKey(data:key)
        for n in 0..<count {
            let at = fileHeader.count+n*whole, length = min(whole,size-at)
            guard length > tag else { throw damaged }
            try autoreleasepool {
                let bytes = try read(at,length)
                guard let box = try? AES.GCM.SealedBox(nonce:nonce(n),ciphertext:bytes.prefix(length-tag),tag:bytes.suffix(tag)),
                      let clear = try? AES.GCM.open(box,using:key,authenticating:bound(id,n,last:n == count-1)) else { throw damaged }
                try each(clear)
            }
        }
    }
}
