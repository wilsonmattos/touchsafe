import AppKit
import Foundation
import UniformTypeIdentifiers

// Where pictures and files come from at a desk. They are read by App/Incoming.swift, in memory only.
extension Desk {
    func chooseFile() {
        guard let target = usualTarget else { return }
        ask {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.item]
            panel.message = "Choose a picture of the item, or any file up to 50 MB."
            panel.prompt = "Choose"
            return panel
        } answered: { [weak self] file in
            if let file { Task { await self?.take(target) { try Incoming.any(file) } } }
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
        menu.delegate = cameraMenu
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
}

// The File menu, and the one of Use iPhone Camera: each time one of them opens, a nearby iPhone is offered.
// The limit: a picture that was asked for before a lock still comes in when one of these menus was opened again after the unlock,
// for whatever reason. macOS puts its own items in place of ours and says neither which one was chosen nor which request a
// picture answers. Counting only a menu whose camera item was highlighted would depend on macOS telling that for the keyboard
// and for VoiceOver too, which only a real menu can show, and where it did not, a picture that was asked for would be lost.
@MainActor final class CameraMenu: NSObject, NSMenuDelegate {
    private weak var desk: Desk?
    init(_ desk: Desk) { self.desk = desk }
    func menuWillOpen(_ menu: NSMenu) { if let desk, desk.model.isOpen { desk.camera = SystemPanel(desk.model) } }
}
