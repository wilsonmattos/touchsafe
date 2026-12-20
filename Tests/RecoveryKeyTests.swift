import Foundation
import Security

// iCloud Keychain in memory, by service and account. `refuses`: every add and remove fails, as a full or locked Keychain
// would. `silent`: it gives no answer at all, as with errSecNotAvailable: no list, no read and no remove.
private final class Shelf: @unchecked Sendable {
    private let lock = NSLock()
    var items: [String:[String:Data]] = [:]
    var refuses = false, silent = false
    var shelf: KeyShelf {
        KeyShelf(accounts:{ service in self.lock.withLock { self.silent ? KeyShelf.listed(errSecNotAvailable,nil) : (self.items[service] ?? [:]).keys.sorted() } },
                 read:{ service,account in self.lock.withLock {
                     if self.silent { return KeyShelf.read(errSecNotAvailable,nil) }
                     return self.items[service]?[account].map(KeyShelf.Read.found) ?? .none
                 } },
                 add:{ service,account,_,data in self.lock.withLock {
                     guard !self.refuses, !self.silent, self.items[service]?[account] == nil else { return false }
                     self.items[service,default:[:]][account] = data
                     return true
                 } },
                 remove:{ service,account in self.lock.withLock {
                     guard !self.refuses, !self.silent else { return KeyShelf.gone(errSecNotAvailable) }
                     self.items[service]?[account] = nil
                     return true
                 } })
    }
    var snapshot: [String:[String:Data]] { lock.withLock { items } }
}
private func salt(_ n: UInt8) -> Data { Data(repeating:n,count:32) }

enum RecoveryKeyTests { @MainActor static func run() async {
    await test("T-190 a Recovery Key is kept under one service and one account for each salt, written once and read back") {
        try expect(CloudKeys.service == "com.rapidcrush.touchsafe.recovery" && CloudKeys.label == "TouchSafe recovery key" && CloudKeys.account(salt(1)) == "recovery-key-"+String(repeating:"01",count:16),"the names")
        let shelf = Shelf(), keys = CloudKeys.kept(on:shelf.shelf), made = CloudSecret(password:"MADE-KEY",salt:salt(1),key:Data(count:32))
        try expect(keys.load().isEmpty && keys.share(made) && shelf.snapshot.keys.sorted() == [CloudKeys.service] && shelf.snapshot[CloudKeys.service]?.count == 1,"\(shelf.snapshot)")
        try expect(keys.load() == [.init(password:"MADE-KEY",salt:salt(1))] && keys.share(made) && shelf.snapshot[CloudKeys.service]?.count == 1,"written twice, or not read back")
        // Two devices that met late each made their own: both are kept.
        try expect(keys.share(CloudSecret(password:"OTHER-KEY",salt:salt(2),key:Data(count:32))) && Set(keys.load().map(\.password)) == ["MADE-KEY","OTHER-KEY"],"a key of another salt is missing")
        let full = Shelf(); full.refuses = true
        try expect(!CloudKeys.kept(on:full.shelf).share(made) && full.snapshot.isEmpty,"a refused add says it worked")
    }
    await test("T-446 Delete the iCloud Copy removes every Recovery Key under TouchSafe's service, and nothing of another service") {
        let shelf = Shelf(), keys = CloudKeys.kept(on:shelf.shelf)
        for n: UInt8 in 1...3 { _ = keys.share(CloudSecret(password:"KEY-\(n)",salt:salt(n),key:Data(count:32))) }
        shelf.items["com.rapidcrush.touchsafe.other",default:[:]]["kept"] = Data("stays".utf8)
        let (removed,left) = keys.forget()
        try expect(removed == 3 && left == 0 && keys.load().isEmpty && shelf.snapshot[CloudKeys.service]?.isEmpty != false,"\(removed) removed, \(left) left")
        try expect(shelf.snapshot["com.rapidcrush.touchsafe.other"]?["kept"] == Data("stays".utf8),"another entry went too")
        // A Keychain that refuses says so, and nothing is said to be gone.
        _ = keys.share(CloudSecret(password:"KEY-4",salt:salt(4),key:Data(count:32))); shelf.refuses = true
        let (none,still) = keys.forget(); try expect(none == 0 && still == 1 && keys.load().count == 1,"\(none) removed, \(still) left")
    }
    await test("T-480 a Keychain that gives no answer is never read as empty: Delete the iCloud Copy erases nothing it cannot see and counts it as left, then finishes once it answers") {
        // The answers of the system: only success and "not found" say something.
        try expect(KeyShelf.listed(errSecNotAvailable,nil) == nil && KeyShelf.listed(errSecInteractionNotAllowed,nil) == nil && KeyShelf.listed(errSecItemNotFound,nil) == [],"a list without an answer")
        try expect(KeyShelf.read(errSecNotAvailable,nil) == .failed && KeyShelf.read(errSecItemNotFound,nil) == .none && KeyShelf.read(errSecSuccess,Data([1]) as CFData) == .found(Data([1])),"a read without an answer")
        try expect(!KeyShelf.gone(errSecNotAvailable) && !KeyShelf.gone(errSecInteractionNotAllowed) && KeyShelf.gone(errSecSuccess) && KeyShelf.gone(errSecItemNotFound),"a remove without an answer")
        let shelf = Shelf(), keys = CloudKeys.kept(on:shelf.shelf)
        for n: UInt8 in 1...2 { _ = keys.share(CloudSecret(password:"KEY-\(n)",salt:salt(n),key:Data(count:32))) }
        // No answer at all: nothing is erased, and one counts as left.
        shelf.silent = true
        let (none,unknown) = keys.forget()
        try expect(none == 0 && unknown >= 1 && shelf.snapshot[CloudKeys.service]?.count == 2,"\(none) removed, \(unknown) left")
        try expect(keys.load().isEmpty,"a Keychain without an answer gave keys")
        // A list, and removes that fail: each counts as left.
        (shelf.silent,shelf.refuses) = (false,true)
        let (kept,left) = keys.forget(); try expect(kept == 0 && left == 2,"\(kept) removed, \(left) left")
        // It answers again.
        shelf.refuses = false
        let (removed,still) = keys.forget(); try expect(removed == 2 && still == 0 && keys.load().isEmpty,"\(removed) removed, \(still) left")
    }
}}
