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

// The ways out for a file, as for a picture: AirDrop, Messages and Mail get it under its own name, and Save as a File
// puts a copy where the person chooses. Copy is left out: a whole file would stay on the clipboard for good.
struct FileShareWays: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let file: OpenedFile
    @State private var handing = false         // the other app or the save panel has it now
    var body: some View {
        if !handing { panel }
    }
    private var panel: some View {
        Panel(title:"Share the file",text:file.name) {
            VStack(spacing:10) {
                ForEach(Handover.ways,id:\.name.rawValue) { way in
                    if NSSharingService(named:way.name)?.canPerform(withItems:[file.url]) == true {
                        BigButton(way.title,symbol:way.symbol) { handing = true; Handover.now.send(file,by:way.name,from:desk.window) { model.sharing = nil } }
                    }
                }
                BigButton("Save as a File",symbol:"folder") { handing = true; desk.saveFile(file) }
                BigButton("Cancel",kind:.plain) { model.sharing = nil }
            }
        }
    }
}

extension Desk {
    // A plain copy where the person chooses. It is not locked, and the panel says so.
    func saveFile(_ file: OpenedFile) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        panel.message = "The file is not locked. Anyone who can open it sees what is in it."
        openPanel = panel
        panel.begin { [weak self] answer in
            MainActor.assumeIsolated {
                self?.openPanel = nil
                defer { self?.model.sharing = nil }         // and the copy in the temporary folder goes
                guard answer == .OK, let place = panel.url else { return }
                do {
                    if FileManager.default.fileExists(atPath:place.path) { _ = try FileManager.default.replaceItemAt(place,withItemAt:Self.copied(file)) }
                    else { try FileManager.default.copyItem(at:file.url,to:place) }
                    self?.model.say("Saved as a file")
                } catch { self?.model.notice = Notice(title:"The file was not saved",text:error.localizedDescription) }
            }
        }
    }
    // A second copy beside the first, because replacing takes the one it is given away.
    private static func copied(_ file: OpenedFile) throws -> URL {
        let spare = file.folder.appendingPathComponent("spare",isDirectory:true)
        try FileManager.default.createDirectory(at:spare,withIntermediateDirectories:true)
        let url = spare.appendingPathComponent(file.name)
        try FileManager.default.copyItem(at:file.url,to:url)
        return url
    }
}
