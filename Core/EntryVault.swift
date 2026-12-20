import Foundation

// Share Entry in the vault, see EntryFile.swift. Sending reads one item as it is kept; receiving adds it as a new item
// and notes its share in the same write, so that it is added once. The note travels like a Delete for Good: every
// device of the person learns it and refuses the same share as well.

extension VaultBody {
    // The item as it leaves: its words as kept, fields that this version does not know included, and its pictures.
    func sharing(_ id: UUID) throws -> (words: [String:JSON],photos: [PhotoEntry]) {
        guard let record = record(id), record.standing == .list, let words = record.words.newest?.value else { throw Problem("This item is not in the list anymore.") }
        guard !record.isNewer else { throw Problem.newer }
        return (words,record.here)
    }
    // A new item with a new ID and the pictures that came, sealed like any new ones. Nothing that is here changes.
    func accepting(_ entry: OpenedEntry,as id: UUID,adding photos: [Adding],holding: [UUID:PhotoFile.Holds] = [:],now: Int) throws -> VaultBody {
        guard !accepted.contains(entry.share) else { throw EntryFile.again }
        guard record(id) == nil else { throw Problem("This entry could not be added. Nothing was changed. Try again.") }
        var item = entry.item
        (item.id,item.photos,item.shown) = (id,[],nil)
        var next = try saving(item,adding:photos,holding:holding,now:now)
        // The words as they came, so that what a newer TouchSafe wrote is kept as it is.
        guard let i = next.items.firstIndex(where:{ $0.id == id }), next.items[i].text.count == 1 else { throw Problem("This entry could not be added. Nothing was changed. Try again.") }
        next.items[i].text[0].value = Record.words(item,over:entry.words)
        next.accepted.insert(entry.share)
        return next
    }
}

// The defaults are for a vault without its own file, such as the demos: Add is a save, and nothing is remembered.
extension VaultSession {
    // Pictures and files each when asked for. What only a newer version knows stays here.
    func entry(_ id: UUID,pictures: Bool,files: Bool) async throws -> EntryParts {
        guard let item = await items().first(where:{ $0.id == id }), !item.newer else { throw Problem("This item is not in the list anymore.") }
        var parts = EntryParts(words:Record.words(item))
        try EntryParts.fits(item.photos,files:files)
        for photo in item.photos where photo.isPicture ? pictures : files && photo.file != nil {
            let data = try await self.photo(photo.id)
            parts.pictures.append(EntryPicture(jpeg:data,side:photo.file == nil ? photo.side : .other,width:photo.width,height:photo.height,file:photo.file.map { FileInfo(name:$0.name,type:$0.type,size:data.count) }))
        }
        return parts
    }
    func accept(_ entry: OpenedEntry,as id: UUID,adding: [NewPhoto]) async throws -> [Item] {
        var item = entry.item
        (item.id,item.shown) = (id,nil)
        return try await save(item,adding:adding)
    }
    func hasAccepted(_ share: UUID) async -> Bool { false }
}

extension VaultVisit {
    func entry(_ id: UUID,pictures: Bool,files: Bool) async throws -> EntryParts {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (words,photos) = try body.sharing(id)
        var parts = EntryParts(words:words)
        let infos = photos.map(\.info)
        try EntryParts.fits(infos,files:files)
        // In memory only, as for the viewer. Before anything is read, the size is known to fit.
        for (photo,info) in zip(photos,infos) where info.isPicture ? pictures : files && info.file != nil {
            let data = try PhotoStore.read(photo,in:folder)
            parts.pictures.append(EntryPicture(jpeg:data,side:info.file == nil ? info.side : .other,width:info.width,height:info.height,file:info.file.map { FileInfo(name:$0.name,type:$0.type,size:data.count) }))
        }
        return parts
    }
    func accept(_ entry: OpenedEntry,as id: UUID,adding: [NewPhoto]) async throws -> [Item] {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (sealed,holding) = try adding.sealed()          // a file as a file, see Core/Files.swift
        try upkeep.save(body.accepting(entry,as:id,adding:sealed,holding:holding,now:clock()),adding:sealed.map(\.photo),into:&kept)
        if body.own.secret != nil { memory.unsent = true }
        return body.list
    }
    func hasAccepted(_ share: UUID) async -> Bool { body.accepted.contains(share) }
}

extension EntryParts {
    // The files that are known to be too large together, refused before any of them is read. Pictures are 10 MB at most each,
    // and the whole file is checked again once sealed.
    static func fits(_ photos: [PhotoInfo],files: Bool) throws {
        let known = files ? photos.compactMap(\.file?.size).reduce(0,+) : 0
        guard known <= EntryFile.most else { throw EntryFile.tooLarge }
    }
}
