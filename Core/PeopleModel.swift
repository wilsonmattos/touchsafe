import Foundation
import Observation

// Sharing with a person, as the screens see it (the engine is Core/PeopleShare.swift, the vault side Core/ShareVault.swift).
// Settings → People, the 6-word check of a card that came as a file, Share on an item's page, and a share that came in.
// The screens are in App/PeopleView.swift and App/SharePages.swift, the same on the iPhone, the iPad and the Mac.
//
// Nothing here holds a key. A share that came in holds its item in the clear until it is added or closed, and goes at the lock.
// A sealed share or a card on its way out is a file in the scratch folder (ShareRules.folderPrefix), erased when it was sent,
// when its page closes, after 5 minutes (ShareRules.copyKept), at the lock, and at the next start (Leftovers.eraseCopies).
// That is about the copy here. How long a share opens on the other side is ShareRules.life. On the Mac the person can also
// save the file where they like (Mac/SaveFile.swift): that copy is theirs, and TouchSafe never touches it again.

// How the sending of a file ended. saved: into a file of the person's own (Save as File… on the Mac, Save to Files on an
// iPhone or iPad), so it is not on its way to anybody yet.
// closed: nothing was chosen, or it was canceled. failed: why, in plain words.
enum SendEnd: Equatable, Sendable {
    case sent, saved, closed, failed(String)
    // What the share sheet of iOS says. Over only when it was sent (completed) or closed (no activity). nil: an activity that
    // came back while the sheet is still up, which ends nothing. `activity`: the way that was chosen. Save to Files counts as
    // completed there too, and any way that is not known here counts as sent.
    init?(activity: String?,completed: Bool) {
        if completed { self = activity == Self.saveToFiles ? .saved : .sent } else if activity == nil { self = .closed } else { return nil }
    }
    static let saveToFiles = "com.apple.DocumentManagerUICore.SaveToFiles"      // iOS has no public name for it
}

@MainActor @Observable final class PeopleDesk {
    // What is in front. `people` lies inside Settings; the others over everything.
    enum Page: Equatable { case people, share(UUID), card, received }
    // Where the People page is. Each step replaces its contents; Done or Back goes up one.
    enum Step: Equatable, Sendable {
        case list
        case name                   // the owner's own name on the card
        case add                    // Show My Code, Scan Their Code, Send My Card
        case showCode, scan, sendCard
        case person(UUID)
    }
    var page: Page? { didSet { if page != oldValue { pageChanged?() } } }
    @ObservationIgnored var pageChanged: (@MainActor () -> Void)?      // AppModel.settleOpening, set by AppModel
    var step = Step.list
    var then: Step?                         // where to go once the owner has chosen a name
    var renameFirst = false                 // the person's page opens with their name ready to change
    var book = SharingBook()                // People, the owner's name, this device's keys. No secret
    var card: PersonCard?                   // the owner's card, for Show My Code and Send My Card
    var cardWords: [String] = []            // its 6 words
    var cardFile: URL?                      // the owner's card as a file, while the share sheet has it, 5 minutes at most
    var cardSaved = false                   // the last card went into a file, so it is not on its way yet
    var cardSent = false                    // a way reported that the card was sent. Only then is it on its way
    var checking: PersonCard?               // a card that came as a file and waits for the 6 words
    var checkWords: [String] = []           // the 6 words of the card being checked
    var canReply = false                    // the card that waits for the 6 words may be answered with the owner's own card
    var isReply = false                     // it answers one of the owner's own cards: its words come from both cards
    var replyCard: PersonCard?              // the owner's card that was sent back; the words on the page are from both cards
    // Share, from an item's page
    var choice = ShareChoice()
    var guarded: [ShareChoice.Guarded] = []
    var hasNotes = false
    var pictureCount = 0
    var fileCount = 0
    var outgoing: URL?                      // a sealed share while the share sheet has it
    var sharingFor: String?                 // to whom, for the words of the page
    var ends: Date?                         // when the sealed file here is erased. Not when the share stops opening
    var received: ReceivedShare?            // a share that opened here, shown before it is added
    var removing: Person?                   // the question "Remove …?" is on the page
    var working = false
    var picking = false                     // the Mac's save panel is open for the file on its way out (Mac/SaveFile.swift)
    var problem: String?
    // Cards and shares that another app handed over, in order, until the vault is open and nothing else is in front. Each is
    // still sealed or public. They outlive a lock.
    @ObservationIgnored var inbox: [Data] = []
    @ObservationIgnored var handling = false        // one file is being taken: no other is, see takeIncoming
    @ObservationIgnored var reading = 0             // files still being read from where another app left them
    @ObservationIgnored var told = false            // "Finish this page first" was said for the file that waits
    // Only the newest derivation of the 6 words may set them: a slower earlier one (the card's own words, or those of a page
    // that has closed) finds a later number and is dropped.
    @ObservationIgnored private(set) var wordsTurn = 0
    @ObservationIgnored var shareTurn = 0
    @ObservationIgnored var life = AppModel.shareLife     // how long a sealed share or a card file stays here; tests set a shorter one
    func startWords() -> Int { wordsTurn += 1; return wordsTurn }
    var sending: UUID? { if case .share(let id) = page { return id } else { return nil } }
    func clear(keeping page: Page? = nil) {
        (self.page,step,then,renameFirst,book,card,cardWords,cardFile,checking,checkWords) = (page,.list,nil,false,SharingBook(),nil,[],nil,nil,[])
        (canReply,isReply,replyCard,cardSaved,cardSent) = (false,false,nil,false,false)
        (choice,guarded,hasNotes,pictureCount,fileCount,outgoing,sharingFor,ends,received,removing,working,problem) = (ShareChoice(),[],false,0,0,nil,nil,nil,nil,nil,false,nil)
        wordsTurn += 1
        shareTurn += 1
    }
}

