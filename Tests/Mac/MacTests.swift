import AppKit
import SwiftUI
import UniformTypeIdentifiers

// A picture that is being dragged, without a pointer. Nobody but this test sees its board.
private final class Drag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingLocation = NSPoint.zero
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to point: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions,for view: NSView?,classes: [AnyClass],searchOptions: [NSPasteboard.ReadingOptionKey:Any],using block: @escaping (NSDraggingItem,Int,UnsafeMutablePointer<ObjCBool>) -> Void) {}
    deinit { draggingPasteboard.releaseGlobally() }
}

enum MacTests { @MainActor static func run() async {
    let return_: UInt16 = 36, down: UInt16 = 125, escape: UInt16 = 53

    await test("T-162 typing filters the list and Return opens the first item") {
        let o = await Offscreen(); defer { o.close() }
        let all = o.desk.found.count
        o.window.makeFirstResponder(nil)                // as after a click on a page
        for letter in "ri" { o.key(String(letter)) }
        await o.settle()
        try expect(o.desk.query == "ri","the search says \(o.desk.query)")
        let found = o.desk.found
        try expect(!found.isEmpty && found.count < all && found.allSatisfy { $0.matches("ri") },"\(found.count) of \(all) are left")
        o.key("\r",return_)                             // makes a pill of the text, and leaves the list as it is
        try expect(o.desk.search.pills == ["ri"] && o.desk.query.isEmpty && o.desk.found == found && o.model.path.isEmpty,"Return did not make a pill: \(o.desk.search.pills)")
        o.key("\r",return_)
        try expect(o.model.path == [found[0].id],"the first one did not open")
        o.key("\u{F701}",down)
        if found.count > 1 { try expect(o.model.path == [found[1].id],"the arrow did not go on") }
        o.key("\u{1B}",escape)
        try expect(o.desk.search.isEmpty && !o.model.path.isEmpty,"Escape clears the search first")
        o.key("\u{1B}",escape)
        try expect(o.model.path.isEmpty,"and then closes the item")
    }
    await test("T-53 on the Mac a comma and Return make pills, any pill fits, Delete takes the last off and Escape takes all off") {
        let o = await Offscreen(); defer { o.close() }
        let all = o.desk.found
        o.window.makeFirstResponder(nil)
        for letter in "harbor," { o.key(String(letter)) }
        await o.settle()
        try expect(o.desk.search.pills == ["harbor"] && o.desk.query.isEmpty,"the comma made no pill: \(o.desk.search.pills) \(o.desk.query)")
        for letter in "juniper" { o.key(String(letter)) }
        await o.settle()
        let either = Set(all.filter { $0.matches("harbor") || $0.matches("juniper") }.map(\.id)), found = o.desk.found
        try expect(Set(found.map(\.id)) == either && found.count > all.filter { $0.matches("harbor") }.count && found.count < all.count,"pill and text: \(found.map(\.shownTitle))")
        o.key("\r",return_)
        try expect(o.desk.search.pills == ["harbor","juniper"] && o.desk.found == found && o.model.path.isEmpty,"Return: \(o.desk.search.pills)")
        o.key("\u{7F}",51)
        try expect(o.desk.search.pills == ["harbor"],"Delete on an empty field leaves \(o.desk.search.pills)")
        o.key("\u{1B}",escape)
        try expect(o.desk.search.isEmpty && o.desk.found == all,"Escape leaves \(o.desk.search.pills)")
    }
    await test("T-162 the commands of the menu have their keys, and Copy takes the number") {
        let o = await Offscreen(); defer { o.close() }
        let menus = Menus(o.desk), bar = menus.bar()
        var keys: [String:String] = [:]
        for item in bar.items.flatMap({ $0.submenu?.items ?? [] }) where !item.keyEquivalent.isEmpty {
            let key = "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)"
            try expect(keys[key] == nil,"\(item.title) and \(keys[key] ?? "") have the same key")
            keys[key] = item.title
        }
        for (key,title) in [("n","Add\u{2026}"),("c","Copy"),("f","Find")] { try expect(keys["\(NSEvent.ModifierFlags.command.rawValue) \(key)"] == title,"Command-\(key) is not \(title)") }
        let card = o.model.items.first { $0.kind == .card }!
        o.model.path = [card.id]
        menus.copyIt()
        try expect(o.copied == [card.clipboard(.number)],"not the number")
        try expect(o.model.uncovered == nil,"copying must not show it")
        menus.add()
        try expect(o.model.form != nil,"Add did not open the form")
        menus.copyIt()
        try expect(o.copied.count == 1,"nothing is copied from behind a form")
    }
    await test("T-161 a picture can be dropped onto an item") {
        let o = await Offscreen(); defer { o.close() }
        let items = o.desk.found, card = items.first { $0.kind == .card && $0.photos.count == 1 }!
        guard let row = o.desk.rows[card.id] else { throw Failed(message:"the list does not say where its items are") }
        let drag = Drag(), stage = o.window.stage
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.setData(try DemoPictures.card(card,.back),forType:.init(UTType.jpeg.identifier))
        drag.draggingLocation = NSPoint(x:row.midX,y:stage.bounds.height-row.midY)
        o.watch.otherAppInFront()               // a drag begins in another app
        try expect(stage.draggingEntered(drag) == .copy && !o.model.covered,"the window does not open for the drag")
        try expect(o.desk.target == .item(card.id),"the item under the pointer is not marked")
        stage.draggingExited(drag)
        try expect(o.model.covered && o.desk.target == nil,"it stays open after the drag left")
        _ = stage.draggingEntered(drag)
        try expect(stage.performDragOperation(drag),"the drop was refused")
        await o.until("the picture in the form") { o.model.form?.cutting != nil }
        guard let form = o.model.form else { throw Failed(message:"no form") }
        try expect(form.item.id == card.id && form.cutting?.side == .back,"not the form of this item, or not the side that is missing")
        await o.model.finishCutting(form)
        await o.until("the reading") { !form.isLooking }
        await o.model.save(form)
        if form.checking != nil {               // nothing that was read is saved before somebody has compared it
            try expect(o.model.form != nil,"saved without the check")
            await o.model.confirm(form.unchecked,in:form)
        }
        try expect(o.model.form == nil,form.problem ?? "still in the form")
        try expect(o.model.item(card.id)?.photos.count == 2,"the picture was not saved")
    }
    await test("T-161 a dropped picture begins a new item beside the list, and nothing is taken while the app is locked") {
        let o = await Offscreen(); defer { o.close() }
        let drag = Drag(), stage = o.window.stage
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.setData(try DemoPictures.card(Demo.full[0],.front),forType:.init(UTType.jpeg.identifier))
        drag.draggingLocation = NSPoint(x:800,y:300)
        try expect(stage.draggingEntered(drag) == .copy && o.desk.target == .new,"no place for something new")
        o.model.lock()
        try expect(stage.draggingUpdated(drag) == [] && !stage.performDragOperation(drag) && o.model.form == nil,"taken while locked")
    }
    for name in Watch.workspace+Watch.distributed {
        await test("T-32 \(name.rawValue) closes the vault") {
            let o = await Offscreen(); defer { o.close() }
            o.model.path = [o.model.items[0].id]
            o.desk.query = "a"
            (Watch.workspace.contains(name) ? o.workspace : o.everybody).post(name:name,object:nil)
            try expect(!o.model.isOpen && o.model.items.isEmpty && o.model.session == nil && o.desk.query.isEmpty,"still open")
            o.window.stage.show()
            try expect(o.window.stage.subviews[0].isHidden && !o.window.stage.subviews[1].isHidden,"the content is not covered")
            o.watch.back()
            await o.settle()
            try expect(!o.model.isOpen && o.model.problem == nil,"it asks by itself when the Mac wakes up")
        }
    }
    await test("T-32 the vault closes after three minutes without use, in front and behind another app, and when the window goes") {
        let o = await Offscreen(); defer { o.close() }
        let start = o.clock.now
        o.watch.used()
        o.clock.now = start+179; o.watch.tick()
        try expect(o.model.isOpen,"too early")
        o.watch.used(); o.clock.now = start+300; o.watch.tick()
        try expect(o.model.isOpen,"use must count")
        o.watch.otherAppInFront()
        try expect(o.model.isOpen && o.model.showsCover,"another app in front must cover and not lock")
        o.watch.tick(); try expect(o.model.isOpen,"covered is not over")
        o.clock.now = start+400; o.watch.tick()
        try expect(!o.model.isOpen && o.model.items.isEmpty,"still open behind another app")
        o.watch.back()                          // coming back asks by itself
        await o.until("open again") { o.model.isOpen }
        try expect(o.model.isOpen && !o.model.showsCover,"not open again")
        o.watch.left()                          // closed, hidden or in the Dock
        try expect(!o.model.isOpen,"still open after the window went")
    }
    await test("T-34 the window asks to be left out of shared and recorded screens, and the numbers cover when another app comes") {
        let o = await Offscreen(); defer { o.close() }
        try expect(o.window.sharingType == .none && !o.window.isRestorable,"the window can be recorded")
        let card = o.model.items.first { $0.kind == .card }!
        o.model.path = [card.id]; o.model.toggleCover(card.id)
        try expect(o.model.uncovered == card.id,"not shown")
        o.watch.otherAppInFront(); o.watch.back()
        try expect(o.model.uncovered == nil,"shown again by itself")
    }
    // Touch ID's dialog can put the app behind it, and then the Mac's watch covers it as for any other app in front.
    await test("T-507 on the Mac, with Touch ID's dialog in front of the app in every order, a PIN is shown after the yes, and turning the Access PIN off asks first") {
        for order in ["first","late","slow","after"] {
            let o = await Offscreen(.every,pin:true); defer { o.close(); DemoFaceSheet.steps = nil; DemoFaceSheet.moved = nil }
            DemoFaceSheet.steps = DemoFaceSheet.steps(order)
            DemoFaceSheet.moved = { [weak o] scene in if scene == .active { o?.watch.back() } else { o?.watch.otherAppInFront() } }
            guard let card = o.model.item(Demo.harbor.id) else { throw Failed(message:"no card") }
            o.model.path = [card.id]; await o.model.reveal(.pin,of:card)
            if order == "after" { try await Task.sleep(for:.seconds(0.8)) }
            try expect(o.model.isRevealed(.pin,of:card.id) && !o.model.showsCover,"\(order): not shown after the yes")
            o.model.openPin(); await o.until("the PIN is on") { o.model.pin.state.isOn }
            await o.model.turnOffPin()
            try expect(o.model.pin.state == .off && o.model.banner?.text == "The Access PIN is turned off.","\(order): not turned off: \(o.model.pin.state)")
        }
    }
    await test("T-38 the Mac asks for Touch ID by its name, and a problem is said in the words of a Mac") {
        Device.now = .mac
        try expect(DeviceCheck.unlockName(.touchID) == "Touch ID" && DeviceCheck.unlockName(.none) == "Touch ID","another name")
        for problem in [LockProblem.lockedOut,.notEnrolled,.turnedOff,.noPasscode] {
            let words = problem.words("Touch ID")!
            try expect(!(words.title+words.text).contains("passcode") && !(words.title+words.text).contains("iPhone"),words.text)
        }
        let o = await Offscreen(.lockedOut,opens:false); defer { o.close() }
        await o.until("the problem") { o.model.problem != nil }
        try expect(o.model.step.title == "Enter Password","the button says \(o.model.step.title)")
        o.key("\r",return_)                     // Return is the one button of the lock screen
        await o.until("open") { o.model.isOpen }
        try expect(o.model.isOpen,"not open after the password")
    }
    await test("T-90 a copy carries the marks for clipboard managers, and is cleared only while it is still there") {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        guard let count = Clipboard.put("4000",.nearbyDevices,on:board) else { throw Failed(message:"not copied") }
        try expect(board.string(forType:.string) == "4000" && Clipboard.marks.allSatisfy { board.types?.contains($0) == true },"a mark is missing")
        board.clearContents(); board.setString("newer",forType:.string)
        Clipboard.clear(board,ifStill:count)
        try expect(board.string(forType:.string) == "newer","a newer copy was cleared")
        let mine = Clipboard.put("4000",.thisDevice,on:board)!
        Clipboard.clear(board,ifStill:mine)
        try expect(board.string(forType:.string) == nil,"still there")
        // A picture goes the same way: as a JPEG, marked, for this device, and cleared only while it is still there.
        let jpeg = Data([0xFF,0xD8,0xFF,0xD9]), shot = Clipboard.put(picture:jpeg,.thisDevice,on:board)!
        try expect(board.data(forType:NSPasteboard.PasteboardType("public.jpeg")) == jpeg && Clipboard.marks.allSatisfy { board.types?.contains($0) == true },"the picture or a mark is missing")
        Clipboard.clear(board,ifStill:shot)
        try expect(board.types?.isEmpty != false,"the picture is still there")
        try expect(!Clipboard.cleans(["app"]) && !Clipboard.cleans(["app",Clipboard.word,"x","30"]),"the app itself would not start")
    }
    await test("T-162 Escape leaves the question without a choice, and the settings one page at a time") {
        let o = await Offscreen(.apart); defer { o.close() }
        guard let item = o.model.items.first(where:{ $0.question != nil }) else { throw Failed(message:"no item has a question") }
        o.model.openChoice(item.id)
        try expect(o.model.path == [item.id,AppModel.choosePage],"the question did not open")
        o.key("\u{1B}",escape)
        try expect(o.model.path == [item.id] && o.model.item(item.id)?.question != nil,"not back on the item, or something was chosen")
        o.model.settings = true; o.model.openExport()
        o.key("\u{1B}",escape)
        try expect(o.model.backup.page == nil && o.model.settings,"not back in the settings")
        o.key("\u{1B}",escape)
        try expect(!o.model.settings,"the settings stay")
    }
    await test("T-258 on the Mac a dropped file goes into the form as it is, opens in the viewer, and its copy goes when the viewer or sharing ends and at a lock") {
        let o = await Offscreen(); defer { o.close() }
        let item = o.model.items.first { !$0.files.isEmpty }!, scratch = o.model.phone.scratch()
        func copies() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath:scratch.path)) ?? []).filter { $0.hasPrefix(FileCopies.prefix) } }
        // Dropped from the Finder onto the item
        let lease = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Lease.pdf")
        try DemoFiles.pdf.write(to:lease)
        guard let row = o.desk.rows[item.id] else { throw Failed(message:"the list does not say where its items are") }
        let drag = Drag(), stage = o.window.stage
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.writeObjects([lease as NSURL])
        drag.draggingLocation = NSPoint(x:row.midX,y:stage.bounds.height-row.midY)
        try expect(stage.draggingEntered(drag) == .copy && stage.performDragOperation(drag),"the drop was refused")
        await o.until("the file in the form") { o.model.form?.shots.contains { $0.file?.name == "Lease.pdf" } == true }
        guard let form = o.model.form else { throw Failed(message:"no form") }
        try expect(form.item.id == item.id && form.cutting == nil && form.shots.first { $0.file?.name == "Lease.pdf" }?.isPicture == false,"not kept as a file")
        await o.settle()
        await o.model.save(form)
        try expect(o.model.form == nil && o.model.item(item.id)?.files.compactMap(\.file?.name).contains("Lease.pdf") == true,form.problem ?? "not saved")
        // Opened, and closed with Escape
        let file = o.model.item(item.id)!.files[0]
        o.model.view(file.id,of:item.id)
        await o.until("the viewer") { o.model.opened != nil }
        try expect(o.desk.front == .viewer && copies().count == 1,"no viewer, or \(copies())")
        await o.settle()
        o.key("\u{1B}",53)
        try expect(o.model.opened == nil && copies().isEmpty,"the copy stays after the viewer: \(copies())")
        // Shared, and the panel closed
        Remembered.toldSharing = true; defer { Remembered.toldSharing = false }
        await o.model.share(file.id,of:item.id)
        guard case .file(let shared) = o.model.sharing else { throw Failed(message:"not shared as a file") }
        try expect(shared.name == file.file?.name && copies().count == 1,"not under its own name")
        await o.settle()
        o.key("\u{1B}",53)
        try expect(o.model.sharing == nil && copies().isEmpty,"the copy stays after sharing: \(copies())")
        // Open while the app locks
        o.model.view(file.id,of:item.id)
        await o.until("the viewer again") { o.model.opened != nil }
        o.model.lock()
        try expect(copies().isEmpty,"the copy stays after a lock: \(copies())")
    }
    await test("T-470 a released copy checks for updates once a day by itself and asks before it installs one") {
        guard let data = FileManager.default.contents(atPath:"Mac/Info.plist"),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any] else { throw Failed(message:"Mac/Info.plist cannot be read") }
        try expect(info["SUEnableAutomaticChecks"] as? Bool == true && info["SUScheduledCheckInterval"] as? Int == 86400,"checking is not on, once a day")
        try expect(info["SUAutomaticallyUpdate"] as? Bool == false,"installing by itself is on for a new copy")
        try expect(info["SUFeedURL"] as? String == "https://github.com/wilsonmattos/touchsafe/releases/latest/download/appcast.xml","another list of updates: \(info["SUFeedURL"] ?? "none")")
        try expect(info["SUEnableSystemProfiling"] as? Bool == false && info["SURequireSignedFeed"] as? Bool == true && info["SUAllowsKeyRotationBeforeExtraction"] as? Bool == false,"the updater sends more, or trusts less than the update key")
        let raw = (info["SUPublicEDKey"] as? String).flatMap { Data(base64Encoded:$0) }
        try expect(raw?.count == 32,"no Ed25519 public key")
    }
    await test("T-471 installing by itself needs checking by itself, and goes off with it") {
        let updater = StandInUpdater()
        try expect(updater.checks && !updater.installs,"a new copy: checks \(updater.checks), installs \(updater.installs)")
        updater.installs = true
        try expect(updater.checks && updater.installs,"installing did not go on")
        updater.checks = false
        try expect(!updater.checks && !updater.installs && !updater.savedInstalls,"installing stays on without checking")
        updater.installs = true
        try expect(!updater.installs && !updater.savedInstalls,"installing went on without checking")
        updater.checks = true
        try expect(updater.checks && !updater.installs,"installing came back by itself")
        // Kept on by the updater's own window while checking is off, it still counts as off.
        updater.savedChecks = false; updater.savedInstalls = true
        try expect(!updater.installs,"installing counts without checking")
    }
    await test("T-472 the menu says Check for Updates, and Update to the version once one was found, with a badge in the Dock") {
        let o = await Offscreen(); defer { o.close() }
        func item(_ bar: NSMenu) -> NSMenuItem? { bar.items.first?.submenu?.items.first { $0.action == #selector(Menus.checkForUpdates) } }
        let updater = StandInUpdater()
        Updates.updater = updater
        let menus = Menus(o.desk), bar = menus.bar()
        guard let line = item(bar) else { throw Failed(message:"the TouchSafe menu has no line for updates") }
        try expect(bar.items.first?.submenu?.items.firstIndex(of:line) == 1,"the line is not below About")
        try expect(menus.validateMenuItem(line) && line.title == "Check for Updates\u{2026}" && NSApp.dockTile.badgeLabel == nil,"before: \(line.title), badge \(NSApp.dockTile.badgeLabel ?? "none")")
        updater.found = "1.6.0"
        try expect(menus.validateMenuItem(line) && line.title == "Update to 1.6.0\u{2026}","after: \(line.title)")
        try expect(NSApp.dockTile.badgeLabel == "1","no badge in the Dock")
        o.model.add()            // with a form open it is still there: the answer waits until the form is closed
        try expect(menus.validateMenuItem(line),"not there behind a form")
        o.model.form = nil
        menus.checkForUpdates()
        try expect(updater.asked == 1,"choosing it did not ask the updater")
        updater.found = nil
        try expect(NSApp.dockTile.badgeLabel == nil && Updates.title(nil) == "Check for Updates\u{2026}","the badge stays")
    }
    await test("T-473 a copy built from source has no updater: nothing in the menu, nothing in Settings and no badge") {
        let o = await Offscreen(); defer { o.close() }
        Updates.start(o.desk)       // this build has no UPDATER, as one from source
        try expect(Updates.updater == nil,"a copy built from source has an updater")
        let bar = Menus(o.desk).bar()
        try expect(!bar.items.flatMap({ $0.submenu?.items ?? [] }).contains { $0.action == #selector(Menus.checkForUpdates) || $0.title.contains("Update") },"the menu mentions updates")
        // Settings is a page that scrolls, over the list. Its rows are drawn only for an updater, so the pages are longer with one.
        func height() -> CGFloat {
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? [])+view.subviews.flatMap(all) }
            return all(o.window.contentView!.superview!).compactMap { $0.documentView?.frame.height }.reduce(0,+)
        }
        o.model.settings = true
        await o.settle()
        let without = height()
        try expect(without > 300,"Settings is not there: \(without)")
        try expect(NSApp.dockTile.badgeLabel == nil,"a badge")
        // The same Settings in a released copy.
        o.model.settings = false; await o.settle()
        Updates.updater = StandInUpdater(); o.model.settings = true
        await o.settle()
        let with = height()
        try expect(with > without+3*Metrics.button,"the rows of the updater are not in Settings: \(without) and \(with)")
    }
    await test("T-2 every screen of the Mac app opens") {
        var list: Data?
        for screen in Pictures.all {
            TextSize.now.set(screen.step)
            let o = await Offscreen(screen.scenario,opens:screen.opens,sky:screen.sky,pin:screen.pin)
            let before = o.draw()
            await screen.go(o)
            let after = await o.settle()
            try expect(shades(after) > 12,"\(screen.name) is empty")
            try expect(o.window.sheets.isEmpty && (o.window.childWindows ?? []).isEmpty,"\(screen.name) is in a window of its own, outside the cover")
            if screen.name == "list" { list = after.tiffRepresentation }
            // These come by themselves, so they are compared with the plain list.
            let comes = ["cloud-note","cloud-older","cloud-behind"].contains(screen.name)
            if comes { try expect(list != nil && list != after.tiffRepresentation,"\(screen.name) is not there") }
            if screen.name != "list", !comes, screen.opens, screen.scenario == .mixed { try expect(before.tiffRepresentation != after.tiffRepresentation,"\(screen.name) shows nothing new") }
            o.close()
        }
        TextSize.now.set(1)
    }
} }
// How many different colors a drawing has.
@MainActor private func shades(_ page: NSBitmapImageRep) -> Int {
    var seen: Set<UInt32> = []
    guard let data = page.bitmapData else { return 0 }
    for y in stride(from:0,to:page.pixelsHigh,by:9) { for x in stride(from:0,to:page.pixelsWide,by:9) {
        let p = data+y*page.bytesPerRow+x*4
        seen.insert(UInt32(p[0]) << 16 | UInt32(p[1]) << 8 | UInt32(p[2]))
    } }
    return seen.count
}
