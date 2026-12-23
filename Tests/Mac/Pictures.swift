import AppKit

// Every screen of the Mac app. The tests open them all, and "pictures" writes them into a folder.
@MainActor enum Pictures {
    struct Screen { let name: String, scenario: DemoScenario, go: @MainActor (Offscreen) async -> Void; var opens = true, step = 1, sky = DemoSky.none, size = NSSize(width:1120,height:760), pin = false }
    private static func first(_ o: Offscreen,_ kind: Kind = .card) -> Item { o.model.items.first { $0.kind == kind && !$0.photos.isEmpty }! }
    private static func filed(_ o: Offscreen) -> Item { o.model.items.first { !$0.files.isEmpty }! }
    private static func page(_ o: Offscreen) async throws { if let table = try? DemoPictures.card(Demo.full[0],.front,onTable:true), let form = o.model.form { await o.model.cut(table,into:form) } }
    // The note below the list, without the page that opens by itself
    private static func note(_ o: Offscreen) async { await o.until("the note") { o.model.desk.status.problem != nil }; o.model.desk.page = nil }
    private static func read(_ o: Offscreen) async {
        o.model.add()
        guard let form = o.model.form, let pages = try? DemoPictures.pages(.card) else { return }
        await o.model.take(pages,into:form)
        await o.until("the reading") { !form.isLooking }
    }
    static let all: [Screen] = [
        Screen(name:"list",scenario:.mixed) { _ in },
        Screen(name:"card",scenario:.mixed) { o in o.model.path = [first(o).id] },
        Screen(name:"card-shown",scenario:.mixed) { o in o.model.path = [first(o).id]; o.model.toggleCover(first(o).id) },
        Screen(name:"passport",scenario:.mixed) { o in o.model.path = [first(o,.passport).id] },
        Screen(name:"note",scenario:.mixed) { o in o.model.path = [o.model.items.first { $0.kind == .note }!.id] },
        Screen(name:"pin-card",scenario:.every) { o in o.model.path = [Demo.harbor.id] },
        Screen(name:"pin-shown",scenario:.every) { o in o.model.path = [Demo.express.id]; o.model.show(.pin,of:Demo.express.id,left:8,ticks:false) },
        Screen(name:"bank",scenario:.every) { o in o.model.path = [Demo.bank.id] },
        Screen(name:"bank-abroad",scenario:.every) { o in o.model.path = [Demo.abroad.id] },
        Screen(name:"vehicle",scenario:.every) { o in o.model.path = [Demo.vehicle.id] },
        Screen(name:"ssn",scenario:.every) { o in o.model.path = [Demo.ssn.id] },
        Screen(name:"ssn-shown",scenario:.every) { o in o.model.path = [Demo.ssn.id]; o.model.show(.ssn,of:Demo.ssn.id,left:8,ticks:false) },
        Screen(name:"other-id",scenario:.every) { o in o.model.path = [Demo.otherID.id] },
        Screen(name:"list-every",scenario:.every) { _ in },
        Screen(name:"search",scenario:.mixed) { o in o.key("b"); o.key("l") },
        Screen(name:"search-pills",scenario:.mixed) { o in for letter in "harbor,juniper,pa" { o.key(String(letter)) } },
        Screen(name:"drop",scenario:.mixed) { o in o.model.path = [first(o).id]; o.desk.target = .item(o.model.items.last!.id) },
        Screen(name:"drop-page",scenario:.mixed) { o in o.model.path = [first(o).id]; o.desk.target = .item(first(o).id) },
        Screen(name:"kinds",scenario:.mixed) { o in o.model.add(nil) },
        Screen(name:"add",scenario:.mixed) { o in o.model.add() },
        Screen(name:"add-passport",scenario:.mixed) { o in o.model.add(.passport) },
        Screen(name:"add-insurance",scenario:.mixed) { o in o.model.add(.insurance) },
        Screen(name:"edit-note",scenario:.mixed) { o in o.model.edit(o.model.items.first { $0.kind == .note }!.id) },
        Screen(name:"files",scenario:.mixed) { o in o.model.path = [filed(o).id] },
        Screen(name:"files-edit",scenario:.mixed) { o in o.model.path = [filed(o).id]; o.model.edit(filed(o).id) },
        Screen(name:"files-viewer",scenario:.mixed) { o in o.model.path = [filed(o).id]; o.model.view(filed(o).files[0].id,of:filed(o).id); await o.until("the viewer") { o.model.opened != nil } },
        Screen(name:"files-share",scenario:.mixed) { o in Remembered.toldSharing = true; o.model.path = [filed(o).id]; await o.model.share(filed(o).files[0].id,of:filed(o).id) },
        Screen(name:"read",scenario:.mixed) { o in await read(o) },
        Screen(name:"check",scenario:.mixed) { o in await read(o); if let form = o.model.form { await o.model.save(form) } },
        Screen(name:"edit",scenario:.mixed) { o in o.model.edit(first(o).id) },
        Screen(name:"cut",scenario:.mixed) { o in o.model.add(); try? await page(o) },
        Screen(name:"discard",scenario:.mixed) { o in o.model.add(); o.model.form?.item.title = "Harbor Bank"; o.desk.escape() },
        Screen(name:"picture",scenario:.mixed) { o in o.model.view(first(o).photos[0].id,of:first(o).id) },
        Screen(name:"share",scenario:.mixed) { o in o.model.path = [first(o).id]; o.model.sharing = .which(first(o).id) },
        Screen(name:"share-word",scenario:.mixed) { o in o.model.sharing = .tell(item:first(o).id,photo:first(o).photos[0].id) },
        Screen(name:"people",scenario:.full) { o in await o.model.showPeople(.people) },
        Screen(name:"people-code",scenario:.full) { o in await o.model.showPeople(.myCode); await o.until("the code") { o.model.people.card != nil } },
        Screen(name:"people-card",scenario:.full) { o in await o.model.showPeople(.cardWords); await o.until("the words") { !o.model.people.checkWords.isEmpty } },
        Screen(name:"people-send",scenario:.full) { o in await o.model.showPeople(.sendCard); await o.until("the card") { o.model.people.cardFile != nil } },
        Screen(name:"people-saved",scenario:.full) { o in
            await o.model.showPeople(.cardSent); await o.until("the reply") { o.model.people.cardFile != nil }
            if let file = o.model.people.cardFile { o.model.cardReported(file,.saved) }
        },
        Screen(name:"people-sent",scenario:.full) { o in await o.model.showPeople(.shareSent); await o.until("the share") { o.model.people.outgoing != nil } },
        Screen(name:"people-share",scenario:.full) { o in await o.model.showPeople(.shareItem) },
        Screen(name:"people-received",scenario:.full) { o in await o.model.showPeople(.received) },
        Screen(name:"people-opening",scenario:.full) { o in await o.model.showPeople(.openingFile) },
        Screen(name:"settings",scenario:.mixed) { o in o.model.settings = true },
        Screen(name:"settings-about",scenario:.mixed) { o in
            AppVersion.demo = ["CFBundleShortVersionString":"1.5.0","CFBundleVersion":"2026121902"]; o.model.settings = true; await o.settle()
            // To the end of the page, where About is.
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? [])+view.subviews.flatMap(all) }
            for each in all(o.window.contentView!.superview!) { if let page = each.documentView { page.scroll(NSPoint(x:0,y:page.isFlipped ? page.bounds.maxY : 0)) } }
        },
        // As in a released copy, with a stand-in for the updater. Offscreen.close takes it away again.
        Screen(name:"settings-updates",scenario:.mixed) { o in
            AppVersion.demo = ["CFBundleShortVersionString":"1.5.0","CFBundleVersion":"2026121902"]
            Updates.updater = StandInUpdater(); o.model.settings = true; await o.settle()
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? [])+view.subviews.flatMap(all) }
            for each in all(o.window.contentView!.superview!) { if let page = each.documentView { page.scroll(NSPoint(x:0,y:page.isFlipped ? page.bounds.maxY : 0)) } }
        },
        // Checking turned off, so installing cannot go on.
        Screen(name:"settings-updates-off",scenario:.mixed) { o in
            AppVersion.demo = ["CFBundleShortVersionString":"1.5.0","CFBundleVersion":"2026121902"]
            let updater = StandInUpdater(); updater.checks = false
            Updates.updater = updater; o.model.settings = true; await o.settle()
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? [])+view.subviews.flatMap(all) }
            for each in all(o.window.contentView!.superview!) { if let page = each.documentView { page.scroll(NSPoint(x:0,y:page.isFlipped ? page.bounds.maxY : 0)) } }
        },
        Screen(name:"cloud-settings",scenario:.mixed,go:{ o in o.model.settings = true },sky:.unsaved),
        Screen(name:"cloud-connect",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.new),
        Screen(name:"cloud-ready",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.ready),
        Screen(name:"cloud-typed",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.typed),
        Screen(name:"cloud-password",scenario:.mixed,go:{ o in o.model.settings = true; o.model.desk.page = .password },sky:.unsaved),
        Screen(name:"cloud-devices",scenario:.mixed,go:{ o in o.model.openDevices(); await o.until("the devices") { o.model.desk.page == .devices && !o.model.desk.loading } },sky:.on),
        Screen(name:"cloud-remove",scenario:.mixed,go:{ o in
            o.model.openDevices(); await o.until("the devices") { o.model.desk.page == .devices && !o.model.desk.loading }
            if let other = o.model.desk.devices.first(where:{ !$0.isThis && $0.lastSeen != nil }) { o.model.desk.question = .remove(other) }
        },sky:.on),
        Screen(name:"cloud-copies",scenario:.mixed,go:{ o in o.model.openCopies(); await o.until("the copies") { o.model.desk.page == .copies && !o.model.desk.loading } },sky:.on),
        Screen(name:"cloud-copies-without",scenario:.mixed,go:{ o in
            o.model.openCopies(); await o.until("the copies") { o.model.desk.page == .copies && !o.model.desk.loading }
            if let copy = o.model.desk.copies.first { o.model.desk.question = .backWithout(Demo.lost,copy,PicturesAway(names:["Front picture of \(Demo.lost.title)"],damaged:["Back picture of \(Demo.lost.title)"],ids:[UUID(),UUID()])) }
        },sky:.on),
        Screen(name:"cloud-off",scenario:.mixed,go:{ o in o.model.desk.question = .off },sky:.on),
        Screen(name:"cloud-erase",scenario:.mixed,go:{ o in o.model.openErase(); await o.until("the check") { o.model.desk.erase != nil } },sky:.on),
        Screen(name:"cloud-erase-free",scenario:.mixed,go:{ o in o.model.openErase(); await o.until("the check") { o.model.desk.erase != nil } },sky:.alone),
        Screen(name:"cloud-erased",scenario:.mixed,go:{ o in o.model.openErase(); await o.until("the check") { o.model.desk.erase != nil }; await o.model.eraseCloud() },sky:.alone),
        Screen(name:"cloud-gone",scenario:.mixed,go:{ o in o.model.settings = true },sky:.gone),
        Screen(name:"new-face",scenario:.mixed,go:{ o in await o.until("the question") { o.model.asksBackupPassword } },opens:false,sky:.newFace),
        Screen(name:"cloud-older",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.older),
        Screen(name:"cloud-start-over",scenario:.mixed,go:{ o in o.model.desk.page = .connect; await o.settle(); o.model.desk.question = .startOver },sky:.typed),
        Screen(name:"cloud-behind",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.behind),
        Screen(name:"cloud-change-key",scenario:.mixed,go:{ o in o.model.settings = true; o.model.desk.page = .password; await o.settle(); o.model.desk.question = .changeKey },sky:.on),
        Screen(name:"export",scenario:.mixed) { o in o.model.settings = true; o.model.openExport() },
        Screen(name:"export-ready",scenario:.mixed) { o in o.model.settings = true; o.model.showBackup(.export,.ready(.demo)) },
        Screen(name:"import",scenario:.mixed) { o in o.model.settings = true; o.model.openImport() },
        Screen(name:"question",scenario:.apart) { o in if let item = o.model.items.first(where:{ ($0.question?.texts.count ?? 0) > 1 }) { o.model.path = [item.id] } },
        Screen(name:"choice",scenario:.apart) { o in if let item = o.model.items.first(where:{ ($0.question?.texts.count ?? 0) > 1 }) { o.model.openChoice(item.id) } },
        Screen(name:"newer",scenario:.newer) { _ in },
        Screen(name:"trash",scenario:.trash) { o in o.model.openTrash() },
        Screen(name:"thrown",scenario:.trash) { o in if let thing = o.model.bin.trash.items.first(where:{ !$0.item.photos.isEmpty }) { o.model.openThrown(thing.id) } },
        Screen(name:"delete",scenario:.mixed) { o in o.model.path = [first(o).id]; o.model.askDelete(first(o)) },
        Screen(name:"put-back",scenario:.mixed) { o in o.model.askDelete(first(o)); await o.model.answerTrash() },
        Screen(name:"empty",scenario:.empty) { _ in },
        Screen(name:"first",scenario:.first,go:{ o in },opens:false),
        Screen(name:"locked",scenario:.mixed) { o in o.model.lock() },
        Screen(name:"problem",scenario:.lockedOut,go:{ o in await o.until("the problem") { o.model.problem != nil } },opens:false),
        Screen(name:"pin-door",scenario:.failed,go:{ o in await o.until("the offer of the PIN") { o.model.offersPin } },opens:false,pin:true),
        Screen(name:"pin-entry",scenario:.failed,go:{ o in await o.until("the offer of the PIN") { o.model.offersPin }; o.model.usePin() },opens:false,pin:true),
        Screen(name:"pin-settings",scenario:.mixed,go:{ o in o.model.settings = true; o.model.openPin() },pin:true),
        Screen(name:"covered",scenario:.mixed) { o in o.watch.otherAppInFront() },
        Screen(name:"largest-card",scenario:.mixed,go:{ o in o.model.path = [first(o).id] },step:5),
        Screen(name:"largest-edit",scenario:.mixed,go:{ o in o.model.edit(first(o).id) },step:5),
        Screen(name:"cloud-note",scenario:.mixed,go:{ o in await o.until("the note") { o.model.desk.status.problem != nil } },sky:.offline),
        Screen(name:"note-foreign",scenario:.mixed,go:note,sky:.foreign),
        Screen(name:"small-note-behind",scenario:.mixed,go:note,sky:.behind,size:SafeWindow.least),
        Screen(name:"largest-note-foreign",scenario:.mixed,go:note,step:5,sky:.foreign),
        Screen(name:"largest-note-behind",scenario:.mixed,go:note,step:5,sky:.behind),
        Screen(name:"largest-note-small",scenario:.mixed,go:note,step:5,sky:.behind,size:SafeWindow.least),
        Screen(name:"largest-key-foreign",scenario:.mixed,go:{ o in o.model.desk.page = .connect },step:5,sky:.foreign),
        Screen(name:"largest-key-typed",scenario:.mixed,go:{ o in o.model.desk.page = .connect },step:5,sky:.typed),
        Screen(name:"largest-key-small",scenario:.mixed,go:{ o in o.model.desk.page = .connect },step:5,sky:.foreign,size:SafeWindow.least),
        Screen(name:"largest-key-small-typed",scenario:.mixed,go:{ o in o.model.desk.page = .connect },step:5,sky:.typed,size:SafeWindow.least),
        Screen(name:"small-key",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.typed,size:SafeWindow.least),
        Screen(name:"small-key-foreign",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.foreign,size:SafeWindow.least),
        Screen(name:"key-foreign",scenario:.mixed,go:{ o in o.model.desk.page = .connect },sky:.foreign),
        Screen(name:"largest-new-face",scenario:.mixed,go:{ o in await o.until("the question") { o.model.asksBackupPassword } },opens:false,step:5,sky:.newFace,size:SafeWindow.least),
        Screen(name:"largest-off",scenario:.mixed,go:{ o in o.model.desk.question = .off },step:5,sky:.on),
        Screen(name:"largest-off-small",scenario:.mixed,go:{ o in o.model.desk.question = .off },step:5,sky:.on,size:SafeWindow.least),
        Screen(name:"small-card",scenario:.mixed,go:{ o in o.model.path = [first(o).id] },size:NSSize(width:740,height:520)),
        Screen(name:"small-edit",scenario:.mixed,go:{ o in o.model.edit(first(o).id) },size:NSSize(width:740,height:520)),
        Screen(name:"small-people",scenario:.full,go:{ o in await o.model.showPeople(.shareSent); await o.until("the share") { o.model.people.outgoing != nil } },size:NSSize(width:740,height:520)),
        Screen(name:"largest-people",scenario:.full,go:{ o in await o.model.showPeople(.shareSent); await o.until("the share") { o.model.people.outgoing != nil } },step:5)
    ]
    static func take(_ folder: URL,only: String?) async {
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        for screen in all where only == nil || screen.name == only {
            for look in [Look.light,.dark] {
                TextSize.now.set(screen.step)
                let o = await Offscreen(screen.scenario,screen.size,look:look,opens:screen.opens,sky:screen.sky,pin:screen.pin)
                await screen.go(o)
                await o.settle()
                await o.until("the pictures of \(screen.name)") { !o.waitsForPictures }
                let page = await o.settle()
                try? page.representation(using:.png,properties:[:])?.write(to:folder.appendingPathComponent("\(screen.name)-\(look.rawValue).png"))
                o.close()
            }
        }
        TextSize.now.set(1)
    }
}
