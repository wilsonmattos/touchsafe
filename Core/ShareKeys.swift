import CryptoKit
import Foundation
import Security

// This device's sharing keys for real: the Secure Enclave and this device's own Keychain. Kept apart from PeopleShare.swift,
// which is pure. Tests bring software keys (ShareChip.software).
extension ShareDevice {
    #if TESTING
    // A test that forgets to bring its own gets none. The way to the Secure Enclave and the Keychain is not even compiled.
    static let live: ShareDevice? = nil
    #else
    // nil where sharing cannot work: no Secure Enclave (a virtual Mac, the simulator), or no Keychain of the app's own (a
    // build without its entitlements). The screens hide sharing then.
    static let live: ShareDevice? = SecureEnclave.isAvailable && ShareKeyStore.supported ? ShareDevice(chip:.live,store:.live) : nil
    #endif
}

#if !TESTING
extension ShareChip {
    // Both keys in the Secure Enclave, with the rule in DeviceVault.shareAccess(): this device only, while it is unlocked,
    // and no Face ID or Touch ID each time. Opening and making a share happen inside a vault that is open already.
    static let live = ShareChip(make:{
        let agree = try DeviceVault.shareAgreeKey(), sign = try DeviceVault.shareSignKey()
        return ShareHandles(agree:agree.dataRepresentation,sign:sign.dataRepresentation,agreeKey:agree.publicKey.x963Representation,signKey:sign.publicKey.x963Representation)
    },agree:{ handle,peer in try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation:handle).sharedSecretFromKeyAgreement(with:peer) },
      sign:{ handle,message in try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation:handle).signature(for:message).rawRepresentation })
}
// In this device's own Keychain, beside the Access PIN: not in iCloud, not on a new device.
extension ShareKeyStore {
    private static let place: [CFString:Any] = [kSecClass:kSecClassGenericPassword,kSecAttrService:"com.rapidcrush.touchsafe.share",kSecAttrAccount:"keys",
                                                kSecAttrSynchronizable:false,kSecUseDataProtectionKeychain:true]
    // Whether this build may use a Keychain of its own at all. Asked once; "not there" is a yes.
    static let supported: Bool = {
        let status = SecItemCopyMatching(place.merging([kSecMatchLimit:kSecMatchLimitOne]) { $1 } as CFDictionary,nil)
        return status != errSecMissingEntitlement && status != errSecNotAvailable
    }()
    static let live = ShareKeyStore(load:{
        var found: CFTypeRef?
        switch SecItemCopyMatching(place.merging([kSecReturnData:true,kSecMatchLimit:kSecMatchLimitOne]) { $1 } as CFDictionary,&found) {
        case errSecSuccess:
            guard let data = found as? Data, let handles = try? JSONDecoder().decode(ShareHandles.self,from:data) else { throw Problem("The sharing keys of this device could not be read.") }
            return handles
        case errSecItemNotFound: return nil
        case let code: throw NSError(domain:NSOSStatusErrorDomain,code:Int(code))
        }
    },save:{ handles in
        let new = place.merging([kSecValueData:try JSONEncoder().encode(handles),kSecAttrAccessible:kSecAttrAccessibleWhenUnlockedThisDeviceOnly,kSecAttrLabel:"TouchSafe sharing keys"]) { $1 }
        guard SecItemAdd(new as CFDictionary,nil) == errSecSuccess else { throw Problem("The sharing keys could not be kept on this device. Nothing was changed.") }
    },remove:{
        let status = SecItemDelete(place as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
    })
}
#endif
