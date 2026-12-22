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

// The vault window, and what macOS would say of it. It never comes to the front. Its frame is only a number here: AppKit fits
// that of a real window to the display of the Mac that runs the test, which can be smaller than the ones made up here.
private final class QuietWindow: SafeWindow {
    private var at: NSRect?
    override var frame: NSRect { at ?? super.frame }
    override func setFrame(_ new: NSRect,display: Bool) { at = new }
    override func setFrameOrigin(_ point: NSPoint) { at = NSRect(origin:point,size:frame.size) }
    var up = false, inDock = false, full = false, fronts = 0, fromDock = 0
    override var isVisible: Bool { up }
    override var isMiniaturized: Bool { inDock }
    override var styleMask: NSWindow.StyleMask { get { full ? super.styleMask.union(.fullScreen) : super.styleMask } set { super.styleMask = newValue } }
    override func makeKeyAndOrderFront(_ sender: Any?) { fronts += 1; up = true }
    override func deminiaturize(_ sender: Any?) { fromDock += 1; inDock = false }
}
private final class QuietPanel: NSPanel {
    private var at: NSRect?
    override var frame: NSRect { at ?? super.frame }
    override func setFrame(_ new: NSRect,display: Bool) { at = new }
}
// A display, and what a menu bar on top and a Dock on one side leave of it.
private func display(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,bar: CGFloat = 25,left: CGFloat = 0,right: CGFloat = 0,dock: CGFloat = 0) -> ScreenArea {
    ScreenArea(frame:CGRect(x:x,y:y,width:w,height:h),visible:CGRect(x:x+left,y:y+dock,width:w-left-right,height:h-dock-bar))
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
        // The order counts here, not the time. Faster, the cover that follows a yes stays well within its second of grace on a slow Mac too.
        DemoFaceSheet.pace = 0.2; defer { DemoFaceSheet.pace = 1 }
        for order in ["first","late","slow","after"] {
            let o = await Offscreen(.every,pin:true); defer { o.close(); DemoFaceSheet.steps = nil; DemoFaceSheet.moved = nil }
            DemoFaceSheet.steps = DemoFaceSheet.steps(order)
            var came = false, went = false          // the cover of the question's own dialog
            DemoFaceSheet.moved = { [weak o] scene in
                if scene == .active { o?.watch.back(); went = came } else { o?.watch.otherAppInFront(); came = o?.model.showsCover == true }
            }
            guard let card = o.model.item(Demo.harbor.id) else { throw Failed(message:"no card") }
            o.model.path = [card.id]; await o.model.reveal(.pin,of:card)
            // In the order "after" the dialog comes only after the answer. The PIN itself goes after ten seconds.
            await o.until("\(order): the dialog came and went",seconds:6) { went }
            try expect(came && went,"\(order): the dialog did not cover the app and go, so this proves nothing")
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
    await test("T-635 on the Mac, a share opened from Finder shows the reading screen and then its page, never the list, also while another app is in front") {
        let o = await Offscreen(.full); defer { o.close() }
        // While a file is read, nothing typed reaches the search behind the plain screen.
        o.model.people.reading = 1; o.model.settleOpening()
        await o.settle()
        try expect(o.model.opensFile && o.desk.front == .opening,"no reading screen while a file is read: \(o.desk.front)")
        o.key("h")
        await o.settle()
        try expect(o.desk.query.isEmpty,"a key reached the search behind the reading screen: \(o.desk.query)")
        o.model.people.reading = 0; o.model.settleOpening()
        try expect(!o.model.opensFile && o.desk.front == .nothing,"the reading screen stayed with nothing to read")
        // A share opened from Finder, as TouchSafeMac.application(_:open:) hands it over.
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("TouchSafe Share.touchsafe-share")
        try DemoSharing.file("share")!.write(to:url)
        o.model.receive(url)
        for _ in 0..<5000 where o.model.people.page != .received {
            if o.model.people.page == nil && !o.model.opensFile { throw Failed(message:"the list showed between the file and its page") }
            try await Task.sleep(for:.milliseconds(1))
        }
        try expect(o.model.people.page == .received && o.desk.front == .people && !o.model.opensFile,"no share page: \(o.desk.front) \(o.model.notice?.title ?? "")")
        try expect(FileManager.default.fileExists(atPath:url.path),"the file in Finder was erased")
        o.model.closeReceived()
        // Another app in front: the page is made under the cover, and is what is there when TouchSafe comes back.
        o.watch.otherAppInFront()
        o.model.receive(url)
        await o.until("the page under the cover") { o.model.people.page == .received }
        try expect(o.model.showsCover && o.desk.front == .cover && o.model.people.page == .received,"the page was not made under the cover")
        o.watch.back()
        try expect(!o.model.showsCover && o.desk.front == .people && !o.model.opensFile,"not the share page when the app came back: \(o.desk.front)")
    }
    // Settings and what it held, when the Mac is left.
    await test("T-641 on the Mac, sleep closes Settings with its File Password; another app in front a second closes the page of Settings, not while a step runs, and the list stays; three minutes without use close Settings, a step at work is use") {
        let o = await Offscreen(); defer { o.close() }
        let exportWords = "a made-up password 1"
        @MainActor func typed() { o.model.settings = true; o.model.openExport(); (o.model.backup.password,o.model.backup.again) = (exportWords,exportWords) }
        typed()
        o.workspace.post(name:NSWorkspace.willSleepNotification,object:nil)
        try expect(!o.model.isOpen && !o.model.settings && o.model.backup.page == nil && o.model.backup.password.isEmpty,"Settings or its File Password stayed through sleep")
        o.watch.back(); await o.model.unlock(); await o.until("open") { o.model.isOpen }
        // Another app in front: after the check the page closes with what was typed, and Settings stays.
        o.watch.awayWait = 0.1
        typed(); o.watch.inFront = { false }
        o.watch.otherAppInFront()
        try expect(o.model.backup.page == .export && o.model.backup.password == exportWords,"closed before the check")
        await o.until("the page closed by the click-away") { o.model.backup.page == nil }
        try expect(o.model.settings && o.model.backup.page == nil && o.model.backup.password.isEmpty && o.model.isOpen,"after the check: page \(String(describing:o.model.backup.page)), Settings \(o.model.settings)")
        o.watch.inFront = { true }; o.watch.back()
        // A file panel is open: the page stays until the step is over and the next check comes.
        typed(); o.model.backup.picking = true; o.watch.inFront = { false }
        o.watch.otherAppInFront()
        try await Task.sleep(for:.milliseconds(400))
        try expect(o.model.backup.page == .export && o.model.backup.password == exportWords,"a click-away closed the page under a file panel")
        o.model.backup.picking = false
        await o.until("the page closed after the step") { o.model.backup.page == nil }
        try expect(o.model.backup.page == nil && o.model.backup.password.isEmpty && o.model.settings,"the page stayed after the step")
        // Back in front before the check: nothing closes.
        typed(); o.watch.otherAppInFront(); o.watch.inFront = { true }; o.watch.back()
        try await Task.sleep(for:.milliseconds(400))
        try expect(o.model.backup.page == .export && o.model.backup.password == exportWords,"closed although TouchSafe came back")
        // Three minutes without use, with a file panel open part of the time.
        let start = o.clock.now
        o.watch.used(); o.model.backup.picking = true
        o.clock.now = start+170; o.watch.tick(); o.clock.now = start+340; o.watch.tick()
        try expect(o.model.isOpen && o.model.settings,"locked while a step was at work")
        o.model.backup.picking = false
        o.clock.now = start+519; o.watch.tick(); try expect(o.model.isOpen,"too early")
        o.clock.now = start+521; o.watch.tick()
        try expect(!o.model.isOpen && !o.model.settings && o.model.backup.password.isEmpty,"three minutes without use left Settings open")
    }
    // Save as File…, with a stand-in for the save panel, and the sends, with a stand-in for AirDrop, Messages and Mail.
    await test("T-646 Save as File… writes the sealed file, byte for byte, where the person chose, keeps its ending, and leaves an existing file whole when it fails; the saved copy stays") {
        let o = await Offscreen(.full); defer { o.close() }
        let place = try scratchFolder(), sealed = Data((0..<4000).map { UInt8(truncatingIfNeeded:$0 &* 31) })
        @MainActor func save(_ file: URL) -> () -> [SendEnd] {
            final class Ends { var all: [SendEnd] = [] }
            let ends = Ends()
            FileSave.start(file,note:"note",over:o.window) { ends.all.append($0) }
            return { ends.all }
        }
        for name in [ShareRules.shareFileName,ShareRules.cardFileName("Alex Morgan")] {
            let file = try o.model.keep(sealed,named:name), copy = place.appendingPathComponent(name), ends = save(file)
            try expect(StandInWays.file == file && file.lastPathComponent == name && StandInWays.note == "note" && StandInWays.page === o.window && ends().isEmpty,"the panel of \(name)")
            StandInWays.answer?(copy)
            try expect(ends() == [.saved] && (try Data(contentsOf:copy)) == sealed,"not the same bytes, or not once: \(ends())")
            StandInWays.answer?(place.appendingPathComponent("twice."+file.pathExtension))
            try expect(ends() == [.saved] && !there(place.appendingPathComponent("twice."+file.pathExtension)),"a second answer did something")
            o.model.erase(file)
            try expect(!there(file) && there(copy),"the copy here stays, or the saved one went")
            // Saved again over it: the panel asked first, so it is replaced.
            try Data("older".utf8).write(to:copy)
            let next = try o.model.keep(sealed,named:name), again = save(next)
            StandInWays.answer?(copy)
            try expect(again() == [.saved] && (try Data(contentsOf:copy)) == sealed,"an existing file was not replaced")
            o.model.erase(next)
        }
        let file = try o.model.keep(sealed,named:ShareRules.shareFileName), canceled = save(file)
        StandInWays.answer?(nil)
        try expect(canceled() == [.closed] && there(file),"Cancel: \(canceled())")
        // A save that fails says so, and leaves a file already there as it was.
        let nowhere = save(file)
        StandInWays.answer?(place.appendingPathComponent("no such folder/"+ShareRules.shareFileName))
        guard case .failed(let why)? = nowhere().first else { throw Failed(message:"a save into a missing folder: \(nowhere())") }
        try expect(why.hasPrefix("The file was not saved.") && nowhere().count == 1,"the words are \(why)")
        let other = place.appendingPathComponent("Notes.txt"), wrong = save(file)
        try Data("mine".utf8).write(to:other)
        StandInWays.answer?(other)
        try expect(wrong() == [.failed("The file was not saved. Its name must end in .touchsafe-share.")] && (try Data(contentsOf:other)) == Data("mine".utf8),"saved without its ending: \(wrong())")
        let closed = place.appendingPathComponent("Closed",isDirectory:true), old = closed.appendingPathComponent(ShareRules.shareFileName), locked = save(file)
        try FileManager.default.createDirectory(at:closed,withIntermediateDirectories:true); try Data("mine".utf8).write(to:old)
        try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:closed.path)
        StandInWays.answer?(old)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:closed.path)
        guard case .failed? = locked().first else { throw Failed(message:"a save into a folder that takes nothing: \(locked())") }
        try expect((try Data(contentsOf:old)) == Data("mine".utf8),"a failed save changed the file that was there")
        // One panel for each file, and none for a file that is gone.
        let first = save(file), asked = StandInWays.asked, second = save(file)
        try expect(second() == [.closed] && first().isEmpty && StandInWays.asked == asked,"two panels for one file")
        o.model.erase(file)
        try expect(first() == [.closed],"the panel of an erased file stayed")
        let gone = save(file)
        try expect(gone() == [.closed] && StandInWays.asked == asked,"a panel for an erased file")
    }
    await test("T-647 a lock, sleep, the 5 minutes, the page closing and the file being erased close the save panel, and a late answer writes nothing; while it is open the vault and Settings are not idle and a click-away closes no page") {
        let place = try scratchFolder()
        @MainActor func share(_ o: Offscreen) async throws -> URL {
            o.model.startShare(Demo.full[0].id)
            await o.until("People") { !o.model.people.book.list.isEmpty }
            await o.model.share(with:o.model.people.book.list[0])
            guard let file = o.model.people.outgoing else { throw Failed(message:"no share: \(o.model.people.problem ?? "")") }
            return file
        }
        @MainActor func card(_ o: Offscreen) async throws -> URL {
            if o.model.people.page != .people { await o.model.showPeople(.sendCard) } else { o.model.go(.sendCard) }
            await o.until("the card") { o.model.people.cardFile != nil && !o.model.people.working }
            guard let file = o.model.people.cardFile else { throw Failed(message:"no card: \(o.model.people.problem ?? "")") }
            return file
        }
        // `ending`: one way the sending ends while the panel is open.
        @MainActor func ends(_ what: String,_ o: Offscreen,_ file: URL,_ ending: () async throws -> Void) async throws {
            let (asked,closed) = (StandInWays.asked,StandInWays.closed), copy = place.appendingPathComponent(UUID().uuidString+"."+file.pathExtension)
            try await o.press("Save as File…")
            try expect(StandInWays.asked == asked+1 && StandInWays.file == file && StandInWays.page === o.window && o.model.people.picking && o.model.stepRuns,"\(what): no panel over the vault window")
            let answer = StandInWays.answer
            try await ending()
            try expect(StandInWays.closed == closed+1 && !o.model.people.picking && !there(file),"\(what): the panel stayed (\(StandInWays.closed-closed)), or the file")
            answer?(copy)
            try expect(!there(copy) && !o.model.people.cardSaved && o.model.banner?.text.contains("Saved a file") != true,"\(what): a late answer saved something")
        }
        for name in Watch.workspace+Watch.distributed {
            let o = await Offscreen(.full); defer { o.close() }
            let file = try await name == NSWorkspace.willSleepNotification ? card(o) : share(o)
            try await ends(name.rawValue,o,file) { (Watch.workspace.contains(name) ? o.workspace : o.everybody).post(name:name,object:nil) }
            try expect(!o.model.isOpen,"\(name.rawValue): not locked")
        }
        let o = await Offscreen(.full); defer { o.close() }
        var file = try await share(o)
        try await ends("Cancel on the page",o,file) { o.model.closeShare() }
        file = try await share(o)
        try await ends("the file is erased",o,file) { o.model.erase(file) }
        o.model.closeShare()
        o.model.people.life = .seconds(2)
        file = try await share(o)
        try await ends("the 5 minutes of a share",o,file) { await o.until("the end of its time") { o.model.people.page == nil } }
        file = try await card(o)
        try await ends("the 5 minutes of a card",o,file) { await o.until("the end of its time") { o.model.people.cardFile == nil } }
        try expect(o.model.people.step == .sendCard,"the page went with the card file")
        o.model.people.life = AppModel.shareLife
        file = try await card(o)
        try await ends("the step of People closes",o,file) { o.model.go(.list) }
        file = try await card(o)
        try await ends("Settings closes",o,file) { o.model.settings = false }

        // Another app in front, longer than the click-away takes: the panel and the page stay, and the save still works.
        file = try await card(o)
        let closed = StandInWays.closed
        try await o.press("Save as File…")
        o.watch.awayWait = 0.1; o.watch.inFront = { false }
        o.watch.otherAppInFront()
        try await Task.sleep(for:.milliseconds(400))
        try expect(o.model.people.page == .people && o.model.people.cardFile == file && StandInWays.closed == closed,"a click-away closed the page or the panel")
        // Nobody touches anything for longer than the three minutes.
        let start = o.clock.now
        for later in stride(from:100.0,through:700,by:100) { o.clock.now = start+later; o.watch.tick() }
        try expect(o.model.isOpen && o.model.settings && o.model.people.cardFile == file,"locked while the panel was open")
        let copy = place.appendingPathComponent("kept."+file.pathExtension), sealed = try Data(contentsOf:file)
        StandInWays.answer?(copy)
        try expect((try Data(contentsOf:copy)) == sealed && o.model.people.cardSaved && !there(file) && !o.model.stepRuns,"not saved after another app was in front")
        // The step is over: the click-away closes the page, and the minutes count again.
        await o.until("the page closed after the save") { o.model.people.page == nil }
        try expect(o.model.people.page == nil && o.model.settings && there(copy),"the page stayed after the save")
        o.clock.now = start+700+181; o.watch.tick()
        try expect(!o.model.isOpen && there(copy),"never idle again, or the saved copy went")
    }
    await test("T-648 Save as File… is in all three places, after AirDrop, Messages and Mail, and each says what is true: a saved share is not shared, a card sent back is on its way only once it was sent, and a save that failed says why") {
        let place = try scratchFolder(), ways = ["AirDrop","Messages","Mail","Save as File…"]
        @MainActor func saves(_ o: Offscreen,_ file: URL,_ note: String) async throws {
            let names = o.spoken().filter { $0.role == "AXButton" }.map(\.label)
            try expect(names.filter(ways.contains) == ways,"the ways are \(names)")
            // First a save that fails, then a Cancel, then one that works.
            try await o.press("Save as File…")
            try expect(StandInWays.note == note,"the panel says \(StandInWays.note)")
            StandInWays.answer?(place.appendingPathComponent("nowhere/"+file.lastPathComponent)); await o.turn()
            try expect(o.model.people.problem?.hasPrefix("The file was not saved.") == true && o.says("The file was not saved.") && there(file),"a failed save says \(o.model.people.problem ?? "nothing")")
            try await o.press("Save as File…")
            try expect(o.model.people.problem == nil,"the old problem stayed")
            StandInWays.answer?(nil)
            try expect(there(file) && o.model.people.problem == nil,"Cancel ended the sending")
            let sealed = try Data(contentsOf:file), copy = place.appendingPathComponent(UUID().uuidString+"."+file.pathExtension)
            try await o.press("Save as File…"); StandInWays.answer?(copy); await o.turn()
            try expect((try Data(contentsOf:copy)) == sealed && !there(file),"not saved, or the copy here stayed")
        }
        let o = await Offscreen(.full); defer { o.close() }
        await o.model.showPeople(.sendCard)
        await o.until("the card") { o.model.people.cardFile != nil }; await o.turn()
        try await saves(o,o.model.people.cardFile!,PeopleWords.saveCardNote)
        try expect(o.says(PeopleWords.cardSaved) && o.model.people.step == .sendCard,"Send My Card does not say that it is saved")
        try await o.press("Send Again")
        await o.until("a new card") { o.model.people.cardFile != nil }
        try expect(!o.model.people.cardSaved,"a new card says that it is saved")
        o.model.settings = false

        await o.model.showPeople(.cardSent)
        await o.until("the reply") { o.model.people.cardFile != nil }; await o.turn()
        try expect(!o.says("on its way") && o.says(PeopleWords.savedBackNote("Riley Chen")),"on its way before a way was chosen")
        try await o.press("Messages"); StandInWays.sent.last?.canceled(); await o.turn()
        try expect(!o.says("on its way") && o.says(PeopleWords.savedBackNote("Riley Chen")),"on its way after a canceled send")
        try await saves(o,o.model.people.cardFile!,PeopleWords.saveCardNote)
        try expect(!o.says("on its way") && o.says(PeopleWords.savedBackNote("Riley Chen")) && o.says(PeopleWords.cardSaved),"a saved card sent back: \(o.spoken().map(\.label).filter { $0.count > 30 })")
        // The same reply once more, by AirDrop: now it is on its way.
        try await o.press("Send Again"); try await o.press("AirDrop")
        StandInWays.sent.last?.shared(); await o.turn()
        try expect(o.says(PeopleWords.sentBackNote("Riley Chen")) && !o.says(PeopleWords.cardSaved),"a card that was sent says it is saved")
        o.model.closeCard()

        await o.model.showPeople(.shareSent)
        await o.until("the share") { o.model.people.outgoing != nil }; await o.turn()
        try expect(o.says("The copy here is erased in ") && o.says("24 hours"),"the page does not say which copy goes")
        try await saves(o,o.model.people.outgoing!,PeopleWords.saveShareNote("Jamie Rivera"))
        try expect(o.model.people.page == nil && o.model.banner?.text == "Saved a file for Jamie Rivera","a saved share says \(o.model.banner?.text ?? "nothing")")
    }
    await test("T-649 AirDrop, Messages and Mail each reach the send once, with the one file or picture and the vault window: Send My Card, Send Your Card Back, Share via TouchSafe, Share on a picture and on a file") {
        let ways: [(String,NSSharingService.Name)] = [("AirDrop",.sendViaAirDrop),("Messages",.composeMessage),("Mail",.composeEmail)]
        let o = await Offscreen(.full); defer { o.close() }
        @MainActor func reached(_ what: String,_ button: String,_ way: NSSharingService.Name,_ right: ([Any]) -> Bool) async throws -> StandInWays.Sent {
            await o.turn()
            let before = StandInWays.sent.count
            try await o.press(button)
            guard StandInWays.sent.count == before+1, let sent = StandInWays.sent.last else { throw Failed(message:"\(what), \(button): sent \(StandInWays.sent.count-before) times") }
            try expect(sent.way == way && sent.items.count == 1 && right(sent.items) && sent.window === o.window,"\(what), \(button): \(sent.way.rawValue) \(sent.items) \(String(describing:sent.window))")
            return sent
        }
        for (button,way) in ways {
            // A card: canceled, it stays for another way; sent, it is erased.
            await o.model.showPeople(.sendCard)
            await o.until("the card") { o.model.people.cardFile != nil }
            var file = o.model.people.cardFile!
            try expect(file.pathExtension == ShareRules.cardExtension,"not a card: \(file)")
            try await reached("Send My Card",button,way) { $0.first as? URL == file }.canceled()
            try expect(there(file) && o.model.people.cardFile == file,"\(button): a canceled send ended it")
            try await reached("Send My Card",button,way) { $0.first as? URL == file }.shared()
            try expect(!there(file) && o.model.people.cardFile == nil,"\(button): the card stayed after it was sent")
            o.model.settings = false

            await o.model.showPeople(.cardSent)
            await o.until("the reply") { o.model.people.cardFile != nil }
            file = o.model.people.cardFile!
            try await reached("Send Your Card Back",button,way) { $0.first as? URL == file }.shared()
            try expect(!there(file) && o.model.people.page == .card,"\(button): the reply stayed after it was sent")
            o.model.closeCard()

            await o.model.showPeople(.shareSent)
            await o.until("the share") { o.model.people.outgoing != nil }
            file = o.model.people.outgoing!
            try expect(file.lastPathComponent == ShareRules.shareFileName,"not a share: \(file)")
            try await reached("Share via TouchSafe",button,way) { $0.first as? URL == file }.shared()
            try expect(!there(file) && o.model.people.page == nil && o.model.banner?.text == "Shared with Jamie Rivera","\(button): after the send it says \(o.model.banner?.text ?? "nothing")")

            let item = o.model.items.first { $0.kind == .card && !$0.pictures.isEmpty }!
            guard let packet = Packet(try await o.model.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
            o.model.sharing = .sheet(packet)
            try await reached("a picture",button,way) { ($0.first as? NSItemProvider)?.hasItemConformingToTypeIdentifier(UTType.jpeg.identifier) == true }.shared()
            try expect(o.model.sharing == nil,"\(button): the question stayed")

            guard let copy = try? FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Lease.pdf",type:"com.adobe.pdf",size:7)),in:item.id,scratch:o.model.phone.scratch()) else { throw Failed(message:"no file") }
            o.model.sharing = .file(copy)
            let sent = try await reached("a file",button,way) { $0.first as? URL == copy.url }
            try expect(there(copy.url),"\(button): the file went before it was sent")
            sent.shared()
            try expect(!there(copy.url) && o.model.sharing == nil,"\(button): the decrypted copy stayed")
        }
        // Nothing else in the Mac app asks the system to send.
        for name in try FileManager.default.contentsOfDirectory(atPath:"Mac") where name.hasSuffix(".swift") && name != "HandOff.swift" {
            let code = try String(contentsOfFile:"Mac/"+name,encoding:.utf8)
            try expect(!code.contains("perform(withItems:") && !code.contains("canPerform("),"\(name) sends without HandOff")
        }
    }
    await test("T-652 the time limit of these tests counts for each test, with one for the whole run that is far longer") {
        try expect(TimeLimit.over("T-1",since:100,began:0,now:399) == nil && TimeLimit.over("T-1",since:1000,began:0,now:1299) == nil,"a test within its time was ended")
        try expect(TimeLimit.over("T-1",since:100,began:0,now:401) == "a test did not finish in 5 minutes: T-1","a test that hangs goes on")
        try expect(TimeLimit.over("T-1",since:1450,began:0,now:1501) == "the tests did not finish in 25 minutes" && TimeLimit.whole >= 4*TimeLimit.each,"the whole run goes on, or has no room")
    }
    // Four displays: the main one, one to its left, one above both, one below.
    let main = display(0,0,1512,982,bar:33,dock:53), left = display(-2560,100,2560,1440), above = display(-538,982,2560,1440), below = display(200,-1080,1920,1080,dock:80)
    let short = display(0,0,1024,640,bar:30,dock:130), usual = NSSize(width:1120,height:760)
    await test("T-651 a window opens in the middle, right under the menu bar and whole, on every shape of display; the display is the one under the point, and one that is open does not jump") {
        let all: [(String,ScreenArea)] = [("the main display",main),("left",left),("above",above),("below",below),("Dock on the left",display(0,0,1512,982,left:70)),("Dock on the right",display(0,0,1512,982,right:70)),
            ("menu bar and Dock hidden",display(0,0,1512,982,bar:0)),("turned on its side",display(1512,-300,1080,1920)),("an odd width",display(3,7,1367,769,left:61)),("a short screen",short)]
        let sizes = [usual,SafeWindow.least,NSSize(width:3000,height:2000)]
        for (name,area) in all { for size in sizes {
            let f = Placement.frame(size,in:area.visible)
            try expect(area.visible.contains(f) && abs(f.midX-area.visible.midX) <= 0.5 && f.maxY == area.visible.maxY,"middle, top and whole, \(name): \(f)")
            try expect(f.width == min(size.width,area.visible.width) && f.height == min(size.height,area.visible.height),"its own size, or as large as fits, \(name): \(f)")
            // From every place a window can have been moved to, also past an edge, after the displays changed.
            for x in stride(from:area.frame.minX-900,through:area.frame.maxX+900,by:300) { for y in stride(from:area.frame.minY-900,through:area.frame.maxY+900,by:300) {
                let kept = Placement.kept(CGRect(origin:CGPoint(x:x,y:y),size:size),full:size,in:[main,area])
                try expect(main.visible.contains(kept) || area.visible.contains(kept),"from \(x) \(y), \(name): \(kept)")
            } }
        } }
        try expect(Placement.frame(usual,in:main.visible) == CGRect(x:196,y:189,width:1120,height:760),"on a 14-inch MacBook Pro: \(Placement.frame(usual,in:main.visible))")
        // Which display. The very top row of a screen is still that screen, not the one above it; past every one, the nearest.
        let areas = [main,left,above,below]
        for (point,area,what) in [(CGPoint(x:700,y:500),main,"main"),(CGPoint(x:-1000,y:500),left,"left"),(CGPoint(x:700,y:1500),above,"above"),(CGPoint(x:700,y:982),main,"the top row of the main one"),
                                  (CGPoint(x:700,y:0),below,"the top row of the one below"),(CGPoint(x:0,y:500),main,"the first column of the main one"),(CGPoint(x:-4000,y:0),left,"far left"),(CGPoint(x:9000,y:9000),above,"far out")] {
            try expect(Placement.area(at:point,of:areas) == area,"\(what): \(String(describing:Placement.area(at:point,of:areas)))")
        }
        try expect(Placement.area(at:CGPoint(x:700,y:1500),of:[main,left]) == main && Placement.area(at:.zero,of:[]) == nil,"unplugged, or no display at all")
        // Open, and the displays changed: it stays at the size and place the person gave it, unless a part of it is off.
        let mine = CGRect(x:40,y:90,width:1000,height:700)
        try expect(Placement.kept(mine,full:mine.size,in:areas) == mine && Placement.kept(mine,full:mine.size,in:[]) == mine,"it jumped")
        let less = Placement.kept(mine,full:mine.size,in:[short])
        try expect(less == CGRect(x:24,y:130,width:1000,height:480) && Placement.kept(less,full:mine.size,in:[short]) == less,"a short screen: as tall as fits, once: \(less)")
        try expect(Placement.kept(less,full:mine.size,in:[main]).size == mine.size,"not its own size again when there is room")
    }
    await test("T-651 the vault window opens on the screen with the mouse after a click and on the one being typed on after a key; it stays put while it is open, unless its display goes or hides a part of it; only the size the person dragged it to is kept") {
        let real = (WindowPlace.screens,WindowPlace.mouse,WindowPlace.typing,WindowPlace.sinceKey,WindowPlace.sinceClick)
        let press = WindowPlace.pressed; defer { WindowPlace.pressed = press }
        defer { (WindowPlace.screens,WindowPlace.mouse,WindowPlace.typing,WindowPlace.sinceKey,WindowPlace.sinceClick) = real }
        let o = await Offscreen(); defer { o.close(); for name in ["windowSize","NSWindow Frame TouchSafe"] { UserDefaults.standard.removeObject(forKey:name) } }
        var areas = [main,left,above,below], mouse = CGPoint(x:-1000,y:500), typing: CGPoint? = CGPoint(x:756,y:491)
        WindowPlace.screens = { areas }; WindowPlace.mouse = { mouse }; WindowPlace.typing = { typing }
        func pressed(_ kind: NSEvent.EventType) -> NSEvent? {
            kind == .keyDown ? NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:0,context:nil,characters:"1",charactersIgnoringModifiers:"1",isARepeat:false,keyCode:18)
                : NSEvent.mouseEvent(with:kind,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:0,clickCount:1,pressure:1)
        }
        // The place that 1.6.2 left, on a display that is gone: ignored. Its size is kept.
        UserDefaults.standard.set("5600 -900 1000 700 5000 -1080 1920 1055 ",forKey:"NSWindow Frame TouchSafe")
        let size = NSSize(width:1000,height:700), window = QuietWindow(o.desk); defer { window.contentView = nil }
        func opens(_ what: String,_ area: ScreenArea,_ size: NSSize) throws {
            window.up = false; window.open()
            try expect(window.frame == Placement.frame(size,in:area.visible),"\(what): \(window.frame)")
        }
        // The start or a file: the mouse, though the window being typed in is on another display.
        WindowPlace.ask(typed:false); try opens("a click, the mouse on the left",left,size)
        WindowPlace.ask(typed:true); try opens("a key",main,size)
        mouse = CGPoint(x:700,y:1500)
        WindowPlace.ask(pressed(.leftMouseUp)); try opens("a menu command clicked",above,size)
        WindowPlace.ask(pressed(.keyDown)); try opens("a menu command by its key",main,size)
        // Asked for before TouchSafe comes to the front: what changes after that does not count.
        mouse = CGPoint(x:700,y:-500); WindowPlace.ask(typed:false); mouse = CGPoint(x:-1000,y:500); typing = nil
        try opens("asked with the mouse below",below,size)
        typing = CGPoint(x:756,y:491)
        // The Dock, Command-Tab, and shown again after hiding: the latest click or key tells.
        (WindowPlace.sinceKey,WindowPlace.sinceClick) = ({ 9 },{ 0.1 }); WindowPlace.askLatest(); try opens("the Dock",left,size)
        (WindowPlace.sinceKey,WindowPlace.sinceClick) = ({ 0.1 },{ 9 }); WindowPlace.askLatest(); try opens("Command-Tab",main,size)
        // Between two displays, and on none.
        mouse = CGPoint(x:700,y:982); WindowPlace.ask(typed:false); try opens("the line below the display above",main,size)
        mouse = CGPoint(x:-9000,y:300); WindowPlace.ask(typed:false); try opens("on no display",left,size)
        // From another window, as About TouchSafe does: that window's screen.
        WindowPlace.ask(from:window)
        let panel = QuietPanel(contentRect:NSRect(x:0,y:0,width:284,height:180),styleMask:[.titled],backing:.buffered,defer:true)
        WindowPlace.open(panel,panel.frame.size)
        try expect(panel.frame == Placement.frame(panel.frame.size,in:left.visible),"About opens at \(panel.frame)")

        // Called to the front while it is open, with the mouse elsewhere: it stays where it was moved to.
        window.setFrameOrigin(NSPoint(x:-2000,y:300))
        let moved = window.frame, fronts = window.fronts
        mouse = CGPoint(x:700,y:500); WindowPlace.ask(typed:false); window.open(); window.place()
        try expect(window.frame == moved && window.fronts == fronts+1,"an open window jumped to \(window.frame)")
        // Its top edge stays when its height changes, as AppKit does it for a window that is on no screen.
        let plain = SafeWindow(o.desk); defer { plain.contentView = nil }
        plain.setFrame(NSRect(x:10,y:10,width:800,height:560),display:false)
        let top = plain.frame.maxY
        plain.setContentSize(NSSize(width:800,height:530))
        try expect(plain.frame.maxY == top && plain.frame.height == 530,"the top edge moved: \(plain.frame)")
        window.setFrame(NSRect(x:moved.minX,y:moved.maxY-600,width:1000,height:600),display:false)
        // Another display goes, or its own changes and still shows all of it: it stays.
        let now = window.frame
        areas = [main,left]; window.displaysChanged(); try expect(window.frame == now,"it jumped when another display went")
        // Its own display is unplugged: whole, on the nearest one, in its size.
        areas = [main,above]; window.displaysChanged()
        try expect((main.visible.contains(window.frame) || above.visible.contains(window.frame)) && window.frame.size == now.size,"unplugged under it: \(window.frame)")
        // Partly hidden, as after a Dock that grew or a display that became smaller: back inside, no further than needed.
        areas = [main]; window.setFrame(NSRect(x:900,y:200,width:1000,height:700),display:false); window.displaysChanged()
        try expect(window.frame == NSRect(x:512,y:200,width:1000,height:700),"partly hidden: \(window.frame)")

        // A screen shorter than the least height: that gives way too, and comes back with the room.
        areas = [short]; window.displaysChanged()
        try expect(window.frame == NSRect(x:24,y:130,width:1000,height:480) && window.contentMinSize == NSSize(width:740,height:480),"on a short screen: \(window.frame), at least \(window.contentMinSize)")
        areas = [main]; window.displaysChanged()
        try expect(window.frame.size == size && main.visible.contains(window.frame) && window.contentMinSize == SafeWindow.least,"with room again: \(window.frame), at least \(window.contentMinSize)")
        areas = [display(0,0,700,500)]; WindowPlace.ask(typed:false); try opens("a screen smaller than the least size",areas[0],size)
        try expect(window.frame == areas[0].visible && window.contentMinSize == areas[0].visible.size,"not whole: \(window.frame)")
        // A size given to it on the short screen, by the person or by macOS's tiling, is its size: more room does not change it.
        areas = [short]; window.displaysChanged(); window.setFrame(NSRect(x:0,y:130,width:800,height:480),display:false)
        areas = [main]; window.displaysChanged()
        try expect(window.frame == NSRect(x:0,y:130,width:800,height:480),"a given size was changed: \(window.frame)")

        // What macOS says of a size that changes: it starts, it ends. `drag`: with the button of the mouse down, as by hand.
        @MainActor func resizes(from: NSRect,to: NSRect,drag: Bool) {
            window.setFrame(from,display:false)
            WindowPlace.pressed = { drag }; window.stage.viewWillStartLiveResize(); WindowPlace.pressed = { false }
            window.setFrame(to,display:false); window.stage.viewDidEndLiveResize()
        }
        let at = NSRect(x:100,y:100,width:1000,height:700)
        // Zoom and every animated change keep nothing, though macOS reports them the same way. Nor does an end without a start.
        resizes(from:at,to:main.visible,drag:false); try expect(WindowPlace.size == size,"Zoom was kept: \(String(describing:WindowPlace.size))")
        resizes(from:at,to:NSRect(x:100,y:100,width:1200,height:700),drag:false); try expect(WindowPlace.size == size,"an animated change was kept")
        window.setFrame(NSRect(x:0,y:53,width:756,height:896),display:false); window.stage.viewDidEndLiveResize(); try expect(WindowPlace.size == size,"tiling was kept")
        // Neither does the button being down while macOS moves and resizes it at once, nor a click on an edge.
        resizes(from:at,to:NSRect(x:300,y:60,width:800,height:600),drag:true); resizes(from:at,to:at,drag:true); try expect(WindowPlace.size == size,"no drag of an edge, and kept")
        // An edge, both sides with Option, and a corner.
        resizes(from:at,to:NSRect(x:50,y:100,width:1050,height:700),drag:true); try expect(WindowPlace.size == NSSize(width:1050,height:700),"the left edge: \(String(describing:WindowPlace.size))")
        resizes(from:at,to:at.insetBy(dx:-60,dy:-20),drag:true); try expect(WindowPlace.size == NSSize(width:1120,height:740),"with Option: \(String(describing:WindowPlace.size))")
        let large = NSSize(width:1300,height:800)
        resizes(from:at,to:NSRect(x:100,y:0,width:1300,height:800),drag:true)
        // On a short screen: the height it forced is not the person's, the width they drag is.
        areas = [short]; WindowPlace.ask(typed:false); try opens("a corner, then a short screen",short,large)
        let forced = window.frame
        resizes(from:forced,to:NSRect(x:50,y:130,width:900,height:480),drag:true)
        try expect(WindowPlace.size == large,"moved and resized at once was kept")
        resizes(from:forced,to:NSRect(x:forced.minX,y:forced.minY,width:900,height:480),drag:true)
        try expect(forced.height == 480 && WindowPlace.size == NSSize(width:900,height:800),"the forced height was kept: \(String(describing:WindowPlace.size))")
        areas = [main]; window.displaysChanged()
        try expect(window.frame.size == NSSize(width:900,height:800),"not the earlier height with room again: \(window.frame)")
        resizes(from:at,to:NSRect(x:100,y:0,width:1300,height:800),drag:true)
        try expect(WindowPlace.size == large && UserDefaults.standard.string(forKey:"NSWindow Frame TouchSafe") == nil,"kept \(String(describing:WindowPlace.size))")
        areas = [short]; WindowPlace.ask(typed:false); try opens("the chosen size on a short screen",short,large)
        areas = [main]; WindowPlace.ask(typed:false); try opens("the chosen size with room",main,large)

        // From the Dock and in full screen macOS places it, also when the displays change.
        window.setFrameOrigin(NSPoint(x:20,y:-400)); let before = window.frame
        (window.up,window.inDock) = (true,true); window.displaysChanged()
        window.up = false; window.open()
        try expect(window.frame == before && window.fromDock == 1,"a window from the Dock was moved")
        (window.up,window.full) = (false,true); window.open(); window.displaysChanged()
        try expect(window.frame == before,"a full screen window was moved: \(window.frame)")
        resizes(from:at,to:NSRect(x:100,y:100,width:900,height:700),drag:true)
        try expect(window.frame.width == 900 && WindowPlace.size == large,"the size in full screen was kept: \(window.frame) \(String(describing:WindowPlace.size))")
        window.full = false; window.setFrame(before,display:false)
        // Closed while the displays change: placed when it opens, not before.
        window.up = false; window.displaysChanged(); try expect(window.frame == before,"a closed window was moved")
        // Nothing saved, or something that is no size: the usual one.
        for odd in [nil,[0,0],[Double.nan,700],[900]] as [[Double]?] {
            UserDefaults.standard.set(odd,forKey:"windowSize"); try opens("\(String(describing:odd))",main,usual)
        }
        // The app itself opens it no other way, asks for the screen each time, and lets macOS keep no place.
        for name in try FileManager.default.contentsOfDirectory(atPath:"Mac") where name.hasSuffix(".swift") {
            let code = try String(contentsOfFile:"Mac/"+name,encoding:.utf8)
            try expect(!code.contains("AutosaveName") && !code.contains(".center()") && (name == "Stage.swift" || !code.contains("makeKeyAndOrderFront(")) && (name == "WindowPlace.swift" || !code.contains("NSScreen")),"\(name) opens the window its own way")
        }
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
private func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath:url.path) }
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
