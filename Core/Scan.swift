import CoreGraphics
import Foundation
import Observation

// A picture from the camera on its way into the form: straight, cut at the edge of the card, and its side is known.
struct Scanned: Equatable, Sendable { let jpeg: Data, side: Side; var ready: ReadyPicture? = nil }
// Drawn again, and once more without the table and the shadow, when that was certain.
struct ReadyPicture: Equatable, Sendable { let plain: CleanPicture, better: CleanPicture?; var best: CleanPicture { better ?? plain } }

// The camera, or what stands in for it in a test. Nothing of it is ever a file.
@MainActor protocol ScanCamera: AnyObject {
    var hasLight: Bool { get }
    // `look` gets every picture in view, on a thread of the camera, which waits for it. `trouble` says why it stopped, and nil that it goes on.
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void)
    func stop()
    func take() async throws -> Data        // one sharp picture, in memory
    func light(_ on: Bool)
    func fit(_ across: CGFloat)             // millimeters that have to be seen across: a card, or a page
}
extension ScanCamera { func fit(_ across: CGFloat) {} }

// The work on one picture, away from the screen.
enum ScanDesk {
    private static let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.scan",qos:.userInitiated)
    struct Finished: Sendable {
        let whole: Data                     // as the camera took it, for cutting by hand
        let card: Scanned?, print: ScanPrint?, sharp: Bool
        let frame: CGRect                   // the frame on the screen, as shares of the picture
        var framed = false                  // no edges were certain, so `card` is what lay in the frame
    }
    static func sight(_ image: CGImage,at: TimeInterval,strained: Bool,view: CGSize,shape: ScanShape) -> ScanSight? {
        autoreleasepool {
            guard let raster = Raster(image,longest:EdgeFinder.small) else { return nil }
            let guide = ScanWindow(view:view,tall:raster.tall,shape:shape).guide
            return ScanSight(at:at,cards:EdgeFinder.cards(in:image,raster,near:guide),brightness:raster.brightness,strained:strained,tall:raster.tall)
        }
    }
    // `shape` is the step's shape the way the frame lies now. `seen` is the card that the looks found, in widths of their
    // picture, and `tall` how tall that picture was: the photo is of the same moment, so its card is that one.
    static func finish(_ data: Data,_ step: ScanStep,shape: ScanShape? = nil,view: CGSize,seen: CardQuad? = nil,tall: CGFloat? = nil) async throws -> Finished {
        let shape = shape ?? step.shape
        return try await withCheckedThrowingContinuation { next in
            queue.async { next.resume(with:Result { try autoreleasepool { try work(data,step,shape,view,seen,tall) } }) }
        }
    }
    static let sharpest: CGFloat = 0.008        // a wider edge than this is blurred
    private static func work(_ data: Data,_ step: ScanStep,_ shape: ScanShape,_ view: CGSize,_ seen: CardQuad?,_ seenTall: CGFloat?) throws -> Finished {
        let image = try PictureEdit.upright(data,longest:6000), tall = CGFloat(image.height)/CGFloat(image.width)
        let window = ScanWindow(view:view,tall:tall,shape:shape), g = window.guide.insetBy(dx:-window.guide.width*0.06,dy:-window.guide.width*0.06)
        let middle = CGPoint(x:window.guide.midX,y:window.guide.midY), all = CGRect(x:0,y:0,width:1,height:tall).insetBy(dx:0.002,dy:0.002)
        // The looks count only for a photo of their own shape, and only with a card of the step's shape.
        let seen = seen.flatMap { quad in seenTall.map { abs($0-tall) < 0.01 } == true && shape.part(of:quad) != nil && quad.inside(all) ? quad : nil }
        // Cut by hand: around the card that the looks found, or else the frame on the screen. As shares of the picture.
        let around = seen.map { q -> CGRect in
            let xs = q.corners.map(\.x), ys = q.corners.map(\.y), pad = q.long*0.02
            return CGRect(x:xs.min()!-pad,y:ys.min()!-pad,width:xs.max()!-xs.min()!+2*pad,height:ys.max()!-ys.min()!+2*pad)
        } ?? g
        let frame = CGRect(x:around.minX,y:around.minY/tall,width:around.width,height:around.height/tall).intersection(PictureEdit.whole)
        func fitting(_ longest: Int) -> [FoundCard] {
            EdgeFinder.cards(in:image,near:window.guide,longest:longest).filter(\.isCertain).compactMap { card -> FoundCard? in
                guard let part = shape.part(of:card.quad), part.inside(all) else { return nil }
                var card = card; card.quad = part; return card
            }
        }
        // The card the looks found, when the photo has it too.
        func same(_ card: FoundCard) -> Bool {
            guard let seen = seen else { return true }
            return CardQuad.far(card.quad.middle,seen.middle) < 0.12*seen.long && abs(card.quad.area/max(seen.area,0.0001)-1) < 0.3
        }
        // Large first, for the sharpest cut. When that finds no card, the size the looks of the camera were judged at: what
        // the screen called good is not thrown away because Vision may answer otherwise for a larger picture of the same card.
        // Then only one as large as a card that is not asked to come closer, so a box printed on a page is not taken for it.
        // When neither has the card of the looks, its own edges are measured again close to where the looks saw them: a photo
        // is processed more than the looks, and may darken the table next to a bright card, which hides it from the search.
        let large = fitting(1600).filter(same), least = max(window.guide.width,window.guide.height)*0.5
        var found = large.isEmpty ? fitting(EdgeFinder.small).filter { $0.quad.long >= least && same($0) } : large
        if found.isEmpty, let seen = seen, let card = EdgeFinder.confirmed(seen,in:image,longest:1600), let part = shape.part(of:card.quad), part.inside(all) {
            var card = card; card.quad = part; found = [card]
        }
        guard let best = found.min(by:{ CardQuad.far($0.quad.middle,middle) < CardQuad.far($1.quad.middle,middle) }) else {
            // Paper on a table of nearly its own color has no edge to find. Then what lay in the frame is the picture, never a dead end.
            guard shape.paper, let inFrame = image.cropping(to:CGRect(x:frame.minX*CGFloat(image.width),y:frame.minY*CGFloat(image.height),
                                                                         width:frame.width*CGFloat(image.width),height:frame.height*CGFloat(image.height)).integral) else {
                return Finished(whole:data,card:nil,print:nil,sharp:false,frame:frame)
            }
            let upright = try Straight.turned(inFrame,Straight.turns(inFrame))
            return Finished(whole:data,card:Scanned(jpeg:try PictureEdit.jpeg(upright,quality:0.95),side:step.side),print:nil,sharp:false,frame:frame,framed:true)
        }
        let flat = try Straight.cut(image,best.quad,ratio:shape.nearest(best.quad.ratio)), upright = try Straight.turned(flat,Straight.turns(flat))
        return Finished(whole:data,card:Scanned(jpeg:try PictureEdit.jpeg(upright,quality:0.95),side:step.side),print:best.print,sharp:best.blur <= sharpest,frame:frame)
    }
}

