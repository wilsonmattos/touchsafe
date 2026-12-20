import CoreGraphics
import Foundation

// Makes a clean picture of a card out of a scan: without the rest of the table around it, level, and
// with the light evened out. It only moves and brightens what is there. Nothing is painted in, and
// where the edge of the card or the cause of a shadow is not certain, the picture stays as it is.
enum CardPicture {
    // A bank card, license or insurance card is 85.60 by 53.98 mm, with corners of 3.18 mm, at most 3.48.
    static let cardRatio: CGFloat = 85.60/53.98
    // The largest radius that the standard allows, so that nothing of the table shows in a corner.
    static let corner: CGFloat = 3.48/85.60                 // of the longer side
    static let pages: [CGFloat] = [125.0/88,297.0/210,11/8.5]             // a passport page, and two sizes of paper
    static func isCard(_ width: Int,_ height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        return abs(CGFloat(max(width,height))/CGFloat(min(width,height))/cardRatio-1) < 0.035
    }
    // How round its corners are drawn, as a part of the longer side. Pages are straight.
    static func roundness(_ width: Int,_ height: Int) -> CGFloat { isCard(width,height) ? corner : 0 }

    // nil: nothing to do, or not certain.
    static func tidied(_ image: CGImage) throws -> CGImage? {
        guard let big = Pixels(image), image.width >= 200, image.height >= 200 else { return nil }
        let scale = min(1,900/CGFloat(max(image.width,image.height)))
        guard let small = scale < 1 ? Pixels(image,width:Int(CGFloat(image.width)*scale),height:Int(CGFloat(image.height)*scale)) : big else { return nil }
        let found = Finder(small).card() ?? Finder(small).page()
        var quad = found?.quad ?? Quad(width:CGFloat(small.width),height:CGFloat(small.height))
        let trims = quad.inset(from:small) > 0.75
        let light = found.flatMap { Light(small,$0) }
        guard trims || light != nil else { return nil }
        let up = CGFloat(image.width)/CGFloat(small.width)
        if trims {
            quad = quad.scaled(up).refined(in:big,reach:max(3,up*2.5))
            quad = quad.shrunk(max(1.5,CGFloat(image.width)*0.0012))        // the edge itself is half table
        } else { quad = Quad(width:CGFloat(image.width),height:CGFloat(image.height)) }
        return big.drawn(quad,ratio:found?.isCard == true && trims ? cardRatio : nil,light:light)
    }
}

