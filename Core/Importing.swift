import Foundation

// Items from an exported file, see "Export and import" in Design/PHOTOS.md.

// What came in, and what did not.
struct Imported: Equatable, Sendable {
    var items: [UUID] = [], pictures = 0
    var here = 0                        // items that are in the list already. Nothing about them was touched
    var missing: [String] = []          // pictures that the file does not hold: "Front picture of Harbor Bank"
    var aside: [String] = []            // items of which another text went to the Trash
}

// A photo sealed again under a new ID and key, without the bytes of its file
struct Renewed: Equatable, Sendable { let id: UUID, key: Data, size: Int }

extension VaultBody {
    // Every item of the file that is not in the list here. An item has one text: where the file knows more
    // than one, or the Trash here has another one, that waits in the Trash as it does after a choice.
    func bringing(_ records: [Record],renewed: [UUID:Renewed],now: Int) -> (body: VaultBody,brought: Imported) {
        var next = self, brought = Imported()
        for old in records {
            if next.record(old.id)?.standing == .list { brought.here += 1; continue }
            guard let words = old.words.newest else { continue }
            let others = old.words+(next.record(old.id)?.words ?? [])
            let (body,missing) = next.bringing(old,renewed:renewed,now:now)
            next = body
            brought.items.append(old.id)
            brought.pictures += body.record(old.id)?.here.filter { photo in old.photos.contains { $0.id == photo.id || renewed[$0.id]?.id == photo.id } }.count ?? 0
            brought.missing += missing.map(old.name(of:))
            var kept = [words.value]
            for other in others where !kept.contains(other.value) {
                kept.append(other.value)
                next = next.settingAside(other,of:old.id,now:now)
                if !brought.aside.contains(old.title) { brought.aside.append(old.title) }
            }
        }
        return (next,brought)
    }
    private func settingAside(_ text: Change,of item: UUID,now: Int) -> VaultBody {
        let id = Self.own(item,text.mark), pen = Pen(self)
        if let there = record(id), !there.words.isEmpty { return self }
        var next = self
        next.items.removeAll { $0.id == id }
        next.items.append(Record(id:id,text:[pen.change(text.value)],place:[pen.change(["place":.text("trash"),"deleted":.int(now)])]))
        next.seen = pen.seen
        return next.settled(now:now,before:self)
    }
}

extension VaultUpkeep {
    // One picture after the other: first all of them under waiting names, each proven to open, then the vault in
    // one step, then their final names. If anything fails before the vault is written, nothing has happened.
    func importing(_ file: ExportContents,into kept: inout Kept,_ progress: Export.Progress) throws -> Imported {
        let body = kept.body, new = file.records.filter { body.record($0.id)?.standing != .list && !$0.words.isEmpty }
        let photos = new.flatMap(\.photos).filter { $0.standing == .list && $0.file != nil }
        guard !new.isEmpty else { return body.bringing(file.records,renewed:[:],now:clock()).brought }
        let (next,brought,disk) = try folder.locked {
            guard try folder.vaultBytes() == kept.disk else { throw Problem("The vault changed in another window. Nothing was imported. Open it again.") }
            var waiting: [UUID] = [], renewed: [UUID:Renewed] = [:], unsent: Set<UUID> = []
            do {
                for (n,photo) in photos.enumerated() {
                    guard progress(Double(n)/Double(photos.count)) else { throw CancellationError() }
                    try autoreleasepool {
                        let sealed = try file.sealed(photo), mine = folder.photo(photo.id)
                        // The same picture may still lie here, for example in the Trash.
                        let known = body.photo(photo.id).map { $0.key == nil || $0.key == sealed.key } ?? true
                        let lies = folder.has(mine) ? (try? PhotoStore.check(mine,id:photo.id,key:sealed.key)) != nil : nil
                        if !body.good.contains(photo.id), known, lies != false {
                            if lies == nil { waiting.append(photo.id); try folder.keepWaiting(sealed) }
                            unsent.insert(photo.id)
                        } else {
                            // Deleted for good, or something else lies under this name: a new ID and a new key.
                            let again = try PhotoStore.sealAgain(sealed.file,id:sealed.id,key:sealed.key)
                            waiting.append(again.id)
                            try folder.keepWaiting(again)
                            renewed[photo.id] = Renewed(id:again.id,key:again.key,size:again.file.count)
                        }
                    }
                }
                let (next,brought) = body.bringing(file.records,renewed:renewed,now:clock())
                // Nobody knows whether iCloud has them, so they count as never sent.
                var noted = next.noting { $0.unsent.formUnion(unsent.intersection(next.held)) }
                noted.reader = max(noted.reader,file.reader)
                let disk = try DeviceVault.writeLocked(noted,in:folder,envelope:envelope,key:key,expecting:kept.disk)
                waiting.forEach(folder.finish)
                return (noted,brought,disk)
            } catch {
                waiting.forEach(folder.dropWaiting)
                throw error
            }
        }
        written(next,disk,&kept)
        _ = progress(1)
        return brought
    }
}
