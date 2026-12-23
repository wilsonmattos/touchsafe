import CoreGraphics
import CryptoKit
import Foundation

// Each file named <Something>Tests.swift holds enum <Something>Tests with
// static func run() async. test.sh finds them, so nobody edits a shared list.
// Every name starts with the numbers of what it proves, so one can be run alone: test("T-71 a key of its own") { … }

// Takes the place of the system's settings store in test builds. The real one is
// saved by a system service in the real home folder, whatever folder a test uses.
final class UserDefaults: @unchecked Sendable {
    static let standard = UserDefaults()
    private let lock = NSLock()
    private var values: [String:Any] = [:]
    func object(forKey key: String) -> Any? { lock.withLock { values[key] } }
    func set(_ value: Any?,forKey key: String) { lock.withLock { values[key] = value } }
    func removeObject(forKey key: String) { set(nil,forKey:key) }
    func string(forKey key: String) -> String? { object(forKey:key) as? String }
    func bool(forKey key: String) -> Bool { object(forKey:key) as? Bool ?? false }
    func stringArray(forKey key: String) -> [String]? { object(forKey:key) as? [String] }
}

struct Failed: Error { let message: String }
func expect(_ ok: Bool,_ message: String) throws { if !ok { throw Failed(message:message) } }
func refuses(_ message: String,_ body: () async throws -> Void) async throws {
    do { try await body() } catch { return }
    throw Failed(message:message)
}

@MainActor enum Checks {
    static let wanted = CommandLine.arguments.dropFirst().first
    static var passed = 0, failed = 0
    static var begins: (String) -> Void = { _ in }      // told the name of each test that runs, for its time limit
}
@MainActor func test(_ name: String,_ body: @MainActor () async throws -> Void) async {
    if let wanted = Checks.wanted, name != wanted, !name.split(separator:" ").prefix(while:{ $0.hasPrefix("T-") }).contains(Substring(wanted)) { return }
    defer { fflush(stdout) }        // so that the last line before a crash is there
    Checks.begins(name)
    do { try await body(); Checks.passed += 1; print("ok    ",name) }
    catch { Checks.failed += 1; print("FAILED",name,"-",(error as? Failed)?.message ?? error.localizedDescription) }
}
// A test that waits for good must fail, not hang: 5 minutes for each, however many there are, and 25 for a whole run on the Mac,
// 35 for the logic tests, which are many more. A hosted Mac is several times slower than a desk's, and GitHub ends the job
// after 90. Both programs start it, see Tests/Mac/Offscreen.swift and test.sh.
final class TimeLimit: @unchecked Sendable {
    static let each = 300.0, whole = 1500.0
    private let lock = NSLock()
    private var name = "the start", since = ProcessInfo.processInfo.systemUptime
    @MainActor static func start(whole: Double = TimeLimit.whole) {
        let limit = TimeLimit(), began = limit.since
        Checks.begins = { name in limit.lock.withLock { (limit.name,limit.since) = (name,ProcessInfo.processInfo.systemUptime) } }
        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval:1)
                let (name,since) = limit.lock.withLock { (limit.name,limit.since) }
                if let words = over(name,since:since,began:began,now:ProcessInfo.processInfo.systemUptime,whole:whole) { print("FAILED \(words)"); fflush(stdout); exit(1) }
            }
        }
    }
    static func over(_ name: String,since: Double,began: Double,now: Double,whole: Double = TimeLimit.whole) -> String? {
        now-since > each ? "a test did not finish in 5 minutes: \(name)" : now-began > whole ? "the tests did not finish in \(Int(whole/60)) minutes" : nil
    }
}
// The recognizer of the device. On a busy Mac the system can take minutes to get it ready for a new program.
let vision = VisionTextReader()
func readerReady() async throws {
    let page = CGContext(data:nil,width:200,height:200,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!, blank = try PictureEdit.jpeg(page,quality:0.5)
    for _ in 0..<4 { do { _ = try await vision.page(blank,turns:0); return } catch {} }
    throw Failed(message:"the recognizer of this Mac does not get ready")
}
// A new empty folder inside this run's scratch home.
func scratchFolder() throws -> URL {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(UUID().uuidString,isDirectory:true)
    try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
    return url
}

// A device with a vault in a scratch folder and a random key in place of the Secure Enclave.
// Nothing here asks for Face ID or Touch ID: DeviceCheck gets its answers from the test.
final class DemoDevice: @unchecked Sendable {
    let folder: VaultFolder, key: SymmetricKey
    private let lock = NSLock()
    private var questions = 0, main = false, said: [String] = []
    var refusal: Error?             // what the person or the device answers
    var during: (@Sendable () async -> Void)?       // runs while the question is on the screen: what the app is told then
    var keyProblem: Error?          // what the key does after a yes
    var now = 1_800_000_000
    var note: KeychainNote?         // what this device keeps in its Keychain
    var share: ShareDevice?         // its sharing keys, for a service that forgets them with the vault
    init(_ url: URL? = nil,key: SymmetricKey = SymmetricKey(size:.bits256),reached: @escaping @Sendable (Step) -> Void = { _ in }) throws {
        folder = VaultFolder(url:try url ?? scratchFolder().appendingPathComponent("TouchSafe",isDirectory:true),reached:reached)
        self.key = key
    }
    var asked: Int { lock.withLock { questions } }
    var reasons: [String] { lock.withLock { said } }       // what each question said
    var usedMain: Bool { lock.withLock { main } }
    static let blank = DeviceFile(version:1,wrapped:Data("not a real key".utf8),peer:Data(repeating:4,count:65),box:Data())
    private(set) lazy var service = another()
    // A second program or window with the same vault and the same key.
    func another() -> DeviceVaultService {
        DeviceVaultService(folder:folder,check:DeviceCheck(name:{ "Face ID" },person:{ [unowned self] reason in
            self.lock.withLock { self.questions += 1; self.said.append(reason) }
            if let during = self.during { await during() }
            if let no = self.refusal { throw no }
            return { file in
                self.lock.withLock { self.main = self.main || Thread.isMainThread }
                if let problem = self.keyProblem { throw problem }
                return try self.opened(file)
            }
        },passcode:{ [unowned self] _ in if let no = self.refusal { throw no } }),clock:{ [unowned self] in self.now },note:NoteKeeper(read:{ [unowned self] in self.note },write:{ [unowned self] in self.note = $0 }),share:share)
    }
    private func opened(_ file: URL) throws -> (bytes: Data?,envelope: DeviceFile,key: SymmetricKey) {
        guard FileManager.default.fileExists(atPath:file.path) else { return (nil,Self.blank,key) }
        let raw = try readLimited(file)
        return (raw,try DeviceFile.read(raw),key)
    }
    func visit() async throws -> any VaultSession { try await service.open("test") }
    // The same without a service and without waiting. Not on the main thread.
    func visitNow() throws -> VaultVisit {
        try folder.prepare()
        let (bytes,envelope,key) = try opened(folder.vault)
        return try VaultVisit(folder:folder,envelope:envelope,key:key,disk:bytes,clock:{ 0 })
    }

    // What is really in the files, read without a visit.
    func saved(_ file: URL? = nil) throws -> VaultBody { try DeviceVault.read(DeviceFile.read(Data(contentsOf:file ?? folder.vault)),key:key) }
    func json() throws -> JSON {
        let file = try DeviceFile.read(Data(contentsOf:folder.vault))
        return try JSONDecoder().decode(JSON.self,from:AES.GCM.open(AES.GCM.SealedBox(combined:file.box),using:key,authenticating:file.header))
    }
    // Writes contents that only another version would write.
    func put(_ json: JSON) throws {
        var file = folder.has(folder.vault) ? try DeviceFile.read(Data(contentsOf:folder.vault)) : Self.blank
        file.box = try AES.GCM.seal(JSONEncoder().encode(json),using:key,authenticating:file.header).combined!
        try folder.prepare()
        try JSONEncoder().encode(file).write(to:folder.vault)
    }
    func photoFiles() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath:folder.photos.path).sorted() }
    func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath:folder.url.path).sorted() }
}

