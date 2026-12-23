import AppKit
import PhotosUI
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
    override func setFrame(_ new: NSRect,display: Bool) { at = new; framed() }
    override func setFrameOrigin(_ point: NSPoint) { at = NSRect(origin:point,size:frame.size); framed() }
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
// macOS's side of Import from iPhone, as it is in SidecarUI of macOS 27.3: a submenu in place of the app's item, and the command
// that is chosen there runs until the iPhone answers. Whoever has the keys then is asked for a taker once the picture is here.
@MainActor private final class NearbyPhone: NSObject {
    let window: NSWindow, board = NSPasteboard.withUniqueName(), menu = NSMenu(title:"iPhone")
    private(set) var waiting = 0, alerts = 0
    private var came: [Int:Bool] = [:]
    init(_ window: NSWindow,_ file: NSMenu?,_ picture: Data) {
        self.window = window
        super.init()
        board.clearContents(); board.setData(picture,forType:.init(UTType.jpeg.identifier))
        let take = NSMenuItem(title:"Take Photo",action:#selector(importFromDevice(_:)),keyEquivalent:""); take.target = self
        menu.addItem(take)
        if let place = file?.items.first(where:{ $0.identifier == NSMenuItem.importFromDeviceIdentifier }) { place.submenu = menu; place.isEnabled = true }
    }
    // Chosen in the menu, from an event as in the app, so that everything else goes on while it waits.
    func choose() async throws {
        let before = waiting
        RunLoop.main.perform { [self] in MainActor.assumeIsolated { menu.performActionForItem(at:0) } }
        for _ in 0..<500 where waiting == before { try await Task.sleep(for:.milliseconds(10)) }
        try expect(waiting == before+1,"Take Photo did not begin")
    }
    // The newest one that waits is answered: with its picture, or canceled.
    func answers(_ picture: Bool = true) async throws {
        let before = waiting
        came[before] = picture
        for _ in 0..<500 where waiting == before { try await Task.sleep(for:.milliseconds(10)) }
        try expect(waiting == before-1,"Take Photo did not end")
    }
    @objc private func importFromDevice(_ sender: Any?) {
        waiting += 1
        let mine = waiting, asker = window.firstResponder ?? window
        while came[mine] == nil { RunLoop.current.run(mode:.default,before:Date(timeIntervalSinceNow:0.01)) }
        defer { waiting -= 1 }
        guard came.removeValue(forKey:mine) == true else { return }
        let taker = asker.validRequestor(forSendType:nil,returnType:.init(UTType.jpeg.identifier)) as? any NSServicesMenuRequestor
        if taker?.readSelection?(from:board) != true { alerts += 1 }        // macOS shows an alert with an error of its own
    }
    deinit { MainActor.assumeIsolated { board.releaseGlobally() } }
}
// A display, and what a menu bar on top and a Dock on one side leave of it.
private func display(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,bar: CGFloat = 25,left: CGFloat = 0,right: CGFloat = 0,dock: CGFloat = 0) -> ScreenArea {
    ScreenArea(frame:CGRect(x:x,y:y,width:w,height:h),visible:CGRect(x:x+left,y:y+dock,width:w-left-right,height:h-dock-bar))
}

private struct PhotoPage: View {
    @MainActor @Observable final class Box { var panel = SystemPanel(); var used = 0 }
    @Bindable var box: Box
    var body: some View { Color.clear.choosesPhoto($box.panel) { _ in box.used += 1 } }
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
    await test("T-662 on the Mac an answer that comes after a lock, or in the next opening, reads and writes nothing: Choose a File, Save as a File for a picture and for a file, and the end of AirDrop; in its own opening each works") {
        let place = try scratchFolder(), given = place.appendingPathComponent("Given.pdf")
        try DemoFiles.pdf.write(to:given)
        func there(_ file: URL) -> Bool { FileManager.default.fileExists(atPath:file.path) }
        enum How: CaseIterable { case own, locked, again }
        for how in How.allCases {
            let o = await Offscreen(); defer { o.close() }
            let m = o.model, item = m.items.first { !$0.pictures.isEmpty && !$0.guardsPictures }!
            @MainActor func file(_ name: String) throws -> OpenedFile {
                try FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:name,type:"com.adobe.pdf",size:7)),in:item.id,scratch:m.phone.scratch())
            }
            @MainActor func then() async throws {
                if how == .own { return }
                m.lock(); try expect(!m.isOpen,"not locked")
                if how == .again { await m.unlock(); await o.until("open again") { m.isOpen && !m.showsCover } }
            }
            // Nothing of the answer: no form, no page, no words, and what the next opening shares stays.
            @MainActor func quiet(_ what: String,_ target: URL? = nil) async throws {
                for _ in 0..<5 { try await Task.sleep(for:.milliseconds(10)) }
                try expect(m.form == nil && m.path.isEmpty && m.banner == nil && m.notice == nil,"\(what), \(how): form \(m.form != nil), \(m.path.count) pages, \(m.banner?.text ?? "") \(m.notice?.title ?? "")")
                if let target { try expect(!there(target),"\(what), \(how): a file was written") }
            }
            @MainActor func fresh() { m.path = []; m.form = nil; m.sharing = nil }
            if !m.isOpen { throw Failed(message:"not open") }

            fresh(); var picks = StandInWays.picks
            o.desk.chooseFile(); try expect(StandInWays.picks == picks+1,"no panel")
            try await then()
            StandInWays.pick?(given)
            if how == .own { await o.until("the form") { m.form != nil }; try expect(m.form != nil,"the chosen file is lost") } else { try await quiet("Choose a File") }

