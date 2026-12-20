import CoreGraphics
import Foundation

// What the camera asks for, one side after the other. A new kind of thing is a new list here and nothing else.

struct ScanShape: Equatable, Sendable {
    let width: CGFloat, height: CGFloat     // millimeters, lying: the long side across
    let stands: Bool                        // may also be upright, as some cards are printed and most pages are
    var inBook = false                      // the lower page of an open book
    var also: [CGSize] = []                 // other sizes it may have: A4 beside US letter
    var upright = false                     // the frame on the screen stands: the long side goes down
    var paper = false                       // without certain edges, the whole frame is taken (cards go to the cutting screen)
    var ratio: CGFloat { width/height }     // lying
    var ratios: [CGFloat] { [ratio]+also.map { $0.width/$0.height } }
    var frameRatio: CGFloat { upright ? 1/ratio : ratio }       // of the frame as it is drawn now
    // How much of it the camera has to see across, in millimeters: a card is aimed at lying, a page across its short side.
    var across: CGFloat { paper ? height : width }
    func turned() -> ScanShape { var other = self; other.upright.toggle(); return other }
    func standing(_ now: Bool) -> ScanShape { var other = self; other.upright = stands && now; return other }
    static let card = ScanShape(width:85.6,height:53.98,stands:true)
    static let passport = ScanShape(width:125,height:88,stands:false,inBook:true)
    static let check = ScanShape(width:152.4,height:69.85,stands:false)        // a personal check, 6 by 2.75 inches
    // US letter, and A4 as well, upright at first as most pages are written.
    static let page = ScanShape(width:279.4,height:215.9,stands:true,also:[CGSize(width:297,height:210)],upright:true,paper:true)
    // Paper cards are not all alike, and a card that leans looks shorter than it is.
    private static let slack: CGFloat = 1.25
    private func fits(_ seen: CGFloat,_ wanted: CGFloat) -> Bool { seen < wanted*Self.slack && seen > wanted/Self.slack }
    // The part of what was found that is wanted, or nil when it has another shape.
    func part(of quad: CardQuad) -> CardQuad? {
        for wanted in ratios {
            if fits(quad.ratio,wanted) { return quad }
            if stands, fits(quad.ratio,1/wanted) { return quad }
        }
        if inBook, fits(quad.ratio,ratio/2) { return quad.lowerHalf }
        return nil
    }
    // The real size nearest to what was seen, lying. A4 is not cut to the shape of letter, nor letter to that of A4.
    func nearest(_ seen: CGFloat) -> CGFloat {
        let lying = seen >= 1 ? seen : 1/max(seen,0.0001)
        return ratios.min { abs($0/lying-1) < abs($1/lying-1) } ?? ratio
    }
}

struct ScanStep: Equatable, Sendable {
    let side: Side, shape: ScanShape
    let title: String           // "Front of the card"
    let aim: String             // what to do first
    let thing: String           // "card", for the hints
    var before: String? = nil   // "Now turn it over", when another side came just before
    var skip: String? = nil     // the words on the button that leaves it out. nil: it is needed
    let scan: String, again: String     // the buttons in the form
    // One page after the other, as many as there are, asked for by number. They become one PDF file, see ScanPages.swift.
    var pages = false

    // Front and back of a card or of a paper document. A new kind of thing is a new list in Kind.scanSteps and nothing else.
    static func sides(_ thing: String,shape: ScanShape = .card) -> [ScanStep] {
        [ScanStep(side:.front,shape:shape,title:"Front of the \(thing)",aim:"Lay the \(thing) on a table and fit it into the frame.",thing:thing,scan:"Scan the Front",again:"Retake Front"),
         ScanStep(side:.back,shape:shape,title:"Back of the \(thing)",aim:"Fit the back into the frame.",thing:thing,before:"Now turn it over",skip:"Skip Back",scan:"Scan the Back",again:"Retake Back")]
    }
    // Pages of paper, for a file. Its title is only a start: the scan screen says "Page 1", "Page 2".
    static let paperPages = ScanStep(side:.other,shape:.page,title:"Page 1",aim:"Lay the page on a table and fit it into the frame.",thing:"page",
                                     before:"Lay down the next page.",scan:"Scan Pages",again:"Scan Pages",pages:true)
}