// Four corners, from the top left one clockwise.
private struct Quad {
    var p: [CGPoint]
    init(_ p: [CGPoint]) { self.p = p }
    init(width: CGFloat,height: CGFloat) { p = [.zero,CGPoint(x:width,y:0),CGPoint(x:width,y:height),CGPoint(x:0,y:height)] }
    // Where the four edges cross. An edge is y = a + b x for top and bottom, x = a + b y for left and right.
    init?(top: Edge,right: Edge,bottom: Edge,left: Edge) {
        func cross(_ h: Edge,_ v: Edge) -> CGPoint { let y = (h.a+h.b*v.a)/(1-h.b*v.b); return CGPoint(x:v.a+v.b*y,y:y) }
        guard [top,right,bottom,left].allSatisfy({ abs($0.b) < 0.2 }) else { return nil }
        p = [cross(top,left),cross(top,right),cross(bottom,right),cross(bottom,left)]
        guard width > 20, height > 20 else { return nil }
    }
    private func far(_ i: Int,_ j: Int) -> CGFloat { hypot(p[i].x-p[j].x,p[i].y-p[j].y) }
    var width: CGFloat { (far(0,1)+far(3,2))/2 }
    var height: CGFloat { (far(0,3)+far(1,2))/2 }
    var ratio: CGFloat { max(width,height)/max(1,min(width,height)) }
    // Opposite edges of a card are equally long, unless it was taken from far to the side.
    var isEven: Bool { abs(far(0,1)/far(3,2)-1) < 0.06 && abs(far(0,3)/far(1,2)-1) < 0.06 }
    func scaled(_ s: CGFloat) -> Quad { Quad(p.map { CGPoint(x:$0.x*s,y:$0.y*s) }) }
    func inset(from image: Pixels) -> CGFloat {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return [p[0].x,p[3].x,w-p[1].x,w-p[2].x,p[0].y,p[1].y,h-p[2].y,h-p[3].y].max() ?? 0
    }
    func shrunk(_ by: CGFloat) -> Quad {
        let w = width, h = height
        return Quad([(by/w,by/h),(1-by/w,by/h),(1-by/w,1-by/h),(by/w,1-by/h)].map { at($0.0,$0.1) })
    }
    // A point inside, from 0 to 1. Straight lines stay straight.
    func at(_ u: CGFloat,_ v: CGFloat) -> CGPoint {
        let m = matrix, d = m[6]*u+m[7]*v+1
        return CGPoint(x:(m[0]*u+m[1]*v+m[2])/d,y:(m[3]*u+m[4]*v+m[5])/d)
    }
    var matrix: [CGFloat] {
        let d1 = CGPoint(x:p[1].x-p[2].x,y:p[1].y-p[2].y), d2 = CGPoint(x:p[3].x-p[2].x,y:p[3].y-p[2].y)
        let s = CGPoint(x:p[0].x-p[1].x+p[2].x-p[3].x,y:p[0].y-p[1].y+p[2].y-p[3].y), n = d1.x*d2.y-d2.x*d1.y
        let g = n == 0 ? 0 : (s.x*d2.y-d2.x*s.y)/n, h = n == 0 ? 0 : (d1.x*s.y-s.x*d1.y)/n
        return [p[1].x-p[0].x+g*p[1].x,p[3].x-p[0].x+h*p[3].x,p[0].x,p[1].y-p[0].y+g*p[1].y,p[3].y-p[0].y+h*p[3].y,p[0].y,g,h]
    }
    // The same edges, found again in the large picture close to where they were in the small one.
    func refined(in image: Pixels,reach: CGFloat) -> Quad {
        var edges: [Edge] = []
        for side in 0..<4 {
            let a = p[side], b = p[(side+1)%4], flat = side % 2 == 0, inward: CGFloat = side == 0 || side == 3 ? 1 : -1
            let slope = flat ? (b.y-a.y)/(b.x-a.x) : (b.x-a.x)/(b.y-a.y)
            let guess = Edge(a:flat ? a.y-slope*a.x : a.x-slope*a.y,b:slope)
            let from = flat ? min(a.x,b.x) : min(a.y,b.y), long = flat ? abs(b.x-a.x) : abs(b.y-a.y)
            var points: [(CGFloat,CGFloat)] = []
            for i in 0..<160 {
                let along = from+long*(0.08+0.84*CGFloat(i)/159), middle = guess.at(along)
                var best: (CGFloat,CGFloat) = (0,0)
                for step in stride(from:-reach,through:reach,by:1) {
                    let outer = middle+(step-1.5)*inward, inner = middle+(step+1.5)*inward
                    guard let o = flat ? image.color(along,outer) : image.color(outer,along), let n = flat ? image.color(along,inner) : image.color(inner,along) else { continue }
                    let jump = o.far(n); if jump > best.1 { best = (middle+step*inward,jump) }
                }
                if best.1 > 5 { points.append((along,best.0)) }
            }
            // With too few points the first guess was as good as it gets.
            if points.count >= 60, let line = Edge.through(points,near:1.5), line.share > 0.6, abs(line.edge.at(from+long/2)-guess.at(from+long/2)) <= reach { edges.append(line.edge) } else { edges.append(guess) }
        }
        return Quad(top:edges[0],right:edges[1],bottom:edges[2],left:edges[3]) ?? self
    }
}