// The words of the pages, the same as in the sister app, with "item" for what is shared.
enum PeopleWords {
    static let unavailable = "Sharing is not available here."
    static let row = "Share an item with someone"
    static let note = "Share an item with someone in People. Only they can open it, and only for 24 hours."
    static let nobody = "Nobody yet. Tap Add Person, together or on a call."
    static let nameNote = "People see this name when you show them your code or send them your card."
    static let addNote = "Together: show your code, or scan theirs. Apart: send your card, then read the 6 words to each other on a call."
    static let showNote = "Ask them to open TouchSafe, tap Settings, People, Add Person, then Scan Their Code."
    static let scanNote = "Hold your camera over the code on their screen. Being there is the proof, so no words are needed."
    static let sendNote = "Send your card any way you like. Then call them and read these 6 words. They add you only if the words on their screen are the same."
    static let wordsNote = "Call this person and ask them to read the 6 words on their screen. Add them only if every word is the same."
    static let removeText = "You can no longer share items with them. Items you shared before stay with them. Add them again at any time."
    static let personNote = "The name is only for you. A new card from them never changes it."
    static func updated(_ name: String) -> String { "Updated \(name)'s card." }
    static let labelNote = "Only you see this name. Change it so you know who it is."
    static func callsThemselves(_ person: Person) -> String? { person.cardName != person.name ? "Calls themselves: \(person.cardName)" : nil }
    static func shareNote(_ name: String) -> String {
        "Send this file to \(name) any way you like. Only \(name) can open it, and only in the next 24 hours. The copy here is erased once it is sent, or after 5 minutes."
    }
    static let pickNote = "Choose who gets this item. Only they can open what you send, and only for 24 hours."
    static let nobodyToShare = "Nobody is in People yet. Add a person in Settings, People."
    static let receivedNote = "The values and pictures show once you add it. The item is new in your list; nothing else changes."
    static let unknownSender = "This sender is not in your People. Add it only if you expected it."
    static let ownCard = PeopleShareWords.ownCard
    // A card that came from a distance. A share never adds a person: new people come from a card or the QR code (2.7.2).
    static func fingerprint(_ key: String) -> String { "Their card is signed with key \(key). Anyone can pick a name, so check the 6 words with them." }
    static func updatedBy(_ name: String) -> String { "\(name) sent a newer card, so TouchSafe updated it. The name you gave them stays." }
    static let sendBack = "Send Your Card Back"
    static let backNote = "Want them to add you too? Send your card back. Then the 6 words come from both cards, and one call checks you both."
    static let needName = "To send your card back, first choose your name: Settings, People, Your Name."
    // Only once a way reported that it was sent.
    static func sentBackNote(_ name: String) -> String {
        "Your card is on its way to \(name). When they open it, they see the same 6 words. Call them and read these. Add them only if every word is the same."
    }
    // Save as File…, on the Mac. A card opens at any time; a share only for its 24 hours, also from a saved file.
    static let saveAsFile = "Save as File…"
    static let saveCardNote = "Save your card, then send the file any way you like."
    static let cardSaved = "Your card is saved as a file. Now send it to them."
    // True at any time: before the card is sent, after a send or a save that failed or was canceled, and once it is saved.
    static func savedBackNote(_ name: String) -> String {
        "When \(name) opens your card, they see the same 6 words. Call them and read these. Add them only if every word is the same."
    }
    static func saveShareNote(_ name: String) -> String {
        "Send this file to \(name) any way you like. Only \(name) can open it, and only for 24 hours after it was made. After that you can delete it."
    }
    static func replyNote(_ name: String) -> String {
        "\(name) sent their card back to you. Call them and read these 6 words. Add them only if every word is the same. They add you when their words match too."
    }
    static func notAdded(_ name: String) -> String { "\(name) was not added. If the words differ, the card may not be theirs. Ask them to send it again." }
    static let notCard = "This file is not a card or a share."
    static let unreadFile = "TouchSafe could not read it. Nothing was changed."
    static let waitFirst = "Finish this page first"
    static let waitText = "TouchSafe opens the file after that."
    static let tooMany = "Open the files that are waiting first, then send this one again."
    // Every line above, for the check of the words.
    static var all: [String] {
        let p = Person(id:UUID(),name:"A",cardName:"B",devices:[],stamp:Mark(count:1,device:UUID()))
        return [unavailable,row,note,nobody,nameNote,addNote,showNote,scanNote,sendNote,wordsNote,removeText,personNote,updated("A"),labelNote,callsThemselves(p) ?? "",
                shareNote("A"),pickNote,nobodyToShare,receivedNote,unknownSender,ownCard,fingerprint("ABCD EF01"),updatedBy("A"),sendBack,backNote,needName,
                sentBackNote("A"),saveAsFile,saveCardNote,cardSaved,savedBackNote("A"),saveShareNote("A"),replyNote("A"),notAdded("A"),notCard,unreadFile,waitFirst,waitText,tooMany]
    }
}

