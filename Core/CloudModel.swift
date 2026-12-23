import Foundation
import Observation

// What the screens know of iCloud, and the question that is open about it. Emptied at every lock.
@MainActor @Observable final class CloudDesk {
    enum Page: String, Identifiable, Sendable { case connect, password, devices, copies, pin, erase; var id: String { rawValue } }    // pin: the Access PIN, see PinModel.swift
    // `startOverWithout`: iCloud has not brought everything that it names.
    enum Question: Equatable, Sendable { case off, remove(KnownDevice), startOver, startOverWithout, changeKey, oldItems(OldKey), oldItemsWithout(OldKey,[String]), backWithout(Item,DailyCopy,PicturesAway) }
    var page: Page? { didSet { if page != .password { key = nil }; if page != oldValue { pageChanged?() } } }
    @ObservationIgnored var pageChanged: (@MainActor () -> Void)?      // AppModel.endSteps, set by AppModel
    var question: Question?
    fileprivate(set) var status = CloudStatus()
    fileprivate(set) var devices: [KnownDevice] = []
    fileprivate(set) var copies: [DailyCopy] = []
    fileprivate(set) var erase: EraseCheck?         // Delete the iCloud Copy: what still needs it. nil: still looking
    fileprivate(set) var erased: Erased?            // and what it erased
    fileprivate(set) var working = false            // connecting, or something else that a touch began
    var problem: String?                            // of that
    fileprivate(set) var halfAside = false          // a Start Over could neither go on nor go back, and is offered again
    fileprivate(set) var running = false            // a visit to iCloud is under way
    fileprivate var again = false
    @ObservationIgnored fileprivate var asksLater = false      // the page that asks about iCloud waits for what is in front
    // The Recovery Key in view on its page, after Face ID or Touch ID, or at once when it was just made. Any other page takes it away.
    // It covers itself after a while (keyLife), when the screen is recorded or mirrored, and at a lock. See hold.
    fileprivate(set) var key: String?
    fileprivate(set) var waiting = false            // Show Recovery Key waits for Face ID or Touch ID
    fileprivate(set) var loading = false            // Devices or Daily Backups is open and still reading iCloud
    @ObservationIgnored fileprivate var shows = 0
    @ObservationIgnored fileprivate var loads = 0
    // How long a key stays in view: two minutes once it is saved, five while it is not saved yet. Tests set less.
    @ObservationIgnored var keyLife: (saved: Duration,unsaved: Duration) = (.seconds(120),.seconds(300))
    static func keyNote(saved: Bool) -> String { "It covers itself when you touch it, and after \(saved ? "two" : "five") minutes." }
    func clear() { (page,question,devices,copies,erase,erased,problem,working,key,waiting,loading,halfAside) = (nil,nil,[],[],nil,nil,nil,false,nil,false,false,false); status = CloudStatus(); asksLater = false }
    // The page in front closes with what it showed, and its question; what is known of iCloud stays. Only when no step runs.
    func closePage() { (page,question,devices,copies,erase,erased,problem,key,loading) = (nil,nil,[],[],nil,nil,nil,nil,false) }
}

