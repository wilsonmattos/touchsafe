import Foundation

// What is in the Trash, for the screens. Keys are never in here.
struct Trash: Equatable, Sendable {
    // A deleted item with its pictures, or one picture that was taken out of an item that is still in the list.
    // The picture stands here as an item of its own, under the ID of the picture and without any words.
    struct Thing: Identifiable, Equatable, Sendable {
        let item: Item, owner: UUID?        // the item a picture belongs to
        let days: Int                       // until it goes by itself
        var id: UUID { item.id }
        var isPicture: Bool { owner != nil }
        var left: String { days <= 1 ? "1 day left" : "\(days) days left" }
        var title: String { isPicture ? item.photos.first.map { $0.isPicture ? "\(item.title(of:$0)) picture" : item.title(of:$0) } ?? "Picture" : item.shownTitle }
    }
    var things: [Thing] = []                // what was deleted last comes first
    var isEmpty: Bool { things.isEmpty }
    var items: [Thing] { things.filter { !$0.isPicture } }
    var pictures: [Thing] { things.filter(\.isPicture) }
    subscript(_ id: UUID) -> Thing? { things.first { $0.id == id } }
    // "1 item, 2 pictures and 1 file"
    var count: String {
        func words(_ n: Int,_ one: String) -> [String] { n == 0 ? [] : ["\(n) \(one)\(n == 1 ? "" : "s")"] }
        let parts = words(items.count,"item")+words(pictures.filter { $0.item.photos.first?.isPicture ?? true }.count,"picture")+words(pictures.filter { $0.item.photos.first?.isPicture == false }.count,"file")
        return parts.count < 3 ? parts.joined(separator:" and ") : parts.dropLast().joined(separator:", ")+" and "+parts.last!
    }
}

enum TrashChange: Equatable, Sendable {
    case delete(Item)               // as the person saw it
    case putBack(Trash.Thing), forGood(Trash.Thing)
    case empty(Trash)               // what the person saw in there, and nothing that came later
}

extension Item {
    // The photo page of a passport is called that everywhere, and a file by its own name.
    func title(of photo: PhotoInfo) -> String { photo.file?.name ?? (photo.newer ? "Made by a newer TouchSafe" : kind.title(of:photo.side)) }
    // What it is in a few words: "Front picture", "File Policy.pdf".
    func label(of photo: PhotoInfo) -> String { photo.isPicture ? "\(title(of:photo)) picture" : photo.newer ? "Something made by a newer TouchSafe" : "File \(title(of:photo))" }
}

extension VaultBody {
    func thrown(now: Int) -> Trash {
        var things = trash.map { Trash.Thing(item:$0,owner:nil,days:daysLeft($0.id,now:now) ?? 30) }
        for record in items where record.standing == .list && !record.isNewer {
            let owner = record.item
            for photo in record.photos where photo.standing == .trash && photo.file != nil && !photo.info.newer {
                things.append(.init(item:Item(id:photo.id,kind:owner.kind,title:owner.shownTitle,photos:[photo.info]),owner:owner.id,days:daysLeft(photo.id,now:now) ?? 30))
            }
        }
        return Trash(things:things.sorted { ($1.days,$0.item.shownTitle,$0.id.uuidString) < ($0.days,$1.item.shownTitle,$1.id.uuidString) })
    }
    func changed(_ change: TrashChange,now: Int) throws -> VaultBody {
        switch change {
        case .delete(let item): return try deleting(item,now:now)
        case .putBack(let thing): return try thing.isPicture ? puttingBack(photo:thing.id,now:now) : puttingBack(thing.id,now:now)
        case .forGood(let thing): return try thing.isPicture ? deletingForGood(photo:thing.id,now:now) : deletingForGood(thing.item,now:now)
        case .empty(let trash): return try trash.things.reduce(self) { try $0.changed(.forGood($1),now:now) }
        }
    }
}

// The questions before something goes, in plain words. The safe answer is the strong button.
enum TrashQuestion: Equatable, Sendable {
    case delete(Item,unsaved: Bool), forGood(Trash.Thing), empty(Trash)
    var change: TrashChange {
        switch self { case .delete(let item,_): return .delete(item); case .forGood(let thing): return .forGood(thing); case .empty(let trash): return .empty(trash) }
    }
    var title: String {
        switch self {
        case .delete(let item,_): return "Delete \(item.shownTitle)?"
        case .forGood(let thing): return thing.isPicture ? "Delete this picture for good?" : "Delete \(thing.title) for good?"
        case .empty: return "Empty the Trash?"
        }
    }
    var text: String {
        let end = "This cannot be undone. A file that you exported before still holds"
        switch self {
        case .delete(let item,let unsaved):
            return "It goes to the Trash\(Self.pictures(item," with its ")) and waits there for 30 days. Until then you can put it back."+(unsaved ? " What you changed here and did not save is not kept." : "")
        case .forGood(let thing) where thing.isPicture: return "The \(thing.title.lowercased()) of \(thing.item.shownTitle) is erased. \(end) it."
        case .forGood(let thing): return "All its details\(Self.pictures(thing.item," and its ")) are erased. \(end) them."
        case .empty(let trash):
            let names = trash.things.map { $0.isPicture ? "\($0.title.lowercased()) of \($0.item.shownTitle)" : $0.title }
            return "This erases \(trash.count): \(names.joined(separator:", ")). \(end) them."
        }
    }
    var stay: String { if case .empty = self { return "Keep Them" } else { return "Keep" } }
    var go: String { switch self { case .delete: return "Delete"; case .forGood: return "Delete for Good"; case .empty: return "Empty Trash" } }
    private static func pictures(_ item: Item,_ before: String) -> String {
        item.photos.isEmpty ? "" : before+(item.photos.count == 1 ? "picture" : "\(item.photos.count) pictures")
    }
}
