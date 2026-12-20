import Foundation

// Which TouchSafe can read a saved file, see Design/FORMAT.md. The vault, the file of each device in iCloud, a daily
// copy and an export each say two numbers at their top: `format`, the format of the version that wrote it, and `reader`,
// the oldest format that can read it and write it again without losing anything.
//
// A newer version adds kinds, fields and keys freely: an older one keeps what it does not know and passes it on. Only a
// change that an older version cannot keep raises `reader`. That version then leaves the file alone and asks for an update.
enum Format {
    static let current = 1          // what this version writes
    static let reader = 1           // the oldest format that can read what this version writes

    // A file that this version is too old for. Nothing in it is written, combined or erased.
    struct Newer: Error {}
    static let update = "Update TouchSafe to open your items. They were saved by a newer version. Nothing was changed."

    // The `reader` of a file, never lower than what this version writes. A file without the numbers comes from
    // before they existed, which is format 1. A number that is not a number is from a version that we cannot know.
    static func reader(of fields: [String:JSON]) throws -> Int {
        guard let said = fields["reader"] else { return reader }
        guard let needs = said.number, needs <= current else { throw Newer() }
        return max(needs,reader)
    }
    static func numbers(_ reader: Int) -> [String:JSON] { ["format":.int(current),"reader":.int(reader)] }
}

extension Problem {
    static let newer = Problem("This item was made by a newer version of TouchSafe. Update the app to change it. Nothing was changed.")
}

extension Item {
    static let newerWords = "Made by a newer TouchSafe. Update to open it."
}
