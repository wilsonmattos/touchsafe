import Foundation
import Observation

// Share Entry, as the screens see it. Sending: what goes, the share sheet, then the one-time code. Receiving: the code,
// what will be added, then Add. Every key, word and picture in the clear goes at the lock and at Done; a sealed file that
// came stays until the person is done with it, because nothing in it can be read without the key.
@MainActor @Observable final class EntryDesk {
    enum Page: Equatable { case send(UUID), receive }
    enum Stage: Equatable {
        case choosing                       // what goes along
        case sealing
        case handing(URL)                   // the share sheet holds this file
        case code                           // the QR code of `key` is on the screen
        case scanning                       // the camera looks for the code
        case typing                         // the code is typed
        case opening
        case preview(OpenedEntry)
        case adding
        case refused(String)                // the end of it: added already, damaged, or from a newer version
    }
    fileprivate(set) var page: Page?
    fileprivate(set) var stage = Stage.choosing
    var choice = EntryChoice()
    fileprivate(set) var guarded: [EntryChoice.Guarded] = []
    fileprivate(set) var pictureCount = 0
    fileprivate(set) var fileCount = 0
    fileprivate(set) var key: EntryKey?             // only while its code may be shown
    fileprivate(set) var source: EntrySource?       // what came, still sealed
    var typed = ""
    var problem: String?
    fileprivate var turn = 0                        // goes up with every change of page, so late answers are dropped

    var sending: UUID? { if case .send(let id) = page { return id } else { return nil } }
    var isBusy: Bool { [.sealing,.opening,.adding].contains(stage) }

    fileprivate func open(_ next: Page?,_ first: Stage) {
        drop()
        turn += 1
        (page,stage,choice,guarded,pictureCount,fileCount,typed,problem) = (next,first,EntryChoice(),[],0,0,"",nil)
        if next != .receive { source = nil }
    }
    // The key and the file of the sender. Asked for again, it is a new share with a new key.
    fileprivate func drop() {
        key = nil
        if case .handing(let file) = stage { Self.erase(file) }
    }
    static func erase(_ file: URL) { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    func lock() {
        turn += 1
        switch page {
        case .send: open(nil,.choosing)
        // What came waits, sealed, for the next unlock. What was opened goes.
        case .receive: (stage,typed,problem) = (.scanning,"",nil)
        case nil: break
        }
    }
}

extension AppModel {
    // Sending

