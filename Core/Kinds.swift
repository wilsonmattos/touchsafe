import Foundation

// Where the kinds stand on the screens: Add in groups, the list in groups, and the values of a page in rows.
// The same on the iPhone, the iPad and the Mac.

extension Kind {
    // Add, in the words of a row of a list: sentence case.
    var choice: String {
        switch self {
        case .card: return "Payment card"
        case .bank: return "Bank account"
        case .license: return "Driver\u{2019}s license"
        case .passport: return "Passport"
        case .socialSecurity: return "Social Security card"
        case .otherID: return "Other identification"
        case .insurance: return "Insurance card"
        case .membership: return "Membership card"
        case .vehicle: return "Vehicle"
        case .note: return "Notes & files"
        }
    }
    // Every kind once.
    static let addGroups: [(title: String,kinds: [Kind])] = [
        ("Money",[.card,.bank]),
        ("Identity",[.license,.passport,.socialSecurity,.otherID]),
        ("Health & memberships",[.insurance,.membership]),
        ("Vehicles",[.vehicle]),
        ("Everything else",[.note])
    ]
    static let listGroups: [(title: String,kinds: [Kind])] = [
        ("Cards",[.card,.membership]),
        ("Bank accounts",[.bank]),
        ("Documents",[.passport,.license,.otherID,.socialSecurity,.insurance]),
        ("Vehicles",[.vehicle]),
        ("Notes & files",[.note])
    ]
}

extension Item {
    // The field that the head copies with its large button: the number, the VIN, or the words of a note.
    var headCopy: Field? {
        if kind == .socialSecurity { return nil }           // its own buttons, see Protected.swift
        return [Field.number,.vin,.text].first { !CardWords.edges(self[$0]).isEmpty }
    }
    // Shown above the values, or apart from them.
    private var outside: Set<Field> { [.number,.name,.notes,.ssn] }
    private static let short: Set<Field> = [.expires,.code,.code2,.pin,.issued,.born,.country,.state,.licenseClass,.group,.rxBIN,.rxPCN,.plate,.year]

    // The values of the page in rows: short ones two by two, as on a card, long ones alone. A PIN comes after the other
    // short values, and alone when nothing is left to pair it with. In the largest letters each value has a row of its own.
    func valueRows(largest: Bool = false) -> [[Field]] {
        let here = lines.map(\.field).filter { !outside.contains($0) }
        func has(_ field: Field) -> Bool { here.contains(field) }
        var rows: [[Field]]
        switch kind {
        case .bank:
            // The two routing numbers beside each other, or one when they are the same. SWIFT and IBAN when there are any, each
            // alone: an IBAN of up to 34 characters breaks into three lines at half the width of a phone.
            // The account type stands over the account number in the head, and here only without one.
            rows = [sameRouting ? [.routing] : [.routing,.wireRouting].filter(has),[.swift].filter(has),[.iban].filter(has),[.accountType].filter { has($0) && self[.number].isEmpty },[.address].filter(has),[.phone].filter(has)]
        case .vehicle:
            rows = [[.plate,.state].filter(has),[.vin].filter(has),[.expires,.year].filter(has)]
        default:
            var cells = here.filter { $0 != .pin }
            if has(.pin) { cells.insert(.pin,at:(cells.lastIndex { Self.short.contains($0) }).map { $0+1 } ?? 0) }
            rows = []
            for cell in cells {
                if let last = rows.last, last.count == 1, Self.short.contains(last[0]), Self.short.contains(cell) { rows[rows.count-1].append(cell) } else { rows.append([cell]) }
            }
        }
        rows = rows.filter { !$0.isEmpty }
        return largest ? rows.flatMap { $0.map { [$0] } } : rows
    }
}

// The dots of a covered value. They never say how long it is: the same for every number of a place.
struct CoveredShape: Equatable, Sendable {
    let groups: Int, count: Int, ending: String?
    // Large, in the head of a page. A number whose end may be seen shows it after the dots, in the groups of its kind.
    static func head(_ item: Item) -> CoveredShape {
        if let ending = item.ending { return CoveredShape(groups:item.kind == .bank ? 2 : 3,count:4,ending:ending) }
        return CoveredShape(groups:1,count:10,ending:nil)
    }
    // Small, in a row of the values, in the list and in the form.
    static let value = CoveredShape(groups:1,count:4,ending:nil)
    static func value(_ item: Item,_ field: Field) -> CoveredShape {
        if field == .number, let ending = item.ending { return CoveredShape(groups:1,count:4,ending:ending) }
        return value
    }
    // The Social Security number in the shape it always has, which tells nothing about it.
    static let ssn = [3,2,4]
}

extension Item {
    // A card or an account is mostly its values, and a document mostly its picture.
    var valuesFirst: Bool { kind == .card || kind == .bank }
}

// What the forms of the iPhone, the iPad and the Mac show alike.
enum FormWords {
    static func titleExample(_ kind: Kind) -> String {
        switch kind {
        case .passport: return "Such as Alex\u{2019}s Passport"
        case .note: return "Such as Boat Slip"
        case .bank: return "Such as Lakeview Savings"
        case .vehicle: return "Such as 2019 Honda CR-V"
        case .otherID: return "Such as State ID Card"
        default: return "If you want one"
        }
    }
    // Codes that are read out one sign at a time.
    static let mono: Set<Field> = [.phone,.routing,.wireRouting,.swift,.iban,.vin,.plate]
    static func lines(_ field: Field) -> Int { field == .text ? 12 : field == .notes ? 6 : [.address,.billing].contains(field) ? 3 : 1 }
}
