import Foundation

// The question after changes made apart, in words and parts that a screen can show as they are, see "The
// warning" in Design/PHOTOS.md. It comes with its item in the list, so nothing has to be asked for.

// What a person decided. A choice that is not complete cannot be made into one, see Picks.
enum Answer: Equatable, Sendable {
    case keep(text: Mark?,photos: Set<UUID>)    // `text` is nil only when there is one text anyway
    case delete                                 // only offered when another device deleted the item
}

// What is picked so far. It holds no words and no pictures, so it may outlive a lock.
struct Picks: Equatable, Sendable {
    var text: Mark?
    var photos: Set<UUID>?              // nil: all of them, which loses nothing
    var deletes = false
}

extension VaultBody {
    func answering(_ question: Question,_ answer: Answer,now: Int) throws -> VaultBody {
        switch answer {
        case .keep(let text,let photos): return try choosing(question,text:text,photos:photos,now:now)
        // As the person saw it: what arrived since then keeps the item in the list.
        case .delete: return try deleting(Item(id:question.item,kind:.note,shown:question.shown),now:now)
        }
    }
}

extension Question {
    static let sign = "Changed on two devices"
    static let line = "Changed on two devices. Choose what to keep."

    // Every device gets a name that no other one in this question has.
    func named(by body: VaultBody) -> Question {
        var next = self
        let all = Set(texts.flatMap(\.devices)+photos.flatMap { $0.devices+$0.removedOn }+deletedOn).sorted { $0.uuidString < $1.uuidString }
        next.here = body.mine.intersection(all)
        let names = all.map { next.here.contains($0) ? "This \(Device.name)" : body.deviceName($0) ?? "Another device" }
        for (n,id) in all.enumerated() {
            let same = names.indices.filter { names[$0] == names[n] }
            // Two earlier names of this device are still this device.
            next.names[id] = same.count == 1 || next.here.contains(id) ? names[n] : "\(names[n]) \(same.firstIndex(of:n)!+1)"
        }
        return next
    }
    // "This iPhone and iPad". This device comes first.
    func name(_ devices: [UUID]) -> String {
        let sorted = devices.filter(here.contains)+devices.filter { !here.contains($0) }
        let words = sorted.reduce(into:[String]()) { let name = names[$1] ?? "Another device"; if !$0.contains(name) { $0.append(name) } }
        return Self.list(words.enumerated().map { $0 == 0 ? $1 : Self.inside($1) })
    }
    func inside(_ devices: [UUID]) -> String { Self.inside(name(devices)) }
    // The same name in the middle of a sentence
    private static func inside(_ name: String) -> String { name.hasPrefix("This ") ? "this "+name.dropFirst(5) : name.hasPrefix("Another ") ? "another "+name.dropFirst(8) : name }
    static func list(_ words: [String]) -> String {
        words.count < 3 ? words.joined(separator:" and ") : words.dropLast().joined(separator:", ")+" and "+words.last!
    }

    // The texts
    struct Row: Identifiable, Equatable, Sendable {
        let id: String, title: String, field: Field?
        let values: [String]                // one for each text, in their order. Empty: there is nothing
        var isSecret: Bool { field?.isSecret ?? false }
    }
    private var rows: [Row] {
        func row(_ id: String,_ title: String,_ field: Field?,_ value: (Item) -> String) -> Row { Row(id:id,title:title,field:field,values:texts.map { value($0.item) }) }
        let fields = texts.flatMap { $0.item.lines.map(\.field) }.reduce(into:[Field]()) { if !$0.contains($1) { $0.append($1) } }
        return [row("title","Title",nil,\.shownTitle),row("kind","Kind",nil,\.kind.title)]+fields.map { field in
            row(field.rawValue,texts.first { !$0.item[field].isEmpty }!.item.title(field),field) { item in
                let value = CardWords.edges(item[field])
                return field == .number && item.ending != nil ? CardWords.grouped(value) : value
            }
        }
    }
    var differences: [Row] { texts.count < 2 ? [] : rows.filter { Set($0.values).count > 1 } }
    var same: [Row] { texts.count < 2 ? [] : rows.filter { Set($0.values).count == 1 && $0.id != "kind" } }
    var hasSecret: Bool { (differences+same).contains(where:\.isSecret) }

