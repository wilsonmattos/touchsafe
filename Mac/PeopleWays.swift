import AppKit
import SwiftUI

// The Mac part of sharing with a person: the ways out for a card or a sealed share. The iPhone and iPad hand the file to the
// system's share sheet (App/ShareOut.swift); here the ways are buttons, as large as every other one, and the last saves the file
// where the person likes. A way that was closed or canceled ends nothing here: the file and the buttons stay, for another way,
// until its 5 minutes are over. Two beside each other, as at the bottom of a page, or the last would lie below the 6 words
// and out of sight; one under the other with the largest text.
struct ShareOut: View {
    @Environment(Desk.self) private var desk
    @Environment(\.dynamicTypeSize) private var size
    let file: URL
    let done: @MainActor (_ end: SendEnd,_ closePanel: (@escaping @MainActor () -> Void) -> Void) -> Void
    var body: some View {
        let ways = SendOut.ways.filter { SendOut.can($0.name,file) }, across = size.isAccessibilitySize ? 1 : 2
        Grid(horizontalSpacing:10,verticalSpacing:10) {
            ForEach(Array(stride(from:0,through:ways.count,by:across)),id:\.self) { first in
                GridRow {
                    ForEach(Array(first...min(first+across-1,ways.count)),id:\.self) { n in
                        if n < ways.count { button(ways[n].name,ways[n].title,ways[n].symbol) }
                        else { BigButton(PeopleWords.saveAsFile,symbol:"square.and.arrow.down",kind:.plain) { desk.saveAsFile(file) { report($0) } } }
                    }
                }
            }
        }
        .padding(.top,8)
        .onDisappear { [model = desk.model] in SendOut.now.drop(file) { model.sendingOver(file) } }
    }
    private func button(_ name: NSSharingService.Name,_ title: String,_ symbol: String) -> some View {
        BigButton(title,symbol:symbol,kind:name == .sendViaAirDrop ? .main : .plain) { SendOut.now.send(file,by:name,from:desk.window) { report($0) } }
    }
    // The system closes its own panel when it reports.
    private func report(_ end: SendEnd) { if end != .closed { done(end) { $0() } } }
}

// Calls `done` once for each send: .sent, or .closed when it failed, was canceled or another way was chosen.
@MainActor final class SendOut: NSObject, NSSharingServiceDelegate {
    static let now = SendOut()
    static let ways: [(name: NSSharingService.Name,title: String,symbol: String)] = [
        (.sendViaAirDrop,"AirDrop","dot.radiowaves.left.and.right"),(.composeMessage,"Messages","message"),(.composeEmail,"Mail","envelope")]
    private var service: NSSharingService?, file: URL?, done: ((SendEnd) -> Void)?
    private weak var window: NSWindow?
    static func can(_ name: NSSharingService.Name,_ file: URL) -> Bool { HandOff.can(name,[file]) }
    func send(_ file: URL,by name: NSSharingService.Name,from window: NSWindow?,_ done: @escaping (SendEnd) -> Void) {
        guard let service = NSSharingService(named:name) else { return }
        end(.closed)
        service.delegate = self
        (self.service,self.file,self.window,self.done) = (service,file,window,done)
        HandOff.perform(service,name,[file])
    }
    // The page went away: a report that comes later changes nothing on it. A send still under way reports to `over` alone,
    // which erases a card that a click-away kept for Mail or Messages (AppModel.sendingOver).
    func drop(_ file: URL,over: @escaping @MainActor () -> Void) {
        guard self.file == file else { return }
        if service != nil { done = { _ in over() } } else { (self.file,done) = (nil,nil) }
    }
    private func end(_ how: SendEnd) { let done = done; (service,file,self.done) = (nil,nil,nil); done?(how) }
    func sharingService(_ service: NSSharingService,didShareItems items: [Any]) { end(.sent) }
    func sharingService(_ service: NSSharingService,didFailToShareItems items: [Any],error: any Error) { end(.closed) }
    func sharingService(_ service: NSSharingService,sourceWindowForShareItems items: [Any],sharingContentScope scope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
}

// A Mac has no camera for a code on another screen: a person is added there by their card and the 6 words, or by scanning
// this Mac's code with their iPhone.
struct PeopleCamera: View {
    static let exists = false
    var body: some View { EmptyView() }
}
