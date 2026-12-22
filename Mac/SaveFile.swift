import AppKit
import UniformTypeIdentifiers

// Save as File…, the fourth way to send a card or a sealed share (Mac/PeopleWays.swift): a copy in a folder the person chooses.

// One save, from the panel to the copy. It is over when the copy was made, when the panel was canceled, and when the file on
// its way out is erased (its 5 minutes, its page closing, the lock and with it sleep; AppModel.erase). The panel then closes,
// and an answer that still comes from it writes nothing. The app never touches the copy again.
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
    // `done` is called once, whatever ends it.
    static func start(_ file: URL,note: String,over page: NSWindow?,done: @escaping @MainActor (SendEnd) -> Void) {
        // The sending may have ended since the button was drawn.
        guard open[file] == nil, FileManager.default.fileExists(atPath:file.path) else { done(.closed); return }
        let save = FileSave(file,done)
        open[file] = save
        let close = ask(file,note,page) { [weak save] in save?.chosen($0) }
        if save.over { close() } else { save.close = close }
    }
    // The app erases this file.
    static func erased(_ file: URL) { open[file]?.finish(.closed) }

    private let file: URL
    private let done: @MainActor (SendEnd) -> Void
    private var close: (@MainActor () -> Void)?
    private var over = false
    private init(_ file: URL,_ done: @escaping @MainActor (SendEnd) -> Void) { (self.file,self.done) = (file,done) }
    private func chosen(_ target: URL?) {
        guard !over else { return }
        close = nil         // the panel closed itself
        finish(target.map { Self.copy(file,to:$0) } ?? .closed)
    }
    private func finish(_ end: SendEnd) {
        guard !over else { return }
        over = true
        Self.open[file] = nil
        close?()
        close = nil
        done(end)
    }
    // Byte for byte, then read back. In one step, so a file being replaced (the panel asked) stays whole if this fails.
    static func copy(_ file: URL,to target: URL) -> SendEnd {
        guard target.pathExtension.lowercased() == file.pathExtension.lowercased() else {
            return .failed("The file was not saved. Its name must end in .\(file.pathExtension).")
        }
        do {
            let data = try Data(contentsOf:file)
            try data.write(to:target,options:.atomic)
            guard try Data(contentsOf:target) == data else { return .failed("The file was not saved correctly. Save it again.") }
            return .saved
        } catch { return .failed("The file was not saved. \(error.localizedDescription)") }
    }
}

extension Desk {
    // A sheet of the vault window. While it is open Settings and the vault are in use, and a click-away closes no page
    // (AppModel.stepRuns).
    func saveAsFile(_ file: URL,_ done: @escaping @MainActor (SendEnd) -> Void) {
        guard model.isOpen, !model.people.picking else { return }
        (model.people.picking,model.people.problem) = (true,nil)
        FileSave.start(file,note:model.saveNote(file),over:window) { [model] end in
            model.people.picking = false
            done(end)
        }
    }
}
