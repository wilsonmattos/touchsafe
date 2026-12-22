#if DEBUG
import CoreGraphics
import CoreImage
import CoreText
import Foundation

// Drawn pictures of made-up cards on a table, as a camera would see them, for tests and for the simulator, which has no camera.
struct DemoScene: Equatable, Sendable {
    // A sheet is one of the made-up pages that can be read.
    // paper: a US letter page of a made-up letter, upright, one of three. wide: a letter page printed lying. a4: an upright A4 page.
    // striped: the back of a bank card as many are made, see Back.
    enum Face: Hashable, Sendable { case front, back, white, red, plain, upright, uprightBack, page, book, sheet(Kind,Int), paper(Int), wide, a4, striped(Back) }
    // A black stripe across the top and a light panel with the signature strip, the code and the number. Both show much
    // more clearly than the edge of the card itself, above all on a dark table. block: a panel that has the shape of a card.
    enum Back: Hashable, Sendable, CaseIterable { case navy, black, white, block, red }
    static let back = (number:"4000 0566 5566 5556",code:"407")     // a number that card companies publish for trying things out
    struct Card: Equatable, Sendable {
        var face = Face.front
        var middle = CGPoint(x:0.5,y:0.5)       // in widths of the picture, as everywhere
        var width: CGFloat = 0.78, angle: CGFloat = 0   // degrees, to the right
        var lean: CGFloat = 0                   // how much shorter its far side looks
    }
    var cards = [Card()]
    var table: (CGFloat,CGFloat,CGFloat) = (0.45,0.36,0.28)
    var tall: CGFloat = 4.0/3
    var shadow = true                       // false: light from everywhere, so nothing but color shows an edge
    static let paper: (CGFloat,CGFloat,CGFloat) = (0.95,0.95,0.94)
    var light: CGFloat = 1, blur: CGFloat = 0, glare: CGPoint? = nil, grain: CGFloat = 0.03
    static func == (a: Self,b: Self) -> Bool { a.cards == b.cards && a.table == b.table && a.tall == b.tall && a.light == b.light && a.blur == b.blur && a.glare == b.glare && a.grain == b.grain && a.shadow == b.shadow }

