import Foundation

// What is inside the vault file, see Design/PHOTOS.md and Design/FORMAT.md. As saved:
//
//   { format, reader, device, seen, good: [photo ID], away: [device], names: { device: name },
//     labels: { device: { name, count } }, removed: [ { device, by: { device, count }, seen } ],
//     items: [ { id, text: [change], place: [change], answered: [[photo ID]],
//                photos: [ { id, key, size, width, height, added, was: [photo ID], state: [change] } ] } ],
//     own: { since, unsent, damaged, earlier, unclean, account, secret, earlierSecrets, readOnly, told, changedFrom, inCloud, gone, erasing } }
//   change = { device, count, seen, left: [ { device, count } ], value, copies: [ { device, count } ] }
//   text   value = { kind, title, fields: { name: … } }
//   place  value = { place: "list" }, { place: "trash", deleted: <seconds since 1970> } or { place: "good" }
//   photo  value = the same as a place, and { side, wanted: { device, count } }
//   added        = { device, count, seen, order }
//
// The text of an item, its place and every photo are values of their own. Each is a list of
// versions: one, or more when devices changed it without knowing of each other. Changes made
// here keep it at what it is. Only combining with another device can make a list longer.
//
// An item whose time in the Trash is over, or that was deleted for good, leaves its marks behind
// and nothing else: the versions of its text with an empty value, and its photos with `gone: true`
// in the place of their keys. So a device that was off for months still learns of the deletion.
//
// Every object keeps the keys that this version does not know in `rest`, and writes them back as they came. An item of
// a kind that only a newer version knows is read like any other, and only the screens leave it alone, see Item.newer.

// Which change of which device. A higher count wins where one has to be shown first.
struct Mark: Comparable, Hashable, Sendable {
    var count: Int, device: UUID
    static func < (a: Mark,b: Mark) -> Bool {
        a.count != b.count ? a.count < b.count : a.device.uuidString < b.device.uuidString
    }
}
// Up to which count a device knew the changes of every device, its own included.
typealias Seen = [UUID:Int]

extension Seen {
    func covers(_ mark: Mark) -> Bool { (self[mark.device] ?? 0) >= mark.count }
    func covers(_ other: Seen) -> Bool { other.allSatisfy { (self[$0.key] ?? 0) >= $0.value } }
}

// What a device calls itself. Only that device changes it, each time with a higher count, so the highest count is the
// newest name on every device. The same count with two names cannot come from one device; the larger name is taken
// then, as before there were counts, so the same files give the same name in any order.
struct GivenName: Equatable, Sendable {
    var name: String, count: Int
    func newer(_ other: GivenName) -> GivenName { (count,name) >= (other.count,other.name) ? self : other }
}

// A person removed `device` in Settings on the device of `mark`. It is a change of that device: `seen` is what it knew
// then, its own mark included, so a removed device can tell whether it would lose anything by erasing itself.
struct Removal: Hashable, Sendable {
    var device: UUID, mark: Mark, seen: Seen
}

// Where an item or a photo is. `gone` is deleted for good.
enum Standing: Sendable { case list, trash, gone }

// One version of a value. `seen` is what its device knew when the change was made, with this
// change itself. `left` are the changes that this one did not decide about although the device had
// them: the other versions of an open question, and what arrived while a form was open.
struct Change: Equatable, Sendable {
    var mark: Mark
    var seen: Seen
    var left: Set<Mark> = []
    var value: [String:JSON]
    var rest: [String:JSON] = [:]
    // The changes that this one is a copy of, word for word: it came with Get My Items and nobody has touched it since. It
    // gives way to them, and to whatever took their place. Only until this device is in an iCloud again, see VaultBody.settledIn.
    var copies: Set<Mark> = []

    // A place from a newer version counts as the list: nothing is ever hidden because it is strange.
    var place: Standing { switch value["place"]?.string { case "trash": .trash; case "good": .gone; default: .list } }
    var side: Side { value["side"]?.string.flatMap(Side.init(rawValue:)) ?? .other }
    // The change that put this photo back. A Delete for Good that did not know of it must not win.
    var wanted: Mark? { value["wanted"].flatMap(Mark.init) }
    var bare: Change { var bare = self; (bare.value,bare.rest) = ([:],[:]); return bare }
    func decided(_ other: Mark) -> Bool { other != mark && seen.covers(other) && !left.contains(other) }
    // Two copies of the same change stay beside each other: neither knew more than the other.
    func decided(_ other: Change) -> Bool {
        decided(other.mark) || copies.isDisjoint(with:other.copies) && other.copies.contains { $0 == mark || decided($0) }
    }
}