private struct Edge {
    var a: CGFloat, b: CGFloat
    func at(_ t: CGFloat) -> CGFloat { a+b*t }
    // The line that most points lie on, then the best one through those. Points far from it do not count.
    static func through(_ points: [(CGFloat,CGFloat)],near: CGFloat) -> (edge: Edge,share: CGFloat)? {
        guard points.count >= 12 else { return nil }
        var best = Edge(a:0,b:0), most = 0
        let step = max(1,points.count/24)
        for i in stride(from:0,to:points.count,by:step) { for j in stride(from:i+points.count/4,to:points.count,by:step) where points[j].0 != points[i].0 {
            let b = (points[j].1-points[i].1)/(points[j].0-points[i].0), line = Edge(a:points[i].1-b*points[i].0,b:b)
            guard abs(b) < 0.2 else { continue }
            let hits = points.reduce(0) { $0+(abs(line.at($1.0)-$1.1) <= near ? 1 : 0) }
            if hits > most { most = hits; best = line }
        } }
        let on = points.filter { abs(best.at($0.0)-$0.1) <= near }, n = CGFloat(on.count)
        guard on.count >= 8 else { return nil }
        let mx = on.reduce(0) { $0+$1.0 }/n, my = on.reduce(0) { $0+$1.1 }/n
        let over = on.reduce(0) { $0+($1.0-mx)*($1.1-my) }, under = on.reduce(0) { $0+($1.0-mx)*($1.0-mx) }
        let b = under == 0 ? 0 : over/under
        return (Edge(a:my-b*mx,b:b),n/CGFloat(points.count))
    }
}

private struct Tone {
    var r: CGFloat, g: CGFloat, b: CGFloat
    func far(_ o: Tone) -> CGFloat { max(abs(r-o.r),abs(g-o.g),abs(b-o.b)) }
    func mixed(_ o: Tone,_ t: CGFloat) -> Tone { Tone(r:r+(o.r-r)*t,g:g+(o.g-g)*t,b:b+(o.b-b)*t) }
    static func middle(_ all: [Tone]) -> Tone {
        func mid(_ v: [CGFloat]) -> CGFloat { let s = v.sorted(); return s.isEmpty ? 0 : s[s.count/2] }
        return Tone(r:mid(all.map(\.r)),g:mid(all.map(\.g)),b:mid(all.map(\.b)))
    }
    static func linear(_ v: CGFloat) -> CGFloat { let c = v/255; return c <= 0.04045 ? c/12.92 : pow((c+0.055)/1.055,2.4) }
    var light: CGFloat { 0.2126*Self.linear(r)+0.7152*Self.linear(g)+0.0722*Self.linear(b) }
}

