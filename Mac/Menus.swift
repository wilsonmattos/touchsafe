import AppKit

// The menus. Every command is here with its key, so that everything can be done without the pointer.
@MainActor final class Menus: NSObject, NSMenuItemValidation {
    private let desk: Desk
    private var model: AppModel { desk.model }
    var open: () -> Void = {}           // shows the window again
    init(_ desk: Desk) { self.desk = desk }

    func bar() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String,_ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title:title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title:title,action:nil,keyEquivalent:"")
            holder.submenu = menu
            bar.addItem(holder)
            return menu
        }
        func mine(_ title: String,_ action: Selector,_ key: String = "",_ with: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title:title,action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask = with; item.target = self
            return item
        }
        func theirs(_ title: String,_ action: Selector,_ key: String = "",_ with: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title:title,action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask = with
            return item
        }
        let line = NSMenuItem.separator
        // Only a released copy has an updater, see Updates.
        let update = Updates.updater == nil ? [] : [mine(Updates.title(nil),#selector(checkForUpdates))]
        _ = menu("TouchSafe",[mine("About TouchSafe",#selector(about))]+update+[line(),
            mine("Settings\u{2026}",#selector(settings),","),line(),
            mine("Lock TouchSafe",#selector(lock),"l"),line(),
            theirs("Hide TouchSafe",#selector(NSApplication.hide(_:)),"h"),theirs("Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h",[.command,.option]),
            theirs("Show All",#selector(NSApplication.unhideAllApplications(_:))),line(),theirs("Quit TouchSafe",#selector(NSApplication.terminate(_:)),"q")])
        let file = menu("File",[mine("Add\u{2026}",#selector(add),"n"),mine("Edit\u{2026}",#selector(edit),"e"),mine("Save",#selector(save),"s"),line(),
            mine("Picture or File\u{2026}",#selector(chooseFile),"o"),Desk.cameraItem(),mine("Share\u{2026}",#selector(share),"s",[.command,.shift]),line(),
            mine("Delete\u{2026}",#selector(delete),"\u{8}"),line(),theirs("Close Window",#selector(NSWindow.performClose(_:)),"w")])
        file.delegate = desk.cameraMenu
        _ = menu("Edit",[theirs("Undo",Selector(("undo:")),"z"),theirs("Redo",Selector(("redo:")),"z",[.command,.shift]),line(),
            theirs("Cut",#selector(NSText.cut(_:)),"x"),mine("Copy",#selector(copyIt),"c"),mine("Copy Security Code",#selector(copyCode),"c",[.command,.option]),
            mine("Paste",#selector(paste),"v"),theirs("Select All",#selector(NSText.selectAll(_:)),"a"),line(),mine("Find",#selector(find),"f")])
        _ = menu("View",[mine("Show Number",#selector(show),"r"),line(),mine("Larger Text",#selector(larger),"+"),mine("Smaller Text",#selector(smaller),"-"),mine("Standard Text",#selector(standard),"0"),line(),
            theirs("Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control])])
        NSApp.windowsMenu = menu("Window",[theirs("Minimize",#selector(NSWindow.performMiniaturize(_:)),"m"),theirs("Zoom",#selector(NSWindow.performZoom(_:))),line(),mine("TouchSafe",#selector(openWindow),"1")])
        return bar
    }
    // The text that somebody is in, when the command belongs there.
    private var text: NSTextView? { desk.window?.firstResponder as? NSTextView }
    private var selected: Bool { (text?.selectedRange().length ?? 0) > 0 }
    private var pastesText: Bool { text?.isEditable == true && NSPasteboard.general.availableType(from:[.string]) != nil }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let front = desk.front, current = desk.current
        switch item.action {
        case #selector(openWindow), #selector(about): return true
        // With a form or a question open, the answer comes once that is closed.
        case #selector(checkForUpdates): item.title = Updates.title(Updates.updater?.found); return Updates.updater != nil
        case #selector(settings): return front == .nothing
        case #selector(lock): return model.isOpen
        case #selector(add), #selector(find): return front == .nothing
        case #selector(edit): return front == .nothing && current != nil
        case #selector(delete): return front == .nothing && current != nil && !(text != nil && !desk.query.isEmpty)
        case #selector(save): return front == .form && model.form.map { !$0.busy && !$0.picksKind && $0.cutting == nil && $0.checking == nil && !$0.waitsToSave } == true
        case #selector(chooseFile): return desk.usualTarget != nil
        case #selector(share): return front == .viewer && model.viewing != nil || front == .nothing && current?.photos.contains(where:{ !$0.newer }) == true
        case #selector(copyIt):
            let name = desk.copies.flatMap { field in current?.title(field) }
            item.title = selected ? "Copy" : name.map { "Copy \($0)" } ?? "Copy"
            return selected || name != nil
        case #selector(copyCode): return front == .nothing && current?[.code].isEmpty == false
        case #selector(paste): item.title = pastesText ? "Paste" : "Paste Picture"; return pastesText || desk.usualTarget != nil
        case #selector(show):
            item.title = model.uncovered == nil ? "Show Number" : "Cover Number"
            return front == .nothing && current?.lines.contains { $0.field.isSecret && !$0.field.isProtected } == true
        case #selector(larger): return TextSize.now.step < TextSize.steps.count-1
        case #selector(smaller): return TextSize.now.step > 0
        default: return true
        }
    }
    @objc func openWindow() { open() }
    // The standard panel, with the version and the build number on one line: "Version 1.5.0 (2026121902)".
    // It opens under the menu bar of the vault window's screen, and stays where it is while it is open.
    @objc func about() {
        if let window = desk.window, window.isVisible { WindowPlace.ask(from:window) } else { WindowPlace.ask(NSApp.currentEvent) }
        let there = NSApp.windows.filter(\.isVisible)
        NSApp.orderFrontStandardAboutPanel(options:[.applicationVersion:AppVersion.shown,.version:""])
        for panel in NSApp.windows where panel.isVisible && !there.contains(panel) { WindowPlace.open(panel,panel.frame.size) }
    }
    @objc func checkForUpdates() { Updates.updater?.check() }
    @objc func settings() { if desk.front == .nothing { model.settings = true } }
    @objc func lock() { model.lock() }
    @objc func add() { if desk.front == .nothing { model.add(nil) } }
    @objc func edit() { if desk.front == .nothing, let item = desk.current { model.edit(item.id) } }
    @objc func save() { if desk.front == .form, let form = model.form, !form.picksKind, form.cutting == nil, form.checking == nil { desk.window?.makeFirstResponder(nil); Task { await model.save(form) } } }
    @objc func delete() { if desk.front == .nothing, let item = desk.current { model.askDelete(item) } }
    @objc func chooseFile() { desk.chooseFile() }
    @objc func share() {
        if let viewing = model.viewing { Task { await model.share(viewing.photo,of:viewing.item) } }
        else if desk.front == .nothing, let item = desk.current { Task { await model.share(item) } }
    }
    @objc func copyIt() { if selected { text?.copy(nil) } else { desk.copy() } }
    @objc func copyCode() { desk.copyCode() }
    @objc func paste() { if pastesText { text?.pasteAsPlainText(nil) } else { desk.pastePicture() } }
    @objc func find() { desk.find() }
    @objc func show() { if let item = desk.current { model.toggleCover(item.id) } }
    @objc func larger() { TextSize.now.set(TextSize.now.step+1) }
    @objc func smaller() { TextSize.now.set(TextSize.now.step-1) }
    @objc func standard() { TextSize.now.set(1) }
}