// When and where a photo came in. This never changes, whatever happens to the photo later.
struct Added: Equatable, Sendable {
    var mark: Mark, seen: Seen
    var order = 0                   // among the photos of the same save
    var rest: [String:JSON] = [:]
    func apart(_ other: Added) -> Bool { mark != other.mark && !seen.covers(other.mark) && !other.seen.covers(mark) }
}

struct PhotoFile: Equatable, Sendable {
    let key: Data                   // for this photo only
    let size: Int                   // of the sealed file
    let width: Int, height: Int
    var holds = Holds.picture       // never changes. It goes with the key, so nothing of a file is left once its days are over
    // A picture that TouchSafe drew, a file as it came (Core/Files.swift), or what only a newer version knows. Saved as
    // `what`: none for a picture, "file" with `name` and `type`, and any other word of a newer version, whose keys stay in `rest`.
    enum Holds: Equatable, Sendable {
        case picture, file(name: String,type: String), newer(String)
        init(_ info: PhotoInfo) {
            if let file = info.file { self = .file(name:file.name,type:file.type) } else { self = info.newer ? .newer("newer") : .picture }
        }
    }
    // The same photo sealed again under another key. It holds what it held.
    func resealed(key: Data,size: Int) -> PhotoFile { PhotoFile(key:key,size:size,width:width,height:height,holds:holds) }
}

struct PhotoEntry: Equatable, Sendable {
    let id: UUID
    var file: PhotoFile?            // nil when only its marks are left
    var added: Added
    var was: Set<UUID> = []         // earlier IDs of the same photo, see sealedAgain
    var state: [Change]             // its side, and where it is
    var rest: [String:JSON] = [:]

    var key: Data? { file?.key }
    var standing: Standing { state.contains { $0.place == .gone } ? .gone : state.allSatisfy { $0.place == .trash } ? .trash : .list }
    var inTrash: Bool { standing == .trash }
    // What a screen shows. Of several versions it is the one with the highest mark that is in the list.
    var shown: Change { state.filter { $0.place == .list }.newest ?? state.newest! }
    var info: PhotoInfo {
        var info = PhotoInfo(id:id,side:shown.side,width:file?.width ?? 0,height:file?.height ?? 0)
        switch file?.holds {
        case .file(let name,let type): info.file = FileInfo(name:name,type:type,size:max(0,PhotoStore.clearSize(ofFile:file?.size ?? 0)))
        case .newer: info.newer = true
        case .picture, nil: break
        }
        return info
    }
}

struct Record: Equatable, Sendable {
    let id: UUID
    var text: [Change]              // without words when only its marks are left
    var place: [Change]
    var photos: [PhotoEntry] = []
    var answered: [Set<UUID>] = []  // the photos that one choice decided about together
    var strange: [JSON] = []        // photo entries that cannot be read. They stay as they are
    var rest: [String:JSON] = [:]