extension CloudDesk.Question {
    var title: String {
        switch self { case .off: return "Turn iCloud off on this \(Device.name)?"; case .remove(let device): return "Remove \(device.name)?"; case .startOver, .startOverWithout: return "Start over in iCloud?"; case .changeKey: return "Change the Recovery Key?"
        case .oldItems(let key): return key.title; case .oldItemsWithout: return "Some pictures or files have not arrived"
        case .backWithout(_,_,let away): return away.names.isEmpty ? "Some pictures or files are damaged" : "Some pictures or files have not arrived" }
    }
    private func some(_ names: [String]) -> String { names.prefix(5).joined(separator:", ")+(names.count > 5 ? " and \(names.count-5) more" : "") }
    func text(_ now: Date) -> String {
        switch self {
        case .off: return "Your items, pictures and files stay on this \(Device.name), and changes are not sent to your other devices anymore. Keep the iCloud copy for your other devices, or delete it from iCloud. You can turn iCloud on again at any time."
        case .changeKey: return "A new key is made. The old one stops working at once. A device that was off for a long time will ask for the new key, so save it before you close this page."
        case .startOver: return "What is in iCloud now cannot be opened without the old Recovery Key. It is set aside, not erased. A device that still has the old Recovery Key can still open its own items. This \(Device.name) starts a new iCloud with a new Recovery Key, and your items here go into it."
        case .startOverWithout: return "iCloud has not brought every file that it names. They may hold items that are not here, and Start Over sets them aside unread.\n\n"+Self.startOver.text(now)
        case .oldItems(let key): return key.text(now)
        case .oldItemsWithout(_,let names):
            return "iCloud has not brought \(some(names)). Nothing was changed yet. You can try again later, or get the items without \(names.count == 1 ? "it" : "them")."
        case .backWithout(_,_,let away):
            let late = away.names.isEmpty ? "" : "iCloud has not brought \(some(away.names)). "
            let damaged = away.damaged.isEmpty ? "" : away.damaged.count == 1 ? "The copy of \(away.damaged[0]) in iCloud is damaged. " : "The copies of \(some(away.damaged)) in iCloud are damaged. "
            return late+damaged+"Nothing was changed yet. You can \(late.isEmpty ? "" : "try again later, or ")get the item without \(away.ids.count == 1 ? "it" : "them")."
        case .remove(let device):
            // A device that was never seen in iCloud has no time to say, so the warning begins with the advice alone.
            let keep = "If you still use it, keep it.\n\nIf TouchSafe opens on it again, it erases its items, pictures, files and Access PIN, unless something there never reached your other devices."
            guard let last = device.lastSeen else { return keep }
            let days = max(0,Int(now.timeIntervalSince(last)/86_400)), when = days == 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
            return "It was used \(when). "+keep
        }
    }
    var stay: String { switch self { case .off: return "Leave It On"; case .remove: return "Keep It"; case .startOver, .startOverWithout, .changeKey, .oldItems, .oldItemsWithout, .backWithout: return "Cancel" } }
    var go: String { switch self { case .off: return "Keep the iCloud Copy"; case .remove: return "Remove"; case .startOver, .startOverWithout: return "Start Over"; case .changeKey: return "Change Key"; case .oldItems(let key): return key.unread.count == 0 ? "Get My Items" : "Go On Without \(key.unread.count == 1 ? "It" : "Them")"; case .oldItemsWithout(_,let names): return names.count == 1 ? "Get Them Without It" : "Get Them Without These"; case .backWithout(_,_,let away): return away.ids.count == 1 ? "Get It Without This" : "Get It Without These" } }
    // A second way to go, beside `go`: for turning iCloud off, Delete the iCloud Copy, which has a page of its own.
    var other: String? { self == .off ? "Delete the iCloud Copy" : nil }
}

extension AppModel {
    var hasCloud: Bool { services.cloud.isThere }
    static let offered = "cloudOffered"

