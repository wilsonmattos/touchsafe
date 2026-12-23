import Darwin
import Foundation

let sizeLimit = 48 * 1024 * 1024

// One piece of a file. The system hands it over for later release, so without a pool of its own every piece would
// stay in memory until the whole work ends: 500 MB for an export of 500 MB.
func readPiece(_ handle: FileHandle,upTo count: Int) throws -> Data? { try autoreleasepool { try handle.read(upToCount:count) } }

func readLimited(_ url: URL,limit: Int = sizeLimit) throws -> Data {
    let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= limit
        else { throw Problem("This file is empty, too large or not a file.") }
    let f = try FileHandle(forReadingFrom:url)
    defer { try? f.close() }
    var bytes = Data()
    bytes.reserveCapacity(size)         // growing step by step leaves the smaller blocks behind, 500 MB for 500 MB of pictures
    while let part = try readPiece(f,upTo:1 << 20), !part.isEmpty {
        bytes.append(part)
        guard bytes.count <= limit else { throw Problem("File is too large.") }
    }
    return bytes
}

// Every point of a save where the app can end. Tests end it at each of them.
enum Step: String, CaseIterable, Sendable {
    case photoWaiting, photoChecked         // a new photo is written, and it opens
    case previousReady, previousWritten     // the copy of the vault from before
    case vaultReady, vaultWritten
    case photoNamed
    case photoErased                        // one after the other, only because of a deletion
}

// The files of one vault, and the only place where they are written.
//   vault.v1, vault.previous     one step each: first complete beside it as `.new`, then renamed
//   Photos/<ID>                  a finished photo. Only `erase` erases one, see VaultUpkeep
//   Photos/<ID>.waiting          a photo that is being saved
struct VaultFolder: Sendable {
    let url: URL
    var reached: @Sendable (Step) -> Void = { _ in }
    #if os(iOS)
    private static let writing: Data.WritingOptions = .completeFileProtection       // unreadable while the device is locked
    #else
    private static let writing: Data.WritingOptions = []        // a Mac refuses the other one
    #endif
    private var files: FileManager { .default }

    var vault: URL { url.appendingPathComponent("vault.v1") }
    var previous: URL { url.appendingPathComponent("vault.previous") }
    var people: URL { url.appendingPathComponent("people.v1") }      // People of sharing, see Core/ShareVault.swift
    var photos: URL { url.appendingPathComponent("Photos",isDirectory:true) }
    func photo(_ id: UUID) -> URL { photos.appendingPathComponent(id.uuidString) }
    func waiting(_ id: UUID) -> URL { photo(id).appendingPathExtension("waiting") }
    private func new(_ file: URL) -> URL { file.appendingPathExtension("new") }
    func has(_ file: URL) -> Bool { files.fileExists(atPath:file.path) }
    func vaultBytes() throws -> Data? { has(vault) ? try readLimited(vault) : nil }