    // Deleted when every change that is in the item now was known to a deletion. Two devices can have
    // deleted it apart, each after a change of its own: then nobody kept anything, and it stays deleted.
    var standing: Standing {
        guard place.allSatisfy({ $0.place != .list }) else { return .list }
        let text = text.standing                // older words that came back from another device are no change
        let own = Set(place.map(\.mark))        // Delete for Good marks the photos too
        let others = (text+photos.flatMap(\.state)).filter { !own.contains($0.mark) }
        func known(to deletions: [Change]) -> Bool { !deletions.isEmpty && others.allSatisfy { one in deletions.contains { $0.decided(one) } } }
        return !known(to:place) ? .list : known(to:place.filter { $0.place == .gone }) ? .gone : .trash
    }
    var inTrash: Bool { standing == .trash }
    var words: [Change] { text.filter { !$0.value.isEmpty } }
    // The photos to show. One that a cleaned copy of the vault still names has no key anymore.
    var here: [PhotoEntry] { photos.filter { $0.standing == .list && $0.file != nil } }
    var marks: Set<Mark> { Set((text+place+photos.flatMap(\.state)).map(\.mark)) }
    var item: Item {
        let value = words.newest?.value ?? [:]
        var item = Self.item(id,value)
        if !item.newer { item.photos = here.map(\.info) }
        item.shown = Shown(marks:marks,text:value,same:Set(words.filter { $0.value == value }.map(\.mark)),sides:Dictionary(uniqueKeysWithValues:item.photos.map { ($0.id,$0.side) }))
        return item
    }
    static func item(_ id: UUID,_ value: [String:JSON]) -> Item {
        let saved = value["fields"]?.fields ?? [:]
        var item = Item(id:id,kind:kind(value) ?? .note,title:value["title"]?.string ?? "")
        // Of a kind that only a newer version knows: its title, and nothing that a screen could show wrongly, change or copy.
        guard kind(value) != nil || value.isEmpty else { item.newer = true; return item }
        for field in Field.allCases { if let words = saved[field.rawValue]?.string, !words.isEmpty { item.fields[field] = words } }
        return item
    }
    private static func kind(_ value: [String:JSON]) -> Kind? { value["kind"]?.string.flatMap(Kind.init(rawValue:)) }
    // Whether its newest words are of a kind that only a newer version knows. Nothing here changes those.
    var isNewer: Bool { words.newest.map { Self.item(id,$0.value).newer } ?? false }
    // The words of `item` in the place of the old ones. Only what differs is touched, so everything
    // that this version does not know stays: other fields, other keys, and a kind of a newer version.
    static func words(_ item: Item,over old: [String:JSON] = [:]) -> [String:JSON] {
        var next = old, fields = old["fields"]?.fields ?? [:]
        if old["kind"] == nil || kind(old).map({ $0 != item.kind }) == true { next["kind"] = .text(item.kind.rawValue) }
        if (old["title"]?.string ?? "") != item.title || old["title"] == nil { next["title"] = .text(item.title) }
        for field in Field.allCases {
            let name = field.rawValue
            if let words = item.fields[field], !words.isEmpty { fields[name] = .text(words) }
            else if fields[name]?.string != nil { fields[name] = nil }
        }
        next["fields"] = .object(fields)
        return next
    }
}

// What the vault showed when an item was read. A screen passes it on with the item and never looks
// inside. It tells a later save what the person had in front of them, so that whatever arrived in
// the meantime is neither replaced nor dropped.
struct Shown: Hashable, Sendable {
    let marks: Set<Mark>
    let text: [String:JSON], same: Set<Mark>    // the words, and the versions that say exactly this
    let sides: [UUID:Side]
}

extension [Change] {
    var newest: Change? { self.max { $0.mark < $1.mark } }
    // Those that no other one decided about.
    var standing: [Change] { filter { one in !contains { $0.decided(one) } } }
    // All that these and the ones before them knew
    var known: Seen { reduce(into:[:]) { $0.merge($1.seen.merging([$1.mark.device:$1.mark.count],uniquingKeysWith:Swift.max),uniquingKeysWith:Swift.max) } }
    // One order for everybody, so that the same versions are the same list on every device.
    var ordered: [Change] { sorted { $0.mark != $1.mark ? $0.mark < $1.mark : $0.json.line < $1.json.line } }
}