    func openShareEntry(_ id: UUID) {
        guard isOpen, entry.page == nil, form == nil, let item = items.first(where:{ $0.id == id }), !item.newer, let session = session else { return }
        path = path                 // covers the number again, as every page in front does
        entry.open(.send(id),.choosing)
        entry.pictureCount = item.pictures.count
        entry.fileCount = item.files.filter { !$0.newer }.count
        // The pictures and files of a Social Security card show its number, so they stay here unless ticked, as the number does.
        if item.guardsPictures { (entry.choice.pictures,entry.choice.files) = (false,false) }
        let turn = entry.turn
        Task {
            // Only to know what can be ticked. The words go again with the page.
            guard let words = try? await session.entry(id,pictures:false,files:false).words, turn == entry.turn else { return }
            entry.guarded = EntryChoice.guarded(in:words)
        }
    }
    // Seals the entry with a new key and hands the file to the share sheet.
    func sealEntry() async {
        guard let id = entry.sending, entry.stage == .choosing, let session = session else { return }
        let turn = entry.turn, choice = entry.choice, done = phone.keepRunning("Share Entry")
        defer { done() }
        entry.stage = .sealing
        entry.problem = nil
        let file = phone.scratch().appendingPathComponent(EntryFile.folderPrefix+UUID().uuidString,isDirectory:true).appendingPathComponent("\(EntryFile.name).\(EntryFile.fileEnding)")
        do {
            // A protected number leaves this device only after Face ID or Touch ID, as it is shown or copied only after it.
            if let item = item(id), choice.protects(item,pictures:entry.pictureCount,files:entry.fileCount) {
                guard await confirm(item.guardsPictures ? .shareSSN : .sharePIN), turn == entry.turn, entry.stage == .sealing else {
                    if turn == entry.turn { entry.stage = .choosing }
                    return
                }
            }
            var parts = try await session.entry(id,pictures:choice.pictures && entry.pictureCount > 0,files:choice.files && entry.fileCount > 0)
            parts.words = choice.applied(to:parts.words)
            let sealed = parts
            let key = try await Task.detached(priority:.userInitiated) { try EntryFile.write(sealed,to:file) }.value
            guard turn == entry.turn else { EntryDesk.erase(file); return }
            entry.key = key
            entry.stage = .handing(file)
        } catch {
            EntryDesk.erase(file)
            guard turn == entry.turn else { return }
            entry.stage = .choosing
            entry.problem = error is LockProblem ? "Nothing was shared. Try again." : error.localizedDescription
            phone.feel(.warning)
        }
    }
    // The share sheet has closed. Sent: the code follows. Not sent: back to the choice, and the key is gone.
    func entryHanded(sent: Bool) {
        guard case .handing(let file) = entry.stage else { return }
        EntryDesk.erase(file)
        if sent { entry.stage = .code; phone.feel(.done) } else { entry.key = nil; entry.stage = .choosing }
    }
    // What the share panel's handler reports. The share is over only when it completed, or when no activity is named,
    // which is the panel being closed. An activity that was opened and came back (completed is false, an activity is
    // named) leaves the panel on the screen and the send as it is: the key stays.
    func entryPanelReported(activity: Bool,completed: Bool,closePanel: (@escaping @MainActor () -> Void) -> Void) {
        guard completed || !activity else { return }
        entryPanelEnded(completed,closePanel:closePanel)
    }
    // Sent: the code comes when the panel is gone, so that the page under it does not change while it is up. Not sent:
    // the panel is closed already, and the choice is back. `closePanel` gets a function to call once the panel has
    // left; calling it more than once is harmless.
    func entryPanelEnded(_ sent: Bool,closePanel: (@escaping @MainActor () -> Void) -> Void) {
        guard case .handing = entry.stage else { return }
        guard sent else { entryHanded(sent:false); return }
        closePanel { [weak self] in self?.entryHanded(sent:true) }
    }
    // How the app lets a panel go that has reported the end. AirDrop reports when the person closes it, so it is
    // usually on its way out already: it is waited for, never cut short. One that is still up slides down.
    // Never without the slide.
    enum PanelLeave: Equatable { case already, waitForIt, slideDown }
    static func panelLeave(up: Bool,leaving: Bool) -> PanelLeave { leaving ? .waitForIt : up ? .slideDown : .already }
    // Done, Cancel, or Escape. Whatever the sender had is gone.
    func closeEntry() {
        guard !entry.isBusy || entry.sending != nil else { return }
        entry.open(nil,.choosing)
    }

    // Receiving

