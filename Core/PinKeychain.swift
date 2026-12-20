import CryptoKit
import Foundation
import LocalAuthentication
import Security

// The real chip and the real Keychain for the Access PIN, see AccessPin.swift.
extension PinGuard {
    #if TESTING
    // A test that forgets to bring its own gets nothing. The way to the Secure Enclave and the Keychain is not even compiled.
    static let live = PinGuard(chip:PinChip(make:{ _ in throw LockProblem.turnedOff },agree:{ _,_,_ in throw LockProblem.turnedOff }),
                               store:PinStore(load:{ nil },save:{ _ in throw LockProblem.turnedOff },erase:{},tries:{ PinTries() },keep:{ _ in throw LockProblem.turnedOff }))
    #else
    static let live = PinGuard(chip:.live,store:.live)
    #endif
}

#if !TESTING
extension PinChip {
    // A key in the Secure Enclave that only works with this PIN (.applicationPassword), and only while this device
    // has a passcode. The PIN is handed to the chip through the context, and nobody is asked: no sheet, no dialog.
    static let live = PinChip(make:{ pin in
        let ctx = try context(pin)
        defer { ctx.invalidate() }
        let key = try DeviceVault.pinKey(ctx)
        return (key.dataRepresentation,key.publicKey)
    },agree:{ chip,pin,peer in
        let ctx = try context(pin)
        defer { ctx.invalidate() }
        return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation:chip,authenticationContext:ctx).sharedSecretFromKeyAgreement(with:peer)
    })
    private static func context(_ pin: String) throws -> LAContext {
        let ctx = LAContext()
        ctx.interactionNotAllowed = true
        guard ctx.setCredential(Data(pin.utf8),type:.applicationPassword) else { throw Problem("The Access PIN could not be used on this \(Device.name).") }
        return ctx
    }
}

// In this device's own Keychain, beside the record of the faces: not in iCloud, not on a new device.
extension PinStore {
    private static func place(_ account: String) -> [CFString:Any] {
        [kSecClass:kSecClassGenericPassword,kSecAttrService:"com.rapidcrush.touchsafe.pin",kSecAttrAccount:account,kSecAttrSynchronizable:false,kSecUseDataProtectionKeychain:true]
    }
    // nil: there is none. No answer is not "none".
    private static func read(_ account: String) throws -> Data? {
        var found: CFTypeRef?
        switch SecItemCopyMatching(place(account).merging([kSecReturnData:true,kSecMatchLimit:kSecMatchLimitOne]) { $1 } as CFDictionary,&found) {
        case errSecSuccess: return found as? Data ?? Data()
        case errSecItemNotFound: return nil
        case let code: throw NSError(domain:NSOSStatusErrorDomain,code:Int(code))
        }
    }
    private static func write(_ account: String,_ data: Data) throws {
        let status = SecItemUpdate(place(account) as CFDictionary,[kSecValueData:data] as CFDictionary)
        if status == errSecSuccess { return }
        let new = place(account).merging([kSecValueData:data,kSecAttrAccessible:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        guard status == errSecItemNotFound, SecItemAdd(new as CFDictionary,nil) == errSecSuccess else { throw Problem("The Keychain could not be written.") }
    }
    static let live = PinStore(load:{
        try read("key").map { data in
            guard let seal = try? JSONDecoder().decode(PinSeal.self,from:data), seal.version == 1 else { throw Problem("This is no Access PIN of TouchSafe.") }
            return seal
        }
    },save:{ try write("key",JSONEncoder().encode($0)) },erase:{
        let status = SecItemDelete(place("key") as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem("The Access PIN could not be turned off. Try again.") }
    },tries:{ try read("tries").map(PinTries.read) ?? PinTries() },keep:{ try write("tries",JSONEncoder().encode($0)) })
}
#endif