// What only this device knows. It is not sent, and combining does not touch it.
struct Own: Equatable, Sendable {
    struct Since: Equatable, Sendable { var mark: Mark, start: Int, over = false }
    var since: [UUID:Since] = [:]       // from when the 30 days of a deletion count here
    var unsent: Set<UUID> = []          // photos that were never sent to iCloud
    var damaged: Set<UUID> = []         // photos that came from iCloud complete and do not open
    var earlier: Set<UUID> = []         // names this device had before
    var unclean = false                 // something was deleted for good, and the copies were not looked at since. Nothing is erased
                                        // before that, for example with iCloud off. False does not say that they are clean
    var account: Data?                  // the Apple Account whose iCloud the person chose for this vault
    var secret: CloudSecret?            // what locks the files there. nil: iCloud is off on this device
    var earlierSecrets: [CloudSecret] = []      // the ones before it, in their order. They stay for good, for files that come late
    // Salts of those that are over: every file had a later one, see cleanCopies. Somebody may have seen such a key, so a file
    // that it locks has no say anymore. Only what is missing here is brought from it, see Sight.File.earlier.
    var readOnly: Set<Data> = []
    var told = false                    // the person said that the Recovery Key is kept somewhere else
    var changedFrom: Set<Data> = []     // salts of earlier Recovery Keys that the person changed here. Each gets a note in iCloud, see CloudBox.next
    var inCloud = false                 // this device's file was written to the iCloud it uses, with the Recovery Key it has now
    var gone = false                    // iCloud was turned off here because the iCloud copy was deleted elsewhere, see CloudRound.visitCloud
    var erasing = false                 // Delete the iCloud Copy turned iCloud off here and has not erased everything yet
    var rest: [String:JSON] = [:]
    // The keys before that still count in full
    var counting: [CloudSecret] { earlierSecrets.filter { !readOnly.contains($0.salt) } }
    // The unbroken run of changes that a person made on this device, up to the key it has now: the keys that were changed, the
    // first one first. Empty when it took the key it has from another device, see CloudRound.visitCloud.
    var branch: [CloudSecret] { earlierSecrets.reversed().prefix { changedFrom.contains($0.salt) }.reversed() }
}

struct VaultBody: Equatable, Sendable {
    var device = UUID()             // the name of this device. A new vault gets a new one
    var seen: Seen = [:]            // every change that is in here or was replaced here
    var items: [Record] = []
    var good: Set<UUID> = []        // photos deleted for good. Only a person adds to it, and nothing leaves it
    var sharing = SharingBook()     // People, see Core/ShareVault.swift. In people.v1 beside the vault, never in its JSON
    var away: Set<UUID> = []        // device names that nobody waits for: removed by a person, or given up for a new name
    var names: [UUID:String] = [:]  // what each device calls itself, such as "iPad". For versions before `labels`, which comes first
    var labels: [UUID:GivenName] = [:]  // the same with how often the device renamed itself, see GivenName
    var removals: [Removal] = []    // the devices that a person removed in Settings, see Duties.swift
    var own = Own()
    var strange: [JSON] = []        // items that cannot be read. They stay as they are
    var reader = Format.reader      // the oldest format that can read what is in here, see Format.swift
    var rest: [String:JSON] = [:]

    var count: Int { seen[device] ?? 0 }
    var mine: Set<UUID> { own.earlier.union([device]) }
    // An item of a newer version has no question here: nobody can choose between words that this version cannot show.
    var list: [Item] {
        items.filter { $0.standing == .list }.map { record in var item = record.item; if !item.newer { item.question = record.question?.named(by:self) }; return item }
    }
    // Without those of a newer version: they can be neither seen nor deleted for good here.
    var trash: [Item] { items.filter { $0.standing == .trash && !$0.words.isEmpty && !$0.isNewer }.map(\.item) }
    func record(_ id: UUID) -> Record? { items.first { $0.id == id } }
    // Where more than one item names it, the one that still has its key, see VaultBody.apart.
    func photo(_ id: UUID) -> PhotoEntry? { holder(id)?.photos.first { $0.id == id } }
    func holder(_ photo: UUID) -> Record? {
        var bare: Record?
        for item in items { if let found = item.photos.first(where:{ $0.id == photo }) { if found.file != nil { return item }; bare = bare ?? item } }
        return bare
    }
    // Every photo that this vault can still open, in the list or in the Trash.
    var held: Set<UUID> { items.reduce(into:[]) { all,item in for photo in item.photos where photo.file != nil { all.insert(photo.id) } } }
    // Photo IDs in parts that nobody here understands. They count as in use.
    var strangeIDs: Set<UUID> { (strange+items.flatMap(\.strange)).reduce(into:[]) { $0.formUnion($1.ids) } }
}

// Reading and writing. An item or a photo entry that cannot be read is put aside, so it costs no other.
extension Mark {
    init?(_ json: JSON) {
        guard let count = json.fields?["count"]?.number, let device = json.fields?["device"]?.uuid else { return nil }
        self.init(count:count,device:device)
    }
    var json: JSON { .object(["count":.int(count),"device":.id(device)]) }
}