extension AppModel {
    // Sharing works only with this device's own keys: never in a test build, a simulator or a build without its Keychain,
    // unless a stand-in is given (the demos and the tests).
    var canShare: Bool { services.share != nil }
    // How long a sealed share or a card file stays here, which is not how long the share opens (ShareRules.life).
    static let shareLife = Duration.seconds(ShareRules.copyKept)

    // One step on the book. A lock meanwhile drops the answer.
    private func peopleStep<T: Sendable>(_ work: (any VaultSession,ShareDevice) async throws -> T) async throws -> T {
        guard isOpen, let session = session, let me = services.share else { throw Problem(PeopleWords.unavailable) }
        let turn = visit
        let answer = try await work(session,me)
        guard turn == visit else { throw LockProblem.canceled }
        return answer
    }
    // One step at a time. A problem is shown on the page; a cancel or a lock says nothing.
    private func peopleWork(_ work: (Int) async throws -> Void) async {
        guard isOpen, !people.working else { return }
        let turn = visit
        (people.working,people.problem) = (true,nil)
        do { try await work(turn) } catch {
            if turn == visit, !(error is LockProblem) { people.problem = error.localizedDescription; phone.feel(.warning) }
        }
        if turn == visit { people.working = false }
    }
    func loadPeople() async {
        guard isOpen, let session = session else { return }
        let turn = visit, book = await session.people()
        if turn == visit { people.book = book }
    }
    // The words of a card are slow on purpose, so they are found away from the screen.
    nonisolated static func words(_ card: PersonCard) async throws -> [String] { try await Task.detached(priority:.userInitiated) { try card.words }.value }
    nonisolated static func words(for card: PersonCard,in book: SharingBook) async throws -> [String] {
        try await Task.detached(priority:.userInitiated) { try book.words(for:card) }.value
    }
    nonisolated static func words(of reply: PersonCard,answering original: PersonCard) async throws -> [String] {
        try await Task.detached(priority:.userInitiated) { try reply.words(answering:original) }.value
    }
    // After each unlock: this device's keys into People, so the owner's other devices learn them through iCloud. Makes none.
    func adoptShareKeys() {
        guard let session = session, let me = services.share else { return }
        Task { try? await session.adoptKeys(me) }
    }