    // After every opening. The list is on the screen already.
    func beginCloud() {
        guard hasCloud, let session = session else { return }
        let turn = visit
        Task {
            let on = await session.backupPassword() != nil
            // Off: whether the iCloud copy was deleted elsewhere, or an erase here did not finish, is still said after a restart.
            let off = on ? nil : await session.cloud()
            guard turn == visit else { return }
            if let off {
                desk.status = off
                askAboutCloud(also:off.gone && !Remembered.toldGone)     // it was deleted in an opening that ended before it was said
            }
            // After the offer of the Access PIN, which comes first and offers this when it closes.
            // Nor over a card or a share that opened the app: then at the next opening.
            if on { syncNow() } else if !UserDefaults.standard.bool(forKey:Self.offered), form == nil, desk.page == nil, !fileInFront {
                UserDefaults.standard.set(true,forKey:Self.offered)
                desk.page = .connect
            }
        }
    }
    // One visit to iCloud at a time. What arrives is shown while the rest is still on its way.
    func syncNow() {
        guard hasCloud, let here else { return }
        desk.again = true
        guard !desk.running else { return }
        desk.running = true
        Task {
            defer { desk.running = false; if desk.again { syncNow() } }     // opened again in the meantime
            while desk.again, holds(here) {
                desk.again = false
                let watching = Task { while !Task.isCancelled { try? await Task.sleep(for:.seconds(0.8)); if !Task.isCancelled { await look(here) } } }
                _ = await here.session.sync()
                watching.cancel()
                await look(here)
            }
        }
    }
    private func look(_ here: Here) async {
        let session = here.session
        var list: [Item], trash: Trash, status: CloudStatus, before: Int
        // Something may be saved while this looks. Then the list in hand is an old one, and showing it would take the new card away again.
        repeat {
            before = lists
            (list,trash,status) = (await session.items(),await session.trash(),await session.cloud())
            guard holds(here) else { return }
        } while before != lists
        if status.removed { await eraseRemoved(); return }
        guard show(list,trash,readIn:here) else { return }
        if status != desk.status {
            // And one touch brings two devices together that each made a password. Without the other password a line below the list says so.
            // So does a Start Over on another device that set this device's Recovery Key aside.
            // And when the iCloud copy was deleted elsewhere and iCloud was turned off here, so that the person may begin a new one.
            // The Start Over was put back: the page that asks for its new key has nothing to ask anymore.
            if desk.status.leftBehind && !status.leftBehind || desk.status.foreign && !status.foreign, status.older == nil, !status.otherAccount, desk.page == .connect, !desk.working { desk.page = nil }
            let asks = status.otherAccount && !desk.status.otherAccount || status.older?.isHere == true && desk.status.older?.isHere != true || status.leftBehind && !desk.status.leftBehind || status.foreign && !desk.status.foreign
                || status.gone && !Remembered.toldGone
            desk.status = status
            // Nothing is read or sent before the person has decided.
            if asks { desk.asksLater = true }
        }
        askAboutCloud()
    }
    // Opens the page that asks, once, when nothing else is in front: not over a form or another page, those of Settings too, nor over a card or a share
    // that opened the app or its reading screen. It comes a few seconds after them (watchCloud), unless there is nothing to ask
    // anymore.
    private func askAboutCloud(also: Bool = false) {
        let status = desk.status
        if also { desk.asksLater = true }
        if !status.gone { Remembered.toldGone = false }
        if !(status.otherAccount || status.older?.isHere == true || status.leftBehind || status.foreign || status.gone) { desk.asksLater = false }
        guard desk.asksLater, form == nil, desk.page == nil || desk.page == .connect, backup.page == nil, people.page == nil, !fileInFront else { return }
        desk.asksLater = false
        if status.gone { Remembered.toldGone = true }
        desk.page = .connect
    }
    private var fileInFront: Bool { opensFile || people.handling || !people.inbox.isEmpty || people.page == .card || people.page == .received }
    // Every few seconds while the app is in front
    func watchCloud() {
        guard isOpen, hasCloud, !desk.running, let here else { return }
        Task { if await here.session.cloudHasNews(), holds(here) { syncNow() } else { await look(here) } }
    }
    // At a lock: what was changed still goes out, in the time that the system gives.
    func endCloud(_ session: (any VaultSession)?) {
        // Also while the first visit to iCloud runs, when nothing is known of it yet.
        if let session, desk.status.on || desk.running {
            let done = phone.keepRunning("Sending to iCloud")
            Task { await session.finish(); done() }
        }
        desk.clear()
    }

