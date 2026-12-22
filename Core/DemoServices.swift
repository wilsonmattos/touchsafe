#if DEBUG
import CoreGraphics
import CoreText
import CryptoKit
import Foundation

// Made-up cards for the simulator and for tests. Never in a release build.
enum DemoScenario: String, CaseIterable, Sendable {
    case full, empty, first                                         // first: no vault yet
    case locked, canceled, failed, lockedOut, notEnrolled, turnedOff, noPasscode, unopenable, notNow
    case firstLockedOut, firstTurnedOff                             // no vault yet, and Face ID says no
    case mixed                                                      // open, with a thing of each kind
    case many                                                       // open, with 200 cards that have large pictures
    case device                                                     // nothing made up: the app as on a device, as far as a simulator can
    case files                                                      // the real vault files, with a key that asks nobody
    case refuses, lostPhoto                                       // open, but saving or a photo fails
    case trash                                                      // open, with some deleted things
    case apart                                                      // open, after changes made apart on three devices
    case newer                                                      // open, with one item of a kind that only a newer version knows
    case every                                                      // open, with a thing of every kind, cards with a PIN, an account abroad
}
enum DemoScreen: String, CaseIterable, Sendable {
    case list, item, amex, shown, passport, photo, add, filled, edit, cut, settings, share, word
    case shots, choices                                             // the form of a card at its pictures, and what one of them offers
    case scanned, check, cleaned, kinds, scan                       // reading, cleaning, the first question and the camera
    case bin, thrown, picture, delete, forGood, emptying, offer     // the Trash, see DemoTrash.swift
    case cloud, password, devices, copies, off, erase                // iCloud, see DemoCloud.swift
    case exporting, exported, stored, importing, sealed, brought    // in Settings, see BackupModel.swift
    case choose, texts, pictures, dropped, kept                     // the question, see DemoChoices.swift
    case pin, pinSetup, pinOn                                       // the Access PIN: on the door, offered, and in Settings. With -pin YES it is set
    case express, abroad                                            // with -demo every: the American Express with a PIN, the account abroad. Others by -kind
    case file, fileShare, fileChoices                               // a file in Apple's viewer, its share sheet, and its choices in the form (-demo mixed)
    case people, peopleAdd, myCode, sendCard, person                // Settings, People: the list, Add Person, the code, the card on its way, a person. -people NO: nobody
    case cardWords, replyWords, cardSent                            // a card that came: its 6 words, a card sent back, and after Send Your Card Back
    case shareItem, shareSent, received, stranger, expired          // Share on an item, the file on its way, and shares that came in, see DemoSharing.swift
    case openingFile                                                // the plain screen while a file that opened the app is read
}

// Set with launch arguments: -demo full -screen item
enum Demo {
    static var scenario: DemoScenario { UserDefaults.standard.string(forKey:"demo").flatMap(DemoScenario.init) ?? .full }
    static var screen: DemoScreen { UserDefaults.standard.string(forKey:"screen").flatMap(DemoScreen.init) ?? .list }
    // -touch YES: a device with Touch ID, as most iPads are. No simulator says so by itself.
    static var touch: Bool { UserDefaults.standard.bool(forKey:"touch") }

    // -plain YES: no picture opens, so only the app's own words are on the screen.
    static var plain: Bool { UserDefaults.standard.bool(forKey:"plain") }
    // -kind passport: the form or page of that kind.
    static var kind: Kind? { UserDefaults.standard.string(forKey:"kind").flatMap(Kind.init) }
    // -amex YES: the card that is scanned is an American Express, front and back.
    static var amex: Bool { UserDefaults.standard.bool(forKey:"amex") }
    // -camera YES: shows the button of the scanner, which no simulator has.
    static var camera: Bool { UserDefaults.standard.bool(forKey:"camera") }
    // -reveal 8: the PIN or the Social Security number of the page is shown, with 8 seconds left, and the clock stands still for the picture.
    static var reveal: Int? { (UserDefaults.standard.string(forKey:"reveal").flatMap { Int($0) }).flatMap { $0 > 0 ? min($0,10) : nil } }
    static let backupPassword = "demo-cloud-password-1"
    static var counts: Bool { UserDefaults.standard.bool(forKey:"count") }