    // People, from Settings
    func openPeople() {
        guard isOpen, canShare else { return }
        endPeople()
        people.page = .people
        Task { await loadPeople() }
    }
    func go(_ step: PeopleDesk.Step) {
        guard people.page == .people else { return }
        endCardFile()
        (people.problem,people.cardSaved,people.cardSent) = (nil,false,false)
        // Without the owner's name there is no card: that comes first.
        if [.add,.showCode,.sendCard].contains(step), people.book.me == nil { (people.step,people.then) = (.name,step); return }
        people.step = step
        if step == .showCode || step == .sendCard { Task { await makeCard(file:step == .sendCard) } }
    }
    func closePeople() { if people.page == .people { endPeople() } }
    @discardableResult func saveMyName(_ typed: String) async -> Bool {
        var kept = false
        await peopleWork { turn in
            try await peopleStep { session,_ in try await session.setName(typed) }
            let book = await session?.people() ?? people.book
            guard turn == visit else { return }
            (people.book,kept) = (book,true)
            let next = people.then ?? .list
            people.then = nil
            go(next)
        }
        return kept
    }
    private func makeCard(file: Bool) async {
        await peopleWork { turn in
            let card = try await peopleStep { session,me in try await session.myCard(me) }
            let words = try await Self.words(card)
            guard turn == visit, people.step == (file ? .sendCard : .showCode) else { return }
            (people.card,people.cardWords) = (card,words)
            if file { try sendOut(card) }
        }
    }
    // The owner's card as a file for the share sheet, for 5 minutes at most. Each file has a folder of its own name, so its
    // time ends that very file, on the page or kept until its sending is over, and never a newer one.
    private func sendOut(_ card: PersonCard) throws {
        let file = try keep(card.file,named:ShareRules.cardFileName(card.name)), life = people.life
        people.cardFile = file
        Task { [weak self] in
            try? await Task.sleep(for:life)
            self?.cardFileOver(file)
        }
    }
    // The page stays, and Send Again makes a new file.
    private func cardFileOver(_ file: URL) {
        if people.cardFile == file { endCardFile() }
        sendingOver(file)
    }
    // The card file has left, its 5 minutes are over, or the page has gone.
    func endCardFile() {
        let file = people.cardFile
        people.cardFile = nil
        if let file { erase(file) }
    }
    // How the sending of a card ended. A save that failed says why, and the file stays for another try, for the rest of its
    // time. A report about an earlier file changes nothing.
    func cardReported(_ file: URL,_ end: SendEnd) {
        guard people.cardFile == file else { return }
        people.problem = nil
        switch end {
        case .sent: (people.cardSaved,people.cardSent) = (false,true); endCardFile()
        case .saved: (people.cardSaved,people.cardSent) = (true,false); endCardFile(); phone.feel(.done)
        case .closed: endCardFile()
        case .failed(let why): people.problem = why; phone.feel(.warning)
        }
    }
    // Scan Their Code: the person is there, which is the proof. Saved at once, then their page.
    func scanned(_ text: String) async {
        guard people.page == .people, people.step == .scan else { return }
        await peopleWork { turn in
            let card = try PersonCard(text:text)
            let book = await session?.people() ?? people.book
            if book.isMine(card) { throw Problem(PeopleWords.ownCard) }
            let already: Bool = { if case .same = book.check(card) { return true } else { return false } }()
            let id = try await peopleStep { session,_ in try await session.addPerson(card,proven:true) }
            let next = await session?.people() ?? book
            guard turn == visit, people.page == .people else { return }
            people.renameFirst = !already          // a new person's page opens on their name, prefilled from the card
            (people.book,people.step) = (next,.person(id))
            phone.feel(.done)
            say(already ? "\(next.people[id]?.name ?? card.name) is already in People" : "Added \(next.people[id]?.name ?? card.name)")
        }
    }
    @discardableResult func renamePerson(_ id: UUID,_ typed: String) async -> Bool {
        var kept = false
        await peopleWork { turn in
            try await peopleStep { session,_ in try await session.renamePerson(id,to:typed) }
            let book = await session?.people() ?? people.book
            guard turn == visit else { return }
            (people.book,kept) = (book,true)
        }
        return kept
    }
    func askRemovePerson(_ person: Person) { if !people.working { people.removing = person } }
    func keepPerson() { people.removing = nil }
    func removePerson(_ person: Person) async {
        guard people.removing == person else { return }
        people.removing = nil
        await peopleWork { turn in
            try await peopleStep { session,_ in try await session.removePerson(person.id) }
            let book = await session?.people() ?? people.book
            guard turn == visit else { return }
            (people.book,people.step) = (book,.list)
            say("Removed \(person.name)")
        }
    }

