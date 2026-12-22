import CoreGraphics
import CoreImage
import Foundation
import Vision

// Finding a card in a picture and cutting it out straight. Nothing here knows the camera.
// Lengths are measured in widths of the picture, also downward, so a circle stays a circle. The origin is at the top left.

struct CardQuad: Equatable, Sendable {
    var topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint
    init(_ a: CGPoint,_ b: CGPoint,_ c: CGPoint,_ d: CGPoint) { topLeft = a; topRight = b; bottomRight = c; bottomLeft = d }
    init(_ r: CGRect) { self.init(CGPoint(x:r.minX,y:r.minY),CGPoint(x:r.maxX,y:r.minY),CGPoint(x:r.maxX,y:r.maxY),CGPoint(x:r.minX,y:r.maxY)) }
    // Four corners in any order. They go clockwise, and the first side is the one that looks up most.
    init?(corners: [CGPoint]) {
        guard corners.count == 4 else { return nil }
        let middle = CGPoint(x:corners.reduce(0) { $0+$1.x }/4,y:corners.reduce(0) { $0+$1.y }/4)
        let round = corners.sorted { atan2($0.y-middle.y,$0.x-middle.x) < atan2($1.y-middle.y,$1.x-middle.x) }
        let top = (0..<4).min { (round[$0].y+round[($0+1)%4].y) < (round[$1].y+round[($1+1)%4].y) } ?? 0
        self.init(round[top],round[(top+1)%4],round[(top+2)%4],round[(top+3)%4])
        guard isSound else { return nil }
    }
    var corners: [CGPoint] { [topLeft,topRight,bottomRight,bottomLeft] }
    var middle: CGPoint { CGPoint(x:corners.reduce(0) { $0+$1.x }/4,y:corners.reduce(0) { $0+$1.y }/4) }
    var width: CGFloat { (Self.far(topLeft,topRight)+Self.far(bottomLeft,bottomRight))/2 }
    var height: CGFloat { (Self.far(topLeft,bottomLeft)+Self.far(topRight,bottomRight))/2 }
    var long: CGFloat { max(width,height) }
    var ratio: CGFloat { width/max(height,0.0001) }
    var area: CGFloat {
        let c = corners
        return abs((0..<4).reduce(0) { $0+c[$1].x*c[($1+1)%4].y-c[($1+1)%4].x*c[$1].y })/2
    }
    // How unequal opposite sides are: 0 seen from straight above.
    var lean: CGFloat {
        func off(_ a: CGFloat,_ b: CGFloat) -> CGFloat { 1-min(a,b)/max(a,b,0.0001) }
        return max(off(Self.far(topLeft,topRight),Self.far(bottomLeft,bottomRight)),off(Self.far(topLeft,bottomLeft),Self.far(topRight,bottomRight)))
    }
    // Every corner bends the same way, and none is nearly flat.
    var isSound: Bool {
        let c = corners
        return (0..<4).allSatisfy { i in
            let a = c[i], b = c[(i+1)%4], d = c[(i+3)%4]
            let cross = (b.x-a.x)*(d.y-a.y)-(b.y-a.y)*(d.x-a.x), size = Self.far(a,b)*Self.far(a,d)
            return size > 0.0001 && cross/size > 0.5
        }
    }
    func inside(_ r: CGRect) -> Bool { corners.allSatisfy { r.contains($0) } }
    // So many quarter turns to the right: what was at the left comes to the top.
    func turned(_ quarters: Int) -> CardQuad {
        let c = corners, n = ((quarters % 4)+4) % 4
        return CardQuad(c[(4-n)%4],c[(5-n)%4],c[(6-n)%4],c[(7-n)%4])
    }
    func scaled(_ by: CGFloat) -> CardQuad { CardQuad(topLeft*by,topRight*by,bottomRight*by,bottomLeft*by) }
    static func far(_ a: CGPoint,_ b: CGPoint) -> CGFloat { hypot(a.x-b.x,a.y-b.y) }