    static func id(_ n: UInt8) -> UUID { UUID(uuid:(0xDE,0x30,0,0,0,0,0x40,0,0x80,0,0,0,0,0,n,n)) }
    static func photo(_ n: UInt8,_ side: Side,_ width: Int = 1586) -> PhotoInfo { PhotoInfo(id:id(n),side:side,width:width,height:1000) }
    static func file(_ n: UInt8) -> PhotoInfo { PhotoInfo(id:id(n),side:.other,width:0,height:0,file:DemoFiles.summary) }
    static let many: [Item] = (0..<200).map { i in
        func id(_ kind: UInt8) -> UUID { UUID(uuid:(0xDE,0x31,0,0,0,0,0x40,0,0x80,0,0,0,0,kind,UInt8(i/100),UInt8(i%100))) }
        return Item(id:id(0),kind:.card,title:String(format:"Demo Card %03d",i+1),fields:[.number:"45390000\(10_000_000+i)"],photos:[PhotoInfo(id:id(1),side:.front,width:3000,height:1892)])
    }
    // No number here is a real one: none of them has a valid check digit.
    static let full: [Item] = [
        Item(id:id(1),kind:.card,title:"Harbor Bank",fields:[
            .name:"Alex Morgan",.number:"4539000012344821",.expires:"09/28",.code:"407",.phone:"800 555 0142",
            .notes:"Joint account. The second card is in the blue folder."],photos:[photo(101,.front),photo(102,.back)]),
        Item(id:id(2),kind:.card,title:"Northwind Gold",fields:[
            .name:"Alex Morgan",.number:"371200345641007",.expires:"03/29",.code:"7315",.code2:"264",.phone:"800 555 0177"],photos:[photo(103,.front)]),
        Item(id:id(3),kind:.card,title:"Juniper Credit Union",fields:[.name:"Alex Morgan",.number:"5291000043217754",.expires:"12/27",.code:"118"]),
        Item(id:id(4),kind:.card,title:"Cedar Travel Rewards",fields:[.number:"4716000098763306",.expires:"06/30",.code:"552"],photos:[photo(104,.front),photo(105,.back)]),
        Item(id:id(5),kind:.card,title:"The Very Long Name of a Regional Community Credit Union",fields:[
            .name:"Alexandra Morgan-Whitfield",.number:"5412000087650093",.expires:"01/31",.code:"930",.phone:"800 555 0119"]),
        Item(id:id(6),kind:.card,title:"Maple Grocer",fields:[.number:"60113400",.notes:"Store card, no code."])
    ]
    // A thing of each kind, the way a drawer looks.
    static let mixed: [Item] = [
        full[0].with(id(15)),
        Item(id:id(16),kind:.card,title:"Juniper Credit Union",fields:full[2].fields,photos:[photo(106,.front),photo(107,.back)]),
        full[1].with(id(17)),
        Item(id:id(18),kind:.passport,title:"Alex\u{2019}s Passport",fields:[
            .name:"Alex Morgan",.number:"X04417290",.born:"05/21/1979",.country:"United States",.issued:"04/10/2021",.expires:"04/09/2031",.authority:"Department of State"],photos:[photo(108,.front,1420)]),
        Item(id:id(19),kind:.license,title:"Driver\u{2019}s License",fields:[
            .name:"Alex Morgan",.number:"M620-0144-7921",.state:"Florida",.licenseClass:"E",.born:"05/21/1979",.expires:"11/30/2026"],photos:[photo(109,.front),photo(110,.back)]),
        Item(id:id(20),kind:.insurance,title:"Blue Ridge Health",fields:[
            .name:"Alex Morgan",.number:"BRH 5520 118",.group:"70314",.plan:"Family PPO",.expires:"12/31/2027",.phone:"800 555 0163"],photos:[photo(111,.front),photo(112,.back),Demo.file(114)]),
        Item(id:id(22),kind:.membership,fields:[.organization:"Palm Yacht Club",.name:"Alex Morgan",.number:"PYC 2213-0099",.expires:"08/31/2028",.phone:"800 555 0155"],photos:[photo(113,.front)]),
        Item(id:id(21),kind:.note,title:"Boat Slip and Gate",fields:[.text:"Gate code 0000, then the second dock on the left."])
    ]
    // A thing of every kind. The PINs, the Social Security number and every other number are made up.
    static let harbor = Item(id:id(30),kind:.card,title:"Harbor Bank",fields:full[0].fields.merging([.pin:"4073",.billing:"12 Harbor Lane, Anytown, FL 32000"]) { $1 },photos:[photo(130,.front),photo(131,.back)])
    static let express = Item(id:id(31),kind:.card,title:"Coastal Express",fields:[
        .name:"Alex Morgan",.number:"378200345618824",.expires:"07/29",.code:"4417",.code2:"852",.pin:"6290",.phone:"800 555 0188"],photos:[photo(132,.front),photo(133,.back)])
    static let bank = Item(id:id(32),kind:.bank,title:"Lakeview Savings",fields:[
        .name:"Alex Morgan",.accountType:"Checking",.number:"004417820593",.routing:"063104517",.wireRouting:"063104520",.address:"200 Lakeview Drive, Anytown, FL 32000",.phone:"800 555 0131",
        .notes:"Direct deposit goes here. Checks are in the top desk drawer."],photos:[photo(134,.front,2300)])
    static let abroad = Item(id:id(33),kind:.bank,title:"Northsea Bank",fields:[
        .name:"Alex Morgan",.accountType:"Savings",.number:"004171643002",.swift:"NSBKNL2A",.iban:"NL47 NSBK 0417 1643 00",.address:"Harbor Square 1, Anytown",.phone:"800 555 0146"],photos:[photo(135,.front)])
    static let vehicle = Item(id:id(34),kind:.vehicle,title:"2019 Honda CR-V",fields:[
        .name:"Alex Morgan",.plate:"KTW 482",.state:"Florida",.vin:"5J6RW2H80KL004417",.expires:"03/31/2027",.year:"2019",
        .notes:"Renew online before the end of March. Spare key is in the kitchen drawer."],photos:[photo(136,.front),photo(137,.back)])
    static let ssn = Item(id:id(35),kind:.socialSecurity,title:"Social Security Card",fields:[
        .name:"Alex Morgan",.ssn:"912-34-5678",.notes:"The card itself stays in the safe at home."],photos:[photo(138,.front)])
    static let otherID = Item(id:id(36),kind:.otherID,title:"Florida ID Card",fields:[
        .name:"Alex Morgan",.number:"D415-702-88-391-0",.born:"05/21/1979",.address:"12 Harbor Lane, Anytown, FL 32000",
        .authority:"Florida Highway Safety and Motor Vehicles",.issued:"10/15/2022",.expires:"05/21/2030",.pin:"5168",
        .notes:"In the desk drawer. Renewal by mail is allowed once."],photos:[photo(139,.front),photo(140,.back)])
    static let every: [Item] = [harbor,mixed[1],express]+mixed[3...]+[bank,abroad,vehicle,ssn,otherID]
}

private extension Item { func with(_ id: UUID) -> Item { var copy = self; copy.id = id; return copy } }

// -faceSheet first|late|slow|after: Face ID's question as on a device. A simulator asks nothing, but a real iPhone or
// iPad sends the app to inactive while its sheet is up, so the cover comes and goes, and the system does not say in which
// order the answer and the app's return come. first: the app is in front again just before the answer. late: the answer
// comes while the app is still inactive, and the app a moment after. slow: the same, with the app back 2.5 seconds after
// the answer, as measured on iPhones with the Dynamic Island since iOS 18.4. after: the answer comes before the app hears
// that the sheet is up. Tests play their own steps the same way.
enum DemoFaceSheet {
    enum Step: Equatable, Sendable { case scene(AppScene), wait(Double), answer }
    @MainActor static var moved: ((AppScene) -> Void)?
    @MainActor static var steps: [Step]?            // a test's own; otherwise those of -faceSheet
    // How fast the waits pass: 1 as on a device. Tests that prove the order and not the time play them faster. The app
    // measures them only against sheetPatience and the second of grace after a yes, and faster they stay on the same side
    // of both, as long as the test does not shorten sheetPatience below them.
    nonisolated(unsafe) static var pace = 1.0
    static func steps(_ order: String) -> [Step]? {
        switch order {
        case "first": return [.scene(.inactive),.wait(0.6),.scene(.active),.answer]
        case "late": return [.scene(.inactive),.wait(0.6),.answer,.wait(0.3),.scene(.active)]
        case "slow": return [.scene(.inactive),.wait(0.6),.answer,.wait(2.5),.scene(.active)]
        case "after": return [.answer,.wait(0.05),.scene(.inactive),.wait(0.6),.scene(.active)]
        default: return nil
        }
    }
    static func ask() async {
        let steps = await MainActor.run { Self.steps } ?? UserDefaults.standard.string(forKey:"faceSheet").flatMap(steps)
        guard let steps else { try? await Task.sleep(for:.seconds(0.2)); return }          // as if the face was seen
        await play(steps) { scene in moved?(scene) }
    }
    // Plays the steps up to the answer and returns then; the rest goes on while the answer reaches the app.
    static func play(_ steps: [Step],_ moved: @escaping @MainActor (AppScene) -> Void) async {
        let answer = steps.firstIndex(of:.answer) ?? steps.endIndex
        func run(_ part: ArraySlice<Step>) async {
            for step in part {
                switch step {
                case .scene(let scene): await MainActor.run { moved(scene) }
                case .wait(let seconds): try? await Task.sleep(for:.seconds(seconds*pace))
                case .answer: break
                }
            }
        }
        await run(steps[..<answer])
        let rest = steps[min(answer+1,steps.endIndex)...]
        if !rest.isEmpty { Task { await run(rest) } }
    }
}

