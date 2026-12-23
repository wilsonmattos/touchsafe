import CoreGraphics
import Foundation

// Frames that follow the document, pages of paper, and pages made into one PDF file. On drawn cards and pages,
// which cannot show a real lens, real paper or a real hand.
enum PageScanTests { @MainActor static func run() async {
    let m = CGPoint(x:0.5,y:2.0/3), view = CGSize(width:3,height:4)
    let dark: (CGFloat,CGFloat,CGFloat) = (0.45,0.36,0.28), pale: (CGFloat,CGFloat,CGFloat) = (0.84,0.83,0.81)
    func drawn(_ scene: DemoScene,_ width: Int = 1080) throws -> CGImage { guard let image = scene.image(width) else { throw Failed(message:"no picture") }; return image }
    func quad(_ w: CGFloat,_ h: CGFloat) -> CardQuad { CardQuad(CGRect(x:0.5-w/2,y:0.6-h/2,width:w,height:h)) }
    func off(_ a: CardQuad,_ b: CardQuad) -> CGFloat { zip(a.corners,b.corners).map { CardQuad.far($0,$1) }.max()!/b.long }
    func size(_ jpeg: Data) throws -> CGSize { let image = try PictureEdit.upright(jpeg,longest:8000); return CGSize(width:image.width,height:image.height) }
    let letter: CGFloat = 279.4/215.9, a4: CGFloat = 297/210

    await test("T-300 a page is US letter or A4, upright or lying, with the slack of a card") {
        let page = ScanShape.page
        for (name,w,h) in [("letter upright",0.6,0.6*letter),("letter lying",0.7,0.7/letter),("A4 upright",0.6,0.6*a4),("A4 lying",0.8,0.8/a4),("leaning a little",0.6,0.6*letter*0.86)] as [(String,CGFloat,CGFloat)] {
            try expect(page.part(of:quad(w,h)) != nil,"\(name) is not a page")
        }
        try expect(page.part(of:quad(0.9,0.9/2.6)) == nil && page.part(of:quad(0.3,0.3*2.6)) == nil,"a strip passes for a page")
        try expect(abs(page.nearest(letter)-letter) < 0.001 && abs(page.nearest(1/a4)-a4) < 0.001 && abs(page.nearest(1/letter*1.02)-letter) < 0.001,"A4 and letter are mixed up")
        try expect(page.upright && page.frameRatio < 1 && !page.turned().upright && page.turned().frameRatio > 1 && page.paper,"a page starts upright")
        try expect(!ScanShape.card.upright && ScanShape.card.standing(true).upright && !ScanShape.passport.standing(true).upright,"which shapes may stand")
        try expect(ScanShape.page.across > ScanShape.card.across*2,"the camera aims at a page as at a card")
    }

    await test("T-301 the frame has the shape of the document the way it lies, on every screen") {
        for (w,h) in [(390.0,480.0),(390,300),(700,820),(760,700),(300,900)] as [(CGFloat,CGFloat)] {
            for tall in [4.0/3,0.75] as [CGFloat] {
                for shape in [ScanShape.page,.page.turned(),.card.standing(true),.card] {
                    let window = ScanWindow(view:CGSize(width:w,height:h),tall:tall,shape:shape), f = window.frame
                    try expect(CGRect(x:0,y:0,width:w,height:h).insetBy(dx:-0.5,dy:-0.5).contains(f) && abs(f.width/f.height-shape.frameRatio) < 0.01 && abs(f.midX-w/2) < 0.5 && abs(f.midY-h/2) < 0.5,"\(w) by \(h), \(shape.upright): \(f)")
                    try expect((f.height > f.width) == shape.upright,"\(w) by \(h): the frame lies the wrong way")
                }
            }
        }
    }

    await test("T-301 the frame follows a document that lies the other way, and not a wavering hand") {
        let lying = quad(0.8,0.8/1.586), standing = quad(0.5,0.5*1.586)
        func play(_ follower: inout FrameFollower,_ seconds: Double,stands frame: Bool,_ found: (Double) -> CardQuad?) -> Double? {
            for i in 0..<Int(seconds*12) { let t = Double(i)/12; if follower.look(found(t),frameStands:frame,at:t) { return t } }
            return nil
        }
        var one = FrameFollower()
        let turned = play(&one,3,stands:false) { _ in standing }
        try expect(turned != nil && turned! >= 0.15 && turned! <= 0.8,"an upright card turns the frame after \(turned ?? -1)")
        var same = FrameFollower()
        try expect(play(&same,3,stands:false) { _ in lying } == nil && play(&same,3,stands:true) { _ in standing } == nil,"turned for a document that fits")
        var waver = FrameFollower()
        try expect(play(&waver,4,stands:false) { Int($0*12) % 2 == 0 ? standing : lying } == nil,"a hand that wavers turns the frame")
        var nothing = FrameFollower()
        try expect(play(&nothing,4,stands:false) { _ in nil } == nil && play(&nothing,4,stands:false) { _ in quad(0.6,0.6) } == nil,"turned for nothing, or for a square")
        var byHand = FrameFollower()
        byHand.turnedByHand()
        let later = play(&byHand,6,stands:false) { _ in standing }
        try expect(later != nil && later! >= FrameFollower.hold && later! <= FrameFollower.hold+0.7,"a turn by hand is undone after \(later ?? -1)")
    }