    // Connecting
    func searchCloud() -> AsyncStream<CloudFinding> { services.cloud.search(desk.status.older?.own) }
    func connect(password: String?) async {             // nil: the one from iCloud Keychain
        await work { here in
            let secret: CloudSecret, cloud = self.services.cloud, own = self.desk.status.older?.own
            // A key that was replaced connects nothing. The page asks whether to get the items that it opens.
            // It can wait a moment for iCloud's list.
            do { secret = try await self.untilLock { try await cloud.join(password:password,own) } } catch let old as OldKey {
                try self.still(here)
                self.desk.question = .oldItems(old)
                return
            }
            try await self.take(secret,here,saved:password != nil)       // typed: they have it somewhere else
            self.desk.page = nil
            self.say("iCloud is on")
        }
    }
    // Turn On (iCloud). When another device turned up since the page was drawn, this connects with it.
    // Turn On asks no question, but it can make a Recovery Key and show it, and that key trusts the faces of its device at
    // the next opening. So a face that was added while the app is open makes and shows nothing: newFace, as after a question.
    func startCloud() async {
        await work { here in
            try await self.services.vault.stillKnown()
            let cloud = self.services.cloud
            guard let found = try await self.untilLock({ try await cloud.turnOn() }) else { return }        // the page shows what it is
            try await self.take(found.secret,here)
            if found.made { await self.showNewKey() } else { self.desk.page = nil; self.say("iCloud is on") }
        }
    }
    // The other Apple Account is the right one, and there is nothing in its iCloud yet.
    func useThisAccount() async {
        await work { here in
            let list = try await here.session.useThisAccount()
            guard self.show(list,readIn:here) else { return }
            self.desk.page = nil
            self.syncNow()
        }
    }
    // Locked before the key goes into the vault: nothing is connected, and a new key was never in iCloud. After that it is
    // connected, and the next opening shows it.
    private func take(_ secret: CloudSecret,_ here: Here,saved: Bool = false) async throws {
        try still(here)
        let list = try await here.session.connect(secret)
        if saved { try await here.session.notePasswordSaved() }
        let status = await here.session.cloud()         // before a page reads whether the password is kept somewhere
        guard show(list,readIn:here) else { throw LockProblem.canceled }
        desk.status = status
        syncNow()
    }
    // A step works with the session it began in, and looks after every wait whether that opening still goes on (still, show)
    // before it writes anything to the screens, opens or closes a page or begins a sync.
    private func work(_ work: @escaping (Here) async throws -> Void) async {
        guard isOpen, !desk.working, let here else { return }
        // What the person began is finished after a lock, in the time that the system gives. A wait in it ends then, see untilLock.
        let turn = visit, done = phone.keepRunning("iCloud")
        defer { done() }
        (desk.working,desk.problem) = (true,nil)
        do { try await work(here) } catch {
            guard turn == visit else { return }
            desk.problem = (error as? LockProblem).map { $0.during(unlockName) } ?? error.localizedDescription
            phone.feel(.warning)
        }
        if turn == visit { desk.working = false }
    }