extension DemoScenario {
    var hasVault: Bool { ![.first,.firstLockedOut,.firstTurnedOff].contains(self) }
    var items: [Item] { self == .empty || !hasVault ? [] : self == .mixed ? Demo.mixed : self == .every ? Demo.every : self == .many ? Demo.many : Demo.full }
    var problem: LockProblem? {
        switch self {
        case .canceled: return .canceled
        case .failed: return .failed
        case .lockedOut, .firstLockedOut: return .lockedOut
        case .notEnrolled: return .notEnrolled
        case .turnedOff, .firstTurnedOff: return .turnedOff
        case .noPasscode: return .noPasscode
        case .unopenable: return .unopenable
        case .notNow: return .notNow
        default: return nil
        }
    }
}

extension Services {
    static func demo(_ scenario: DemoScenario = .full) -> Services {
        switch scenario {
        // -fresh YES: without what an earlier run left in the folder.
        case .device, .files:
            if UserDefaults.standard.bool(forKey:"fresh") { try? FileManager.default.removeItem(at:DeviceVaultService.usualFolder) }
            return Services(vault:scenario == .device ? DeviceVaultService() : DeviceVaultService(check:.demoKey,note:.none,pins:PinGuard(chip:DemoChip().chip,store:DemoPinStore().store)),pictures:ImagePictureCleaner(),share:DemoSharing.this)
        default: return Services(vault:DemoVault(scenario),pictures:ImagePictureCleaner(),cloud:DemoCloud(sky:Demo.sky),share:DemoSharing.this)
        }
    }
}

extension DeviceCheck {
    // Takes the place of the Secure Enclave and of the question. The files and all that is done with them are the real ones.
    static let demoKey = DeviceCheck(name:{ "Face ID" },person:{ _ in { file in
        let key = SymmetricKey(data:Data(repeating:0x5A,count:32))
        guard FileManager.default.fileExists(atPath:file.path) else {
            return (nil,DeviceFile(version:1,wrapped:Data("a demo key".utf8),peer:Data(repeating:4,count:65),box:Data()),key)
        }
        let raw = try readLimited(file)
        return (raw,try DeviceFile.read(raw),key)
    } },passcode:{ _ in })
}

// The "file": it outlives a visit, as the real one does, but only in memory.
final class DemoVault: VaultService, @unchecked Sendable {
    private let lock = NSLock(), scenario: DemoScenario
    private var saved: VaultBody?
    private var book = DemoSharing.book          // People, in memory
    private var pictures: [UUID:Data] = [:]
    private var problem: LockProblem?
    private var waits: Bool
    private var proved = false
    let chip = DemoChip(), pinStore = DemoPinStore()
    private let pins: PinGuard
    private static let header = Data("a demo vault".utf8)
    init(_ scenario: DemoScenario = .full) {
        self.scenario = scenario
        saved = scenario == .trash ? .demoTrash() : scenario == .apart ? .demoApart() : scenario == .newer ? .demoNewer() : scenario.hasVault ? .demo(scenario.items) : nil
        problem = scenario.problem
        waits = scenario == .locked
        pins = PinGuard(chip:chip.chip,store:pinStore.store)
        if Demo.pin, scenario.hasVault { try? pins.set(Demo.accessPin,key:SymmetricKey(size:.bits256),header:Self.header) }
    }
    var exists: Bool { lock.withLock { saved != nil } }
    var items: [Item] { lock.withLock { saved?.list ?? [] } }
    var trash: Trash { lock.withLock { saved?.thrown(now:VaultBody.demoNow) ?? Trash() } }
    var unlockName: String { Demo.touch ? "Touch ID" : "Face ID" }
    func open(_ reason: String) async throws -> any VaultSession {
        // "locked" stays at the question, as if nobody looked at the phone.
        if lock.withLock({ let first = waits; waits = false; return first }) {
            try? await Task.sleep(for:.seconds(3600))
            throw LockProblem.canceled
        }
        try lock.withLock {
            let now = problem
            if now == .canceled || now == .failed || now == .notNow { problem = nil }       // the next try works
            if let now = now { throw now }
            if saved == nil { saved = VaultBody() }
        }
        return try handOut()
    }
    private func handOut() throws -> any VaultSession {
        let session = DemoSession(self), sky = Demo.sky
        if sky == .none { pins.opened(); return session }
        let cloudy = DemoCloudSession(session,sky)
        if sky == .newFace, !lock.withLock({ proved }) { throw FaceChanged(gate:DemoGate(session:cloudy) { self.lock.withLock { self.proved = true }; self.pins.opened() }) }
        pins.opened()
        return cloudy
    }
    func clearLockout() async throws { lock.withLock { if problem == .lockedOut { problem = nil } } }
    func setAside() async throws { lock.withLock { problem = nil; saved = nil }; try? pins.turnOff() }
    func eraseHere() async throws { lock.withLock { problem = nil; saved = nil; pictures = [:] }; try pins.turnOff() }
    func pinState() async -> PinState { pins.state(exists ? Self.header : nil) }
    func open(pin: String) async throws -> any VaultSession {
        guard exists else { throw PinProblem.off }
        _ = try pins.open(pin,header:Self.header)
        lock.withLock { proved = true }             // a right PIN trusts the new face, as the Recovery Key does
        return try handOut()
    }
    func setPin(_ pin: String,for session: any VaultSession,asking reason: Ask,while pass: StepPass) async throws {
        try? await Task.sleep(for:.seconds(0.3))
        try pass.run { try pins.set(pin,key:SymmetricKey(size:.bits256),header:Self.header) }
    }
    func turnOffPin(while pass: StepPass) async throws { try pass.run { try pins.turnOff() } }
    func confirm(_ reason: String) async throws { await DemoFaceSheet.ask() }
    func stillKnown() async throws {}                       // the faces of the simulator never change while it is open