// One visit to the camera: which side is asked for, what is seen, and the picture that waits for a yes.
// A lock drops all of it, apart from pages that were kept: those go to the form as a file, see AppModel.keepPages.
// What the form already has stays there, as everything else in it does.
@MainActor @Observable final class Scan: Identifiable {
    enum Phase: Equatable { case starting, aiming, taking, shown(Scanned,sharp: Bool), trouble(CameraTrouble) }
    nonisolated let id = UUID()
    let steps: [ScanStep]
    private(set) var at = 0
    private(set) var phase = Phase.starting
    private(set) var hint = ScanHint.aim
    private(set) var turned = true          // false until the last side is out of sight
    private(set) var card: CardQuad?            // the edges that are seen now
    private(set) var tall: CGFloat = 4.0/3
    private(set) var lit = false
    private(set) var taken = 0              // goes up with every picture, for the light touch that marks it
    private(set) var isDone = false
    private(set) var ready: ReadyPicture?   // the one that waits for a yes, cleaned. It comes a moment after it
    private(set) var uncut: ScanDesk.Finished?      // a picture without certain edges, which is cut by hand
    private(set) var shape: ScanShape       // the step's shape, the way the frame lies now
    private(set) var framed = false         // the picture shown is the whole frame: no edges were found
    private(set) var kept: [Scanned] = []   // pages said yes to, in their order
    private(set) var making = false         // the file of the pages is being made
    @ObservationIgnored let camera: (any ScanCamera)?
    @ObservationIgnored private let allowed: @MainActor @Sendable () async -> Bool
    @ObservationIgnored private let clean: @MainActor @Sendable (Data) async -> ReadyPicture?
    @ObservationIgnored private let place = Place()
    @ObservationIgnored private var judge: ScanJudge
    @ObservationIgnored private var follower = FrameFollower()
    @ObservationIgnored private var other: ScanPrint?
    @ObservationIgnored private var lastPrint: ScanPrint?
    @ObservationIgnored private var run = 0                 // goes up whenever the camera stops, so nothing late gets in
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var covered = false
    @ObservationIgnored private var asked = false
    @ObservationIgnored fileprivate var shotsBefore: [CardForm.Shot]?
    static let most = 3                     // pictures by itself before it shows one that is not quite sharp

