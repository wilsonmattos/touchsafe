import CryptoKit
import Foundation

// What this device keeps in its own Keychain about its vault, see KeychainNote. Tests bring their own.
struct NoteKeeper: Sendable {
    var read: @Sendable () throws -> KeychainNote?
    var write: @Sendable (KeychainNote) throws -> Void
    var remove: @Sendable () throws -> Void = {}        // a removed device erases itself, see DeviceVaultService.eraseHere
    static let none = NoteKeeper(read:{ nil },write:{ _ in })
}

// A note is there but is not ours or is damaged. Different from a Keychain that cannot be reached: this one is
// known to be useless, so the next write replaces it instead of leaving it to hide the older-vault check for good.
struct NoteMalformed: Error, Equatable {}

// The vault in memory and the bytes of its file. They belong together.
struct Kept: Sendable { var body: VaultBody, disk: Data? }

// What is done at every opening and after every change while iCloud is off, see "The Trash and the end of a photo"
// in Design/PHOTOS.md. Every step can be the last one when the app ends, and the next opening goes on from there.
// Trouble in here never keeps a vault closed: whatever did not work waits for the next time.
struct VaultUpkeep: Sendable {
    let folder: VaultFolder, envelope: DeviceFile, key: SymmetricKey
    let clock: @Sendable () -> Int, note: NoteKeeper

    // An older vault takes a new name before anything writes it. Then the days of the Trash are counted.
    // `old`: it was read from the format of build 1.0.19. That vault stays beside the new one as vault.previous.
    func open(_ kept: inout Kept,old: Bool) {
        var next = kept.body
        let remembered = try? note.read()
        // A new vault has a new name already. It only remembers the earlier ones.
        if next.needsNewName(nil,remembered) { next = next.renamed(kept.disk == nil ? next.device : UUID(),remembered) }
        next = next.settled(now:clock(),before:next)
        // An empty vault is not written before there is something in it.
        guard kept.disk != nil else { kept.body = next; return }
        if next != kept.body || old {
            // Written or not, what counts here is the vault as it has to be. Every save writes all of it.
            guard let disk = try? DeviceVault.write(next,in:folder,envelope:envelope,key:key,expecting:kept.disk,keepPrevious:old) else { kept.body = next; return }
            kept = Kept(body:next,disk:disk)
        }
        remember(kept.body)
        finish(&kept)
    }
    func save(_ next: VaultBody,adding photos: [SealedPhoto] = [],keepPrevious: Bool = false,into kept: inout Kept) throws {
        guard next != kept.body else { return }
        // Memory follows the file, never the other way around.
        try written(next,DeviceVault.write(next,adding:photos,in:folder,envelope:envelope,key:key,expecting:kept.disk,keepPrevious:keepPrevious),&kept)
    }
    func written(_ next: VaultBody,_ disk: Data,_ kept: inout Kept) {
        kept = Kept(body:next,disk:disk)
        remember(next)
        finish(&kept)
    }
    // It never goes down. What cannot be read now is not written over either.
    private func remember(_ body: VaultBody) {
        let old: KeychainNote?
        // A damaged note counts as none, so it is replaced by one from this vault. Any other trouble leaves the Keychain alone.
        do { old = try note.read() } catch is NoteMalformed { old = nil } catch { return }
        var next = body.remembered
        if let old, old.device == next.device { next.count = max(old.count,next.count) }
        if next != old { try? note.write(next) }
    }
    // The rest of Delete for Good, in its order, and the end of the 30 days.
    private func finish(_ kept: inout Kept) {
        guard previousIsClean(kept) else { return }
        // With iCloud on the rest asks the other devices first, see CloudRound.swift.
        guard kept.body.own.secret == nil else { return }
        // Daily copies are only in iCloud. A vault that was never connected has none that could hold a photo.
        if kept.body.own.unclean, kept.body.own.account == nil {
            let next = kept.body.noting { $0.unclean = false }
            guard let disk = try? DeviceVault.write(next,in:folder,envelope:envelope,key:key,expecting:kept.disk) else { return }
            kept = Kept(body:next,disk:disk)
        }
        erase(kept.body.photosToErase(here:folder.photoIDs(),nil),by:kept)
    }
    // A photo from iCloud that opens with its key. Written as every other: first under a waiting name, then the final one.
    func receive(_ photo: SealedPhoto) throws {
        try folder.locked { if !folder.has(folder.photo(photo.id)) { try folder.keepWaiting(photo); folder.finish(photo.id) } }
    }
    // Only by the vault that is on the disk: another window may have put a photo back.
    func erase(_ gone: Set<UUID>,by kept: Kept) {
        guard !gone.isEmpty else { return }
        try? folder.locked {
            guard try folder.vaultBytes() == kept.disk else { return }
            for id in gone.sorted(by:{ $0.uuidString < $1.uuidString }) { folder.erase(id) }
        }
    }
    // Only news from another device replaces vault.previous. Without any it would keep
    // the words and the keys of what is over after 30 days for good.
    private func holdsOver(_ previous: VaultBody,_ body: VaultBody) -> Bool {
        previous.items.contains { old in
            guard let now = body.record(old.id) else { return false }
            return now.words.isEmpty && !old.words.isEmpty
                || old.photos.contains { photo in photo.file != nil && now.photos.contains { $0.id == photo.id && $0.file == nil } }
        }
    }
    // Whether vault.previous holds nothing anymore that was deleted for good or whose days are over.
    func previousIsClean(_ kept: Kept) -> Bool {
        // Most vaults have nothing that could be over.
        guard !kept.body.good.isEmpty || kept.body.items.contains(where:{ $0.words.isEmpty || $0.photos.contains { $0.file == nil } }) else { return true }
        guard folder.has(folder.previous), let disk = kept.disk else { return true }
        var previous: VaultBody?
        do { previous = try DeviceVault.read(DeviceFile.read(readLimited(folder.previous)),key:key) }
        catch let trouble as CocoaError where trouble.code != .coderReadCorrupt && trouble.code != .coderInvalidValue { return false }      // out of reach for a moment
        catch {}                                                                // it can never be read
        guard kept.body.replacesPrevious(previous) || previous.map({ holdsOver($0,kept.body) }) ?? false else { return true }
        do {
            try folder.locked {
                guard try folder.vaultBytes() == disk else { throw Problem("The vault changed in another window.") }
                try folder.replace(folder.previous,with:disk,.previousReady,.previousWritten)
            }
            return true
        } catch { return false }
    }
}
