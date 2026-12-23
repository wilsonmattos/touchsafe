import AppKit
import SwiftUI

// macOS's own share menu for one thing that leaves: a card or a sealed share (Mac/PeopleWays.swift), a picture from memory
// (Mac/ShareWays.swift) or a file (Mac/DeskFile.swift). It has every way that the system offers for it, also the photo library:
// the person chooses. After them come the app's own ways.

// The point the menu opens from: a plain view of the vault window itself. Kept in AppKit, because a view in the background of
// a SwiftUI page is gone once the page has changed, and then no menu opens. Made once for each window.
@MainActor enum MenuAnchor {
    private static let name = NSUserInterfaceItemIdentifier("TouchSafe.shareMenu")
    static func view(in window: NSWindow?) -> NSView? {
        guard let content = window?.contentView else { return nil }
        if let kept = content.subviews.first(where:{ $0.identifier == name }) { return kept }
        let up: CGFloat = 96
        let view = NSView(frame:NSRect(x:content.bounds.midX,y:content.isFlipped ? content.bounds.height-up : up,width:1,height:1))
        view.identifier = name
        view.autoresizingMask = [.minXMargin,.maxXMargin,content.isFlipped ? .minYMargin : .maxYMargin]
        content.addSubview(view)
        return view
    }
}

extension View {
    // Once, as soon as the vault is in view: under the cover no menu opens. Once for this view, so every request needs a view of
    // its own, with an id that no other request has: its number, or the file made for it.
    func opensMenu(_ open: @escaping @MainActor () -> Void) -> some View { modifier(OpensMenu(open:open)) }
}
private struct OpensMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let open: @MainActor () -> Void
    @State private var opened = false
    func body(content: Content) -> some View {
        content.onChange(of:model.showsCover,initial:true) { _,covered in
            guard !covered, !opened else { return }
            opened = true
            DispatchQueue.main.async(execute:open)           // the page is on the screen then
        }
    }
}

