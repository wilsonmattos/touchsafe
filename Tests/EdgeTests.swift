import CoreGraphics
import Foundation

// Finding and cutting on drawn pictures. What they cannot show is a real lens, real light and a real hand.
enum EdgeTests { @MainActor static func run() async {
    let pale: (CGFloat,CGFloat,CGFloat) = (0.84,0.83,0.81), black: (CGFloat,CGFloat,CGFloat) = (0.11,0.11,0.13)
    let step = Kind.card.scanSteps[0], view = CGSize(width:3,height:4), guide = ScanWindow(view:view,tall:4.0/3,shape:.card).guide, m = CGPoint(x:0.5,y:2.0/3)
    func off(_ a: CardQuad,_ b: CardQuad) -> CGFloat { zip(a.corners,b.corners).map { CardQuad.far($0,$1) }.max()!/b.long }
    func drawn(_ scene: DemoScene,_ width: Int = 1080) throws -> CGImage { guard let image = scene.image(width) else { throw Failed(message:"no picture") }; return image }
    func real(_ scene: DemoScene,_ i: Int = 0) -> CardQuad { CardQuad(corners:scene.quad(scene.cards[i]).corners)! }
    let scenes: [(String,DemoScene)] = [
        ("straight",DemoScene(cards:[.init(middle:m)])),
        ("tilted",DemoScene(cards:[.init(middle:m,width:0.7,angle:14)])),
        ("leaning",DemoScene(cards:[.init(middle:m,angle:-6,lean:0.12)])),
        ("white on a light table",DemoScene(cards:[.init(face:.white,middle:m,angle:3)],table:pale)),
        ("white on a light table, tilted",DemoScene(cards:[.init(face:.white,middle:CGPoint(x:0.52,y:0.64),width:0.74,angle:-7)],table:pale)),
        ("red on a dark table",DemoScene(cards:[.init(face:.red,middle:m,angle:-4)],table:black)),
        ("the back",DemoScene(cards:[.init(face:.back,middle:m,angle:2)])),
        ("upside down",DemoScene(cards:[.init(middle:m,angle:183)])),
        ("standing",DemoScene(cards:[.init(face:.upright,middle:m,width:0.5,angle:4)])),
        ("grainy",DemoScene(cards:[.init(middle:m)],grain:0.10)),
        ("a little dark",DemoScene(cards:[.init(middle:m)],light:0.5))
    ]
    await test("T-60 the edges of a card are found, also tilted, white on a light table and red on a dark one") {
        for (name,scene) in scenes {
            guard let best = EdgeFinder.cards(in:try drawn(scene),near:guide).first else { throw Failed(message:"\(name): nothing found") }
            try expect(best.isCertain,"\(name): not certain, \(best.sure)")
            try expect(off(best.quad,real(scene)) < 0.006,"\(name): a corner is off by \(off(best.quad,real(scene)))")
            try expect(step.shape.part(of:best.quad) != nil,"\(name): the wrong shape, \(best.quad.ratio)")
            try expect(best.blur < 0.009,"\(name): a sharp picture counts as blurred, \(best.blur)")
            try expect(best.glare < 0.012,"\(name): glare where there is none, \(best.glare)")
        }
    }
    await test("T-60 edges that cannot be seen are not certain") {
        var hidden = DemoScene(cards:[.init(face:.plain,middle:m)],table:DemoScene.paper); hidden.shadow = false
        for (name,scene) in [("an empty table",DemoScene(cards:[])),("white on the same white",hidden),("half outside",DemoScene(cards:[.init(middle:CGPoint(x:1,y:0.67))]))] {
            let found = EdgeFinder.cards(in:try drawn(scene),near:guide).filter { $0.isCertain && step.shape.part(of:$0.quad) != nil }
            try expect(found.isEmpty,"\(name): \(found.map(\.sure))")
        }
        // Half a card asks for the whole one. An empty table does not, on any screen.
        for view in [view,CGSize(width:4,height:4.5),CGSize(width:5,height:4)] {
            for (name,cards,hint) in [("empty",[],ScanHint.search),("half outside",[DemoScene.Card(middle:CGPoint(x:0.72,y:0.67))],.whole),
                                      ("too close",[DemoScene.Card(middle:m,width:1.02,angle:2)],.farther),("too close, moved",[DemoScene.Card(middle:CGPoint(x:0.506,y:0.66),width:1.02,angle:3)],.farther),
                                      ("much too close",[DemoScene.Card(middle:m,width:1.2,angle:1)],.farther)] {
                let image = try drawn(DemoScene(cards:cards),720)
                var judge = ScanJudge(step,window:ScanWindow(view:view,tall:4.0/3,shape:.card)), last = ScanHint.aim
                guard let sight = ScanDesk.sight(image,at:0,strained:false,view:view,shape:.card) else { throw Failed(message:"no look") }
                for i in 0..<110 { var one = sight; one.at = Double(i)/12; last = judge.look(one).hint }
                try expect(last == hint,"\(name), \(view): \(last)")
            }
        }
    }
    await test("T-60 glare, blur and a second card are seen") {
        @MainActor func best(_ scene: DemoScene) throws -> FoundCard { guard let one = EdgeFinder.cards(in:try drawn(scene),near:guide).first else { throw Failed(message:"nothing found") }; return one }
        try expect(try best(DemoScene(cards:[.init(middle:m)],glare:CGPoint(x:0.6,y:0.7))).glare > 0.012,"no glare seen")
        let sharp = try best(DemoScene(cards:[.init(middle:m)])).blur, slightly = try best(DemoScene(cards:[.init(middle:m)],blur:0.01)), blurred = try best(DemoScene(cards:[.init(middle:m)],blur:0.03)).blur
        try expect(blurred > slightly.blur*1.3 && slightly.blur > sharp*1.5 && slightly.blur > 0.010,"blurred \(blurred), slightly \(slightly.blur), sharp \(sharp)")
        try expect(slightly.isCertain,"a card is lost as soon as the hand moves: \(slightly.sure)")
        let two = EdgeFinder.cards(in:try drawn(DemoScene(cards:[.init(middle:CGPoint(x:0.5,y:0.38),width:0.6),.init(face:.red,middle:CGPoint(x:0.5,y:0.95),width:0.6)])),near:guide)
        try expect(two.filter(\.isCertain).count == 2,"\(two.count) cards, \(two.map(\.sure))")
    }
    await test("T-60 a side is told from the other one, in other light and upside down too") {
        @MainActor func print(_ scene: DemoScene) throws -> ScanPrint { guard let one = EdgeFinder.cards(in:try drawn(scene),near:guide).first?.print else { throw Failed(message:"nothing found") }; return one }
        let front = try print(scenes[0].1), same = [scenes[1].1,scenes[2].1,scenes[7].1,scenes[10].1], back = try print(scenes[6].1)
        for scene in same { let like = try print(scene).likeness(front); try expect(like > 0.8,"the same side: \(like)") }
        try expect(back.likeness(front) < 0.6,"the back passes for the front: \(back.likeness(front))")
    }
    await test("T-60 the card is cut out straight, upright and in its shape") {
        func level(_ image: CGImage,_ x: CGFloat,_ y: CGFloat) -> SIMD3<Float> { let r = Raster(image,longest:800)!; return r.color(x*CGFloat(r.width),y*CGFloat(r.height)) }
        for (name,scene) in scenes {
            let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(scene,2400),quality:0.9),step,view:view)
            guard let card = done.card else { throw Failed(message:"\(name): no card") }
            let image = try PictureEdit.upright(card.jpeg,longest:4000), ratio = CGFloat(image.width)/CGFloat(image.height), upright = scene.cards[0].face == .upright
            try expect(abs(ratio/(upright ? 1/1.586 : 1.586)-1) < 0.01,"\(name): \(image.width) by \(image.height)")
            try expect(done.sharp && card.side == .front && max(image.width,image.height) > 1200,"\(name): sharp \(done.sharp), \(image.width) wide")
            // No table at the edges, and what is printed is where it belongs.
            let sides = [(0.006,0.5),(0.994,0.5),(0.5,0.012),(0.5,0.988)].map { level(image,$0.0,$0.1) }, table = scene.table
            for c in sides where name != "a little dark" { try expect(abs(c.x/255-Float(table.0))+abs(c.y/255-Float(table.1))+abs(c.z/255-Float(table.2)) > 0.12,"\(name): the table is at the edge") }
            if [.front,.red,.white].contains(scene.cards[0].face) {
                let chip = level(image,185/1586,370/1000)
                try expect(chip.x > chip.z*1.4,"\(name): the gold chip is not at its place, \(chip)")
            }
        }
    }
    await test("T-60 the lower page of an open passport is found") {
        let page = Kind.passport.scanSteps[0], open = DemoScene(cards:[.init(face:.book,middle:m,width:0.72,angle:2)])
        let done = try await ScanDesk.finish(PictureEdit.jpeg(try drawn(open,2400),quality:0.9),page,view:view)
        guard let card = done.card else { throw Failed(message:"no page") }
        let image = try PictureEdit.upright(card.jpeg,longest:4000), raster = Raster(image,longest:800)!
        try expect(abs(CGFloat(image.width)/CGFloat(image.height)/(125/88.0)-1) < 0.02,"\(image.width) by \(image.height)")
        let photo = raster.color(260/1500*CGFloat(raster.width),446/1056*CGFloat(raster.height))
        try expect(abs(photo.z-184) < 16 && photo.z-photo.x > 12,"the photo is not at its place: \(photo)")
        try expect(step.shape.part(of:real(open)) == nil || step.shape.stands,"a book passes for a card")
    }
    await test("T-60 a picture without certain edges keeps the whole and the frame") {
        var hidden = DemoScene(cards:[.init(face:.plain,middle:m)],table:DemoScene.paper); hidden.shadow = false
        let data = try PictureEdit.jpeg(try drawn(hidden,1200),quality:0.9), done = try await ScanDesk.finish(data,step,view:view)
        try expect(done.card == nil && done.whole == data,"cut out of nothing")
        try expect(done.frame.width > 0.8 && done.frame.width < 1 && abs(done.frame.midY-0.5) < 0.01,"\(done.frame)")
    }
} }