    // The pictures of one side, of another, or all of them
    struct PhotoPick: Identifiable, Equatable, Sendable {
        let title: String, photos: Set<UUID>
        var id: Set<UUID> { photos }
    }
    var photoPicks: [PhotoPick] {
        let all = Set(photos.map(\.info.id))
        guard !all.isEmpty else { return [] }
        var picks = [PhotoPick(title:all.count == 1 ? "Keep the picture" : all.count == 2 ? "Keep both pictures" : "Keep all \(all.count) pictures",photos:all)]
        let devices = Set(photos.flatMap { $0.devices+$0.removedOn }).sorted { $0.uuidString < $1.uuidString }
        for device in devices.filter(here.contains)+devices.filter({ !here.contains($0) }) {
            let own = Set(photos.filter { $0.devices.contains(device) }.map(\.info.id))
            guard !picks.contains(where:{ $0.photos == own }) else { continue }
            let title = own.isEmpty ? (all.count == 1 ? "Do not keep it" : "Keep none of them") : "Keep only \(own.count == 1 ? "the one" : "the \(own.count)") from \(inside([device]))"
            picks.append(PhotoPick(title:title,photos:own))
        }
        return picks
    }
    func words(about photo: Photo) -> String {
        photo.removedOn.isEmpty ? "From \(inside(photo.devices))" : "Removed on \(inside(photo.removedOn)), kept on \(inside(photo.devices))"
    }

    // The item was deleted on one device and changed on another.
    func deletion(_ kind: Kind) -> String? {
        deletedOn.isEmpty ? nil : "This \(Self.thing(kind)) was deleted on \(inside(deletedOn)). It was changed on another device at the same time, so it is still here."
    }
    var lost: String? {
        guard !goneForGood.isEmpty else { return nil }
        return goneForGood.count == 1 ? "One picture was deleted for good on \(inside(deletedOn)). It cannot come back." : "\(goneForGood.count) pictures were deleted for good on \(inside(deletedOn)). They cannot come back."
    }
    static func thing(_ kind: Kind) -> String {
        kind.thing
    }

    // nil while something is still to be picked. What is no longer offered does not count as picked.
    func answer(_ picks: Picks) -> Answer? {
        if picks.deletes, !deletedOn.isEmpty { return .delete }
        let text = texts.first { $0.mark == picks.text }?.mark
        if texts.count > 1, text == nil { return nil }
        return .keep(text:texts.count > 1 ? text : nil,photos:photos(picks))
    }
    func photos(_ picks: Picks) -> Set<UUID> { photoPicks.first { $0.photos == picks.photos }?.photos ?? Set(photos.map(\.info.id)) }
    // What will happen, said before the person decides
    func outcome(_ picks: Picks) -> String {
        switch answer(picks) {
        case nil: return "Pick one text first. What you do not keep waits in the Trash for 30 days."
        case .delete: return "It goes to the Trash with all that belongs to it and waits there for 30 days. Until then you can put it back."
        case .keep(let text,let kept):
            let away = photos.count-kept.count
            var parts = texts.count > 1 ? texts.filter { $0.mark != text }.map { "the text from \(inside($0.devices))" } : []
            if away > 0 { parts.append(away == 1 ? "1 picture" : "\(away) pictures") }
            return parts.isEmpty ? "Nothing goes to the Trash." : "To the Trash for 30 days: \(Self.list(parts)). Until then you can put \(parts.count == 1 && away < 2 ? "it" : "them") back."
        }
    }
}