// One opening of the menu, and the one sending that is chosen in it. `done` is called once: .sent when the chosen way says so,
// .closed when nothing was chosen, the way failed or was canceled, or a newer sending of the same thing took its place. A way
// of the app's own says how it ended. A report that comes after the end changes nothing.
// The menu is use, like a file panel: nothing locks for want of use while it is open, and a click-away closes no page
// (AppModel.menuOpen). A lock, its page closing and the end of its file close it, and so do 5 minutes, because macOS might not
// say that it has gone. A sending that has begun goes on over a lock: the person asked for it, and it needs what it was given.
@MainActor final class SendOut: NSObject, @preconcurrency NSSharingServicePickerDelegate, @preconcurrency NSSharingServiceDelegate {
    // A way of the app's own. It gets no delegate, because macOS calls it shared as soon as it was chosen.
    struct Way { let title: String, symbol: String, run: @MainActor (_ end: @escaping @MainActor (SendEnd) -> Void) -> Void }
    // Read on the thread of the app that gets a picture: false once the menu was closed without a choice.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var shut = false
        var isOpen: Bool { lock.withLock { !shut } }
        func end() { lock.withLock { shut = true } }
    }
    private static var menu: SendOut?                       // the open one
    private static var sending: [AnyHashable:SendOut] = [:] // by what is sent: its file, or the picture
    static var life = AppModel.shareLife                    // tests set less

    // `items`: what is handed over. `may`: whether it still may be.
    static func open(_ items: (_ may: @escaping @Sendable () -> Bool) -> [Any],of key: AnyHashable,named name: String,ways: [Way],in desk: Desk,
                     done: @escaping @MainActor (SendEnd) -> Void) {
        menu?.shut()
        guard desk.model.isOpen, !desk.model.showsCover, let view = MenuAnchor.view(in:desk.window) else { done(.closed); return }
        let out = SendOut(key,name,ways,desk,done), gate = out.gate
        menu = out
        desk.model.menuOpen = true
        let close = HandOff.menu(items { gate.isOpen },out,view)
        if menu === out { out.close = close }               // else it has gone already
        Task { [weak out] in try? await Task.sleep(for:life); out?.shut() }
    }
    // Another app is taking it now.
    static func isSending(_ key: AnyHashable) -> Bool { sending[key] != nil }
    // A lock, whatever its reason.
    static func lock() { menu?.shut() }
    // The app erased this file.
    static func erased(_ file: URL) { if menu?.key == AnyHashable(file) { menu?.shut() } }
    // The page of it went away. What is still being sent reports to `over` alone, which erases a card that a click-away kept for
    // Mail or Messages (AppModel.sendingOver). With nothing under way it is over now.
    static func drop(_ key: AnyHashable,over: @escaping @MainActor () -> Void) {
        if menu?.key == key { menu?.shut() }
        if let out = sending[key] { out.done = { _ in over() } } else { over() }
    }

    private let key: AnyHashable, name: String, model: AppModel, asked: SystemPanel, gate = Gate()
    private weak var window: NSWindow?
    private var done: @MainActor (SendEnd) -> Void
    private var close: (@MainActor () -> Void)?, over = false
    private var service: NSSharingService?                  // the way of the system that was chosen
    private var own: [(service: NSSharingService,way: Way)] = []
    private var keep: SendOut?                              // from the choice of a way of its own until that begins
    private init(_ key: AnyHashable,_ name: String,_ ways: [Way],_ desk: Desk,_ done: @escaping @MainActor (SendEnd) -> Void) {
        (self.key,self.name,self.done) = (key,name,done)
        (model,window,asked) = (desk.model,desk.window,SystemPanel(desk.model))
        super.init()
        own = ways.map { way in
            (NSSharingService(title:way.title,image:NSImage(systemSymbolName:way.symbol,accessibilityDescription:nil) ?? NSImage(),alternateImage:nil) { [weak self] in
                MainActor.assumeIsolated { self?.begin(way) }
            },way)
        }
    }
    private func finish(_ end: SendEnd) {
        guard !over else { return }
        over = true
        own = []; keep = nil
        if Self.sending[key] === self { Self.sending[key] = nil }
        done(end)
    }
    private func menuGone() {
        guard Self.menu === self else { return }
        Self.menu = nil; close = nil
        model.menuOpen = false
    }
    // Closed from outside. A choice that macOS still lets through then gets nothing.
    private func shut() {
        guard Self.menu === self else { return }
        let close = close
        gate.end()
        menuGone()
        finish(.closed)
        close?()
    }
    private func begin(_ way: Way) {
        // Once the menu has gone: a panel under it would not open.
        DispatchQueue.main.async { [self] in
            keep = nil
            guard !over else { return }
            if !asked.answer(model,{ way.run { self.finish($0) } }) { finish(.closed) }
        }
    }

    // The system's ways first. Its own Copy, if it brings one, is left out: that would stay on the clipboard for good.
    func sharingServicePicker(_ picker: NSSharingServicePicker,sharingServicesForItems items: [Any],proposedSharingServices proposed: [NSSharingService]) -> [NSSharingService] {
        proposed.filter { !Self.copies.contains($0.title) }+own.map(\.service)
    }
    static let copies: Set<String> = ["Copy","Copy Link"]
    func sharingServicePicker(_ picker: NSSharingServicePicker,delegateFor service: NSSharingService) -> (any NSSharingServiceDelegate)? {
        if own.contains(where:{ $0.service === service }) { return nil }
        service.subject = name
        return self
    }
    func sharingServicePicker(_ picker: NSSharingServicePicker,didChoose service: NSSharingService?) {
        guard !over else { return }
        menuGone()
        // A file may have gone while the menu was open: then nothing is sent, whatever the chosen way says.
        let gone = (key.base as? URL).map { !FileManager.default.fileExists(atPath:$0.path) } ?? false
        guard let service, !gone else { gate.end(); finish(.closed); return }
        if own.contains(where:{ $0.service === service }) { keep = self; return }
        let earlier = Self.sending[key]
        (Self.sending[key],self.service) = (self,service)
        earlier?.finish(.closed)
    }
    func sharingService(_ service: NSSharingService,didShareItems items: [Any]) { if service === self.service { finish(.sent) } }
    func sharingService(_ service: NSSharingService,didFailToShareItems items: [Any],error: any Error) { if service === self.service { finish(.closed) } }
    func sharingService(_ service: NSSharingService,sourceWindowForShareItems items: [Any],sharingContentScope scope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
}