extension Change {
    init(_ json: JSON) throws {
        var parts = try Parts(json)
        mark = try Mark(count:parts.take("count",\.number),device:parts.take("device",\.uuid))
        seen = try parts.take("seen",Self.seen)
        left = try parts.takeIfThere("left") { Set(try ($0.items ?? []).map { try Mark($0).orUnreadable }) } ?? []
        value = try parts.take("value",\.fields)
        copies = try parts.takeIfThere("copies") { Set(try ($0.items ?? []).map { try Mark($0).orUnreadable }) } ?? []
        rest = parts.rest
    }
    static func seen(_ json: JSON) throws -> Seen? {
        try json.fields?.reduce(into:[:]) { all,each in
            guard let device = UUID(uuidString:each.key), let count = each.value.number else { throw Parts.Unreadable() }
            all[device] = count
        }
    }
    static func json(_ seen: Seen) -> JSON { .object(Dictionary(uniqueKeysWithValues:seen.map { ($0.key.uuidString,.int($0.value)) })) }
    static func versions(_ json: JSON) throws -> [Change]? {
        guard let all = json.items, !all.isEmpty else { return nil }
        return try all.map(Change.init).ordered
    }
    var json: JSON {
        var known: [String:JSON] = ["count":.int(mark.count),"device":.id(mark.device),"seen":Self.json(seen),"value":.object(value)]
        if !left.isEmpty { known["left"] = .list(left.sorted().map(\.json)) }
        if !copies.isEmpty { known["copies"] = .list(copies.sorted().map(\.json)) }
        return .object(rest.merging(known) { $1 })
    }
}
private extension [Change] { var json: JSON { .list(map(\.json)) } }
private extension Optional { var orUnreadable: Wrapped { get throws { if let self { return self }; throw Parts.Unreadable() } } }
private extension Parts {
    mutating func takeIfThere<T>(_ name: String,_ read: (JSON) throws -> T?) throws -> T? { rest[name] == nil ? nil : try take(name,read) }
    // Nothing but marks is left here, and that was on purpose.
    mutating func takeGone() throws -> Bool { try takeIfThere("gone") { if case .bool(true) = $0 { return true } else { return nil } } ?? false }
    // What a photo entry holds. Of a kind that this version does not know only the word is taken: everything else stays as it came.
    mutating func takeHolds() throws -> PhotoFile.Holds {
        guard let what = try takeIfThere("what",\.string) else { return .picture }
        guard what == "file" else { return .newer(what) }
        return try .file(name:take("name") { $0.string.flatMap { $0.isEmpty ? nil : $0 } },type:take("type",\.string))
    }
}
extension JSON {
    static func ids(_ all: Set<UUID>) -> JSON { .list(all.map(\.uuidString).sorted().map(JSON.text)) }
    var idSet: Set<UUID>? { items.flatMap { all in let ids = all.compactMap(\.uuid); return ids.count == all.count ? Set(ids) : nil } }
    // The same words for the same value, for an order that does not depend on who sorts.
    var line: String {
        switch self {
        case .null: return "null"
        case .bool(let value): return "\(value)"
        case .int(let value): return "\(value)"
        case .big(let value): return "\(value)"
        case .real(let value): return "\(value)"
        case .text(let value): return "\"\(value)\""
        case .list(let all): return "["+all.map(\.line).joined(separator:",")+"]"
        case .object(let all): return "{"+all.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.line)" }.joined(separator:",")+"}"
        }
    }
}

extension Added {
    init(_ json: JSON) throws {
        var parts = try Parts(json)
        mark = try Mark(count:parts.take("count",\.number),device:parts.take("device",\.uuid))
        seen = try parts.take("seen",Change.seen)
        order = try parts.take("order",\.number)
        rest = parts.rest
    }
    var json: JSON { .object(rest.merging(["count":.int(mark.count),"device":.id(mark.device),"seen":Change.json(seen),"order":.int(order)]) { $1 }) }
}

