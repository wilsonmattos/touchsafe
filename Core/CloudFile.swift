import CommonCrypto
import CryptoKit
import Foundation

// How a device file and a daily copy are locked: a header, the salt, then AES-256-GCM of the JSON. Header and salt are
// authenticated with it. The key comes from the Recovery Key. The cost is fixed by the number in the header, so no
// file can ask for another one.
enum CloudFile {
    static let family = Data("TouchSafe/backup/".utf8), magic = Data("TouchSafe/backup/1\n".utf8)
    #if TESTING
    nonisolated(unsafe) static var rounds = 1_200_000      // the random runs about the key make hundreds, see KeySimulation
    #else
    static let rounds = 1_200_000
    #endif
    enum Opened { case json(JSON), stranger, newer, broken }      // stranger: another password, or damaged

    static func derive(_ password: String,salt: Data) throws -> Data {
        let typed = Array(password.precomposedStringWithCanonicalMapping.utf8CString)
        guard typed.count > 1, typed.count <= 1025, salt.count == 32 else { throw Problem("This password cannot be used. Nothing was changed.") }
        var out = [UInt8](repeating:0,count:32)
        defer { for i in out.indices { out[i] = 0 } }
        let code = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),typed,typed.count-1,[UInt8](salt),salt.count,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),UInt32(rounds),&out,32)
        guard code == kCCSuccess else { throw Problem("No key could be made from this password. Nothing was changed.") }
        return Data(out)
    }
    // Six groups of five, without letters and digits that look alike.
    static func newPassword() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return (0..<6).map { _ in String((0..<5).map { _ in letters.randomElement()! }) }.joined(separator:"-")
    }
    // It begins with the time it was made. Every file shows its salt, so two devices that each made a password agree on which
    // one is older without opening anything, see isOlder. The other 24 bytes make it different from every other one.
    static func newSalt(_ now: Date = Date()) -> Data {
        withUnsafeBytes(of:UInt64(max(0,now.timeIntervalSince1970*1000)).bigEndian) { Data($0) }+SymmetricKey(size:.init(bitCount:192)).withUnsafeBytes { Data($0) }
    }
    // The one rule for two passwords: the older one stays. It is a fixed order, so nobody ever changes back.
    static func isOlder(_ salt: Data,than other: Data) -> Bool { salt.lexicographicallyPrecedes(other) }
    #if TESTING
    nonisolated(unsafe) static var clock: () -> Date = { Date() }       // the clocks of devices differ, see KeySimulation
    #else
    private static let clock: () -> Date = { Date() }
    #endif
    static func new() throws -> CloudSecret {
        let password = newPassword(), salt = newSalt(clock())
        return CloudSecret(password:password,salt:salt,key:try derive(password,salt:salt))
    }

    static func salt(of file: Data) -> Data? { file.count >= magic.count+60 && file.starts(with:magic) ? Data(file.dropFirst(magic.count).prefix(32)) : nil }
    static func seal(_ json: JSON,_ secret: CloudSecret) throws -> Data {
        var clear = try JSONEncoder().encode(json)
        defer { clear.resetBytes(in:0..<clear.count) }
        let header = magic+secret.salt
        guard clear.count <= sizeLimit/2, let box = try AES.GCM.seal(clear,using:SymmetricKey(data:secret.key),authenticating:header).combined else { throw Problem("The file for iCloud is too large.") }
        return header+box
    }
    static func open(_ file: Data,key: Data) -> Opened {
        guard file.starts(with:magic) else { return file.starts(with:family) ? .newer : .broken }
        guard file.count >= magic.count+60 else { return .broken }
        guard let box = try? AES.GCM.SealedBox(combined:file.dropFirst(magic.count+32)),
              var clear = try? AES.GCM.open(box,using:SymmetricKey(data:key),authenticating:file.prefix(magic.count+32)) else { return .stranger }
        defer { clear.resetBytes(in:0..<clear.count) }
        return (try? JSONDecoder().decode(JSON.self,from:clear)).map(Opened.json) ?? .newer
    }
}