    func prepare() throws {
        eraseLeftovers()
        // Both folders for the owner alone, also one that an earlier build made with the usual rights. Created one
        // after the other because only the last folder of a path gets the attributes.
        for folder in [url,photos] {
            try files.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            // Only the rights of others are taken away. The owner gets none: a folder that cannot be written just now
            // must stay so, or a vault would be written where the system had said no.
            let mode = (try files.attributesOfItem(atPath:folder.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o700
            if mode & 0o077 != 0 { try files.setAttributes([.posixPermissions:mode & 0o700],ofItemAtPath:folder.path) }
        }
        // Only this device can open the files, so a copy in a device backup helps nobody.
        // Failing here must not stand between a person and the items. The next visit tries again.
        var values = URLResourceValues(), marked = url
        values.isExcludedFromBackup = true
        try? marked.setResourceValues(values)
    }

    // One at a time, also between two windows or two programs. The system lets go of it when the app ends.
    func locked<T>(_ work: () throws -> T) throws -> T {
        let fd = Darwin.open(url.appendingPathComponent("writer.lock").path,O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC,0o600)
        guard fd >= 0 else { throw Problem("Could not open the vault lock. Nothing was changed.") }
        defer { Darwin.close(fd) }
        guard flock(fd,LOCK_EX | LOCK_NB) == 0 else { throw Problem("Another change is in progress. Try again.") }
        return try work()
    }

    // Call the rest only while holding the lock.

    // Complete, or as it was before.
    func replace(_ file: URL,with data: Data,_ ready: Step,_ written: Step) throws {
        try put(data,at:new(file))
        reached(ready)
        guard Darwin.rename(new(file).path,file.path) == 0 else { throw Problem("The vault could not be written. Nothing was changed.") }
        reached(written)
    }
    // The same for a file that is no step of a save, such as people.v1.
    func replace(_ file: URL,with data: Data) throws {
        try put(data,at:new(file))
        guard Darwin.rename(new(file).path,file.path) == 0 else { throw Problem("A file could not be written. Nothing was changed.") }
    }
    // A file that cannot be read is moved aside under its name and the time, never written over, and never erased.
    func setAside(_ file: URL,_ time: Int) throws {
        var time = time
        func old() -> URL { file.deletingLastPathComponent().appendingPathComponent(file.deletingPathExtension().lastPathComponent+".old-\(time)") }
        while has(old()) { time += 1 }
        try files.moveItem(at:file,to:old())
    }
    func remove(_ file: URL) throws { if has(file) { try files.removeItem(at:file) } }
    // `beside`: a finished one that does not open lies there. It stays until the end of the step, see finish(_:_:).
    func keepWaiting(_ photo: SealedPhoto,beside: Bool = false) throws {
        guard beside || !has(self.photo(photo.id)) else { throw Problem("This photo is here already. Nothing was changed.") }
        try put(photo.file,at:waiting(photo.id))
        reached(.photoWaiting)
        try PhotoStore.check(waiting(photo.id),id:photo.id,key:photo.key)
        reached(.photoChecked)
    }
    func dropWaiting(_ id: UUID) { try? files.removeItem(at:waiting(id)) }
    // The final name. A finished photo that is there already stays.
    func finish(_ id: UUID) {
        if has(photo(id)) { dropWaiting(id) } else { try? files.moveItem(at:waiting(id),to:photo(id)) }
        reached(.photoNamed)
    }
    // The same where one can lie that its key does not open anymore: that one gives way, in one step. One that opens stays.
    func finish(_ id: UUID,_ key: Data) {
        guard has(photo(id)), !opens(id,key) else { finish(id); return }
        if Darwin.rename(waiting(id).path,photo(id).path) != 0 { dropWaiting(id) }
        reached(.photoNamed)
    }
    // A good copy in the place of a finished photo that its key does not open anymore. A damaged one stays while the new one is
    // not proven.
    func mend(_ photo: SealedPhoto) throws {
        guard has(self.photo(photo.id)), !opens(photo.id,photo.key) else { return }
        do { try keepWaiting(photo,beside:true) } catch { dropWaiting(photo.id); throw error }
        finish(photo.id,photo.key)
    }
    // Whether the finished photo is here and its key opens it
    func opens(_ id: UUID,_ key: Data) -> Bool { has(photo(id)) && (try? PhotoStore.check(photo(id),id:id,key:key)) != nil }
    // The finished photos that are here
    func photoIDs() -> Set<UUID> { Set(((try? files.contentsOfDirectory(atPath:photos.path)) ?? []).compactMap(UUID.init(uuidString:))) }
    func erase(_ id: UUID) {
        dropWaiting(id)
        try? files.removeItem(at:photo(id))
        reached(.photoErased)
    }
    // What a save left behind when the app ended. `named`: the photos that the vault on disk names.
    func tidy(named: Set<UUID>) {
        for file in [vault,previous,people] { try? files.removeItem(at:new(file)) }
        for name in (try? files.contentsOfDirectory(atPath:photos.path)) ?? [] where name.hasSuffix(".waiting") {
            guard let id = UUID(uuidString:String(name.dropLast(8))) else { continue }
            if named.contains(id) { finish(id) } else { dropWaiting(id) }
        }
    }
    // The vault and its photos in one step, so one is never without the other.
    func setAside(_ time: Int) throws {
        var time = time
        func old() -> URL { url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent+".old-\(time)",isDirectory:true) }
        while has(old()) { time += 1 }
        try files.moveItem(at:url,to:old())
    }

    // A removed device: the folder leaves its place in one step, then it is erased, with every vault that was set aside beside it.
    // Never while a save holds the lock.
    func erasingAll(_ time: Int) throws {
        if has(url) {
            let gone = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent+".erasing-\(time)-\(UUID().uuidString.prefix(8))",isDirectory:true)
            try locked { try files.moveItem(at:url,to:gone) }
        }
        eraseLeftovers(setAside:true)
    }
    // What an erase left behind when the app ended in the middle. Vaults that were set aside stay, except at an erase.
    func eraseLeftovers(setAside: Bool = false) {
        let parent = url.deletingLastPathComponent(), name = url.lastPathComponent
        for each in (try? files.contentsOfDirectory(atPath:parent.path)) ?? [] where each.hasPrefix(name+".erasing-") || setAside && each.hasPrefix(name+".old-") {
            try? files.removeItem(at:parent.appendingPathComponent(each,isDirectory:true))
        }
    }

    // On the disk when this returns, and as it was given. The vault must not name a photo that a power cut takes.
    private func put(_ data: Data,at file: URL) throws {
        try data.write(to:file,options:Self.writing)
        let fd = Darwin.open(file.path,O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw Problem("A file could not be checked. Nothing was changed.") }
        defer { Darwin.close(fd) }
        // For the owner alone, also when an older file of this name was there. The folder is closed to others already.
        guard fchmod(fd,0o600) == 0 else { throw Problem("A file could not be checked. Nothing was changed.") }
        guard fcntl(fd,F_FULLFSYNC) == 0 || fsync(fd) == 0, try Self.holds(file,data) else {
            throw Problem("A file could not be checked. Nothing was changed.")
        }
    }
}

extension VaultFolder {
    // Whether the file holds exactly these bytes, read a piece at a time, so a large one is not in memory twice.
    static func holds(_ file: URL,_ data: Data) throws -> Bool {
        let handle = try FileHandle(forReadingFrom:file)
        defer { try? handle.close() }
        var at = data.startIndex
        while let part = try readPiece(handle,upTo:1 << 20), !part.isEmpty {
            guard at+part.count <= data.endIndex, data[at..<at+part.count] == part else { return false }
            at += part.count
        }
        return at == data.endIndex
    }
}
