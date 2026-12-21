import CoreGraphics
import Foundation

// The back of a card: a black stripe at the top and a light panel, both much clearer than the card's own edge on a dark
// table. Drawn backs only, through the code the camera uses. What they cannot show is a real lens, real light and a real hand.
@MainActor private final class BackCamera: ScanCamera {
    var scene = DemoScene()
    private(set) var runs = false, photos = 0
    private var look: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?, clock = 0.0
    var hasLight: Bool { false }
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) { self.look = look; runs = true }
    func stop() { runs = false; look = nil }
    func light(_ on: Bool) {}
    func take() async throws -> Data { photos += 1; return try PictureEdit.jpeg(scene.image(1500)!,quality:0.9) }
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
}

enum BackTests { @MainActor static func run() async {
    let m = CGPoint(x:0.5,y:2.0/3), view = CGSize(width:3,height:4), back = Kind.card.scanSteps[1]
    let dark: (CGFloat,CGFloat,CGFloat) = (0.07,0.07,0.08), black: (CGFloat,CGFloat,CGFloat) = (0.11,0.11,0.13), pale: (CGFloat,CGFloat,CGFloat) = (0.84,0.83,0.81)
    func card(_ back: DemoScene.Back,_ middle: CGPoint = m,width: CGFloat = 0.78,angle: CGFloat) -> DemoScene.Card { .init(face:.striped(back),middle:middle,width:width,angle:angle) }
    let backs: [(String,DemoScene)] = [
        ("dark blue on a dark table",DemoScene(cards:[card(.navy,angle:2)],table:dark)),
        ("dark blue, tilted and off the middle",DemoScene(cards:[card(.navy,CGPoint(x:0.52,y:0.66),width:0.72,angle:-6)],table:dark)),
        ("dark blue, small in the frame",DemoScene(cards:[card(.navy,width:0.6,angle:1)],table:dark)),
        ("a panel the shape of a card",DemoScene(cards:[card(.block,angle:1)],table:dark)),
        ("a panel the shape of a card, on black",DemoScene(cards:[card(.block,angle:-2)],table:black)),
        ("white on a light table",DemoScene(cards:[card(.white,angle:2)],table:pale)),
        ("white on a dark table",DemoScene(cards:[card(.white,angle:-3)],table:dark)),
        ("dark blue on a brown table",DemoScene(cards:[card(.navy,angle:2)]))
    ]
    // A black card on a nearly black table: its edge is lost in the grain of the picture.
    let unseen = DemoScene(cards:[card(.black,angle:-3)],table:dark)
    func real(_ scene: DemoScene) -> CardQuad { CardQuad(corners:scene.quad(scene.cards[0]).corners)! }
    func off(_ a: CardQuad,_ b: CardQuad) -> CGFloat { zip(a.corners,b.corners).map { CardQuad.far($0,$1) }.max()!/b.long }
    func drawn(_ scene: DemoScene,_ width: Int) throws -> CGImage { guard let image = scene.image(width) else { throw Failed(message:"no picture") }; return image }
    // The stripe lies in the upper part of the picture and the light panel below it: more than the panel alone.
    func holdsStripe(_ jpeg: Data) -> Bool {
        guard let image = try? PictureEdit.upright(jpeg,longest:1000), let raster = Raster(image,longest:400) else { return false }
        let column = (0..<raster.height).map { Raster.light(raster.color(CGFloat(raster.width)/2,CGFloat($0)+0.5)) }
        let top = column.prefix(raster.height*2/5), low = column.suffix(raster.height/2)
        return (top.min() ?? 255) < 30 && (low.max() ?? 0) > 180
    }
    // Looks as the camera sends them, a tenth of a second apart, and what the screen shows after each.
    func watch(_ scene: DemoScene,seconds: Double) throws -> (last: ScanJudge.Verdict,taken: Double?) {
        guard let sight = ScanDesk.sight(try drawn(scene,720),at:0,strained:false,view:view,shape:back.shape) else { throw Failed(message:"no look") }
        var judge = ScanJudge(back,window:ScanWindow(view:view,tall:4.0/3,shape:back.shape)), last: ScanJudge.Verdict?, taken: Double?
        for i in 0..<Int(seconds*10) {
            var one = sight; one.at = Double(i)/10
            let verdict = judge.look(one)
            if verdict.take, taken == nil { taken = one.at }
            last = verdict
        }
        return (last!,taken)
    }

