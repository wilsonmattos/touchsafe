import CoreGraphics
import Foundation

// When a picture is taken and which hint is shown, on made-up looks, about twelve in a second.
enum JudgeTests { @MainActor static func run() async {
    let steps = Kind.card.scanSteps, window = ScanWindow(view:CGSize(width:3,height:4),tall:4.0/3,shape:.card), m = CGPoint(x:window.guide.midX,y:window.guide.midY)
    func print(_ seed: Int) -> ScanPrint { var n = UInt32(truncatingIfNeeded:seed*7919+1); return ScanPrint(spots:(0..<ScanPrint.across*ScanPrint.down).map { _ in n = n &* 1_664_525 &+ 1_013_904_223; return Float(n >> 24) }) }
    func card(_ size: CGFloat = 0.95,_ x: CGFloat = 0,_ y: CGFloat = 0,ratio: CGFloat = 1.586,angle: CGFloat = 0,lean: CGFloat = 0,blur: CGFloat = 0.004,glare: CGFloat = 0,sure: CGFloat = 0.95,look: Int = 1) -> FoundCard {
        let w = window.guide.width*size/2, h = w/ratio, a = angle * .pi/180
        func at(_ dx: CGFloat,_ dy: CGFloat) -> CGPoint { CGPoint(x:m.x+x+dx*cos(a)-dy*sin(a),y:m.y+y+dx*sin(a)+dy*cos(a)) }
        return FoundCard(quad:CardQuad(corners:[at(-w*(1-lean),-h),at(w*(1-lean),-h),at(w,h),at(-w,h)])!,sure:sure,blur:blur,glare:glare,print:print(look))
    }
    struct Run { var taken: TimeInterval? = nil, hints: [ScanHint], turned: TimeInterval? = nil }
    func play(_ judge: ScanJudge,_ seconds: TimeInterval = 8,rate: Double = 12,_ scene: (TimeInterval) -> ScanSight) -> Run {
        var judge = judge, run = Run(hints:[])
        for i in 0..<Int(seconds*rate) {
            let t = Double(i)/rate, verdict = judge.look(scene(t))
            if run.hints.last != verdict.hint { run.hints.append(verdict.hint) }
            if run.turned == nil, verdict.turned { run.turned = t }
            if verdict.take { run.taken = t; return run }
        }
        return run
    }
    let front = ScanJudge(steps[0],window:window)
    // A hand at rest shakes about five times a second. Millimeters of the card become widths of the picture.
    func shaking(_ mm: CGFloat,_ t: TimeInterval) -> FoundCard {
        let a = mm/85.6*window.guide.width*0.95, turn = 2*CGFloat.pi*5.1
        let x = a*sin(turn*CGFloat(t)), y = a*0.7*cos(turn*1.07*CGFloat(t)+1), vx = mm*turn*cos(turn*CGFloat(t)), vy = mm*0.7*turn*sin(turn*1.07*CGFloat(t)+1)
        return card(0.95,x,y,blur:0.004+hypot(vx,vy)/85.6/120)        // light falls in for 1/120 of a second
    }
    await test("T-176 a steady card is taken soon, but not at once") {
        let run = play(front) { ScanSight(at:$0,cards:[card()]) }
        try expect(run.taken != nil && run.taken! >= 0.5 && run.taken! <= 1.2,"after \(run.taken ?? -1)")
    }
    await test("T-176 a trembling hand gets its picture") {
        for (mm,most) in [(1,1.5),(2,2),(4,3.5),(7,6)] as [(CGFloat,Double)] {
            for rate in [5.0,9,12,20] {
                let run = play(front,rate:rate) { ScanSight(at:$0,cards:[shaking(mm,$0)]) }
                try expect(run.taken != nil && run.taken! <= most,"\(mm) mm at \(rate) looks a second: after \(run.taken ?? -1)")
            }
        }
        // Also when every fourth look finds nothing.
        var n = 0
        let gaps = play(front) { n += 1; return ScanSight(at:$0,cards:n % 4 == 0 ? [] : [shaking(3,$0)]) }
        try expect(gaps.taken != nil && gaps.taken! < 4,"with gaps: \(gaps.taken ?? -1)")
    }
    await test("T-176 a card that sweeps past is not taken") {
        let run = play(front,3) { ScanSight(at:$0,cards:[card(0.6,CGFloat(sin($0*4))*0.12,0,blur:0.03)]) }
        try expect(run.taken == nil,"taken after \(run.taken ?? -1)")
        let out = play(front,6) { ScanSight(at:$0,cards:$0.truncatingRemainder(dividingBy:1) < 0.4 ? [card()] : []) }
        try expect(out.taken == nil,"it was never long enough in the frame")
    }
    await test("T-176 each trouble has its hint and no picture") {
        let cases: [(String,ScanHint,(TimeInterval) -> ScanSight)] = [
            ("far",.closer,{ ScanSight(at:$0,cards:[card(0.45)]) }),("close",.farther,{ ScanSight(at:$0,cards:[card(1.2)]) }),
            ("over the edge",.whole,{ ScanSight(at:$0,cards:[card(0.9,0.2)]) }),("leaning",.flat,{ ScanSight(at:$0,cards:[card(lean:0.25)]) }),
            ("glare",.glare,{ ScanSight(at:$0,cards:[card(glare:0.05)]) }),("dark",.light,{ ScanSight(at:$0,cards:[card()],brightness:0.1) }),
            ("dark, nothing found",.light,{ ScanSight(at:$0,cards:[],brightness:0.1) }),("at its limit",.light,{ ScanSight(at:$0,cards:[card()],strained:true) }),
            ("two",.one,{ ScanSight(at:$0,cards:[card(0.7,0,-0.28),card(0.7,0,0.28,look:2)]) }),("a receipt, at last",.search,{ ScanSight(at:$0,cards:[card(0.9,ratio:2.4)]) }),
            ("cut off at one side",.whole,{ var c = card(0.7,sure:0.1); c.cut = true; c.seen = 3; return ScanSight(at:$0,cards:[c]) }),
            ("cut off at both",.farther,{ var c = card(1.02,sure:0.1); c.cut = true; c.fills = true; c.seen = 2; return ScanSight(at:$0,cards:[c]) }),
            ("only two sides, too large",.farther,{ var c = card(1.02,sure:0); c.seen = 2; c.apart = 0.64; return ScanSight(at:$0,cards:[c]) }),
            ("only two sides, small",.search,{ var c = card(0.8,sure:0); c.seen = 2; c.apart = 0.4; return ScanSight(at:$0,cards:[c]) }),("dim, nothing found",.light,{ ScanSight(at:$0,cards:[],brightness:0.28) }),("not certain",.search,{ ScanSight(at:$0,cards:[card(sure:0.4)]) }),("nothing",.search,{ ScanSight(at:$0,cards:[]) })
        ]
        for (name,hint,scene) in cases {
            let run = play(front,9,scene)
            try expect(run.taken == nil,"\(name): a picture after \(run.taken ?? -1)")
            try expect(run.hints.last == hint,"\(name): \(run.hints)")
            try expect(hint == .search || run.hints.count <= 2,"\(name): \(run.hints)")
        }
    }
    await test("T-176 two hints that take turns do not flicker") {
        var n = 0
        let turns = play(front,12) { n += 1; return ScanSight(at:$0,cards:[n % 2 == 0 ? card(0.45) : card(glare:0.05)]) }
        try expect(turns.hints.count <= 2,"every other look: \(turns.hints)")
        n = 0
        let edge = play(front,12) { n += 1; return ScanSight(at:$0,cards:[card(n % 3 == 0 ? 0.63 : 0.60)]) }
        try expect(edge.hints.count <= 2,"at the edge between near and far: \(edge.hints)")
        // Each stays long enough to be read.
        var keeper = HintKeeper(), shown = [(0.0,ScanHint.aim)]
        for i in 0..<600 {
            let t = Double(i)/12, hint = keeper.offer([.closer,.glare,.flat][(i/14) % 3],at:t)
            if shown.last!.1 != hint { shown.append((t,hint)) }
        }
        for (a,b) in zip(shown,shown.dropFirst()) { try expect(b.0-a.0 >= HintKeeper.least-0.01,"gone after \(b.0-a.0)") }
        try expect(shown.count > 3,"a hint that stays asked for never shows: \(shown.count)")
    }
    await test("T-176 the side that was just taken is not taken again") {
        let back = ScanJudge(steps[1],window:window,after:print(1),mustTurn:true)
        let same = play(back,10) { ScanSight(at:$0,cards:[card()]) }
        try expect(same.taken == nil && same.turned == nil && same.hints.last == .turn,"the front passes for the back: \(same)")
        // Turned over without ever leaving the picture.
        let turned = play(back) { ScanSight(at:$0,cards:[card(look:$0 < 2 ? 1 : 2)]) }
        try expect((turned.taken ?? 0) > 2.4 && turned.taken! < 4 && turned.turned! >= 2,"\(turned)")
        // Picked up, turned and put back.
        let away = play(back) { ScanSight(at:$0,cards:$0 < 1 ? [card()] : $0 < 2 ? [] : [card(look:2)]) }
        try expect((away.taken ?? 0) > 2.4 && (away.turned ?? 9) < 2,"\(away)")
        // Put back with the same side up.
        let wrong = play(back) { ScanSight(at:$0,cards:$0 > 1 && $0 < 2 ? [] : [card()]) }
        try expect(wrong.taken == nil && wrong.hints.last == .turn,"\(wrong)")
        // The words stay long enough to be read, also when no card is found at all.
        let unseen = play(ScanJudge(steps[1],window:window,mustTurn:true)) { ScanSight(at:$0,cards:[]) }, gone = play(back) { ScanSight(at:$0,cards:[]) }
        try expect((unseen.turned ?? 0) >= 2.9 && (gone.turned ?? 0) >= HintKeeper.least-0.01,"gone after \(unseen.turned ?? -1) and \(gone.turned ?? -1)")
        // A blank card cannot be compared, so it has to be away for a moment.
        let blank = ScanPrint(spots:[Float](repeating:240,count:ScanPrint.across*ScanPrint.down)), plain = ScanJudge(steps[1],window:window,after:blank,mustTurn:true)
        @MainActor func white() -> FoundCard { var c = card(); c.print = blank; return c }
        try expect(play(plain,6,{ ScanSight(at:$0,cards:[white()]) }).taken == nil,"a blank card is taken twice")
        try expect(play(plain,6,{ ScanSight(at:$0,cards:$0 > 1 && $0 < 2 ? [] : [white()]) }).taken != nil,"a blank card is never taken")
    }
    await test("T-176 upside down, tilted and upright cards are taken as well") {
        for (name,one) in [("upside down",card(angle:180)),("tilted",card(0.85,angle:12)),("upright",card(0.6,ratio:1/1.586))] {
            let run = play(front) { ScanSight(at:$0,cards:[one]) }
            try expect(run.taken != nil && run.taken! < 1.5,"\(name): \(run)")
        }
        let page = ScanStep(side:.front,shape:.passport,title:"",aim:"",thing:"page",scan:"",again:""), w2 = ScanWindow(view:CGSize(width:3,height:4),tall:4.0/3,shape:.passport)
        try expect(play(ScanJudge(page,window:w2)) { ScanSight(at:$0,cards:[card(0.8,ratio:0.71)]) }.taken != nil,"an open passport is not taken")
        try expect(play(ScanJudge(page,window:w2)) { ScanSight(at:$0,cards:[card(0.5,ratio:0.4)]) }.taken == nil,"a strip is taken for a passport")
    }
    await test("T-175 the steps are a list: two sides of a card, one page of a passport, pages for a note") {
        for kind in [Kind.card,.license,.insurance,.membership] {
            let all = kind.scanSteps
            try expect(all.map(\.side) == [.front,.back],"\(kind)")
            try expect(all[0].title.hasPrefix("Front of the ") && all[1].before == "Now turn it over" && all[1].title.hasPrefix("Back of the "),"\(kind): \(all.map(\.title))")
            try expect(all[0].skip == nil && all[1].skip != nil && all[0].before == nil,"\(kind): only the back can be left out")
            try expect(kind.scanSteps(without:[.front]).map(\.side) == [.back] && kind.scanSteps(without:[.back,.other]).map(\.side) == [.front] && kind.scanSteps(without:[.front,.back]).isEmpty,"\(kind): what is missing")
        }
        let page = Kind.passport.scanSteps
        try expect(page.count == 1 && page[0].side == .front && page[0].aim.contains("page with the photo") && abs(page[0].shape.ratio-125/88) < 0.01,"\(page)")
        try expect(Kind.note.scanSteps.map(\.pages) == [true],"a note has no pages")
    }
    await test("T-175 the frame lies in view, has the shape of the card and fits every screen") {
        for (w,h) in [(390.0,480.0),(390,300),(700,820),(760,700),(300,900)] as [(CGFloat,CGFloat)] {
            for tall in [4.0/3,0.75] as [CGFloat] {
                for shape in [ScanShape.card,.passport] {
                    let window = ScanWindow(view:CGSize(width:w,height:h),tall:tall,shape:shape), f = window.frame
                    try expect(CGRect(x:0,y:0,width:w,height:h).contains(f) && abs(f.width/f.height-shape.ratio) < 0.01 && abs(f.midX-w/2) < 0.5 && abs(f.midY-h/2) < 0.5,"\(w) by \(h): \(f)")
                    try expect(CGRect(x:-0.001,y:-0.001,width:1.002,height:tall+0.002).contains(window.visible),"more in view than there is: \(window.visible)")
                }
            }
        }
    }
} }
