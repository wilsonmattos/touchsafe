#if DEBUG
import Foundation

// A made-up iCloud for the simulator and the tests of the screens: -icloud on. Nothing here touches iCloud or the Keychain.
enum DemoSky: String, CaseIterable, Sendable {
    case none
    case off, looking, new, downloading, ready, typed           // not connected yet, and what is found
    case on, unsent, offline, unsaved, other                    // connected. unsaved: the password is kept nowhere else
    case newFace                                                // connected, and the enrolled faces changed
    case older                                                  // connected, and another device has an older password
    case behind                                                 // connected, and a Start Over on another device set its password aside
    case foreign                                                // connected, its own file is gone, and the files there have another password
    case unproven, missing                                      // not connected, and nothing shows which password is the newest one
    case alone                                                  // connected, and no other device uses iCloud: Delete the iCloud Copy may go on
    case gone                                                   // off, after the iCloud copy was deleted on another device
    var connected: Bool { [.on,.unsent,.offline,.unsaved,.other,.newFace,.older,.behind,.foreign,.alone].contains(self) }
    var finding: CloudFinding {
        switch self {
        case .off: return .off
        case .looking: return .looking
        case .downloading: return .downloading(3)
        case .ready: return .ready(2)
        case .older: return .ready(1)
        case .typed, .behind, .foreign: return .needsPassword(2)
        case .unproven: return .unproven
        case .missing: return .missing(1)
        default: return .nothing
        }
    }
}
extension Demo {
    static var sky: DemoSky { UserDefaults.standard.string(forKey:"icloud").flatMap(DemoSky.init) ?? .none }
    static let password = "DEMQA-BCDEF-GHJKL-MNPQR-STUVW-XYZ23" // gitleaks:allow (invented demo key, debug builds only)
    static let oldPassword = "DEMQA-BCDEF-GHJKL-MNPQR-STUVW-XYZ22" // gitleaks:allow (invented demo key, debug builds only)
    static let lost = Item(id:id(40),kind:.card,title:"Lakeside Library",fields:[.number:"20017744",.notes:"Also opens the reading room."])
}

struct DemoCloud: CloudService {
    let sky: DemoSky
    var isThere: Bool { sky != .none }
    func search(_ own: Data?) -> AsyncStream<CloudFinding> { AsyncStream { $0.yield(sky.finding); $0.finish() } }
    func join(password: String?,_ own: Data?) async throws -> CloudSecret {
        try? await Task.sleep(for:.seconds(0.5))
        // One that was replaced connects nothing, and gives the items that it opens.
        if own == nil, let password, samePassword(password,Demo.oldPassword) { throw OldKey(password:Demo.oldPassword,certain:true,others:2,newest:Date(),unread:sky == .ready ? Unread(away:1,broken:1,newer:1) : Unread(),connects:sky == .ready) }
        guard password == nil || samePassword(password!,Demo.password) else { throw Problem(FaceGuard.wrong) }
        return secret
    }
    func turnOn() async throws -> (secret: CloudSecret,made: Bool)? { (secret,true) }
    func startOver(while pass: StepPass) async throws -> CloudSecret { try? await Task.sleep(for:.seconds(0.5)); return secret }
    func newKey() async throws -> CloudSecret { try? await Task.sleep(for:.seconds(0.5)); return secret }
    private var secret: CloudSecret { CloudSecret(password:Demo.password,salt:Data(count:32),key:Data(count:32)) }
}
struct DemoGate: VaultGate {
    let session: any VaultSession, proved: @Sendable () -> Void
    func enter(_ password: String) async throws -> any VaultSession {
        guard samePassword(password,Demo.password) else { throw Problem(FaceGuard.wrong) }
        proved()
        return session
    }
}