    // Where a point of the straight card lies in the picture. Both go from 0 to 1, from the top left.
    // This is the usual mapping of a square onto four points, with the far side of the card smaller.
    func place(_ u: CGFloat,_ v: CGFloat) -> CGPoint { mapping.at(u,v) }
    var mapping: Mapping { Mapping(self) }
    struct Mapping: Sendable {
        let a, b, c, d, e, f, g, h: CGFloat
        init(_ q: CardQuad) {
            let (p0,p1,p2,p3) = (q.topLeft,q.topRight,q.bottomRight,q.bottomLeft)
            let sx = p0.x-p1.x+p2.x-p3.x, sy = p0.y-p1.y+p2.y-p3.y
            let dx1 = p1.x-p2.x, dx2 = p3.x-p2.x, dy1 = p1.y-p2.y, dy2 = p3.y-p2.y, all = dx1*dy2-dx2*dy1
            let g = abs(all) < 1e-12 ? 0 : (sx*dy2-dx2*sy)/all, h = abs(all) < 1e-12 ? 0 : (dx1*sy-sx*dy1)/all
            a = p1.x-p0.x+g*p1.x; b = p3.x-p0.x+h*p3.x; c = p0.x
            d = p1.y-p0.y+g*p1.y; e = p3.y-p0.y+h*p3.y; f = p0.y
            self.g = g; self.h = h
        }
        @inline(__always) func at(_ u: CGFloat,_ v: CGFloat) -> CGPoint {
            let w = g*u+h*v+1
            return CGPoint(x:(a*u+b*v+c)/w,y:(d*u+e*v+f)/w)
        }
    }
    // The lower half of an open book: the page at the bottom.
    var lowerHalf: CardQuad { let m = mapping; return CardQuad(m.at(0,0.5),m.at(1,0.5),bottomRight,bottomLeft) }
}

private func * (p: CGPoint,by: CGFloat) -> CGPoint { CGPoint(x:p.x*by,y:p.y*by) }

