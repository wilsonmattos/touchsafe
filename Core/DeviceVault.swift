import CryptoKit
import Foundation
import LocalAuthentication
import Security

// The vault file that only this device can open. Shared by the iPhone, iPad and Mac app.
struct DeviceFile: Codable {
    let version: Int
    let wrapped: Data           // the device key. Only the Secure Enclave that made it can use it
    let peer: Data
    var box: Data
    static let name = Data("TouchSafe/device/1".utf8)
    var header: Data { Self.name + wrapped + peer }

    static func read(_ raw: Data) throws -> DeviceFile {
        struct Format: Decodable { let version: Int }
        guard try JSONDecoder().decode(Format.self,from:raw).version <= 1 else { throw DeviceVault.Newer() }
        let file = try JSONDecoder().decode(DeviceFile.self,from:raw)
        guard file.version == 1, file.peer.count == 65, file.wrapped.count <= 32768 else { throw Problem("This is not a vault. Nothing was changed.") }
        return file
    }
}

enum DeviceVault {
    // The right key, and contents that this version cannot read.
    struct Newer: Error {}

    // Only a face or a finger. Without .devicePasscode or .userPresence the passcode opens nothing.
    static func access() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        #if DEBUG && targetEnvironment(simulator)
        // A simulator refuses to make a key that needs a face. Here only the question before it asks for one.
        let flags: SecAccessControlCreateFlags = .privateKeyUsage
        #else
        let flags: SecAccessControlCreateFlags = [.privateKeyUsage,.biometryAny]
        #endif
        guard let access = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            flags,&error) else {
            _ = error?.takeRetainedValue()
            throw Problem("Unable to enforce biometric access.")
        }
        return access
    }
    // The second key, of the Access PIN: only with that PIN, and only while this device has a passcode. No face
    // and no finger, see AccessPin.swift. Here so that every access rule of a key is in this one file.
    static func pinAccess() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        guard let rule = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,[.privateKeyUsage,.applicationPassword],&error) else {
            _ = error?.takeRetainedValue()
            throw Problem("The Access PIN could not be set on this \(Device.name). Nothing was changed.")
        }
        return rule
    }
    // The key of the Access PIN itself, made here beside its rule. The PIN reaches the chip through the context.
    static func pinKey(_ ctx: LAContext) throws -> SecureEnclave.P256.KeyAgreement.PrivateKey {
        try SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:pinAccess(),authenticationContext:ctx)
    }
    // The two keys of sharing with a person (Core/ShareKeys.swift): this device only, while it is unlocked, and nobody is
    // asked each time. They are used only inside a vault that is open already, and they open nothing of the vault.
    static func shareAccess() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        guard let rule = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,[.privateKeyUsage],&error) else {
            _ = error?.takeRetainedValue()
            throw Problem("Sharing could not be set up on this \(Device.name). Nothing was changed.")
        }
        return rule
    }
    // The key that receives shares, and the one that signs cards and shares. Made here beside their rule.
    static func shareAgreeKey() throws -> SecureEnclave.P256.KeyAgreement.PrivateKey {
        try SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:shareAccess())
    }
    static func shareSignKey() throws -> SecureEnclave.P256.Signing.PrivateKey {
        try SecureEnclave.P256.Signing.PrivateKey(compactRepresentable:false,accessControl:shareAccess())
    }
    // Opens the file, or makes a new device key when there is none. Nothing is
    // written here. The context decides how the person is asked.
    static func open(_ file: URL,context ctx: LAContext) throws -> (bytes: Data?,envelope: DeviceFile,key: SymmetricKey) {
        let device: SecureEnclave.P256.KeyAgreement.PrivateKey
        let env: DeviceFile
        let bytes: Data?
        if FileManager.default.fileExists(atPath:file.path) {
            let raw = try readLimited(file)
            env = try DeviceFile.read(raw)
            bytes = raw
            device = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation:env.wrapped,authenticationContext:ctx)
        } else {
            device = try SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:access(),authenticationContext:ctx)
            let peer = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
            env = DeviceFile(version:1,wrapped:device.dataRepresentation,peer:peer,box:Data())
            bytes = nil
        }
        let shared = try device.sharedSecretFromKeyAgreement(with:P256.KeyAgreement.PublicKey(x963Representation:env.peer))
        return (bytes,env,shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:env.peer,sharedInfo:DeviceFile.name,outputByteCount:32))
    }

    static func seal(_ body: VaultBody,key: SymmetricKey,header: Data) throws -> Data {
        var clear = try JSONEncoder().encode(body.json)
        defer { clear.resetBytes(in:0..<clear.count) }
        guard clear.count <= sizeLimit/2, let box = try AES.GCM.seal(clear,using:key,authenticating:header).combined else {
            throw Problem("The vault is too large to save safely. Nothing was changed.")
        }
        return box
    }
    static func read(_ envelope: DeviceFile,key: SymmetricKey) throws -> VaultBody {
        try body(contents(envelope,key:key))
    }
    // As it was saved, whatever version wrote it
    static func contents(_ envelope: DeviceFile,key: SymmetricKey) throws -> JSON {
        var clear = try AES.GCM.open(AES.GCM.SealedBox(combined:envelope.box),using:key,authenticating:envelope.header)
        defer { clear.resetBytes(in:0..<clear.count) }
        do { return try JSONDecoder().decode(JSON.self,from:clear) } catch { throw Newer() }
    }
    static func body(_ json: JSON) throws -> VaultBody { do { return try VaultBody(OldVault.broughtUp(json)) } catch { throw Newer() } }

    // The only place a vault is saved. Returns the bytes that are now in the vault file.
    //
    // New photos are on the disk and proven to open before the vault names them. Until the vault is
    // written everything is as it was. After that the save has happened: a photo that keeps its
    // waiting name opens all the same, and the next visit gives it the final one.
    static func write(_ body: VaultBody,adding photos: [SealedPhoto] = [],in folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey,
                      expecting original: Data?,keepPrevious: Bool = false) throws -> Data {
        try folder.locked { try writeLocked(body,adding:photos,in:folder,envelope:envelope,key:key,expecting:original,keepPrevious:keepPrevious) }
    }
    // Only while holding the lock of the folder, see VaultUpkeep.bring
    static func writeLocked(_ body: VaultBody,adding photos: [SealedPhoto] = [],in folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey,
                            expecting original: Data?,keepPrevious: Bool = false) throws -> Data {
        guard try folder.vaultBytes() == original else { throw Problem("The vault changed in another window. Nothing was saved. Open it again.") }
        var env = envelope
        env.box = try seal(body,key:key,header:env.header)
        let data = try JSONEncoder().encode(env)
        // People are not in the vault file: they are in people.v1 beside it, see Core/ShareVault.swift.
        var bare = body
        bare.sharing = SharingBook()
        guard data.count <= sizeLimit, try read(DeviceFile.read(data),key:key) == bare else {
            throw Problem("The vault could not be verified. Nothing was changed.")
        }
        // People are in people.v1, never in the vault file. They are written after the vault and its photos: a save that
        // ends or fails before that leaves them as they were, so a share is never remembered as added while its item is not
        // (VaultBody.taking). A save that changes only People leaves the vault file as it is and writes people.v1 alone.
        let peopleChange = peopleDiffer(body.sharing,in:folder,envelope:env,key:key)
        if peopleChange, photos.isEmpty, !keepPrevious, let original, (try? read(DeviceFile.read(original),key:key)) == bare {
            try keepPeople(body.sharing,in:folder,envelope:env,key:key)
            return original
        }
        do {
            for photo in photos { try folder.keepWaiting(photo) }
            // The same device key, so the copy is as protected as the vault itself.
            if keepPrevious, let original { try folder.replace(folder.previous,with:original,.previousReady,.previousWritten) }
            try folder.replace(folder.vault,with:data,.vaultReady,.vaultWritten)
        } catch {
            photos.forEach { folder.dropWaiting($0.id) }
            throw error
        }
        photos.forEach { folder.finish($0.id) }
        // The save has happened. People that cannot be written now stay as they were on the disk, and the next save writes
        // them again (keepPeople compares with the file); with iCloud on, a share added meanwhile is remembered there as well.
        if peopleChange { try? keepPeople(body.sharing,in:folder,envelope:env,key:key) }
        return data
    }
    // Clears up after a save that the app did not finish. Never while another visit is saving, and never
    // by a vault that is no longer the one on the disk: either could name a photo that this one does not know.
    static func tidy(_ body: VaultBody,in folder: VaultFolder,expecting original: Data?) {
        try? folder.locked { if try folder.vaultBytes() == original { folder.tidy(named:body.json.ids) } }
    }
}
