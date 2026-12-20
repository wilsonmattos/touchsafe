import Foundation
import Security

// The Recovery Key, shared with this person's other devices by iCloud Keychain, which Apple encrypts end to end. Only
// TouchSafe signed by the same developer can read it. Other builds find nothing and ask for the Recovery Key.
// Passed in, because no test may use the real Keychain.
struct CloudKeys: Sendable {
    struct Shared: Equatable, Sendable { var password: String, salt: Data }
    // Usually one, the oldest first. Two devices that met late each made their own.
    var load: @Sendable () -> [Shared]
    // Each Recovery Key has an entry of its own. Nothing here replaces one: files somewhere may need it.
    var share: @Sendable (CloudSecret) -> Bool
    // Only for Delete the iCloud Copy, once no file in iCloud is left that any of them locks: every entry goes, and the
    // number removed and the number that is still there.
    var forget: @Sendable () -> (removed: Int,left: Int)
    #if TESTING
    static let live = CloudKeys(load:{ [] },share:{ _ in false },forget:{ (0,0) })
    #else
    static let live = CloudKeys.kept(on:.live)
    #endif
}

// The items of one service in iCloud Keychain, by account. Tests bring a dictionary.
struct KeyShelf: Sendable {
    // What iCloud Keychain answered. `failed`: it gave no answer, which is never "none".
    enum Read: Equatable, Sendable { case found(Data), none, failed }
    var accounts: @Sendable (_ service: String) -> [String]?        // nil: no list at all
    var read: @Sendable (_ service: String,_ account: String) -> Read
    var add: @Sendable (_ service: String,_ account: String,_ label: String,_ data: Data) -> Bool
    var remove: @Sendable (_ service: String,_ account: String) -> Bool      // true only when it is known to be gone

    // The answers of the system, in these words. Anything but success or "not found" is no answer.
    static func listed(_ code: OSStatus,_ found: CFTypeRef?) -> [String]? {
        switch code {
        case errSecSuccess: return (found as? [[CFString:Any]]).map { $0.compactMap { $0[kSecAttrAccount] as? String } }
        case errSecItemNotFound: return []
        default: return nil
        }
    }
    static func read(_ code: OSStatus,_ found: CFTypeRef?) -> Read {
        switch code {
        case errSecSuccess: return (found as? Data).map(Read.found) ?? .failed
        case errSecItemNotFound: return .none
        default: return .failed
        }
    }
    static func gone(_ code: OSStatus) -> Bool { code == errSecSuccess || code == errSecItemNotFound }
}

extension CloudKeys {
    static let service = "com.rapidcrush.touchsafe.recovery", label = "TouchSafe recovery key"
    static func account(_ salt: Data) -> String { "recovery-key-"+salt.prefix(16).map { String(format:"%02x",$0) }.joined() }

    static func kept(on shelf: KeyShelf) -> CloudKeys {
        // One for each salt, the oldest first.
        @Sendable func load() -> [Shared] {
            var found: [Data:Shared] = [:]
            for account in shelf.accounts(service) ?? [] {
                guard case .found(let data) = shelf.read(service,account), let json = try? JSONDecoder().decode(JSON.self,from:data),
                      let password = json.fields?["password"]?.string, let salt = json.fields?["salt"]?.data, found[salt] == nil else { continue }
                found[salt] = Shared(password:password,salt:salt)
            }
            return found.values.sorted { CloudFile.isOlder($0.salt,than:$1.salt) }
        }
        return CloudKeys(load:load,share:{ secret in
            if load().contains(where:{ $0.password == secret.password }) { return true }
            guard let data = try? JSONEncoder().encode(JSON.object(["password":.text(secret.password),"salt":.data(secret.salt)])) else { return false }
            return shelf.add(service,account(secret.salt),label,data)
        },forget:{
            // Without a list nothing is erased, and something may be left. Each entry that is there is erased, then the
            // Keychain is asked again: every entry that is not known to be gone counts as left.
            guard let before = shelf.accounts(service) else { return (0,1) }
            let refused = Set(before.filter { !shelf.remove(service,$0) })
            let after = shelf.accounts(service)
            let left = refused.union(after ?? [])
            return (Set(before).subtracting(left).count,after == nil ? max(1,left.count) : left.count)
        })
    }
}

#if !TESTING
extension KeyShelf {
    // Synchronized with iCloud Keychain, readable while the device is unlocked, as every Recovery Key was.
    private static func place(_ service: String) -> [CFString:Any] {
        [kSecClass:kSecClassGenericPassword,kSecAttrService:service,kSecAttrSynchronizable:true,kSecUseDataProtectionKeychain:true]
    }
    static let live = KeyShelf(accounts:{ service in
        var found: CFTypeRef?
        let code = SecItemCopyMatching(place(service).merging([kSecReturnAttributes:true,kSecMatchLimit:kSecMatchLimitAll]) { $1 } as CFDictionary,&found)
        return KeyShelf.listed(code,found)
    },read:{ service,account in
        var one: CFTypeRef?
        let code = SecItemCopyMatching(place(service).merging([kSecAttrAccount:account,kSecReturnData:true]) { $1 } as CFDictionary,&one)
        return KeyShelf.read(code,one)
    },add:{ service,account,label,data in
        SecItemAdd(place(service).merging([kSecAttrAccount:account,kSecValueData:data,kSecAttrAccessible:kSecAttrAccessibleWhenUnlocked,kSecAttrLabel:label]) { $1 } as CFDictionary,nil) == errSecSuccess
    },remove:{ service,account in
        KeyShelf.gone(SecItemDelete(place(service).merging([kSecAttrAccount:account]) { $1 } as CFDictionary))
    })
}
#endif