    init?(_ steps: [ScanStep],camera: (any ScanCamera)?,allowed: @escaping @MainActor @Sendable () async -> Bool,
          clean: @escaping @MainActor @Sendable (Data) async -> ReadyPicture? = { _ in nil }) {
        guard let first = steps.first else { return nil }
        self.steps = steps; self.camera = camera; self.allowed = allowed; self.clean = clean
        shape = first.shape
        judge = ScanJudge(first,window:ScanWindow(view:CGSize(width:3,height:4),tall:4.0/3,shape:first.shape))
        place.set(CGSize(width:3,height:4),first.shape)
    }
    var step: ScanStep { steps[at] }
    var page: Int { kept.count+1 }          // the number of the page that is asked for
    var title: String {
        if step.pages { return "Page \(page)" }
        return turned ? step.title : step.before ?? step.title
    }
    var words: String {
        if !turned { return step.pages ? "Take away page \(page-1) and lay down page \(page)." : "Then lay it down again." }
        return hint == .light && (lit || !hasLight) ? "It is too dark. A lamp or a window helps." : hint.words(step)
    }
    var count: String? { steps.count > 1 ? "Side \(at+1) of \(steps.count)" : nil }
    var pagesTaken: String? { kept.isEmpty ? nil : kept.count == 1 ? "1 page taken" : "\(kept.count) pages taken" }
    var hasLight: Bool { camera?.hasLight ?? false }
    var mayTake: Bool { phase == .aiming }
    var mayTurn: Bool { step.shape.stands }
    // For the one view that shows the camera's picture.
    func placed(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        place.set(size,shape)
        judge.window = window(size)
    }
    var guide: CGRect { window(place.now.0).guide }
    func window(_ size: CGSize) -> ScanWindow { ScanWindow(view:size,tall:tall,shape:shape) }

    // The rotate button. The frame then keeps the person's way for a moment, even when it sees otherwise.
    func turnFrame() {
        guard mayTurn, !isDone else { return }
        follower.turnedByHand()
        set(shape.turned())
    }
    private func set(_ new: ScanShape) {
        shape = new
        let size = place.now.0
        place.set(size,new)
        judge.window = window(size)
    }