// The points of a picture, counted from the top left.
private final class Pixels {
    let width: Int, height: Int, data: [UInt8]
    init?(_ image: CGImage,width: Int? = nil,height: Int? = nil) {
        let w = width ?? image.width, h = height ?? image.height
        var data = [UInt8](repeating:0,count:w*h*4)
        let done = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name:CGColorSpace.sRGB), let page = CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            page.interpolationQuality = .high
            page.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard done else { return nil }
        self.width = w; self.height = h; self.data = data
    }
    func tone(_ x: Int,_ y: Int) -> Tone { let i = (y*width+x)*4; return Tone(r:CGFloat(data[i]),g:CGFloat(data[i+1]),b:CGFloat(data[i+2])) }
    func color(_ x: CGFloat,_ y: CGFloat) -> Tone? {
        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down))
        return i >= 0 && j >= 0 && i < width && j < height ? tone(i,j) : nil
    }
    func patch(_ x: Int,_ y: Int,_ size: Int) -> [Tone] {
        (max(0,y)..<min(height,max(0,y)+size)).flatMap { j in (max(0,x)..<min(width,max(0,x)+size)).map { tone($0,j) } }
    }
    // What lies inside the quad, as a straight picture. With light, each point is brightened by what its place needs.
    func drawn(_ quad: Quad,ratio: CGFloat?,light: Light?) -> CGImage? {
        var w = quad.width, h = quad.height
        if let ratio = ratio { if w >= h { h = w/ratio } else { w = h/ratio } }
        let wide = max(1,Int(w.rounded())), high = max(1,Int(h.rounded()))
        var out = [UInt8](repeating:255,count:wide*high*4)
        let m = quad.matrix, sourceWidth = width, sourceHeight = height
        // Brightness is a factor in light and not in the stored numbers, so it goes through two tables.
        let linear = (0...255).map { Float(Tone.linear(CGFloat($0))) }
        let stored = (0...4095).map { v -> UInt8 in let c = Double(v)/4095; return UInt8(min(255,((c <= 0.0031308 ? c*12.92 : 1.055*pow(c,1/2.4)-0.055)*255).rounded())) }
        data.withUnsafeBufferPointer { from in out.withUnsafeMutableBufferPointer { to in linear.withUnsafeBufferPointer { linear in stored.withUnsafeBufferPointer { stored in
            let input = Shared(from.baseAddress!), output = Shared(UnsafePointer(to.baseAddress!)), target = UnsafeMutablePointer(mutating:output.p)
            let bands = 16
            nonisolated(unsafe) let write = target, lin = linear, sto = stored
            DispatchQueue.concurrentPerform(iterations:bands) { band in
                let source = input.p
                for j in high*band/bands..<high*(band+1)/bands {
                    let v = (CGFloat(j)+0.5)/CGFloat(high)
                    for i in 0..<wide {
                        let u = (CGFloat(i)+0.5)/CGFloat(wide), d = m[6]*u+m[7]*v+1
                        let x = min(max((m[0]*u+m[1]*v+m[2])/d-0.5,0),CGFloat(sourceWidth-1)), y = min(max((m[3]*u+m[4]*v+m[5])/d-0.5,0),CGFloat(sourceHeight-1))
                        let x0 = Int(x), y0 = Int(y), x1 = min(x0+1,sourceWidth-1), y1 = min(y0+1,sourceHeight-1)
                        let fx = Float(x)-Float(x0), fy = Float(y)-Float(y0), at = (j*wide+i)*4
                        let gain = light.map { Float($0.gain(u,v)) }
                        for c in 0..<3 {
                            let a = Float(source[(y0*sourceWidth+x0)*4+c]), b = Float(source[(y0*sourceWidth+x1)*4+c]), e = Float(source[(y1*sourceWidth+x0)*4+c]), f = Float(source[(y1*sourceWidth+x1)*4+c])
                            let value = (a+(b-a)*fx)*(1-fy)+(e+(f-e)*fx)*fy
                            if let gain = gain { write[at+c] = sto[min(4095,Int(lin[Int(value.rounded())]*gain*4095))] } else { write[at+c] = UInt8(min(255,value.rounded())) }
                        }
                    }
                }
            }
        } } } }
        return out.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
            return CGContext(data:bytes.baseAddress,width:wide,height:high,bitsPerComponent:8,bytesPerRow:wide*4,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
    }
    private struct Shared: @unchecked Sendable { let p: UnsafePointer<UInt8>; init(_ p: UnsafePointer<UInt8>) { self.p = p } }
}

private struct Place { let quad: Quad, isCard: Bool }

private struct Finder {
    private let image: Pixels
    init(_ image: Pixels) { self.image = image }
    private var w: Int { image.width }
    private var h: Int { image.height }

