import AppKit
import SwiftUI

// The Mac part of sharing with a person: the system's share menu with the one sealed file, and the app's own Save as File… after
// its ways. The iPhone and iPad hand the file to the system's share sheet (App/ShareOut.swift). The menu opens by itself once
// the file is there, and again with the button. Closed without a choice, or after a way that was canceled, the file stays for
// another try until its 5 minutes are over. See Mac/SendOut.swift.
struct ShareOut: View {
    @Environment(Desk.self) private var desk
    let file: URL
    let done: @MainActor (_ end: SendEnd,_ closePanel: (@escaping @MainActor () -> Void) -> Void) -> Void
    var body: some View {
        BigButton(PeopleWords.chooseWay,symbol:"square.and.arrow.up",busy:desk.model.people.copying) { open() }
            .padding(.top,8)
            .opensMenu { if desk.model.people.outgoing == file || desk.model.people.cardFile == file { open() } }
            .onDisappear { [model = desk.model] in SendOut.drop(file) { model.sendingOver(file) } }
            .id(file)
    }
    private func open() {
        SendOut.open({ _ in [QuietFile(file)] },of:file,named:file.deletingPathExtension().lastPathComponent,ways:[
            SendOut.Way(title:PeopleWords.saveAsFile,symbol:"square.and.arrow.down") { [desk] end in desk.saveAsFile(file,end) }],in:desk) { report($0) }
    }
    // The system closes its own panel when it reports.
    private func report(_ end: SendEnd) { if end != .closed { done(end) { $0() } } }
}

// A Mac has no camera for a code on another screen: a person is added there by their card and the 6 words, or by scanning
// this Mac's code with their iPhone.
struct PeopleCamera: View {
    static let exists = false
    var body: some View { EmptyView() }
}