// A small copy of the picture whose colors can be read.
struct Raster: Sendable {
    let width: Int, height: Int
    let grain: Float            // how much neighbors differ where nothing is
    private let bytes: [UInt8]
    init?(_ image: CGImage,longest: Int) {
        let scale = min(1,CGFloat(longest)/CGFloat(max(image.width,image.height)))
        width = max(1,Int((CGFloat(image.width)*scale).rounded())); height = max(1,Int((CGFloat(image.height)*scale).rounded()))
        var all = [UInt8](repeating:0,count:width*height*4)
        let (w,h) = (width,height)
        let drawn = all.withUnsafeMutableBytes { room -> Bool in
            guard let space = CGColorSpace(name:CGColorSpace.sRGB),
                  let ctx = CGContext(data:room.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,
                                      bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            return true
        }
        guard drawn else { return nil }
        bytes = all
        var steps: [Float] = []
        for y in stride(from:3,to:h-3,by:17) {
            for x in stride(from:3,to:w-3,by:17) { let i = (y*w+x)*4; steps.append(Float(abs(Int(all[i+1])-Int(all[i+5]))+abs(Int(all[i+1])-Int(all[i+w*4+1])))/2) }
        }
        steps.sort()
        grain = steps.isEmpty ? 0 : steps[steps.count/2]*1.05      // the usual spread that belongs to this middle value
    }
    var tall: CGFloat { CGFloat(height)/CGFloat(width) }
    // The color at a place in pixels, mixed from the four around it.
    @inline(__always) func color(_ x: CGFloat,_ y: CGFloat) -> SIMD3<Float> {
        let fx = min(max(Float(x)-0.5,0),Float(width-1)), fy = min(max(Float(y)-0.5,0),Float(height-1))
        let x0 = Int(fx), y0 = Int(fy), x1 = min(x0+1,width-1), y1 = min(y0+1,height-1), ax = fx-Float(x0), ay = fy-Float(y0)
        return (pixel(x0,y0)*(1-ax)+pixel(x1,y0)*ax)*(1-ay)+(pixel(x0,y1)*(1-ax)+pixel(x1,y1)*ax)*ay
    }
    @inline(__always) func pixel(_ x: Int,_ y: Int) -> SIMD3<Float> {
        bytes.withUnsafeBufferPointer { b in let i = (y*width+x)*4; return SIMD3(Float(b[i]),Float(b[i+1]),Float(b[i+2])) }
    }
    static func light(_ c: SIMD3<Float>) -> Float { 0.299*c.x+0.587*c.y+0.114*c.z }
    // The brighter parts of the picture, from 0 to 1. A dark table alone does not make a dark room.
    var brightness: Float {
        var all: [Float] = []
        for y in stride(from:0,to:height,by:12) { for x in stride(from:0,to:width,by:12) { all.append(Self.light(pixel(x,y))) } }
        all.sort()
        return all.isEmpty ? 0 : all[min(all.count-1,all.count*9/10)]/255
    }
}

// What one side of a card looks like, small enough to compare. It tells whether a card was turned over.
struct ScanPrint: Equatable, Sendable {
    static let across = 24, down = 15
    let spots: [Float]
    // How much there is to compare at all. A blank card has nearly nothing.
    var contrast: Float {
        let middle = spots.reduce(0,+)/Float(max(1,spots.count))
        return (spots.reduce(0) { $0+($1-middle)*($1-middle) }/Float(max(1,spots.count))).squareRoot()
    }
    // 1 for the same side, also in other light and lying the other way round. Near 0 for another one.
    func likeness(_ other: ScanPrint) -> Float { max(Self.match(spots,other.spots),Self.match(spots,other.spots.reversed())) }
    private static func match(_ a: [Float],_ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        let n = Float(a.count), ma = a.reduce(0,+)/n, mb = b.reduce(0,+)/n
        var up: Float = 0, sa: Float = 0, sb: Float = 0
        for i in a.indices { let x = a[i]-ma, y = b[i]-mb; up += x*y; sa += x*x; sb += y*y }
        return sa < 1 || sb < 1 ? 0 : up/(sa*sb).squareRoot()
    }
}

// A card in a picture.
struct FoundCard: Equatable, Sendable {
    var quad: CardQuad
    var sure: CGFloat           // the share of its weakest side where an edge is really seen, beyond what chance would give, 0 to 1
    var blur: CGFloat           // how wide its edge is drawn, as a share of the card's width
    var glare: CGFloat = 0      // the share of it that a light burns out
    var print: ScanPrint? = nil
    static let certain: CGFloat = 0.45      // an empty table gives 0, a card in a moving hand 0.6 and more
    var seen = 4                // how many of its sides are clear
    var cut = false             // it goes over the edge of the picture
    var fills = false           // and over the opposite one as well: it is too close
    var apart: CGFloat = 0      // how far its upper and lower side are from each other, when only these two are clear
    var isCertain: Bool { sure >= Self.certain }
}

enum EdgeFinder {
    static let small = 720              // pixels are enough to find a card, and quick enough ten times a second
    // The cards in a picture, the best one first. Cut out by Vision's search and then measured again
    // here, side by side, because Vision does not say how sure it is of each side.
    static func cards(in image: CGImage,near guide: CGRect? = nil,longest: Int = small) -> [FoundCard] {
        guard let raster = Raster(image,longest:longest) else { return [] }
        return cards(in:image,raster,near:guide)
    }
    static func cards(in image: CGImage,_ raster: Raster,near guide: CGRect? = nil) -> [FoundCard] {
        var found: [FoundCard] = []
        func add(_ quads: [CardQuad]) { for quad in quads where quad.long > 0.2 { if let card = measured(quad,raster) { keep(card,quad) } } }
        func keep(_ card: FoundCard,_ quad: CardQuad) {
            var card = card
            let xs = quad.corners.map(\.x), ys = quad.corners.map(\.y), edge: CGFloat = 0.022      // Vision stops a little before the border
            let left = xs.min()! < edge, right = xs.max()! > 1-edge, top = ys.min()! < edge, bottom = ys.max()! > raster.tall-edge
            card.cut = left || right || top || bottom; card.fills = left && right || top && bottom
            // The same card found twice counts once, and what is printed on a card is not a card: a certain edge around it wins.
            if let i = found.firstIndex(where:{ same($0.quad,card.quad) }) {
                card.cut = card.cut || found[i].cut; card.fills = card.fills || found[i].fills
                let around = found[i].isCertain && found[i].quad.area > card.quad.area*1.02 && holds(found[i].quad,card.quad)
                if card.sure > found[i].sure && !around { found[i] = card } else { found[i].cut = card.cut; found[i].fills = card.fills }
            } else { found.append(card) }
        }
        // First the edge that is met coming from outside the frame, so that it wins over what lies within it.
        if let guide = guide, let outer = fromOutside(guide,raster) { keep(outer,outer.quad) }
        add(seen(image,tall:raster.tall))
        // A white card on a light table has edges that only show to somebody who knows where to look.
        if !found.contains(where:\.isCertain), let guide = guide { add(traced(near:guide,raster)) }
        found = found.filter { one in !found.contains { $0 != one && $0.isCertain && $0.quad.area > one.quad.area*1.1 && holds($0.quad,one.quad) } }
        found.sort { ($0.isCertain ? 1 : 0,$0.quad.area) > ($1.isCertain ? 1 : 0,$1.quad.area) }
        return found.prefix(3).map { with($0,raster) }
    }
    private static func same(_ a: CardQuad,_ b: CardQuad) -> Bool { CardQuad.far(a.middle,b.middle) < 0.12*a.long && abs(a.area/max(b.area,0.0001)-1) < 0.3 }
    private static func holds(_ outer: CardQuad,_ inner: CardQuad) -> Bool {
        let box = CGRect(x:outer.corners.map(\.x).min()!,y:outer.corners.map(\.y).min()!,width:0,height:0)
            .union(CGRect(x:outer.corners.map(\.x).max()!,y:outer.corners.map(\.y).max()!,width:0,height:0))
        return box.insetBy(dx:-0.02,dy:-0.02).contains(inner.middle) && inner.inside(box.insetBy(dx:-0.03,dy:-0.03))
    }
    private static func seen(_ image: CGImage,tall: CGFloat) -> [CardQuad] {
        let boxes = VNDetectRectanglesRequest()
        boxes.minimumAspectRatio = 0.4
        boxes.maximumAspectRatio = 1
        boxes.minimumSize = 0.15
        boxes.quadratureTolerance = 25
        boxes.minimumConfidence = 0
        boxes.maximumObservations = 8
        let pages = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(cgImage:image)
        // One may be missing on a device, and the other still helps.
        try? handler.perform([boxes])
        try? handler.perform([pages])
        let all: [VNRectangleObservation] = (boxes.results ?? [])+(pages.results ?? [])
        return all.compactMap { one in
            CardQuad(corners:[one.topLeft,one.topRight,one.bottomRight,one.bottomLeft].map { CGPoint(x:$0.x,y:(1-$0.y)*tall) })
        }
    }
    private static func traced(near guide: CGRect,_ raster: Raster) -> [CardQuad] {
        // Wide first, then again close to what that found.
        guard let rough = refined(CardQuad(guide),raster,reach:0.14), let fine = refined(rough.quad,raster,reach:0.04) else { return [] }
        return [fine.quad]
    }
    // The card found coming from a little outside the frame inward, as far in as a card that is just large enough not to be
    // asked to come closer. The back of a card shows its stripe and its panel much more clearly than its own edge, above all
    // on a dark table, and both the search of Vision and the strongest step find those. The card is what lies around them.
    // It is not measured again with the strongest step, which would go back in to the panel.
    private static func fromOutside(_ guide: CGRect,_ raster: Raster) -> FoundCard? {
        let w = CGFloat(raster.width), c = CardQuad(guide).scaled(w).corners, long = max(guide.width,guide.height)*w
        let inward = long*0.25, outward = long*0.08
        var sides: [Side] = []
        for i in 0..<4 {
            let a = c[i], b = c[(i+1)%4], far = CardQuad.far(a,b), shift = (outward-inward)/2
            let out = CGPoint(x:(b.y-a.y)/far*shift,y:-(b.x-a.x)/far*shift)
            guard let side = side(CGPoint(x:a.x+out.x,y:a.y+out.y),CGPoint(x:b.x+out.x,y:b.y+out.y),raster,reach:(inward+outward)/2,long:long,outermost:true),
                  side.sure >= FoundCard.certain else { return nil }
            sides.append(side)
        }
        guard let card = card(sides,raster) else { return nil }
        // Only of the shape of the frame, either way round: a line on the table beside a card does not make it longer.
        let ratio = guide.width/guide.height
        guard abs(card.quad.ratio/ratio-1) < 0.1 || abs(card.quad.ratio*ratio-1) < 0.1 else { return nil }
        // Beyond the edge of a card lies the table, the same close by as a little farther out. Beyond a stripe or a panel lies
        // more of the card first, however faintly its own edge shows: then this is not the card. The middle color of each
        // strip counts, so that grain does not.
        let q = card.quad.scaled(w).corners
        func middle(_ all: [SIMD3<Float>]) -> SIMD3<Float> { SIMD3(all.map(\.x).sorted()[all.count/2],all.map(\.y).sorted()[all.count/2],all.map(\.z).sorted()[all.count/2]) }
        for i in 0..<4 {
            let a = q[i], b = q[(i+1)%4], far = CardQuad.far(a,b), out = CGPoint(x:(b.y-a.y)/far,y:-(b.x-a.x)/far)
            var close: [SIMD3<Float>] = [], farther: [SIMD3<Float>] = []
            for s in 0..<20 {
                let t = 0.15+0.7*CGFloat(s)/19, x = a.x+(b.x-a.x)*t, y = a.y+(b.y-a.y)*t, last = long*0.1
                guard x+out.x*last >= 0, y+out.y*last >= 0, x+out.x*last <= w, y+out.y*last <= CGFloat(raster.height) else { continue }
                for d in stride(from:long*0.015,to:long*0.035,by:1) { close.append(raster.color(x+out.x*d,y+out.y*d)) }
                for d in stride(from:long*0.08,to:long*0.1,by:1) { farther.append(raster.color(x+out.x*d,y+out.y*d)) }
            }
            guard close.count >= 100, farther.count >= 100 else { continue }
            let apart = middle(close)-middle(farther)
            if (apart*apart).sum() > 64 { return nil }
        }
        return card
    }

