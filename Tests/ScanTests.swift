import CoreGraphics
import Foundation

// The way through the sides, with a camera that shows what the test puts in front of it.
@MainActor private final class TestCamera: ScanCamera {
    var scene = DemoScene(), photo: DemoScene?, hasLight = true, lit = false, fails = false, slow = false
    private(set) var runs = false, starts = 0, photos = 0
    private var look: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?, trouble: (@MainActor (CameraTrouble?) -> Void)?, clock = 0.0
    private(set) var late: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) { self.look = look; late = look; self.trouble = trouble; runs = true; starts += 1 }
    func stop() { runs = false; look = nil }
    func light(_ on: Bool) { lit = on }
    func take() async throws -> Data {
        photos += 1
        if fails { throw Failed(message:"no picture") }
        if slow { try? await Task.sleep(for:.milliseconds(300)) }
        return try PictureEdit.jpeg((photo ?? scene).image(1500)!,quality:0.9)
    }
    func say(_ what: CameraTrouble?) { trouble?(what) }
    // So many looks, a tenth of a second apart.
    func show(_ times: Int) async {
        guard let image = scene.image(720) else { return }
        for _ in 0..<times {
            clock += 0.1
            guard let look = look else { break }
            let at = clock
            await Task.detached { look(image,at,false) }.value
            await Task.yield()
        }
        try? await Task.sleep(for:.milliseconds(20))
    }
    // What a camera thread that has not heard of the end may still send.
    func sendLate() async { if let late = late, let image = scene.image(720) { clock += 0.1; let at = clock; await Task.detached { late(image,at,false) }.value; try? await Task.sleep(for:.milliseconds(20)) } }
}

