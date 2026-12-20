#if DEBUG
import CoreGraphics
import Foundation
import Observation

// Stands in for the camera in the simulator: drawn pictures of a made-up card, held by a hand that trembles.
// They go through the same code as real ones. -camera YES turns it on, and -scene says what there is to see.
enum DemoView: String, CaseIterable, Sendable {
    case usual                                  // a table, then the card, and it is turned over when the app asks
    case read                                   // the same with pages whose text can be read. -kind says which
    case upright                                // a card printed standing, front and back. With pages: letter pages
    case wide, pale                             // a page printed lying; pages on a light table
    case empty, far, close, partly, leaning, two, glare, dark, page, same, unclear, shaky, plain
    case refused, missing, inUse, beside, stopped
}

@MainActor @Observable final class DemoCamera: ScanCamera {
    private(set) var frame: CGImage?            // what the screen shows
    @ObservationIgnored var wide = false        // an iPad on its side
    @ObservationIgnored weak var scan: Scan?    // somebody who holds a card hears what the app asks for
    @ObservationIgnored private let view: DemoView
    @ObservationIgnored private var loop: Task<Void,Never>?
    @ObservationIgnored private var started = Date()
    @ObservationIgnored private var bright = false
    // Looks at the bare table while a side or page is changed. A slow Mac draws few of them in the moment it lasts,
    // and the app only believes the page was taken away after two looks at the bare table some time apart.
    @ObservationIgnored private var bare = 0
    @ObservationIgnored private(set) var runs = false
    init(_ view: DemoView) { self.view = view }
    var hasLight: Bool { true }
    func light(_ on: Bool) { bright = on }
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) {
        loop?.cancel(); started = Date(); runs = true; bare = 0
        let reason: CameraTrouble? = switch view { case .inUse: .inUse; case .beside: .beside; case .stopped: .stopped; default: nil }
        if let reason = reason { loop = Task { trouble(reason) }; return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                let scene = self.scene(), now = Date()
                let image = await Task.detached(priority:.userInitiated) { () -> CGImage? in
                    guard let image = scene.image(scene.tall > 1 ? 720 : 960) else { return nil }
                    look(image,now.timeIntervalSinceReferenceDate,false)
                    return image
                }.value
                guard !Task.isCancelled else { return }
                self.frame = image
                try? await Task.sleep(for:.seconds(max(0.01,0.09-Date().timeIntervalSince(now))))
            }
        }
    }
    func stop() { loop?.cancel(); loop = nil; frame = nil; runs = false }
    func take() async throws -> Data {
        let scene = scene()
        return try await Task.detached(priority:.userInitiated) {
            guard let image = scene.image(scene.tall > 1 ? 2400 : 3200) else { throw PictureEdit.Unreadable() }
            return try PictureEdit.jpeg(image,quality:0.9)
        }.value
    }
    private func scene() -> DemoScene {
        let t = Date().timeIntervalSince(started), tall: CGFloat = wide ? 0.75 : 4.0/3
        let pages = scan?.step.pages ?? false, page = scan?.kept.count ?? 0
        let side = scan?.step.side ?? .front, follows = (scan?.at ?? 0) > 0 || page > 0
        let shake = view == .shaky ? 0.03 : 0.006
        func face(_ side: Side,_ page: Int) -> DemoScene.Face {
            if pages { return view == .wide ? .wide : .paper(page) }
            switch view { case .upright: return side == .back ? .uprightBack : .upright; case .wide: return .wide; default: return side == .back ? .back : .front }
        }
        // As large as the frame on the screen asks for, whichever way it lies, and never quite still.
        let guide = scan.map { $0.guide } ?? CGRect(x:0.09,y:0.4,width:0.82,height:0.5)
        let size = DemoScene.size(face(side,page)), across = min(guide.width,guide.height*size.width/size.height)*0.93
        var card = DemoScene.Card(face:face(side,page),middle:CGPoint(x:0.5+shake*sin(t*31),y:tall/2+shake*cos(t*27)),width:across,angle:2+1.2*sin(t*3))
        var scene = DemoScene(cards:[card],tall:tall)
        switch view {
        case .usual, .glare, .dark, .shaky, .read, .upright, .wide, .pale:
            let sheets = Demo.kind ?? .card, count = (try? DemoPictures.pages(sheets).count) ?? 0
            if view == .read, !pages { card.face = side == .back ? (count > 1 ? .sheet(sheets,1) : .back) : .sheet(sheets,0); card.angle = 1.2*sin(t*3)+1 }
            let before = pages ? face(side,page-1) : view == .read ? .sheet(sheets,0) : face(.front,0)
            if follows { if t < 2.2 { card.face = before } else if t < 3 || bare < 4 { bare += 1; return DemoScene(cards:[],tall:tall) } } else if t < 1 { return DemoScene(cards:[],tall:tall) }
            if view == .pale { scene.table = (0.84,0.83,0.81) }
            scene.cards = [card]
            if view == .glare { scene.glare = CGPoint(x:0.62,y:tall/2+0.05) }
            if view == .dark, !bright { scene.light = 0.2 }
            if view == .shaky { scene.blur = 0.03 }
        case .empty: scene.cards = []
        case .same: card.face = .front; scene.cards = [card]
        case .far: card.width *= 0.45; scene.cards = [card]
        case .close: card.width = 1.02; card.middle.x = 0.5; scene.cards = [card]
        case .partly: card.middle.x += 0.2; scene.cards = [card]
        case .leaning: card.lean = 0.24; scene.cards = [card]
        case .two: card.width *= 0.8; card.middle.y -= 0.28; var second = card; second.face = .red; second.middle.y += 0.56; scene.cards = [card,second]
        case .page: card.face = .upright; card.width *= 0.25; card.middle.y = tall/2; scene.cards = [card]
        case .unclear: card.face = pages ? .paper(0) : .plain; scene.cards = [card]; scene.table = DemoScene.paper; scene.shadow = false
        case .plain: card.face = .white; scene.cards = [card]; scene.table = (0.84,0.83,0.81)
        case .refused, .missing, .inUse, .beside, .stopped: scene.cards = []
        }
        return scene
    }
}

// Finds nothing, for tests about the camera alone. -quiet YES
struct QuietReader: TextReader { func page(_ jpeg: Data,turns: Int) async throws -> TextPage { TextPage(lines:[],ratio:1) } }

extension Demo {
    static var quiet: Bool { UserDefaults.standard.bool(forKey:"quiet") }
    static var byHand: Bool { UserDefaults.standard.bool(forKey:"byHand") }        // -byHand YES: no picture is taken by itself
    static var view: DemoView { UserDefaults.standard.string(forKey:"scene").flatMap(DemoView.init) ?? .usual }
}
#endif