    await test("T-560 the frame holds the outer edge of a back, not its stripe or its panel, and the picture comes by itself") {
        var wrong: [String] = []
        for (name,scene) in backs {
            guard let sight = ScanDesk.sight(try drawn(scene,720),at:0,strained:false,view:view,shape:back.shape),
                  let best = sight.cards.first(where:{ $0.isCertain && back.shape.part(of:$0.quad) != nil }) else { wrong.append("\(name): no card of its shape"); continue }
            if off(best.quad,real(scene)) > 0.008 { wrong.append("\(name): a corner is off by \(off(best.quad,real(scene)))"); continue }
            let run = try watch(scene,seconds:5)
            guard let framed = run.last.card else { wrong.append("\(name): no frame, \(run.last.hint)"); continue }
            if off(framed,real(scene)) > 0.008 { wrong.append("\(name): the frame is off by \(off(framed,real(scene)))") }
            if run.taken == nil { wrong.append("\(name): never taken, \(run.last.hint)") }
        }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
    }
    await test("T-561 a back is cut at its outer edge with its stripe, and its number and code are still read") {
        try await readerReady()
        let today = Calendar(identifier:.gregorian).date(from:DateComponents(year:2026,month:12,day:20))!
        var wrong: [String] = []
        for (name,scene) in backs {
            let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(scene,2400),quality:0.9),back,view:view)
            guard let picture = done.card else { wrong.append("\(name): nothing cut"); continue }
            let image = try PictureEdit.upright(picture.jpeg,longest:4000), raster = Raster(image,longest:800)!
            func at(_ x: CGFloat,_ y: CGFloat) -> SIMD3<Float> { raster.color(x*CGFloat(raster.width),y*CGFloat(raster.height)) }
            let ratio = CGFloat(image.width)/CGFloat(image.height), stripe = at(0.5,0.2), above = at(0.5,0.04), below = at(0.5,0.55)
            if abs(ratio/1.586-1) > 0.01 { wrong.append("\(name): \(image.width) by \(image.height)") }
            // The stripe lies where it belongs, with a little of the card above it, and the panel below it.
            if Raster.light(stripe) > Raster.light(below)-120 { wrong.append("\(name): no stripe at the top, \(stripe), \(below)") }
            if ((above-stripe)*(above-stripe)).sum() < 20*20 { wrong.append("\(name): it starts at the stripe, \(above)") }
            // No table at the edges.
            let table = SIMD3<Float>(Float(scene.table.0),Float(scene.table.1),Float(scene.table.2))*255
            for (x,y) in [(0.006,0.6),(0.994,0.6),(0.5,0.988)] { let d = at(x,y)-table; if abs(d.x)+abs(d.y)+abs(d.z) < 0.12*255 { wrong.append("\(name): the table at \(x),\(y)") } }
            let reading = try await vision.card(picture.jpeg,today:today)
            if reading.found[.field(.number)]?.value != DemoScene.back.number { wrong.append("\(name): the number \(reading.found[.field(.number)]?.value ?? "nothing")") }
            if reading.codes[3]?.value != DemoScene.back.code { wrong.append("\(name): the code \(reading.codes[3]?.value ?? "nothing")") }
        }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
    }
    await test("T-562 a back whose edge cannot be seen is never taken by its panel, and the screen says to touch Take Picture") {
        // The panel alone is no card: it does not count, and it is not cut out.
        let run = try watch(unseen,seconds:9)
        try expect(run.taken == nil,"taken after \(run.taken ?? -1) seconds")
        try expect(run.last.hint == .search && run.last.card == nil,"\(run.last.hint), framed \(run.last.card != nil)")
        try expect(ScanHint.search.words(back).contains("Take Picture"),ScanHint.search.words(back))
        let early = try watch(unseen,seconds:3)
        try expect(early.last.hint == .shape && early.last.card != nil,"at first: \(early.last.hint)")
        // Take Picture: the cutting screen with the frame, or what shows of the card, stripe and panel together. Never the panel alone.
        let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(unseen,1500),quality:0.9),back,view:view)
        try expect(!done.framed && (done.card == nil || holdsStripe(done.card!.jpeg)),"the panel was cut out as the card")
        let guide = ScanWindow(view:view,tall:4.0/3,shape:.card).guide
        try expect(done.frame.minX < guide.minX && done.frame.maxX > guide.maxX && done.frame.width < 1,"the frame to cut by hand: \(done.frame)")
    }
    await test("T-563 front, turn over, a striped back on a dark table: both come by themselves, and an unseen edge goes to cutting by hand") {
        try await readerReady()         // turning the cut picture upright reads it, and the first reading waits for the system
        let camera = BackCamera()
        var phone = PhoneActions()
        phone.camera = { camera }; phone.mayUseCamera = { true }
        var services = Services.demo(); services.text = QuietReader()
        let model = AppModel(services,phone:phone)
        await model.start(); model.moved(to:.active)
        @MainActor func until(_ what: String,_ done: @MainActor () -> Bool) async throws {
            for _ in 0..<1500 { if done() { return }; try? await Task.sleep(for:.milliseconds(10)) }
            throw Failed(message:"never: \(what)")
        }
        @MainActor func shown(_ scan: Scan) -> Bool { if case .shown = scan.phase { return true } else { return false } }
        @MainActor func taken(_ scan: Scan,_ scene: DemoScene) async throws {
            camera.scene = scene
            for _ in 0..<80 where !shown(scan) { if scan.phase == .aiming { await camera.show(1) } else { try? await Task.sleep(for:.milliseconds(20)) } }
            do { try await until("a picture by itself") { shown(scan) } } catch {
                // Says which side, and what the finishing step makes of the picture the camera took, so a runner that differs shows how.
                let done = try? await ScanDesk.finish(PictureEdit.jpeg(scene.image(1500)!,quality:0.9),scan.step,view:view)
                throw Failed(message:"no picture by itself of the \(scan.step.side): \(scan.phase), \(scan.hint), cut by hand \(scan.uncut != nil); finished alone: card \(done?.card != nil), sharp \(done?.sharp ?? false)")
            }
        }
        try await until("open") { model.isOpen }
        model.add(.card); guard let form = model.form else { throw Failed(message:"no form") }
        model.scan(form); guard let scan = form.scan else { throw Failed(message:"no scan") }
        try await until("the camera") { camera.runs }
        try await taken(scan,DemoScene(cards:[.init(middle:m)],table:dark))
        model.useScan(form)
        try expect(scan.title == "Now turn it over","\(scan.title)")
        camera.scene = DemoScene(cards:[],table:dark); await camera.show(8)
        try await taken(scan,backs[0].1)
        guard case .shown(let picture,let sharp) = scan.phase else { throw Failed(message:"\(scan.phase)") }
        let image = try PictureEdit.upright(picture.jpeg,longest:4000)
        try expect(picture.side == .back && sharp && abs(CGFloat(image.width)/CGFloat(image.height)/1.586-1) < 0.01,"\(picture.side), sharp \(sharp), \(image.width) by \(image.height)")
        model.useScan(form)
        try await until("both in the form") { form.shots.count == 2 && !form.busy && !form.isLooking }
        try expect(form.shots.map(\.side) == [.front,.back],"\(form.shots.map(\.side))")
        // The back again, on a table where its edge does not show: nothing by itself, then Take Picture opens the cutting screen.
        model.scan(form,again:.back); guard let again = form.scan else { throw Failed(message:"no scan") }
        try await until("the camera") { camera.runs }
        camera.scene = unseen; await camera.show(80)
        try expect(camera.photos == 2 && again.hint == .search && again.card == nil,"\(camera.photos) pictures, \(again.hint)")
        await again.take()
        if case .shown(let taken,_) = again.phase { try expect(holdsStripe(taken.jpeg),"the panel alone") } else { try expect(again.uncut != nil,"\(again.phase)") }
        try expect(camera.photos == 3,"\(camera.photos) pictures")
    }
} }
