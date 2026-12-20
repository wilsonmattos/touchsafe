import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The ways out, as large as every other button. Only these: the system's own menu would also offer the
// photo library. The picture goes out of memory, and TouchSafe writes no file unless somebody asks for one.
struct ShareWays: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let packet: Packet
    var body: some View {
        Panel(title:"Share the picture",text:packet.name) {
            VStack(spacing:10) {
                ForEach(Handover.ways,id:\.name.rawValue) { way in
                    if Handover.can(way.name,packet) {
                        BigButton(way.title,symbol:way.symbol) { model.sharing = nil; Handover.now.send(packet,by:way.name,from:desk.window) }
                    }
                }
                BigButton("Copy",symbol:"doc.on.doc") { model.sharing = nil; desk.copyPicture(packet) }
                BigButton("Save as a File",symbol:"folder") { model.sharing = nil; desk.saveFile(packet) }
                BigButton("Cancel",kind:.plain) { model.sharing = nil }
            }
        }
    }
}

// Keeps the picture only until the other app has it.
@MainActor final class Handover: NSObject, NSSharingServiceDelegate {
    static let now = Handover()
    static let ways: [(name: NSSharingService.Name,title: String,symbol: String)] = [
        (.sendViaAirDrop,"AirDrop","dot.radiowaves.left.and.right"),(.composeMessage,"Messages","message"),(.composeEmail,"Mail","envelope")]
    private var service: NSSharingService?
    private var finished: (@MainActor () -> Void)?         // for a file: its copy may go only once the other app has it
    private weak var window: NSWindow?
    static func can(_ name: NSSharingService.Name,_ packet: Packet) -> Bool { NSSharingService(named:name)?.canPerform(withItems:[packet.provider]) == true }
    func send(_ packet: Packet,by name: NSSharingService.Name,from window: NSWindow?) {
        guard let service = NSSharingService(named:name) else { return }
        service.delegate = self
        service.subject = packet.name
        self.service = service; self.window = window
        service.perform(withItems:[packet.provider])
    }
    func drop() { service = nil; let done = finished; finished = nil; done?() }
    // A file under its own name, from its decrypted copy.
    func send(_ file: OpenedFile,by name: NSSharingService.Name,from window: NSWindow?,done: @escaping @MainActor () -> Void) {
        guard let service = NSSharingService(named:name) else { done(); return }
        drop()
        service.delegate = self
        service.subject = file.name
        self.service = service; self.window = window; finished = done
        service.perform(withItems:[file.url])
    }
    func sharingService(_ service: NSSharingService,didShareItems items: [Any]) { drop() }
    func sharingService(_ service: NSSharingService,didFailToShareItems items: [Any],error: any Error) { drop() }
    func sharingService(_ service: NSSharingService,sourceWindowForShareItems items: [Any],sharingContentScope scope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
}

extension Desk {
    // Reaches nearby devices and is gone from the clipboard after 30 seconds, like a copied number.
    func copyPicture(_ packet: Packet) { model.copyPicture(packet.jpeg) }
    func saveFile(_ packet: Packet) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg]
        panel.nameFieldStringValue = packet.name+".jpg"
        panel.message = "The file is not locked. Anyone who can open it sees the picture."
        openPanel = panel
        panel.begin { [weak self] answer in
            MainActor.assumeIsolated {
                self?.openPanel = nil
                guard answer == .OK, let place = panel.url else { return }
                do { try packet.jpeg.write(to:place,options:.atomic); self?.model.say("Saved as a file") }
                catch { self?.model.notice = Notice(title:"The file was not saved",text:error.localizedDescription) }
            }
        }
    }
}