    // The system hands over a file that ends in .touchsafe-entry. It is read at once: the copy in the app's own inbox goes.
    func entryArrived(_ file: URL) {
        do {
            let source = try EntrySource.arrived(file)
            Leftovers.eraseInbox(file)
            if entry.isBusy && entry.page == .receive { return }
            entry.open(.receive,.scanning)
            entry.source = source
        } catch {
            Leftovers.eraseInbox(file)
            notice = Notice(title:"This entry cannot be opened",text:error.localizedDescription)
        }
    }
    // When the page is in front of an open vault: a share that was added before ends here.
    func beginReceiving() async {
        guard let session = session, let source = entry.source, entry.page == .receive else { return }
        let turn = entry.turn
        if await session.hasAccepted(source.share), turn == entry.turn { entry.stage = .refused(EntryFile.again.message) }
    }
    // The camera that looks for the code. Asks for it the first time.
    func mayScanEntryCode() async -> Bool { await phone.mayUseCamera() }
    func entryCamera() -> (any ScanCamera)? { isOpen && entry.page == .receive ? phone.camera() : nil }
    func typeEntryCode() { if entry.page == .receive, [.scanning].contains(entry.stage) { (entry.stage,entry.problem) = (.typing,nil) } }
    func scanEntryCode() { if entry.page == .receive, entry.stage == .typing { (entry.stage,entry.problem) = (.scanning,nil) } }
    func openTypedCode() async {
        guard entry.stage == .typing, let source = entry.source else { return }
        guard let key = EntryKey(typed:entry.typed,share:source.share) else {
            entry.problem = "This code is not complete. It has 52 letters and digits, in 13 groups of four."
            phone.feel(.warning)
            return
        }
        await openEntry(key)
    }
    // A picture of their screen, from a camera nearby.
    func entryPicture(_ data: Data) async {
        guard [.scanning,.typing].contains(entry.stage), let source = entry.source else { return }
        let keys = await Task.detached(priority:.userInitiated) { QRCode.keys(inPicture:data) }.value
        guard let key = keys.first(where:{ $0.share == source.share }) ?? keys.first else {
            entry.problem = "There is no code of TouchSafe in this picture. Take it again, with the whole code in view."
            phone.feel(.warning)
            return
        }
        await openEntry(key)
    }
    // From the camera, the picture or the typed code. A wrong one can be tried again.
    func openEntry(_ key: EntryKey) async {
        guard isOpen, entry.page == .receive, [.scanning,.typing].contains(entry.stage), let source = entry.source else { return }
        let turn = entry.turn, back = entry.stage
        (entry.stage,entry.problem) = (.opening,nil)
        do {
            let opened = try await Task.detached(priority:.userInitiated) { try source.open(key) }.value
            guard turn == entry.turn else { return }
            entry.stage = .preview(opened)
            phone.feel(.done)
        } catch {
            guard turn == entry.turn else { return }
            let words = (error as? Problem) ?? Problem("This entry could not be opened. Nothing was changed. Try again.")
            if words == EntryFile.damaged || words == EntryFile.newer { entry.stage = .refused(words.message) } else { (entry.stage,entry.problem) = (back,words.message) }
            phone.feel(.warning)
        }
    }
    // A new item with new IDs. Its pictures are cleaned and sealed like any that come in.
    func addEntry() async {
        guard case .preview(let opened) = entry.stage, let session = session else { return }
        let turn = entry.turn, id = UUID(), done = phone.keepRunning("Add Entry")
        defer { done() }
        (entry.stage,entry.problem) = (.adding,nil)
        do {
            var photos: [NewPhoto] = []
            // Pictures are cleaned like any that come in. A file is kept as it came, as one chosen from Files.
            for picture in opened.pictures {
                if let file = picture.file { photos.append(.file(picture.jpeg,name:file.name,type:file.type)) }
                else { photos.append(NewPhoto(picture:try await services.pictures.clean(picture.jpeg),side:picture.side)) }
            }
            let list = try await session.accept(opened,as:id,adding:photos), trash = await session.trash()
            guard turn == entry.turn else { return }
            entry.open(nil,.choosing)
            show(list)
            bin.show(trash)
            path = [id]
            phone.feel(.done)
            say("Added \(items.first { $0.id == id }?.shownTitle ?? opened.item.shownTitle)")
            syncNow()
        } catch {
            guard turn == entry.turn else { return }
            if (error as? Problem) == EntryFile.again { entry.stage = .refused(EntryFile.again.message) }
            else { (entry.stage,entry.problem) = (.preview(opened),(error as? LockProblem).map { _ in "Nothing was added. Try again." } ?? error.localizedDescription) }
            phone.feel(.warning)
        }
    }
}

#if DEBUG
extension AppModel {
    // For pictures of one page, with the demo cards.
    func showEntry(_ screen: DemoScreen) async {
        let first = Demo.full[0]
        switch screen {
        case .entry:
            openShareEntry(first.id)
            try? await Task.sleep(for:.seconds(0.5))                 // after the words were read, as a card with a PIN shows it
            entry.guarded = [EntryChoice.guardedFields[0]]
        case .entryCode:
            openShareEntry(first.id)
            (entry.key,entry.stage) = (EntryKey(),.code)
        case .entryScan, .entryPreview:
            var bytes = EntryFile.header+Data(repeating:7,count:16)+Export.bytes(28)
            bytes.append(Data(count:28))
            guard let source = try? EntrySource(bytes) else { return }
            entry.open(.receive,.scanning)
            entry.source = source
            guard screen == .entryPreview else { return }
            var item = first
            item.fields[.number] = "4539000012344821"
            let pictures = first.photos.compactMap { photo in (try? DemoPictures.card(first,photo.side)).map { EntryPicture(jpeg:$0,side:photo.side,width:photo.width,height:photo.height) } }
            entry.stage = .preview(OpenedEntry(share:source.share,words:Record.words(item),pictures:pictures,reader:Format.reader))
        default: break
        }
    }
}
#endif