    func begin() async {
        guard !asked else { return }
        asked = true
        guard camera != nil else { phase = .trouble(.missing); return }
        // The system's question waits for the person, so without a limit.
        guard await allowed() else { if !isDone { phase = .trouble(.refused) }; return }
        if phase == .starting { start() }
    }
    private func start() {
        guard !isDone, !covered, let camera = camera else { return }
        run += 1
        let mine = run, place = place
        phase = .aiming; card = nil; framed = false
        judge = ScanJudge(step,window:window(place.now.0),after:other,mustTurn:at > 0 || other != nil)
        hint = .aim; turned = judge.turned
        #if DEBUG
        (camera as? DemoCamera)?.scan = self
        #endif
        camera.fit(step.shape.across)
        camera.start({ [weak self] image,at,strained in
            let (view,shape) = place.now
            guard let sight = ScanDesk.sight(image,at:at,strained:strained,view:view,shape:shape) else { return }
            Task { @MainActor in self?.seen(sight,mine) }
        },trouble:{ [weak self] in self?.heard($0,mine) })
        if lit { camera.light(true) }
    }
    private func halt() {
        run += 1
        card = nil; ready = nil
        camera?.stop()
    }
    private func heard(_ trouble: CameraTrouble?,_ mine: Int) {
        guard mine == run, !isDone else { return }
        if let trouble = trouble { phase = .trouble(trouble); card = nil } else if case .trouble = phase { halt(); start() }
    }
    private func seen(_ sight: ScanSight,_ mine: Int) {
        guard mine == run, phase == .aiming else { return }
        if abs(tall-sight.tall) > 0.01 { tall = sight.tall }        // the iPad was turned
        judge.window = window(place.now.0)
        let verdict = judge.look(sight)
        if hint != verdict.hint { hint = verdict.hint }
        if turned != verdict.turned { turned = verdict.turned }
        card = verdict.card
        // The frame follows the document: only one of the right shape counts.
        if mayTurn, follower.look(verdict.card.flatMap { shape.part(of:$0) != nil ? $0 : nil },frameStands:shape.upright,at:sight.at) {
            follower.turnedItself()
            set(shape.turned())
            return
        }
        #if DEBUG
        if Demo.byHand { return }           // for pictures of the camera at work: only Take Picture takes one
        #endif
        if verdict.take { Task { await take(byHand:false) } }
    }

    // By itself or with the button. A picture that is not sharp is thrown away twice, unless somebody asked for it.
    func take(byHand: Bool = true) async {
        guard phase == .aiming, let camera = camera else { return }
        phase = .taking
        let mine = run, step = step, shape = shape, seen = card, seenTall = tall
        do {
            let data = try await camera.take()
            guard mine == run else { return }
            let done = try await ScanDesk.finish(data,step,shape:shape,view:place.now.0,seen:seen,tall:seenTall)
            guard mine == run else { return }
            tries += 1
            // Only a picture that is not sharp is taken again by itself. Without a card there is nothing a second photo of the same
            // moment would do better: the cutting screen comes at once, around the card the looks found, and never a row of snaps.
            if !byHand, tries < Self.most, done.card != nil, !done.sharp || done.framed { phase = .aiming; return }
            tries = 0; taken += 1
            lastPrint = done.print
            halt()
            guard let picture = done.card else { phase = .starting; uncut = done; return }
            framed = done.framed
            phase = .shown(picture,sharp:done.sharp || done.framed)
            // Nobody waits for this: it is shown as it is, and without table and shadow as soon as that is done.
            let shown = run, cleaned = await clean(picture.jpeg)
            if shown == run { ready = cleaned }
        } catch {
            guard mine == run else { return }
            halt(); phase = .trouble(.stopped)
        }
    }
    func again() { tries = 0; uncut = nil; framed = false; halt(); start() }
    // The picture that was said yes to. What comes next is already asked for.
    func use() -> Scanned? {
        guard !step.pages, case .shown(var picture,_) = phase else { return nil }
        picture.ready = ready
        next()
        return picture
    }
    func skip() { if step.skip != nil { next() } }
    fileprivate func next() {
        halt()
        other = lastPrint; lastPrint = nil; uncut = nil; tries = 0; framed = false
        guard at+1 < steps.count else { end(); return }
        at += 1
        // The back of a card that stands stands as well.
        set(step.shape.width == shape.width ? step.shape.standing(shape.upright) : step.shape)
        if case .trouble = phase { return }         // also for the next side
        start()
    }
    func light() { lit.toggle(); camera?.light(lit) }