    await test("T-302 a page is found and cut in its own size: letter and A4, upright and lying, on a dark and a light table") {
        let scenes: [(String,DemoScene,CGFloat,ScanShape)] = [
            ("letter",DemoScene(cards:[.init(face:.paper(0),middle:m,width:0.7,angle:2)],table:dark),letter,.page),
            ("letter, tilted",DemoScene(cards:[.init(face:.paper(1),middle:m,width:0.66,angle:-8)],table:dark),letter,.page),
            ("A4",DemoScene(cards:[.init(face:.a4,middle:m,width:0.66,angle:1)],table:dark),a4,.page),
            ("letter on a light table",DemoScene(cards:[.init(face:.paper(2),middle:m,width:0.7,angle:-2)],table:pale),letter,.page),
            ("letter lying",DemoScene(cards:[.init(face:.wide,middle:m,width:0.86,angle:2)],table:dark),1/letter,.page.turned()),
            ("lying, frame still upright",DemoScene(cards:[.init(face:.wide,middle:m,width:0.8,angle:-1)],table:pale),1/letter,.page)]
        let step = ScanStep.paperPages
        for (name,scene,tallness,shape) in scenes {
            let guide = ScanWindow(view:view,tall:4.0/3,shape:shape).guide
            guard let best = EdgeFinder.cards(in:try drawn(scene),near:guide).first(where:\.isCertain) else { throw Failed(message:"\(name): nothing certain found") }
            try expect(off(best.quad,scene.quad(scene.cards[0])) < 0.008,"\(name): a corner is off by \(off(best.quad,scene.quad(scene.cards[0])))")
            let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(scene,2400),quality:0.9),step,shape:shape,view:view)
            guard let page = done.card, !done.framed else { throw Failed(message:"\(name): not cut out") }
            let cut = try size(page.jpeg)
            try expect(abs(cut.height/cut.width/tallness-1) < 0.01,"\(name): \(cut.width) by \(cut.height)")
            try expect(page.side == .other && done.sharp,"\(name): side \(page.side), sharp \(done.sharp)")
        }
    }

    await test("T-302 a card printed standing is cut standing, front and back") {
        for face in [DemoScene.Face.upright,.uprightBack] {
            let scene = DemoScene(cards:[.init(face:face,middle:m,width:0.5,angle:3)])
            for shape in [ScanShape.card,.card.standing(true)] {
                let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(scene,2400),quality:0.9),ScanStep.sides("card")[0],shape:shape,view:view)
                guard let card = done.card else { throw Failed(message:"\(face), frame standing \(shape.upright): no card") }
                let cut = try size(card.jpeg)
                try expect(abs(cut.height/cut.width/1.586-1) < 0.01,"\(face), frame standing \(shape.upright): \(cut.width) by \(cut.height)")
            }
        }
    }

    await test("T-303 paper whose edges cannot be seen is taken as it lies in the frame, a card goes to cutting by hand") {
        var hidden = DemoScene(cards:[.init(face:.paper(0),middle:m,width:0.7)],table:DemoScene.paper); hidden.shadow = false
        let data = try PictureEdit.jpeg(try drawn(hidden,1800),quality:0.9)
        let page = try await ScanDesk.finish(data,ScanStep.paperPages,view:view)
        guard let picture = page.card else { throw Failed(message:"a page without edges is a dead end") }
        let cut = try size(picture.jpeg), frame = page.frame
        try expect(page.framed && abs(cut.width/1800-frame.width) < 0.01 && abs(cut.height/2400-frame.height) < 0.01,"\(cut) for the frame \(frame)")
        try expect(frame.height*4/3 > frame.width && frame.width > 0.8,"the frame of a page: \(frame)")
        let paperCard = try await ScanDesk.finish(data,ScanStep.sides("registration",shape:.page)[0],view:view)
        try expect(paperCard.framed && paperCard.card?.side == .front,"paper with sides is not taken as it lies")
        var plain = DemoScene(cards:[.init(face:.plain,middle:m)],table:DemoScene.paper); plain.shadow = false
        let unseen = try PictureEdit.jpeg(try drawn(plain,1200),quality:0.9), card = try await ScanDesk.finish(unseen,ScanStep.sides("card")[0],view:view)
        try expect(card.card == nil && !card.framed && card.whole == unseen,"a card is not cut by hand")
    }

    await test("T-304 pages become one PDF file: one picture a page, each page its size, its name the day") {
        @MainActor func jpeg(_ w: Int,_ h: Int) throws -> Data {
            let scene = DemoScene(cards:[.init(face:.paper(w % 3),middle:CGPoint(x:0.5,y:0.5*CGFloat(h)/CGFloat(w)),width:0.9)],table:dark,tall:CGFloat(h)/CGFloat(w))
            return try PictureEdit.jpeg(try drawn(scene,w),quality:0.8)
        }
        let pictures = [try jpeg(1275,1650),try jpeg(1684,1190),try jpeg(900,900)]
        var calendar = Calendar(identifier:.gregorian); calendar.timeZone = TimeZone(identifier:"UTC")!
        let day = Date(timeIntervalSince1970:1_797_638_400)         // 2026-12-19 at midnight, UTC
        try expect(ScanPages.name(on:day,calendar) == "Scan 2026-12-19.pdf","\(ScanPages.name(on:day,calendar))")
        let file = try ScanPages.file(pictures,on:day)
        guard let provider = CGDataProvider(data:file.pdf as CFData), let pdf = CGPDFDocument(provider) else { throw Failed(message:"not a PDF") }
        try expect(file.pages == 3 && pdf.numberOfPages == 3,"\(pdf.numberOfPages) pages")
        let boxes = (1...3).compactMap { pdf.page(at:$0)?.getBoxRect(.mediaBox).size }
        try expect(boxes == [CGSize(width:612,height:792),CGSize(width:842,height:595),CGSize(width:792,height:792)],"\(boxes)")
        // Each picture is in it as it was, so nothing about the camera can be in it either.
        for (i,picture) in pictures.enumerated() { try expect(file.pdf.range(of:picture.subdata(in:600..<700)) != nil,"page \(i+1) was drawn again") }
        for word in ["GPS","DateTimeOriginal","{TIFF}"] { try expect(file.pdf.range(of:Data(word.utf8)) == nil,"\(word) in the file") }
        try expect(file.pdf.count < pictures.reduce(0) { $0+$1.count }+20_000,"\(file.pdf.count) bytes for \(pictures.reduce(0) { $0+$1.count })")
        for wrong in [[Data](),[Data("not a picture".utf8)]] {
            do { _ = try ScanPages.file(wrong,on:day); throw Failed(message:"a file from nothing") } catch is ScanPages.Unmade {}
        }
    }

    await test("T-305 pages are asked for by number, and can always be added") {
        let pages = Kind.note.scanSteps
        try expect(pages.count == 1 && pages[0].pages && pages[0].shape == .page && Kind.note.scanAll == "Scan Pages","\(pages)")
        try expect(Kind.note.scanSteps(without:[.other]).count == 1,"no more pages after the first one")
        for kind in [Kind.card,.license,.insurance,.membership,.passport] { try expect(!kind.scanSteps.contains(where:\.pages),"\(kind) asks for pages") }
        let paper = ScanStep.sides("registration",shape:.page)
        try expect(paper.map(\.side) == [.front,.back] && paper.allSatisfy { $0.shape.paper } && paper[0].title == "Front of the registration","\(paper.map(\.title))")
        guard let scan = Scan([.paperPages],camera:nil,allowed:{ true }) else { throw Failed(message:"no scan") }
        try expect(scan.title == "Page 1" && scan.pagesTaken == nil && scan.mayTurn,"\(scan.title)")
        let words = [ScanHint.aim,.search,.whole,.closer,.farther,.flat,.one,.shape,.light,.glare,.turn,.good].map { $0.words(ScanStep.paperPages) }
        try expect(words.allSatisfy { !$0.contains("card") && !$0.contains("\u{2014}") },"\(words)")
    }

    await test("T-306 several pages in a row: Add Page, Done, one file") {
        let camera = PageCamera()
        guard let scan = Scan([.paperPages],camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        await scan.begin()
        try expect(scan.phase == .aiming && camera.across == ScanShape.page.across,"\(scan.phase), aimed at \(camera.across)")
        for page in 1...3 {
            camera.page = page-1
            try expect(scan.title == "Page \(page)","\(scan.title)")
            await scan.take()
            guard case .shown = scan.phase else { throw Failed(message:"page \(page): \(scan.phase)") }
            try expect(!scan.framed,"page \(page) has no edges")
            if page < 3 { scan.addPage(); try expect(scan.pagesTaken == (page == 1 ? "1 page taken" : "\(page) pages taken") && scan.phase == .aiming,"\(scan.pagesTaken ?? "")") }
        }
        guard let file = try await scan.finishPages() else { throw Failed(message:"no file") }
        try expect(file.pages == 3 && scan.isDone && scan.kept.isEmpty && file.name.hasPrefix("Scan ") && file.name.hasSuffix(".pdf"),"\(file.pages), \(file.name)")
        // Done while the camera aims: the pages kept are the file, the one in view is not taken.
        guard let two = Scan([.paperPages],camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        await two.begin(); await two.take(); two.addPage()
        let one = try await two.finishPages()
        try expect(one?.pages == 1,"\(one?.pages ?? 0) pages")
        // A lock keeps what was said yes to, at once, and only that.
        guard let three = Scan([.paperPages],camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        await three.begin(); try expect(three.keptNow() == nil,"a file without pages")
        await three.take(); three.addPage(); await three.take()
        let locked = three.keptNow(); three.end()
        try expect(locked?.pages == 1 && three.kept.isEmpty,"\(locked?.pages ?? 0) pages at the lock")
        let none = try await three.finishPages()
        try expect(none == nil,"a second file after the lock")
        // Something else was still on its way: the pages stay, and the form says that the other did not arrive.
        guard let four = Scan([.paperPages],camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        await four.begin(); await four.take(); four.addPage()
        let (model,_,_) = await opened(.demo(.full)); await model.takeStep(); model.add(.passport)
        let form = model.form!; form.scan = four
        let late = Task { await model.bring(into:form,[{ try await Task.sleep(for:.seconds(60)); return .picture(Data()) }]) }
        for _ in 0..<400 where !form.hasWork { try await Task.sleep(for:.milliseconds(5)) }
        model.lock(); late.cancel()
        try expect(form.shots.count == 1 && form.scan == nil && form.problem == CardForm.dropped,"\(form.shots.count) files, and it says \(form.problem ?? "nothing")")
    }

    await test("T-307 a card that stands: the frame turns by hand and by itself, and the back keeps the way it lies") {
        let camera = PageCamera(); camera.face = .upright
        guard let scan = Scan(ScanStep.sides("card"),camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        await scan.begin()
        try expect(!scan.shape.upright && scan.mayTurn,"a card starts lying")
        // Looks of a card that stands: the frame turns to it.
        guard let image = camera.scene().image(720) else { throw Failed(message:"no picture") }
        for i in 0..<12 {
            camera.look?(image,Double(i)/12,false)
            for _ in 0..<4 { await Task.yield() }
            if scan.shape.upright { break }
        }
        try expect(scan.shape.upright,"the frame does not follow a card that stands")
        scan.turnFrame(); try expect(!scan.shape.upright,"the button does not turn it"); scan.turnFrame(); try expect(scan.shape.upright,"it does not turn back")
        scan.skip()
        try expect(scan.at == 0,"the front was skipped")
        await scan.take()
        guard scan.use() != nil else { throw Failed(message:"the front was not taken: \(scan.phase)") }
        try expect(scan.at == 1 && scan.shape.upright && scan.step.side == .back,"the back lies again")
        guard let passport = Scan(Kind.passport.scanSteps,camera:camera,allowed:{ true }) else { throw Failed(message:"no scan") }
        passport.turnFrame(); try expect(!passport.mayTurn && !passport.shape.upright,"an open passport turns")
    }
} }

// Draws what lies under the camera, and hands it over the way the camera does.
@MainActor private final class PageCamera: ScanCamera {
    var page = 0, face: DemoScene.Face? = nil, across: CGFloat = 0
    var look: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?
    var hasLight: Bool { false }
    func scene() -> DemoScene { DemoScene(cards:[.init(face:face ?? .paper(page),middle:CGPoint(x:0.5,y:2.0/3),width:face == nil ? 0.7 : 0.5,angle:2)]) }
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) { self.look = look }
    func stop() { look = nil }
    func take() async throws -> Data { guard let image = scene().image(2000) else { throw PictureEdit.Unreadable() }; return try PictureEdit.jpeg(image,quality:0.9) }
    func light(_ on: Bool) {}
    func fit(_ across: CGFloat) { self.across = across }
}