    // Settings
    func openDevices() { page(.devices,{ await $0.devices() }) { self.desk.devices = $0 } }
    // The name of this device, on every device once its file arrives there. Asks nothing: it shows and opens nothing.
    func renameDevice(_ name: String) async -> Bool {
        var done = false
        await work { here in
            try await here.session.rename(name)
            let devices = await here.session.devices()
            try self.still(here)
            self.desk.devices = devices
            done = true
            self.syncNow()
        }
        return done
    }
    // Removing a device: Face ID or Touch ID first, then the question that says what happens. A refusal changes nothing.
    // This device is never offered: it turns iCloud off instead.
    func askRemove(_ device: KnownDevice) async {
        guard !device.isThis else { return }
        let page = desk.page
        await work { _ in
            let turn = self.visit, pass = self.stepPass
            try await self.ask(.removeDevice)
            guard pass.holds, turn == self.visit, self.isOpen, self.desk.page == page else { throw LockProblem.canceled }
            // The question of the system covers the app, also seconds after its answer. The warning comes when the app is in
            // front again, see inFront, and none comes under a cover that stays.
            guard await self.inFront(after:turn), pass.holds, self.desk.page == page else { throw LockProblem.canceled }
            self.desk.question = .remove(device)
        }
    }
    // The device file of another device said that this one was removed. Everything TouchSafe keeps here goes, and the app
    // starts as new, with a page that says why. See VaultBody.erasesItself.
    func eraseRemoved() async {
        guard session != nil else { return }
        lock()
        (settings,path,form) = (false,[],nil)
        do { try await services.vault.eraseHere() } catch {
            refreshClosed()
            notice = Notice(title:"TouchSafe could not erase this \(Device.name)",text:"It was removed on another device. Open TouchSafe again to finish.")
            return
        }
        Remembered.removedHere = true
        for key in [Self.offered,VaultVisit.received] { UserDefaults.standard.removeObject(forKey:key) }      // iCloud is offered again, as on a new device
        refreshClosed()
    }
    func openCopies() { page(.copies,{ await $0.copies() }) { self.desk.copies = $0 } }
    // The page opens at once and says that it looks while it reads. A later page, or a lock, drops what it read.
    private func page<T: Sendable>(_ page: CloudDesk.Page,_ load: @escaping (any VaultSession) async -> T,_ keep: @escaping (T) -> Void) {
        guard isOpen, let here else { return }
        desk.loads += 1
        let mine = desk.loads
        (desk.loading,desk.page) = (true,page)
        Task { let read = await load(here.session); if holds(here), desk.loads == mine { keep(read); desk.loading = false } }
    }
    // The Recovery Key opens every item, and it moves the trust to a new face. So it is shown and copied only after
    // Face ID or Touch ID, every time, also while the app is open. A refusal shows and copies nothing.
    // The key in view is kept here and not on the page: on an iPhone or iPad the question of the system sends the app to
    // inactive, and the cover comes and goes while it asks, also after its answer. The page hides the key while the cover
    // is up, so a key that is shown stays shown through the question of Copy. It goes when the page closes, at a lock, or
    // when it is touched.
    func showRecoveryKey() async {
        guard desk.page == .password, !desk.waiting, desk.key == nil else { return }
        let turn = visit, pass = stepPass
        desk.waiting = true
        let yes = await confirm(.showKey)
        if turn == visit { desk.waiting = false }
        guard yes, pass.holds, let key = await session?.backupPassword(), pass.holds else { return }
        hold(key)
    }
    func hideRecoveryKey() { desk.key = nil }
    // In view until it is touched, another page opens, the app locks, the screen is recorded or mirrored, or its time is up.
    private func hold(_ key: String) {
        desk.shows += 1
        let mine = desk.shows, life = desk.status.passwordSaved ? desk.keyLife.saved : desk.keyLife.unsaved
        desk.key = key
        Task { [desk] in
            try? await Task.sleep(for:life)
            if desk.shows == mine { desk.key = nil }
        }
    }
    func copyRecoveryKey() async {
        let pass = stepPass
        guard desk.page == .password, await confirm(.copyKey,nothing:"Nothing was copied."), pass.holds,
              let key = await session?.backupPassword(), pass.holds else { return }
        phone.copy(key,.nearbyDevices)
        phone.feel(.done)
        say("Copied. Gone from the clipboard in 30 seconds.")
    }
    // A key that was made a moment ago is shown at once, once, to be kept. Opening the page later shows nothing by itself.
    // A face that was added while Turn On, Start Over or Change Key waited on iCloud is looked for once more right before:
    // then the key is kept, and shown only after the next opening, through Show Recovery Key.
    private func showNewKey() async {
        let turn = visit
        (desk.key,desk.page) = (nil,.password)
        guard let key = await session?.backupPassword(), turn == visit, desk.page == .password else { return }
        do { try await services.vault.stillKnown() } catch {
            guard turn == visit else { return }
            let problem = error as? LockProblem
            desk.problem = problem == .newFace ? LockProblem.newFaceDuringVisit(unlockName,"Nothing was shown.")
                : problem?.words(unlockName)?.text ?? "Nothing was shown. Try again."
            phone.feel(.warning)
            return
        }
        guard turn == visit, desk.page == .password else { return }
        hold(key)
    }
    #if TESTING
    // Without a question, for tests only. A screen asks through showRecoveryKey.
    func backupPassword() async -> String? { await session?.backupPassword() }
    #endif
    func passwordIsSaved() async { await work { here in try await here.session.notePasswordSaved(); try self.still(here); self.desk.page = nil; self.syncNow() } }
    func answerCloud() async {
        guard let question = desk.question else { return }
        desk.question = nil
        await work { here in
            let session = here.session
            switch question {
            case .off:
                // Face ID or Touch ID first: whoever finds the app open must not stop the other devices
                // getting its changes. A no or a cancel leaves iCloud on.
                let pass = self.stepPass
                try await self.ask(.turnOffCloud)
                guard pass.holds, self.isOpen else { throw LockProblem.canceled }
                try await session.disconnect()
                let status = await session.cloud()
                try self.still(here)
                self.desk.status = status
            case .remove(let device):
                try await session.remove(device:device.id)
                let devices = await session.devices()
                try self.still(here)
                self.desk.devices = devices; self.syncNow()
                if self.desk.page == .erase {
                    self.desk.erase = nil
                    let check = await session.eraseCheck()
                    try self.still(here)
                    self.desk.erase = check
                }
            case .startOver, .startOverWithout: try await self.startOverCloud()
            case .changeKey: try await self.changeKey(here)
            case .oldItems(let key): try await self.getOldItems(key,without:false,here)
            case .oldItemsWithout(let key,_): try await self.getOldItems(key,without:true,here)
            case .backWithout(let item,let copy,let away): try await self.bringBack(item,copy,without:away.ids,here)
            }
        }
    }
    // Get My Items, see Core/OldItems.swift. The key is in this step and in its question, and goes with them.
    private func getOldItems(_ key: OldKey,without: Bool,_ here: Here) async throws {
        let pass = stepPass, said: OldItems
        // Its pictures may still have to come from iCloud. A lock ends that and brings nothing.
        do { said = try await untilLock { try await here.session.oldItems(key,without:without,while:pass) } } catch let away as PicturesAway {
            try still(here)
            desk.question = .oldItemsWithout(key,away.names)
            return
        }
        try still(here)
        let list = await here.session.items(), trash = await here.session.trash()
        guard show(list,trash,readIn:here) else { return }
        notice = Notice(title:said.title,text:said.words)
        phone.feel(.done)
    }
    // For somebody without the Recovery Key: Face ID or Touch ID first, then what is in iCloud is set aside, never erased,
    // and this device begins a new iCloud with a new Recovery Key, shown at once to be kept.
    private func startOverCloud() async throws {
        let turn = visit, pass = stepPass
        try await ask(.startOver)
        guard pass.holds, isOpen, let session else { throw LockProblem.canceled }
        // The system gives it time to finish, or to put everything back, when the person leaves now.
        let done = phone.keepRunning("Start Over")
        defer { done() }
        do {
            let secret = try await services.cloud.startOver(while:pass)
            let list: [Item]
            // From here on what was in iCloud is set aside. The new Recovery Key is kept, or everything goes back: never neither,
            // or every device waits for a key that nobody has.
            do {
                guard turn == visit, isOpen else { throw LockProblem.canceled }
                list = try await session.startedOver(secret)
            } catch {
                if await session.backupPassword() != secret.password { try await services.cloud.undoStartOver() }
                throw error
            }
            guard turn == visit else { return }         // locked while it was kept: Settings shows it as Not saved yet
            desk.halfAside = false
            guard let here, show(list,readIn:here) else { return }      // the lock was looked for right above
        } catch {
            if turn == visit, error is HalfAside { desk.halfAside = true }
            throw error
        }
        let status = await session.cloud()
        guard turn == visit else { return }
        desk.status = status
        // The question of the system covers the app, also seconds after its answer. The new Recovery Key comes when the app is in front again.
        _ = await inFront(after:turn)
        guard turn == visit else { return }
        await showNewKey()
        guard turn == visit else { return }
        syncNow()
    }
    // Change Recovery Key: Face ID or Touch ID first, then a new one is kept and shown on the same page, Not saved yet, and
    // the files in iCloud are sealed again with it. Exports and the Access PIN have nothing to do with it.
    private func changeKey(_ here: Here) async throws {
        let turn = visit, pass = stepPass, session = here.session
        try await ask(.changeKey)
        guard pass.holds, isOpen else { throw LockProblem.canceled }
        let secret = try await services.cloud.newKey()
        guard pass.holds, isOpen else { throw LockProblem.canceled }
        try await session.changeKey(secret)
        // The question of the system covers the app, also seconds after its answer. The new Recovery Key comes when the app is in front again.
        _ = await inFront(after:turn)
        let status = await session.cloud()
        try still(here)             // locked meanwhile: the new key is kept, and Settings shows it as Not saved yet
        desk.status = status
        await showNewKey()
        try still(here)
        syncNow()
    }
    // Delete the iCloud Copy, from the question about turning iCloud off. Its page says what still needs the copy, lists the
    // devices that may still use it, and offers Delete only when nothing does.
    func openErase() {
        guard isOpen, session != nil else { return }
        (desk.question,desk.erase,desk.erased,desk.problem,desk.page) = (nil,nil,nil,nil,.erase)
        if desk.status.on || !desk.status.unfinished { checkErase() }      // off: only the rest of an erase that did not finish is offered
    }
    func checkErase() {
        guard isOpen, let session else { return }
        let turn = visit
        desk.erase = nil
        Task { let check = await session.eraseCheck(); if turn == visit, desk.page == .erase { desk.erase = check } }
    }
    // Face ID or Touch ID first, at the delete itself (opening the page asks nothing). Then the session checks once more,
    // turns iCloud off here and erases. The items here stay whatever happens. `rest`: iCloud is off already, and an earlier
    // erase did not finish; that asks in its own words.
    func eraseCloud(rest: Bool = false) async {
        await work { here in
            let pass = self.stepPass, session = here.session
            try await self.ask(rest ? .deleteRest : .eraseCloud)
            guard pass.holds, self.isOpen else { throw LockProblem.canceled }
            let erased: Erased
            do { erased = rest ? try await session.eraseRest() : try await session.eraseCloud() } catch {
                let status = await session.cloud()
                try self.still(here)
                self.desk.status = status
                if !rest, self.desk.page == .erase {
                    let check = await session.eraseCheck()
                    try self.still(here)
                    self.desk.erase = check
                }
                throw error
            }
            let status = await session.cloud()
            try self.still(here)
            self.desk.status = status
            (self.desk.erased,self.desk.page) = (erased,.erase)
            if erased.left > 0 { self.desk.problem = Self.partly(erased) }
            else if erased.keysLeft > 0 { self.desk.problem = "Everything in iCloud was erased, but the Recovery Key could not be removed from iCloud Keychain. Nothing on this \(Device.name) was changed. Settings offers Delete the Rest." }
        }
    }
    static func partly(_ erased: Erased) -> String {
        if erased.stopped { return "The folder Not Put Back could not be erased from iCloud, so nothing else was. Nothing on this \(Device.name) was changed, and iCloud is off here. Settings offers Delete the Rest." }
        return "\(erased.left == 1 ? "1 entry" : "\(erased.left) entries") could not be erased from iCloud. Nothing on this \(Device.name) was changed, and iCloud is off here. Settings offers Delete the Rest."
    }
    func items(in copy: DailyCopy) async -> [Item]? {
        guard let here, let list = try? await here.session.items(in:copy), holds(here) else { return nil }
        return list
    }
    func bring(_ item: Item,from copy: DailyCopy) async {
        await work { here in try await self.bringBack(item,copy,without:[],here) }
    }
    // `without`: the pictures and files that the person goes on without, by their question. One more that is missing asks again.
    private func bringBack(_ item: Item,_ copy: DailyCopy,without: Set<UUID>,_ here: Here) async throws {
        let back: Brought
        // Its pictures may still have to come from iCloud, which can take half a minute.
        do { back = try await untilLock { try await here.session.bring(item.id,from:copy,without:without) } } catch let away as PicturesAway {
            try still(here)
            desk.question = .backWithout(item,copy,away)
            return
        }
        let trash = await here.session.trash()
        guard show(back.items,trash,readIn:here) else { return }
        desk.page = nil; settings = false; path = [item.id]
        say(back.words(item.shownTitle))
        syncNow()
    }
    // Why a picture does not open here, in plain words
    func place(_ photo: UUID) -> PhotoPlace? { desk.status.away[photo] }
}