    // Pages. Each one is said yes to with Add Page or Done, and the file is made from all of them at Done.
    var isFull: Bool {
        let bytes = kept.reduce(0) { $0+$1.jpeg.count }, shown = { if case .shown(let p,_) = phase { return p.jpeg.count } else { return 0 } }()
        return bytes+shown+max(shown,bytes/max(1,kept.count)) > ScanPages.most
    }
    func addPage() {
        guard step.pages, !isFull, case .shown(var picture,_) = phase else { return }
        picture.ready = ready
        kept.append(picture)
        other = lastPrint; lastPrint = nil; uncut = nil; tries = 0; framed = false
        halt(); start()
    }
    // The page in view, if there is one, and all that were kept become one PDF file. nil: no page at all, or it ended meanwhile.
    func finishPages(on date: Date = Date()) async throws -> ScannedFile? {
        guard step.pages, !making, !isDone else { return nil }
        if case .shown(var picture,_) = phase { picture.ready = ready; kept.append(picture) }
        guard !kept.isEmpty else { return nil }
        making = true
        halt(); phase = .taking
        defer { making = false }
        let mine = run
        // Most were cleaned while somebody looked at them.
        for i in kept.indices where kept[i].ready == nil {
            let cleaned = await clean(kept[i].jpeg)
            guard mine == run, !isDone, i < kept.count else { return nil }
            kept[i].ready = cleaned
        }
        let pictures = kept.map { $0.ready?.best.jpeg ?? $0.jpeg }
        do {
            let file = try await Task.detached(priority:.userInitiated) { try ScanPages.file(pictures,on:date) }.value
            guard mine == run, !isDone else { return nil }
            end()
            return file
        } catch {
            // Nothing is lost: the pages stay, and Done can be touched again.
            if mine == run, !isDone { phase = .starting; start() }
            throw error
        }
    }
    // At a lock, at once and without waiting for cleaning: what was kept goes to the form, never only away.
    func keptNow(on date: Date = Date()) -> ScannedFile? {
        guard step.pages, !kept.isEmpty else { return nil }
        let file = try? ScanPages.file(kept.map { $0.ready?.best.jpeg ?? $0.jpeg },on:date)
        kept = []
        return file
    }

    // In front or not. The camera never runs behind the cover.
    func cover(_ now: Bool) {
        guard covered != now else { return }
        covered = now
        if now {
            let was = phase
            if !making { halt() }       // the file being made goes on: its camera is off already
            lit = false
            if (was == .taking && !making) || was == .aiming { phase = .starting }
        } else if asked, uncut == nil, !making {
            switch phase {
            case .starting, .trouble(.inUse), .trouble(.beside), .trouble(.stopped): start()
            case .trouble(.refused): asked = false; phase = .starting; Task { await begin() }     // perhaps just allowed in Settings
            default: break
            }
        }
    }
    // Also drops the picture that nobody has said yes to.
    func end() { isDone = true; halt(); phase = .starting; uncut = nil; other = nil; lastPrint = nil; kept = []; framed = false }

    // Where the picture is on the screen, also for the camera's thread.
    private final class Place: @unchecked Sendable {
        private let lock = NSLock()
        private var value = (CGSize(width:3,height:4),ScanShape.card)
        var now: (CGSize,ScanShape) { lock.withLock { value } }
        func set(_ size: CGSize,_ shape: ScanShape) { lock.withLock { value = (size,shape) } }
    }
}
extension CardForm {
    private var sides: [Side] { shots.filter { !$0.removed && $0.isPicture }.map(\.side) }        // a file has no side
    // What the camera has not been asked for yet, and what could be taken again.
    var missingSteps: [ScanStep] { item.kind.scanSteps(without:sides) }
    var doneSteps: [ScanStep] { item.kind.scanSteps.filter { !$0.pages && sides.contains($0.side) } }
    func unsaved(_ side: Side) -> UUID? { shots.first { $0.side == side && !$0.isSaved && $0.isPicture }?.id }
    // A saved one gives way to a new one of its side, but only goes with Save.
    func retire(_ side: Side) { for i in shots.indices where shots[i].side == side && shots[i].isSaved && shots[i].isPicture { shots[i].removed = true } }
}

