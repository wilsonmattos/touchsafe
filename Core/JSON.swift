import Foundation

// Any value of the saved vault. What this version does not know is kept as it
// was read and written back, so a newer version finds it again.
enum JSON: Hashable, Sendable {
    case null, bool(Bool), int(Int), big(UInt), real(Double), text(String), list([JSON]), object([String:JSON])

    var string: String? { if case .text(let value) = self { return value }; return nil }
    var number: Int? { if case .int(let value) = self { return value }; return nil }
    var items: [JSON]? { if case .list(let value) = self { return value }; return nil }
    var fields: [String:JSON]? { if case .object(let value) = self { return value }; return nil }
    var uuid: UUID? { string.flatMap(UUID.init(uuidString:)) }
    var data: Data? { string.flatMap { Data(base64Encoded:$0) } }
    static func id(_ value: UUID) -> JSON { .text(value.uuidString) }
    static func data(_ value: Data) -> JSON { .text(value.base64EncodedString()) }

    // Every ID that is written anywhere in here, also in parts that nobody here understands.
    var ids: Set<UUID> {
        switch self {
        case .text(let value): return UUID(uuidString:value).map { [$0] } ?? []
        case .list(let all): return all.reduce(into:[]) { $0.formUnion($1.ids) }
        case .object(let all): return all.reduce(into:[]) { $0.formUnion($1.value.ids); if let id = UUID(uuidString:$1.key) { $0.insert(id) } }
        default: return []
        }
    }
}

extension JSON: Codable {
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(String.self) { self = .text(value) }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Int.self) { self = .int(value) }
        else if let value = try? c.decode(UInt.self) { self = .big(value) }
        else if let value = try? c.decode(Double.self) { self = .real(value) }
        else if let value = try? c.decode([JSON].self) { self = .list(value) }
        else { self = .object(try c.decode([String:JSON].self)) }
    }
    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .int(let value): try c.encode(value)
        case .big(let value): try c.encode(value)
        case .real(let value): try c.encode(value)
        case .text(let value): try c.encode(value)
        case .list(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
}

// Takes the known parts out of an object. Whatever is left in `rest` is unknown and stays with it.
struct Parts {
    struct Unreadable: Error {}
    private(set) var rest: [String:JSON]
    init(_ json: JSON) throws {
        guard let fields = json.fields else { throw Unreadable() }
        rest = fields
    }
    mutating func take<T>(_ name: String,_ read: (JSON) throws -> T?) throws -> T {
        guard let value = try rest[name].flatMap(read) else { throw Unreadable() }
        rest[name] = nil
        return value
    }
}