    // A card that came as a file. One signed by a key already trusted for that person updates them at once; any other card
    // waits for the 6 words, read on a call.
    private func cardArrived(_ card: PersonCard) async {
        do {
            let book = try await peopleStep { session,_ in await session.people() }
            switch book.check(card) {
            case .same(let id): say("\(book.people[id]?.name ?? card.name) is already in People")
            case .update(let id):
                _ = try await peopleStep { session,_ in try await session.addPerson(card,proven:false) }
                say(PeopleWords.updated(book.people[id]?.name ?? card.name))
            case .words(nil):
                // Keys of somebody in People that are not their own signed update: never offered for the 6 words.
                throw Problem(PeopleShareWords.overlap(book.overlapping(card).map(\.name).sorted().joined(separator:", ")))
            case .new, .words(.some):
                if book.isMine(card) { throw Problem(PeopleWords.ownCard) }
                endPeople()
                people.book = book
                people.checking = card
                // A reply to one of the owner's cards shows words from both cards; any other card may be answered.
                people.isReply = book.answered(card) != nil
                people.canReply = book.canAnswer(card)
                people.page = .card
                let mine = people.startWords()
                let words = try await Self.words(for:card,in:book)
                guard people.wordsTurn == mine, people.checking == card else { return }
                people.checkWords = words
            }
        } catch is LockProblem {
        } catch { notice = Notice(title:"This card was not added",text:error.localizedDescription) }
    }
    // The answer on the 6-word page. `name`: the owner's label, prefilled from the card on the page and editable there.
    func cardWordsMatch(_ match: Bool,name: String? = nil) async {
        guard people.page == .card, let card = people.checking else { return }
        guard match else {
            endPeople()
            notice = Notice(title:"Not added",text:PeopleWords.notAdded(card.name))
            return
        }
        guard !people.checkWords.isEmpty else { return }
        await peopleWork { turn in
            let id = try await peopleStep { session,_ in try await session.addPerson(card,proven:true,name:name) }
            let book = await session?.people() ?? people.book
            guard turn == visit else { return }
            endPeople()
            phone.feel(.done)
            say("Added \(book.people[id]?.name ?? card.name)")
        }
    }
    // "Send Your Card Back": the owner's card that answers the one on the page, handed to the share sheet as a file. From then on
    // the page shows the 6 words of both cards (reply.words(answering:)); confirming them adds the person.
    func sendCardBack() async {
        guard people.page == .card, let original = people.checking, people.canReply, people.replyCard == nil, !people.checkWords.isEmpty else { return }
        await peopleWork { turn in
            let reply = try await peopleStep { session,me in try await session.reply(to:original,me:me) }
            let mine = people.startWords()
            let words = try await Self.words(of:reply,answering:original)
            guard turn == visit, people.checking == original, people.wordsTurn == mine else { return }
            people.replyCard = reply
            people.checkWords = words
            people.canReply = false
            try sendOut(reply)
        }
    }
    // The same reply card once more, for the share sheet (no new card, so the words stay).
    func sendReplyAgain() {
        guard let reply = people.replyCard, !people.working else { return }
        endCardFile()
        do { try sendOut(reply) }
        catch { people.problem = "Your card could not be made again. Nothing was changed." }
    }

