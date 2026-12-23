import AppKit
import UniformTypeIdentifiers

// Save as File…, the app's own way in the share menu of a card or a sealed share (Mac/PeopleWays.swift): a copy in a folder
// the person chooses.

// One save, from the panel to the copy. It is over when the copy was made, when the panel was canceled, and when the file on
// its way out is erased (its 5 minutes, its page closing, the lock and with it sleep; AppModel.erase). The panel then closes,
// and an answer that still comes from it writes nothing. The app never touches the copy again.
// How the copy is made, also over a lock: SafeCopy.
@MainActor final class FileSave {
    // Shows the panel and gives back what closes it. Tests replace it, so that nothing opens on the screen.
    static var ask: @MainActor (_ file: URL,_ note: String,_ page: NSWindow?,_ chosen: @escaping @MainActor (URL?) -> Void) -> (@MainActor () -> Void) = { file,note,page,chosen in
        guard let page, page.isVisible else { chosen(nil); return {} }
        let panel = NSSavePanel()
        panel.message = note
        panel.nameFieldStringValue = file.lastPathComponent
        // The panel then keeps the ending of the name, which is what opens the file in TouchSafe.
        if let type = UTType(filenameExtension:file.pathExtension,conformingTo:.data) { panel.allowedContentTypes = [type] }
        panel.isExtensionHidden = false
        // A sheet of the vault window, so it stays when another app comes to the front, and nothing under it can be clicked.
        panel.beginSheetModal(for:page) { answer in
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                chosen(answer == .OK ? panel.url : nil)
            }
        }
        return {
            if let question = panel.attachedSheet { panel.endSheet(question) }      // such as Replace?
            panel.cancel(nil)
            if let page = panel.sheetParent { page.endSheet(panel) }
            panel.orderOut(nil)
        }
    }
    private static var open: [URL:FileSave] = [:]
    // `done` is called once, whatever ends it. `began` is called when a place was chosen, and what it gives back when the copy
    // has ended. `late` gets the end of a copy that was being written when the sending ended.
    static func start(_ file: URL,note: String,over page: NSWindow?,began: @escaping @MainActor () -> (@MainActor () -> Void) = { {} },
                      late: @escaping @MainActor (SendEnd) -> Void = { _ in },done: @escaping @MainActor (SendEnd) -> Void) {
        // The sending may have ended since the button was drawn.
        guard open[file] == nil, FileManager.default.fileExists(atPath:file.path) else { done(.closed); return }
        let save = FileSave(file,began,late,done)
        open[file] = save
        let close = ask(file,note,page) { [weak save] in save?.chosen($0) }
        if save.over { close() } else if !save.copying { save.close = close }
    }
    // The app erases this file.
    static func erased(_ file: URL) { open[file]?.finish(.closed) }

    private let file: URL
    private let began: @MainActor () -> (@MainActor () -> Void), late: @MainActor (SendEnd) -> Void, done: @MainActor (SendEnd) -> Void
    private var close: (@MainActor () -> Void)?
    private var over = false, copying = false
    private var work: SafeCopy?
    private init(_ file: URL,_ began: @escaping @MainActor () -> (@MainActor () -> Void),_ late: @escaping @MainActor (SendEnd) -> Void,_ done: @escaping @MainActor (SendEnd) -> Void) {
        (self.file,self.began,self.late,self.done) = (file,began,late,done)
    }
    private func chosen(_ target: URL?) {
        guard !over, !copying else { return }
        close = nil         // the panel closed itself
        guard let target else { finish(.closed); return }
        // The panel keeps the ending, but a name can be typed that goes around it.
        guard target.pathExtension.lowercased() == file.pathExtension.lowercased() else {
            finish(.failed("The file was not saved. Its name must end in .\(file.pathExtension)."))
            return
        }
        copying = true
        let ended = began(), file = file, disk = SafeCopy.disk
        work = SafeCopy.start({ try disk.read(file) },to:target) { end,wrote in
            ended()
            if !self.over { self.finish(end) } else if wrote { self.late(end) }
        }
    }
    private func finish(_ end: SendEnd) {
        guard !over else { return }
        over = true
        work?.end()
        Self.open[file] = nil
        close?()
        close = nil
        done(end)
    }
}

extension Desk {
    // A sheet of the vault window. While it is open, and then while the copy is made for the page, Settings and the vault are in
    // use, and a click-away closes no page (AppModel.stepRuns). Once the page has closed or its 5 minutes are over, a copy that
    // is still being written is no step anymore: the vault may lock for want of use, and the copy goes on, as over any lock.
    // Quitting waits a moment for it (AppModel.copyBegins).
    func saveAsFile(_ file: URL,_ done: @escaping @MainActor (SendEnd) -> Void) {
        guard model.isOpen, !model.people.picking else { done(.closed); return }
        (model.people.picking,model.people.problem) = (true,nil)
        let asked = SystemPanel(model)
        FileSave.start(file,note:model.saveNote(file),over:window) { [model] in model.people.copying = true; return model.copyBegins() } late: { [model] end in
            // The page closed meanwhile, or its time was over. After a lock nobody is told: the file is there, or it is not.
            asked.answer(model) {
                if end == .saved { model.say("Saved as a file") }
                if case .failed(let why) = end { model.notice = Notice(title:"The file was not saved",text:why) }
            }
        } done: { [model] end in
            (model.people.picking,model.people.copying) = (false,false)
            done(end)
        }
    }
}
