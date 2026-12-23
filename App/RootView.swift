import SwiftUI

#if DEBUG
// For the tests: how many decoded pictures are still held. After a lock there must be none.
private struct AliveCount: View {
    @Environment(AppModel.self) private var model
    @State private var left = -1        // the fewest while the app was locked the last time
    var body: some View {
        TimelineView(.periodic(from:.now,by:0.5)) { _ in 
            VStack(spacing:0) { Text("\(Decoded.alive+model.previews.count) pictures held"); Text("\(Frames.memory) MB, slowest frame \(Frames.shared.slowest) ms"); Text("\(left) left at the last lock") }.font(.caption).foregroundStyle(Theme.ink).background(Theme.paper).allowsHitTesting(false)
        }
        .onChange(of:model.isOpen) { _,open in
            guard !open else { return }
            left = Decoded.alive+model.previews.count
            Task { while !model.isOpen, left > 0 { try? await Task.sleep(for:.milliseconds(20)); if !model.isOpen { left = min(left,Decoded.alive+model.previews.count) } } }
        }
    }
}
#endif

#if DEBUG
// How long the longest frame took since the last look, and how much memory the app has, for the list of 200.
@MainActor final class Frames: NSObject {
    static let shared = Frames()
    private var link: CADisplayLink?, last = 0.0, worst = 0.0
    var slowest: Int { if link == nil { let l = CADisplayLink(target:self,selector:#selector(tick)); l.add(to:.main,forMode:.common); link = l }; return Int(worst*1000) }
    @objc private func tick(_ link: CADisplayLink) { if last > 0 { worst = max(worst*0.985,link.timestamp-last) }; last = link.timestamp }
    static var memory: Int {
        var info = task_vm_info_data_t(), size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size/MemoryLayout<natural_t>.size)
        let done = withUnsafeMutablePointer(to:&info) { $0.withMemoryRebound(to:integer_t.self,capacity:Int(size)) { task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&size) } }
        return done == KERN_SUCCESS ? Int(info.phys_footprint/1_000_000) : 0
    }
}
#endif

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @State private var room: CGFloat = 1000     // how wide the window is
    var body: some View {
        @Bindable var model = model
        Group {
            if width == .regular { wide } else {
                NavigationStack(path:$model.path) {
                    list.toolbar(.hidden,for:.navigationBar)
                        .navigationDestination(for:UUID.self) { page($0).toolbar(.hidden,for:.navigationBar) }
                }
            }
        }
        .overlay { if model.opensFile { OpeningFileView() } }       // between the unlock and the page of a file that opened the app
        .tint(Theme.accent)
        .messages(when:inFront)
        .sharing(when:inFront)
        .trashQuestions(when:inFront)
        .cloudPages(when:model.form == nil && model.viewing == nil && !model.settings)
        // Every screen covers the whole screen, on the iPhone and the iPad: nothing of the one behind shows at the top.
        .fullScreenCover(item:$model.form) { FormView(form:$0).tint(Theme.accent) }
        .fullScreenCover(isPresented:$model.settings) { SettingsView().tint(Theme.accent) }
        .fullScreenCover(item:$model.viewing) { ViewerView(viewing:$0) }
        // Share on an item, a card that came, and a share that came: they wait for a form, Settings, a picture or a file in front.
        .fullScreenCover(isPresented:peopleShown) { PeoplePages().messages(when:true).tint(Theme.accent) }
        .background { FileAnchor(file:model.opened) }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(5))
                model.tick()
            }
        }
        // They can be made again at any time.
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in model.previews.clear() }
        #if DEBUG
        .task(id:model.phase) { await openDemoScreen() }
        .overlay(alignment:.top) { if Demo.counts { AliveCount() } }
        #endif
    }
    private var inFront: Bool { model.desk.page == nil && model.form == nil && model.viewing == nil && model.opened == nil && !model.settings && !model.showsCover && !peopleShown.wrappedValue }
    // Taken away, it ends as Cancel or Not Now do.
    private var peopleShown: Binding<Bool> {
        Binding(get:{ model.people.page != nil && model.people.page != .people && model.form == nil && !model.settings && model.viewing == nil && model.opened == nil },set:{ if !$0 { model.endPeople() } })
    }
    // The list, and beside it the open item. Both read the same path as the narrow
    // window, so resizing never loses the open item.
    private var wide: some View {
        HStack(spacing:0) {
            list.frame(width:min(400,max(300,room*0.42)))
            Rectangle().fill(Theme.hairline).frame(width:1).ignoresSafeArea()
            Group {
                if let id = model.path.last, id == AppModel.trashPage || id == AppModel.choosePage || model.item(id) != nil { page(id).id(id) } else {
                    nothingOpen
                }
            }
            .frame(maxWidth:.infinity)
        }
        .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { room = $0 }
        .paper()
    }
    private var nothingOpen: some View {
        VStack(spacing:20) {
            if model.isOpen && !model.items.isEmpty { AppMark(); Text("Touch something in the list to see it here.").font(.title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center) }
        }
        .padding(24)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var list: some View { ListView() }
    @ViewBuilder private func page(_ id: UUID) -> some View {
        // Its days can be over when the app is unlocked again on its page. Then the Trash is there.
        if id == AppModel.choosePage { ChoiceView(id:model.path.first ?? id) }
        else if id == AppModel.trashPage || model.path.first == AppModel.trashPage && model.item(id) == nil { TrashView() }
        else if let thing = model.bin.trash[id] { ThrownView(thing:thing) }
        else if let item = model.item(id), item.newer { NewerPage(item:item) } else { PageView(id:id) }
    }
    #if DEBUG
    @State private var shownDemo = false
    // For pictures of one screen. What is inside a screen is up to that screen.
    private func openDemoScreen() async {
        guard !shownDemo, model.isOpen else { return }
        shownDemo = true
        let items = Demo.scenario == .mixed ? Demo.mixed : Demo.scenario == .every ? Demo.every : Demo.full, first = items[0]
        switch Demo.screen {
        case .list: break
        // -kind passport: that one instead of the first card.
        case .kinds: model.add(nil)
        case .item where Demo.kind != nil: model.path = ((Demo.scenario == .every ? Demo.every : Demo.mixed).first { $0.kind == Demo.kind }).map { [$0.id] } ?? []
        case .edit where Demo.kind != nil, .shots where Demo.kind != nil, .choices where Demo.kind != nil: if let one = (Demo.scenario == .every ? Demo.every : Demo.mixed).first(where:{ $0.kind == Demo.kind }) { model.path = [one.id]; model.edit(one.id) }
        case .item: model.path = [first.id]
        case .shown: model.path = [first.id]; model.toggleCover(first.id)
        case .settings: model.settings = true
        case .word: model.path = [first.id]; model.sharing = .tell(item:first.id,photo:first.photos[0].id)
        case .share: model.path = [first.id]; model.sharing = .which(first.id)
        case .amex: model.path = [Demo.full[1].id]
        case .passport: model.path = (items.first { $0.kind == .passport }).map { [$0.id] } ?? []
        case .photo: model.path = [first.id]; model.view(first.photos[0].id,of:first.id)
        case .edit, .shots, .choices: model.path = [first.id]; model.edit(first.id)
        case .bin: model.openTrash()
        case .thrown: if let thing = model.bin.trash.items.first(where:{ !$0.item.photos.isEmpty }) { model.openThrown(thing.id) }
        case .picture: if let thing = model.bin.trash.pictures.first { model.openThrown(thing.id) }
        case .delete: model.path = [first.id]; model.askDelete(model.item(first.id)!)
        case .forGood: if let thing = model.bin.trash.items.first(where:{ !$0.item.photos.isEmpty }) { model.openThrown(thing.id); model.askForGood(thing) }
        case .emptying: model.openTrash(); model.askEmpty()
        case .offer: model.askDelete(model.item(first.id)!); await model.answerTrash()
        case .exporting: model.settings = true; model.openExport()
        case .exported: model.settings = true; model.showBackup(.export,.ready(.demo))
        case .stored: model.settings = true; model.showBackup(.export,.stored(.demo))
        case .importing: model.settings = true; model.openImport()
        case .sealed:
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("TouchSafe 2026-12-19.touchsafe")
            try? (Export.header+Data(count:100)).write(to:file)
            model.settings = true; model.showBackup(.importing,.asking,try? ExportSource(file))
        case .brought: model.settings = true; model.showBackup(.importing,.brought(Imported(items:[first.id,Demo.full[1].id],pictures:3,here:4,missing:["Back picture of Cedar Travel Rewards"],aside:["Harbor Bank"]),titles:["Harbor Bank","Northwind Gold"]))
        case .choose: model.openChoice(first.id)
        case .texts: model.openChoice(Demo.full[1].id); model.toggleCover(AppModel.choosePage)
        case .pictures: model.openChoice(Demo.full[3].id)
        case .dropped: model.openChoice(Demo.mixed[4].id)
        case .kept: model.openChoice(first.id); model.choice.picks.text = model.item(first.id)?.question?.texts[1].mark; model.toggleCover(AppModel.choosePage)
        // -oldKey YES: with -icloud ready or typed, a key that was replaced is typed, and its question is open.
        case .cloud: model.desk.page = .connect; if UserDefaults.standard.bool(forKey:"oldKey") { await model.connect(password:Demo.oldPassword) }
        case .password: model.desk.page = .password
        case .devices: model.openDevices()
        case .copies: model.openCopies()
        case .pin: break                                // the door, see DoorView
        case .pinSetup: model.offerPin()
        case .pinOn: model.settings = true; model.openPin()
        case .express: model.path = [Demo.express.id]
        case .abroad: model.path = [Demo.abroad.id]
        case .off: model.settings = true; model.desk.question = .off
        case .erase: model.settings = true; model.openErase()
        case .scan: model.add(Demo.kind ?? .card); if let form = model.form { try? await Task.sleep(for:.seconds(1)); model.scan(form) }
        case .scanned, .check:
            let kind = Demo.kind ?? .card
            model.add(kind)
            guard let form = model.form, let pages = try? DemoPictures.pages(kind) else { return }
            await model.take(pages,into:form)
            if Demo.screen == .check {
                while form.isLooking { try? await Task.sleep(for:.milliseconds(100)) }
                await model.save(form)
            }
        case .cleaned:
            model.add()
            guard let form = model.form, let scan = try? DemoPictures.printed(DemoPictures.olderFront,.init(tilt:2)) else { return }
            await model.take([scan],into:form)
            if let shot = form.shots.first, case .new(let clean) = shot.source { await model.cut(clean.jpeg,into:form,replacing:shot) }
        case .file, .fileShare:
            guard let one = Demo.mixed.first(where:{ !$0.files.isEmpty }) else { return }
            model.path = [one.id]
            try? await Task.sleep(for:.seconds(1))
            if Demo.screen == .file { model.view(one.files[0].id,of:one.id) } else { await model.share(one.files[0].id,of:one.id) }
        case .fileChoices: if let one = Demo.mixed.first(where:{ !$0.files.isEmpty }) { model.path = [one.id]; model.edit(one.id) }
        case .people, .peopleAdd, .myCode, .sendCard, .person, .cardWords, .replyWords, .cardSent, .shareItem, .shareSent, .received, .stranger, .expired, .openingFile: await model.showPeople(Demo.screen)
        case .add, .filled, .cut:
            model.add(Demo.kind ?? .card)
            guard let form = model.form, Demo.screen != .add else { return }
            if Demo.screen == .filled {
                form.item.title = "Northwind Gold"; form.item.fields = Demo.full[1].fields
                if let page = try? DemoPictures.card(Demo.full[1],.front) { await model.take([page],into:form) }
            } else if let table = try? DemoPictures.card(first,.front,onTable:true) { await model.cut(table,into:form) }
        }
        // -reveal 8: the PIN or the Social Security number of the page, shown, with the clock standing still.
        if let left = Demo.reveal, let id = model.path.last, let item = model.item(id) { model.show(item.kind == .socialSecurity ? .ssn : .pin,of:id,left:left,ticks:false) }
    }
    #endif
}