    // A card. The four outermost corners of the picture are table, because a card is round there. So
    // its edge is where the color of the table ends, and three things must agree in the end: the shape
    // of the whole, table outside of each round corner, and card right inside of it.
    func card() -> Place? {
        let size = max(4,max(w,h)/150)
        let patches = [image.patch(0,0,size),image.patch(w-size,0,size),image.patch(w-size,h-size,size),image.patch(0,h-size,size)]
        let table = patches.map(Tone.middle)
        let noise = zip(patches,table).map { patch,middle in let far = patch.map { $0.far(middle) }.sorted(); return far[far.count*9/10] }.sorted()[2]
        for least in [max(7,noise*2.2),max(16,noise*3.5),34] as [CGFloat] {
            var edges: [Edge] = []
            for side in 0..<4 {
                let flat = side % 2 == 0, long = flat ? w : h, deep = Int(CGFloat(flat ? h : w)*0.32)
                let (first,last) = [(0,1),(1,2),(3,2),(0,3)][side]
                var points: [(CGFloat,CGFloat)] = []
                for i in 0..<180 {
                    let part = 0.07+0.86*CGFloat(i)/179, along = min(long-1,Int(part*CGFloat(long))), wall = table[first].mixed(table[last],part)
                    func tone(_ d: Int) -> Tone { switch side { case 0: return image.tone(along,d); case 1: return image.tone(w-1-d,along); case 2: return image.tone(along,h-1-d); default: return image.tone(d,along) } }
                    var d = 0
                    while d < deep { if tone(d).far(wall) > least, (1...5).filter({ tone(min(deep,d+$0)).far(wall) > least }).count >= 4 { break }; d += 1 }
                    if d < deep {
                        // A soft shadow of the card comes before its edge. The edge is the sharp step.
                        var best = (d,CGFloat(0))
                        if d > 0 { for e in max(1,d-2)...min(deep-2,d+max(6,long/40)) { let jump = tone(e-1).far(tone(e+1)); if jump > best.1*1.35 { best = (e,jump) } } }
                        points.append((CGFloat(along)+0.5,CGFloat(best.0)))
                    }
                }
                guard points.count >= 110, let line = Edge.through(points,near:1.6), line.share > 0.62 else { break }
                let e = line.edge
                edges.append(side == 1 ? Edge(a:CGFloat(w)-e.a,b:-e.b) : side == 2 ? Edge(a:CGFloat(h)-e.a,b:-e.b) : e)
            }
            guard edges.count == 4, let quad = Quad(top:edges[0],right:edges[1],bottom:edges[2],left:edges[3]), quad.isEven,
                  abs(quad.ratio/CardPicture.cardRatio-1) < 0.03, roundCorners(quad,table,least) else { continue }
            return Place(quad:quad,isCard:true)
        }
        return nil
    }
    private func roundCorners(_ quad: Quad,_ table: [Tone],_ least: CGFloat) -> Bool {
        let r = 3.18/85.60*max(quad.width,quad.height), ru = r/quad.width, rv = r/quad.height
        var good = 0
        for (corner,(cu,cv)) in [(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)].enumerated() {
            var outside = 0, ofTable = 0, inside = 0, ofCard = 0
            for i in 0..<14 { for j in 0..<14 {
                let a = (CGFloat(i)+0.5)/14, b = (CGFloat(j)+0.5)/14, away = hypot(1-a,1-b)       // from the middle of the round corner, in radii
                let at = quad.at(abs(cu-a*ru),abs(cv-b*rv))
                guard let tone = image.color(at.x,at.y) else { continue }
                let isTable = tone.far(table[corner]) <= least
                if away > 1.13 { outside += 1; if isTable { ofTable += 1 } } else if away > 0.5, away < 0.88 { inside += 1; if !isTable { ofCard += 1 } }
            } }
            if outside > 0, inside > 0, ofTable*10 >= outside*6, ofCard*10 >= inside*7 { good += 1 }
        }
        return good >= 3
    }

    // A page with straight corners. Each side is looked at by itself: a strip along the border that is all of
    // one color, with a straight and sharp end. All strips have to be the same table, and the rest a known size of page.
    func page() -> Place? {
        var edges = [Edge(a:0,b:0),Edge(a:CGFloat(w),b:0),Edge(a:CGFloat(h),b:0),Edge(a:0,b:0)], walls: [Tone] = []
        for side in 0..<4 {
            let flat = side % 2 == 0, long = flat ? w : h, deep = Int(CGFloat(flat ? h : w)*0.25)
            func tone(_ along: Int,_ d: Int) -> Tone { switch side { case 0: return image.tone(along,d); case 1: return image.tone(w-1-d,along); case 2: return image.tone(along,h-1-d); default: return image.tone(d,along) } }
            let border = (0..<60).map { tone(long*($0+1)/62,1) }, wall = Tone.middle(border)
            guard border.filter({ $0.far(wall) < 26 }).count >= 54 else { continue }
            var points: [(CGFloat,CGFloat)] = [], clean = 0
            for i in 0..<180 {
                let along = min(long-1,Int((0.06+0.88*CGFloat(i)/179)*CGFloat(long))), own = tone(along,1)
                var d = 2
                while d < deep, tone(along,d).far(own) <= 14 { d += 1 }
                guard d < deep, tone(along,min(deep,d+2)).far(own) > 20 else { continue }
                points.append((CGFloat(along)+0.5,CGFloat(d))); clean += 1
            }
            guard clean >= 165, let line = Edge.through(points,near:1.6), line.share > 0.93 else { continue }
            let e = line.edge
            edges[side] = side == 1 ? Edge(a:CGFloat(w)-e.a,b:-e.b) : side == 2 ? Edge(a:CGFloat(h)-e.a,b:-e.b) : e
            walls.append(wall)
        }
        guard walls.count >= 3, let first = walls.first, walls.allSatisfy({ $0.far(first) < 40 }),
              let quad = Quad(top:edges[0],right:edges[1],bottom:edges[2],left:edges[3]), quad.isEven else { return nil }

        guard CardPicture.pages.contains(where:{ abs(quad.ratio/$0-1) < 0.035 }) else { return nil }
        return Place(quad:quad,isCard:false)
    }

