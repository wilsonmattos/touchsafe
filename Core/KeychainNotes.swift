import Foundation
import Security

// The one thing about the vault that lies outside its folder: the name of this device and how many changes it has
// made. A vault that is behind this is an older one that was restored. It says nothing about any item, stays on
// this device and does not go into iCloud Keychain.
extension NoteKeeper {
    #if TESTING
    // A test that forgets to bring its own gets none. The way to the real Keychain is not even compiled.
    static let live = NoteKeeper.none
    #else
    private static let place: [CFString:Any] = [kSecClass:kSecClassGenericPassword,kSecAttrService:"com.rapidcrush.touchsafe.vault",kSecAttrAccount:"device",
                                                kSecAttrSynchronizable:false,kSecUseDataProtectionKeychain:true]
    static let live = NoteKeeper(read:{
        var found: CFTypeRef?
        let status = SecItemCopyMatching(place.merging([kSecReturnData:true,kSecMatchLimit:kSecMatchLimitOne]) { $1 } as CFDictionary,&found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Problem("The Keychain could not be read.") }
        return try KeychainNote.decode(data)
    },write:{ note in
        let data = try JSONEncoder().encode(note.json)
        let status = SecItemUpdate(place as CFDictionary,[kSecValueData:data] as CFDictionary)
        if status == errSecSuccess { return }
        let new = place.merging([kSecValueData:data,kSecAttrAccessible:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        guard status == errSecItemNotFound, SecItemAdd(new as CFDictionary,nil) == errSecSuccess else { throw Problem("The Keychain could not be written.") }
    },remove:{
        let status = SecItemDelete(place as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem("The Keychain could not be written.") }
    })
    #endif
}

extension KeychainNote {
    // Outside the Keychain code so that a test can reach it. Anything that is not a note is NoteMalformed.
    static func decode(_ data: Data) throws -> KeychainNote {
        do { return try KeychainNote(JSONDecoder().decode(JSON.self,from:data)) } catch { throw NoteMalformed() }
    }
    init(_ json: JSON) throws {
        guard let mark = Mark(json), let earlier = json.fields?["earlier"]?.idSet else { throw Problem("This is no note of TouchSafe.") }
        self.init(device:mark.device,count:mark.count,earlier:earlier)
    }
    var json: JSON { .object(["device":.id(device),"count":.int(count),"earlier":.ids(earlier)]) }
}
