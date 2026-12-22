#if DEBUG
import CryptoKit
import Foundation

// Made-up people and shares for the simulator, the Mac's pictures and the tests of the screens, which have no Secure
// Enclave. Keys in software, from fixed seeds, so the same person has the same keys at every start. Never in a release build.
enum DemoSharing {
    // This device, and the made-up devices of others.
    static let this: ShareDevice = device("demo-this-device")
    static let device = UUID(uuid:(0xDE,0x50,0,0,0,0,0x40,0,0x80,0,0,0,0,0,0,1))     // the name of this device in the stamps
    static func device(_ seed: String) -> ShareDevice {
        let made = ShareDevice(chip:.software(seed:Data(seed.utf8)),store:.memory())
        _ = try? made.handles(create:true)
        return made
    }
    static func keys(_ seed: String) -> DeviceKeys {
        let h = try! device(seed).handles(create:true)!
        return DeviceKeys(agree:h.agreeKey,sign:h.signKey)
    }
    static let me = "Alex Morgan"
    static let jamie = ["demo-jamie-iphone","demo-jamie-mac"], sam = ["demo-sam-iphone"], riley = ["demo-riley-iphone","demo-riley-ipad"]
    static func person(_ name: String,_ seeds: [String],_ n: Int) -> Person {
        let b = Array(SHA256.hash(data:Data(name.utf8)))
        let id = UUID(uuid:(b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
        return Person(id:id,name:name,cardName:name,devices:DeviceKeys.sorted(seeds.map(keys)),stamp:Mark(count:n,device:device),cardMade:made-86_400)
    }
    static var made: Int { Int(Date().timeIntervalSince1970) }
    // What a vault of the demos knows about sharing. -people NO: nobody yet, and no name.
    static var book: SharingBook {
        var book = SharingBook()
        book.own = keys("demo-this-device")
        guard UserDefaults.standard.string(forKey:"people") != "NO" else { return book }
        book.me = OwnName(name:me,stamp:Mark(count:1,device:device))
        for p in [person("Jamie Rivera",jamie,2),person("Sam Okafor",sam,3)] { book.people[p.id] = p }
        return book.noting(sent,now:made)
    }
    // The card this device sent to Riley, so that a reply has a card to answer. Made once per run.
    static let sent: PersonCard = card(me,["demo-this-device"])
    static func card(_ name: String,_ seeds: [String],answers: Data? = nil) -> PersonCard {
        let all = seeds.map(keys)
        return try! PersonCard.make(name:name,devices:all,signer:all[0],made:made,answers:answers) { try device(seeds[0]).sign($0) }
    }
    // What another person's device sends: a share, a card, a card sent back.
    static func file(_ kind: String) -> Data? {
        let item = Demo.full[0]
        var parts = ShareItem(words:Record.words(item))
        if let front = try? DemoPictures.card(item,.front) { parts.pictures = [SharedPicture(data:front,side:.front,width:1586,height:1000)] }
        let me = keys("demo-this-device"), jamieCard = card("Jamie Rivera",jamie)
        func share(_ to: [DeviceKeys],_ from: ShareDevice,_ card: PersonCard,made: Int = made) -> Data {
            try! ShareFile.seal(parts,to:to,from:card.name,card:card,made:made,me:from)
        }
        switch kind {
        case "share": return share([me,keys("demo-this-ipad")],device(jamie[0]),jamieCard)
        case "ended": return share([me],device(jamie[0]),jamieCard,made:made-ShareRules.life-3600)
        case "other": return share([keys("demo-old-iphone")],device(jamie[0]),jamieCard)
        case "stranger": return share([me],device(riley[0]),card("Riley Chen",riley))
        case "vouched": return share([me],device(jamie[0]),card("Jamie Rivera",jamie+["demo-jamie-ipad"]))
        case "card": return card("Riley Chen",riley).file
        case "update": return card("Jamie Rivera",jamie+["demo-jamie-ipad"]).file
        case "reply": return card("Riley Chen",riley,answers:sent.digest).file
        default: return nil
        }
    }
}

extension AppModel {
    // For pictures of one page of sharing, with the demo people.
    func showPeople(_ screen: DemoScreen) async {
        func wait(_ ready: @MainActor () -> Bool) async { for _ in 0..<300 where !ready() { try? await Task.sleep(for:.milliseconds(50)) } }
        func open(_ kind: String) async { take(DemoSharing.file(kind)); await wait { self.people.page != nil || self.notice != nil } }
        switch screen {
        case .people: settings = true; openPeople()
        case .peopleAdd: settings = true; openPeople(); await wait { self.people.book.me != nil }; go(.add)
        case .myCode: settings = true; openPeople(); await wait { self.people.book.me != nil }; go(.showCode)
        case .sendCard: settings = true; openPeople(); await wait { self.people.book.me != nil }; go(.sendCard)
        case .person:
            settings = true; openPeople(); await wait { !self.people.book.list.isEmpty }
            if let first = people.book.list.first { go(.person(first.id)) }
        case .cardWords: await open("card")
        case .replyWords: await open("reply")
        case .cardSent: await open("card"); await wait { !self.people.checkWords.isEmpty }; await sendCardBack()
        case .shareItem: path = [Demo.full[0].id]; startShare(Demo.full[0].id)
        case .shareSent:
            path = [Demo.full[0].id]; startShare(Demo.full[0].id); await wait { !self.people.book.list.isEmpty }
            if let first = people.book.list.first { await share(with:first) }
        case .received: await open("share")
        case .stranger: await open("stranger")
        case .expired: await open("ended")
        case .openingFile: people.reading = 1; settleOpening()          // a file that never arrives: the plain screen stays
        default: break
        }
    }
    // A share sheet would cover the picture.
    static var quietSheet: Bool { [.shareSent,.cardSent,.sendCard].contains(Demo.screen) }
}
#endif
