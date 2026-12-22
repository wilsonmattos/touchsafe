import CryptoKit
import Foundation

// One unlocked visit to this device's vault. Runs on its own queue, so waiting
// for a file never holds up the screens or Swift's shared threads.
//
// There is no await between reading the body and writing the file, so no other
// call runs in between.
actor VaultVisit: VaultSession {
    private let queue = DispatchSerialQueue(label:"com.rapidcrush.touchsafe.vault",qos:.userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    let folder: VaultFolder, upkeep: VaultUpkeep
    let clock: @Sendable () -> Int              // seconds since 1970, for the date of a deletion
    let cloudBox: CloudBox?                     // nil: no iCloud in this build or test
    var memory = CloudMemory()                  // see CloudRound.swift
    var kept: Kept
    private(set) var retired = false
    var body: VaultBody { kept.body }
    // Tests pass a random key and any envelope. The app passes what DeviceVault.open returned.
    init(folder: VaultFolder,envelope: DeviceFile,key: SymmetricKey,disk: Data?,clock: @escaping @Sendable () -> Int,note: NoteKeeper = .none,cloud: CloudBox? = nil) throws {
        try offMain()
        let json = disk == nil ? nil : try DeviceVault.contents(envelope,key:key)
        var kept = Kept(body:try json.map(DeviceVault.body) ?? VaultBody(),disk:disk)
        if disk != nil { kept.body.sharing = DeviceVault.people(in:folder,envelope:envelope,key:key) }
        DeviceVault.tidy(kept.body,in:folder,expecting:disk)
        upkeep = VaultUpkeep(folder:folder,envelope:envelope,key:key,clock:clock,note:note)
        upkeep.open(&kept,old:json.map(OldVault.fits) ?? false)
        self.folder = folder; self.clock = clock; self.kept = kept; cloudBox = cloud
    }

    func items() -> [Item] { body.list }
    func trash() -> Trash { body.thrown(now:clock()) }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let (sealed,holding) = try adding.sealed()
        try upkeep.save(body.saving(item,adding:sealed,holding:holding,now:clock()),adding:sealed.map(\.photo),into:&kept)
        if body.own.secret != nil { memory.unsent = true }
        return body.list
    }
    func change(_ change: TrashChange) async throws -> [Item] {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        try upkeep.save(body.changed(change,now:clock()),into:&kept)
        if body.own.secret != nil { memory.unsent = true }
        return body.list
    }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        try upkeep.save(body.answering(question,answer,now:clock()),into:&kept)
        if body.own.secret != nil { memory.unsent = true }
        return body.list
    }
    // The vault as it is at this moment. The work runs beside this visit, so nothing else waits for it.
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport {
        if try await isBackupPassword(Export.tidy(password)) { throw Export.isBackupPassword }
        guard !retired else { throw LockProblem.canceled }
        let job = ExportJob(body,in:folder)
        return try await withCheckedThrowingContinuation { next in
            DispatchQueue.global(qos:.userInitiated).async { next.resume(with:Result { try job.write(to:file,password:password,progress) }) }
        }
    }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        let imported = try upkeep.importing(file,into:&kept,progress)
        if body.own.secret != nil, !imported.items.isEmpty { memory.unsent = true }
        return imported
    }
    func photo(_ id: UUID) async throws -> Data {
        guard let entry = body.photo(id) else { throw Problem("This photo is not in the vault.") }
        return try PhotoStore.read(entry,in:folder)
    }
    // A new vault is written before it holds anything, so that it stays the same vault. For the Access PIN.
    func keepEmpty() async throws {
        try offMain()
        guard !retired else { throw LockProblem.canceled }
        guard kept.disk == nil else { return }
        try upkeep.written(body,DeviceVault.write(body,in:folder,envelope:upkeep.envelope,key:upkeep.key,expecting:nil),&kept)
    }
    // Called before the next visit reads the file. From then on this one writes
    // nothing, or the next one could not save anymore.
    func retire() { retired = true }
}
