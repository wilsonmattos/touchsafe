import CoreGraphics
import Foundation

enum CardTests { @MainActor static func run() async {
    await test("T-43 an American Express card has two codes with names of their own") {
        let form = CardForm()
        form[.number] = "4539 0000"
        try expect(form.title(.code) == "Security code" && !form.showsSecondCode,"another card asks for two codes")
        form.wantsSecondCode = true
        try expect(form.showsSecondCode && form.title(.code2) == "Second code","the second code cannot be asked for")
        form.wantsSecondCode = false
        for start in ["34","37","3 7"] {
            form[.number] = start
            try expect(form.showsSecondCode,"\(start): no second code")
            try expect(form.title(.code) == "4-digit code (front)","\(start): \(form.title(.code))")
            try expect(form.title(.code2) == "3-digit code (back)","\(start): \(form.title(.code2))")
        }
        for start in ["3","35","36","43","73","4370"] { form[.number] = start; try expect(!form.isAmex,"\(start) counts as American Express") }
        form[.number] = "37"; form[.code2] = "264"; form[.number] = "4539"
        try expect(form.showsSecondCode,"a code that was typed is out of sight")
        let lines = Demo.full[1].lines.map(\.title)
        try expect(lines.contains("4-digit code (front)") && lines.contains("3-digit code (back)"),"on the page: \(lines)")
    }
    await test("T-52 a number and a code are copied without spaces") {
        var item = Item(kind:.card,fields:[.number:" 4539 0000-1234\u{00A0}4821 ",.code:"4 07",.phone:" 800 555 0142 ",.name:" Alex Morgan"])
        try expect(item.clipboard(.number) == "4539000012344821","\(item.clipboard(.number))")
        try expect(item.clipboard(.code) == "407" && item.clipboard(.phone) == "8005550142" && item.clipboard(.name) == "Alex Morgan","another field changed")
        item = Item(kind:.card,fields:[.number:"371200345641007"])
        try expect(CardWords.groups(item[.number]) == ["3712","003456","41007"],"American Express in groups")
        try expect(CardWords.grouped("4539000012344821") == "4539 0000 1234 4821","fours")
        try expect(CardWords.rows("4539000012344821") == ["4539 0000","1234 4821"] && CardWords.rows("371200345641007") == ["3712 003456","41007"],"rows")
        let (model,copies,_) = await opened()
        model.copy(.number,of:model.items[0])
        try expect(copies.texts == [model.items[0].clipboard(.number)] && copies.reach == [.nearbyDevices],"\(copies.texts) \(copies.reach)")
        try expect(!copies.texts[0].contains(" ") && model.copied?.field == .number,"not marked as copied")
        model.lock(); model.copy(.number,of:Demo.full[0])
        try expect(copies.texts.count == 1,"copied while locked")
    }
    await test("T-42 the issuer phone is dialed only when it is a plain number") {
        func dial(_ text: String) -> String? { Item(kind:.card,fields:[.phone:text]).dial?.absoluteString }
        try expect(dial("800 555 0142") == "tel:8005550142" && dial(" 1-800-555-0142 ") == "tel:18005550142" && dial("(800) 555.0142") == "tel:8005550142","usual ways: \(dial("800 555 0142") ?? "nothing")")
        try expect(dial("+44 20 7946 0958") == "tel:+442079460958","international")
        for no in ["","555","800 555 0142 ext 5","1-800-FLOWERS","800 555 0142, 5","tel:8005550142","800;555;0142","+1 800 +555 0142","1234567890123456"] { try expect(dial(no) == nil,"\(no) would be dialed: \(dial(no) ?? "")") }
        try expect(Item(kind:.card).dial == nil,"no phone")
        try expect(Item(kind:.card,fields:[.phone:"800 555 0142"]).clipboard(.phone) == "8005550142","the copy changed")
    }
    await test("T-58 an empty field is not on the page and not in the vault") {
        let item = Item(kind:.card,fields:[.number:"4539",.name:"",.code:"  ",.notes:"\n"])
        try expect(item.lines.map(\.field) == [.number],"\(item.lines)")
        try expect(Item(kind:.card).lines.isEmpty,"an empty card has lines")
        let form = CardForm()
        form[.name] = "  "; form[.number] = "4539 0000"; form[.code] = ""; form.item.title = " Harbor "
        try expect(form.kept.fields == [.number:"45390000"] && form.kept.title == "Harbor","\(form.kept)")
        for item in Demo.full { try expect(item.lines.count == item.fields.count,"\(item.title) lost a value") }
    }
    await test("T-21 a number is shown in groups and its end only when the rest stays hidden") {
        try expect(Demo.full[0].ending == "4821" && Demo.full[1].ending == "1007","\(Demo.full[0].ending ?? "none")")
        try expect(Demo.full[5].ending == nil && Item(kind:.card).ending == nil,"a short number is half given away")
        try expect(CardWords.spoken("4539000012344821") == "4 5 3 9, 0 0 0 0, 1 2 3 4, 4 8 2 1","spoken")
        for number in ["4539000012344821","371200345641007","30120034564100","6011340012341234124"] {
            try expect(CardWords.rows(number).allSatisfy { $0.count <= 11 },"a row is too long to be large")
            try expect(CardWords.compact(CardWords.grouped(number)) == number,"a digit is gone")
        }
    }
    await test("T-42 the expiration gets its slash by itself and can be deleted again") {
        for (typed,shown) in [("0","0"),("09","09"),("092","09/2"),("09/28","09/28"),("09/2","09/2"),("09/","09"),("09/2028","09/28"),("092028","09/28"),("09/289","09/28"),("","")] {
            try expect(CardWords.expiration(typed) == shown,"\(typed) became \(CardWords.expiration(typed))")
        }
    }
    await test("T-61 turning and cutting hit the right part of the picture") {
        // Four colored quarters: each turn and cut must bring the expected one.
        let w = 400, h = 200
        let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (x,y,level) in [(0,1,0.1),(1,1,0.35),(0,0,0.6),(1,0,0.85)] as [(Int,Int,CGFloat)] {
            ctx.setFillColor(CGColor(srgbRed:level,green:level,blue:level,alpha:1)); ctx.fill(CGRect(x:x*w/2,y:y*h/2,width:w/2,height:h/2))
        }
        let data = try PictureEdit.jpeg(ctx.makeImage()!,quality:1)
        func level(_ edit: PictureEdit,of data: Data) throws -> (Int,Int,Double) {
            let cut = try PictureEdit.upright(edit.applied(to:data),longest:2000)
            var pixel = [UInt8](repeating:0,count:4)
            CGContext(data:&pixel,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
                .draw(cut,in:CGRect(x:0,y:0,width:1,height:1))
            return (cut.width,cut.height,Double(pixel[0])/255)
        }
        func topLeft(_ turns: Int,right: Bool = true) -> PictureEdit {
            var e = PictureEdit(); for _ in 0..<turns { e.turn(right:right) }
            e.move(.bottomRight,to:CGPoint(x:0.5,y:0.5)); return e
        }
        // To the right, the bottom left quarter comes to the top left.
        for (edit,width,height,wanted) in [(topLeft(0),200,100,0.1),(topLeft(1),100,200,0.6),(topLeft(2),200,100,0.85),(topLeft(3),100,200,0.35),(topLeft(1,right:false),100,200,0.35)] {
            let (x,y,found) = try level(edit,of:data)
            try expect(abs(x-width) <= 1 && abs(y-height) <= 1 && abs(found-wanted) < 0.06,"\(edit.turns) turns: \(x) by \(y), \(found) for \(wanted)")
        }
        // The whole picture turned, then its new top left quarter: this sees which way it went.
        for (turns,wanted) in [(1,0.6),(2,0.85),(3,0.35)] {
            var whole = PictureEdit(); for _ in 0..<turns { whole.turn(right:true) }
            let found = try level(topLeft(0),of:whole.applied(to:data)).2
            try expect(abs(found-wanted) < 0.06,"\(turns) turns of the whole picture: \(found) for \(wanted)")
        }
        // A cut made first turns with the picture.
        var first = topLeft(0); first.turn(right:true)
        try expect(abs(try level(first,of:data).2-0.1) < 0.06,"the cut stayed behind")
        var e = PictureEdit(); e.move(.topLeft,to:CGPoint(x:5,y:-3))
        try expect(e.crop.width >= PictureEdit.least-0.001 && e.crop.minY == 0,"cut to nothing: \(e.crop)")
        e.slide(to:CGPoint(x:-4,y:9)); try expect(e.crop.minX == 0 && e.crop.maxY <= 1.001,"slid out: \(e.crop)")
        try expect(try PictureEdit().applied(to:data) == data,"a picture nobody changed was encoded again")
    }
    await test("T-63 pictures are front, back and then other, and a side can be changed") {
        let (model,_,_) = await opened()
        model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        let page = try DemoPictures.card(Demo.full[0],.front)
        await model.take([page,page,page],into:form)
        try expect(form.shots.map(\.side) == [.front,.back,.other],"\(form.shots.map(\.side))")
        form.shots[2].side = .front
        form[.number] = "4539 0000 1234 4821"
        try await readingEnds(form); await model.save(form)
        try expect(model.form == nil && model.items.count == Demo.full.count+1,"not saved")
        let item = model.items.first { $0.photos.count == 3 }
        try expect(item?.photos.map(\.side) == [.front,.back,.front] && item?.shownTitle == "Card" && model.path == [item!.id],"\(String(describing:item))")
        model.edit(item!.id)
        guard let edit = model.form else { throw Failed(message:"no form for editing") }
        try expect(!edit.hasWork,"opening counts as work")
        edit.shots[0].side = .other; edit.shots[1].removed = true
        await model.save(edit)
        try expect(model.item(item!.id)?.photos.map(\.side) == [.other,.front],"side or removal was not saved")
    }
} }