    // Share, from an item's page: what goes, then the person.
    func startShare(_ id: UUID) {
        guard isOpen, canShare, form == nil, people.page == nil, let item = items.first(where:{ $0.id == id }), !item.newer, let session = session else { return }
        coverAll()
        endPeople()
        people.page = .share(id)
        people.pictureCount = item.pictures.count
        people.fileCount = item.files.filter { !$0.newer }.count
        // The pictures and files of a Social Security card show its number, so they stay here unless ticked, as the number does.
        if item.guardsPictures { (people.choice.pictures,people.choice.files) = (false,false) }
        let turn = people.shareTurn
        Task {
            await loadPeople()
            // Only to know what can be ticked. The words go again when it is sealed.
            guard let words = try? await session.shareItem(id,pictures:false,files:false).words, turn == people.shareTurn else { return }
            people.guarded = ShareChoice.guarded(in:words)
            people.hasNotes = ShareChoice.hasNotes(words)
        }
    }
    // Sealed for every device of that person, then handed to the share sheet. The file here is erased once it is sent or the
    // page closes, after 5 minutes, and at the lock, whichever comes first.
    func share(with person: Person) async {
        guard let id = people.sending, people.outgoing == nil else { return }
        let choice = people.choice, done = phone.keepRunning("Share")
        defer { done() }
        await peopleWork { turn in
            // A protected number leaves this device only after Face ID or Touch ID, as it is shown or copied only after it.
            if let item = item(id), choice.protects(item,pictures:people.pictureCount,files:people.fileCount) {
                guard await confirm(item.guardsPictures ? .shareSSN : .sharePIN,nothing:"Nothing was shared."), turn == visit, people.sending == id else { return }
            }
            let file = try await peopleStep { session,me in try await session.sealShare(id,choice:choice,for:person.id,me:me) }
            guard turn == visit, people.sending == id else { return }
            let url = try keep(file,named:ShareRules.shareFileName)
            people.outgoing = url
            people.sharingFor = person.name
            people.ends = now().addingTimeInterval(TimeInterval(people.life.components.seconds)+Double(people.life.components.attoseconds)/1e18)
            people.shareTurn += 1
            let mine = people.shareTurn
            Task {
                try? await Task.sleep(for:people.life)
                if mine == people.shareTurn, people.outgoing == url { closeShare() }
            }
        }
    }
    // How the sending of a share ended. Sent or saved: the page closes once the panel has gone. Closed: the file goes, and the
    // person can be chosen again. A save that failed says why, and the file stays for another try, for the rest of its time.
    // A report about an earlier file changes nothing.
    func shareReported(_ file: URL,_ end: SendEnd,closePanel: (@escaping @MainActor () -> Void) -> Void) {
        guard people.outgoing == file else { return }
        people.problem = nil
        if case .failed(let why) = end { people.problem = why; phone.feel(.warning); return }
        let words = people.sharingFor.map { end == .saved ? "Saved a file for \($0)" : "Shared with \($0)" }
        people.outgoing = nil
        erase(file)
        guard end != .closed else { (people.sharingFor,people.ends) = (nil,nil); people.shareTurn += 1; return }
        closePanel { [weak self] in
            guard let self, self.people.outgoing == nil, self.people.sending != nil else { return }
            self.closeShare()
            if let words { self.phone.feel(.done); self.say(words) }
        }
    }
    // What the Mac's save panel says about this file.
    func saveNote(_ file: URL) -> String {
        if file == people.outgoing, let to = people.sharingFor { return PeopleWords.saveShareNote(to) }
        return PeopleWords.saveCardNote
    }
    // Cancel, Done, Escape, the 5 minutes, or the item went away.
    func closeShare() { if people.sending != nil { endPeople() } }