extension PhotoEntry {
    init(_ json: JSON) throws {
        var parts = try Parts(json)
        id = try parts.take("id",\.uuid)
        if try parts.takeGone() { file = nil }
        else {
            file = try PhotoFile(key:parts.take("key") { $0.data.flatMap { $0.count == 32 ? $0 : nil } },size:parts.take("size",\.number),
                                 width:parts.take("width",\.number),height:parts.take("height",\.number),holds:parts.takeHolds())
        }
        added = try parts.take("added",Added.init)
        was = try parts.takeIfThere("was",\.idSet) ?? []
        state = try parts.take("state",Change.versions)
        rest = parts.rest
    }
    var json: JSON {
        var known: [String:JSON] = ["id":.id(id),"added":added.json,"state":state.json]
        if let file {
            known.merge(["key":.data(file.key),"size":.int(file.size),"width":.int(file.width),"height":.int(file.height)]) { $1 }
            switch file.holds {
            case .picture: break
            case .file(let name,let type): known.merge(["what":.text("file"),"name":.text(name),"type":.text(type)]) { $1 }
            case .newer(let what): known["what"] = .text(what)        // its own keys are in `rest`
            }
        }
        else { known["gone"] = .bool(true) }
        if !was.isEmpty { known["was"] = .ids(was) }
        return .object(rest.merging(known) { $1 })
    }
}

extension Record {
    init(_ json: JSON) throws {
        var parts = try Parts(json)
        id = try parts.take("id",\.uuid)
        text = try parts.take("text",Change.versions)
        place = try parts.take("place",Change.versions)
        (photos,strange) = try parts.take("photos") { $0.items.map { sort($0,PhotoEntry.init) } }
        answered = try parts.takeIfThere("answered") { try $0.items?.map { try $0.idSet.orUnreadable } } ?? []
        rest = parts.rest
    }
    var json: JSON {
        var known: [String:JSON] = ["id":.id(id),"text":text.json,"place":place.json,"photos":.list(photos.map(\.json)+strange)]
        if !answered.isEmpty { known["answered"] = .list(answered.map(JSON.ids)) }
        return .object(rest.merging(known) { $1 })
    }
}

extension Own {
    init(_ json: JSON) throws {
        var parts = try Parts(json)
        since = try parts.take("since") { json in
            try json.fields?.reduce(into:[:]) { all,each in
                guard let id = UUID(uuidString:each.key), let mark = Mark(each.value), let start = each.value.fields?["start"]?.number else { throw Parts.Unreadable() }
                all[id] = Since(mark:mark,start:start,over:each.value.fields?["over"] == .bool(true))
            }
        }
        unsent = try parts.take("unsent",\.idSet)
        damaged = try parts.take("damaged",\.idSet)
        earlier = try parts.take("earlier",\.idSet)
        unclean = try parts.take("unclean") { if case .bool(let value) = $0 { return value } else { return nil } }
        account = try parts.takeIfThere("account",\.data)
        secret = try parts.takeIfThere("secret",CloudSecret.init)
        earlierSecrets = try parts.takeIfThere("earlierSecrets") { $0.items?.compactMap(CloudSecret.init) } ?? []
        readOnly = Set(try parts.takeIfThere("readOnly") { $0.items?.compactMap(\.data) } ?? [])
        told = try parts.takeIfThere("told") { if case .bool(let value) = $0 { return value } else { return nil } } ?? false
        changedFrom = Set(try parts.takeIfThere("changedFrom") { $0.items?.compactMap(\.data) } ?? [])
        inCloud = try parts.takeIfThere("inCloud") { if case .bool(let value) = $0 { return value } else { return nil } } ?? false
        gone = try parts.takeIfThere("gone") { if case .bool(let value) = $0 { return value } else { return nil } } ?? false
        erasing = try parts.takeIfThere("erasing") { if case .bool(let value) = $0 { return value } else { return nil } } ?? false
        rest = parts.rest
    }
    var json: JSON {
        let dates = since.map { id,since in
            var known: [String:JSON] = ["count":.int(since.mark.count),"device":.id(since.mark.device),"start":.int(since.start)]
            if since.over { known["over"] = .bool(true) }
            return (id.uuidString,JSON.object(known))
        }
        var known: [String:JSON] = ["since":.object(Dictionary(uniqueKeysWithValues:dates)),"unsent":.ids(unsent),"damaged":.ids(damaged),
                                    "earlier":.ids(earlier),"unclean":.bool(unclean)]
        if let account { known["account"] = .data(account) }
        if let secret { known["secret"] = secret.json }
        if !earlierSecrets.isEmpty { known["earlierSecrets"] = .list(earlierSecrets.map(\.json)) }
        if !readOnly.isEmpty { known["readOnly"] = .list(readOnly.sorted { $0.lexicographicallyPrecedes($1) }.map { .data($0) }) }
        if told { known["told"] = .bool(true) }
        if inCloud { known["inCloud"] = .bool(true) }
        if gone { known["gone"] = .bool(true) }
        if erasing { known["erasing"] = .bool(true) }
        if !changedFrom.isEmpty { known["changedFrom"] = .list(changedFrom.sorted { $0.lexicographicallyPrecedes($1) }.map { .data($0) }) }
        return .object(rest.merging(known) { $1 })
    }
}

