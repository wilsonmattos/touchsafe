import AppKit
import SwiftUI

// The Mac part of Share Entry: the ways out for the sealed file, and the iPhone's camera for the code on the other
// screen. The iPhone and iPad have theirs in App/EntryHandover.swift.

// AirDrop is the way that is meant. Without the code the file opens nowhere, so the others may stay.
struct EntryHandover: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let file: URL
    var body: some View {
        VStack(spacing:10) {
            ForEach(EntryHandoff.ways,id:\.name.rawValue) { way in
                if EntryHandoff.can(way.name,file) {
                    BigButton(way.title,symbol:way.symbol,kind:way.name == .sendViaAirDrop ? .main : .plain) {
                        EntryHandoff.now.send(file,by:way.name,from:desk.window) { model.entryPanelEnded($0) { $0() } }       // the system closes its own panel when it reports
                    }
                }
            }
            Label("The file is locked. Without the code it opens nowhere, also when it goes another way.",systemImage:"lock")
                .font(.body).foregroundStyle(Theme.ink).frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
        }
    }
}

@MainActor final class EntryHandoff: NSObject, NSSharingServiceDelegate {
    static let now = EntryHandoff()
    static let ways: [(name: NSSharingService.Name,title: String,symbol: String)] = [
        (.sendViaAirDrop,"AirDrop","dot.radiowaves.left.and.right"),(.composeMessage,"Messages","message"),(.composeEmail,"Mail","envelope")]
    private var service: NSSharingService?, done: ((Bool) -> Void)?
    private weak var window: NSWindow?
    static func can(_ name: NSSharingService.Name,_ file: URL) -> Bool { NSSharingService(named:name)?.canPerform(withItems:[file]) == true }
    func send(_ file: URL,by name: NSSharingService.Name,from window: NSWindow?,_ done: @escaping (Bool) -> Void) {
        guard let service = NSSharingService(named:name) else { return }
        service.delegate = self
        (self.service,self.window,self.done) = (service,window,done)
        service.perform(withItems:[file])
    }
    private func end(_ sent: Bool) { let done = done; (service,self.done) = (nil,nil); done?(sent) }
    func sharingService(_ service: NSSharingService,didShareItems items: [Any]) { end(true) }
    func sharingService(_ service: NSSharingService,didFailToShareItems items: [Any],error: any Error) { end(false) }
    func sharingService(_ service: NSSharingService,sourceWindowForShareItems items: [Any],sharingContentScope scope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
}

// A Mac reads the code from a picture: taken by a nearby iPhone, dropped onto the window or pasted.
struct EntryCamera: View {
    @Environment(Desk.self) private var desk
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Take a picture of the code with your iPhone. It comes straight into TouchSafe and is not kept.").font(.title3).foregroundStyle(Theme.ink)
                .fixedSize(horizontal:false,vertical:true)
            BigButton("Use iPhone Camera",symbol:"iphone") { desk.chooseCamera() }
            Text("A picture of the code can also be dropped onto this window or pasted.").font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
        }
    }
}