    // How bright the table is right outside of the card, at many places around it.
    static func table(_ image: Pixels,_ quad: Quad) -> [(u: CGFloat,v: CGFloat,light: CGFloat)] {
        var all: [(CGFloat,CGFloat,CGFloat)] = []
        func add(_ u: CGFloat,_ v: CGFloat,_ points: [(CGFloat,CGFloat)]) {
            let tones = points.compactMap { p -> Tone? in let at = quad.at(p.0,p.1); return image.color(at.x,at.y) }
            if tones.count >= max(4,points.count*2/3) { all.append((u,v,Tone.middle(tones).light)) }
        }
        let r = 3.18/85.60*max(quad.width,quad.height), ru = r/quad.width, rv = r/quad.height, near = 4/quad.width, up = 4/quad.height
        for (cu,cv) in [(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)] as [(CGFloat,CGFloat)] {
            add(cu,cv,(0..<3).flatMap { i in (0..<3).map { j in (abs(cu-(CGFloat(i)+0.6)*0.05*ru),abs(cv-(CGFloat(j)+0.6)*0.05*rv)) } })
        }
        for i in 1..<12 { let t = CGFloat(i)/12, span = (-2...2).map { t+CGFloat($0)*0.008 }
            add(t,0,span.flatMap { [($0,-up),($0,-up*1.6)] }); add(t,1,span.flatMap { [($0,1+up),($0,1+up*1.6)] })
            add(0,t,span.flatMap { [(-near,$0),(-near*1.6,$0)] }); add(1,t,span.flatMap { [(1+near,$0),(1+near*1.6,$0)] })
        }
        return all
    }
}