    // A file from another app: read at once. A copy in the app's own inbox or temporary folder is erased; a file tapped in
    // Files (where iOS puts what arrives by AirDrop) or opened on the Mac is read where it is, off the main thread, and left
    // there (ShareFile.read). The size is known before anything is read.
    func receive(_ url: URL) {
        let ours = Self.ours(url,temporary:phone.scratch())
        // Read at once, while Face ID runs, and the bytes are kept for the unlock. A read that never ends (a file in iCloud Drive
        // that cannot download, no network) gives up after `readWait` seconds, so "Opening the file securely…" never stays for
        // good. Whichever comes first counts; the other does nothing.
        people.reading += 1
        settleOpening()
        let settled = Once(), reader = readFile, wait = readWait
        Task {
            let read = try? await Task.detached(priority:.userInitiated) { try reader(url) }.value
            if ours { try? FileManager.default.removeItem(at:url) }
            guard settled.first() else { return }
            people.reading -= 1
            take(read)
        }
        Task {
            try? await Task.sleep(for:.seconds(wait))
            guard settled.first() else { return }
            people.reading -= 1
            take(nil)
        }
    }
    // Whichever of the read and its time limit comes first.
    @MainActor private final class Once {
        private var done = false
        func first() -> Bool { if done { return false }; done = true; return true }
    }
    // A second file that arrives while one waits goes behind it, never over it (at most 4 wait).
    func take(_ read: Data?) {
        defer { settleOpening() }
        guard let read, ShareFile.isCard(read) || ShareFile.isShare(read) else {
            notice = Notice(title:"This file could not be opened",text:read == nil ? PeopleWords.unreadFile : PeopleWords.notCard)
            return
        }
        guard people.inbox.count < 4 else {
            notice = Notice(title:"Too many files at once",text:PeopleWords.tooMany)
            return
        }
        people.inbox.append(read)
        if isOpen { Task { await takeIncoming() } }
    }
    // A page that would lose what was typed or what is under way: the files wait for it.
    var holdsWork: Bool {
        form != nil || backup.page != nil || desk.page != nil || bin.question != nil || people.working || people.outgoing != nil
            || people.page == .people && people.step != .list || people.page == .card || people.page == .received
    }
    // One file at a time: `handling` is held from taking a file until its page (or banner or notice) is up, and a page of an
    // earlier file that is still in front keeps the next one waiting in the inbox. It is taken when that page closes
    // (endPeople) or the work ends, so no file is dropped and none replaces another. Under the cover too (the scene is still
    // inactive for a while after the Face ID yes): the page is made behind it and is the first thing there when it clears.
    func takeIncoming() async {
        guard isOpen, !people.handling, !people.inbox.isEmpty else { return }
        // A build without sharing keys (from source, a simulator) opens no file: they end in a plain notice, never in the
        // reading screen or a wait that lasts.
        guard canShare else {
            people.inbox = []
            notice = Notice(title:"This file could not be opened",text:PeopleWords.unavailable)
            return
        }
        if people.page == .received || people.page == .card { return }
        guard !holdsWork else {
            if !people.told { people.told = true; notice = Notice(title:PeopleWords.waitFirst,text:PeopleWords.waitText) }
            return
        }
        people.handling = true
        settleOpening()
        defer { people.handling = false; settleOpening(); openNext() }
        people.told = false
        let file = people.inbox.removeFirst()
        // Whatever else is in front goes, so the page of the file is seen. Nothing there holds work.
        if settings || viewing != nil || opened != nil || sharing != nil || people.page != nil {
            endPeople(); settings = false; viewing = nil; opened = nil; sharing = nil
            try? await Task.sleep(for:.seconds(0.6))
            guard isOpen else { people.inbox.insert(file,at:0); return }
        }
        if ShareFile.isCard(file) {
            do { await cardArrived(try PersonCard(file:file)) } catch { notice = Notice(title:"This card was not added",text:error.localizedDescription) }
        } else {
            await shareArrived(file)
        }
    }
    // A file that left no page behind does not hold the ones after it.
    private func openNext() {
        if people.page == nil, !people.inbox.isEmpty { Task { try? await Task.sleep(for:.seconds(0.6)); await takeIncoming() } }
    }
    // A share: opened with the vault, so a card signed by a key already trusted for that person updates them at once, with the
    // owner's label kept (PersonShare.open). Nothing else: a share never adds its sender to People, and never offers to.
    private func shareArrived(_ file: Data) async {
        do {
            let received = try await peopleStep { session,me in try await session.openShare(file,me:me) }
            endPeople()
            people.received = received
            people.page = .received
        } catch let refusal as ShareRefusal {
            let words = refusal.words()
            notice = Notice(title:words.title,text:words.text)
            phone.feel(.warning)
        } catch is LockProblem {
        } catch { notice = Notice(title:"This share did not open",text:error.localizedDescription) }
    }
    // A new item with new IDs. Its pictures are cleaned and sealed like any that come in; a file is kept as it came.
    func addReceived() async {
        guard people.page == .received, let received = people.received else { return }
        let id = UUID(), done = phone.keepRunning("Add Item")
        defer { done() }
        await peopleWork { turn in
            var photos: [NewPhoto] = []
            for picture in received.content.pictures {
                if let file = picture.file { photos.append(.file(picture.data,name:file.name,type:file.type)) }
                else { photos.append(NewPhoto(picture:try await services.pictures.clean(picture.data),side:picture.side)) }
            }
            let ready = photos
            let list = try await peopleStep { session,_ in try await session.take(received,as:id,adding:ready) }
            let trash = await session?.trash()
            guard turn == visit else { return }
            endPeople()
            show(list)
            if let trash { bin.show(trash) }
            path = [id]
            phone.feel(.done)
            say("Added \(items.first { $0.id == id }?.shownTitle ?? received.item.shownTitle)")
            syncNow()
        }
    }
    func closeReceived() { if people.page == .received { endPeople() } }
    func closeCard() { if people.page == .card { endPeople() } }