// What somebody typed or pasted, against a password that TouchSafe made: small letters, spaces and missing hyphens are no
// mistakes. nil when it is not one of those.
func madePassword(_ typed: String) -> String? {
    let plain = Array(typed.uppercased().filter { !$0.isWhitespace && $0 != "-" })
    guard plain.count == 30, plain.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
    return stride(from:0,to:30,by:5).map { String(plain[$0..<$0+5]) }.joined(separator:"-")
}
func samePassword(_ typed: String,_ password: String) -> Bool { CardWords.edges(typed) == password || madePassword(typed) == password }

// The names of everything in iCloud, from the top of the app's own folder there.
enum CloudName {
    static func device(_ id: UUID) -> String { "TouchSafe-"+id.uuidString }
    static func photo(_ id: UUID) -> String { "Photos/"+id.uuidString }
    static func copy(_ id: UUID,_ day: String) -> String { "History/"+id.uuidString+"-"+day }
    // The note that a Recovery Key was changed, named by the salt of the old one, see CloudBox.note(after:).
    static func keyNote(_ salt: Data) -> String { "Keys/"+salt.map { String(format:"%02x",$0) }.joined() }
    // The salt that such a name is about. nil: no note, or a double that iCloud made of one.
    static func keyNote(in name: String) -> Data? {
        let digits = Array(name.dropFirst(5).utf8)
        guard name.hasPrefix("Keys/"), digits.count == 64 else { return nil }
        let bytes = stride(from:0,to:64,by:2).compactMap { UInt8(String(decoding:digits[$0..<$0+2],as:UTF8.self),radix:16) }
        return bytes.count == 32 ? Data(bytes) : nil
    }
    static func device(in name: String) -> UUID? { name.hasPrefix("TouchSafe-") ? UUID(uuidString:String(name.dropFirst(10))) : nil }
    // iCloud renames one of two files with the same name, such as "<ID> 2". Both are this photo.
    static func photo(in name: String) -> UUID? { name.hasPrefix("Photos/") ? UUID(uuidString:String(name.dropFirst(7).prefix(36))) : nil }
    static func copy(in name: String) -> (device: UUID,day: String)? {
        guard name.hasPrefix("History/"), name.count == 8+36+11, let id = UUID(uuidString:String(name.dropFirst(8).prefix(36))) else { return nil }
        return (id,String(name.suffix(10)))
    }
    // A Start Over moves everything into a folder of its own, such as "Set Aside 2026-12-19 15.30.12". Nothing in there is
    // read as this person's iCloud again, sent to or erased. Only the salts of its device files and its key notes are looked
    // at, see CloudBox.past.
    static let asidePrefix = "Set Aside "
    // What could not go back after a Start Over that did not finish, see CloudBox.putBack. A device looks in there for its own
    // file, for key notes, and for a picture that is nowhere else. Nothing in there is ever moved or changed.
    static let notBackPrefix = "Not Put Back "
    // The folder of a Start Over that a name begins with, and the name without it. nil: it is in neither.
    static func inFolder(_ name: String) -> (folder: String,rest: String)? {
        guard name.hasPrefix(asidePrefix) || name.hasPrefix(notBackPrefix), let cut = name.firstIndex(of:"/") else { return nil }
        return (String(name[..<cut]),String(name[name.index(after:cut)...]))
    }
    static func aside(_ now: Date) -> String {
        let f = form(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return asidePrefix+f.string(from:now)
    }
    // Older systems keep a hidden file in the place of one that is not here: "Photos/.<name>.icloud"
    static func plain(_ name: String) -> String {
        var parts = name.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard let last = parts.last, last.hasPrefix("."), last.hasSuffix(".icloud") else { return name }
        parts[parts.count-1] = String(last.dropFirst().dropLast(7))
        return parts.joined(separator:"/")
    }
    private static func form() -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier:"en_US_POSIX"); f.calendar = Calendar(identifier:.gregorian); f.timeZone = TimeZone(identifier:"UTC"); f.dateFormat = "yyyy-MM-dd"
        return f
    }
    static func day(_ time: Int) -> String { form().string(from:Date(timeIntervalSince1970:TimeInterval(time))) }
    static func date(_ day: String) -> Date? { form().date(from:day) }
}