    fileprivate func save(_ item: Item,adding new: [NewPhoto]) throws -> [Item] {
        let (sealed,holding) = try new.sealed()
        return try write({ try $0.saving(item,adding:sealed,holding:holding,now:VaultBody.demoNow) }) { for (photo,picture,_) in sealed { self.pictures[photo.id] = picture.jpeg } }
    }
    fileprivate func change(_ change: TrashChange) throws -> [Item] { try write({ try $0.changed(change,now:VaultBody.demoNow) }) {} }
    fileprivate func choose(_ question: Question,_ answer: Answer) throws -> [Item] { try write({ try $0.answering(question,answer,now:VaultBody.demoNow) }) {} }
    private func write(_ change: (VaultBody) throws -> VaultBody,_ done: () -> Void) throws -> [Item] {
        if scenario == .refuses { throw CocoaError(.fileWriteOutOfSpace) }
        return try lock.withLock {
            let next = try change(saved ?? VaultBody())
            done(); saved = next
            return next.list
        }
    }
    // One step on People, as the real vault takes it. The clock is the real one, so a made-up share opens.
    fileprivate var people: SharingBook { lock.withLock { book } }
    fileprivate func sharing<T: Sendable>(_ work: (SharingBook,UUID,Int) throws -> (T,SharingBook)) throws -> T {
        try lock.withLock { let (answer,next) = try work(book,DemoSharing.device,Int(Date().timeIntervalSince1970)); book = next; return answer }
    }
    fileprivate func photo(_ id: UUID) throws -> Data {
        if scenario == .lostPhoto || Demo.plain { throw PictureEdit.Unreadable() }
        if let data = lock.withLock({ pictures[id] }) { return data }
        if scenario == .many { return DemoPictures.large[Int(id.uuid.15)%DemoPictures.large.count] }
        guard let item = (items+trash.things.map(\.item)+Demo.full).first(where:{ $0.photos.contains { $0.id == id } }),
              let info = item.photos.first(where:{ $0.id == id }) else { throw PictureEdit.Unreadable() }
        return info.file != nil ? DemoFiles.pdf : try DemoPictures.card(item,info.side)
    }
}

private actor DemoSession: VaultSession {
    private let vault: DemoVault
    init(_ vault: DemoVault) { self.vault = vault }
    func items() -> [Item] { vault.items }
    func save(_ item: Item,adding: [NewPhoto]) throws -> [Item] { try vault.save(item,adding:adding) }
    func photo(_ id: UUID) throws -> Data { try vault.photo(id) }
    func trash() -> Trash { vault.trash }
    func change(_ change: TrashChange) throws -> [Item] { try vault.change(change) }
    func choose(_ question: Question,_ answer: Answer) throws -> [Item] { try vault.choose(question,answer) }
    func isBackupPassword(_ password: String) -> Bool { Export.tidy(password) == Demo.backupPassword }
    // No real file: the pictures here are drawings. The scenario files makes real ones.
    func export(to file: URL,password: String,_ progress: Export.Progress) throws -> ExportReport {
        if isBackupPassword(password) { throw Export.isBackupPassword }
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("demo".utf8).write(to:file)
        return .demo
    }
    func importing(_ file: ExportContents,_ progress: Export.Progress) throws -> Imported { throw LockProblem.notNow }
    func people() -> SharingBook { vault.people }
    func sharing<T: Sendable>(_ work: @escaping @Sendable (SharingBook,UUID,Int) throws -> (T,SharingBook)) throws -> T { try vault.sharing(work) }
}