extension VaultBody {
    // Throws Format.Newer before anything else when this version is too old for the file.
    init(_ json: JSON) throws {
        reader = try Format.reader(of:json.fields ?? [:])
        var parts = try Parts(json)
        _ = try parts.takeIfThere("format",\.number)
        _ = try parts.takeIfThere("reader",\.number)
        device = try parts.take("device",\.uuid)
        seen = try parts.take("seen",Change.seen)
        good = try parts.take("good",\.idSet)
        away = try parts.takeIfThere("away",\.idSet) ?? []
        names = try parts.takeIfThere("names") { json in
            try json.fields?.reduce(into:[:]) { all,each in
                guard let id = UUID(uuidString:each.key), let name = each.value.string else { throw Parts.Unreadable() }
                all[id] = name
            }
        } ?? [:]
        labels = try parts.takeIfThere("labels") { json in
            try json.fields?.reduce(into:[:]) { all,each in
                guard let id = UUID(uuidString:each.key), let name = each.value.fields?["name"]?.string, let count = each.value.fields?["count"]?.number else { throw Parts.Unreadable() }
                all[id] = GivenName(name:name,count:count)
            }
        } ?? [:]
        removals = try parts.takeIfThere("removed") { json in
            try json.items?.map { one in
                guard let device = one.fields?["device"]?.uuid, let mark = one.fields?["by"].flatMap(Mark.init), let seen = try one.fields?["seen"].flatMap(Change.seen) else { throw Parts.Unreadable() }
                return Removal(device:device,mark:mark,seen:seen)
            }
        } ?? []
        own = try parts.take("own",Own.init)
        (items,strange) = try parts.take("items") { $0.items.map { sort($0,Record.init) } }
        rest = parts.rest
    }
    var json: JSON {
        var known = Format.numbers(reader).merging(["device":.id(device),"seen":Change.json(seen),"good":.ids(good),"own":own.json,"items":.list(items.map(\.json)+strange)]) { $1 }
        if !away.isEmpty { known["away"] = .ids(away) }
        if !names.isEmpty { known["names"] = .object(Dictionary(uniqueKeysWithValues:names.map { ($0.key.uuidString,.text($0.value)) })) }
        if !labels.isEmpty { known["labels"] = .object(Dictionary(uniqueKeysWithValues:labels.map { ($0.key.uuidString,.object(["name":.text($0.value.name),"count":.int($0.value.count)])) })) }
        if !removals.isEmpty { known["removed"] = .list(removals.map { .object(["device":.id($0.device),"by":$0.mark.json,"seen":Change.json($0.seen)]) }) }
        return .object(rest.merging(known) { $1 })
    }
}

private func sort<T>(_ all: [JSON],_ read: (JSON) throws -> T) -> ([T],[JSON]) {
    all.reduce(into:([],[])) { if let good = try? read($1) { $0.0.append(good) } else { $0.1.append($1) } }
}

// Only in the vault on this device, and never in a file that leaves it
private extension CloudSecret {
    init?(_ json: JSON) {
        guard let password = json.fields?["password"]?.string, let salt = json.fields?["salt"]?.data, let key = json.fields?["key"]?.data else { return nil }
        self.init(password:password,salt:salt,key:key)
    }
    var json: JSON { .object(["password":.text(password),"salt":.data(salt),"key":.data(key)]) }
}