extension AppModel {
    // Asks for what is missing, or for the one side that somebody wants to take again.
    func scan(_ form: CardForm,again side: Side? = nil) {
        guard isOpen, form.scan == nil, form.cutting == nil, !form.saving else { return }
        let steps = side.map { side in form.item.kind.scanSteps.filter { $0.side == side } } ?? form.missingSteps
        form.problem = nil
        form.scan = scanner(steps)
        if let scan = form.scan { Task { await scan.begin() } }
    }
    func useScan(_ form: CardForm) {
        guard let scan = form.scan, let picture = scan.use() else { return }
        touched()
        form.asksNext = true
        hand(picture,to:form)
        close(scan,form)
    }
    func skipScan(_ form: CardForm) { if let scan = form.scan { scan.skip(); close(scan,form) } }

    // Pages of paper for any kind of item: "Scan pages" under "Add picture or file".
    func scanPages(_ form: CardForm) {
        guard isOpen, form.scan == nil, form.cutting == nil, !form.saving else { return }
        form.problem = nil
        form.scan = scanner([.paperPages])
        if let scan = form.scan { Task { await scan.begin() } }
    }
    // Done on the scan screen: the pages become one PDF file of the item.
    func donePages(_ form: CardForm) async {
        guard let scan = form.scan else { return }
        touched()
        form.problem = nil
        let file: ScannedFile?
        do { file = try await scan.finishPages() } catch { if form.scan === scan { form.problem = error.localizedDescription }; return }
        guard form.scan === scan else { return }            // locked meanwhile, and the lock has put the pages into the form
        if let file { attach(file,to:form) }
        close(scan,form)
    }
    // At a lock the pages that were said yes to go to the form, at once and as they are. Called by lock().
    func keepPages(_ form: CardForm) { if let file = form.scan?.keptNow() { attach(file,to:form) } }
    // The hand-over to the files of an item, the one place where a scan becomes a file: it joins the form's new files
    // as one that was chosen from Files, and is sealed with Save.
    func attach(_ file: ScannedFile,to form: CardForm) { add(.file(file.pdf,name:file.name,type:Files.type(of:file.name)),to:form) }
    func endScan(_ form: CardForm) { form.scan?.end(); form.scan = nil; askNext(form) }
    private func close(_ scan: Scan,_ form: CardForm) { if scan.isDone { form.scan = nil; askNext(form) } }

    // Without certain edges nothing is lost: the whole picture goes to the cutting screen, with the frame where the card was aimed at.
    func cutScan(_ form: CardForm) {
        guard let scan = form.scan, let uncut = scan.uncut else { return }
        var edit = PictureEdit()
        edit.move(.topLeft,to:uncut.frame.origin)
        edit.move(.bottomRight,to:CGPoint(x:uncut.frame.maxX,y:uncut.frame.maxY))
        cutInstead(uncut.whole,edit,form,scan)
    }
    private func cutInstead(_ data: Data,_ edit: PictureEdit = PictureEdit(),_ form: CardForm,_ scan: Scan) {
        scan.shotsBefore = form.shots
        let side = scan.step.side
        form.cutting = .init(data:data,edit:edit,side:side,replaces:form.unsaved(side),isNew:true)
    }
    // A picture from Photos or a file, when the camera cannot be used.
    func chosen(_ data: Data,_ form: CardForm,_ scan: Scan) async {
        guard let here else { return }
        form.problem = nil
        do {
            _ = try await Task.detached(priority:.userInitiated) { try PictureEdit.upright(data,longest:64) }.value
            if holds(here), form.scan === scan { cutInstead(data,PictureEdit(),form,scan) }
        } catch { if holds(here) { form.problem = error.localizedDescription } }
    }
    // The cutting screen has closed: with a picture in the form, or with Cancel.
    func cutEnded(_ form: CardForm) {
        guard let scan = form.scan, let before = scan.shotsBefore else { return }
        scan.shotsBefore = nil
        if form.shots == before { if case .trouble = scan.phase { return }; scan.again(); return }
        form.retire(scan.step.side)
        form.asksNext = true
        scan.next()
        close(scan,form)
    }
}