enum ScanTests { @MainActor static func run() async {
    let m = CGPoint(x:0.5,y:2.0/3), front = DemoScene(cards:[.init(middle:m)]), back = DemoScene(cards:[.init(face:.back,middle:m)]), none = DemoScene(cards:[])
    func until(_ what: String,_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<1500 { if done() { return }; try? await Task.sleep(for:.milliseconds(10)) }
        throw Failed(message:"never: \(what)")
    }
    func begun(_ camera: TestCamera?,allowed: Bool = true,item: Item? = nil,kind: Kind = .card,reads: Bool = false) async throws -> (AppModel,CardForm) {
        // A picture from the camera is turned upright by reading its print, and the first reading of a program waits for the
        // system, longer than a test waits for a picture. Run alone, no test before this one has waited for it.
        if camera != nil { try await readerReady() }
        var phone = PhoneActions()
        phone.camera = { camera }; phone.mayUseCamera = { allowed }
        var services = Services.demo()
        if !reads { services.text = QuietReader() }
        let model = AppModel(services,phone:phone)
        await model.start(); model.moved(to:.active)
        try await until("open") { model.isOpen }
        if let item = item { model.edit(item.id) } else { model.add(kind) }
        return (model,model.form!)
    }
    func isShown(_ scan: Scan) -> Bool { if case .shown = scan.phase { return true } else { return false } }
    // Looks until the picture is taken by itself.
    func taken(_ camera: TestCamera,_ scan: Scan,_ scene: DemoScene) async throws {
        camera.scene = scene
        // One that is not sharp is thrown away, and the next one comes by itself.
        for _ in 0..<80 where !isShown(scan) { if scan.phase == .aiming { await camera.show(1) } else { try? await Task.sleep(for:.milliseconds(20)) } }
        try await until("a picture by itself, \(scan.phase), \(scan.hint)") { isShown(scan) }
    }
    await test("T-175 front, turn over, back: both come by themselves and each has its side") {
        let camera = TestCamera(), (model,form) = try await begun(camera)
        model.scan(form); let scan = form.scan!
        try await until("the camera") { camera.runs }
        try expect(scan.title == "Front of the card" && scan.count == "Side 1 of 2" && scan.step.skip == nil,"\(scan.title), \(scan.count ?? "")")
        try await taken(camera,scan,front)
        try expect(!camera.runs && form.shots.isEmpty && scan.taken == 1,"before the yes: \(camera.runs), \(form.shots.count)")
        model.useScan(form)
        try expect(scan.title == "Now turn it over" && scan.count == "Side 2 of 2" && camera.runs,"\(scan.title)")
        await camera.show(25)
        try expect(scan.phase == .aiming && scan.title == "Now turn it over","the front was taken for the back")
        camera.scene = none; await camera.show(8)
        try expect(scan.title == "Back of the card","\(scan.title)")
        try await taken(camera,scan,back)
        model.useScan(form)
        try expect(form.scan == nil && !camera.runs,"the camera is still there")
        try await until("both in the form") { form.shots.count == 2 && !form.busy && !form.isLooking }
        try expect(form.shots.map(\.side) == [.front,.back] && form.missingSteps.isEmpty && form.problem == nil,"\(form.shots.map(\.side))")
        form[.number] = "4539 0000 1234 4821"
        await model.save(form)
        try expect(model.items.contains { $0.photos.map(\.side) == [.front,.back] && $0.photos[0].width > $0.photos[0].height },"not saved with its sides")
    }
    await test("T-175 the back can be left out, and only what is missing is asked for") {
        let camera = TestCamera(), (model,form) = try await begun(camera)
        model.scan(form); try await until("the camera") { camera.runs }
        model.skipScan(form); try expect(form.scan?.at == 0,"the front was left out")
        try await taken(camera,form.scan!,front)
        model.useScan(form); model.skipScan(form)
        try expect(form.scan == nil && !camera.runs,"still asking")
        try await until("the front") { form.shots.count == 1 && !form.busy }
        try expect(form.missingSteps.map(\.side) == [.back] && form.doneSteps.map(\.side) == [.front],"\(form.missingSteps)")
        model.scan(form)
        try expect(form.scan?.steps.map(\.side) == [.back] && form.scan?.count == nil && form.scan?.title == "Back of the card","\(form.scan?.title ?? "")")
        try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,back); model.useScan(form)
        try await until("the back") { form.shots.count == 2 && !form.busy }
        try expect(form.shots.map(\.side) == [.front,.back],"\(form.shots.map(\.side))")
        // The front again takes the place of the first one and nothing else.
        let old = form.shots
        model.scan(form,again:.front); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,DemoScene(cards:[.init(face:.red,middle:m)])); model.useScan(form)
        try await until("the new front") { form.shots[0] != old[0] && !form.busy }
        try expect(form.shots.map(\.side) == [.front,.back] && form.shots[1] == old[1] && form.shots[0].id != old[0].id,"\(form.shots.map(\.side))")
    }
    await test("T-175 a saved side that is taken again goes only with Save") {
        let camera = TestCamera(), item = Demo.full[0], (model,form) = try await begun(camera,item:item)
        try expect(form.missingSteps.isEmpty,"a whole card misses something")
        model.scan(form,again:.back); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,back); model.useScan(form)
        try await until("the new back") { form.shots.count == 3 && !form.busy && !form.isLooking }
        try expect(form.shots.map(\.side) == [.front,.back,.back] && form.shots.map(\.removed) == [false,true,false],"\(form.shots.map(\.removed))")
        await model.save(form)
        let photos = model.item(item.id)?.photos ?? []
        try expect(photos.map(\.side) == [.front,.back] && photos[0].id == item.photos[0].id && photos[1].id != item.photos[1].id,"\(photos)")
    }
    await test("T-175 a lock stops the camera and drops the picture nobody has said yes to") {
        let camera = TestCamera(), (model,form) = try await begun(camera)
        form.item.title = "Harbor"
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        // Only covered: the camera stops, and goes on afterwards.
        model.moved(to:.inactive); try expect(!camera.runs && form.scan === scan,"it films behind the cover")
        await camera.sendLate(); try expect(scan.phase == .starting && scan.card == nil,"a late look got in")
        model.moved(to:.active); try expect(camera.runs && scan.phase == .aiming,"it does not go on: \(scan.phase)")
        try await taken(camera,scan,front); model.useScan(form)
        try await until("the front") { form.shots.count == 1 && !form.busy }
        try await taken(camera,scan,back)
        model.moved(to:.inactive); try expect(isShown(scan),"covering threw a picture away")
        model.moved(to:.background)
        try expect(!model.isOpen && form.scan == nil && !camera.runs && !isShown(scan),"a picture outlived the lock: \(scan.phase)")
        model.moved(to:.active); try await until("open again") { model.isOpen }
        try expect(model.form === form && form.shots.map(\.side) == [.front] && form.item.title == "Harbor" && !camera.runs,"the form lost something")
    }
    await test("T-175 a lock while the picture is being taken lets nothing through") {
        let camera = TestCamera(), (model,form) = try await begun(camera); camera.slow = true
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        camera.scene = front; let work = Task { await scan.take() }
        try await until("the picture is asked for") { camera.photos == 1 }
        model.lock(); await work.value
        try expect(form.shots.isEmpty && form.cutting == nil && !isShown(scan) && scan.uncut == nil && scan.taken == 0,"\(scan.phase)")
    }
    await test("T-175 without certain edges the whole picture goes to the cutting screen") {
        let camera = TestCamera(), (model,form) = try await begun(camera)
        var hidden = DemoScene(cards:[.init(face:.plain,middle:m)],table:DemoScene.paper); hidden.shadow = false
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        camera.scene = hidden; await camera.show(12); try expect(camera.photos == 0,"taken by itself without edges")
        await scan.take(); try expect(scan.uncut != nil && !camera.runs,"\(scan.phase)")
        model.cutScan(form)
        guard let cutting = form.cutting else { throw Failed(message:"nothing to cut") }
        try expect(cutting.side == .front && cutting.edit.crop.width > 0.7 && cutting.edit.crop.width < 1 && cutting.edit.crop.height < 0.6,"\(cutting.edit.crop)")
        // Cancel goes back to the camera and not to the next side.
        form.cutting = nil; model.cutEnded(form); try expect(scan.at == 0 && scan.phase == .aiming && camera.runs,"\(scan.phase)")
        await scan.take(); model.cutScan(form); await model.finishCutting(form); model.cutEnded(form)
        try expect(form.shots.map(\.side) == [.front] && scan.at == 1 && scan.title == "Now turn it over","\(scan.at) \(scan.title)")
        // Nothing to compare with, so the card has to be away for a moment first.
        await camera.show(10); try expect(camera.photos == 2,"taken at once")
    }
    await test("T-175 a blurred picture is tried again, then shown, and the button always takes one") {
        let camera = TestCamera(), (model,form) = try await begun(camera)
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        var blurred = front; blurred.blur = 0.02; camera.photo = blurred; camera.scene = front
        for _ in 0..<80 where !isShown(scan) { await camera.show(1); if scan.phase == .taking { try await until("an answer") { scan.phase != .taking } } }
        guard case .shown(_,let sharp) = scan.phase else { throw Failed(message:"nothing is ever shown: \(scan.phase)") }
        try expect(!sharp && camera.photos == Scan.most,"sharp \(sharp), \(camera.photos) pictures")
        scan.again(); try expect(scan.phase == .aiming && scan.at == 0 && camera.runs,"Take Again")
        let before = camera.photos; await scan.take(); try expect(isShown(scan) && camera.photos == before+1,"the button")
    }
    await test("T-175 each trouble with the camera has plain words, and a picture can still come in") {
        let (model,form) = try await begun(nil)
        model.scan(form); try await until("no camera") { form.scan?.phase == .trouble(.missing) }
        let data = try PictureEdit.jpeg(front.image(900)!,quality:0.9)
        await model.chosen(Data("not a picture".utf8),form,form.scan!); try expect(form.cutting == nil && form.problem != nil,"nonsense to cut")
        await model.chosen(data,form,form.scan!); try expect(form.cutting?.side == .front && form.problem == nil,"not to cut")
        await model.finishCutting(form); model.cutEnded(form); try expect(form.scan?.at == 1 && form.scan?.phase == .trouble(.missing),"the back: \(String(describing:form.scan?.phase))")
        await model.chosen(data,form,form.scan!); await model.finishCutting(form); model.cutEnded(form)
        try expect(form.scan == nil && form.shots.map(\.side) == [.front,.back],"\(form.shots.map(\.side))")

        let camera = TestCamera(), (other,second) = try await begun(camera,allowed:false)
        other.scan(second); try await until("refused") { second.scan?.phase == .trouble(.refused) }; try expect(camera.starts == 0,"it films without leave")
        let third = TestCamera(), (again,last) = try await begun(third)
        again.scan(last); try await until("the camera") { third.runs }
        for trouble in [CameraTrouble.inUse,.beside] {
            third.say(trouble); try expect(last.scan?.phase == .trouble(trouble),"\(trouble)")
            third.say(nil); try expect(last.scan?.phase == .aiming && third.runs,"it does not go on after \(trouble)")
        }
        third.fails = true; await last.scan?.take(); try expect(last.scan?.phase == .trouble(.stopped),"a failed picture")
        third.fails = false; last.scan?.again(); try expect(last.scan?.phase == .aiming,"Try Again")
        for trouble in [CameraTrouble.refused,.missing,.inUse,.beside,.stopped] { try expect(!trouble.title.isEmpty && trouble.text.contains("choose a picture") || trouble == .missing,"\(trouble)") }
    }
    await test("T-175 two sides in a row both arrive, however long the first one takes") {
        let (model,form) = try await begun(nil), data = try PictureEdit.jpeg(front.image(2400)!,quality:0.9)
        async let a = model.take(Scanned(jpeg:data,side:.front),into:form)
        async let b = model.take(Scanned(jpeg:data,side:.back),into:form)
        let done = await [a,b]; try expect(done == [true,true] && Set(form.shots.map(\.side)) == [.front,.back] && !form.busy,"\(done) \(form.shots.map(\.side))")
        let bad = await model.take(Scanned(jpeg:Data([1,2,3]),side:.front),into:form); try expect(!bad && form.problem != nil && form.shots.count == 2,"a broken picture")
    }
    await test("T-175 in the dark the light is offered only where there is one") {
        for has in [true,false] {
            let camera = TestCamera(), (model,form) = try await begun(camera); camera.hasLight = has
            model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
            var dark = front; dark.light = 0.15; camera.scene = dark; await camera.show(30)
            try expect(scan.hint == .light && scan.words.contains("Touch Light") == has,"light \(has): \(scan.hint), \(scan.words)")
            if has { scan.light(); try expect(camera.lit && !scan.words.contains("Touch Light"),"already on: \(scan.words)") }
            model.endScan(form); try expect(!camera.runs && form.scan == nil,"still there")
        }
    }
    await test("T-175 a card from the camera is cleaned, read, compared and saved with both sides") {
        let camera = TestCamera(), (model,form) = try await begun(camera,reads:true)
        let one = DemoScene(cards:[.init(face:.sheet(.card,0),middle:m,angle:2)]), two = DemoScene(cards:[.init(face:.sheet(.card,1),middle:m,angle:-2)])
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        try await taken(camera,scan,one)
        try await until("the cleaned picture") { scan.ready != nil }
        guard let ready = scan.ready else { throw Failed(message:"not cleaned") }
        // In the shape of a card, so it is shown with round corners and without the table in them.
        try expect(CardPicture.roundness(ready.best.width,ready.best.height) > 0,"\(ready.best.width) by \(ready.best.height)")
        model.useScan(form); try await until("the front") { form.shots.count == 1 }
        try expect(form.shots[0].source == .new(ready.best) && form.shots[0].taken == (ready.better == nil ? nil : ready.plain),"it was cleaned a second time, or another picture went in")
        try expect(form.checking == nil,"it asks while the back is still to come")
        try await taken(camera,scan,two); model.useScan(form)
        try expect(form.scan == nil,"the camera is still there")
        try await until("the question, \(form.unchecked)") { form.checking != nil }
        try expect(form.checking == .save && CardWords.compact(form[.number]) == "4000056655665556" && form[.expires] == "09/29" && form[.code] == "407","\(form.item.fields)")
        try expect(form.shots.map(\.side) == [.front,.back] && model.items.count == Demo.full.count,"saved before anybody said yes")
        await model.confirm(form.unchecked,in:form)
        guard let saved = model.items.first(where:{ $0[.number] == "4000056655665556" }) else { throw Failed(message:"not saved") }
        try expect(saved.photos.map(\.side) == [.front,.back] && saved.shownTitle == "Harbor Bank" && model.form == nil,"\(saved)")
    }
    await test("T-175 a side that is taken again takes its values along, and nothing asks after a lock") {
        let camera = TestCamera(), (model,form) = try await begun(camera,reads:true), read = DemoScene(cards:[.init(face:.sheet(.card,1),middle:m)])
        model.scan(form,again:.back); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,read); model.useScan(form)
        try await until("the question") { form.checking != nil }
        try expect(CardWords.compact(form[.number]) == "4000056655665556","\(form.item.fields)"); form.checking = nil
        model.scan(form,again:.back); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,DemoScene(cards:[.init(face:.plain,middle:m)])); model.useScan(form)
        try await until("the new back was read") { !form.busy && !form.isLooking && form.shots.count == 1 }
        try expect(form[.number].isEmpty && !form.unchecked.contains(.field(.number)),"a value of the old picture stayed: \(form.item.fields)")
        model.scan(form,again:.back); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,read); model.useScan(form)
        model.lock(); try expect(form.checking == nil && !form.asksNext,"it still wants to ask")
        model.moved(to:.active); await model.unlock(); try await until("open again") { model.isOpen }
        try await until("the picture is in") { !form.busy }; try? await Task.sleep(for:.milliseconds(400))
        try expect(form.checking == nil && model.form === form && form.shots.map(\.side) == [.back],"a question by itself after a lock")
    }
    await test("T-175 a passport and a license are asked for by their own names and read") {
        let camera = TestCamera(), (model,form) = try await begun(camera,kind:.passport,reads:true)
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        try expect(scan.title == "Page with the photo" && scan.count == nil,"\(scan.title)")
        try await taken(camera,scan,DemoScene(cards:[.init(face:.sheet(.passport,0),middle:m,width:0.8)])); model.useScan(form)
        try await until("the question") { form.checking != nil }
        try expect(form.scan == nil && form[.number] == "L898902C3" && form.shots.map(\.side) == [.front],"\(form.item.fields)")
        let other = TestCamera(), (second,license) = try await begun(other,kind:.license,reads:true)
        second.scan(license); try await until("the camera") { other.runs }
        try expect(license.scan?.title == "Front of the license","\(license.scan?.title ?? "")")
        try await taken(other,license.scan!,DemoScene(cards:[.init(face:.sheet(.license,0),middle:m)])); second.useScan(license)
        try await taken(other,license.scan!,DemoScene(cards:[.init(face:.sheet(.license,1),middle:m)])); second.useScan(license)
        try await until("the question") { license.checking != nil }
        try expect(license[.number].filter(\.isNumber).hasPrefix("620") && license.shots.map(\.side) == [.front,.back],"\(license.item.fields)")
    }
    await test("T-129 a deleted passport keeps its real picture in the Trash, through a lock and back into the list") {
        let model = AppModel(.demo(.mixed)); await model.start(); model.moved(to:.active); try await until("open") { model.isOpen }
        guard let passport = model.items.first(where:{ $0.kind == .passport }), let photo = passport.photos.first else { throw Failed(message:"no passport") }
        model.path = [passport.id]; model.askDelete(passport); await model.answerTrash()
        try expect(!model.items.contains { $0.id == passport.id } && model.bin.trash[passport.id]?.item.kind == .passport && model.bin.offer?.thing == passport.id,"not in the Trash")
        let small = await model.loadPreview(photo.id,Previews.row); try expect(small != nil && model.preview(photo.id,Previews.row) != nil,"no picture in the Trash")
        model.openThrown(passport.id); model.toggleCover(passport.id); try expect(model.uncovered == passport.id,"its number cannot be shown")
        model.recorded(true); try expect(model.uncovered == nil && model.showsCover,"it can be seen in a recording"); model.recorded(false)
        model.edit(passport.id); try expect(model.form == nil,"it can be changed in the Trash")
        model.lock(); try expect(model.bin.trash.isEmpty && model.preview(photo.id,Previews.row) == nil && model.previews.count == 0,"something of it outlived the lock")
        await model.unlock(); try await until("open again") { model.isOpen }
        guard let thing = model.bin.trash[passport.id] else { throw Failed(message:"gone after the lock") }
        await model.putBack(thing); let back = model.item(passport.id)
        try expect(back?.fields == passport.fields && back?.photos == passport.photos && back?.title == passport.title && model.path == [passport.id] && model.bin.trash[passport.id] == nil,"\(String(describing:model.item(passport.id)))")
    }
    await test("T-131 the picture that a new one from the camera replaces goes to the Trash, and the new one stays in the card") {
        let camera = TestCamera(), item = Demo.full[0], (model,form) = try await begun(camera,item:item)
        model.scan(form,again:.back); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,back); model.useScan(form)
        try await until("the new back") { form.shots.count == 3 && !form.busy && !form.isLooking }
        await model.save(form)
        guard let thrown = model.bin.trash.pictures.first else { throw Failed(message:"the old back is not in the Trash") }
        try expect(thrown.id == item.photos[1].id && thrown.owner == item.id && model.bin.trash.things.count == 1,"\(model.bin.trash)")
        await model.putBack(thrown); let sides = model.item(item.id)?.photos.map(\.side) ?? []
        try expect(sides.filter { $0 == .back }.count == 2 && sides.count == 3,"one of the two backs is lost: \(sides)")
    }
    await test("T-129 deleting while a picture is still being read ends the reading, and nothing comes back by it") {
        let camera = TestCamera(), item = Demo.full[2], (model,form) = try await begun(camera,item:item,reads:true)
        model.scan(form,again:.front); try await until("the camera") { camera.runs }
        try await taken(camera,form.scan!,DemoScene(cards:[.init(face:.sheet(.card,0),middle:m)])); model.useScan(form)
        model.askDelete(item,unsaved:true); await model.answerTrash()
        try await until("the picture is through") { !form.busy }; try? await Task.sleep(for:.milliseconds(600))
        try expect(model.form == nil && form.checking == nil && !form.isLooking && model.bin.trash[item.id]?.item.photos.isEmpty == true && !model.items.contains { $0.id == item.id },"\(form.isLooking) \(model.bin.trash)")
    }
    await test("T-34 a recording covers every screen, stops the camera, and everything is there again afterwards") {
        let camera = TestCamera(), (model,form) = try await begun(camera), item = Demo.full[0]
        form.item.title = "Harbor"; form[.number] = "4539"; form.open = .number
        model.scan(form); let scan = form.scan!; try await until("the camera") { camera.runs }
        model.recorded(true)
        try expect(model.showsCover && model.tellsRecording && model.isOpen,"not covered")
        try expect(!camera.runs && form.open == nil && form.scan === scan,"the camera goes on, or a number stays in view")
        model.moved(to:.inactive); try expect(model.showsCover && !model.tellsRecording,"words in the app switcher")
        model.moved(to:.active); try expect(model.tellsRecording && !camera.runs,"looking away ended the cover")
        model.recorded(false)
        try expect(!model.showsCover && camera.runs && model.form === form && form[.number] == "4539","something is gone")
        model.endScan(form); model.form = nil; model.path = [item.id]
        model.toggleCover(item.id); try expect(model.uncovered == item.id,"Show does nothing")
        model.recorded(true); try expect(model.uncovered == nil,"a number stays in view below the cover")
        model.toggleCover(item.id); try expect(model.uncovered == nil,"it can be shown while the screen is recorded")
        model.recorded(false); try expect(model.uncovered == nil,"it comes back by itself")
        // Before the app is unlocked the lock screen stays, and behind it nothing opens into the recording.
        model.recorded(true); model.lock(); try expect(model.showsLock && !model.tellsRecording,"the lock screen is gone")
        await model.unlock(); try await until("open") { model.isOpen }; try expect(model.showsCover && model.tellsRecording,"unlocking shows the cards to the recording")
    }
} }