    // The card that the looks of the camera found, measured again in another picture of the same moment, such as the photo:
    // each side only close to where it was, so that it does not go in to the panel of a back. nil when it is not certain there.
    static func confirmed(_ quad: CardQuad,in image: CGImage,longest: Int) -> FoundCard? {
        guard let raster = Raster(image,longest:longest), let card = refined(quad,raster,reach:0.012,broad:false), card.isCertain else { return nil }
        return with(card,raster)
    }
    // Measures the four sides again. nil when it is no card after all.
    static func measured(_ quad: CardQuad,_ raster: Raster) -> FoundCard? {
        guard let first = refined(quad,raster,reach:0.045) else { return nil }
        return refined(first.quad,raster,reach:0.02) ?? first
    }
    private struct Side { var point: CGPoint, way: CGPoint, sure: CGFloat, blur: CGFloat }
    // broad: also for an edge that a moving hand made broad, which is looked for farther out and in.
    private static func refined(_ quad: CardQuad,_ raster: Raster,reach: CGFloat,broad: Bool = true) -> FoundCard? {
        let w = CGFloat(raster.width), q = quad.scaled(w), c = q.corners, long = q.long
        guard long > 40 else { return nil }
        var sides: [Side] = []
        for i in 0..<4 {
            guard let side = side(c[i],c[(i+1)%4],raster,reach:max(5,long*reach),long:long,broad:broad) else { return nil }
            sides.append(side)
        }
        guard let card = card(sides,raster), zip(card.quad.scaled(w).corners,c).allSatisfy({ CardQuad.far($0,$1) < long*reach*2.5+6 }) else { return nil }
        return card
    }
    // The card whose sides these are, from the top one round to the left one.
    private static func card(_ sides: [Side],_ raster: Raster) -> FoundCard? {
        let w = CGFloat(raster.width)
        var corners: [CGPoint] = []
        for i in 0..<4 { guard let p = crossing(sides[(i+3)%4],sides[i]) else { return nil }; corners.append(p) }
        let better = CardQuad(corners[0],corners[1],corners[2],corners[3])
        guard better.isSound else { return nil }
        // Shaking sideways blurs only the upright sides, so the worse pair counts. Of a pair it is the sharper
        // one: a hand blurs both alike, and only a soft shadow makes one of them broader.
        let clear = sides.map { $0.sure >= FoundCard.certain }
        let blur = max(min(sides[0].blur,sides[2].blur),min(sides[1].blur,sides[3].blur))/better.long
        return FoundCard(quad:better.scaled(1/w),sure:sides.map(\.sure).min() ?? 0,blur:blur,seen:clear.filter { $0 }.count,apart:clear[0] && clear[2] && !clear[1] && !clear[3] ? better.height/w : 0)
    }
    private static let samples = 36
    // Looks across the side at many places, takes the strongest step of color at each, and lays a line through most of them.
    // First for a sharp edge. A hand that moved leaves a broad one, so that is tried as well when the first is not clear.
    private static func side(_ a: CGPoint,_ b: CGPoint,_ raster: Raster,reach: CGFloat,long: CGFloat,outermost: Bool = false,broad: Bool = true) -> Side? {
        guard let fine = side(a,b,raster,reach:reach,step:max(3,Int((long*0.005).rounded())),long:long,outermost:outermost) else { return nil }
        if fine.sure >= 0.8 || !broad { return fine }
        guard let broad = side(a,b,raster,reach:reach,step:max(6,Int((long*0.016).rounded())),long:long,outermost:outermost) else { return fine }
        return broad.sure > fine.sure+0.05 ? broad : fine
    }
    // outermost: the line farthest out that most places agree with counts, not the strongest one, and grain is kept down.
    private static func side(_ a: CGPoint,_ b: CGPoint,_ raster: Raster,reach: CGFloat,step: Int,long: CGFloat,outermost: Bool) -> Side? {
        let far = CardQuad.far(a,b)
        guard far > 12 else { return nil }
        let way = CGPoint(x:(b.x-a.x)/far,y:(b.y-a.y)/far), out = CGPoint(x:way.y,y:-way.x)
        let k = Int(max(reach,CGFloat(step)*2.5).rounded(.up)), n = 2*k+1
        var steps = [(at: CGFloat,off: CGFloat)](), strength: [Float] = []      // strength: how large each step is, coming from outside
        var sums = [SIMD3<Float>](repeating:.zero,count:n+2*step+1)
        for s in 0..<samples {
            // Not near the corners, which are round.
            let t = 0.1+0.8*CGFloat(s)/CGFloat(samples-1), x = a.x+(b.x-a.x)*t, y = a.y+(b.y-a.y)*t
            // Coming from outside, the middle one of seven pixels along the side, so that a speck of grain is no edge.
            for j in 0..<(n+2*step) {
                let d = CGFloat(j-k-step), px = x+out.x*d, py = y+out.y*d
                func at(_ o: CGFloat) -> SIMD3<Float> { raster.color(px+way.x*o,py+way.y*o) }
                sums[j+1] = sums[j]+(outermost ? Self.middle(at(-3),at(-2),at(-1),at(0),at(1),at(2),at(3)) : at(0))
            }
            // The mean of so many pixels on one side of each place against the mean on the other.
            var best: Float = 0, place = 0, last = -2
            let least = max(9,raster.grain*3.6*(2/Float(step)).squareRoot())      // more than grain can do
            // Only where there is picture on both sides: beyond its border the last pixel repeats, and that looks like an edge.
            func inside(_ d: CGFloat) -> Bool { let px = x+out.x*d, py = y+out.y*d; return px >= 0 && py >= 0 && px <= CGFloat(raster.width) && py <= CGFloat(raster.height) }
            for j in step..<(n+step) where inside(CGFloat(j-k-2*step)) && inside(CGFloat(j-k)) {
                let d = (sums[j]-sums[j-step]-sums[j+step+1]+sums[j+1])/Float(step), size = (d*d).sum()
                if !outermost { if size > best { best = size; place = j }; continue }
                // Every step counts, at its middle: which one is the edge is only clear from all places together.
                guard size >= least*least else { continue }
                if j != last+1, best > 0 { steps.append((far*t,CGFloat(place-k-step))); strength.append(best.squareRoot()); best = 0 }
                if size > best { best = size; place = j }
                last = j
            }
            if best >= least*least { steps.append((far*t,CGFloat(place-k-step))); if outermost { strength.append(best.squareRoot()) } }
        }
        guard Set(steps.map(\.at)).count >= samples/4 else { return Side(point:a,way:way,sure:0,blur:1) }
        let near = max(1.6,CGFloat(step)*0.4)
        let chance = min(0.6,(2*near+1)/CGFloat(n))         // so many agree even when there is nothing
        var line: (slope: CGFloat,start: CGFloat) = (0,0)
        if outermost {
            guard let outer = outerLine(steps,strength,near:near,far:far,behind:max(3*near,long*0.015)) else { return Side(point:a,way:way,sure:0,blur:1) }
            line = outer
        } else {
            // Every pair of places is a possible line. The one that most others agree with wins.
            var most = 0
            for i in 0..<steps.count {
                for j in stride(from:i+6,to:steps.count,by:1) where steps[j].at-steps[i].at > far*0.2 {
                    let slope = (steps[j].off-steps[i].off)/(steps[j].at-steps[i].at), start = steps[i].off-slope*steps[i].at
                    var count = 0
                    for p in steps where abs(p.off-start-slope*p.at) <= near { count += 1 }
                    if count > most { most = count; line = (slope,start) }
                }
            }
        }
        // One place gives one point, the one nearest to the line.
        var good: [(at: CGFloat,off: CGFloat)] = []
        for p in steps where abs(p.off-line.start-line.slope*p.at) <= near {
            if let i = good.firstIndex(where:{ $0.at == p.at }) { if abs(p.off-line.start-line.slope*p.at) < abs(good[i].off-line.start-line.slope*p.at) { good[i] = p } } else { good.append(p) }
        }
        guard good.count >= 5 else { return Side(point:a,way:way,sure:0,blur:1) }
        let m = CGFloat(good.count), mt = good.reduce(0) { $0+$1.at }/m, mo = good.reduce(0) { $0+$1.off }/m
        let top = good.reduce(0) { $0+($1.at-mt)*($1.off-mo) }, low = good.reduce(0) { $0+($1.at-mt)*($1.at-mt) }
        let slope = low > 0 ? top/low : 0, start = mo-slope*mt
        func on(_ t: CGFloat) -> CGPoint { let o = start+slope*t; return CGPoint(x:a.x+way.x*t+out.x*o,y:a.y+way.y*t+out.y*o) }
        let p0 = on(0), p1 = on(far), length = CardQuad.far(p0,p1)
        // How many pixels the step takes from one color to the other, on average along the whole side, so grain does not count.
        let r = max(9,Int((long*0.035).rounded()))
        var course = [Float](repeating:0,count:2*r+1), used: Float = 0
        for p in good {
            let o = start+slope*p.at, x = a.x+way.x*p.at, y = a.y+way.y*p.at
            func color(_ d: Int) -> SIMD3<Float> { raster.color(x+out.x*(o+CGFloat(d)),y+out.y*(o+CGFloat(d))) }
            let inside = (color(-r)+color(1-r)+color(2-r))/3, outside = (color(r)+color(r-1)+color(r-2))/3, all = outside-inside, size = (all*all).sum()
            if size < 81 { continue }
            for d in -r...r { course[d+r] += ((color(d)-inside)*all).sum()/size }
            used += 1
        }
        var steepest: Float = 0
        for d in 1..<(2*r) { steepest = max(steepest,(course[d+1]-course[d-1])/2) }
        return Side(point:p0,way:CGPoint(x:(p1.x-p0.x)/length,y:(p1.y-p0.y)/length),sure:max(0,(CGFloat(good.count)/CGFloat(samples)-chance)/(1-chance)),blur:used < 3 || steepest <= 0 ? CGFloat(r) : CGFloat(used/steepest))
    }
    // The line farthest out that enough places agree with: the edge that is met first, coming from outside. Grain, a speck or a
    // line of print in one place has too few. It may lean against the side that is looked across, as far as a card lies askew.
    // Each slant sorts the places into narrow strips by where its line would start, so it takes no longer for many of them.
    private static func outerLine(_ points: [(at: CGFloat,off: CGFloat)],_ strength: [Float],near: CGFloat,far: CGFloat,behind: CGFloat) -> (slope: CGFloat,start: CGFloat)? {
        let need = Int((FoundCard.certain*CGFloat(samples)).rounded(.up)), most: CGFloat = 0.2
        guard let low = points.map(\.off).min(), let high = points.map(\.off).max() else { return nil }
        let place = points.map { UInt64(min(samples-1,max(0,Int((($0.at/far-0.1)/0.8*CGFloat(samples-1)).rounded())))) }
        let lowest = low-most*far-near, strips = Int((high-lowest+most*far+near)/near)+3
        func strip(_ p: (at: CGFloat,off: CGFloat),_ slope: CGFloat) -> Int { Int((p.off-slope*p.at-lowest)/near) }
        var lines: [(slope: CGFloat,strip: Int,middle: CGFloat,strength: Float)] = []
        var seen = [UInt64](repeating:0,count:strips), sums = [Float](repeating:0,count:strips)        // which places, as bits
        for slope in stride(from:-most,through:most,by:max(2*near/(0.8*far),0.002)) {
            for i in 0..<strips { seen[i] = 0; sums[i] = 0 }
            for (i,p) in points.enumerated() { let s = strip(p,slope); seen[s] |= 1 << place[i]; sums[s] += strength[i] }
            // Three strips together, so that a line that falls on the border between two is not lost.
            for s in 0..<(strips-2) where (seen[s] | seen[s+1] | seen[s+2]).nonzeroBitCount >= need {
                lines.append((slope,s,lowest+(CGFloat(s)+1.5)*near+slope*far/2,sums[s]+sums[s+1]+sums[s+2]))
            }
        }
        // Of the lines a little behind the outermost one, the strongest: a soft shadow on the table beside a card is not its
        // edge, and the others lean a little. A panel or a stripe lies farther in than that, and a line much more aslant
        // would gather the strength of the panel at one end.
        guard let outer = lines.max(by:{ $0.middle < $1.middle }),
              let best = lines.filter({ $0.middle > outer.middle-behind && abs($0.slope-outer.slope) <= 0.03 }).max(by:{ $0.strength < $1.strength }) else { return nil }
        // The line through the places in its strips.
        let members = points.filter { (best.strip...best.strip+2).contains(strip($0,best.slope)) }, m = CGFloat(members.count)
        let mt = members.reduce(0) { $0+$1.at }/m, mo = members.reduce(0) { $0+$1.off }/m
        let top = members.reduce(0) { $0+($1.at-mt)*($1.off-mo) }, spread = members.reduce(0) { $0+($1.at-mt)*($1.at-mt) }
        let slope = spread > 0 ? top/spread : best.slope
        return (slope,mo-slope*mt)
    }
    // Each color by itself, the one in the middle of seven: sorted by a fixed order of swaps, all three colors at once.
    // Seven values of their own and no list, because this runs for every pixel looked at and a list costs more than the sorting.
    private static func middle(_ a: SIMD3<Float>,_ b: SIMD3<Float>,_ c: SIMD3<Float>,_ d: SIMD3<Float>,_ e: SIMD3<Float>,_ f: SIMD3<Float>,_ g: SIMD3<Float>) -> SIMD3<Float> {
        var (v0,v1,v2,v3,v4,v5,v6) = (a,b,c,d,e,f,g)
        @inline(__always) func order(_ x: inout SIMD3<Float>,_ y: inout SIMD3<Float>) { let low = pointwiseMin(x,y); y = pointwiseMax(x,y); x = low }
        order(&v0,&v6); order(&v2,&v3); order(&v4,&v5); order(&v0,&v2); order(&v1,&v4); order(&v3,&v6); order(&v0,&v1); order(&v2,&v5)
        order(&v3,&v4); order(&v1,&v2); order(&v4,&v6); order(&v2,&v3); order(&v4,&v5); order(&v1,&v2); order(&v3,&v4); order(&v5,&v6)
        return v3
    }
    private static func crossing(_ a: Side,_ b: Side) -> CGPoint? {
        let cross = a.way.x*b.way.y-a.way.y*b.way.x
        guard abs(cross) > 0.3 else { return nil }
        let t = ((b.point.x-a.point.x)*b.way.y-(b.point.y-a.point.y)*b.way.x)/cross
        return CGPoint(x:a.point.x+a.way.x*t,y:a.point.y+a.way.y*t)
    }