    // Whatever a page of sharing held goes: the files on their way out, the share that came in, the words. At the lock too.
    func endPeople() {
        let file = people.outgoing
        people.outgoing = nil
        if let file { erase(file) }
        endCardFile()
        let waiting = !people.inbox.isEmpty
        people.clear()
        if waiting, isOpen { Task { try? await Task.sleep(for:.seconds(0.6)); await takeIncoming() } }
    }

    // Files made here for the share sheet: each in a folder of its own in the scratch folder, only for this person, and
    // readable only while the device is unlocked.
    func keep(_ data: Data,named name: String) throws -> URL {
        let plain = name.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-")
        let folder = phone.scratch().appendingPathComponent(ShareRules.folderPrefix+UUID().uuidString,isDirectory:true), url = folder.appendingPathComponent(plain)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        #if os(iOS)
        try data.write(to:url,options:[.withoutOverwriting,.completeFileProtection])
        #else
        try data.write(to:url,options:.withoutOverwriting)
        #endif
        return url
    }
    // A share or a card on its way out, with its folder. Never the copy that the person saved.
    func erase(_ url: URL) {
        fileErased(url)
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at:folder.lastPathComponent.hasPrefix(ShareRules.folderPrefix) ? folder : url)
    }
    // A copy that the system made for this app (its inbox or temporary folder, phone.scratch), never a file of another app
    // or of Files.
    nonisolated static func ours(_ url: URL,temporary: URL) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let places = [Leftovers.inbox,temporary].compactMap { $0 }
        return places.contains { path.hasPrefix($0.standardizedFileURL.resolvingSymlinksInPath().path+"/") }
    }
}

extension AppModel {
    // Scan Their Code: the camera, asked for the first time. Only while People is at that step.
    func mayScanCodes() async -> Bool { await phone.mayUseCamera() }
    func codeCamera() -> (any ScanCamera)? { isOpen && people.page == .people && people.step == .scan ? phone.camera() : nil }
}