extension Kind {
    var scanSteps: [ScanStep] {
        switch self {
        case .card: return ScanStep.sides("card")
        case .license: return ScanStep.sides("license")
        case .insurance, .membership: return ScanStep.sides("card")
        case .passport: return [ScanStep(side:.front,shape:.passport,title:"Page with the photo",aim:"Open the passport at the page with the photo.",thing:"page",
                                         scan:"Scan the Photo Page",again:"Retake Page")]
        case .note: return [.paperPages]
        case .otherID: return ScanStep.sides("card")        // and Scan Pages among the choices of Add Picture or File
        case .socialSecurity: return [ScanStep(side:.front,shape:.card,title:"Front of the card",aim:"Lay the card on a table and fit it into the frame.",thing:"card",scan:"Scan the Card",again:"Retake Card")]
        case .bank: return [ScanStep(side:.front,shape:.check,title:"A check",aim:"Lay a check of this account on a table and fit it into the frame.",thing:"check",scan:"Scan a Check",again:"Retake Check")]
        // A registration is paper of many sizes, so its pages become one PDF file. The owner has still to say whether he
        // would rather have front and back as pictures: that is this one line, `ScanStep.sides("registration",shape:.page)`.
        case .vehicle: return [.paperPages]
        }
    }
    // Only what a form does not have yet. Pages can always be added.
    func scanSteps(without taken: [Side]) -> [ScanStep] { scanSteps.filter { $0.pages || !taken.contains($0.side) } }
    var scanAll: String { scanSteps.count == 1 ? scanSteps[0].scan : "Scan Front and Back" }
}

// The part of the camera's picture that is in view, and the frame in it, both in widths of the picture.
// The picture fills the view, so what does not fit is cut off at two sides.
struct ScanWindow: Equatable, Sendable {
    let visible: CGRect, guide: CGRect, scale: CGFloat      // points for one width of the picture
    init(view: CGSize,tall: CGFloat,shape: ScanShape) {
        let w = max(1,view.width), h = max(1,view.height), ratio = shape.frameRatio
        scale = max(w,h/tall)
        visible = CGRect(x:(1-w/scale)/2,y:(tall-h/scale)/2,width:w/scale,height:h/scale)
        let across = min(visible.width*0.88,visible.height*0.86*ratio)
        guide = CGRect(x:0.5-across/2,y:tall/2-across/ratio/2,width:across,height:across/ratio)
    }
    func point(_ p: CGPoint) -> CGPoint { CGPoint(x:(p.x-visible.minX)*scale,y:(p.y-visible.minY)*scale) }
    var frame: CGRect { CGRect(origin:point(guide.origin),size:CGSize(width:guide.width*scale,height:guide.height*scale)) }
}

// The one line of help below the title.
enum ScanHint: Equatable, Sendable {
    case aim, search, whole, closer, farther, flat, one, shape, light, glare, turn, good
    func words(_ step: ScanStep) -> String {
        switch self {
        case .aim: return step.aim
        case .search: return "Not found yet. A darker or lighter table helps, or touch Take Picture."
        case .whole: return "Show the whole \(step.thing)."
        case .closer: return "Move closer."
        case .farther: return "Move farther away."
        case .flat: return "Hold the \(Device.name) flat above the \(step.thing)."
        case .one: return "Only one \(step.thing) at a time."
        case .shape: return step.shape.inBook ? step.aim : "Show only the \(step.thing)."
        case .light: return "It is too dark. Touch Light."
        case .glare: return "Too much glare. Tilt the \(Device.name) a little."
        case .turn: return step.before ?? step.aim
        case .good: return "Good. Stay there."
        }
    }
}

enum CameraTrouble: Equatable, Sendable {
    case refused, missing, inUse, beside, stopped
    var title: String {
        switch self {
        case .refused: return "The camera is off for TouchSafe"
        case .missing: return "There is no camera to use"
        case .inUse: return "Another app uses the camera"
        case .beside: return "The camera needs the whole screen"
        case .stopped: return "The camera stopped"
        }
    }
    var text: String {
        switch self {
        case .refused: return "Turn it on in Settings, or choose a picture instead."
        case .missing: return "Choose a picture from Photos or a file instead."
        case .inUse: return "Close that app and come back, or choose a picture instead."
        case .beside: return "Close the app beside TouchSafe, or choose a picture instead."
        case .stopped: return "Try again, or choose a picture instead."
        }
    }
}