// The made-up vault with that iCloud around it. What was set outlives a lock, for the same made-up iCloud: the Mac's
// screens open one after another in one run, and one that turned iCloud off must not turn it off for the next.
actor DemoCloudSession: VaultSession {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: [DemoSky:(status: CloudStatus,devices: [KnownDevice])] = [:]
    private let vault: any VaultSession, sky: DemoSky
    private var now: (status: CloudStatus,devices: [KnownDevice]) { didSet { let (now,sky) = (now,sky); Self.lock.withLock { Self.kept[sky] = now } } }
    init(_ vault: any VaultSession,_ sky: DemoSky,today: Date = Date()) {
        self.vault = vault; self.sky = sky
        var status = CloudStatus(on:sky.connected)
        if status.on {
            status.received = today.addingTimeInterval(-3_600)
            status.passwordSaved = sky != .unsaved
            status.unsent = sky == .unsent || sky == .offline
            if sky == .offline { status.problem = "This \(Device.name) is offline. Changes are sent as soon as it is back online."; status.away = [Demo.full[0].photos[1].id:.offline] }
            if sky == .on { status.away = [Demo.full[0].photos[1].id:.notYet] }
            if sky == .older { status.older = OlderPassword(own:Data([1]),isHere:true); status.problem = CloudWords.older }
            if sky == .behind { status.older = OlderPassword(own:Data([1])); status.leftBehind = true; status.problem = CloudWords.behind; status.unsent = true }
            if sky == .foreign { status.older = OlderPassword(own:Data([1])); status.foreign = true; status.problem = CloudWords.foreign; status.unsent = true }
            if sky == .other { status.otherAccount = true; status.onlyInOther = 3 }
        }
        if sky == .gone { status.gone = true }
        let devices = [KnownDevice(id:Demo.id(50),name:Device.name,isThis:true,lastSeen:today),KnownDevice(id:Demo.id(51),name:"iPad",isThis:false,lastSeen:today.addingTimeInterval(-2*86_400)),
                       KnownDevice(id:Demo.id(52),name:"Mac",isThis:false,lastSeen:today.addingTimeInterval(-90*86_400))].filter { $0.isThis || sky != .alone }
        now = Self.lock.withLock { Self.kept[sky] } ?? (status,devices)
    }
    func items() async -> [Item] { await vault.items() }
    func save(_ item: Item,adding: [NewPhoto]) async throws -> [Item] { try await vault.save(item,adding:adding) }
    func photo(_ id: UUID) async throws -> Data {
        if now.status.away[id] != nil { throw PictureEdit.Unreadable() }
        return try await vault.photo(id)
    }
    func trash() async -> Trash { await vault.trash() }
    func change(_ change: TrashChange) async throws -> [Item] { try await vault.change(change) }
    func choose(_ question: Question,_ answer: Answer) async throws -> [Item] { try await vault.choose(question,answer) }
    func export(to file: URL,password: String,_ progress: @escaping Export.Progress) async throws -> ExportReport { try await vault.export(to:file,password:password,progress) }
    func importing(_ file: ExportContents,_ progress: @escaping Export.Progress) async throws -> Imported { try await vault.importing(file,progress) }
    func people() async -> SharingBook { await vault.people() }
    func sharing<T: Sendable>(_ work: @escaping @Sendable (SharingBook,UUID,Int) throws -> (T,SharingBook)) async throws -> T { try await vault.sharing(work) }
    func take(_ received: ReceivedShare,as id: UUID,adding: [NewPhoto]) async throws -> [Item] { try await vault.take(received,as:id,adding:adding) }
    func connect(_ secret: CloudSecret) async throws -> [Item] { now.status = CloudStatus(on:true,passwordSaved:false); return await items() }
    func useThisAccount() async throws -> [Item] { now.status.otherAccount = false; now.status.onlyInOther = 0; return await items() }
    func startedOver(_ secret: CloudSecret) async throws -> [Item] { now.status = CloudStatus(on:true,passwordSaved:false); return await items() }
    func oldItems(_ key: OldKey,without: Bool,while pass: StepPass) async throws -> OldItems {
        _ = try await vault.save(Demo.lost,adding:[])
        return OldItems(items:[Demo.lost.title,"Harbor Bank"],pictures:3,left:["Back picture of Harbor Bank"],unread:sky == .ready ? Unread(away:1,broken:1,newer:1) : Unread(),connects:key.connects)
    }
    func changeKey(_ secret: CloudSecret) async throws { now.status.passwordSaved = false }
    func disconnect() async throws { now.status = CloudStatus() }
    func cloud() async -> CloudStatus { now.status }
    func backupPassword() async -> String? { now.status.on ? Demo.password : nil }
    func notePasswordSaved() async throws { now.status.passwordSaved = true }
    func isBackupPassword(_ password: String) async throws -> Bool { samePassword(password,Demo.password) }
    func devices() async -> [KnownDevice] { now.devices }
    func rename(_ name: String) async throws {
        guard let name = DeviceLabel.tidy(name) else { throw Problem(DeviceLabel.problem) }
        now.devices = now.devices.map { $0.isThis ? KnownDevice(id:$0.id,name:name,isThis:true,lastSeen:$0.lastSeen) : $0 }
    }
    func remove(device: UUID) async throws { now.devices.removeAll { $0.id == device } }
    func copies() async -> [DailyCopy] { (1...3).map { DailyCopy(id:"copy \($0)",day:Date(timeIntervalSince1970:TimeInterval(VaultBody.demoNow-$0*86_400))) } }
    func items(in copy: DailyCopy) async throws -> [Item] { await items().filter { $0.id != Demo.lost.id }+[Demo.lost] }
    func bring(_ item: UUID,from copy: DailyCopy,without: Set<UUID>) async throws -> Brought { Brought(items:try await vault.save(Demo.lost,adding:[])) }
    func eraseCheck() async -> EraseCheck { try? await Task.sleep(for:.seconds(0.3)); return EraseCheck(devices:now.devices.filter { !$0.isThis }) }
    func eraseCloud() async throws -> Erased {
        guard await eraseCheck().mayErase else { throw Problem(CloudWords.stillUsed) }
        now.status = CloudStatus()
        return Erased(devices:3,copies:14,pictures:37,folders:1,others:4,keys:1)
    }
    func eraseRest() async throws -> Erased { now.status = CloudStatus(); return Erased(pictures:5,keys:1) }
}
#endif
