import AppKit
import QuickLookUI
import SwiftUI

// A file in Apple's viewer, in the whole window, from its decrypted copy in TouchSafe's own temporary folder. Closing,
// a lock or another file erases the copy (AppModel.opened). Nothing in it can be changed here.
struct DeskFileViewer: View {
    @Environment(AppModel.self) private var model
    let file: OpenedFile
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                TopButton("Close",symbol:"xmark",words:"Close",overPicture:true) { model.closeFile() }
                Text(file.name).font(.title3.weight(.semibold)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity)
                TopButton("Share File",symbol:"square.and.arrow.up",words:"Share",overPicture:true) {
                    let (photo,item) = (file.id,file.item)
                    model.closeFile()
                    Task { await model.share(photo,of:item) }
                }
            }
            .padding(.leading,84).padding(.trailing,16).padding(.vertical,10)
            FilePreview(url:file.url).frame(maxWidth:.infinity,maxHeight:.infinity).accessibilityLabel("File \(file.name)")
        }
        .background(Theme.night)
        .environment(\.colorScheme,.dark)
    }
}

private struct FilePreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame:.zero,style:.normal)!
        view.shouldCloseWithWindow = true
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView,context: Context) { if (view.previewItem as? NSURL) as URL? != url { view.previewItem = url as NSURL } }
    // Lets go of the file before its copy is erased. A view already taken out of its window, as when the window's content
    // goes at a lock, must not be closed: Quick Look stops the app then. It lets go when it goes.
    static func dismantleNSView(_ view: QLPreviewView,coordinator: ()) { if view.window != nil { view.close() } }
}

// A file on its way out, under its own name: the system's share menu, as for a picture, with Save as a File… after its ways. Copy
// is left out: a whole file would stay on the clipboard for good. The menu opens by itself. Under it, and for as long as another
// app takes the file, this question stays, because the decrypted copy in the temporary folder goes with it.
struct FileShareWays: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let file: OpenedFile
    @State private var saving = false          // the save panel has it now
    var body: some View {
        // Around the question, not on it: while it is hidden for the save panel, an app that takes the file still reports here.
        ZStack { if !saving { panel } }
            .opensMenu { if model.sharing == .file(file) { open() } }
            .onDisappear { SendOut.drop(file.url) {} }
    }
    private var panel: some View {
        Panel(title:"Share the file",text:file.name) {
            VStack(spacing:10) {
                BigButton(PeopleWords.chooseWay,symbol:"square.and.arrow.up") { open() }
                BigButton("Cancel",kind:.plain) { model.sharing = nil }
            }
        }
    }
    private func open() {
        let asked = SystemPanel(model)
        SendOut.open({ _ in [QuietFile(file.url)] },of:file.url,named:file.name,ways:[
            SendOut.Way(title:Desk.saveItem,symbol:"folder") { [desk] _ in saving = true; desk.saveFile(file) { saving = false } }],in:desk) { [model] _ in
                // Not when only the menu closed, and an app that was chosen before still takes the file.
                asked.answer(model) { if model.sharing == .file(file), !SendOut.isSending(file.url) { model.sharing = nil } }
            }
    }
}

extension Desk {
    // A plain copy where the person chooses. It is not locked, and the panel says so.
    // `stays`: the question stays, because an app that was chosen before still takes the file.
    func saveFile(_ file: OpenedFile,stays: @escaping @MainActor () -> Void = {}) {
        ask {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = file.name
            panel.message = "The file is not locked. Anyone who can open it sees what is in it."
            return panel
        } answered: { [weak self] place in
            guard let self else { return }
            // The question closes once the file was read, and the copy in the temporary folder goes with it.
            let close = { @MainActor [model] in
                guard model.sharing == .file(file) else { return }
                if SendOut.isSending(file.url) { stays() } else { model.sharing = nil }
            }
            guard let place else { close(); return }
            let disk = SafeCopy.disk
            copy({ try disk.read(file.url) },to:place,hasRead:close)
        }
    }
}