    // What is on the card: burnt out by a light, and what it looks like in small.
    private static func with(_ card: FoundCard,_ raster: Raster) -> FoundCard {
        var card = card
        let across = ScanPrint.across*8, down = ScanPrint.down*8, map = card.quad.scaled(CGFloat(raster.width)).mapping
        var least = [Float](repeating:0,count:across*down), spots = [Float](repeating:0,count:ScanPrint.across*ScanPrint.down)
        for y in 0..<down {
            for x in 0..<across {
                let p = map.at((CGFloat(x)+0.5)/CGFloat(across),(CGFloat(y)+0.5)/CGFloat(down)), c = raster.color(p.x,p.y)
                least[y*across+x] = c.min()
                spots[(y/8)*ScanPrint.across+x/8] += Raster.light(c)/64
            }
        }
        card.print = ScanPrint(spots:spots)
        // White print ends at once. The spot of a lamp fades out, and that is how the two are told apart.
        var soft = least
        for y in 1..<(down-1) { for x in 1..<(across-1) { var sum: Float = 0; for j in -1...1 { for i in -1...1 { sum += least[(y+j)*across+x+i] } }; soft[y*across+x] = sum/9 } }
        var burnt = 0
        // Print takes two or three steps from white to its ground, a lamp ten or more.
        func fades(_ y: Int,_ from: Int,_ step: Int) -> Bool {
            var x = from, between = 0
            while x >= 0, x < across, soft[y*across+x] > 190 { if soft[y*across+x] < 246 { between += 1 }; x += step }
            return x >= 0 && x < across && between >= 7
        }
        for y in 0..<down {
            var x = 0
            while x < across {
                guard soft[y*across+x] >= 248 else { x += 1; continue }
                let start = x
                while x < across, soft[y*across+x] >= 248 { x += 1 }
                if fades(y,start-1,-1) || fades(y,x,1) { burnt += x-start }
            }
        }
        card.glare = CGFloat(burnt)/CGFloat(across*down)
        return card
    }
}

enum Straight {
    struct Failed: LocalizedError { var errorDescription: String? { "This picture cannot be used. Take it again." } }
    // No copy of a picture stays in it.
    private static let drawer = CIContext(options:[.cacheIntermediates:false])
    // The card alone, seen from straight above. `ratio` is how wide the real one is for its height.
    static func cut(_ image: CGImage,_ quad: CardQuad,ratio: CGFloat,longest: CGFloat = 4000) throws -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height), q = quad.scaled(w)
        func flipped(_ p: CGPoint) -> CIVector { CIVector(x:p.x,y:h-p.y) }
        let flat = CIImage(cgImage:image).clampedToExtent().applyingFilter("CIPerspectiveCorrection",parameters:[
            "inputTopLeft":flipped(q.topLeft),"inputTopRight":flipped(q.topRight),"inputBottomLeft":flipped(q.bottomLeft),"inputBottomRight":flipped(q.bottomRight),"inputCrop":true])
        guard flat.extent.width > 8, flat.extent.height > 8, !flat.extent.isInfinite else { throw Failed() }
        // Its real shape when that is clear. A leaning card looks a little shorter than it is.
        let wanted = q.width >= q.height ? ratio : 1/ratio, shape = abs(q.ratio/wanted-1) < 0.15 ? wanted : q.ratio
        var size = CGSize(width:max(q.width,q.height*shape),height:0)
        size.height = size.width/shape
        let less = min(1,longest/max(size.width,size.height))
        size = CGSize(width:(size.width*less).rounded(),height:(size.height*less).rounded())
        let drawn = flat.transformed(by:CGAffineTransform(translationX:-flat.extent.minX,y:-flat.extent.minY))
            .transformed(by:CGAffineTransform(scaleX:size.width/flat.extent.width,y:size.height/flat.extent.height))
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let done = drawer.createCGImage(drawn,from:CGRect(origin:.zero,size:size),format:.RGBA8,colorSpace:space) else { throw Failed() }
        return done
    }
    // So many quarter turns to the right make the print upright. 0 when there is none. What it says is not looked at.
    static func turns(_ image: CGImage) -> Int {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate        // the fast one does not see print that stands
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.02
        try? VNImageRequestHandler(cgImage:image).perform([request])
        // A line knows where its own top left is, also when it lies on its head.
        var votes = [0,0,0,0]
        for line in request.results ?? [] {
            let x = (line.topRight.x-line.topLeft.x)*CGFloat(image.width), y = (line.topRight.y-line.topLeft.y)*CGFloat(image.height)
            votes[abs(x) > abs(y) ? (x > 0 ? 0 : 2) : (y > 0 ? 1 : 3)] += line.topCandidates(1).first?.string.count ?? 0
        }
        let best = (0..<4).max { votes[$0] < votes[$1] } ?? 0
        return votes[best] >= 4 && votes[best] > votes[0] ? best : 0
    }
    static func turned(_ image: CGImage,_ turns: Int) throws -> CGImage {
        guard turns % 4 != 0 else { return image }
        let picture = CIImage(cgImage:image).oriented([.up,.right,.down,.left][turns % 4])
        guard let space = CGColorSpace(name:CGColorSpace.sRGB), let done = drawer.createCGImage(picture,from:picture.extent,format:.RGBA8,colorSpace:space) else { throw Failed() }
        return done
    }
}