    static func size(_ face: Face) -> CGSize {
        switch face { case .page: return CGSize(width:1500,height:1056); case .book: return CGSize(width:1500,height:2112); case .upright, .uprightBack: return CGSize(width:1000,height:1586)
        case .paper: return CGSize(width:1700,height:2200); case .wide: return CGSize(width:2200,height:1700); case .a4: return CGSize(width:1654,height:2339); case .sheet(.passport,_): return CGSize(width:1420,height:1000); default: return CGSize(width:1586,height:1000) }
    }
    // Where the corners of a card are in the drawn picture.
    func quad(_ card: Card) -> CardQuad {
        let size = Self.size(card.face), w = card.width/2, h = w*size.height/size.width, turn = card.angle * .pi/180
        func at(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x:card.middle.x+x*cos(turn)-y*sin(turn),y:card.middle.y+x*sin(turn)+y*cos(turn)) }
        let far = 1-card.lean
        return CardQuad(at(-w*far,-h),at(w*far,-h),at(w,h),at(-w,h))
    }
    // Once each: drawing letters takes longer than everything else.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var faces: [Face:CIImage] = [:]
    nonisolated(unsafe) private static var drawer = CIContext(options:[.cacheIntermediates:false,.workingColorSpace:CGColorSpace(name:CGColorSpace.sRGB)!])
    private static func face(_ face: Face) -> CIImage? {
        lock.withLock {
            if let known = faces[face] { return known }
            let drawn = draw(face).map { CIImage(cgImage:$0) }
            faces[face] = drawn
            return drawn
        }
    }
    func image(_ width: Int) -> CGImage? {
        let w = CGFloat(width), h = (w*tall).rounded(), all = CGRect(x:0,y:0,width:w,height:h)
        // Light from one side, so the table is not the same color everywhere.
        var picture = CIImage(color:CIColor(red:table.0,green:table.1,blue:table.2)).cropped(to:all)
        if shadow, let side = CIFilter(name:"CILinearGradient",parameters:["inputPoint0":CIVector(x:0,y:h),"inputPoint1":CIVector(x:w,y:0),
            "inputColor0":CIColor(red:1,green:1,blue:1,alpha:0.10),"inputColor1":CIColor(red:0,green:0,blue:0,alpha:0.10)])?.outputImage { picture = side.cropped(to:all).composited(over:picture) }
        for card in cards {
            guard let face = Self.face(card.face) else { return nil }
            let q = quad(card).scaled(w)
            func flipped(_ p: CGPoint) -> CIVector { CIVector(x:p.x,y:h-p.y) }
            let laid = face.applyingFilter("CIPerspectiveTransform",parameters:["inputTopLeft":flipped(q.topLeft),"inputTopRight":flipped(q.topRight),
                "inputBottomLeft":flipped(q.bottomLeft),"inputBottomRight":flipped(q.bottomRight)])
            // A soft shadow at the lower edge, as a card that lies flat has.
            let shadow = laid.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:0,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:0,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:0,w:0),"inputAVector":CIVector(x:0,y:0,z:0,w:0.35)])
                .applyingGaussianBlur(sigma:Double(w)*0.004).transformed(by:CGAffineTransform(translationX:w*0.002,y:-w*0.004))
            picture = laid.composited(over:self.shadow ? shadow.composited(over:picture) : picture).cropped(to:all)
        }
        if let glare = glare, let spot = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":CIVector(x:glare.x*w,y:h-glare.y*w),"inputRadius0":w*0.05,"inputRadius1":w*0.20,
            "inputColor0":CIColor(red:1,green:1,blue:1,alpha:1),"inputColor1":CIColor(red:1,green:1,blue:1,alpha:0)])?.outputImage { picture = spot.cropped(to:all).composited(over:picture) }
        if blur > 0 { picture = picture.clampedToExtent().applyingFilter("CIMotionBlur",parameters:["inputRadius":Double(blur*w/2),"inputAngle":0.6]).cropped(to:all) }
        if light != 1 { picture = picture.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:light,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:light,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:light,w:0)]) }
        if grain > 0, let noise = CIFilter(name:"CIRandomGenerator")?.outputImage {
            // A thin veil of it, so the picture keeps its colors.
            let veil = noise.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:0,y:0,z:0,w:grain)])
            picture = veil.cropped(to:all).composited(over:picture)
        }
        guard let space = CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
        return Self.drawer.createCGImage(picture,from:all,format:.RGBA8,colorSpace:space)
    }

    private static func draw(_ face: Face) -> CGImage? {
        let size = size(face), w = size.width, h = size.height
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:Int(w),height:Int(h),bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) { ctx.setFillColor(CGColor(srgbRed:r,green:g,blue:b,alpha:1)) }
        func write(_ text: String,_ x: CGFloat,_ y: CGFloat,_ height: CGFloat,_ font: String = "Menlo-Bold") {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[
                .init(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,height,nil),.init(kCTForegroundColorFromContextAttributeName as String):true]))
            ctx.textPosition = CGPoint(x:x,y:y); CTLineDraw(line,ctx)
        }
        // A made-up letter of three pages. Each page has its own blocks, so it is told from the one before.
        func paper(_ i: Int) {
            color(0.97,0.97,0.96); ctx.fill(CGRect(origin:.zero,size:size))
            let titles = ["ANYTOWN WATER DEPARTMENT","SERVICE AGREEMENT","PAYMENT SCHEDULE"]
            color(0.18,0.20,0.24); write(titles[i % 3],130,h-230,72,"Helvetica-Bold"); write("Page \(i % 3+1) of 3",130,h-320,44,"Helvetica")
            var y = h-420
            for line in 0..<14 {
                let long = line % 5 == 4 ? 0.45 : 0.8+0.1*CGFloat((line*7+i*3) % 3)/2
                color(0.40,0.43,0.47); ctx.fill(CGRect(x:130,y:y,width:(w-260)*long,height:22)); y -= 64
                if line == 3+i*4 { color(0.66,0.70,0.74); ctx.fill(CGRect(x:130+CGFloat(i)*240,y:y-330,width:700,height:330)); y -= 400 }
            }
            color(0.45,0.48,0.52); write("DEMO, NOT A REAL DOCUMENT",130,80,34)
        }
        let isPaper = { if case .paper = face { return true }; return face == .wide || face == .a4 }()
        let round: CGFloat = isPaper ? 4 : face == .page || face == .book ? 30 : 60
        ctx.addPath(CGPath(roundedRect:CGRect(x:0,y:0,width:w,height:h),cornerWidth:round,cornerHeight:round,transform:nil)); ctx.clip()
        let item = Demo.full[0]
        switch face {
        case .front, .white, .red:
            switch face { case .white: color(0.95,0.95,0.94); case .red: color(0.62,0.10,0.13); default: color(0.16,0.31,0.36) }
            ctx.fill(CGRect(origin:.zero,size:size))
            if face == .front { color(0.22,0.40,0.45); ctx.fillEllipse(in:CGRect(x:900,y:250,width:620,height:620)) }
            if face == .white { color(0.25,0.28,0.32) } else { color(0.96,0.96,0.96) }
            write("Harbor Bank",90,830,84,"Georgia-Bold")
            write(CardWords.grouped(item[.number]),90,360,112); write("VALID THRU  "+item[.expires],90,230,52); write(item[.name].uppercased(),90,100,64)
            color(0.85,0.74,0.45); ctx.addPath(CGPath(roundedRect:CGRect(x:90,y:560,width:190,height:140),cornerWidth:24,cornerHeight:24,transform:nil)); ctx.fillPath()
        case .plain:
            color(0.95,0.95,0.94); ctx.fill(CGRect(origin:.zero,size:size)); color(0.45,0.48,0.5); write("Maple Grocer",420,470,90,"Georgia-Bold")
        case .back:
            color(0.16,0.31,0.36); ctx.fill(CGRect(origin:.zero,size:size))
            color(0.07,0.10,0.12); ctx.fill(CGRect(x:0,y:700,width:w,height:190))
            color(1,1,1); ctx.fill(CGRect(x:90,y:430,width:1000,height:150))
            color(0.1,0.1,0.1); write(item[.code],920,475,72)
            color(0.96,0.96,0.96); write("Questions? "+item[.phone],90,280,52)
        case .upright:
            color(0.30,0.24,0.48); ctx.fill(CGRect(origin:.zero,size:size))
            color(0.96,0.96,0.96); write("Northwind",80,1400,110,"Georgia-Bold"); write("3712 003456 41007",80,420,76); write("ALEX MORGAN",80,260,64); write("03/29",80,150,64)
        case .uprightBack:
            color(0.30,0.24,0.48); ctx.fill(CGRect(origin:.zero,size:size))
            color(0.12,0.10,0.20); ctx.fill(CGRect(x:690,y:0,width:170,height:h))
            color(1,1,1); ctx.fill(CGRect(x:80,y:1000,width:300,height:130))       // no part of the card between bands has the shape of a card
            color(0.1,0.1,0.1); write("118",250,1040,64)
            color(0.96,0.96,0.96); write("Northwind",80,1400,80,"Georgia-Bold"); write("Questions?",80,520,52); write(item[.phone],80,440,52)
        case .striped(let back):
            switch back { case .black: color(0.12,0.12,0.13); case .white: color(0.94,0.94,0.93); case .navy, .block: color(0.10,0.16,0.28); case .red: color(0.62,0.10,0.13) }
            ctx.fill(CGRect(origin:.zero,size:size))
            color(0.02,0.02,0.03); ctx.fill(CGRect(x:0,y:690,width:w,height:210))
            let panel = back == .block ? CGRect(x:90,y:110,width:960,height:530) : CGRect(x:50,y:70,width:w-100,height:580), left = panel.minX+40
            if back == .white { color(0.78,0.82,0.86) } else { color(0.86,0.90,0.94) }
            ctx.fill(panel)
            let strip = CGRect(x:left,y:panel.maxY-210,width:panel.width*(back == .block ? 0.62 : 0.6),height:110)
            color(0.99,0.99,0.98); ctx.fill(strip); ctx.fill(CGRect(x:strip.maxX+24,y:strip.minY,width:170,height:strip.height))
            color(0.80,0.84,0.90); for i in stride(from:strip.minX+10,to:strip.maxX-30,by:26) { ctx.fill(CGRect(x:i,y:strip.minY+8,width:9,height:strip.height-16)) }
            color(0.10,0.12,0.16)
            write("AUTHORIZED SIGNATURE",left,strip.maxY+22,24,"Helvetica")
            write(String(Self.back.number.suffix(4)),strip.maxX-140,strip.minY+32,48,"Helvetica-Oblique")
            write(Self.back.code,strip.maxX+60,strip.minY+30,56,"Helvetica-BoldOblique")
            write(Self.back.number,left,strip.minY-120,64,"Helvetica-Bold")
            write("Customer service 1-800-555-0142",left,strip.minY-200,30,"Helvetica")
        case .paper(let i): paper(i); return ctx.makeImage()
        case .a4: paper(0); return ctx.makeImage()
        case .wide:
            color(0.97,0.97,0.96); ctx.fill(CGRect(origin:.zero,size:size))
            color(0.18,0.20,0.24); write("ANYTOWN VEHICLE REGISTRATION",120,1480,70,"Helvetica-Bold")
            for (n,(label,value)) in [("PLATE","KTW 482"),("VIN","5J6RW2H80KL004417"),("YEAR","2019"),("OWNER","ALEX MORGAN"),("EXPIRES","03/31/2027")].enumerated() {
                write(label,120,CGFloat(1280-n*150),54,"Helvetica"); write(value,560,CGFloat(1280-n*150),60)
            }
            color(0.70,0.73,0.76); ctx.fill(CGRect(x:1500,y:520,width:560,height:760))
            color(0.45,0.48,0.52); write("DEMO, NOT A REAL DOCUMENT",120,80,34)
            return ctx.makeImage()
        case .sheet(let kind,let i):
            guard let pages = try? DemoPictures.pages(kind), pages.indices.contains(i), let page = try? PictureEdit.upright(pages[i],longest:2000) else { return nil }
            ctx.interpolationQuality = .high; ctx.draw(page,in:CGRect(origin:.zero,size:size))
            return ctx.makeImage()
        case .page, .book:
            color(0.90,0.92,0.90); ctx.fill(CGRect(origin:.zero,size:size))
            if face == .book { color(0.84,0.87,0.85); ctx.fill(CGRect(x:0,y:1056,width:w,height:1056)); color(0.60,0.63,0.62); ctx.fill(CGRect(x:0,y:1052,width:w,height:8)) }
            color(0.62,0.66,0.72); ctx.fill(CGRect(x:80,y:380,width:360,height:460))
            color(0.20,0.22,0.26); write("UNITED STATES OF AMERICA",80,930,60,"Georgia-Bold")
            write("MORGAN",520,760,54); write("ALEX",520,640,54); write("21 MAY 1979",520,520,54); write("X04417290",520,400,54)
            write("P<USAMORGAN<<ALEX<<<<<<<<<<<<<<<<<<",60,200,60); write("X044172902USA7905213M3104097<<<<<<06",60,100,60)
        }
        if face != .plain { color(0.6,0.65,0.68) }; write("DEMO, NOT A REAL CARD",90,36,28)
        return ctx.makeImage()
    }
}
#endif