enum DemoPictures {
    // A drawing of the made-up card, or of that card on a table.
    static func card(_ item: Item,_ side: Side,onTable: Bool = false) throws -> Data {
        let size = onTable ? CGSize(width:1800,height:2400) : CGSize(width:1586,height:1000)
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:Int(size.width),height:Int(size.height),bitsPerComponent:8,bytesPerRow:0,space:space,
                                  bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PictureEdit.Unreadable() }
        func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) { ctx.setFillColor(CGColor(red:r,green:g,blue:b,alpha:1)) }
        func write(_ text: String,_ x: CGFloat,_ y: CGFloat,_ height: CGFloat,_ font: String = "Menlo-Bold") {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[
                .init(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,height,nil),
                .init(kCTForegroundColorFromContextAttributeName as String):true]))
            ctx.textPosition = CGPoint(x:x,y:y)
            CTLineDraw(line,ctx)
        }
        if onTable {
            color(0.78,0.72,0.62); ctx.fill(CGRect(origin:.zero,size:size))
            color(0.72,0.66,0.56); for y in stride(from:0.0,to:size.height,by:300) { ctx.fill(CGRect(x:0,y:y,width:size.width,height:8)) }
            ctx.translateBy(x:220,y:820); ctx.scaleBy(x:0.86,y:0.86)
        }
        // Cards differ in color: a red one, a gold one, a violet one. On a table it is always the same.
        let colors: [String:(CGFloat,CGFloat,CGFloat)] = ["Coastal Express":(0.10,0.33,0.58),"Harbor Bank":(0.74,0.07,0.12),"Northwind Gold":(0.55,0.42,0.17),"Juniper Credit Union":(0.30,0.20,0.52)]
        let body = onTable ? (0.16,0.31,0.36) : colors[item.shownTitle] ?? (0.16,0.31,0.36)
        if !onTable, let paper = try paper(item,side) { return paper }
        if item.kind != .card { return try document(item,side) }
        color(body.0,body.1,body.2)
        ctx.addPath(CGPath(roundedRect:CGRect(x:0,y:0,width:1586,height:1000),cornerWidth:onTable ? 60 : 1,cornerHeight:onTable ? 60 : 1,transform:nil))
        ctx.fillPath()
        color(body.0*0.85+0.10,body.1*0.85+0.10,body.2*0.85+0.10); ctx.fillEllipse(in:CGRect(x:900,y:250,width:620,height:620))
        color(1,1,1)
        if side == .front {
            write(String(item.shownTitle.prefix(24)),90,830,84,"Georgia-Bold")
            color(0.85,0.74,0.45); ctx.addPath(CGPath(roundedRect:CGRect(x:90,y:560,width:190,height:140),cornerWidth:24,cornerHeight:24,transform:nil)); ctx.fillPath()
            color(1,1,1)
            write(CardWords.grouped(item[.number]),90,360,112)
            if item.id == Demo.express.id { write(item[.code],1330,500,52) }      // its 4 digits on the front
            write("VALID THRU  "+item[.expires],90,230,52)
            write(item[.name].uppercased(),90,100,64)
        } else {
            color(0.07,0.10,0.12); ctx.fill(CGRect(x:0,y:700,width:1586,height:190))
            color(1,1,1); ctx.fill(CGRect(x:90,y:430,width:1000,height:150))
            color(0.1,0.1,0.1); write(item.id == Demo.express.id ? item[.code2] : item[.code],920,475,72)        // an American Express has 3 digits on the back
            color(1,1,1); write("Questions? "+item[.phone],90,280,52)
        }
        write("DEMO, NOT A REAL CARD",90,40,30)
        guard let image = ctx.makeImage() else { throw PictureEdit.Unreadable() }
        return try PictureEdit.jpeg(image,quality:0.9)
    }

    // The barcode of a made-up Florida license, one bit for each point.
    static let barcode = (width:209,height:67,bits:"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")
    // The sample passport that ICAO prints in its document 9303: Anna Maria Eriksson from Utopia.
    static let sampleLines = ["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<","L898902C36UTO7408122F1204159ZE184226B<<<<<10"]
    static func passportPage(_ lines: [String] = sampleLines,issued: String = "16 APR 2007") throws -> Data {
        try page(1420,1000,[Print(text:"PASSPORT",x:90,y:90,size:54,font:"Helvetica-Bold"),Print(text:"Surname",x:560,y:170,size:26),Print(text:"ERIKSSON",x:560,y:215,size:44),Print(text:"Given names",x:560,y:270,size:26),Print(text:"ANNA MARIA",x:560,y:315,size:44),
                             Print(text:"Passport No.",x:1060,y:170,size:26),Print(text:"L898902C3",x:1060,y:215,size:44),Print(text:"Date of birth",x:560,y:380,size:26),Print(text:"12 AUG 1974",x:560,y:425,size:44),
                             Print(text:"Date of issue",x:560,y:490,size:26),Print(text:issued,x:560,y:535,size:44),Print(text:"Date of expiration",x:560,y:600,size:26),Print(text:"15 APR 2012",x:560,y:645,size:44),
                             Print(text:"Authority",x:1060,y:490,size:26),Print(text:"UTOPIA PASSPORT OFFICE",x:1000,y:535,size:30),Print(text:lines[0],x:70,y:850,size:48,font:"Menlo"),Print(text:lines[1],x:70,y:930,size:48,font:"Menlo")],person:CGRect(x:90,y:170,width:380,height:480))
    }
    static let licenseFront = [Print(text:"FLORIDA",x:80,y:120,size:84,font:"Helvetica-Bold"),Print(text:"DRIVER LICENSE",x:560,y:120,size:50),Print(text:"M620-014-47-921-0",x:560,y:230,size:50),Print(text:"CLASS E",x:1240,y:230,size:44),
                               Print(text:"MORGAN",x:560,y:320,size:44),Print(text:"ALEX JAMIE",x:560,y:380,size:44),Print(text:"12 HARBOR LANE",x:560,y:450,size:38),Print(text:"ANYTOWN, FL 32000",x:560,y:505,size:38),Print(text:"DOB 05/21/1979",x:560,y:600,size:44),Print(text:"EXP 05/21/2030",x:560,y:690,size:44),Print(text:"ISS 10/15/2022",x:1040,y:690,size:44)]
    static func licensePage(_ side: Side) throws -> Data {
        side == .front ? try page(1586,1000,licenseFront,person:CGRect(x:80,y:200,width:400,height:520)) : try page(1586,1000,[Print(text:"DEMO, NOT A REAL LICENSE",x:80,y:930,size:34)],bars:CGRect(x:120,y:120,width:1254,height:420))
    }
    static let insuranceFront = [Print(text:"Blue Ridge Health",x:80,y:130,size:72,font:"Helvetica-Bold"),Print(text:"Member Name: ALEX MORGAN",x:80,y:300,size:44),Print(text:"Member ID: BRH 5520 118",x:80,y:380,size:44),Print(text:"Group No. 70314",x:80,y:460,size:44),
                                 Print(text:"Plan: Family PPO",x:80,y:540,size:44),Print(text:"RxBIN 610014",x:80,y:660,size:40),Print(text:"RxPCN DEMOPCN",x:560,y:660,size:40),Print(text:"RxGRP 7788",x:1040,y:660,size:40),Print(text:"Copay: Office $25  ER $150",x:80,y:800,size:34),Print(text:"Customer service 1-800-555-0163",x:80,y:900,size:34)]
    static let membershipFront = [Print(text:"Seaside Library",x:80,y:130,size:80,font:"Helvetica-Bold"),Print(text:"Member Name: ALEX MORGAN",x:80,y:420,size:44),Print(text:"Member No. 2213 0099 4417",x:80,y:520,size:48),Print(text:"Member since 2014",x:80,y:610,size:34),Print(text:"Expires 08/31/2028",x:80,y:690,size:44),Print(text:"Questions? 800-555-0155",x:80,y:900,size:34),Print(text:"www.seasidelibrary.org",x:900,y:900,size:34)]
    static func pages(_ kind: Kind) throws -> [Data] {
        switch kind {
        case .card: return Demo.amex ? [try printed(amexFront),try printed(amexBack)] : [try printed(modernFront),try printed(modernBack)]
        case .passport: return [try passportPage()]
        case .license: return [try licensePage(.front),try licensePage(.back)]
        case .insurance: return [try page(1586,1000,insuranceFront)]
        case .membership: return [try page(1586,1000,membershipFront)]
        case .note, .socialSecurity: return []
        case .otherID: return [try card(Demo.otherID,.front),try card(Demo.otherID,.back)]
        case .bank: return [try card(Demo.bank,.front)]
        case .vehicle: return [try card(Demo.vehicle,.front),try card(Demo.vehicle,.back)]
        }
    }
    static func page(_ width: Int,_ height: Int,_ all: [Print],person: CGRect? = nil,bars: CGRect? = nil,code: CGImage? = nil) throws -> Data {
        guard let space = CGColorSpace(name:CGColorSpace.sRGB), let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PictureEdit.Unreadable() }
        func fill(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,_ box: CGRect) { ctx.setFillColor(CGColor(red:r,green:g,blue:b,alpha:1)); ctx.fill(CGRect(x:box.minX,y:CGFloat(height)-box.maxY,width:box.width,height:box.height)) }
        fill(0.91,0.95,0.97,CGRect(x:0,y:0,width:width,height:height))
        if let p = person { fill(0.76,0.84,0.90,p); ctx.setFillColor(CGColor(red:0.40,green:0.48,blue:0.62,alpha:1)); ctx.fillEllipse(in:CGRect(x:p.midX-p.width*0.22,y:CGFloat(height)-p.minY-p.height*0.58,width:p.width*0.44,height:p.height*0.42)); fill(0.40,0.48,0.62,CGRect(x:p.minX+p.width*0.16,y:p.minY+p.height*0.68,width:p.width*0.68,height:p.height*0.32)) }
        if let place = bars {
            fill(1,1,1,place.insetBy(dx:-30,dy:-30)); ctx.interpolationQuality = .none
            let box = CGRect(x:place.minX,y:CGFloat(height)-place.maxY,width:place.width,height:place.height)
            if let code = code { ctx.draw(code,in:box) } else if let packed = Data(base64Encoded:barcode.bits), let bits = try? (packed as NSData).decompressed(using:.zlib) as Data {
                ctx.setFillColor(CGColor(red:0,green:0,blue:0,alpha:1)); let w = box.width/CGFloat(barcode.width), h = box.height/CGFloat(barcode.height)
                for i in 0..<barcode.width*barcode.height where bits[i/8] >> (7-i%8) & 1 == 1 { ctx.fill(CGRect(x:box.minX+CGFloat(i%barcode.width)*w,y:box.maxY-CGFloat(i/barcode.width+1)*h,width:w+0.3,height:h+0.3)) }
            }
        }
        ctx.setFillColor(CGColor(red:0.10,green:0.13,blue:0.18,alpha:1))
        for each in all {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:each.text,attributes:[.init(kCTFontAttributeName as String):CTFontCreateWithName(each.font as CFString,each.size,nil),.init(kCTForegroundColorFromContextAttributeName as String):true]))
            ctx.textPosition = CGPoint(x:each.x,y:CGFloat(height)-each.y); CTLineDraw(line,ctx)
        }
        guard let image = ctx.makeImage() else { throw PictureEdit.Unreadable() }
        return try PictureEdit.jpeg(image,quality:0.9)
    }
    // A made-up license, insurance card or passport page: light paper, a head line and a drawn person.
    // The pictures of things that are paper, or not a bank card: a check, a bank letter, a registration, a Social Security card.
    private static func paper(_ item: Item,_ side: Side) throws -> Data? {
        switch (item.kind,side) {
        case (.bank,_) where !item[.routing].isEmpty:
            return try page(2300,1000,[Print(text:item.shownTitle,x:100,y:140,size:72,font:"Helvetica-Bold"),Print(text:item[.name].uppercased(),x:100,y:230,size:40),Print(text:"12 HARBOR LANE",x:100,y:280,size:34),
                                       Print(text:"ANYTOWN, FL 32000",x:100,y:325,size:34),Print(text:"1024",x:2050,y:140,size:48,font:"Menlo"),Print(text:"DATE ______________",x:1560,y:280,size:38),
                                       Print(text:"PAY TO THE ORDER OF ________________________________________",x:100,y:470,size:40),Print(text:"$ ___________",x:1820,y:470,size:44),
                                       Print(text:"__________________________________________________________ DOLLARS",x:100,y:590,size:40),Print(text:"MEMO ____________________",x:100,y:770,size:38),
                                       Print(text:"________________________________",x:1300,y:770,size:40),Print(text:":\(item[.routing]):  \(item[.number])\"  1024",x:100,y:920,size:60,font:"Menlo"),
                                       Print(text:"DEMO, NOT A REAL CHECK",x:1780,y:960,size:26)])
        case (.bank,_):
            return try page(1586,1000,[Print(text:item.shownTitle,x:80,y:140,size:76,font:"Helvetica-Bold"),Print(text:"Account confirmation",x:80,y:225,size:44),
                                       Print(text:"Account holder   \(item[.name].uppercased())",x:80,y:380,size:40),Print(text:"Account   \(item[.number])",x:80,y:450,size:40),Print(text:"Type   \(item[.accountType])",x:80,y:520,size:40),
                                       Print(text:"IBAN   \(item[.iban])",x:80,y:620,size:40,font:"Menlo"),Print(text:"SWIFT / BIC   \(item[.swift])",x:80,y:690,size:40,font:"Menlo"),
                                       Print(text:"DEMO, NOT A REAL LETTER",x:80,y:930,size:30)])
        case (.vehicle,.front):
            return try page(1586,1000,[Print(text:"FLORIDA VEHICLE REGISTRATION",x:80,y:130,size:62,font:"Helvetica-Bold"),Print(text:"PLATE   \(item[.plate])",x:80,y:260,size:52),
                                       Print(text:"VIN   \(item[.vin])",x:80,y:350,size:46,font:"Menlo"),Print(text:"2019   HONDA   CR-V",x:80,y:440,size:48),Print(text:"OWNER   \(item[.name].uppercased())",x:80,y:530,size:42),
                                       Print(text:"12 HARBOR LANE, ANYTOWN, FL 32000",x:80,y:590,size:36),Print(text:"EXPIRES   \(item[.expires])",x:80,y:690,size:46),Print(text:"DEMO, NOT A REAL REGISTRATION",x:80,y:930,size:30)])
        case (.vehicle,_):
            return try page(1586,1000,[Print(text:"Keep this registration in the vehicle.",x:80,y:180,size:44),Print(text:"Report a new address within 30 days.",x:80,y:250,size:36),
                                       Print(text:"DEMO, NOT A REAL REGISTRATION",x:80,y:930,size:30)],bars:CGRect(x:120,y:400,width:1254,height:340))
        case (.socialSecurity,_):
            return try page(1586,1000,[Print(text:"SOCIAL SECURITY",x:420,y:160,size:84,font:"Helvetica-Bold"),Print(text:"THIS NUMBER HAS BEEN ESTABLISHED FOR",x:400,y:330,size:36),
                                       Print(text:item[.ssn],x:520,y:470,size:92,font:"Menlo"),Print(text:item[.name].uppercased(),x:580,y:600,size:62),Print(text:"SIGNATURE ________________________",x:300,y:800,size:40),
                                       Print(text:"DEMO, NOT A REAL CARD",x:80,y:940,size:30)])
        default: return nil
        }
    }
    private static func document(_ item: Item,_ side: Side) throws -> Data {
        let width = item.kind == .passport ? 1420 : 1586, height = 1000
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PictureEdit.Unreadable() }
        func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) { ctx.setFillColor(CGColor(red:r,green:g,blue:b,alpha:1)) }
        func write(_ text: String,_ x: CGFloat,_ y: CGFloat,_ size: CGFloat,_ font: String = "Helvetica") {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.init(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,size,nil),.init(kCTForegroundColorFromContextAttributeName as String):true]))
            ctx.textPosition = CGPoint(x:x,y:CGFloat(height)-y); CTLineDraw(line,ctx)
        }
        let deep: (CGFloat,CGFloat,CGFloat) = item.kind == .passport ? (0.13,0.20,0.42) : item.kind == .license ? (0.10,0.38,0.52) : (0.16,0.44,0.28)
        color(0.90,0.94,0.96); ctx.fill(CGRect(x:0,y:0,width:width,height:height))
        color(0.82,0.88,0.92); ctx.fillEllipse(in:CGRect(x:CGFloat(width)*0.5,y:160,width:640,height:640))
        color(deep.0,deep.1,deep.2); ctx.fill(CGRect(x:0,y:height-150,width:width,height:150))
        color(1,1,1); write(item.kind == .passport ? "PASSPORT" : item.kind == .license ? "FLORIDA  DRIVER LICENSE" : item.kind == .otherID ? "FLORIDA  IDENTIFICATION CARD" : item.shownTitle.uppercased(),70,105,70,"Helvetica-Bold")
        if side == .back { color(0.2,0.2,0.2); for i in 0..<60 { ctx.fill(CGRect(x:120+i*22,y:480,width:(i*7)%3*5+4,height:220)) }; write("DEMO, NOT A REAL DOCUMENT",70,900,40) } else {
            let person = item.kind != .insurance, left: CGFloat = person ? 560 : 90
            if person {
                color(0.74,0.82,0.88); ctx.fill(CGRect(x:80,y:300,width:400,height:500))
                color(deep.0*0.6+0.3,deep.1*0.6+0.3,deep.2*0.6+0.3); ctx.fillEllipse(in:CGRect(x:190,y:530,width:180,height:210)); ctx.fillEllipse(in:CGRect(x:110,y:140,width:340,height:380)); color(0.90,0.94,0.96); ctx.fill(CGRect(x:80,y:120,width:400,height:180))
            }
            color(0.1,0.12,0.15)
            let lines = ["NAME  \(item[.name].uppercased())","NO  \(item[.number])"]+[(Field.born,"BORN"),(.issued,"ISSUED"),(.expires,"EXPIRES"),(.group,"GROUP"),(.plan,"PLAN")].compactMap { item[$0.0].isEmpty ? nil : "\($0.1)  \(item[$0.0])" }
            for (i,line) in lines.enumerated() { write(line,left,280+CGFloat(i)*92,52) }
            if item.kind == .passport { write("P<USAMORGAN<<ALEX<<<<<<<<<<<<<<<<<<<<<<<<<<<<",60,890,50,"Menlo"); write("DEMO<NOT<A<REAL<PASSPORT<<<<<<<<<<<<<<<<<<<<",60,960,50,"Menlo") }
        }
        guard let image = ctx.makeImage() else { throw PictureEdit.Unreadable() }
        return try PictureEdit.jpeg(image,quality:0.9)
    }
    // Six pictures of 3000 pixels with a lot of fine detail, about as heavy as real scans.
    static let large: [Data] = (0..<6).compactMap { n in
        guard let space = CGColorSpace(name:CGColorSpace.sRGB), let ctx = CGContext(data:nil,width:3000,height:1892,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let tone = CGFloat(n)/6
        ctx.setFillColor(CGColor(red:0.2+0.5*tone,green:0.3,blue:0.6-0.4*tone,alpha:1)); ctx.fill(CGRect(x:0,y:0,width:3000,height:1892))
        var seed = UInt64(n+1)
        for _ in 0..<40_000 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; let x = CGFloat(seed >> 40 & 4095)*0.75, y = CGFloat(seed >> 20 & 2047)
            ctx.setFillColor(CGColor(red:CGFloat(seed >> 52 & 255)/255,green:0.5,blue:0.5,alpha:0.25)); ctx.fill(CGRect(x:x,y:y,width:14,height:9)) }
        return ctx.makeImage().flatMap { try? PictureEdit.jpeg($0,quality:0.85) }
    }

    // Cards to read. Their numbers are the ones that payment companies publish for trying things out.
    struct Print { let text: String, x: CGFloat, y: CGFloat, size: CGFloat; var font = "Helvetica" }     // y from the top
    struct Looks { var tilt = 0.0, glare = false, faint = false, onLight = false, turns = 0 }
    static let modernFront = [Print(text:"Harbor Bank",x:100,y:150,size:92,font:"Helvetica-Bold"),Print(text:"Platinum Rewards",x:100,y:235,size:48),
                              Print(text:"ALEX MORGAN",x:100,y:900,size:56),Print(text:"debit",x:1330,y:800,size:44),Print(text:"VISA",x:1290,y:910,size:110,font:"Helvetica-BoldOblique")]
    // Its number is small, as on a real card, and in a plain bold face: in Menlo the 6 reads as a b, and an older recognizer found no number.
    static let modernBack = [Print(text:"4000 0566 5566 5556",x:100,y:400,size:64,font:"Helvetica-Bold"),Print(text:"VALID THRU 09/29",x:100,y:490,size:36),Print(text:"SECURITY CODE 407",x:560,y:490,size:36),
                             Print(text:"ALEX MORGAN",x:100,y:560,size:40),Print(text:"Customer service 1-800-555-0142",x:100,y:690,size:30),Print(text:"Outside the U.S. call collect 1-302-555-0199",x:100,y:735,size:30),
                             Print(text:"This card is issued by Harbor Bank, N.A., pursuant to a license from Visa U.S.A. Inc.",x:100,y:810,size:24),
                             Print(text:"Use of this card is subject to the agreement. harborbank.com",x:100,y:845,size:24),Print(text:"0093817  5520118  REV 03/24",x:100,y:940,size:20)]
    static let olderFront = [Print(text:"CEDAR CREDIT UNION",x:100,y:140,size:76,font:"Helvetica-Bold"),Print(text:"5555 5555 5555 4444",x:100,y:600,size:106,font:"Menlo-Bold"),Print(text:"5555",x:104,y:660,size:30),
                             Print(text:"MEMBER",x:100,y:720,size:22),Print(text:"SINCE 98",x:100,y:748,size:22),Print(text:"VALID",x:440,y:720,size:22),Print(text:"FROM",x:440,y:748,size:22),Print(text:"01/24",x:530,y:750,size:56,font:"Menlo-Bold"),
                             Print(text:"VALID",x:840,y:720,size:22),Print(text:"THRU",x:840,y:748,size:22),Print(text:"01/29",x:930,y:750,size:56,font:"Menlo-Bold"),Print(text:"ALEXANDRA M WHITFIELD",x:100,y:890,size:60,font:"Menlo-Bold"),Print(text:"MasterCard",x:1200,y:900,size:52)]
    static let olderBack = [Print(text:"AUTHORIZED SIGNATURE",x:100,y:330,size:22),Print(text:"4444 118",x:1080,y:420,size:48,font:"Menlo"),Print(text:"Customer Service 1-800-555-0177",x:100,y:640,size:32),Print(text:"Outside the U.S. call collect 1-302-555-0188",x:100,y:690,size:32),
                            Print(text:"This card is the property of Cedar Credit Union and must be returned upon request.",x:100,y:780,size:26)]
    static let amexFront = [Print(text:"AMERICAN EXPRESS",x:420,y:160,size:78,font:"Helvetica-Bold"),Print(text:"7315",x:1330,y:430,size:52),Print(text:"3782 822463 10005",x:100,y:600,size:106,font:"Menlo-Bold"),
                            Print(text:"MEMBER SINCE",x:100,y:730,size:24),Print(text:"98",x:100,y:780,size:50),Print(text:"VALID THRU",x:760,y:730,size:24),Print(text:"03/29",x:760,y:780,size:50),Print(text:"ALEX MORGAN",x:100,y:900,size:60)]
    static let amexBack = [Print(text:"AUTHORIZED SIGNATURE",x:100,y:330,size:22),Print(text:"264",x:1130,y:420,size:48,font:"Menlo"),Print(text:"Customer Service 1-800-555-0177",x:100,y:640,size:32),Print(text:"This card is the property of American Express and must be returned upon request.",x:100,y:780,size:26)]
    static let stackedFront = [Print(text:"Juniper Bank",x:100,y:150,size:84,font:"Helvetica-Bold"),Print(text:"4000",x:100,y:420,size:80,font:"Menlo"),Print(text:"0566",x:100,y:520,size:80,font:"Menlo"),Print(text:"5566",x:100,y:620,size:80,font:"Menlo"),Print(text:"5556",x:100,y:720,size:80,font:"Menlo"),
                               Print(text:"EXP 12/30",x:560,y:620,size:44),Print(text:"CVV 118",x:560,y:720,size:44),Print(text:"ALEX MORGAN",x:100,y:900,size:52)]
    static func printed(_ all: [Print],_ looks: Looks = Looks()) throws -> Data {
        let width = 1586, height = 1000, edge = looks.tilt != 0 || looks.onLight ? 160 : 0
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:width+2*edge,height:height+2*edge,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PictureEdit.Unreadable() }
        func gray(_ level: CGFloat,_ alpha: CGFloat = 1) -> CGColor { CGColor(red:level,green:level,blue:level,alpha:alpha) }
        ctx.setFillColor(gray(looks.onLight ? 0.93 : 0.55)); ctx.fill(CGRect(x:0,y:0,width:width+2*edge,height:height+2*edge))
        ctx.translateBy(x:CGFloat(width)/2+CGFloat(edge),y:CGFloat(height)/2+CGFloat(edge)); ctx.rotate(by:looks.tilt * .pi/180); ctx.translateBy(x:-CGFloat(width)/2,y:-CGFloat(height)/2)
        ctx.setFillColor(looks.onLight ? gray(0.97) : CGColor(red:0.13,green:0.24,blue:0.36,alpha:1))
        ctx.addPath(CGPath(roundedRect:CGRect(x:0,y:0,width:width,height:height),cornerWidth:60,cornerHeight:60,transform:nil)); ctx.fillPath()
        ctx.setFillColor(looks.onLight ? gray(looks.faint ? 0.72 : 0.35) : looks.faint ? CGColor(red:0.34,green:0.44,blue:0.55,alpha:1) : gray(1))
        for each in all {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:each.text,attributes:[
                .init(kCTFontAttributeName as String):CTFontCreateWithName(each.font as CFString,each.size,nil),.init(kCTForegroundColorFromContextAttributeName as String):true]))
            ctx.textPosition = CGPoint(x:each.x,y:CGFloat(height)-each.y); CTLineDraw(line,ctx)
        }
        if looks.glare, let light = CGGradient(colorsSpace:space,colors:[gray(1,0.62),gray(1,0)] as CFArray,locations:[0,1]) {
            ctx.drawRadialGradient(light,startCenter:CGPoint(x:560,y:560),startRadius:0,endCenter:CGPoint(x:560,y:560),endRadius:520,options:[])
        }
        guard let image = ctx.makeImage() else { throw PictureEdit.Unreadable() }
        let data = try PictureEdit.jpeg(image,quality:0.85)
        return looks.turns == 0 ? data : try PictureEdit.jpeg(PictureEdit.upright(data,longest:3000,turns:looks.turns),quality:0.85)
    }
}
#endif