            if !m.isOpen { await m.unlock() }
            fresh(); m.path = []
            guard let packet = Packet(try await m.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
            let picture = place.appendingPathComponent("\(how).jpg")
            o.desk.saveFile(packet); try await then(); StandInWays.pick?(picture)
            if how == .own { await o.until("the copy") { m.banner != nil }; try expect((try Data(contentsOf:picture)) == packet.jpeg && m.banner?.text == "Saved as a file","the picture was not saved") } else { try await quiet("Save a picture",picture) }

            for (what,target) in [("Save a file",place.appendingPathComponent("\(how).pdf")),("Cancel",nil)] as [(String,URL?)] {
                if !m.isOpen { await m.unlock() }
                fresh()
                let old = try file("Lease.pdf"); picks = StandInWays.picks
                m.sharing = .file(old); o.desk.saveFile(old); try expect(StandInWays.picks == picks+1,"no panel")
                try await then()
                let new = how == .again ? try file("Deed.pdf") : nil
                if let new { m.sharing = .file(new) }
                StandInWays.pick?(target)
                if how == .own { await o.until("the copy") { m.sharing == nil && target.map(there) != false }; try expect(m.sharing == nil && target.map(there) != false,"\(what): not saved, or the question stayed") }
                else { try await quiet(what,target); try expect(m.sharing == new.map(Sharing.file) && new.map { there($0.url) } != false,"\(what), \(how): it closed what the next opening shares") }
                try expect(!there(old.url),"\(what), \(how): the decrypted copy stayed")
            }

            if !m.isOpen { await m.unlock() }
            fresh()
            let sent = try file("Sent.pdf")
            m.sharing = .file(sent); await o.settle(); let taking = try await o.choose("AirDrop")
            try await then()
            let next = how == .again ? try file("Next.pdf") : nil
            if let next { m.sharing = .file(next) }
            taking.shared()
            try expect(m.sharing == next.map(Sharing.file),"AirDrop, \(how): it closed what the next opening shares")
        }
    }
    await test("T-780 a picture from a nearby iPhone goes into the form or the item it was asked for, however late it comes and whatever menu was opened meanwhile; when that is not open anymore, or TouchSafe locked, it is dropped with a word; two that wait do not change places") {
        let o = await Offscreen(); defer { o.close() }
        let m = o.model, cards = m.items.filter { $0.kind == .card && !$0.guardsPictures }, one = cards[0].id, two = cards[1].id
        let file = Menus(o.desk).bar().items.compactMap(\.submenu).first { $0.title == "File" }!
        let phone = NearbyPhone(o.window,file,try DemoPictures.card(Demo.full[0],.front))
        @MainActor func opensFile() { file.delegate?.menuWillOpen?(file) }
        @MainActor func asks() async throws { opensFile(); try await phone.choose() }
        @MainActor func fresh() async { if !m.isOpen { await m.unlock() }; await o.until("no cover") { m.isOpen && !m.showsCover }; m.form = nil; m.notice = nil; m.path = []; await o.turn() }
        @MainActor func form(_ id: UUID) async throws -> CardForm { m.form = nil; m.edit(id); await o.turn(); guard let form = m.form else { throw Failed(message:"no form") }; return form }
        @MainActor func comes(_ what: String,into form: CardForm?) async throws {
            await o.until(what,seconds:10) { m.form?.cutting != nil }
            try expect(m.form?.cutting != nil && (form == nil || m.form === form),"\(what): not in its form")
            try expect(m.notice == nil && phone.alerts == 0,"\(what): \(m.notice?.title ?? "") \(phone.alerts) alerts")
        }
        @MainActor func dropped(_ what: String,_ words: String) async throws {
            for _ in 0..<8 { try await Task.sleep(for:.milliseconds(10)) }
            try expect(m.form?.cutting == nil && m.form?.hasWork != true,"\(what): it went into the wrong form")
            try expect(m.notice?.title == "The picture was not added" && m.notice?.text.contains(words) == true,"\(what): said \(m.notice?.title ?? "nothing") \(m.notice?.text ?? "")")
            try expect(phone.alerts == 0,"\(what): macOS says an error of its own")
        }

        // Its own form, with the menu opened again meanwhile, and with another app in front when it comes.
        await fresh(); var first = try await form(one); try await asks(); opensFile(); try await phone.answers(); try await comes("the same form",into:first)
        await fresh(); first = try await form(one); try await asks(); o.watch.otherAppInFront(); try await phone.answers()
        try await comes("behind another app",into:first); m.moved(to:.active)
        // Another form is open now.
        await fresh(); _ = try await form(one); try await asks(); let other = try await form(two); opensFile(); try await phone.answers()
        try await dropped("another form","is not open anymore"); try expect(m.form === other,"the other form went away")
        // From the page of an item: to that item, though another one is open now, and not into a form that was opened since.
        await fresh(); m.path = [one]; await o.turn(); try await asks(); m.path = [two]; opensFile(); await o.turn(); try await phone.answers()
        try await comes("the page of an item",into:nil); try expect(m.form?.item.id == one,"the form of the item that is open now")
        await fresh(); m.path = [one]; await o.turn(); try await asks(); _ = try await form(two); try await phone.answers(); try await dropped("a form since","is not open anymore")
        // For something new.
        await fresh(); try await asks(); m.edit(two); await o.turn(); try await phone.answers(); try await dropped("something new","is not open anymore")
        await fresh(); try await asks(); m.path = [two]; await o.turn(); try await phone.answers()
        await o.until("the new form",seconds:10) { m.form != nil }; try expect(m.form?.isNew == true && m.form?.picksKind == true && m.notice == nil,"no new item, but \(m.form?.item.shownTitle ?? "nothing")")
        // The form still cuts the picture before it: it comes after that one.
        await fresh(); first = try await form(one); try await asks()
        let photo = try DemoPictures.card(Demo.full[1],.back)
        await m.cut(photo,into:first); try await phone.answers()
        for _ in 0..<10 { try await Task.sleep(for:.milliseconds(10)) }
        try expect(first.cutting?.data == photo,"it took the place of the picture that is being cut")
        first.cutting = nil; try await comes("after the cut",into:first); try expect(first.cutting?.data != photo,"the wrong picture")
        // Two that wait: the newer one is answered first, as macOS does it, and each goes where it was asked.
        await fresh(); _ = try await form(one); try await asks(); let second = try await form(two); try await asks()
        try await phone.answers(); try await comes("the second of two",into:second)
        second.cutting = nil; try await phone.answers(); try await dropped("the first of two","is not open anymore")
        // Canceled on the iPhone: nothing at all.
        await fresh(); try await asks(); try await phone.answers(false); await o.turn(); try expect(m.form == nil && m.notice == nil,"something came of nothing")
        // A lock: in the next opening, with the menu opened again, and while it is still locked. Then the word waits for the unlock.
        await fresh(); _ = try await form(one); try await asks(); m.lock(); await fresh(); m.edit(two); await o.turn(); opensFile(); try await phone.answers()
        try await dropped("the next opening","locked")
        await fresh(); try await asks(); m.lock(); try await phone.answers(); await o.turn()
        try expect(m.form == nil && m.notice == nil && phone.alerts == 0 && !m.isOpen,"while locked: \(phone.alerts) alerts")
        await m.unlock(); await o.until("the word",seconds:10) { m.notice != nil }; try await dropped("while locked","locked"); try expect(m.form == nil,"a form after a lock")
        // Scan Documents can bring a PDF, which is kept as a file.
        await fresh(); first = try await form(one); let shots = first.shots.count
        phone.board.clearContents(); phone.board.setData(DemoFiles.pdf,forType:.init(UTType.pdf.identifier))
        try await asks(); try await phone.answers(); await o.until("the scan",seconds:10) { first.shots.count > shots }
        try expect(first.shots.last?.file?.name == "Scan.pdf" && first.shots.count == shots+1 && phone.alerts == 0,"the scan is lost: \(first.shots.count-shots)")
        // A macOS that hands it over after the command: after two requests nobody can tell whose it is, after one it is clear.
        phone.board.clearContents(); phone.board.setData(photo,forType:.init(UTType.jpeg.identifier))
        await fresh(); _ = try await form(one); try await asks(); try await phone.answers(false); try await asks(); try await phone.answers(false); _ = try await form(two)
        try expect(o.window.stage.readSelection(from:phone.board),"not taken"); try await dropped("one of two after the command","again")
        await fresh(); first = try await form(one); try await asks(); try await phone.answers(false)
        try expect(o.window.stage.readSelection(from:phone.board),"not taken"); try await comes("after the command",into:first)
    }
    await test("T-781 on the Mac a file that is chosen in the panel goes into the form or the item it was asked for too, and is dropped with a word when that is not open anymore") {
        let given = try scratchFolder().appendingPathComponent("Given.pdf"); try DemoFiles.pdf.write(to:given)
        let o = await Offscreen(); defer { o.close() }
        let m = o.model, cards = m.items.filter { $0.kind == .card && !$0.guardsPictures }, one = cards[0].id, two = cards[1].id
        for what in ["its form","another form","the item","a form since"] {
            m.form = nil; m.notice = nil; m.path = [one]; await o.turn()
            if what.hasSuffix("form") { m.edit(one); await o.turn() }
            o.desk.chooseFile()
            if what == "another form" { m.form = nil; m.edit(two) } else if what == "a form since" { m.edit(two) } else if what == "the item" { m.path = [two] }
            await o.turn()
            let before = m.form?.shots.count ?? cards[0].photos.count
            StandInWays.pick?(given)
            if what == "its form" || what == "the item" {
                await o.until(what,seconds:10) { m.form?.shots.contains { $0.file?.name == "Given.pdf" } == true }
                try expect(m.form?.item.id == one && m.form?.shots.count == before+1 && m.notice == nil,"\(what): \(m.form?.item.shownTitle ?? "no form"), \(m.notice?.title ?? "")")
            } else {
                await o.until("the word, \(what)",seconds:10) { m.notice != nil }
                try expect(m.form?.item.id == two && m.form?.shots.count == before && m.form?.hasWork == false && m.notice?.title == "The file was not added","\(what): \(m.form?.shots.count ?? 0) of \(before), said \(m.notice?.title ?? "nothing")")
            }
        }
    }
    await test("T-669 on the Mac every lock, whatever its reason, empties the search, its pills and a file that waits for a kind") {
        let given = try scratchFolder().appendingPathComponent("Given.pdf"); try DemoFiles.pdf.write(to:given)
        // Lock in the menu, the removal on another device, quitting and the app's own lock all end in AppModel.lock; the Watch has its own ways.
        for (name,lock) in [("the app's own lock",{ (o:Offscreen) in o.model.lock() }),("left",{ $0.watch.left() }),("sleep",{ o in o.workspace.post(name:NSWorkspace.willSleepNotification,object:nil) })] as [(String,@MainActor (Offscreen) -> Void)] {
            let o = await Offscreen(); defer { o.close() }
            o.desk.query = "harbor"; _ = o.desk.search.endText(); o.desk.query = "alex"
            try expect(!o.desk.search.isEmpty && !o.desk.search.pills.isEmpty,"nothing to forget")
            await o.desk.take(.new) { try Incoming.any(given) }
            try expect(o.model.form?.picksKind == true,"no file waits for a kind")
            lock(o)
            try expect(!o.model.isOpen && o.desk.search.isEmpty && o.desk.search.pills.isEmpty && o.desk.query.isEmpty,"\(name): the search stayed: \(o.desk.query) \(o.desk.search.pills.count)")
            try expect(o.model.form?.problem == CardForm.dropped && o.desk.rows.isEmpty,"\(name): the file is gone without a word, or the rows stayed")
            o.model.moved(to:.active); await o.model.unlock(); await o.until("open") { o.model.isOpen && !o.model.showsCover }; await o.turn()
            try expect(o.says(CardForm.dropped),"\(name): the page does not say it")
            o.model.form?.pick(.passport); await o.turn(); try expect(o.model.form?.shots.isEmpty == true && o.says(CardForm.dropped),"\(name): the file came after all, or the words went")
        }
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
            StandInWays.answer?(copy); await o.until("the end of the copy") { !ends().isEmpty }
            try expect(ends() == [.saved] && (try Data(contentsOf:copy)) == sealed,"not the same bytes, or not once: \(ends())")
            StandInWays.answer?(place.appendingPathComponent("twice."+file.pathExtension))
            try expect(ends() == [.saved] && !there(place.appendingPathComponent("twice."+file.pathExtension)),"a second answer did something")
            o.model.erase(file)
            try expect(!there(file) && there(copy),"the copy here stays, or the saved one went")
            // Saved again over it: the panel asked first, so it is replaced.
            try Data("older".utf8).write(to:copy)
            let next = try o.model.keep(sealed,named:name), again = save(next)
            StandInWays.answer?(copy); await o.until("the end of the copy") { !again().isEmpty }
            try expect(again() == [.saved] && (try Data(contentsOf:copy)) == sealed,"an existing file was not replaced")
            o.model.erase(next)
        }
        let file = try o.model.keep(sealed,named:ShareRules.shareFileName), canceled = save(file)
        StandInWays.answer?(nil)
        try expect(canceled() == [.closed] && there(file),"Cancel: \(canceled())")
        // A save that fails says so, and leaves a file already there as it was.
        let nowhere = save(file)
        StandInWays.answer?(place.appendingPathComponent("no such folder/"+ShareRules.shareFileName)); await o.until("the end of the copy") { !nowhere().isEmpty }
        guard case .failed(let why)? = nowhere().first else { throw Failed(message:"a save into a missing folder: \(nowhere())") }
        try expect(why.hasPrefix("The file was not saved.") && nowhere().count == 1,"the words are \(why)")
        let other = place.appendingPathComponent("Notes.txt"), wrong = save(file)
        try Data("mine".utf8).write(to:other)
        StandInWays.answer?(other); await o.until("the end of the copy") { !wrong().isEmpty }
        try expect(wrong() == [.failed("The file was not saved. Its name must end in .touchsafe-share.")] && (try Data(contentsOf:other)) == Data("mine".utf8),"saved without its ending: \(wrong())")
        let closed = place.appendingPathComponent("Closed",isDirectory:true), old = closed.appendingPathComponent(ShareRules.shareFileName), locked = save(file)
        try FileManager.default.createDirectory(at:closed,withIntermediateDirectories:true); try Data("mine".utf8).write(to:old)
        try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:closed.path)
        StandInWays.answer?(old); await o.until("the end of the copy") { !locked().isEmpty }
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
            try await o.choose("Save as File…")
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
        try await o.choose("Save as File…")
        o.watch.awayWait = 0.1; o.watch.inFront = { false }
        o.watch.otherAppInFront()
        try await Task.sleep(for:.milliseconds(400))
        try expect(o.model.people.page == .people && o.model.people.cardFile == file && StandInWays.closed == closed,"a click-away closed the page or the panel")
        // Nobody touches anything for longer than the three minutes.
        let start = o.clock.now
        for later in stride(from:100.0,through:700,by:100) { o.clock.now = start+later; o.watch.tick() }
        try expect(o.model.isOpen && o.model.settings && o.model.people.cardFile == file,"locked while the panel was open")
        let copy = place.appendingPathComponent("kept."+file.pathExtension), sealed = try Data(contentsOf:file)
        // The next look at the app in front comes after what the page says was read here.
        o.watch.awayWait = 60; o.watch.otherAppInFront()
        StandInWays.answer?(copy); await o.until("the end of the copy") { !o.model.people.picking }
        try expect((try Data(contentsOf:copy)) == sealed && o.model.people.cardSaved && !there(file) && !o.model.stepRuns,"not saved after another app was in front")
        // The step is over: the click-away closes the page, and the minutes count again.
        o.watch.awayWait = 0.1; o.watch.otherAppInFront()
        await o.until("the page closed after the save") { o.model.people.page == nil }
        try expect(o.model.people.page == nil && o.model.settings && there(copy),"the page stayed after the save")
        o.clock.now = start+700+181; o.watch.tick()
        try expect(!o.model.isOpen && there(copy),"never idle again, or the saved copy went")
    }
    await test("T-663 a copy to a slow drive never stops the Mac: the window goes on, nothing locks for want of use, a lock waits for nothing; a sending that ended before the copy began writes nothing, one that ends in the middle leaves the whole file; the end is told once, and never in the next opening") {
        // A drive that waits: it stops at the reading of the sealed file, or at the writing of the copy, until it is let go.
        final class Slow: @unchecked Sendable {
            private let lock = NSLock(), door = DispatchSemaphore(value:0)
            private var at: String?, main = false
            var waiting: String? { lock.withLock { at } }
            var onMain: Bool { lock.withLock { main } }
            func stop(_ name: String) { lock.withLock { at = name; if Thread.isMainThread { main = true } }; _ = door.wait(timeout:.now()+60) }
            func go() { lock.withLock { at = nil }; door.signal() }
            func disk(_ name: String,fails: Bool = false) -> SafeCopy.Disk {
                SafeCopy.Disk(read:{ let data = try Data(contentsOf:$0); if name == "read", $0.path.contains(ShareRules.folderPrefix) { self.stop(name) }; return data },
                              write:{ if name == "write" { self.stop(name) }; if fails { throw CocoaError(.fileWriteOutOfSpace) }; try $0.write(to:$1,options:.atomic) })
            }
        }
        defer { SafeCopy.disk = SafeCopy.Disk() }
        let place = try scratchFolder()
        enum End: String, CaseIterable { case none, lock, again, page, time }
        for at in ["read","write"] { for end in End.allCases { for fails in [false,true] where !fails || at == "write" {
            let what = "at \(at), \(end.rawValue)\(fails ? ", a full drive" : "")", o = await Offscreen(.full), slow = Slow(); defer { o.close() }
            if end == .time { o.model.people.life = .seconds(1) }
            await o.model.showPeople(.shareSent)
            await o.until("the share") { o.model.people.outgoing != nil }; await o.turn()
            guard let file = o.model.people.outgoing else { throw Failed(message:"\(what): no share") }
            let sealed = try Data(contentsOf:file), copy = place.appendingPathComponent(UUID().uuidString+"."+file.pathExtension)
            // A file is there already, and the panel asked: it stays whole until the new one takes its place.
            try Data("older".utf8).write(to:copy)
            SafeCopy.disk = slow.disk(at,fails:fails)
            try await o.choose("Save as File…"); StandInWays.answer?(copy)
            await o.until("the slow drive") { slow.waiting == at }
            try expect(slow.waiting == at && !slow.onMain,"\(what): not reached, or on the main thread")
            StandInWays.answer?(place.appendingPathComponent("twice."+file.pathExtension))
            if end != .time {
                let start = o.clock.now
                for later in stride(from:100.0,through:700,by:100) { o.clock.now = start+later; o.watch.tick() }
                await o.turn()
                try expect(o.model.isOpen && o.model.people.picking && o.model.people.copying && o.model.people.outgoing == file && o.works.count == 1,"\(what): it locked, or the page went, while the copy was made")
                try expect(o.spoken().contains { $0.label == PeopleWords.chooseWay },"\(what): the page is gone")
            }
            switch end {
            case .none: break
            case .lock: o.model.lock()
            case .again: o.model.lock(); await o.model.unlock(); await o.until("open again") { o.model.isOpen }; o.model.people.picking = true
            case .page:
                o.model.closeShare()
                // The page is gone, so the copy is no step at work anymore: the minutes count, and it goes on over this lock too.
                if at == "write", !fails { try expect(!o.model.stepRuns,"\(what): still a step"); let start = o.clock.now; o.clock.now = start+181; o.watch.tick(); try expect(!o.model.isOpen && slow.waiting == at,"\(what): it does not lock") }
            case .time: await o.until("the end of its time") { o.model.people.page == nil }
            }
            // All of this went on while the drive still waits.
            try expect(slow.waiting == at && (try Data(contentsOf:copy)) == Data("older".utf8),"\(what): the drive did not wait, so this proves nothing")
            let idle = end == .page && at == "write" && !fails
            try expect(o.model.isOpen == (end != .lock && !idle) && (end == .none || !there(file)),"\(what): the lock or the page waited for the copy")
            slow.go()
            await o.until("the end of the copy") { o.works.count == 0 }; await o.turn()
            let written = !fails && (end == .none || at == "write")
            try expect((try Data(contentsOf:copy)) == (written ? sealed : Data("older".utf8)),"\(what): \(written ? "the whole file is not there" : "something was written")")
            try expect(!there(place.appendingPathComponent("twice."+file.pathExtension)),"\(what): a second answer did something")
            // What the person is told
            let banner = o.model.banner?.text, notice = o.model.notice?.title, problem = o.model.people.problem
            switch end {
            case .none: try expect(fails ? problem?.hasPrefix("The file was not saved.") == true && o.model.people.outgoing == file : banner == "Saved a file for Jamie Rivera" && problem == nil,"\(what): it says \(banner ?? problem ?? "nothing")")
            case .lock, .again: try expect(banner == nil && notice == nil && problem == nil && o.model.people.picking == (end == .again),"\(what): the next opening hears \(banner ?? notice ?? "of it")")
            case .page, .time: try expect(at == "read" || idle ? banner == nil && notice == nil : fails ? notice == "The file was not saved" : banner == "Saved as a file","\(what): it says \(banner ?? notice ?? "nothing")")
            }
            if end != .again { try expect(!o.model.people.picking && !o.model.people.copying,"\(what): still at work") }
        } } }
    }
    await test("T-674 an item's own picture or file is copied beside the main thread too: a slow drive does not stop the window or a lock; a lock before the bytes were read writes nothing, one after it leaves the whole file, and the next opening hears nothing") {
        final class Slow: @unchecked Sendable {
            private let lock = NSLock(), door = DispatchSemaphore(value:0)
            private var at = false, main = false
            var waits: Bool { lock.withLock { at } }
            var onMain: Bool { lock.withLock { main } }
            func stop() { lock.withLock { at = true; if Thread.isMainThread { main = true } }; _ = door.wait(timeout:.now()+60) }
            func go() { lock.withLock { at = false }; door.signal() }
        }
        defer { SafeCopy.disk = SafeCopy.Disk() }
        let place = try scratchFolder(), bytes = Data((0..<9000).map { UInt8(truncatingIfNeeded:$0 &* 7) })
        for (at,isFile) in [("read",true),("write",true),("write",false)] { for how in ["own","lock","again"] {
            let what = "\(isFile ? "a file" : "a picture") at \(at), \(how)", o = await Offscreen(), slow = Slow(); defer { o.close() }
            let m = o.model, item = m.items.first { !$0.pictures.isEmpty && !$0.guardsPictures }!, target = place.appendingPathComponent(UUID().uuidString+(isFile ? ".pdf" : ".jpg"))
            SafeCopy.disk = SafeCopy.Disk(read:{ let data = try Data(contentsOf:$0); if at == "read", $0 != target { slow.stop() }; return data },write:{ if at == "write" { slow.stop() }; try $0.write(to:$1,options:.atomic) })
            var sealed = bytes, copy: OpenedFile?
            if isFile {
                copy = try FileCopies.write(bytes,of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Lease.pdf",type:"com.adobe.pdf",size:bytes.count)),in:item.id,scratch:m.phone.scratch())
                m.sharing = .file(copy!); o.desk.saveFile(copy!)
            } else {
                guard let packet = Packet(try await m.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
                sealed = packet.jpeg; o.desk.saveFile(packet)
            }
            StandInWays.pick?(target)
            await o.until("the slow drive") { slow.waits }; await o.turn()
            try expect(slow.waits && !slow.onMain && m.isOpen && !there(target) && o.works.count >= 1,"\(what): not reached, on the main thread, or quitting would cut it off")
            if at == "write", let copy { try expect(m.sharing == nil && !there(copy.url),"\(what): the decrypted copy stays although it was read") }
            if how != "own" { m.lock(); try expect(!m.isOpen && copy.map { there($0.url) } != true,"\(what): not locked, or the decrypted copy stayed") }
            if how == "again" { await m.unlock(); await o.until("open again") { m.isOpen } }
            try expect(slow.waits,"\(what): the lock waited for the drive"); slow.go()
            let whole = how == "own" || at == "write"
            await o.until("the end of the copy") { o.works.count == 0 && !Remembered.copyRuns }; await o.turn()
            try expect(whole ? (try? Data(contentsOf:target)) == sealed : !there(target),"\(what): \(whole ? "the whole file is not there" : "something was written")")
            try expect(m.banner?.text == (how == "own" ? "Saved as a file" : nil) && m.notice == nil && m.sharing == nil,"\(what): it says \(m.banner?.text ?? m.notice?.title ?? "nothing")")
        } }
    }
    await test("T-678 an answer to Touch ID counts as use: given long after the last key or click, it opens the vault for the whole three minutes") {
        let o = await Offscreen(); defer { o.close() }
        o.model.lock(); o.clock.now += 400                  // the question stood there all this time
        await o.model.unlock(); await o.until("open") { o.model.isOpen }
        o.watch.tick(); try expect(o.model.isOpen,"the next tick locks it at once")
        o.clock.now += 170; o.watch.tick(); try expect(o.model.isOpen,"locked before its time")
        o.clock.now += 11; o.watch.tick(); try expect(!o.model.isOpen,"never locked")
        // Another app came to the front with the question, and TouchSafe comes back after the answer.
        o.clock.now += 400; await o.model.unlock(); await o.until("open") { o.model.isOpen }
        o.watch.back(); try expect(o.model.isOpen,"coming back locks it at once")
    }
    await test("T-679 a copy lies in a folder of macOS until it is whole, never beside the file; nothing stays of it, and what an app that ended left there is erased at the next start") {
        let place = try scratchFolder(), target = place.appendingPathComponent("Card front.jpg"), bytes = Data((0..<9000).map { UInt8(truncatingIfNeeded:$0 &* 3) })
        func noted() -> [String] { UserDefaults.standard.stringArray(forKey:"copyFolders") ?? [] }
        for _ in 0..<2 {                // a new file, and over the one that is there
            try SafeCopy.place(bytes,target)
            try expect((try Data(contentsOf:target)) == bytes && noted().isEmpty && (try FileManager.default.contentsOfDirectory(atPath:place.path)) == ["Card front.jpg"],"left behind: \(noted())")
        }
        try? SafeCopy.place(bytes,place.appendingPathComponent("no such folder/Card.jpg")); try expect(noted().isEmpty,"a copy that failed stays: \(noted())")
        // As an app leaves it that ended in the middle
        let around = place.appendingPathComponent("NSIRD_TouchSafe_made-up",isDirectory:true), cut = around.appendingPathComponent(Remembered.newCopyName(),isDirectory:true)
        let other = place.appendingPathComponent("NSIRD_Mine",isDirectory:true), refused = place.appendingPathComponent("Refused",isDirectory:true), kept = refused.appendingPathComponent(Remembered.newCopyName(),isDirectory:true)
        for each in [cut,other,kept] { try FileManager.default.createDirectory(at:each,withIntermediateDirectories:true); try bytes.write(to:each.appendingPathComponent("Card.jpg")); Remembered.copyFolder(each,isThere:true) }
        let away = "/Volumes/No Such Drive/.TemporaryItems/NSIRD_TouchSafe_away/"+Remembered.newCopyName()
        Remembered.copyFolder(URL(fileURLWithPath:away),isThere:true)
        // A drive that refuses: nothing in this folder can be taken away.
        func allow(_ rights: Int) throws { for each in [kept,refused] { try FileManager.default.setAttributes([.posixPermissions:rights],ofItemAtPath:each.path) } }
        try allow(0o500); defer { try? allow(0o700) }
        do { let o = await Offscreen(); o.close() }
        Remembered.waitForErased(beside:cut)            // it goes on beside the start
        try expect(!there(cut) && !there(around) && there(other) && there(kept.appendingPathComponent("Card.jpg")) && Set(noted()) == [kept.path,away],"after the start: \(there(cut)), \(there(around)), \(there(other)), \(noted())")
        try allow(0o700)
        do { let o = await Offscreen(); o.close() }
        Remembered.waitForErased(beside:kept)
        try expect(!there(kept) && there(refused.deletingLastPathComponent()) && noted() == [away],"not tried again: \(noted())")
        UserDefaults.standard.set(nil,forKey:"copyFolders")
    }
    await test("T-673 a sending that a newer one took the place of may report late, and ends only itself: the newer file stays until its own report, for a share, a card and an item's own file, and nothing says it was shared") {
        let o = await Offscreen(.full); defer { o.close() }
        await o.model.showPeople(.shareSent)
        await o.until("the share") { o.model.people.outgoing != nil }; await o.turn()
        guard let file = o.model.people.outgoing else { throw Failed(message:"no share") }
        for (name,late) in [("sent",{ $0.shared() }),("canceled",{ $0.canceled() })] as [(String,@MainActor (StandInWays.Sent) -> Void)] {
            let first = try await o.choose("AirDrop"), second = try await o.choose("Messages")
            try expect(first.service !== second.service,"one sending")
            // The menu once more, and closed without a choice: Messages still has it.
            try await o.press(PeopleWords.chooseWay); StandInWays.menu?.dismiss()
            late(first); await o.turn()
            try expect(o.model.people.outgoing == file && there(file) && o.model.people.page != nil && o.model.banner == nil,"\(name): the late report ended the newer sending: \(o.model.banner?.text ?? "")")
            if name == "canceled" { second.shared(); await o.turn(); try expect(!there(file) && o.model.banner?.text == "Shared with Jamie Rivera","its own report does nothing: \(o.model.banner?.text ?? "")"); second.shared(); second.canceled() }
        }
        let item = o.model.items.first!
        @MainActor func copy(_ name: String) throws -> OpenedFile { try FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:name,type:"com.adobe.pdf",size:7)),in:item.id,scratch:o.model.phone.scratch()) }
        let one = try copy("One.pdf"), two = try copy("Two.pdf")
        o.model.sharing = .file(one); await o.settle(); let first = try await o.choose("AirDrop")
        o.model.sharing = .file(two); await o.settle(); let second = try await o.choose("AirDrop")
        try expect(there(two.url) && o.model.sharing == .file(two) && !there(one.url),"the newer file went when it was sent")
        first.shared(); try expect(there(two.url) && o.model.sharing == .file(two),"the late report took the newer file away")
        // Another way for the same file, while the first still has it, and a menu closed without a choice
        let third = try await o.choose("Messages"); try expect(there(two.url),"another way took the file away from it")
        try await o.press(PeopleWords.chooseWay); StandInWays.menu?.dismiss(); await o.turn(); second.shared()
        try expect(there(two.url) && o.model.sharing == .file(two),"a closed menu, or the way before, took the file away")
        third.shared(); try expect(!there(two.url) && o.model.sharing == nil,"its own report does nothing")
    }
    await test("T-672 the panels of the pages on every device: an answer speaks for the panel it was asked in, also when the same page has opened a newer one after a lock") {
        let place = try scratchFolder(), given = place.appendingPathComponent("given.touchsafe")
        try (Export.header+Data(count:100)).write(to:given)
        let o = await Offscreen(.full); defer { o.close() }
        let m = o.model
        // Import, the real page with its real button
        @MainActor func ask(_ button: String,_ ready: () -> Void) async throws -> (Result<URL,Error>) -> Void {
            ready(); await o.settle(); let before = StandInPanels.files.count
            try await o.press(button); await o.until("the panel") { StandInPanels.files.count > before }
            try expect(StandInPanels.files.count == before+1 && m.backup.picking,"\(button) opens \(StandInPanels.files.count-before) panels")
            return StandInPanels.files.last!
        }
        let importing = { m.settings = true; m.openImport() }, exporting = { m.settings = true; m.showBackup(.export,.ready(.demo)) }
        let old = try await ask("Choose File",importing)
        m.lock(); await o.turn(); old(.success(given)); await o.turn(); try expect(m.backup.source == nil && !m.isOpen,"locked: a file came in")
        await m.unlock(); await o.until("open") { m.isOpen }
        let new = try await ask("Choose File",importing)
        old(.success(given)); for _ in 0..<5 { await o.turn() }
        try expect(m.backup.source == nil && m.backup.stage == .asking && m.backup.problem == nil,"the answer of the old panel came in through the new one")
        new(.success(given)); await o.until("the file") { m.backup.source != nil }; try expect(m.backup.source != nil,"its own answer is lost: \(m.backup.problem ?? "")")
        m.settings = false
        // Export
        let oldPlace = try await ask("Save the File",exporting)
        m.lock(); await o.turn(); await m.unlock(); await o.until("open") { m.isOpen }
        let newPlace = try await ask("Save the File",exporting)
        oldPlace(.success(given)); await o.turn(); try expect(m.backup.stage == .ready(.demo),"the old panel says that the new file is saved")
        newPlace(.success(given)); await o.turn(); try expect(m.backup.stage == .stored(.demo),"its own answer is lost")
        m.settings = false
        // Photos: only the iPhone and the iPad have a page with it, so a page of its own stands in.
        let page = PhotoPage.Box(), window = NSWindow(contentRect:NSRect(x:0,y:0,width:100,height:100),styleMask:[],backing:.buffered,defer:true)
        window.isReleasedWhenClosed = false; window.contentView = NSHostingView(rootView:PhotoPage(box:page).environment(m)); defer { window.contentView = nil }
        @MainActor func photo() async throws -> (PhotosPickerItem) -> Void {
            let before = StandInPanels.photos.count
            page.panel.show(m); await o.until("the photo panel") { window.contentView?.layoutSubtreeIfNeeded(); return StandInPanels.photos.count > before }
            try expect(StandInPanels.photos.count == before+1,"no panel"); return StandInPanels.photos.last!
        }
        let one = PhotosPickerItem(itemIdentifier:"one"), first = try await photo()
        m.lock(); await o.turn(); await m.unlock(); await o.until("open") { m.isOpen }
        let second = try await photo()
        first(one); try expect(page.used == 0,"the old photo came in through the new panel")
        second(one); try expect(page.used == 1,"its own photo is lost")
    }
    await test("T-648 Save as File… is in all three places, after the ways of the system, and each says what is true: a saved share is not shared, a card sent back is on its way only once it was sent, and a save that failed says why") {
        let place = try scratchFolder()
        @MainActor func saves(_ o: Offscreen,_ file: URL,_ note: String) async throws {
            await o.turn(); if StandInWays.menu == nil { try await o.press(PeopleWords.chooseWay) }
            try expect(StandInWays.menu?.titles == ["AirDrop","Messages","Mail","Add to Photos","Save as File…"],"the ways are \(StandInWays.menu?.titles ?? [])")
            // First a save that fails, then a Cancel, then one that works.
            try await o.choose("Save as File…")
            try expect(StandInWays.note == note,"the panel says \(StandInWays.note)")
            StandInWays.answer?(place.appendingPathComponent("nowhere/"+file.lastPathComponent)); await o.until("the end of the copy") { !o.model.people.picking }; await o.turn()
            try expect(o.model.people.problem?.hasPrefix("The file was not saved.") == true && o.says("The file was not saved.") && there(file),"a failed save says \(o.model.people.problem ?? "nothing")")
            try await o.choose("Save as File…")
            try expect(o.model.people.problem == nil,"the old problem stayed")
            StandInWays.answer?(nil)
            try expect(there(file) && o.model.people.problem == nil,"Cancel ended the sending")
            let sealed = try Data(contentsOf:file), copy = place.appendingPathComponent(UUID().uuidString+"."+file.pathExtension)
            try await o.choose("Save as File…"); StandInWays.answer?(copy); await o.until("the end of the copy") { !o.model.people.picking }; await o.turn()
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
        try await o.choose("Messages").canceled(); await o.turn()
        try expect(!o.says("on its way") && o.says(PeopleWords.savedBackNote("Riley Chen")),"on its way after a canceled send")
        try await saves(o,o.model.people.cardFile!,PeopleWords.saveCardNote)
        try expect(!o.says("on its way") && o.says(PeopleWords.savedBackNote("Riley Chen")) && o.says(PeopleWords.cardSaved),"a saved card sent back: \(o.spoken().map(\.label).filter { $0.count > 30 })")
        // The same reply once more, by AirDrop: now it is on its way.
        try await o.press("Send Again"); await o.until("the menu") { StandInWays.menu != nil }; try await o.choose("AirDrop").shared(); await o.turn()
        try expect(o.says(PeopleWords.sentBackNote("Riley Chen")) && !o.says(PeopleWords.cardSaved),"a card that was sent says it is saved")
        o.model.closeCard()

        await o.model.showPeople(.shareSent)
        await o.until("the share") { o.model.people.outgoing != nil }; await o.turn()
        try expect(o.says("The copy here is erased in ") && o.says("24 hours"),"the page does not say which copy goes")
        try await saves(o,o.model.people.outgoing!,PeopleWords.saveShareNote("Jamie Rivera"))
        try expect(o.model.people.page == nil && o.model.banner?.text == "Saved a file for Jamie Rivera","a saved share says \(o.model.banner?.text ?? "nothing")")
    }
    await test("T-649 the system's share menu opens by itself with exactly the one file or picture, from a view of the vault window, with every way of the system and then the app's own: Send My Card, Send Your Card Back, Share via TouchSafe, Share on a picture and on a file; each end is told once") {
        let o = await Offscreen(.full); defer { o.close() }
        @MainActor func opens(_ what: String,_ own: [String],_ right: ([Any]) -> Bool,_ begin: () async throws -> Void) async throws -> StandInWays.Menu {
            let before = StandInWays.menus.count
            try await begin()
            let menu = try await o.menu(what,after:before); await o.turn()
            try expect(StandInWays.menus.count == before+1,"\(what): \(StandInWays.menus.count-before) menus")
            try expect(menu.items.count == 1 && right(menu.items),"\(what): it gets \(menu.items)")
            // The view is in the window after every change of the page, and the same one.
            try expect(menu.view.window === o.window && menu.view.superview === o.window.contentView && o.window.contentView!.bounds.contains(menu.view.frame),"\(what): it opens from \(menu.view)")
            // Everything the system offers, the photo library too, but not a Copy that stays.
            try expect(menu.titles == ["AirDrop","Messages","Mail","Add to Photos"]+own,"\(what): the ways are \(menu.titles)")
            try expect(o.model.menuOpen && o.model.stepRuns,"\(what): an open menu is not use")
            return menu
        }
        // A card: the menu closed, and a way that was canceled, end nothing. Sent, it is erased.
        var menu = try await opens("Send My Card",["Save as File…"],{ ($0.first as? QuietFile)?.url == o.model.people.cardFile }) { await o.model.showPeople(.sendCard) }
        var file = o.model.people.cardFile!
        try expect(file.pathExtension == ShareRules.cardExtension,"not a card: \(file)")
        menu.dismiss(); await o.turn()
        try expect(!o.model.menuOpen && !o.model.stepRuns && there(file) && o.model.people.cardFile == file && !o.model.people.cardSent,"a closed menu ended it")
        menu = try await opens("the button",["Save as File…"],{ ($0.first as? QuietFile)?.url == file }) { try await o.press(PeopleWords.chooseWay) }
        try menu.choose("Mail").canceled(); await o.turn()
        try expect(there(file) && o.model.people.cardFile == file && !o.model.people.cardSent,"a canceled send ended it")
        let sent = try await o.choose("AirDrop")
        try expect(sent.window === o.window && sent.service.subject == file.deletingPathExtension().lastPathComponent,"AirDrop hangs on \(String(describing:sent.window)), \(sent.service.subject ?? "no subject")")
        sent.shared(); try expect(!there(file) && o.model.people.cardFile == nil && o.model.people.cardSent,"the card stayed after it was sent")
        // Send Again makes a new file, and its menu opens by itself.
        menu = try await opens("Send Again",["Save as File…"],{ ($0.first as? QuietFile)?.url == o.model.people.cardFile }) { try await o.press("Send Again") }
        try expect(!o.model.people.cardSent && o.model.people.cardFile != file,"still sent, or the old file")
        menu.dismiss(); o.model.settings = false

        menu = try await opens("Send Your Card Back",["Save as File…"],{ ($0.first as? QuietFile)?.url == o.model.people.cardFile }) { await o.model.showPeople(.cardSent) }
        file = o.model.people.cardFile!
        try menu.choose("Messages").shared(); await o.turn(); try expect(!there(file) && o.model.people.page == .card,"the reply stayed after it was sent")
        o.model.closeCard()

        menu = try await opens("Share via TouchSafe",["Save as File…"],{ ($0.first as? QuietFile)?.url == o.model.people.outgoing }) { await o.model.showPeople(.shareSent) }
        file = o.model.people.outgoing!
        try expect(file.lastPathComponent == ShareRules.shareFileName,"not a share: \(file)")
        try menu.choose("Mail").shared(); await o.turn()
        try expect(!there(file) && o.model.people.page == nil && o.model.banner?.text == "Shared with Jamie Rivera","after the send it says \(o.model.banner?.text ?? "nothing")")

        // A picture, from memory: no file of TouchSafe's own, whatever is chosen.
        let item = o.model.items.first { $0.kind == .card && !$0.pictures.isEmpty }!, scratch = o.model.phone.scratch()
        guard let packet = Packet(try await o.model.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
        @MainActor func picture(_ given: [Any]) async -> Data? {
            await withCheckedContinuation { next in _ = (given.first as? NSItemProvider)?.loadDataRepresentation(forTypeIdentifier:UTType.jpeg.identifier) { data,_ in next.resume(returning:data) } }
        }
        let own = ["Copy","Save as a File…"], isPicture: ([Any]) -> Bool = { ($0.first as? NSItemProvider)?.registeredTypeIdentifiers == [UTType.jpeg.identifier] }
        menu = try await opens("a picture",own,isPicture) { o.model.sharing = .sheet(packet) }
        try expect(o.model.sharing == nil && o.desk.front == .nothing,"the page under the menu is closed off")
        var got = await picture(menu.items); try expect(got == packet.jpeg,"it gets another picture")
        let photos = try menu.choose("Add to Photos"); got = await picture(photos.items); try expect(got == packet.jpeg,"Photos gets nothing")
        try expect(((try? FileManager.default.contentsOfDirectory(atPath:scratch.path)) ?? []).isEmpty,"a file was written for it")
        photos.shared()
        // Closed without a choice, whoever still asks gets nothing.
        menu = try await opens("a picture",own,isPicture) { o.model.sharing = .sheet(packet) }
        menu.dismiss(); got = await picture(menu.items); try expect(got == nil && !o.model.menuOpen,"the picture is still handed out after the menu closed")
        menu = try await opens("a picture",own,isPicture) { o.model.sharing = .sheet(packet) }
        try menu.choose("Copy"); await o.turn(); try expect(o.copied == ["picture"] && o.model.banner?.text == "Copied. Gone from the clipboard in 30 seconds.","Copy: \(o.copied) \(o.model.banner?.text ?? "")")
        menu = try await opens("a picture",own,isPicture) { o.model.sharing = .sheet(packet) }
        let place = try scratchFolder(), target = place.appendingPathComponent("Card.jpg"), picks = StandInWays.picks
        try menu.choose("Save as a File…"); await o.until("the save panel") { StandInWays.picks == picks+1 }; StandInWays.pick?(target)
        await o.until("the copy") { there(target) && o.model.banner?.text == "Saved as a file" }; try expect((try Data(contentsOf:target)) == packet.jpeg,"not saved")

        // A file, from its decrypted copy, which stays until the way that was chosen is done.
        @MainActor func copy() throws -> OpenedFile { try FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Lease.pdf",type:"com.adobe.pdf",size:7)),in:item.id,scratch:scratch) }
        for (title,end) in [("Mail",{ $0.shared() }),("AirDrop",{ $0.canceled() }),(nil,{ _ in })] as [(String?,@MainActor (StandInWays.Sent) -> Void)] {
            let lease = try copy()
            menu = try await opens("a file",["Save as a File…"],{ ($0.first as? QuietFile)?.url == lease.url }) { o.model.sharing = .file(lease) }
            if let title {
                let sent = try menu.choose(title); await o.turn(); try expect(there(lease.url) && o.model.sharing == .file(lease),"\(title): the file went before it was sent")
                end(sent)
            } else { menu.dismiss() }
            try expect(!there(lease.url) && o.model.sharing == nil,"\(title ?? "closed"): the decrypted copy stayed")
        }
        let lease = try copy(), saved = place.appendingPathComponent("Lease.pdf"), before = StandInWays.picks
        menu = try await opens("a file",["Save as a File…"],{ ($0.first as? QuietFile)?.url == lease.url }) { o.model.sharing = .file(lease) }
        try menu.choose("Save as a File…"); await o.until("the save panel") { StandInWays.picks == before+1 }; try expect(there(lease.url),"the copy went before the panel answered"); StandInWays.pick?(saved)
        await o.until("the copy") { there(saved) && o.model.sharing == nil }; try expect((try Data(contentsOf:saved)) == Data("made up".utf8) && !there(lease.url),"not saved, or the copy stayed")
        // Nothing else in the Mac app opens a menu to share, or sends without one.
        for name in try FileManager.default.contentsOfDirectory(atPath:"Mac") where name.hasSuffix(".swift") && name != "HandOff.swift" {
            let code = try String(contentsOfFile:"Mac/"+name,encoding:.utf8)
            try expect(!code.contains("perform(withItems:") && !code.contains("NSSharingServicePicker(") && !code.contains("NSSharingService(named:"),"\(name) shares without HandOff")
        }
    }
    await test("T-682 every request to share opens a menu of its own, also when it comes before the page was drawn without the one before: the same picture or another one, a file, a card and a panel; one that was taken back opens none, and nothing stays in front of the page") {
        let o = await Offscreen(.full); defer { o.close(); StandInWays.opened = nil }
        let m = o.model, item = m.items.first { $0.kind == .card && $0.pictures.count > 1 }!
        guard let one = Packet(try await m.photo(item.pictures[0].id),name:"Card front"), let two = Packet(try await m.photo(item.pictures[1].id),name:"Card back") else { throw Failed(message:"no pictures") }
        func draw() { o.window.contentView!.superview!.layoutSubtreeIfNeeded() }
        @MainActor func rests(_ what: String,_ menus: Int) async throws {
            await o.until("\(what): its menu") { StandInWays.menus.count >= menus && m.sharing == nil }; await o.turn(); await o.turn()
            try expect(StandInWays.menus.count == menus && m.sharing == nil && o.desk.front == .nothing,"\(what): \(StandInWays.menus.count-menus) menus too many, and in front is \(o.desk.front)")
            StandInWays.menu?.dismiss(); await o.turn(); try expect(!m.menuOpen,"\(what): a menu stays")
        }
        // Asked again the moment the menu opens. The page still shows the request before.
        for (what,next) in [("the same picture",one),("another picture",two)] {
            let n = StandInWays.menus.count
            StandInWays.opened = { m.sharing = .sheet(next) }
            m.sharing = .sheet(one); try await rests(what,n+2)
        }
        // Another one after the first was drawn, and before its menu opened
        var n = StandInWays.menus.count
        m.sharing = .sheet(one); draw(); m.sharing = .sheet(two); try await rests("one in place of another",n+1)
        // Taken back, before and after it was drawn
        n = StandInWays.menus.count
        m.sharing = .sheet(one); m.sharing = nil; await o.turn(); m.sharing = .sheet(one); draw(); m.sharing = nil; try await rests("taken back",n)
        // A file: another one in its place at that moment
        @MainActor func copy(_ name: String) throws -> OpenedFile { try FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:name,type:"com.adobe.pdf",size:7)),in:item.id,scratch:m.phone.scratch()) }
        let lease = try copy("Lease.pdf"), deed = try copy("Deed.pdf"); n = StandInWays.menus.count
        StandInWays.opened = { m.sharing = nil; m.sharing = .file(deed) }
        m.sharing = .file(lease); await o.until("the menu of the other file") { StandInWays.menus.count == n+2 }; await o.turn()
        try expect((StandInWays.menu?.items.first as? QuietFile)?.url == deed.url && m.sharing == .file(deed),"no menu for the other file"); m.sharing = nil; await o.turn()
        // A card that is sent back, and made once more at that moment
        n = StandInWays.menus.count; var again: URL?
        await m.showPeople(.cardSent); await o.until("the menu of the card") { StandInWays.menus.count == n+1 }; m.sendReplyAgain(); again = m.people.cardFile
        await o.until("the menu of the other card") { StandInWays.menus.count == n+2 }; await o.turn()
        try expect(again != nil && (StandInWays.menu?.items.first as? QuietFile)?.url == again,"no menu for the other card"); m.closeCard(); await o.turn()
        // A panel of a page, closed and asked for again before anything was drawn
        let page = PhotoPage.Box(), window = NSWindow(contentRect:NSRect(x:0,y:0,width:100,height:100),styleMask:[],backing:.buffered,defer:true)
        window.isReleasedWhenClosed = false; window.contentView = NSHostingView(rootView:PhotoPage(box:page).environment(m)); defer { window.contentView = nil }
        let panels = StandInPanels.photos.count
        page.panel.show(m); await o.until("the panel") { window.contentView?.layoutSubtreeIfNeeded(); return StandInPanels.photos.count == panels+1 }
        page.panel.open = false; page.panel.show(m); await o.until("the panel again") { window.contentView?.layoutSubtreeIfNeeded(); return StandInPanels.photos.count == panels+2 }
        try expect(StandInPanels.photos.count == panels+2 && page.panel.open,"\(StandInPanels.photos.count-panels) panels for two requests")
    }
    await test("T-681 the share menu of a picture closes with its page, when iCloud took the item or the picture away, when something else opens over it, and its Copy gets nothing then; a file that is also saved stays for the app that still takes it") {
        let o = await Offscreen(); defer { o.close() }
        let m = o.model, item = m.items.first { $0.kind == .card && $0.pictures.count > 1 }!, here = m.here!
        guard let packet = Packet(try await m.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
        let without: [Item] = m.items.filter { $0.id != item.id }
        var fewer = item; fewer.photos.removeLast()
        for (what,happens) in [("another item",{ m.path = [without[0].id] }),("back to the list",{ m.path = [] }),("the item is gone",{ _ = m.show(without,readIn:here) }),("the picture is gone",{ _ = m.show(without+[fewer],readIn:here) }),
                               ("a card that came",{ m.people.page = .card }),("Settings",{ m.settings = true })] as [(String,@MainActor () -> Void)] {
            _ = m.show(without+[item],readIn:here); m.settings = false; m.people.page = nil; m.path = [item.id]; await o.turn()
            let n = StandInWays.menus.count; m.sharing = .sheet(packet); let menu = try await o.menu(what,after:n); await o.turn()
            try expect(!menu.closed,"\(what): it closed by itself")
            happens(); await o.turn()
            try expect(menu.closed && !m.menuOpen,"\(what): the menu stayed"); try menu.choose("Copy"); await o.turn(); try expect(o.copied.isEmpty,"\(what): Copy still copies it")
        }
        _ = m.show(without+[item],readIn:here); m.settings = false; m.people.page = nil; m.path = [item.id]; await o.turn()
        // A file: AirDrop has it, and it is saved as well.
        let place = try scratchFolder(), saved = place.appendingPathComponent("Lease.pdf")
        for target in [saved,nil] {
            let lease = try FileCopies.write(Data("made up".utf8),of:PhotoInfo(id:UUID(),side:.other,width:0,height:0,file:FileInfo(name:"Lease.pdf",type:"com.adobe.pdf",size:7)),in:item.id,scratch:m.phone.scratch())
            m.sharing = .file(lease); await o.settle(); let taking = try await o.choose("AirDrop"), picks = StandInWays.picks
            try await o.choose("Save as a File…"); await o.until("the save panel") { StandInWays.picks == picks+1 }; StandInWays.pick?(target)
            if let target { await o.until("the copy") { there(target) && o.works.count == 0 } }; await o.turn()
            try expect(there(lease.url) && m.sharing == .file(lease),"\(target == nil ? "Cancel" : "saving") took the file away from AirDrop")
            try expect(o.spoken().contains { $0.label == PeopleWords.chooseWay },"the question is hidden for good")
            taking.shared(); try expect(!there(lease.url) && m.sharing == nil,"the copy stayed after AirDrop")
        }
    }
    await test("T-680 the share menu shows the app's sign and plain words, never the picture, a page or a name; macOS offers the same ways for it, and who is chosen gets the real bytes under the real name") {
        let place = try scratchFolder(), jpeg = try DemoPictures.card(Demo.full[0],.front)
        guard let packet = Packet(jpeg,name:"Card front"), let sign = NSImage(named:NSImage.applicationIconName) else { throw Failed(message:"no picture or no sign") }
        let names: [NSSharingService.Name] = [.sendViaAirDrop,.composeMessage,.composeEmail,.addToIPhoto,.useAsDesktopPicture]
        // How it looks, drawn small: a picture that was handed on is stored in another way.
        func small(_ image: NSImage) -> [UInt8] {
            let page = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:16,pixelsHigh:16,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:64,bitsPerPixel:32)!
            NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:page)
            image.draw(in:NSRect(x:0,y:0,width:16,height:16))
            return Array(UnsafeBufferPointer(start:page.bitmapData!,count:16*64))
        }
        guard let shown = NSImage(data:jpeg), zip(small(shown),small(sign)).contains(where:{ abs(Int($0)-Int($1)) > 80 }) else { throw Failed(message:"the sign looks like the picture, so this proves nothing") }
        // Only asked, never performed.
        func ways(_ item: Any) -> [String] { names.filter { NSSharingService(named:$0)?.canPerform(withItems:[item]) == true }.map(\.rawValue) }
        @MainActor func shows(_ what: String,_ item: any NSPreviewRepresentableActivityItem,_ words: String) async throws {
            try expect(item.title == words && !words.contains("Card") && !words.contains("Lease"),"\(what): the title is \(item.title ?? "none")")
            for given in [item.imageProvider,item.iconProvider] {
                let image: NSImage? = await withCheckedContinuation { next in _ = given??.loadObject(ofClass:NSImage.self) { found,_ in next.resume(returning:found as? NSImage) } }
                guard let image else { throw Failed(message:"\(what): it shows nothing of its own, so macOS would draw it") }
                let off = zip(small(image),small(sign)).map { abs(Int($0)-Int($1)) }.max() ?? 255
                try expect(off < 40,"\(what): it does not show the sign, \(off) off")
            }
        }
        let quiet = QuietPicture(), picture = packet.provider(while:{ true },in:quiet)
        try expect(picture === quiet && picture.suggestedName == "Card front" && picture.registeredTypeIdentifiers == [UTType.jpeg.identifier],"another picture")
        try await shows("a picture",quiet,"Picture from TouchSafe")
        let got: Data? = await withCheckedContinuation { next in _ = (quiet.item as? NSItemProvider)?.loadDataRepresentation(forTypeIdentifier:UTType.jpeg.identifier) { data,_ in next.resume(returning:data) } }
        try expect(got == packet.jpeg && ways(quiet) == ways(packet.provider),"a picture: other bytes, or other ways: \(ways(quiet)) for \(ways(packet.provider))")
        for (name,bytes) in [("Lease.pdf",DemoFiles.pdf),("Scan.jpg",jpeg),(ShareRules.shareFileName,Data("sealed".utf8)),(ShareRules.cardFileName("Alex Morgan"),Data("card".utf8))] {
            let file = place.appendingPathComponent(name); try bytes.write(to:file)
            let quiet = QuietFile(file), board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
            try await shows(name,quiet,"File from TouchSafe")
            board.clearContents(); try expect(board.writeObjects([quiet]),"\(name): it cannot be handed over")
            let read = (board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first
            try expect(quiet.item as? URL == file && read?.lastPathComponent == name && (try read.map { try Data(contentsOf:$0) }) == bytes,"\(name): it arrives as \(read?.lastPathComponent ?? "nothing")")
            try expect(ways(quiet) == ways(file as NSURL),"\(name): other ways: \(ways(quiet)) for \(ways(file as NSURL))")
        }
    }
    await test("T-676 an open share menu closes at a lock, with its page, with the end of its file and after 5 minutes, and a choice that macOS still lets through gets nothing; while it is open nothing locks for want of use and a click-away closes no page; a sending that began goes on over a lock") {
        let o = await Offscreen(.full); defer { o.close() }
        @MainActor func again() async { await o.model.unlock(); await o.until("open") { o.model.isOpen && !o.model.showsCover } }
        @MainActor func card() async throws -> StandInWays.Menu { let n = StandInWays.menus.count; if o.model.people.page == .people { o.model.go(.list); o.model.go(.sendCard) } else { await o.model.showPeople(.sendCard) }; return try await o.menu("a card",after:n) }
        // Use, for as long as it is open
        var menu = try await card(); let file = o.model.people.cardFile!, start = o.clock.now
        for later in stride(from:100.0,through:700,by:100) { o.clock.now = start+later; o.watch.tick() }
        o.watch.awayWait = 0.02; o.watch.inFront = { false }; o.watch.otherAppInFront(); try await Task.sleep(for:.milliseconds(200))
        try expect(o.model.isOpen && o.model.people.cardFile == file && !menu.closed && there(file),"the page closed under the open menu")
        o.watch.inFront = { true }; o.watch.back(); await o.turn()
        // A lock
        o.model.lock(); try expect(menu.closed && !o.model.menuOpen && !there(file),"the menu or the file stayed after a lock")
        let late = try menu.choose("Mail"); late.shared(); await again()
        try expect(!o.model.people.cardSent && o.model.banner == nil,"a choice after the lock was heard")
        // Its page, the end of the file, and the time
        menu = try await card(); o.model.go(.list); await o.turn(); try expect(menu.closed && !o.model.menuOpen,"the menu stayed after its page")
        menu = try await card(); o.model.erase(o.model.people.cardFile!); try expect(menu.closed && !o.model.menuOpen,"the menu stayed after its file")
        o.model.settings = false; SendOut.life = .milliseconds(150); defer { SendOut.life = AppModel.shareLife }
        let item = o.model.items.first { $0.kind == .card && !$0.pictures.isEmpty }!
        guard let packet = Packet(try await o.model.photo(item.pictures[0].id),name:"Card front") else { throw Failed(message:"no picture") }
        @MainActor func picture() async throws -> StandInWays.Menu { let n = StandInWays.menus.count; o.model.sharing = .sheet(packet); return try await o.menu("a picture",after:n) }
        @MainActor func gets(_ menu: StandInWays.Menu) async -> Data? {
            await withCheckedContinuation { next in _ = (menu.items.first as? NSItemProvider)?.loadDataRepresentation(forTypeIdentifier:UTType.jpeg.identifier) { data,_ in next.resume(returning:data) } }
        }
        menu = try await picture(); await o.until("the end of its time") { menu.closed }; try expect(!o.model.menuOpen && !o.model.stepRuns,"the menu keeps the vault open for good")
        SendOut.life = AppModel.shareLife
        // A picture: locked with the menu open, nobody gets it, also not through the app's own ways.
        menu = try await picture(); o.model.lock(); try menu.choose("Copy"); try menu.choose("AirDrop"); await o.turn()
        var got = await gets(menu); try expect(got == nil && o.copied.isEmpty && menu.closed,"a choice after the lock got the picture: \(o.copied)")
        await again()
        // Chosen before the lock: it goes on, and its end tells the next opening nothing.
        menu = try await picture(); let taking = try menu.choose("AirDrop"); o.model.lock()
        got = await gets(menu); try expect(got == packet.jpeg,"the lock took the picture away from a sending that had begun")
        await again(); taking.shared(); await o.turn(); try expect(o.model.banner == nil && o.model.notice == nil && o.model.sharing == nil,"the next opening hears of it")
        // Under the cover no menu opens; it comes when the vault is in view.
        o.model.moved(to:.inactive); let n = StandInWays.menus.count; o.model.sharing = .sheet(packet); await o.turn(); try expect(StandInWays.menus.count == n,"a menu under the cover")
        o.model.moved(to:.active); _ = try await o.menu("a picture after the cover",after:n)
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
                try expect(Placement.covers([main,area],kept),"from \(x) \(y), \(name): \(kept)")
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
        window.setFrame(NSRect(x:900,y:200,width:1000,height:700),display:false); areas = [main]; window.displaysChanged()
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
    await test("T-782 a display that goes, or becomes smaller, takes no size away from the Mac window, also when macOS fits the window first: with room again it has its size, and is where it was; across two displays it stays; what the person did since counts") {
        let real = (WindowPlace.screens,WindowPlace.mouse,WindowPlace.pressed)
        let o = await Offscreen(); defer { o.close(); (WindowPlace.screens,WindowPlace.mouse,WindowPlace.pressed) = real; UserDefaults.standard.removeObject(forKey:"windowSize") }
        var areas = [main,left]
        WindowPlace.screens = { areas }; WindowPlace.mouse = { CGPoint(x:-1000,y:500) }
        // On the large display on the left, dragged to this size and then moved.
        let large = NSSize(width:2000,height:1200), home = NSRect(x:-2300,y:200,width:2000,height:1200)
        @MainActor func fresh() -> QuietWindow {
            areas = [main,left]; WindowPlace.size = large; WindowPlace.ask(typed:false)
            let window = QuietWindow(o.desk); window.open(); window.setFrame(home,display:false)
            return window
        }
        // What macOS does by itself when displays change, before it tells the app: the window goes to a display that is there, and fits.
        @MainActor func fits(_ window: QuietWindow,_ area: ScreenArea) {
            let f = window.frame, w = min(f.width,area.visible.width), h = min(f.height,area.visible.height)
            window.setFrame(NSRect(x:area.visible.minX,y:area.visible.maxY-h,width:w,height:h),display:false)
        }
        @MainActor func changes(_ window: QuietWindow,_ to: [ScreenArea],macOSFits: Bool) { areas = to; if macOSFits { fits(window,to[0]) }; window.displaysChanged() }
        for first in [false,true] {
            let how = first ? "macOS fits it first" : "the app fits it"
            // The large one is unplugged and comes back; and one display that gets fewer points and then its own again.
            for (what,without) in [("unplugged",[main]),("a lower resolution",[main,display(-2560,100,1280,720)]),("only a short one is left",[short])] {
                let window = fresh(); defer { window.contentView = nil }
                changes(window,without,macOSFits:first)
                try expect(without.contains { $0.visible.contains(window.frame) } && window.frame.width < large.width,"\(how), \(what): \(window.frame)")
                changes(window,without,macOSFits:false)         // macOS says it more than once
                changes(window,[main,left],macOSFits:false)
                try expect(window.frame == home,"\(how), \(what), and back: \(window.frame)")
                try expect(WindowPlace.size == large,"\(how), \(what): \(String(describing:WindowPlace.size)) is remembered")
            }
            // Moved since: it stays on that display, and grows there when that one has room.
            var window = fresh(); changes(window,[short],macOSFits:first)
            window.setFrameOrigin(NSPoint(x:0,y:window.frame.minY)); changes(window,[main],macOSFits:first)
            try expect(window.frame.size == main.visible.size,"\(how), moved: \(window.frame)")
            changes(window,[left],macOSFits:first); try expect(window.frame.size == large,"\(how), moved, then a large one: \(window.frame)")
            window.contentView = nil
            // An edge dragged on the small display: that side is the person's, the other one comes back.
            window = fresh(); changes(window,[main],macOSFits:first)
            WindowPlace.pressed = { true }; window.stage.viewWillStartLiveResize(); WindowPlace.pressed = { false }
            window.setFrame(NSRect(origin:window.frame.origin,size:NSSize(width:1100,height:window.frame.height)),display:false); window.stage.viewDidEndLiveResize()
            try expect(WindowPlace.size == NSSize(width:1100,height:1200),"\(how), dragged: \(String(describing:WindowPlace.size))")
            changes(window,[left],macOSFits:false); try expect(window.frame.size == NSSize(width:1100,height:1200),"\(how), dragged, and room: \(window.frame)")
            window.contentView = nil
            // Small enough for the other display: it stays there.
            window = fresh(); window.setFrame(NSRect(x:-2300,y:200,width:1000,height:700),display:false); changes(window,[main],macOSFits:first)
            let there = window.frame; changes(window,[main,left],macOSFits:false)
            try expect(there.size == NSSize(width:1000,height:700) && window.frame == there,"\(how), it had room: \(window.frame)")
            window.contentView = nil
            // In the Dock or in full screen meanwhile, on a display that is short then.
            for full in [false,true] {
                window = fresh(); if full { window.goesFull(); window.setFrame(left.frame,display:false); window.full = true } else { window.inDock = true }
                changes(window,[short],macOSFits:false)
                if full { window.setFrame(home,display:false); window.full = false } else { window.inDock = false }
                if first { fits(window,short) }
                window.comesBack()
                try expect(short.visible.contains(window.frame),"\(how), back on a short one: \(window.frame)")
                changes(window,[main,left],macOSFits:false); try expect(window.frame == home,"\(how), back, and room: \(window.frame)")
                window.contentView = nil
            }
        }
        // Across two displays, whole on both together: another one comes and goes, and it stays, in its size.
        let window = fresh(); defer { window.contentView = nil }
        let across = NSRect(x:-1200,y:150,width:2400,height:700); window.setFrame(across,display:false)
        for other in [[main,left,below],[main,left]] { changes(window,other,macOSFits:false); try expect(window.frame == across,"across two: \(window.frame)") }
        changes(window,[main],macOSFits:false); try expect(main.visible.contains(window.frame) && window.frame.width == main.visible.width,"one of the two went: \(window.frame)")
        changes(window,[main,left],macOSFits:false); try expect(window.frame == across && WindowPlace.size == large,"both again: \(window.frame) \(String(describing:WindowPlace.size))")
    }
    await test("T-783 the iCloud note below the list is never cut off, at every text size and in the smallest window: all of it, or the short words, and the list stays in view; in standard letters and the usual window it is all of it") {
        defer { TextSize.now.set(1) }
        for sky in [DemoSky.behind,.foreign,.older,.offline,.other] { for size in [NSSize(width:1120,height:760),SafeWindow.least] {
            let o = await Offscreen(.mixed,size,sky:sky); defer { o.close() }
            await o.until("the note, \(sky)") { o.model.desk.status.problem != nil || o.model.desk.status.otherAccount }
            o.model.desk.page = nil; o.model.desk.question = nil
            let words = CloudNote.words(o.model.desk.status)
            for step in TextSize.steps.indices {
                TextSize.now.set(step); await o.settle()
                guard let note = o.spoken().first(where:{ $0.role == "AXButton" && $0.label == CloudLine.spoken(words.title,words.detail) })?.node as? any NSAccessibilityElementProtocol else { throw Failed(message:"\(sky): no note") }
                let frame = note.accessibilityFrame()
                // As high as the words need. A line can end a word later there than here, for less than a point of width.
                @MainActor func high(_ detail: String?) -> [CGFloat] {
                    [0,1].map { more in NSHostingController(rootView:CloudLine(title:words.title,detail:detail) {}.environment(\.dynamicTypeSize,TextSize.now.kind)).sizeThatFits(in:CGSize(width:frame.width+more,height:10_000)).height }
                }
                func fits(_ needed: [CGFloat]) -> Bool { needed.contains { abs(frame.height-$0) <= 1 } }
                let what = "\(sky), \(TextSize.steps[step].title), \(Int(size.width))", (whole,short) = (high(words.detail),high(words.short))
                try expect(fits(whole) || fits(short),"\(what): \(frame.height) high, all of it needs \(whole) and the short words \(short)")
                if step == 1, size != SafeWindow.least { try expect(fits(whole),"\(what): not all of it") }
                let bottom = o.window.frame.minY
                try expect(frame.minY >= bottom && frame.maxY <= o.window.frame.maxY-(TextSize.now.by*60+120),"\(what): out of the window, or no list above it: \(frame.minY-bottom) to \(frame.maxY-bottom)")
            }
        } }
    }
    await test("T-784 the Recovery Key field and Paste are in view when the page opens, at every text size and in the smallest window; what does not fit is cut at the edge above the buttons, so the page plainly goes on") {
        defer { TextSize.now.set(1) }
        for sky in [DemoSky.typed,.foreign,.behind,.unproven,.missing,.ready] { for size in [NSSize(width:1120,height:760),SafeWindow.least] { for step in TextSize.steps.indices {
            TextSize.now.set(step)
            let o = await Offscreen(.mixed,size,sky:sky); defer { o.close() }
            o.model.desk.page = .connect; await o.settle()
            if sky == .ready { try await o.press("Type Another Recovery Key"); await o.settle() }
            let what = "\(sky), \(TextSize.steps[step].title), \(Int(size.width))", all = o.spoken()
            @MainActor func frame(_ role: String?,_ says: (String) -> Bool) throws -> CGRect {
                guard let one = all.last(where:{ (role == nil || $0.role == role) && says($0.label) })?.node as? any NSAccessibilityElementProtocol else { throw Failed(message:"\(what): not on the page: \(role ?? "words")") }
                return one.accessibilityFrame()
            }
            let field = try frame("AXTextField") { $0 == "Recovery Key" }, paste = try frame("AXButton") { $0 == "Paste" }, edge = try frame("AXButton") { $0 == "Not Now" }.maxY+12
            try expect(field.minY >= edge && paste.minY >= edge && field.maxY <= o.window.frame.maxY,"\(what): the field ends \(Int(edge-field.minY)) and Paste \(Int(edge-paste.minY)) points below the edge")
            // The words are all there, or a part of them shows above the edge.
            let words = try frame("AXStaticText") { $0.count > 50 && $0.hasSuffix(".") }
            try expect(words.minY >= edge || words.maxY >= edge+12,"\(what): nothing shows that there are words below: \(Int(words.maxY-edge))")
            if step == 1, size != SafeWindow.least { try expect(words.minY > field.maxY,"\(what): the page looks other than before") }
        } } }
    }
    await test("T-786 a question whose words do not all fit says that there is more below, until its end is in view; one that fits says nothing of it") {
        defer { TextSize.now.set(1) }
        for (step,size,cut) in [(1,NSSize(width:1120,height:760),false),(5,SafeWindow.least,true)] as [(Int,NSSize,Bool)] {
            TextSize.now.set(step)
            let o = await Offscreen(.mixed,size,sky:.on); defer { o.close() }
            o.model.desk.question = .off; await o.settle()
            // The line is not for VoiceOver, so it is looked for in the picture: its color, between the words and the first button.
            @MainActor func line() throws -> Int {
                guard let first = o.spoken().first(where:{ $0.role == "AXButton" && $0.label == CloudDesk.Question.off.go })?.node as? any NSAccessibilityElementProtocol else { throw Failed(message:"no button") }
                let page = o.draw(), at = first.accessibilityFrame(), edge = Int((o.window.frame.maxY-at.maxY)*2)
                var found = 0
                for y in max(0,edge-70)..<(edge-8) { for x in stride(from:Int((at.minX-o.window.frame.minX)*2)+60,to:Int((at.maxX-o.window.frame.minX)*2)-60,by:1) {
                    let p = page.bitmapData!+y*page.bytesPerRow+x*4
                    if p[0] < 70, p[1] > 80, p[2] > 70, Int(p[1]) > Int(p[0])+50 { found += 1 }
                } }
                return found
            }
            let before = try line()
            try expect(cut ? before > 100 : before == 0,"\(cut ? "cut" : "whole"): \(before) points of the line")
            guard cut else { continue }
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? [])+view.subviews.flatMap(all) }
            for each in all(o.window.contentView!) { if let page = each.documentView { page.scroll(NSPoint(x:0,y:page.isFlipped ? page.bounds.maxY : 0)) } }
            await o.settle(); let after = try line()
            try expect(after == 0,"at the end it still says that there is more: \(after)")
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
            let comes = ["cloud-note","cloud-older","cloud-behind"].contains(screen.name) || screen.name.contains("note-") || screen.name.contains("key-")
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
