import AppKit
import Foundation
import UniformTypeIdentifiers

// Where pictures and files come from at a desk. They are read by App/Incoming.swift, in memory only.
extension Desk {
    func chooseFile() {
        guard let target = usualTarget else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.item]
        panel.message = "Choose a picture of the item, or any file up to 50 MB."
        panel.prompt = "Choose"
        openPanel = panel
        panel.begin { [weak self] answer in
            MainActor.assumeIsolated {
                self?.openPanel = nil
                guard answer == .OK, let file = panel.url else { return }
                Task { await self?.take(target) { try Incoming.any(file) } }
            }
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
}
