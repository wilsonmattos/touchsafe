import CoreGraphics
import CoreText
import Foundation

// Invented cards on drawn tables, as a scan leaves them. Where TOUCHSAFE_PICTURES names a folder, each one
// is put there before and after, to be looked at.
struct Scene {
    var width: CGFloat = 1586, height: CGFloat = 1000, radius: CGFloat = 59           // the card, in points
    var left: CGFloat = 22, top: CGFloat = 16, right: CGFloat = 12, bottom: CGFloat = 26    // of the table around it
    var tilt = 0.0, table: [CGFloat] = [0.10,0.09,0.09], card: [CGFloat] = [0.72,0.06,0.10], ink: CGFloat = 1
    var shade: CGFloat = 0, glare = false, gradient = false, grain = false, print = DemoPictures.modernBack
    static let names: [(String,Scene)] = [
        ("red-on-dark",Scene()),
        ("white-on-light",Scene(left:60,top:48,right:52,bottom:70,table:[0.88,0.87,0.85],card:[0.98,0.98,0.97],ink:0.2)),
        ("half-in-shadow",Scene(shade:0.45)),
        ("tilted",Scene(left:110,top:130,right:120,bottom:110,tilt:3.5,card:[0.13,0.24,0.46])),
        ("glare",Scene(glare:true)),
        ("thin-strip",Scene(left:12,top:10,right:11,bottom:13,tilt:0.35,table:[0.13,0.11,0.10],grain:true)),
        ("passport-page",Scene(width:1704,height:1200,radius:0,left:30,top:34,right:26,bottom:40,table:[0.24,0.17,0.12],card:[0.90,0.93,0.95],ink:0.15,print:Scene.page))]
    static let page = [DemoPictures.Print(text:"PASSPORT   UTOPIA",x:90,y:120,size:52,font:"Helvetica-Bold"),.init(text:"ERIKSSON",x:620,y:330,size:56),.init(text:"ANNA MARIA",x:620,y:430,size:56),.init(text:"L898902C3",x:620,y:560,size:56),
                       .init(text:"P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<",x:70,y:1060,size:58,font:"Menlo"),.init(text:"L898902C36UTO7408122F1204159ZE184226B<<<<<10",x:70,y:1140,size:58,font:"Menlo")]
    // Where each print stands in the whole picture is not needed: what counts is what can be read.
    func drawn() -> CGImage {
        let w = Int(width+left+right), h = Int(height+top+bottom), space = CGColorSpace(name:CGColorSpace.sRGB)!
        let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        func color(_ v: [CGFloat],_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed:v[0],green:v[1],blue:v[2],alpha:a) }
        c.setFillColor(color(table)); c.fill(CGRect(x:0,y:0,width:w,height:h))
        if grain { var seed: UInt64 = 7; for y in stride(from:0,to:h,by:3) { seed = seed &* 6364136223846793005 &+ 1; c.setFillColor(color([0,0,0],CGFloat(seed >> 58)/900)); c.fill(CGRect(x:0,y:y,width:w,height:3)) } }
        c.saveGState()
        c.translateBy(x:left+width/2,y:bottom+height/2); c.rotate(by:tilt * .pi/180); c.translateBy(x:-width/2,y:-height/2)
        let shape = CGPath(roundedRect:CGRect(x:0,y:0,width:width,height:height),cornerWidth:radius,cornerHeight:radius,transform:nil)
        c.saveGState(); c.setShadow(offset:CGSize(width:4,height:-5),blur:14,color:color([0,0,0],0.35)); c.setFillColor(color(card)); c.addPath(shape); c.fillPath(); c.restoreGState()
        c.saveGState(); c.addPath(shape); c.clip()
        if gradient { c.drawLinearGradient(CGGradient(colorsSpace:space,colors:[color(card),color(card.map { $0*0.45 })] as CFArray,locations:[0,1])!,start:.zero,end:CGPoint(x:width,y:0),options:[]) }
        c.setFillColor(color([1,1,1],0.10)); c.fillEllipse(in:CGRect(x:width*0.55,y:height*0.3,width:height*0.7,height:height*0.7))
        c.setFillColor(color([ink,ink,ink]))
        for each in print { let line = CTLineCreateWithAttributedString(NSAttributedString(string:each.text,attributes:[.init(kCTFontAttributeName as String):CTFontCreateWithName(each.font as CFString,each.size,nil),.init(kCTForegroundColorFromContextAttributeName as String):true])); c.textPosition = CGPoint(x:each.x,y:height-each.y); CTLineDraw(line,c) }
        c.restoreGState(); c.restoreGState()
        // A shadow falls on the table as well as on the card, with a soft border.
        if shade > 0 { c.drawLinearGradient(CGGradient(colorsSpace:space,colors:[color([0,0,0],0),color([0,0,0],shade)] as CFArray,locations:[0,1])!,start:CGPoint(x:CGFloat(w)*0.42,y:0),end:CGPoint(x:CGFloat(w)*0.60,y:0),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation]) }
        if glare { c.drawRadialGradient(CGGradient(colorsSpace:space,colors:[color([1,1,1],0.6),color([1,1,1],0)] as CFArray,locations:[0,1])!,startCenter:CGPoint(x:w/3,y:h/3),startRadius:0,endCenter:CGPoint(x:w/3,y:h/3),endRadius:300,options:[]) }
        return c.makeImage()!
    }
}
private func tone(_ image: CGImage,_ u: CGFloat,_ v: CGFloat) -> [CGFloat] {
    var p = [UInt8](repeating:0,count:4)
    let c = CGContext(data:&p,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.draw(image,in:CGRect(x:-u*CGFloat(image.width-1),y:-(1-v)*CGFloat(image.height-1),width:CGFloat(image.width),height:CGFloat(image.height)))
    return p.prefix(3).map { CGFloat($0)/255 }
}
private func far(_ a: [CGFloat],_ b: [CGFloat]) -> CGFloat { zip(a,b).map { abs($0-$1) }.max()! }

enum TidyTests { @MainActor static func run() async {
    let cleaner = ImagePictureCleaner(), reader = vision
    let show = ProcessInfo.processInfo.environment["TOUCHSAFE_PICTURES"]
    func keep(_ name: String,_ jpeg: Data) throws { if let show { try jpeg.write(to:URL(fileURLWithPath:show).appendingPathComponent(name+".jpg")) } }
    var times: [Double] = []
    await test("T-60 the table around a card is cut away, level and to its edge, and nothing of the print") {
        try await readerReady()
        var wrong: [String] = []
        for (name,scene) in Scene.names {
            let before = try PictureEdit.jpeg(scene.drawn(),quality:0.9); try keep(name+"-before",before)
            let start = Date(), made = try await cleaner.tidied(before); times.append(Date().timeIntervalSince(start))
            guard let after = made else { wrong.append("\(name): left alone"); continue }
            try keep(name+"-after",after.jpeg)
            let image = try PictureEdit.upright(after.jpeg,longest:3000)
            let ratio = CGFloat(after.width)/CGFloat(after.height), wanted = scene.width/scene.height
            if abs(ratio/wanted-1) > 0.012 || abs(CGFloat(after.width)/scene.width-1) > 0.015 { wrong.append("\(name): \(after.width) by \(after.height)") }
            // Right inside of each edge there is card and no table, all the way along.
            let edge = scene.shade > 0 ? 0.35 : 0.12
            for i in 1..<20 { let t = CGFloat(i)/20, r: CGFloat = 0.001
                if t < 0.06 || t > 0.94 { continue }
                for (u,v) in [(t,r),(t,1-r),(r,t),(1-r,t)] as [(CGFloat,CGFloat)] { let c = tone(image,u,v); if far(c,scene.card) > edge || far(c,scene.table) < far(c,scene.card) { wrong.append("\(name): table at \(u), \(v): \(c)"); break } }
            }
            // At least as much can be read as before, with the recognizer of the device.
            let printed = Set(scene.print.flatMap { $0.text.split(separator:" ").map(String.init) })
            // Twice each, and the better one counts: on a busy Mac the recognizer sometimes leaves out the small print.
            func words(_ jpeg: Data) async throws -> Set<String> {
                var best: Set<String> = []
                for _ in 0..<2 { let now = Set(try await reader.page(jpeg,turns:0).lines.flatMap { $0.text.split(separator:" ").map(String.init) }); if now.intersection(printed).count > best.intersection(printed).count { best = now } }
                return best
            }
            let was = printed.intersection(try await words(before)).count, now = printed.intersection(try await words(after.jpeg)).count
            print("note   \(name): \(was) words of \(printed.count) before, \(now) after, \(String(format:"%.2f",times.last!)) s")
            if now < was { wrong.append("\(name): only \(now) of \(was) words can still be read") }
            try expect(after.jpeg.count+PhotoStore.extra <= PhotoStore.limit && ImagePictureCleaner.stripped(after.jpeg) == after.jpeg,"\(name): not a bare JPEG under the limit")
        }
        try expect(wrong.isEmpty,wrong.joined(separator:" | "))
    }
    await test("T-60 a shadow is evened out, and a printed design is not") {
        func halves(_ jpeg: Data) throws -> CGFloat { let i = try PictureEdit.upright(jpeg,longest:3000); return tone(i,0.2,0.2)[0]/max(0.01,tone(i,0.93,0.2)[0]) }
        let scene = Scene(shade:0.45), before = try PictureEdit.jpeg(scene.drawn(),quality:0.9)
        guard let after = try await cleaner.tidied(before) else { throw Failed(message:"left alone") }
        let (was,now) = (try halves(before),try halves(after.jpeg)), image = try PictureEdit.upright(after.jpeg,longest:3000)
        try expect(was > 1.6 && now < 1.22,"the bright half was \(was) times as bright, and is \(now)")
        // Cut so close that only the corners are table: that is enough to know a shadow.
        let close = try PictureEdit.jpeg(Scene(left:0,top:0,right:0,bottom:0,shade:0.45).drawn(),quality:0.9)
        guard let even = try await cleaner.tidied(close) else { throw Failed(message:"the corners are not enough") }
        try keep("close-cut-shadow-before",close); try keep("close-cut-shadow-after",even.jpeg)
        let left = try halves(even.jpeg); try expect(left < 1.25 && even.width >= 1570,"cut close: \(left), \(even.width) wide")
        // The color is still that of the card, also where it was dark.
        let c = tone(image,0.93,0.2); try expect(c[1]/c[0] < 0.25 && c[2]/c[0] < 0.3,"another color: \(c)")
        let design = try PictureEdit.jpeg(Scene(gradient:true).drawn(),quality:0.9), kept = try await cleaner.tidied(design)
        let (a,b) = (try halves(design),try halves(kept?.jpeg ?? design)); try expect(abs(a/b-1) < 0.06,"a printed design was changed: \(a) became \(b)")
    }
    await test("T-60 without certainty the picture stays as it is") {
        var odd: [(String,Scene)] = [("a card in the color of the table",Scene(table:[0.72,0.06,0.10])),("only a part of a card",Scene(width:1000)),("nothing but a card",Scene(radius:0,left:0,top:0,right:0,bottom:0))]
        odd.append(("a letter with a wide margin",Scene(width:1700,height:2200,radius:0,left:0,top:0,right:0,bottom:0,card:[1,1,1],ink:0.1)))
        for (name,scene) in odd { try expect(try await cleaner.tidied(PictureEdit.jpeg(scene.drawn(),quality:0.9)) == nil,"\(name) was changed") }
        // What is already clean does not shrink with every turn through it.
        guard let once = try await cleaner.tidied(PictureEdit.jpeg(Scene().drawn(),quality:0.9)) else { throw Failed(message:"left alone") }
        let twice = try await cleaner.tidied(once.jpeg); try expect(twice == nil || abs(twice!.width-once.width) < 4,"it shrinks: \(once.width), \(twice?.width ?? 0)")
    }
} }
