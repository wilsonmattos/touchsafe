import AppKit
import Foundation
import UniformTypeIdentifiers

// Where pictures and files come from at a desk. They are read by App/Incoming.swift, in memory only.
extension Desk {
    func chooseFile() {
        guard let place = usualPlace else { return }
        ask {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.item]
            panel.message = "Choose a picture of the item, or any file up to 50 MB."
            panel.prompt = "Choose"
            return panel
        } answered: { [weak self] file in
            guard let self, let file else { return }
            bring(to:place,askedIn:SystemPanel(model),.file) { try Incoming.any(file) }
        }
    }
    func pastePicture() {
        guard let target = usualTarget, let stage = window?.contentView as? Stage else { return }
        if !stage.take(.general,target), model.notice == nil { model.notice = Notice(title:"There is no picture or file on the clipboard",text:"Copy one in another app or in the Finder, then choose Paste again.") }
    }
    // macOS puts the nearby devices in place of this one item. Without any, its own words stay.
    func chooseCamera() {
        guard usualTarget != nil, let window = window, let stage = window.contentView as? Stage else { return }
        let menu = NSMenu()
        menu.addItem(Self.cameraItem())
        window.makeFirstResponder(stage)        // the picture is handed to whoever has the keys
        menu.popUp(positioning:nil,at:stage.convert(window.mouseLocationOutsideOfEventStream,from:nil),in:stage)
    }
    static func cameraItem() -> NSMenuItem {
        let item = NSMenuItem(title:"No iPhone or iPad is near",action:nil,keyEquivalent:"")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        item.isEnabled = false
        return item
    }

    // What was asked for and comes later, from a nearby iPhone or the panel for a file. Meanwhile the person can have gone on: it
    // goes where it was asked for, or nowhere, and then the page says so.
    struct Place { let target: Target, form: UUID? }
    var usualPlace: Place? { usualTarget.map { Place(target:$0,form:model.form?.id) } }
    enum Late { case picture, file }
    func bring(to place: Place?,askedIn asked: SystemPanel,_ what: Late,_ read: @escaping @Sendable () async throws -> Arriving) {
        guard asked.answer(model,{}) else { drop(what,locked:true); return }
        guard let form = place.flatMap(form) else { drop(what); return }
        Task {
            // One after the other: a picture that is read or cut goes first.
            while model.form === form, form.busy || form.cutting != nil, asked.answer(model,{}) { try? await Task.sleep(for:.milliseconds(50)) }
            guard asked.answer(model,{}) else { drop(what,locked:true); return }
            guard model.form === form else { drop(what); return }
            await take(into:form,read)
        }
    }
    // The form it was asked for in, or the one of its item, opened when nothing else is. Another app may be in front.
    private func form(for place: Place) -> CardForm? {
        let free = model.form == nil && [.nothing,.notice].contains(behindCover)
        switch place.target {
        case .form: return model.form.flatMap { $0.id == place.form ? $0 : nil }
        case .item(let id):
            if free, model.items.contains(where:{ $0.id == id }) { model.path = [id]; model.edit(id) }
            return model.form.flatMap { !$0.isNew && $0.item.id == id ? $0 : nil }
        case .new:
            guard free else { return nil }
            model.add(nil)
            return model.form
        }
    }
    private func drop(_ what: Late,locked: Bool = false) {
        let (name,again) = what == .picture ? ("picture","take the picture") : ("file","choose the file")
        dropped = Notice(title:"The \(name) was not added",text:locked ? "TouchSafe locked before it came. Please \(again) again." : "What it was for is not open anymore. Open it and \(again) again.")
        tellDropped()
    }
    // Not over the lock screen: there it waits for the unlock, see Stage.show.
    func tellDropped() {
        guard let words = dropped, !model.showsCover else { return }
        dropped = nil
        model.notice = words
    }
}

// Which request a picture from a nearby iPhone answers. macOS puts its own items in place of ours and says nothing about it, but it
// runs a request from the choice to the end inside that one menu command, for minutes if need be, while the window goes on: the
// picture is handed over before the command ends, and of two that wait the newer one ends first (SidecarServiceAction in SidecarUI,
// read on macOS 27.3). So the newest command that still runs is the one, and what was open when it was chosen says where it goes.
@MainActor final class CameraAsks: NSObject {
    struct Ask { let item: NSMenuItem, asked: SystemPanel, place: Desk.Place?; var answered = false }
    private weak var desk: Desk?
    private var running: [Ask] = []
    // Should another macOS hand it over after the command: only when a single request ended without a picture, or it could be
    // the wrong one. Two are enough to know that.
    private var ended: [Ask] = []
    var waits: Bool { !running.isEmpty }

    init(_ desk: Desk) {
        self.desk = desk
        super.init()
        NotificationCenter.default.addObserver(self,selector:#selector(begins(_:)),name:NSMenu.willSendActionNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(ends(_:)),name:NSMenu.didSendActionNotification,object:nil)
    }
    // Every command counts, so nothing depends on how macOS builds its items.
    @objc private func begins(_ note: Notification) {
        guard let desk, let item = note.userInfo?["MenuItem"] as? NSMenuItem else { return }
        running.append(Ask(item:item,asked:SystemPanel(desk.model),place:desk.usualPlace))
        // macOS asks whoever has the keys now for a taker when the picture is here. A field can be gone by then.
        if Self.isCamera(item), let window = desk.window { window.makeFirstResponder(window.contentView) }
    }
    @objc private func ends(_ note: Notification) {
        guard let item = note.userInfo?["MenuItem"] as? NSMenuItem, let i = running.lastIndex(where:{ $0.item === item }) else { return }
        let ask = running.remove(at:i)
        if !ask.answered, Self.isCamera(item) { ended = ended.suffix(1)+[ask] }
    }
    private static func isCamera(_ item: NSMenuItem) -> Bool {
        sequence(first:item,next:\.parent).contains { $0.identifier == NSMenuItem.importFromDeviceIdentifier }
    }
    // A picture is here.
    func answered() -> Ask? {
        if let i = running.indices.last { running[i].answered = true; return running[i] }
        defer { ended = [] }
        return ended.count == 1 ? ended[0] : nil
    }
}