// How much more light each place of a card needs. A printed design can also be darker on one side, so a
// shadow counts only when the table beside the card is darker there, too.
private struct Light {
    private static let columns = 48, rows = 30, strength: CGFloat = 0.85
    private var field: [CGFloat]
    init?(_ image: Pixels,_ place: Place) {
        let quad = place.quad, columns = Self.columns, rows = Self.rows, fine = 5
        // The color that most of the card has. Its brightness is compared from place to place, and never that of print.
        var votes = [Int:Int](), samples: [(cell: Int,key: Int,light: CGFloat)] = []
        func share(_ t: Tone) -> (CGFloat,CGFloat) { let r = Tone.linear(t.r), g = Tone.linear(t.g), b = Tone.linear(t.b), all = max(0.0001,r+g+b); return (r/all,g/all) }
        for j in 0..<rows*fine { for i in 0..<columns*fine {
            let at = quad.at((CGFloat(i)+0.5)/CGFloat(columns*fine),(CGFloat(j)+0.5)/CGFloat(rows*fine))
            guard let tone = image.color(at.x,at.y), tone.light > 0.004, max(tone.r,tone.g,tone.b) < 251 else { continue }
            let (a,b) = share(tone), key = Int(a*14)*100+Int(b*14)
            votes[key,default:0] += 1; samples.append((j/fine*columns+i/fine,key,tone.light))
        } }
        guard let most = votes.max(by:{ $0.value < $1.value })?.key else { return nil }
        let keys = Set([-101,-100,-99,-1,0,1,99,100,101].map { most+$0 })
        var cells = [[CGFloat]](repeating:[],count:columns*rows)
        for s in samples where keys.contains(s.key) { cells[s.cell].append(s.light) }
        var known = cells.map { cell -> CGFloat? in cell.count >= fine*fine/4 ? log(cell.sorted()[cell.count/2]) : nil }
        guard known.compactMap({ $0 }).count*100 >= columns*rows*55 else { return nil }
        // Print that has the color of the card but not its brightness is far from all its neighbors.
        func around(_ i: Int,_ reach: Int) -> [CGFloat] {
            let x = i%columns, y = i/columns
            return (max(0,y-reach)...min(rows-1,y+reach)).flatMap { j in (max(0,x-reach)...min(columns-1,x+reach)).compactMap { known[j*columns+$0] } }
        }
        func middle(_ v: [CGFloat]) -> CGFloat { let s = v.sorted(); return s[s.count/2] }
        let first = known
        for i in first.indices { if let own = first[i] { let near = around(i,4); if abs(own-middle(near)) > 0.5 { known[i] = nil } } }
        var field = [CGFloat](repeating:0,count:columns*rows)
        for i in field.indices { var reach = 1; while around(i,reach).count < 3, reach < columns { reach += 1 }; let near = around(i,reach); guard !near.isEmpty else { return nil }; field[i] = middle(near) }
        field = Self.smooth(Self.smooth(field))
        func spread(_ f: [CGFloat]) -> CGFloat { let s = f.sorted(); return s[s.count*95/100]-s[s.count*5/100] }
        let before = spread(field)
        guard before > 0.16 else { return nil }                 // a sixth brighter: nobody sees less
        // What the table says.
        let pairs = Finder.table(image,quad).filter { $0.light > 0.0015 }.map { p -> (CGFloat,CGFloat) in
            let x = min(columns-1,Int(p.u*CGFloat(columns))), y = min(rows-1,Int(p.v*CGFloat(rows))); return (field[y*columns+x],log(p.light)) }
        guard pairs.count >= 4 else { return nil }
        let n = CGFloat(pairs.count), mx = pairs.reduce(0) { $0+$1.0 }/n, my = pairs.reduce(0) { $0+$1.1 }/n
        let xx = pairs.reduce(0) { $0+($1.0-mx)*($1.0-mx) }, yy = pairs.reduce(0) { $0+($1.1-my)*($1.1-my) }, xy = pairs.reduce(0) { $0+($1.0-mx)*($1.1-my) }
        guard xx > 0, yy > 0, xy/(xx*yy).squareRoot() > 0.6, xy/xx > 0.35 else { return nil }
        // Toward the bright side, but not up to its brightest point.
        let aim = field.sorted()[field.count*75/100]
        let gain = field.map { min(max(($0-aim) * -Self.strength,-0.22),0.95) }
        guard spread(zip(field,gain).map(+)) < before*0.6 else { return nil }
        self.field = gain.map(exp)
    }
    private static func smooth(_ f: [CGFloat]) -> [CGFloat] {
        f.indices.map { i in
            let x = i%columns, y = i/columns
            var sum: CGFloat = 0, weight: CGFloat = 0
            for j in -1...1 { for k in -1...1 where (0..<columns).contains(x+k) && (0..<rows).contains(y+j) { let w = CGFloat((2-abs(j))*(2-abs(k))); sum += f[(y+j)*columns+x+k]*w; weight += w } }
            return sum/weight
        }
    }
    func gain(_ u: CGFloat,_ v: CGFloat) -> CGFloat {
        let x = min(max(u*CGFloat(Self.columns)-0.5,0),CGFloat(Self.columns-1)), y = min(max(v*CGFloat(Self.rows)-0.5,0),CGFloat(Self.rows-1))
        let i = Int(x), j = Int(y), i1 = min(i+1,Self.columns-1), j1 = min(j+1,Self.rows-1), fx = x-CGFloat(i), fy = y-CGFloat(j), c = Self.columns
        return (field[j*c+i]*(1-fx)+field[j*c+i1]*fx)*(1-fy)+(field[j1*c+i]*(1-fx)+field[j1*c+i1]*fx)*fy
    }
}