// Changes one place of a tree, such as at(["items",0,"text"]).
extension JSON {
    subscript(_ path: [Any]) -> JSON? {
        get {
            guard let first = path.first else { return self }
            let rest = Array(path.dropFirst())
            if let name = first as? String { return fields?[name]?[rest] }
            guard let i = first as? Int, let all = items, all.indices.contains(i) else { return nil }
            return all[i][rest]
        }
        set {
            guard let first = path.first else { self = newValue ?? .null; return }
            let rest = Array(path.dropFirst())
            if let name = first as? String, var all = fields {
                var part = all[name] ?? .null
                if rest.isEmpty { all[name] = newValue } else { part[rest] = newValue; all[name] = part }
                self = .object(all)
            } else if let i = first as? Int, var all = items, all.indices.contains(i) {
                all[i][rest] = newValue
                self = .list(all)
            }
        }
    }
}

// Invented data only.
func demoCard(_ title: String) -> Item {
    Item(kind:.card,title:title,fields:[.name:"Demo Person",.number:"4000 0000 0000 0002",.expires:"01/31",.code:"000",.notes:"\(title) notes"])
}
// Not a real picture: the vault does not look inside.
func demoPhoto(_ words: String,_ side: Side = .front,size: Int = 5000) -> NewPhoto {
    var bytes = Data("demo photo \(words) ".utf8)
    while bytes.count < size { bytes.append(contentsOf:words.utf8) }
    return NewPhoto(picture:CleanPicture(jpeg:bytes,width:300,height:200),side:side)
}

// This program once more, for work that must end in the middle or be measured alone.
struct ChildResult { let output: String, killed: Bool, status: Int32 }
func startChild(_ words: [String]) async throws -> ChildResult {
    try await Task.detached {
        let process = Process(), pipe = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--child"]+words
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        process.waitUntilExit()
        return ChildResult(output:output.trimmingCharacters(in:.whitespacesAndNewlines),killed:process.terminationReason == .uncaughtSignal,status:process.terminationStatus)
    }.value
}
